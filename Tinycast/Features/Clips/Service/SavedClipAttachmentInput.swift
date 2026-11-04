import Foundation

enum SavedClipAttachmentInput: Sendable {
    case file(URL)
    case data(Data, filename: String, kind: SavedClipAttachment.Kind)
}
