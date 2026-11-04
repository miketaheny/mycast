import Foundation

struct NoteRecordingRepository: Sendable {
    typealias TrashOperation = @Sendable (URL) throws -> Void

    enum Failure: LocalizedError, Sendable {
        case invalidLocation
        case invalidRecording
        case alreadyExists

        var errorDescription: String? {
            switch self {
            case .invalidLocation:
                String(localized: "The recording folder contains an invalid file or symbolic link.")
            case .invalidRecording:
                String(localized: "The saved recording information could not be read.")
            case .alreadyExists:
                String(localized: "A recording with this identity already exists.")
            }
        }
    }

    let directory: URL
    private let trashOperation: TrashOperation
    private static let manifestLimit = 16 * 1024 * 1024

    init(
        directory: URL,
        trashOperation: @escaping TrashOperation = { url in
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    ) {
        self.directory = directory.standardizedFileURL
        self.trashOperation = trashOperation
    }

    func create(id: UUID, title: String, createdAt: Date) throws -> NoteRecording {
        let recording = NoteRecording(id: id, createdAt: createdAt, title: title)
        try validate(recording)
        try ensureDirectory()
        let bundle = bundleURL(for: id)
        guard mkdir(bundle.path, 0o700) == 0 else {
            if errno == EEXIST { throw Failure.alreadyExists }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        try write(recording, to: manifestURL(for: id))
        return recording
    }

    func list(recoverInterrupted: Bool = false) throws -> [NoteRecording] {
        try list(recoverInterrupted: recoverInterrupted, metadataOnly: false)
    }

    func listMetadata(recoverInterrupted: Bool = false) throws -> [NoteRecording] {
        try list(recoverInterrupted: recoverInterrupted, metadataOnly: true)
    }

    private func list(recoverInterrupted: Bool, metadataOnly: Bool) throws -> [NoteRecording] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        try validateDirectory()
        let children = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles])
        var recordings: [NoteRecording] = []
        for child in children {
            try Task.checkCancellation()
            guard let id = UUID(uuidString: child.lastPathComponent),
                child.lastPathComponent == id.uuidString.lowercased()
            else { continue }
            let recording = try autoreleasepool {
                var recording = try load(id)
                if recoverInterrupted, recording.status.isInterruptedOnLaunch {
                    recording = recording.recovered(
                        message: String(localized: "Processing was interrupted. Your recording is retained for retry."))
                    try save(recording)
                }
                return metadataOnly ? recording.metadata : recording
            }
            recordings.append(recording)
        }
        return recordings.sorted {
            $0.createdAt == $1.createdAt
                ? $0.id.uuidString < $1.id.uuidString : $0.createdAt > $1.createdAt
        }
    }

    func load(_ id: UUID) throws -> NoteRecording {
        try validateBundle(for: id)
        let manifest = manifestURL(for: id)
        try validateFile(manifest, required: true)
        let values = try manifest.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize, size <= Self.manifestLimit else {
            throw Failure.invalidRecording
        }
        let recording = try JSONDecoder().decode(NoteRecording.self, from: Data(contentsOf: manifest))
        guard recording.id == id else { throw Failure.invalidRecording }
        try validate(recording)
        return recording
    }

    func save(_ recording: NoteRecording) throws {
        _ = try load(recording.id)
        _ = try audioURL(for: recording.id)
        try write(recording, to: manifestURL(for: recording.id))
    }

    func audioURL(for id: UUID) throws -> URL {
        try validateBundle(for: id)
        let url = bundleURL(for: id).appendingPathComponent("audio.caf")
        try validateFile(url, required: false)
        return url
    }

    func trash(_ id: UUID) throws {
        try validateBundle(for: id)
        try trashOperation(bundleURL(for: id))
    }

    private func write(_ recording: NoteRecording, to url: URL) throws {
        try validate(recording)
        try validateFile(url, required: false)
        let data = try JSONEncoder().encode(recording)
        guard data.count <= Self.manifestLimit else { throw Failure.invalidRecording }
        try data.write(to: url, options: .atomic)
    }

    private func validate(_ recording: NoteRecording) throws {
        guard recording.duration.isFinite, recording.duration >= 0,
            recording.createdAt.timeIntervalSinceReferenceDate.isFinite
        else { throw Failure.invalidRecording }
    }

    private func ensureDirectory() throws {
        guard directory.isFileURL else { throw Failure.invalidLocation }
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try validateDirectory()
    }

    private func validateDirectory() throws {
        guard directory.isFileURL else { throw Failure.invalidLocation }
        let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw Failure.invalidLocation
        }
    }

    private func validateBundle(for id: UUID) throws {
        try validateDirectory()
        let bundle = bundleURL(for: id)
        let values = try bundle.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true,
            bundle.resolvingSymlinksInPath().deletingLastPathComponent()
                == directory.resolvingSymlinksInPath()
        else { throw Failure.invalidLocation }
    }

    private func validateFile(_ url: URL, required: Bool) throws {
        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            if !required { return }
            throw CocoaError(.fileReadNoSuchFile)
        }
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw Failure.invalidLocation
        }
    }

    private func bundleURL(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString.lowercased(), isDirectory: true)
    }

    private func manifestURL(for id: UUID) -> URL {
        bundleURL(for: id).appendingPathComponent("recording.json")
    }
}
