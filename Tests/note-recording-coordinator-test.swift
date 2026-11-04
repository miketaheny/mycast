import Foundation

@main
@MainActor
struct NoteRecordingCoordinatorTests {
    private static var failures = 0

    static func main() async throws {
        try await testCanceledStartDoesNotOpenMicrophone()
        try await testFinalizationSurvivesCancellation()
        try await testPartialCaptureIsRetained()
        try await testTranscriptionPreservesPriorContent()
        try await testGenerationCancellationAndProvenance()
        try await testMetadataListingAndSelection()
        try await testIntentAuthorizationAndCancellation()
        try await testIntentCompletionMatchesCapture()
        try await testIntentStopAcknowledgesRevokedCommit()
        try await testIntentOpenRevalidatesPermission()
        try await testIntentOpenRefreshesSavedSource()
        try await testPrivateCloudConsentRevocation()
        print(failures == 0 ? "Recording coordinator tests passed" : "\(failures) tests failed")
        exit(failures == 0 ? 0 : 1)
    }

    private static func testCanceledStartDoesNotOpenMicrophone() async throws {
        let fixture = Fixture()
        defer { fixture.removeFiles() }
        let starts = NoteAudioCapture.startCount
        fixture.coordinator.startRecording()
        fixture.coordinator.cancelProcessing()
        await settle { !fixture.coordinator.isBusy }
        check("canceling before capture begins never opens the microphone", NoteAudioCapture.startCount == starts)
        let id = try require(fixture.coordinator.selectedID)
        check("canceled capture leaves an explicit saved state", try fixture.repository.load(id).status == .failed)
        await fixture.coordinator.stop()
    }

    private static func testFinalizationSurvivesCancellation() async throws {
        let fixture = Fixture()
        defer { fixture.removeFiles() }
        fixture.coordinator.startRecording()
        await settle { fixture.coordinator.isRecording && !fixture.coordinator.isBusy }
        let id = try require(fixture.coordinator.recordingID)
        let gate = FixtureGate()
        NoteAudioCapture.latest?.stopGate = gate
        fixture.coordinator.stopRecording()
        await settle { fixture.coordinator.isFinalizing && gate.waiters == 1 }
        check("finalization cannot be canceled through the progress control", !fixture.coordinator.canCancelProcessing)
        fixture.coordinator.cancelProcessing()
        var stopped = 0
        let first = Task { await fixture.coordinator.stop(); stopped += 1 }
        let second = Task { await fixture.coordinator.stop(); stopped += 1 }
        await Task.yield()
        await Task.yield()
        check("both teardown callers wait for capture finalization", stopped == 0)
        gate.release()
        await first.value
        await second.value
        let saved = try fixture.repository.load(id)
        check("canceling the owning operation still saves finalized capture", saved.status == .ready && saved.duration == 120)
        check("all teardown callers finish after saving", stopped == 2 && !fixture.coordinator.isRecording)
        check("finalized original remains on disk", try Data(contentsOf: fixture.repository.audioURL(for: id)) == Data([1, 2, 3]))
    }

    private static func testPartialCaptureIsRetained() async throws {
        let fixture = Fixture()
        defer { fixture.removeFiles() }
        fixture.coordinator.startRecording()
        await settle { fixture.coordinator.isRecording && !fixture.coordinator.isBusy }
        let id = try require(fixture.coordinator.recordingID)
        fixture.coordinator.select(nil)
        var source = try fixture.repository.load(id)
        source.personalNotes = "Retained written context"
        try fixture.repository.save(source)
        NoteAudioCapture.latest?.stopFails = true
        fixture.coordinator.stopRecording()
        await settle { !fixture.coordinator.isBusy && !fixture.coordinator.isRecording }
        let saved = try fixture.repository.load(id)
        check("a stop error still publishes retained audio", saved.status == .ready && saved.duration == 120)
        check("partial capture keeps its explicit failure", saved.failure != nil)
        check("finalizing an unselected recording preserves its full source", saved.personalNotes == source.personalNotes)
        check("partial capture does not remain an interrupted placeholder", saved.status != .recording)
        await fixture.coordinator.stop()
    }

