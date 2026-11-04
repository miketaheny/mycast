import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class NoteRecordingCoordinator {
    private(set) var recordings: [NoteRecording] = []
    private(set) var selectedID: UUID?
    private(set) var recordingID: UUID?
    private(set) var startedAt: Date?
    private(set) var activity: String?
    private(set) var failure: String?
    private(set) var isFinalizing = false
    private(set) var isLoadingDetail = false
    private(set) var generationModel: String?
    private(set) var canRetryPrivateCloud = false
    var searchQuery = ""
    var showsSummary = false
    var includesOpenNote = false
    let playback = NoteAudioPlayback()
    private let repository: NoteRecordingRepository
    private let settings: AppSettings
    private let models: DictationModelStore
    private unowned let core: AppCore
    @ObservationIgnored private let capture = NoteAudioCapture()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var stopping = false
    @ObservationIgnored private var generating = false
    @ObservationIgnored private var stopTask: Task<Void, Never>?
    @ObservationIgnored private var finalizationTask: Task<NoteRecording?, Never>?
    @ObservationIgnored private var pendingSaves: [UUID: NoteRecording] = [:]
    @ObservationIgnored private var detailTask: Task<Void, Never>?
    @ObservationIgnored private var detailGeneration = UUID()
    private var selectedDetail: NoteRecording?

    init(
        repository: NoteRecordingRepository, settings: AppSettings,
        models: DictationModelStore, core: AppCore
    ) {
        self.repository = repository
        self.settings = settings
        self.models = models
        self.core = core
        playback.onFailure = { [weak self] in self?.report($0) }
        capture.onFailure = { [weak self] message in
            self?.report(message)
            self?.stopRecording()
        }
    }

    var selected: NoteRecording? { selectedDetail?.id == selectedID ? selectedDetail : nil }

    func readOnlyRecordings() async throws -> [NoteRecording] {
        let repository = repository
        let worker = Task.detached(priority: .utility) { try repository.list() }
        var result = try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: { worker.cancel() }
        try Task.checkCancellation()
        for index in result.indices {
            if let pending = pendingSaves[result[index].id] { result[index] = pending }
        }
        return result
    }

    func openRecording(_ id: UUID, permitsApply: @MainActor () -> Bool = { true }) async throws {
        guard settings.notesEnabled, !stopping, permitsApply() else { throw CancellationError() }
        let record = try await readRecording(id, refreshing: true)
        try Task.checkCancellation()
        guard settings.notesEnabled, !stopping, permitsApply() else { throw CancellationError() }
        if !recordings.contains(where: { $0.id == id }) { recordings.append(record.metadata) }
        playback.stop()
        cancelDetail()
        selectedID = id
        selectedDetail = record
        showsSummary = false
    }
    var isBusy: Bool { activity != nil }
    var isRecording: Bool { recordingID != nil }
    var hasTranscriptionModel: Bool { models.isInstalled(settings.dictationModel) }
    func openDictationSettings() { core.settingsCoordinator.showSettings(tab: .dictation) }
    func openAISettings() { core.settingsCoordinator.showSettings(tab: .ai) }
    var canCancelProcessing: Bool { isBusy && !isFinalizing && !stopping }
    var visibleRecordings: [NoteRecording] {
        guard !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return recordings }
        return recordings.filter { $0.title.localizedStandardContains(searchQuery) }
    }
    var modelDescription: String {
        guard settings.aiEnabled, let model = core.aiSettings.defaultModel else {
            return String(localized: "Choose a model in AI Settings.")
        }
        if model.isOnDevice { return String(localized: "Apple Intelligence · On Device") }
        return String(localized: "AI provider: \(model.appleRouteTitle)")
    }

    func load() {
        guard task == nil, settings.notesEnabled, !stopping else { return }
        if loaded {
            if selected == nil, !isLoadingDetail { select(selectedID) }
            return
        }
        run(String(localized: "Loading recordings…")) { [self] in
            let repository = repository
            let worker = Task.detached(priority: .utility) {
                try repository.listMetadata(recoverInterrupted: true)
            }
            let result = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: {
                worker.cancel()
            }
            try Task.checkCancellation()
            recordings = result
            loaded = true
            select(selectedID)
        }
    }

    func select(_ id: UUID?) {
        playback.stop()
        cancelDetail()
        selectedID = id
        selectedDetail = nil
        showsSummary = false
        failure = nil
        canRetryPrivateCloud = false
        guard let id, settings.notesEnabled, !stopping,
            recordings.contains(where: { $0.id == id })
        else { return }
        if let pending = pendingSaves[id] {
            selectedDetail = pending
            return
        }
        let generation = detailGeneration
        isLoadingDetail = true
        detailTask = Task { [weak self] in
            guard let self else { return }
            do {
                let record = try await readRecording(id)
                try Task.checkCancellation()
                guard detailGeneration == generation, selectedID == id,
                    settings.notesEnabled, !stopping
                else { return }
                selectedDetail = record
            } catch is CancellationError { } catch {
                if detailGeneration == generation, selectedID == id { report(error.localizedDescription) }
            }
            if detailGeneration == generation {
                isLoadingDetail = false
                detailTask = nil
            }
        }
    }

    func startRecording() {
        guard !isRecording, !isBusy, settings.notesEnabled else { return }
        playback.stop()
        run(String(localized: "Starting recording…")) { [self] in
            _ = try await beginRecording { settings.notesEnabled }
        }
    }

    func startRecording(permitsAction: @MainActor () -> Bool) async throws -> NoteRecording {
        guard !isRecording, !isBusy, !stopping, settings.notesEnabled, permitsAction() else {
            throw AIProviderError.unavailable(String(localized: "Recording is unavailable while another operation is running."))
        }
        activity = String(localized: "Starting recording…")
        defer { activity = nil }
        return try await beginRecording(permitsAction: permitsAction)
    }

    private func beginRecording(permitsAction: @MainActor () -> Bool) async throws -> NoteRecording {
        playback.stop()
        let record = try await create(title: String(localized: "Recording"))
        do {
            try Task.checkCancellation()
            guard settings.notesEnabled, permitsAction() else { throw CancellationError() }
            let url = try repository.audioURL(for: record.id)
            try await capture.start(to: url, microphoneID: settings.dictationMicrophone)
            try Task.checkCancellation()
            guard settings.notesEnabled, permitsAction() else { throw CancellationError() }
            recordingID = record.id
            startedAt = Date()
            return record
        } catch {
            _ = await finalizeRecording(record.id, failure: error.localizedDescription)
            throw error
        }
    }

    func stopRecording(permitsAction: @MainActor () -> Bool) async throws -> NoteRecording {
        guard let id = recordingID, !isBusy, !stopping, permitsAction() else {
            throw AIProviderError.unavailable(String(localized: "No recording is ready to stop."))
        }
        activity = String(localized: "Saving recording…")
        let record = await finalizeRecording(id)
        activity = nil
        guard let record else {
            throw AIProviderError.unavailable(failure ?? String(localized: "Couldn’t save recording."))
        }
        if let failure = record.failure { throw AIProviderError.unavailable(failure) }
        if !Task.isCancelled, permitsAction(), settings.notesEnabled,
            models.isInstalled(settings.dictationModel), !models.transcribing {
            run(String(localized: "Transcribing recording…")) { [self] in try await transcribe(record) }
        }
        return record
    }

    func stopRecording() {
        guard let id = recordingID, !isBusy else { return }
        run(String(localized: "Saving recording…")) { [self] in
            guard let record = await finalizeRecording(id) else { return }
            try Task.checkCancellation()
            if settings.notesEnabled, record.failure == nil,
                models.isInstalled(settings.dictationModel), !models.transcribing
            {
                try await transcribe(record)
            }
        }
    }

    func importAudio() {
        guard !isRecording, !isBusy, settings.notesEnabled else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = String(localized: "Import Recording")
        guard panel.runModal() == .OK, let source = panel.url else { return }
        playback.stop()
        run(String(localized: "Importing recording…")) { [self] in
            var record = try await create(title: source.deletingPathExtension().lastPathComponent)
            do {
                try Task.checkCancellation()
                guard settings.notesEnabled else { throw CancellationError() }
                record.duration = try await NoteAudioReader.importAudio(
                    from: source, to: repository.audioURL(for: record.id))
            } catch {
                record.status = .failed
                record.failure = error.localizedDescription
                try await save(record)
                throw error
            }
            record.status = .ready
            try await save(record)
            try Task.checkCancellation()
            if settings.notesEnabled, models.isInstalled(settings.dictationModel), !models.transcribing {
                try await transcribe(record)
            }
        }
    }

    func transcribeSelected() {
        guard let selected, !isBusy, !isRecording, settings.notesEnabled else { return }
        playback.stop()
        run(String(localized: "Transcribing recording…")) { [self] in try await transcribe(selected) }
    }

    func generateNotes() {
        generateNotes(selection: nil)
    }

    func retryPrivateCloud() { generateNotes(selection: .privateCloudCompute) }
    func retryOnDevice() { generateNotes(selection: .appleIntelligence) }

    var generationUnavailableReason: String? {
        guard let selection = core.aiSettings.defaultModel else { return nil }
        return AppleAIRoutingPolicy.unavailability(for: selection, workload: .recordingNotes)
    }

    private func generateNotes(selection override: AIModelSelection?) {
        guard let selected, !selected.transcript.isEmpty, !isBusy, !isRecording,
            settings.notesEnabled
        else { return }
        let notes = includesOpenNote ? core.notesStore.source : ""
        let noteID = includesOpenNote ? core.notesStore.activeID : nil
        canRetryPrivateCloud = false
        generationModel = nil
        run(String(localized: "Generating AI notes…")) { [self] in
            generating = true
            defer { generating = false }
            try Task.checkCancellation()
            let defaultSelection = core.aiSettings.defaultModel
            guard settings.aiEnabled, let selection = override ?? defaultSelection else {
                throw AIProviderError.unavailable(String(localized: "Choose a model in AI Settings."))
            }
            let revision = core.aiSettings.privateCloudRevision
            let request = AIRequest(
                instructions: NoteGenerationPolicy.synthesisInstructions,
                messages: [AIMessage(role: .user, text: try NoteGenerationPolicy.source(
                    transcript: selected.transcript, notes: notes))])
            let resolved: AIModelSelection
            do {
                resolved = try await AIProviderFactory.resolveAppleSelection(
                    selection: selection, request: request, settings: core.aiSettings, workload: .recordingNotes)
            } catch {
                canRetryPrivateCloud = AppleAIRoutingPolicy.unavailability(
                    for: selection, workload: .recordingNotes) == nil
                    && (selection.isPrivateCloud || selection == .appleAutomatic)
                    && !(error is CancellationError)
                throw error
            }
            try Task.checkCancellation()
            guard settings.notesEnabled, settings.aiEnabled else { throw CancellationError() }
            generationModel = resolved.isPrivateCloud ? String(localized: "Private Cloud Compute")
                : resolved.isOnDevice ? String(localized: "On This Mac") : resolved.model
            let provider: any AIProvider
            do {
                provider = try AIProviderFactory.make(
                    selection: resolved, settings: core.aiSettings, subscription: core.chatGPTSubscription,
                    installedAI: core.installedAI, guardrails: .permissiveContentTransformations,
                    workload: .recordingNotes)
            } catch {
                canRetryPrivateCloud = resolved.isPrivateCloud && !(error is CancellationError)
                throw error
            }
            var record = selected
            record.status = .generating
            record.failure = nil
            try await save(record)
            let summary: String
            do {
                summary = try await NoteGenerationService.generate(
                    transcript: record.transcript, notes: notes, provider: provider,
                    chunkByteLimit: AppleAIRoutingPolicy.chunkByteLimit(for: resolved),
                    extractionOutputTokens: AppleAIRoutingPolicy.extractionOutputTokens(for: resolved),
                    synthesisOutputTokens: AppleAIRoutingPolicy.synthesisOutputTokens(for: resolved)
                ) { [weak self] completed, total in
                    self?.activity = String(localized: "Generating AI notes… \(completed)/\(total)")
                }
                try Task.checkCancellation()
                guard settings.notesEnabled, settings.aiEnabled,
                    core.aiSettings.defaultModel == defaultSelection,
                    !resolved.isPrivateCloud || core.aiSettings.privateCloudRevision == revision,
                    noteID == nil || (core.notesStore.activeID == noteID && core.notesStore.source == notes)
                else { throw CancellationError() }
            } catch {
                canRetryPrivateCloud = resolved.isPrivateCloud && !(error is CancellationError)
                record.status = .transcribed
                record.failure = error is CancellationError
                    ? String(localized: "Generation stopped. Your transcript is saved.")
                    : error.localizedDescription
                try await save(record)
                throw error
            }
            record.summary = summary
            record.summaryTranscript = record.transcript
            record.summaryModel = generationModel
            record.personalNotes = notes
            record.status = .transcribed
            try await save(record)
            if selectedID == record.id { showsSummary = true }
        }
    }

    func togglePlayback() {
        guard let selected, !isRecording else { return }
        do { try playback.toggle(repository.audioURL(for: selected.id)) } catch { report(error.localizedDescription) }
    }

    func openAsNote() {
        guard let selected, !selected.transcript.isEmpty else { return }
        var sections = ["# \(selected.title)"]
        if selected.summaryIsCurrent { sections.append(selected.summary) }
        if !selected.personalNotes.isEmpty {
            sections.append("## \(String(localized: "Personal Notes"))\n\n\(selected.personalNotes)")
        }
        sections.append("## \(String(localized: "Transcript"))\n\n\(selected.transcript)")
        core.notesCoordinator.openGeneratedNote(title: selected.title, source: sections.joined(separator: "\n\n"))
    }

    func revealAudio() {
        guard let selected else { return }
        do { AppLauncher.showInFinder(try repository.audioURL(for: selected.id)) } catch { report(error.localizedDescription) }
    }

    func trashSelected() {
        guard let selected, !isBusy, !isRecording else { return }
        run(String(localized: "Move to Trash")) { [self] in
            let confirmed = await core.confirm(
                title: String(localized: "Move “\(selected.title)” to Trash?"),
                message: String(localized: "The recording, transcript, and AI notes will move to Trash."),
                symbol: "waveform", confirmTitle: String(localized: "Move to Trash"))
            guard confirmed, !Task.isCancelled, settings.notesEnabled else { return }
            playback.stop()
            let repository = repository
            try await Task.detached(priority: .utility) { try repository.trash(selected.id) }.value
            recordings.removeAll { $0.id == selected.id }
            pendingSaves.removeValue(forKey: selected.id)
            if selectedID == selected.id { select(nil) }
        }
    }

    func cancelProcessing() {
        guard canCancelProcessing else { return }
        task?.cancel()
    }

    func cancelGeneration() {
        if generating { task?.cancel() }
    }

    func stop() async {
        if let stopTask { await stopTask.value; return }
        stopping = true
        let shutdown = Task { [self] in
            let detail = detailTask
            cancelDetail()
            await detail?.value
            task?.cancel()
            await task?.value
            playback.stop()
            if let id = recordingID { _ = await finalizeRecording(id) }
            for record in Array(pendingSaves.values) {
                do { try await save(record) } catch { report(error.localizedDescription) }
            }
            selectedDetail = nil
            stopping = false
        }
        stopTask = shutdown
        await shutdown.value
        stopTask = nil
    }

    private func finalizeRecording(_ id: UUID, failure: String? = nil) async -> NoteRecording? {
        if let finalizationTask { return await finalizationTask.value }
        isFinalizing = true
        let finalization = Task { [self] () -> NoteRecording? in
            defer { recordingID = nil; startedAt = nil }
            var issue = failure
            do { try await capture.stop() } catch { issue = issue ?? error.localizedDescription }
            var record: NoteRecording
            do { record = try await readRecording(id) } catch { report(error.localizedDescription); return nil }
            do {
                record.duration = try await NoteAudioReader.inspect(try repository.audioURL(for: id))
                record.status = .ready
            } catch {
                issue = issue ?? error.localizedDescription
                record.status = .failed
            }
            record.failure = issue
            do { try await save(record) } catch { report(error.localizedDescription); return nil }
            if let issue { report(issue) }
            return record
        }
        finalizationTask = finalization
        let record = await finalization.value
        finalizationTask = nil
        isFinalizing = false
        return record
    }

    private func create(title: String) async throws -> NoteRecording {
        let repository = repository
        let record = try await Task.detached(priority: .utility) {
            try repository.create(id: UUID(), title: title, createdAt: Date())
        }.value
        cancelDetail()
        recordings.insert(record.metadata, at: 0)
        selectedID = record.id
        selectedDetail = record
        showsSummary = false
        return record
    }

    private func save(_ record: NoteRecording) async throws {
        if let index = recordings.firstIndex(where: { $0.id == record.id }) { recordings[index] = record.metadata }
        if selectedID == record.id {
            cancelDetail()
            selectedDetail = record
        }
        pendingSaves[record.id] = record
        let repository = repository
        try await Task.detached(priority: .utility) { try repository.save(record) }.value
        if pendingSaves[record.id] == record { pendingSaves.removeValue(forKey: record.id) }
    }

    private func readRecording(_ id: UUID, refreshing: Bool = false) async throws -> NoteRecording {
        if let pending = pendingSaves[id] { return pending }
        if !refreshing, let selectedDetail, selectedDetail.id == id { return selectedDetail }
        let repository = repository
        let worker = Task.detached(priority: .utility) {
            try Task.checkCancellation()
            let record = try repository.load(id)
            try Task.checkCancellation()
            return record
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private func cancelDetail() {
        detailGeneration = UUID()
        detailTask?.cancel()
        detailTask = nil
        isLoadingDetail = false
    }

    private func transcribe(_ original: NoteRecording) async throws {
        guard models.isInstalled(settings.dictationModel) else {
            throw AIProviderError.unavailable(String(localized: "Download a transcription model in Dictation Settings."))
        }
        guard !models.transcribing else { throw DictationModelStore.Failure.busy }
        var record = original
        let model = settings.dictationModel
        let language = settings.dictationLanguage
        let url = try repository.audioURL(for: record.id)
        record.duration = try await NoteAudioReader.inspect(url)
        record.status = .transcribing
        record.failure = nil
        try await save(record)
        var transcript: [String] = []
        do {
            let chunkDuration: TimeInterval = 60
            let count = max(1, Int(ceil(record.duration / chunkDuration)))
            for index in 0..<count {
                try Task.checkCancellation()
                activity = String(localized: "Transcribing recording… \(index + 1)/\(count)")
                let samples = try await NoteAudioReader.read(
                    url, offsetSeconds: Double(index) * chunkDuration, durationSeconds: chunkDuration)
                guard !samples.isEmpty else { continue }
                let text = try await models.transcribe(samples, model: model, language: language)
                try Task.checkCancellation()
                if !text.isEmpty { transcript.append(text) }
            }
            try Task.checkCancellation()
            guard settings.notesEnabled else { throw CancellationError() }
        } catch {
            record.status = original.transcript.isEmpty ? .ready : .transcribed
            record.failure = error is CancellationError
                ? String(localized: "Transcription stopped. Your recording is saved.")
                : error.localizedDescription
            try await save(record)
            throw error
        }
        record.transcript = transcript.joined(separator: "\n\n")
        record.status = .transcribed
        if record.transcript.isEmpty {
            record.failure = String(localized: "No speech was found. Your recording is saved.")
        }
        try await save(record)
    }

    private func run(_ label: String, operation: @escaping @MainActor () async throws -> Void) {
        guard task == nil, !stopping else { return }
        activity = label
        failure = nil
        task = Task { [weak self] in
            do { try await operation() } catch is CancellationError { } catch { self?.report(error.localizedDescription) }
            self?.activity = nil
            self?.task = nil
        }
    }

    private func report(_ message: String) {
        failure = message
        core.showMessage(message, tone: .danger)
    }
}
