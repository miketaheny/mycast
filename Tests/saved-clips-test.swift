import Foundation

@main
@MainActor
struct SavedClipTests {
    static var failures = 0
    static var passes = 0
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func main() async {
        searchAndLinks()
        do {
            try await persistenceAndLifecycle()
            try await rejectedWritesPreserveData()
            try await corruptLibraryIsPreserved()
            try await brokenLibrarySymlinkIsPreserved()
            try await attachmentsAreOwnedAndBounded()
            try await cancellationAndPathSafety()
        } catch {
            expect(false, "unexpected error: \(error)")
        }
        print("\(passes)/\(passes + failures) passed")
        if failures > 0 { exit(1) }
    }

    static func makeClip(_ text: String, title: String = "", id: UUID = UUID()) -> SavedClip {
        SavedClip(id: id, title: title, text: text, createdAt: now, updatedAt: now)
    }

    static func searchAndLinks() {
        var article = makeClip("https://Example.com/learn?q=swift#intro", title: "Café guide")
        article.tags = ["Swift", "Apple"]
        article.notes = "Concurrency reading"
        article.collection = "Development"
        var note = makeClip("A deliberately saved idea", title: "Idea")
        note.isFavorite = true
        var discarded = makeClip("Archived idea")
        discarded.trashedAt = now
        let clips = [article, discarded, note]
        expect(SavedClip.matching(clips, query: "").map(\.id) == [note.id, article.id], "favorites first, Trash excluded")
        expect(
            SavedClip.matching(clips, query: "cafe swift concurrency").map(\.id) == [article.id],
            "folded AND search spans fields")
        expect(SavedClip.matching(clips, query: "missing").isEmpty, "unknown query has no hits")
        expect(SavedClip.matching(clips, query: "", filter: .favorites).map(\.id) == [note.id], "favorites filter")
        expect(
            SavedClip.matching(clips, query: "idea", filter: .trash).map(\.id) == [discarded.id],
            "Trash searches its own records")
        expect(
            SavedClip.matching(clips, query: "", collection: "development").map(\.id) == [article.id],
            "collection matching folds case")
        expect(
            SavedClip.normalizedTags([" Swift ", "swift", "#Apple", "", "café", "cafe"]) == ["Swift", "Apple", "café"],
            "tags trim and deduplicate")
        expect(article.linkURL != nil, "whole HTTPS link opens")
        expect(SavedClip.linkURL(in: " http://localhost:8080/a ") != nil, "HTTP and port supported")
        for value in [
            "https://", "javascript:alert(1)", "file:///tmp/a", "https://user:secret@example.com",
            "https://user@example.com", "read https://example.com", "https://example.com\nmore", "https://example.com/a b"
        ] {
            expect(SavedClip.linkURL(in: value) == nil, "unsafe or partial URL is plain text: \(value)")
        }
        expect(makeClip("HTTPS://Example.com:443#x").duplicateKey == makeClip("https://example.com/").duplicateKey, "safe URL canonicalization")
        expect(makeClip("https://example.com/?a=1").duplicateKey != makeClip("https://example.com/?a=2").duplicateKey, "different queries remain distinct")
        expect(SavedClip.suggestedTitle(text: "\n  First line\nSecond") == "First line", "text title uses first nonempty line")
        expect(SavedClip.suggestedTitle(text: "https://example.com/path") == "example.com", "link title uses host")
        expect(SavedClip.suggestedTitle(text: "", filename: "paper.pdf") == "paper.pdf", "attachment title uses filename")
    }

