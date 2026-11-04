import Foundation

@main
@MainActor
struct NoteRecordingTests {
    private static var failures = 0

    static func main() throws {
        try testRoundTripAndRecovery()
        try testInvalidLocations()
        try testInvalidManifests()
        try testTrashPreservesOtherRecordings()
        print(failures == 0 ? "Note recording tests passed" : "\(failures) tests failed")
        exit(failures == 0 ? 0 : 1)
    }

    private static func testRoundTripAndRecovery() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = NoteRecordingRepository(directory: root)
        check("listing an unused library has no side effects", try repository.list().isEmpty)
        check("listing does not create the directory", !FileManager.default.fileExists(atPath: root.path))
        let first = try repository.create(
            id: UUID(), title: "../Meeting / café", createdAt: Date(timeIntervalSince1970: 10))
        var second = try repository.create(
            id: UUID(), title: "Second", createdAt: Date(timeIntervalSince1970: 20))
        let audio = Data([0, 1, 2, 3, 4, 5])
        try audio.write(to: repository.audioURL(for: second.id))
        second.duration = 123.5
        second.personalNotes = "My **original** notes"
        second.transcript = "The team agreed to follow up on Friday."
        second.summary = "- Follow up Friday."
        second.summaryTranscript = second.transcript
        second.status = .generating
        try repository.save(second)
        check("source and generated fields round-trip", try repository.load(second.id) == second)
        let metadata = try repository.listMetadata()
        check("metadata lists preserve ordering and status", metadata.map(\.id) == [second.id, first.id]
            && metadata.first?.status == second.status)
        check("metadata lists retain no recording content", metadata.allSatisfy {
            $0.transcript.isEmpty && $0.summary.isEmpty && $0.personalNotes.isEmpty && $0.summaryTranscript.isEmpty
        })
        check("listing metadata never strips persisted content", try repository.load(second.id) == second)
        check("summary provenance survives persistence", try repository.load(second.id).summaryIsCurrent)
        var revised = second
        revised.transcript = "The team agreed to follow up on Monday."
        check("retranscription makes the prior summary stale", !revised.summaryIsCurrent)
        check("stale summary remains available for review", revised.summary == second.summary)
        check("an empty summary is never current", !first.summaryIsCurrent)
        check("titles never form filesystem paths", try repository.load(first.id).title == "../Meeting / café")
        check("recordings list newest first", try repository.list().map(\.id) == [second.id, first.id])
        check("ordinary refresh preserves active work", try repository.list().first?.status == .generating)
        let recovered = try repository.list(recoverInterrupted: true)
        let saved = try repository.load(second.id)
        check("interrupted generation becomes retryable", saved.status == .transcribed && saved.failure != nil)
        check("interrupted capture becomes ready", recovered.last?.status == .ready)
        check("recovery preserves source and saved output", saved.transcript == second.transcript
            && saved.personalNotes == second.personalNotes && saved.summary == second.summary)
        check("recovery preserves original audio bytes", try Data(contentsOf: repository.audioURL(for: second.id)) == audio)
        check("recovery is idempotent", try repository.list(recoverInterrupted: true) == recovered)
        check("metadata recovery retains durable content",
            try repository.listMetadata(recoverInterrupted: true) == recovered.map(\.metadata)
                && repository.load(second.id).transcript == second.transcript)
        expectFailure("duplicate identities never overwrite") {
            _ = try repository.create(id: second.id, title: "Replacement", createdAt: Date())
        }
        check("duplicate creation preserves existing manifest", try repository.load(second.id) == saved)
        var failed = saved
        failed.status = .failed
        failed.failure = "Model unavailable"
        try repository.save(failed)
        check("failed processing retains prior output", try repository.load(second.id).summary == second.summary)
        check("failed processing retains audio", try Data(contentsOf: repository.audioURL(for: second.id)) == audio)
    }

    private static func testInvalidLocations() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("Recordings")
        let repository = NoteRecordingRepository(directory: directory)
        let recording = try repository.create(id: UUID(), title: "Meeting", createdAt: Date())
        let outside = root.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let otherID = UUID()
        let linkedBundle = directory.appendingPathComponent(otherID.uuidString.lowercased())
        try FileManager.default.createSymbolicLink(at: linkedBundle, withDestinationURL: outside)
        expectFailure("symbolic-link bundles are rejected") { _ = try repository.audioURL(for: otherID) }
        expectFailure("symbolic-link bundles cannot be trashed") { try repository.trash(otherID) }
        let external = outside.appendingPathComponent("audio.caf")
        let original = Data("external audio".utf8)
        try original.write(to: external)
        let audio = try repository.audioURL(for: recording.id)
        try FileManager.default.createSymbolicLink(at: audio, withDestinationURL: external)
        expectFailure("symbolic-link audio is rejected") { _ = try repository.audioURL(for: recording.id) }
        expectFailure("saving cannot authorize linked audio") { try repository.save(recording) }
        check("outside audio remains untouched", try Data(contentsOf: external) == original)
        let linkedRoot = root.appendingPathComponent("Linked")
        try FileManager.default.createSymbolicLink(at: linkedRoot, withDestinationURL: directory)
        let linkedRepository = NoteRecordingRepository(directory: linkedRoot)
        expectFailure("symbolic-link library roots are rejected") { _ = try linkedRepository.list() }
        let remote = NoteRecordingRepository(directory: URL(string: "https://example.invalid/recordings")!)
        expectFailure("non-file library roots are rejected") {
            _ = try remote.create(id: UUID(), title: "No", createdAt: Date())
        }
    }

    private static func testInvalidManifests() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = NoteRecordingRepository(directory: root)
        var recording = try repository.create(id: UUID(), title: "Meeting", createdAt: Date())
        let manifest = root.appendingPathComponent(recording.id.uuidString.lowercased())
            .appendingPathComponent("recording.json")
        let original = try Data(contentsOf: manifest)
        recording.duration = -.infinity
        expectFailure("non-finite durations cannot be persisted") { try repository.save(recording) }
        check("invalid updates preserve the manifest", try Data(contentsOf: manifest) == original)
        let wrongIdentity = NoteRecording(id: UUID(), createdAt: Date(), title: "Wrong")
        try JSONEncoder().encode(wrongIdentity).write(to: manifest, options: .atomic)
        expectFailure("manifest identity must match its bundle") { _ = try repository.load(recording.id) }
        try original.write(to: manifest, options: .atomic)
        let outside = root.appendingPathComponent("external.json")
        try original.write(to: outside)
        try FileManager.default.removeItem(at: manifest)
        try FileManager.default.createSymbolicLink(at: manifest, withDestinationURL: outside)
        expectFailure("symbolic-link manifests are rejected") { _ = try repository.load(recording.id) }
        expectFailure("symbolic-link manifests cannot be replaced") { try repository.save(recording) }
        check("outside manifest remains untouched", try Data(contentsOf: outside) == original)
    }

    private static func testTrashPreservesOtherRecordings() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let trash = root.appendingPathComponent("Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let repository = NoteRecordingRepository(
            directory: root.appendingPathComponent("Recordings"),
            trashOperation: { url in
                try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent))
            })
        let first = try repository.create(id: UUID(), title: "First", createdAt: Date())
        let second = try repository.create(id: UUID(), title: "Second", createdAt: Date())
        let bytes = Data("retained recording".utf8)
        try bytes.write(to: repository.audioURL(for: first.id))
        try repository.trash(first.id)
        check("trash removes only the selected bundle", try repository.list().map(\.id) == [second.id])
        let trashedAudio = trash.appendingPathComponent(first.id.uuidString.lowercased()).appendingPathComponent("audio.caf")
        check("trash retains the original audio for system recovery", try Data(contentsOf: trashedAudio) == bytes)
    }

    private static func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("tinycast-recordings-\(UUID())")
    }

    private static func expectFailure(_ message: String, _ operation: () throws -> Void) {
        do { try operation(); check(message, false) } catch {}
    }

    private static func check(_ message: String, _ condition: @autoclosure () throws -> Bool) {
        do {
            if try condition() { return }
        } catch {
            print("FAIL: \(message) (\(error))")
            failures += 1
            return
        }
        print("FAIL: \(message)")
        failures += 1
    }
}
