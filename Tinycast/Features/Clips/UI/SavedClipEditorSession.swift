import SwiftUI

@MainActor
@Observable
final class SavedClipEditorSession {
    enum Field: CaseIterable, Hashable {
        case content, attachment, title, tags, collection, notes, favorite
    }

    let original: SavedClip?
    let id: UUID
    var title: String
    var text: String
    var tags: String
    var collection: String
    var notes: String
    var isFavorite: Bool
    var attachment: SavedClipAttachmentInput?
    var attachmentName: String?
    var selection: TextSelection?
    var notesSelection: TextSelection?
    var focusedField: Field = .content
    var errorMessage: String?
    var isSaving = false
    var reviewMessage: String?
    var permitsSave: (@MainActor @Sendable () -> Bool)?

    init(clip: SavedClip? = nil, text: String = "") {
        original = clip
        id = clip?.id ?? UUID()
        self.text = clip?.text ?? text
        title = clip?.title ?? ""
        tags = clip?.tags.joined(separator: ", ") ?? ""
        collection = clip?.collection ?? ""
        notes = clip?.notes ?? ""
        isFavorite = clip?.isFavorite ?? false
        attachmentName = clip?.attachment?.filename
    }

    var canSave: Bool {
        !isSaving && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || attachment != nil || original?.attachment != nil)
    }

    func draft(now: Date) -> SavedClip {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return SavedClip(
            id: id,
            title: cleanTitle.isEmpty
                ? SavedClip.suggestedTitle(text: text, filename: attachmentName) : cleanTitle,
            text: text,
            tags: SavedClip.normalizedTags(tags.components(separatedBy: ",")),
            notes: notes, collection: collection, isFavorite: isFavorite,
            createdAt: original?.createdAt ?? now, updatedAt: now,
            trashedAt: original?.trashedAt, attachment: original?.attachment)
    }

    func advanceFocus(backwards: Bool) {
        let fields = Field.allCases
        let index = fields.firstIndex(of: focusedField) ?? 0
        focusedField = fields[(index + (backwards ? fields.count - 1 : 1)) % fields.count]
    }
}