    static func persistenceAndLifecycle() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SavedClipStore(root: root)
        expect(!store.isLoaded, "store starts lazy")
        let draft = makeClip("  Keep whitespace\n", title: "")
        let saved = try await store.save(draft, replacing: nil)
        expect(store.isLoaded && !store.isBusy, "first save loads automatically")
        expect(saved.text == draft.text, "saved content remains verbatim")
        expect(saved.title == "Keep whitespace", "missing title generated")
        let reopened = SavedClipStore(root: root)
        try await reopened.load()
        expect(reopened.clips == [saved], "full metadata survives relaunch")
        try await reopened.setFavorite(id: saved.id, isFavorite: true, now: now.addingTimeInterval(1))
        expect(reopened.clips[0].isFavorite, "favorite updates")
        try await reopened.trash(id: saved.id, now: now.addingTimeInterval(2))
        expect(reopened.clips[0].isTrashed, "Trash retains clip")
        expect(SavedClip.matching(reopened.clips, query: "").isEmpty, "trashed item leaves active search")
        try await reopened.restore(id: saved.id, now: now.addingTimeInterval(3))
        expect(!reopened.clips[0].isTrashed && reopened.clips[0].isFavorite, "restore preserves favorite")
        var edited = reopened.clips[0]
        edited.notes = "Notes persist"
        edited.tags = ["Work", "work"]
        edited.collection = " Reading "
        let original = reopened.clips[0]
        let result = try await reopened.save(edited, replacing: original)
        expect(result.tags == ["Work"] && result.collection == "Reading", "save normalizes metadata")
        let latest = SavedClipStore(root: root)
        try await latest.load()
        expect(latest.clips == [result], "edits survive restart")
    }

    static func rejectedWritesPreserveData() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SavedClipStore(root: root)
        let saved = try await store.save(makeClip("Keep this text"), replacing: nil)
        let library = root.appending(path: "library.json")
        let baseline = try Data(contentsOf: library)
        await expectError(.duplicateClip, "duplicate cannot replace metadata") {
            try await store.save(makeClip("Keep this text", title: "Different title"), replacing: nil)
        }
        expect(try Data(contentsOf: library) == baseline, "duplicate leaves file unchanged")
        await expectError(.emptyContent, "empty clip rejected") {
            try await store.save(makeClip(" \n"), replacing: nil)
        }
        await expectError(.contentTooLarge, "oversized text rejected") {
            try await store.save(makeClip(String(repeating: "a", count: 1024 * 1024 + 1)), replacing: nil)
        }
        try await store.setFavorite(id: saved.id, isFavorite: true, now: now.addingTimeInterval(1))
        var stale = saved
        stale.title = "Old editor"
        await expectError(.staleClip, "stale editor cannot revert favorite") {
            try await store.save(stale, replacing: saved)
        }
        expect(store.clips[0].isFavorite, "stale rejection preserves latest state")
        let beforeExternalChange = store.clips[0]
        var external = try Data(contentsOf: library)
        external.append(0x0a)
        try external.write(to: library, options: .atomic)
        await expectError(.libraryChanged, "external file edit blocks write") {
            try await store.save(beforeExternalChange, replacing: beforeExternalChange)
        }
        expect(!store.isLoaded, "external conflict invalidates loaded snapshot")
        expect(try Data(contentsOf: library) == external, "external bytes preserved")
        try await store.load()
        expect(store.isLoaded, "conflict can reload explicitly")
        try await store.trash(id: saved.id, now: now)
        await expectError(.duplicateClip, "duplicate in Trash is retained") {
            try await store.save(makeClip("Keep this text"), replacing: nil)
        }
    }

    static func corruptLibraryIsPreserved() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let library = root.appending(path: "library.json")
        for bytes in [Data("not JSON".utf8), Data("{\"version\":2,\"clips\":[]}".utf8)] {
            try bytes.write(to: library)
            let store = SavedClipStore(root: root)
            await expectError(.invalidLibrary, "bad library reports failure") { try await store.load() }
            expect(!store.isLoaded && store.errorMessage != nil, "load failure remains visible")
            await expectError(.invalidLibrary, "save cannot reset bad library") {
                try await store.save(makeClip("New data"), replacing: nil)
            }
            expect(try Data(contentsOf: library) == bytes, "corrupt or newer library bytes preserved")
        }
    }

    static func attachmentsAreOwnedAndBounded() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appending(path: "source.pdf")
        let payload = Data("saved document bytes".utf8)
        try payload.write(to: source)
        let store = SavedClipStore(root: root.appending(path: "Clips"))
        let saved = try await store.save(makeClip(""), replacing: nil, attachment: .file(source))
        expect(saved.attachment?.filename == "source.pdf", "original filename retained")
        expect(saved.attachment?.kind == .file && saved.attachment?.byteCount == payload.count, "file metadata retained")
        guard let stored = store.attachmentURL(for: saved) else { throw SavedClipError.invalidAttachment }
        try FileManager.default.removeItem(at: source)
        expect(try Data(contentsOf: stored) == payload, "managed copy survives source removal")
        let attachments = store.attachmentURL(for: saved)?.deletingLastPathComponent()
        await expectError(.duplicateClip, "identical bytes with another name deduplicate") {
            try await store.save(makeClip(""), replacing: nil, attachment: .data(payload, filename: "renamed.pdf", kind: .file))
        }
        if let attachments {
            expect(
                try FileManager.default.contentsOfDirectory(atPath: attachments.path).count == 1,
                "failed duplicate cleans staged attachment")
        }
        try await store.trash(id: saved.id, now: now)
        expect(FileManager.default.fileExists(atPath: stored.path), "Trash keeps owned attachment")
        try await store.restore(id: saved.id, now: now)
        let image = try await store.save(
            makeClip(""), replacing: nil, attachment: .data(Data([1, 2, 3]), filename: "capture.png", kind: .image))
        expect(image.attachment?.kind == .image && image.symbol == "photo", "clipboard image is an owned image clip")
        await expectError(.invalidAttachment, "folder capture rejected") {
            try await store.save(makeClip(""), replacing: nil, attachment: .file(root))
        }
        let large = root.appending(path: "large.bin")
        _ = FileManager.default.createFile(atPath: large.path, contents: nil)
        let handle = try FileHandle(forWritingTo: large)
        try handle.truncate(atOffset: UInt64(SavedClipRepository.attachmentLimit + 1))
        try handle.close()
        await expectError(.attachmentTooLarge, "oversized source rejected before reading") {
            try await store.save(makeClip(""), replacing: nil, attachment: .file(large))
        }
    }

    static func cancellationAndPathSafety() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SavedClipStore(root: root)
        let task = Task {
            try Task.checkCancellation()
            return try await store.save(makeClip("Must not be saved"), replacing: nil)
        }
        task.cancel()
        do {
            _ = try await task.value
            expect(false, "cancelled save throws")
        } catch is CancellationError {
            expect(
                !FileManager.default.fileExists(atPath: root.appending(path: "library.json").path),
                "cancelled save leaves no metadata")
        }
        var unsafe = makeClip("")
        unsafe.attachment = SavedClipAttachment(
            filename: "secret", storedFilename: "../secret", kind: .file, byteCount: 1,
            sha256: String(repeating: "a", count: 64))
        expect(store.attachmentURL(for: unsafe) == nil, "path traversal cannot escape attachment root")
        await expectError(.invalidAttachment, "caller cannot inject stored attachment path") {
            try await store.save(unsafe, replacing: nil)
        }
        let saved = try await store.save(
            makeClip(""), replacing: nil, attachment: .data(Data([5]), filename: "data.bin", kind: .file))
        guard let attachment = store.attachmentURL(for: saved) else { throw SavedClipError.invalidAttachment }
        let outside = root.appending(path: "outside.bin")
        try Data([7]).write(to: outside)
        try FileManager.default.removeItem(at: attachment)
        try FileManager.default.createSymbolicLink(at: attachment, withDestinationURL: outside)
        expect(store.attachmentURL(for: saved) == nil, "symlink cannot redirect attachment open")
    }

    static func brokenLibrarySymlinkIsPreserved() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let library = root.appending(path: "library.json")
        let missing = root.appending(path: "missing.json")
        try FileManager.default.createSymbolicLink(at: library, withDestinationURL: missing)
        let store = SavedClipStore(root: root)
        await expectError(.invalidLibrary, "dangling library symlink is not an empty library") {
            try await store.load()
        }
        await expectError(.invalidLibrary, "save cannot replace dangling library symlink") {
            try await store.save(makeClip("Do not replace link"), replacing: nil)
        }
        expect(
            try FileManager.default.destinationOfSymbolicLink(atPath: library.path) == missing.path,
            "broken symlink target preserved")
        expect(!FileManager.default.fileExists(atPath: missing.path), "missing target not created")
    }

    static func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "saved-clips-test-" + UUID().uuidString)
            .standardizedFileURL.resolvingSymlinksInPath()
    }

    static func expect(_ condition: Bool, _ message: String) {
        if condition { passes += 1 } else {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func expectError<T>(_ expected: SavedClipError, _ message: String, operation: () async throws -> T) async {
        do {
            _ = try await operation()
            expect(false, message)
        } catch {
            expect(error as? SavedClipError == expected, "\(message): \(error)")
        }
    }
}
