import Foundation

struct ChatPresetEditRequest: Identifiable {
    let id = UUID()
    let preset: ChatPreset?
}
