import Foundation

struct SavedClipAttachment: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case image
        case file
    }

    let filename: String
    let storedFilename: String
    let kind: Kind
    let byteCount: Int
    let sha256: String

    var hasSafeStoredFilename: Bool {
        !storedFilename.isEmpty && storedFilename != "." && storedFilename != ".."
            && !storedFilename.contains("/") && !storedFilename.contains("\\")
            && !storedFilename.contains("\0")
            && storedFilename == (storedFilename as NSString).lastPathComponent
    }
}