    private static func testTranscriptionPreservesPriorContent() async throws {
        let fixture = Fixture()
        defer { fixture.removeFiles() }
        let baseline = try fixture.seed()
        fixture.coordinator.load()
        await settle { !fixture.coordinator.isBusy }
        fixture.coordinator.select(baseline.id)
        await settle { fixture.coordinator.selected?.id == baseline.id }
        fixture.models.installed = true
        fixture.models.results = ["Partial replacement", nil]
        fixture.coordinator.transcribeSelected()
        await settle { !fixture.coordinator.isBusy }
        let failed = try fixture.repository.load(baseline.id)
        check("a later chunk failure preserves the complete earlier transcript", failed.transcript == baseline.transcript)
        check("failed retranscription preserves summary provenance",
            failed.summary == baseline.summary && failed.summaryIsCurrent)
        fixture.models.results = ["New first passage", "New second passage"]
        fixture.coordinator.transcribeSelected()
        await settle { !fixture.coordinator.isBusy }
        let revised = try fixture.repository.load(baseline.id)
        check("successful retranscription includes all chunks", revised.transcript == "New first passage\n\nNew second passage")
        check("successful retranscription retains but invalidates prior summary",
            revised.summary == baseline.summary && !revised.summaryIsCurrent)
        fixture.coordinator.openAsNote()
        check("export never pairs the old summary with revised evidence",
            !fixture.core.notesCoordinator.source.contains(baseline.summary)
            && fixture.core.notesCoordinator.source.contains(revised.transcript))
        await fixture.coordinator.stop()
    }

    private static func testGenerationCancellationAndProvenance() async throws {
        let fixture = Fixture()
        defer { fixture.removeFiles() }
        let baseline = try fixture.seed()
        fixture.coordinator.load()
        await settle { !fixture.coordinator.isBusy }
        fixture.coordinator.select(baseline.id)
        await settle { fixture.coordinator.selected?.id == baseline.id }
        let gate = FixtureGate()
        NoteGenerationService.gate = gate
        fixture.coordinator.generateNotes()
        await settle { gate.waiters == 1 }
        fixture.coordinator.cancelGeneration()
        gate.release()
        await settle { !fixture.coordinator.isBusy }
        let canceled = try fixture.repository.load(baseline.id)
        check("canceling generation retains the prior saved summary",
            canceled.summary == baseline.summary && canceled.summaryIsCurrent)
        check("canceling generation persists a retryable state", canceled.status == .transcribed && canceled.failure != nil)
        NoteGenerationService.gate = nil
        fixture.coordinator.includesOpenNote = true
        fixture.core.notesStore.source = "Personal context"
        fixture.coordinator.generateNotes()
        await settle { !fixture.coordinator.isBusy }
        let generated = try fixture.repository.load(baseline.id)
        check("completed generation records its exact transcript",
            generated.summaryIsCurrent && generated.summaryTranscript == baseline.transcript)
        check("completed generation records opted-in notes", generated.personalNotes == "Personal context")
        await fixture.coordinator.stop()
    }

    private static func testMetadataListingAndSelection() async throws {
        let fixture = Fixture()
        defer { fixture.removeFiles() }
        let first = try fixture.seed()
        let second = try fixture.seed(title: "Second recording", transcript: "Different source content")
        fixture.coordinator.load()
        await settle { !fixture.coordinator.isBusy }
        check("the retained library contains metadata only", fixture.coordinator.recordings.allSatisfy {
            $0.transcript.isEmpty && $0.personalNotes.isEmpty && $0.summary.isEmpty && $0.summaryTranscript.isEmpty
        })
        fixture.coordinator.select(first.id)
        fixture.coordinator.select(second.id)
        await settle { fixture.coordinator.selected?.id == second.id }
        check("rapid navigation applies only the requested detail", fixture.coordinator.selected?.transcript == second.transcript)
        fixture.coordinator.searchQuery = "Different source content"
        check("library search does not load or retain transcript bodies", fixture.coordinator.visibleRecordings.isEmpty)
        fixture.coordinator.searchQuery = "Second"
        check("library search matches titles", fixture.coordinator.visibleRecordings.map(\.id) == [second.id])
        fixture.coordinator.select(first.id)
        fixture.coordinator.select(nil)
        try await Task.sleep(for: .milliseconds(30))
        check("clearing selection cancels pending detail application", fixture.coordinator.selected == nil
            && !fixture.coordinator.isLoadingDetail)
        check("detail navigation does not fill library rows with bodies", fixture.coordinator.recordings.allSatisfy {
            $0.transcript.isEmpty && $0.summary.isEmpty && $0.personalNotes.isEmpty && $0.summaryTranscript.isEmpty
        })
        await fixture.coordinator.stop()
    }

