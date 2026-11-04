import Foundation

@MainActor
final class SiriContentService {
    private unowned let core: AppCore
    private var recordingStartedBySiri: UUID?
    private var shutdownTask: Task<Void, Never>?

    init(core: AppCore) { self.core = core }

    func revoke(_ categories: Set<SiriCategory>) {
        guard categories.contains(.recordings), let id = recordingStartedBySiri,
            core.noteRecordings.recordingID == id, shutdownTask == nil
        else { return }
        shutdownTask = Task { [weak self] in
            guard let self else { return }
            await core.noteRecordings.stop()
            recordingStartedBySiri = nil
            shutdownTask = nil
        }
    }

    func records(_ kind: SiriRecordKind) async throws -> [SiriRecord] {
        guard core.siri.allows(kind.category) else { throw SiriFailure.disabled }
        switch kind {
        case .note:
            let documents = try await core.notesStore.readOnlyDocuments()
            return try documents.map { summary, document in
                SiriRecord(
                    id: try noteIdentifier(document.id), kind: .note, title: summary.displayTitle,
                    text: document.source, modifiedAt: summary.modifiedAt)
            }
        case .clip:
            return try await core.clipIntelligence.records()
        case .recording:
            return try await core.noteRecordings.readOnlyRecordings().map(recordingRecord)
        case .application, .quicklink, .windowLayout, .appleShortcut:
            return []
        }
    }

    func perform(_ action: SiriAction) async throws -> SiriActionResult {
        try Task.checkCancellation()
        guard core.siri.allows(action.category) else { throw SiriFailure.disabled }
        switch action {
        case .open(let kind, let id): return try await open(kind: kind, id: id)
        case .createNote(let title, let text):
            let record = try await createNote(title: title, text: text, category: .notes)
            return SiriActionResult(message: String(localized: "Note created."), record: record, didCommit: true)
        case .saveClip(let title, let text):
            return try await core.clipIntelligence.save(title: title, text: text, collection: "")
        case .summarize(let kind, let id): return try await summarize(kind: kind, id: id)
        case .startRecording:
            let recording = try await core.noteRecordings.startRecording { core.siri.allows(.recordings) }
            recordingStartedBySiri = recording.id
            return SiriActionResult(
                message: String(localized: "Recording started."), record: recordingRecord(recording), didCommit: true)
        case .stopRecording:
            let recording = try await core.noteRecordings.stopRecording { core.siri.allows(.recordings) }
            if recordingStartedBySiri == recording.id { recordingStartedBySiri = nil }
            let message = core.noteRecordings.isBusy
                ? String(localized: "Recording saved. Transcription is processing in Mycast.")
                : String(localized: "Recording saved.")
            return SiriActionResult(message: message, record: recordingRecord(recording), didCommit: true)
        case .readTranscript(let id):
            let record = try await find(kind: .recording, id: id)
            return SiriActionResult(message: String(localized: "Recording transcript."), record: record, text: record.text)
        case .generateRecap(let id): return try await summarize(kind: .recording, id: id)
        case .openQuicklink, .placeWindow, .runLayout, .runShortcut:
            throw SiriFailure.unavailable
        }
    }

    func noteIdentifier(_ id: NoteID) throws -> String {
        try noteIdentifier(id, directory: core.notesStore.notesDirectory)
    }

    private func noteIdentifier(_ id: NoteID, directory: URL) throws -> String {
        let folder = directory.standardizedFileURL.absoluteString
        return try JSONEncoder().encode([folder, id.rawValue]).base64EncodedString()
    }

    private func noteID(_ identifier: String) throws -> NoteID {
        guard let data = Data(base64Encoded: identifier),
            let parts = try? JSONDecoder().decode([String].self, from: data), parts.count == 2,
            parts[0] == core.notesStore.notesDirectory.standardizedFileURL.absoluteString,
            !parts[1].isEmpty, !parts[1].contains("/")
        else { throw SiriFailure.staleReference }
        return NoteID(rawValue: parts[1])
    }

    private func find(kind: SiriRecordKind, id: String) async throws -> SiriRecord {
        guard let record = try await records(kind).first(where: { $0.id == id }) else {
            throw SiriFailure.staleReference
        }
        try Task.checkCancellation()
        guard core.siri.allows(kind.category) else { throw SiriFailure.disabled }
        return record
    }

    private func open(kind: SiriRecordKind, id: String) async throws -> SiriActionResult {
        let record = try await find(kind: kind, id: id)
        switch kind {
        case .note:
            let opened = await core.notesCoordinator.openNote(try noteID(id)) { core.siri.allows(.notes) }
            guard opened else { throw SiriFailure.unavailable }
        case .clip:
            guard let uuid = UUID(uuidString: id) else { throw SiriFailure.staleReference }
            try await core.savedClips.reload()
            _ = try await core.clipIntelligence.requireAllowed(uuid)
            try core.clipCoordinator.preview(uuid)
        case .recording:
            guard let uuid = UUID(uuidString: id) else { throw SiriFailure.staleReference }
            try await core.notesCoordinator.showRecording(uuid) { core.siri.allows(.recordings) }
        case .application, .quicklink, .windowLayout, .appleShortcut:
            throw SiriFailure.unavailable
        }
        return SiriActionResult(message: String(localized: "Opened in Mycast."), record: record)
    }

