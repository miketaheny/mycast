import Foundation

enum ChatPresetError: Error, LocalizedError, Equatable {
    case emptyName
    case emptyInstructions
    case invalidCharacter
    case storageUnavailable

    var errorDescription: String? {
        switch self {
        case .emptyName: return String(localized: "Give the preset a name.")
        case .emptyInstructions: return String(localized: "Tell the model what these chats are for.")
        case .invalidCharacter:
            return String(localized: "The name contains a character My Launcher can't store.")
        case .storageUnavailable: return String(localized: "My Launcher couldn't save to its presets file.")
        }
    }
}
