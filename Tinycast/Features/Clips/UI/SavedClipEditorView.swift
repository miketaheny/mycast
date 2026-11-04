import SwiftUI

struct SavedClipEditorView: View {
    @Bindable var editor: SavedClipEditorSession
    @Environment(SavedClipCoordinator.self) private var coordinator
    @Environment(PaletteState.self) private var palette
    @Environment(\.metrics) private var metrics
    @State private var focusedField: SavedClipEditorSession.Field?
    @FocusState private var focusedControl: SavedClipEditorSession.Field?

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: metrics.spacing.xxl) {
                contentEditor
                properties
            }
            .padding(.horizontal, metrics.spacing.xxxl * 2)
            .padding(.vertical, metrics.spacing.md)
        }
        .scrollClipDisabled()
        .edgeDissolve()
        .disabled(editor.isSaving)
        .focusEffectDisabled()
        .task(id: palette.focusToken) {
            palette.noteEditingField(true)
            await Task.yield()
            guard !Task.isCancelled else { return }
            focusedField = editor.focusedField
        }
        .task(id: editor.isSaving) {
            if editor.isSaving { await coordinator.saveClip(editor) }
        }
        .onChange(of: editor.focusedField) { _, field in focusedField = field }
        .onChange(of: focusedField) { _, field in
            if let field { editor.focusedField = field }
            focusedControl = field == .favorite || field == .attachment ? field : nil
        }
        .onChange(of: focusedControl) { _, field in
            if let field { focusedField = field }
        }
        .onDisappear {
            coordinator.editorDidClose(editor)
            palette.noteEditingField(false)
        }
    }

    private var contentEditor: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.md) {
            if let message = editor.reviewMessage {
                Text(message)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            fieldTitle(String(localized: "Text or link"))
            FormTextArea(
                text: $editor.text, selection: $editor.selection, focused: focusBinding(.content),
                minimumHeight: metrics.size.textAreaUnit * 4,
                label: String(localized: "Clip content"), moveFocus: editor.advanceFocus)
                .formFieldChrome(focused: focusedField == .content)
            HStack(spacing: metrics.spacing.sm) {
                Button(action: coordinator.chooseAttachment) {
                    Label(
                        editor.attachmentName == nil
                            ? String(localized: "Attach File…") : String(localized: "Replace File…"),
                        systemImage: "paperclip")
                }
                .buttonStyle(.plain)
                .focusable()
                .focused($focusedControl, equals: .attachment)
                .accessibilityHint("Choose a file to keep with this clip.")
                Spacer(minLength: 0)
            }
            .font(metrics.typography.rowTrailing)
            if let filename = editor.attachmentName {
                Label(filename, systemImage: "doc")
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            Text("Saved locally. Links keep their address; page content is not downloaded.")
                .font(metrics.typography.rowTrailing)
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let errorMessage = editor.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.circle")
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var properties: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.lg) {
            field(String(localized: "Title"), placeholder: String(localized: "Automatic from content"),
                text: $editor.title, focus: .title)
            field(String(localized: "Tags"), placeholder: String(localized: "Comma-separated tags"),
                text: $editor.tags, focus: .tags)
            field(String(localized: "Collection"), placeholder: String(localized: "Optional"),
                text: $editor.collection, focus: .collection)
            VStack(alignment: .leading, spacing: metrics.spacing.sm) {
                fieldTitle(String(localized: "Notes"))
                FormTextArea(
                    text: $editor.notes, selection: $editor.notesSelection,
                    focused: focusBinding(.notes), minimumHeight: metrics.size.textAreaUnit * 2,
                    label: String(localized: "Clip notes"), moveFocus: editor.advanceFocus)
                    .formFieldChrome(focused: focusedField == .notes)
            }
            Toggle("Favorite", isOn: $editor.isFavorite)
                .toggleStyle(.checkbox)
                .focusable()
                .focused($focusedControl, equals: .favorite)
                .onKeyPress(.space) {
                    editor.isFavorite.toggle()
                    return .handled
                }
        }
        .font(metrics.typography.rowTitle)
        .foregroundStyle(Theme.Colors.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fieldTitle(_ title: String) -> some View {
        Text(title)
            .font(metrics.typography.sectionHeader)
            .foregroundStyle(Theme.Colors.textSecondary)
    }

    private func field(
        _ title: String, placeholder: String, text: Binding<String>,
        focus: SavedClipEditorSession.Field
    ) -> some View {
        VStack(alignment: .leading, spacing: metrics.spacing.sm) {
            fieldTitle(title)
            FormTextInput(
                text: text, focused: focusBinding(focus), placeholder: placeholder,
                label: title, moveFocus: editor.advanceFocus)
                .frame(height: metrics.size.dialogButtonHeight)
                .formFieldChrome(focused: focusedField == focus)
        }
    }

    private func focusBinding(_ field: SavedClipEditorSession.Field) -> Binding<Bool> {
        Binding(
            get: { focusedField == field },
            set: { focused in
                if focused { focusedField = field } else if focusedField == field { focusedField = nil }
            })
    }
}
