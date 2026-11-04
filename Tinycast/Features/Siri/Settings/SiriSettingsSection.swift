import SwiftUI

struct SiriSettingsSection: View {
    @Environment(SiriCoordinator.self) private var siri

    var body: some View {
        @Bindable var settings = siri.settings
        Section {
            Toggle(isOn: $settings.enabled) {
                SettingsRowTitle(.generalSiri, "Enable Siri and Shortcuts")
            }
            Toggle(isOn: $settings.shareNotes) {
                SettingsRowTitle(.generalSiri, "Share notes")
            }.disabled(!settings.enabled)
            Toggle(isOn: $settings.shareClips) {
                SettingsRowTitle(.generalSiri, "Share saved clips")
            }.disabled(!settings.enabled)
            SiriClipScopeSection()
            Toggle(isOn: $settings.shareRecordings) {
                SettingsRowTitle(.generalSiri, "Share recording transcripts")
            }.disabled(!settings.enabled)
            if siri.isIndexing { ProgressView("Updating searchable content…") }
            if let error = siri.indexError {
                Text(error).foregroundStyle(Theme.Colors.destructive)
                Button("Retry indexing") { siri.refreshIndex() }
            }
        } header: {
            SettingsSectionHeader(.generalSiri)
        } footer: {
            Text("Shared authored text becomes available to Siri and Spotlight on this Mac.")
            Text("Clipboard history, original recordings and attachments are never indexed.")
            Text("These permissions stay on this Mac and are excluded from settings imports.")
            #if !SIRI_AI_PREVIEW
            Text("The new Siri AI developer preview requires a compatible macOS 27.3 preview build.")
            #endif
        }
    }
}