    private static func testIntentAuthorizationAndCancellation() async throws {
        let fixture = Fixture()
        defer { fixture.removeFiles() }
        let starts = NoteAudioCapture.startCount
        do {
            _ = try await fixture.coordinator.startRecording(permitsAction: { false })
            check("an unauthorized intent cannot start capture", false)
        } catch {
            check("authorization failure never opens capture or creates a recording",
                NoteAudioCapture.startCount == starts && fixture.coordinator.recordings.isEmpty)
        }

        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await fixture.coordinator.startRecording(permitsAction: { true })
        }
        do {
            _ = try await cancelled.value
            check("a cancelled start intent cannot report success", false)
        } catch is CancellationError {
            check("a cancelled start intent never opens the microphone", NoteAudioCapture.startCount == starts)
        }
        check("a cancelled start leaves no active capture", !fixture.coordinator.isRecording && !fixture.coordinator.isBusy)

        var authorizationChecks = 0
        do {
            _ = try await fixture.coordinator.startRecording {
                authorizationChecks += 1
                return authorizationChecks == 1
            }
            check("revocation during recording creation prevents capture", false)
        } catch is CancellationError {
            check("start revalidates authorization immediately before capture",
                authorizationChecks == 2 && NoteAudioCapture.startCount == starts)
        }
        await fixture.coordinator.stop()
    }

    private static func testIntentCompletionMatchesCapture() async throws {
        let fixture = Fixture()
        defer { fixture.removeFiles() }
        let startGate = FixtureGate()
        _ = fixture.coordinator
        NoteAudioCapture.latest?.startGate = startGate
        var startReturned = false
        let starting = Task {
            let record = try await fixture.coordinator.startRecording(permitsAction: { true })
            startReturned = true
            return record
        }
        await settle { startGate.waiters == 1 }
        check("the start intent waits for actual capture readiness",
            !startReturned && fixture.coordinator.isBusy && !fixture.coordinator.isRecording)
        startGate.release()
        let started = try await starting.value
        check("successful start returns the active recording identity",
            startReturned && fixture.coordinator.recordingID == started.id && !fixture.coordinator.isBusy)

        do {
            _ = try await fixture.coordinator.stopRecording(permitsAction: { false })
            check("an unauthorized stop cannot report success", false)
        } catch {
            check("a denied stop leaves the active recording alone", fixture.coordinator.recordingID == started.id)
        }

        let stopGate = FixtureGate()
        NoteAudioCapture.latest?.stopGate = stopGate
        var stopReturned = false
        let stopping = Task {
            let record = try await fixture.coordinator.stopRecording(permitsAction: { true })
            stopReturned = true
            return record
        }
        await settle { stopGate.waiters == 1 }
        check("the stop intent waits until capture is finalized", !stopReturned && fixture.coordinator.isFinalizing)
        stopGate.release()
        let stopped = try await stopping.value
        check("successful stop returns finalized saved metadata",
            try stopReturned && stopped.id == started.id && stopped.status == .ready && stopped.duration == 120
                && fixture.repository.load(stopped.id) == stopped && !fixture.coordinator.isRecording)
        await fixture.coordinator.stop()
    }

    private static func testPrivateCloudConsentRevocation() async throws {
        let fixture = Fixture()
        defer { fixture.removeFiles() }
        let baseline = try fixture.seed()
        fixture.core.aiSettings.defaultModel = .privateCloudCompute
        try await fixture.coordinator.openRecording(baseline.id)
        let gate = FixtureGate()
        NoteGenerationService.gate = gate
        defer { NoteGenerationService.gate = nil }
        fixture.coordinator.generateNotes()
        await settle { gate.waiters == 1 }
        fixture.core.aiSettings.privateCloudRevision += 1
        gate.release()
        await settle { !fixture.coordinator.isBusy }
        let saved = try fixture.repository.load(baseline.id)
        check("PCC consent revocation rejects the late generated summary",
            saved.summary == baseline.summary && saved.summaryIsCurrent && saved.failure != nil)
        check("canceled PCC work does not invite an automatic cloud retry", !fixture.coordinator.canRetryPrivateCloud)
        await fixture.coordinator.stop()
    }

    private static func testIntentStopAcknowledgesRevokedCommit() async throws {
        let fixture = Fixture()
        defer { fixture.removeFiles() }
        let record = try await fixture.coordinator.startRecording(permitsAction: { true })
        let gate = FixtureGate()
        NoteAudioCapture.latest?.stopGate = gate
        var allowed = true
        let operation = Task { try await fixture.coordinator.stopRecording { allowed } }
        await settle { gate.waiters == 1 }
        allowed = false
        operation.cancel()
        gate.release()
        let stopped = try await operation.value
        check("a committed stop is acknowledged despite late cancellation or revocation",
            try stopped.id == record.id && fixture.repository.load(stopped.id).status == .ready)
        check("revoked stop does not start further processing", !fixture.coordinator.isBusy)
        await fixture.coordinator.stop()
    }

    private static func testIntentOpenRevalidatesPermission() async throws {
        let fixture = Fixture()
        defer { fixture.removeFiles() }
        let record = try fixture.seed()
        var checks = 0
        do {
            try await fixture.coordinator.openRecording(record.id) {
                checks += 1
                return checks == 1
            }
            check("an open revoked while reading cannot succeed", false)
        } catch is CancellationError {
            check("revoked opening leaves the selected recording unchanged", fixture.coordinator.selectedID == nil)
        }
        await fixture.coordinator.stop()
    }

    private static func testIntentOpenRefreshesSavedSource() async throws {
        let fixture = Fixture()
        defer { fixture.removeFiles() }
        var record = try fixture.seed()
        try await fixture.coordinator.openRecording(record.id)
        record.transcript = "Updated saved transcript"
        try fixture.repository.save(record)
        try await fixture.coordinator.openRecording(record.id)
        check("opening an already selected recording resolves current saved content",
            fixture.coordinator.selected?.transcript == record.transcript)
        try FileManager.default.removeItem(at: fixture.repository.directory)
        do {
            try await fixture.coordinator.openRecording(record.id)
            check("a deleted recording cannot open from cached detail", false)
        } catch {
            check("a deleted recording fails clearly", true)
        }
        await fixture.coordinator.stop()
    }

    private static func settle(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<300 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        check("operation completed within the fixture deadline", condition())
    }

    private static func require<Value>(_ value: Value?) throws -> Value {
        guard let value else { throw FixtureError.failed }
        return value
    }

    private static func check(_ message: String, _ condition: @autoclosure () throws -> Bool) {
        do { if try condition() { return } } catch { print("FAIL: \(message) (\(error))"); failures += 1; return }
        print("FAIL: \(message)")
        failures += 1
    }

    @MainActor
    private final class Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinycast-recording-flow-\(UUID())")
        let core = AppCore()
        let settings = AppSettings()
        let models = DictationModelStore()
        lazy var repository = NoteRecordingRepository(directory: directory)
        lazy var coordinator = NoteRecordingCoordinator(repository: repository, settings: settings, models: models, core: core)

        func seed(title: String = "Meeting", transcript: String = "Original transcript") throws -> NoteRecording {
            var record = try repository.create(id: UUID(), title: title, createdAt: Date())
            record.transcript = transcript
            record.summary = "Original saved summary"
            record.summaryTranscript = record.transcript
            record.status = .transcribed
            try repository.save(record)
            try Data([1, 2, 3]).write(to: repository.audioURL(for: record.id))
            return record
        }

        func removeFiles() { try? FileManager.default.removeItem(at: directory) }
    }
}

