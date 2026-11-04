import Foundation

struct SavedClip: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var title: String
    var text: String
    var tags: [String]
    var notes: String
    var collection: String
    var isFavorite: Bool
    let createdAt: Date
    var updatedAt: Date
    var trashedAt: Date?
    var attachment: SavedClipAttachment?

    init(
        id: UUID, title: String, text: String, tags: [String] = [], notes: String = "",
        collection: String = "", isFavorite: Bool = false, createdAt: Date, updatedAt: Date,
        trashedAt: Date? = nil, attachment: SavedClipAttachment? = nil
    ) {
        self.id = id
        self.title = title
        self.text = text
        self.tags = tags
        self.notes = notes
        self.collection = collection
        self.isFavorite = isFavorite
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.trashedAt = trashedAt
        self.attachment = attachment
    }

    var isTrashed: Bool { trashedAt != nil }

    var linkURL: URL? { Self.linkURL(in: text) }

    var symbol: String {
        if let attachment { return attachment.kind == .image ? "photo" : "doc" }
        return linkURL == nil ? "text.alignleft" : "link"
    }

    var duplicateKey: String {
        if let attachment { return "attachment:" + attachment.sha256 }
        if let linkURL, var components = URLComponents(url: linkURL, resolvingAgainstBaseURL: false) {
            components.scheme = components.scheme?.lowercased()
            components.host = components.host?.lowercased()
            components.fragment = nil
            if components.path.isEmpty { components.path = "/" }
            if (components.scheme == "https" && components.port == 443)
                || (components.scheme == "http" && components.port == 80) {
                components.port = nil
            }
            return "link:" + (components.string ?? linkURL.absoluteString)
        }
        return "text:" + text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func linkURL(in text: String) -> URL? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty,
            value.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
            let components = URLComponents(string: value),
            ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
            let host = components.host, !host.isEmpty,
            components.user == nil, components.password == nil,
            let url = components.url
        else { return nil }
        return url
    }

    static func suggestedTitle(text: String, filename: String? = nil) -> String {
        if let filename, !filename.isEmpty { return filename }
        if let host = linkURL(in: text)?.host { return host }
        let firstLine = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        return firstLine.map { String($0.prefix(80)) } ?? String(localized: "Untitled Clip")
    }

    static func normalizedTags(_ tags: [String]) -> [String] {
        var seen: Set<String> = []
        return tags.compactMap { tag in
            let value = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            guard !value.isEmpty, seen.insert(fold(value)).inserted else { return nil }
            return value
        }
    }

    static func matching(
        _ clips: [SavedClip], query: String, filter: SavedClipFilter = .all,
        collection: String? = nil
    ) -> [SavedClip] {
        let terms = fold(query).split(whereSeparator: \.isWhitespace)
        let collection = collection.map(fold)
        return clips.filter { clip in
            guard filter == .trash ? clip.isTrashed : !clip.isTrashed else { return false }
            guard filter != .favorites || clip.isFavorite else { return false }
            guard collection == nil || fold(clip.collection) == collection else { return false }
            guard !terms.isEmpty else { return true }
            let searchable = fold(
                [clip.title, clip.text, clip.notes, clip.collection, clip.tags.joined(separator: " "),
                 clip.attachment?.filename ?? ""].joined(separator: "\n"))
            return terms.allSatisfy { searchable.contains($0) }
        }.sorted(by: precedes)
    }

    static func precedes(_ lhs: SavedClip, _ rhs: SavedClip) -> Bool {
        if lhs.isFavorite != rhs.isFavorite { return lhs.isFavorite }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private static func fold(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
