import SwiftUI

struct ChatPresetsSection: View {
    @Environment(AIChatCoordinator.self) private var coordinator
    @Environment(ChatPresetStore.self) private var store
    @State private var editing: ChatPresetEditRequest?

    private static let iconSize: CGFloat = 14

    var body: some View {
        Section {
            ForEach(store.presets) { preset in
                SettingsRow(title: preset.name, subtitle: modelTitle(of: preset)) {
                    SymbolImage(name: preset.symbol, size: Self.iconSize)
                        .frame(width: Theme.Size.settingsRowIcon)
                } trailing: {
                    editButton(for: preset)
                    deleteButton(for: preset)
                }
            }
            Button {
                editing = ChatPresetEditRequest(preset: nil)
            } label: {
                SettingsRowTitle(.aiChatPresets, "Add Chat Preset")
            }
        } header: {
            SettingsSectionHeader(.aiChatPresets)
        } footer: {
            Text("A preset's instructions replace the system prompt in the chats it starts.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .settingsEditorPanel(item: $editing) { request in
            ChatPresetEditorPanel(request: request)
        }
    }

    private func editButton(for preset: ChatPreset) -> some View {
        Button {
            editing = ChatPresetEditRequest(preset: preset)
        } label: {
            SymbolImage(name: "pencil", size: Self.iconSize)
        }
        .buttonStyle(.plain)
        .help("Edit \(preset.name)")
        .accessibilityLabel("Edit \(preset.name)")
    }

    private func deleteButton(for preset: ChatPreset) -> some View {
        Button {
            Task { await coordinator.deleteChatPreset(id: preset.id) }
        } label: {
            SymbolImage(name: "trash", size: Self.iconSize)
                .foregroundStyle(Theme.Colors.destructive)
        }
        .buttonStyle(.plain)
        .help("Delete \(preset.name)")
        .accessibilityLabel("Delete \(preset.name)")
    }

    private func modelTitle(of preset: ChatPreset) -> String? {
        guard let model = preset.model else { return nil }
        return coordinator.modelTitle(of: model, among: coordinator.modelOptions)
    }
}
