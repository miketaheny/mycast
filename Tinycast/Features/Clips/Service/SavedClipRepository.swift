import CryptoKit
import Foundation
import UniformTypeIdentifiers

struct SavedClipRepository: Sendable {
    struct Snapshot: Sendable {
        let clips: [SavedClip]
        let data: Data?
    }

    private struct Document: Codable {
        let version: Int
        let clips: [SavedClip]
    }

    static let attachmentLimit = 100 * 1024 * 1024
    private static let libraryLimit = 32 * 1024 * 1024
    let root: URL

    var libraryURL: URL { root.appending(path: "library.json") }
    private var attachmentsURL: URL { root.appending(path: "Attachments", directoryHint: .isDirectory) }

    @concurrent
    func load() async throws -> Snapshot {
        try Task.checkCancellation()
        guard let data = try currentData() else {
            if FileManager.default.fileExists(atPath: attachmentsURL.path) {
                let files = try FileManager.default.contentsOfDirectory(atPath: attachmentsURL.path)
                guard files.isEmpty else { throw SavedClipError.invalidLibrary }
            }
            return Snapshot(clips: [], data: nil)
        }
        let document: Document
        do {
            document = try JSONDecoder().decode(Document.self, from: data)
            guard document.version == 1,
                Set(document.clips.map(\.id)).count == document.clips.count
            else { throw SavedClipError.invalidLibrary }
            for clip in document.clips { try Self.validate(clip) }
        } catch {
            throw SavedClipError.invalidLibrary
        }
        try Task.checkCancellation()
        return Snapshot(clips: document.clips, data: data)
    }

    @concurrent
    func save(
        _ draft: SavedClip, replacing original: SavedClip?, attachment input: SavedClipAttachmentInput?,
        in snapshot: Snapshot, permitsApply: (@MainActor @Sendable () -> Bool)? = nil
    ) async throws -> Snapshot {
        try Task.checkCancellation()
        let index = snapshot.clips.firstIndex { $0.id == draft.id }
        if let original {
            guard original.id == draft.id, let index, snapshot.clips[index] == original else {
                throw SavedClipError.staleClip
            }
        } else if index != nil {
            throw SavedClipError.staleClip
        }
        guard draft.attachment == original?.attachment else { throw SavedClipError.invalidAttachment }
        guard try currentData() == snapshot.data else { throw SavedClipError.libraryChanged }

        var clip = draft
        clip.title = clip.title.trimmingCharacters(in: .whitespacesAndNewlines)
        clip.tags = SavedClip.normalizedTags(clip.tags)
        clip.collection = clip.collection.trimmingCharacters(in: .whitespacesAndNewlines)
        var stagedURL: URL?
        var committed = false
        defer {
            if !committed, let stagedURL { try? FileManager.default.removeItem(at: stagedURL) }
        }
        if let input {
            let stored = try storeAttachment(input)
            clip.attachment = stored
            stagedURL = try attachmentURL(stored)
        }
        if clip.title.isEmpty {
            clip.title = SavedClip.suggestedTitle(text: clip.text, filename: clip.attachment?.filename)
        }
        try Self.validate(clip)
        guard !snapshot.clips.contains(where: { $0.id != clip.id && $0.duplicateKey == clip.duplicateKey }) else {
            throw SavedClipError.duplicateClip
        }
        var clips = snapshot.clips
        if let index { clips[index] = clip } else { clips.append(clip) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(Document(version: 1, clips: clips))
        guard data.count <= Self.libraryLimit else { throw SavedClipError.contentTooLarge }
        if let permitsApply, !(await permitsApply()) { throw CancellationError() }
        try ensureDirectory(root)
        guard try currentData() == snapshot.data else { throw SavedClipError.libraryChanged }
        try Task.checkCancellation()
        try data.write(to: libraryURL, options: .atomic)
        committed = true
        return Snapshot(clips: clips, data: data)
    }

    func attachmentURL(_ attachment: SavedClipAttachment) throws -> URL {
        guard attachment.hasSafeStoredFilename else { throw SavedClipError.invalidAttachment }
        let directory = attachmentsURL.standardizedFileURL
        let candidate = directory.appending(path: attachment.storedFilename).standardizedFileURL
        guard directory.resolvingSymlinksInPath().path == directory.path,
            candidate.resolvingSymlinksInPath().path == candidate.path,
            candidate.deletingLastPathComponent().path == directory.path
        else { throw SavedClipError.invalidAttachment }
        return candidate
    }

    private static func validate(_ clip: SavedClip) throws {
        guard clip.attachment != nil || !clip.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SavedClipError.emptyContent
        }
        guard clip.title.utf8.count <= 4096, clip.text.utf8.count <= 1024 * 1024,
            clip.notes.utf8.count <= 1024 * 1024, clip.collection.utf8.count <= 4096,
            clip.tags.count <= 100, clip.tags.allSatisfy({ $0.utf8.count <= 256 })
        else { throw SavedClipError.contentTooLarge }
        if let attachment = clip.attachment {
            guard attachment.hasSafeStoredFilename, attachment.byteCount >= 0,
                attachment.byteCount <= attachmentLimit, attachment.sha256.count == 64,
                attachment.sha256.allSatisfy(\.isHexDigit)
            else { throw SavedClipError.invalidAttachment }
        }
    }

