import Foundation

/// A note's title is its filename; one the user has not named yet borrows its first line to show.
enum NoteTitle {
    static let untitled = "Untitled"

    static func displayName(_ title: String) -> String {
        guard isUnnamed(title) else { return title }
        return String(localized: "Untitled") + title.dropFirst(untitled.count)
    }

    /// Wide enough that the scanned prefix is covered even where every character is four bytes.
    static let headByteCount = 4096

    private static let scanLimit = 1024
    private static let displayLimit = 120

    /// True only for the names `create` claims — `Untitled`, `Untitled 2`, … — never a typed one.
    static func isUnnamed(_ title: String) -> Bool {
        guard title.hasPrefix(untitled) else { return false }
        let suffix = title.dropFirst(untitled.count)
        guard !suffix.isEmpty else { return true }
        let digits = suffix.dropFirst()
        return suffix.hasPrefix(" ") && !digits.isEmpty
            && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// The first line carrying visible text, without its Markdown markers and capped to one row.
    static func firstLine(of source: String) -> String? {
        let head = String(source.prefix(scanLimit))
        let text = head as NSString
        let markdown = NoteMarkdownParser.parse(head)
        for line in markdown.lines {
            let title = visibleText(of: line, in: markdown, text: text)
            guard !title.isEmpty else { continue }
            return String(title.prefix(displayLimit))
        }
        return nil
    }

    /// The filename an unnamed note takes from its first line, once a later line ends that title.
    static func fileName(from source: String, requiresSettledLine: Bool) -> String? {
        guard let line = firstLine(of: source) else { return nil }
        if requiresSettledLine {
            let head = String(source.prefix(scanLimit))
            let markdown = NoteMarkdownParser.parse(head)
            let text = head as NSString
            guard let titled = markdown.lines.first(where: {
                !visibleText(of: $0, in: markdown, text: text).isEmpty
            }), NSMaxRange(titled.range) > NSMaxRange(titled.contentRange)
            else { return nil }
        }
        var name = line.replacing("/", with: "-").replacing(":", with: "-")
        name = String(name.drop { $0 == "." || $0.isWhitespace })
        while name.utf8.count > fileNameByteLimit { name.removeLast() }
        name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !isUnnamed(name) else { return nil }
        return name
    }

    /// Leaves room under APFS's 255-byte name limit for ` 99.md` and a `(This Mac)` set-aside.
    private static let fileNameByteLimit = 200

    /// A line as it reads when rendered, with the setting on or off: syntax never titles a note.
    private static func visibleText(
        of line: NoteMarkdown.Line, in markdown: NoteMarkdown, text: NSString
    ) -> String {
        switch line.kind {
        case .blank, .rule, .fenceOpen, .fenceClose: return ""
        default: break
        }
        var visible = ""
        var cursor = line.contentRange.location
        let markers = markdown.inlines(of: line).flatMap(\.markerRanges)
        for marker in markers.sorted(by: { $0.location < $1.location }) {
            visible += text.substring(with: NSRange(cursor..<marker.location))
            cursor = NSMaxRange(marker)
        }
        visible += text.substring(with: NSRange(cursor..<NSMaxRange(line.contentRange)))
        return visible.trimmingCharacters(in: .whitespaces)
    }
}