    private func createNote(
        title: String, text: String, category: SiriCategory,
        permitsApply: @MainActor () -> Bool = { true }
    ) async throws -> SiriRecord {
        guard core.settings.notesEnabled, core.siri.allows(category) else { throw SiriFailure.disabled }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let creation = await core.notesCoordinator.createNote(
            title: title.isEmpty ? String(localized: "Untitled") : title, text: text,
            permitsApply: { self.core.siri.allows(category) && permitsApply() })
        else { throw SiriFailure.unavailable }
        let id = creation.document.id
        let savedTitle = URL(fileURLWithPath: id.rawValue).deletingPathExtension().lastPathComponent
        return SiriRecord(
            id: try noteIdentifier(id, directory: creation.directory), kind: .note,
            title: savedTitle, text: creation.document.source)
    }

    private func summarize(kind: SiriRecordKind, id: String) async throws -> SiriActionResult {
        if kind == .clip {
            let record = try await find(kind: .clip, id: id)
            let summary = try await core.clipIntelligence.summarize(
                id: record.scopedID(bundleIdentifier: core.siri.bundleIdentifier))
            return SiriActionResult(message: String(localized: "Saved clip summary."), record: record, text: summary)
        }
        guard kind.isContent, core.settings.aiEnabled, core.settings.notesEnabled else { throw SiriFailure.unavailable }
        let source = try await find(kind: kind, id: id)
        let destination = core.notesStore.notesDirectory
        let selected = core.aiSettings.defaultModel
        let selection = selected ?? .appleIntelligence
        let revision = core.aiSettings.privateCloudRevision
        let request = AIRequest(
            instructions: NoteGenerationPolicy.synthesisInstructions,
            messages: [AIMessage(role: .user, text: try NoteGenerationPolicy.source(transcript: source.text, notes: ""))])
        let resolved = try await AIProviderFactory.resolveAppleSelection(
            selection: selection, request: request, settings: core.aiSettings,
            workload: kind == .recording ? .recordingNotes : .textTransformation)
        guard core.siri.allows(kind.category) else { throw SiriFailure.disabled }
        let provider = try AIProviderFactory.make(
            selection: resolved, settings: core.aiSettings, subscription: core.chatGPTSubscription,
            installedAI: core.installedAI, guardrails: .permissiveContentTransformations,
            workload: kind == .recording ? .recordingNotes : .textTransformation)
        core.showMessage(String(localized: "AI provider: \(resolved.appleRouteTitle)"))
        let summary = try await NoteGenerationService.generate(
            transcript: source.text, provider: provider,
            chunkByteLimit: AppleAIRoutingPolicy.chunkByteLimit(for: resolved),
            extractionOutputTokens: AppleAIRoutingPolicy.extractionOutputTokens(for: resolved),
            synthesisOutputTokens: AppleAIRoutingPolicy.synthesisOutputTokens(for: resolved))
        try Task.checkCancellation()
        guard core.settings.aiEnabled, core.siri.allows(kind.category), core.aiSettings.defaultModel == selected,
            !resolved.isPrivateCloud || core.aiSettings.privateCloudRevision == revision
        else { throw CancellationError() }
        guard try await find(kind: kind, id: id) == source else { throw SiriFailure.staleReference }
        guard core.notesStore.notesDirectory == destination else { throw SiriFailure.staleReference }
        let draftID = core.notesStore.activeID
        let draftSource = core.notesStore.source
        let title = String(localized: "Summary of \(source.title)")
        let provenance = String(localized: "Generated with \(resolved.model).")
        let draft = try await createNote(title: title, text: summary + "\n\n---\n" + provenance, category: kind.category) {
            core.settings.aiEnabled && core.aiSettings.defaultModel == selected
                && (!resolved.isPrivateCloud || core.aiSettings.privateCloudRevision == revision)
                && core.notesStore.notesDirectory == destination && core.notesStore.activeID == draftID
                && core.notesStore.source == draftSource
        }
        return SiriActionResult(
            message: String(localized: "Summary draft created for review."),
            record: core.siri.allows(.notes) ? draft : nil, text: summary, didCommit: true)
    }

    private func recordingRecord(_ recording: NoteRecording) -> SiriRecord {
        SiriRecord(id: recording.id.uuidString, kind: .recording, title: recording.title,
                   text: recording.transcript, modifiedAt: recording.createdAt)
    }
}