    private func currentData() throws -> Data? {
        guard root.resolvingSymlinksInPath().path == root.path else { throw SavedClipError.invalidLibrary }
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try FileManager.default.attributesOfItem(atPath: libraryURL.path)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
        guard attributes[.type] as? FileAttributeType == .typeRegular,
            let size = attributes[.size] as? NSNumber, size.intValue <= Self.libraryLimit
        else { throw SavedClipError.invalidLibrary }
        return try Data(contentsOf: libraryURL)
    }

    private func ensureDirectory(_ directory: URL) throws {
        let canonical = directory.standardizedFileURL
        guard canonical.resolvingSymlinksInPath().path == canonical.path else { throw SavedClipError.invalidAttachment }
        try FileManager.default.createDirectory(
            at: canonical, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private func storeAttachment(_ input: SavedClipAttachmentInput) throws -> SavedClipAttachment {
        let filename: String
        let kind: SavedClipAttachment.Kind
        switch input {
        case .file(let source):
            guard source.isFileURL else { throw SavedClipError.invalidAttachment }
            let values = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true else { throw SavedClipError.invalidAttachment }
            guard (values.fileSize ?? .max) <= Self.attachmentLimit else { throw SavedClipError.attachmentTooLarge }
            filename = source.lastPathComponent
            kind = UTType(filenameExtension: source.pathExtension)?.conforms(to: .image) == true ? .image : .file
        case .data(let data, let name, let contentKind):
            guard data.count <= Self.attachmentLimit else { throw SavedClipError.attachmentTooLarge }
            filename = (name as NSString).lastPathComponent
            kind = contentKind
        }
        let suffix = (filename as NSString).pathExtension
        let safeSuffix = !suffix.isEmpty && suffix.count <= 12
            && suffix.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
            ? suffix : "data"
        let storedFilename = UUID().uuidString.lowercased() + "." + safeSuffix
        try ensureDirectory(attachmentsURL)
        let destination = attachmentsURL.appending(path: storedFilename)
        guard FileManager.default.createFile(
            atPath: destination.path, contents: nil, attributes: [.posixPermissions: 0o600]
        ) else {
            throw SavedClipError.invalidAttachment
        }
        var completed = false
        defer { if !completed { try? FileManager.default.removeItem(at: destination) } }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        var hash = SHA256()
        var byteCount = 0
        func append(_ data: Data) throws {
            try Task.checkCancellation()
            byteCount += data.count
            guard byteCount <= Self.attachmentLimit else { throw SavedClipError.attachmentTooLarge }
            hash.update(data: data)
            try output.write(contentsOf: data)
        }
        switch input {
        case .file(let source):
            let handle = try FileHandle(forReadingFrom: source)
            defer { try? handle.close() }
            while let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty { try append(chunk) }
        case .data(let data, _, _):
            try append(data)
        }
        try output.synchronize()
        completed = true
        return SavedClipAttachment(
            filename: filename, storedFilename: storedFilename, kind: kind, byteCount: byteCount,
            sha256: hash.finalize().map { String(format: "%02x", $0) }.joined())
    }
}