private enum FixtureError: Error { case failed }

@MainActor
final class FixtureGate {
    private var continuations: [CheckedContinuation<Void, Never>] = []
    var waiters: Int { continuations.count }
    func wait() async { await withCheckedContinuation { continuations.append($0) } }
    func release() {
        let waiting = continuations
        continuations.removeAll()
        for continuation in waiting { continuation.resume() }
    }
}

@MainActor
final class NoteAudioCapture {
    static weak var latest: NoteAudioCapture?
    static var startCount = 0
    var onFailure: ((String) -> Void)?
    var startGate: FixtureGate?
    var stopGate: FixtureGate?
    var stopFails = false
    init() { Self.latest = self }
    func start(to url: URL, microphoneID: String?) async throws {
        Self.startCount += 1
        await startGate?.wait()
        startGate = nil
        try Data([1, 2, 3]).write(to: url)
    }
    func stop() async throws {
        await stopGate?.wait()
        stopGate = nil
        if stopFails { throw FixtureError.failed }
    }
}

enum NoteAudioReader {
    static func inspect(_ url: URL) async throws -> TimeInterval {
        try Task.checkCancellation()
        guard FileManager.default.fileExists(atPath: url.path) else { throw FixtureError.failed }
        return 120
    }
    static func read(_ url: URL, offsetSeconds: TimeInterval, durationSeconds: TimeInterval) async throws -> [Float] { [0.1] }
    static func importAudio(from source: URL, to destination: URL) async throws -> TimeInterval { 120 }
}

