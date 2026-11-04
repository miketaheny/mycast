import Foundation

enum SavedClipError: Error, LocalizedError, Equatable, Sendable {
    case emptyContent
    case contentTooLarge
    case attachmentTooLarge
    case invalidAttachment
    case invalidLibrary
    case duplicateClip
    case staleClip
    case libraryChanged
    case notLoaded
    case busy

    var errorDescription: String? {
        switch self {
        case .emptyContent:
            return String(localized: "Add text, a link, or a file to save this clip.")
        case .contentTooLarge:
            return String(localized: "This clip is too large to save.")
        case .attachmentTooLarge:
            return String(localized: "Choose a file smaller than 100 MB.")
        case .invalidAttachment:
            return String(localized: "This clip’s attachment is unavailable or is not a regular file.")
        case .invalidLibrary:
            return String(localized: "The clips library could not be read. Your saved files have been preserved.")
        case .duplicateClip:
            return String(localized: "This content is already saved in Clips. Search the library or Trash to find it.")
        case .staleClip:
            return String(localized: "This clip changed while you were editing it. Reopen it before saving.")
        case .libraryChanged:
            return String(localized: "The clips library changed on disk. Reopen Clips before saving changes.")
        case .notLoaded:
            return String(localized: "Open the clips library before saving changes.")
        case .busy:
            return String(localized: "Wait for the current clip operation to finish.")
        }
    }
}
