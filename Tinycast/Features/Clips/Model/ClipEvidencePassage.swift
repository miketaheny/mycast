import CryptoKit
import Foundation

struct ClipEvidencePassage: Codable, Equatable, Identifiable, Sendable {
    enum Field: String, Codable, Sendable {
        case text, notes, metadata
    }

    enum Coverage: String, Codable, Sendable {
        case savedText, linkOnly, attachmentMetadata
    }

    let id: String
    let clipID: UUID
    let title: String
    let revision: String
    let sourceHash: String
    let field: Field
    let utf8Offset: Int
    let excerpt: String
    let coverage: Coverage

    static func revision(of clip: SavedClip) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return hash(try encoder.encode(clip))
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func coverage(of clip: SavedClip) -> Coverage {
        if clip.linkURL != nil { return .linkOnly }
        if clip.attachment != nil && clip.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .attachmentMetadata
        }
        return .savedText
    }
}