@MainActor
final class NoteAudioPlayback {
    var onFailure: ((String) -> Void)?
    func toggle(_ url: URL) throws {}
    func stop() {}
}

@MainActor
final class DictationModelStore {
    enum Failure: Error { case busy }
    var installed = false
    var transcribing = false
    var results: [String?] = []
    func isInstalled(_ model: String) -> Bool { installed }
    func transcribe(_ samples: [Float], model: String, language: String) async throws -> String {
        guard !results.isEmpty, let next = results.removeFirst() else { throw FixtureError.failed }
        return next
    }
}

@MainActor
final class AppSettings {
    var notesEnabled = true
    var aiEnabled = true
    var dictationMicrophone: String?
    var dictationModel = "fixture"
    var dictationLanguage = "en"
}

enum FixtureSelection: Equatable {
    case appleIntelligence, privateCloudCompute, appleAutomatic
    var isOnDevice: Bool { self == .appleIntelligence }
    var isPrivateCloud: Bool { self == .privateCloudCompute }
    var appleRouteTitle: String { "fixture" }
    var model: String { "fixture" }
}

typealias AIModelSelection = FixtureSelection

struct AIMessage {
    enum Role { case user }
    let role: Role
    let text: String
}

struct AIRequest {
    let instructions: String
    let messages: [AIMessage]
}

enum AppleAIRoutingPolicy {
    enum Workload { case recordingNotes }
    static func unavailability(for selection: FixtureSelection, workload: Workload) -> String? { nil }
    static func chunkByteLimit(for selection: FixtureSelection) -> Int { selection.isPrivateCloud ? 24_000 : 3_000 }
    static func extractionOutputTokens(for selection: FixtureSelection) -> Int { 512 }
    static func synthesisOutputTokens(for selection: FixtureSelection) -> Int { 1_024 }
}

@MainActor
final class FixtureAISettings {
    var defaultModel: FixtureSelection? = .appleIntelligence
    var privateCloudRevision = 0
}

@MainActor
final class FixtureNotesStore {
    var source = ""
    var activeID: String? = "Fixture.md"
}

@MainActor
final class FixtureNotesCoordinator {
    var source = ""
    func openGeneratedNote(title: String, source: String) { self.source = source }
}

@MainActor
final class AppCore {
    enum Tone { case danger }
    let aiSettings = FixtureAISettings()
    let notesStore = FixtureNotesStore()
    let notesCoordinator = FixtureNotesCoordinator()
    let settingsCoordinator = FixtureSettingsCoordinator()
    let chatGPTSubscription = 0
    let installedAI = 0
    func showMessage(_ message: String, tone: Tone) {}
    func confirm(title: String, message: String, symbol: String, confirmTitle: String) async -> Bool { false }
}

enum FixtureSettingsTab { case dictation, ai }

@MainActor
final class FixtureSettingsCoordinator {
    func showSettings(tab: FixtureSettingsTab) {}
}

enum AIProviderError: Error { case unavailable(String) }

protocol AIProvider {}
struct FixtureProvider: AIProvider {}

@MainActor
enum AIProviderFactory {
    enum Guardrails { case permissiveContentTransformations }
    static func make(
        selection: FixtureSelection, settings: FixtureAISettings, subscription: Int,
        installedAI: Int, guardrails: Guardrails, workload: AppleAIRoutingPolicy.Workload
    ) throws -> FixtureProvider { FixtureProvider() }
    static func resolveAppleSelection(
        selection: FixtureSelection, request: AIRequest, settings: FixtureAISettings,
        workload: AppleAIRoutingPolicy.Workload
    ) async throws -> FixtureSelection { selection == .appleAutomatic ? .privateCloudCompute : selection }
}

@MainActor
enum NoteGenerationService {
    static var gate: FixtureGate?
    static func generate(
        transcript: String, notes: String, provider: any AIProvider,
        chunkByteLimit: Int = 3_000,
        extractionOutputTokens: Int = 512, synthesisOutputTokens: Int = 1_024,
        onProgress: @MainActor @Sendable (Int, Int) -> Void
    ) async throws -> String {
        await gate?.wait()
        try Task.checkCancellation()
        onProgress(1, 1)
        return "Generated summary"
    }
}

enum AppLauncher { static func showInFinder(_ url: URL) {} }
