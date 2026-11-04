import SwiftUI

struct SiriClipScopeSection: View {
    @Environment(SiriCoordinator.self) private var siri
    @Environment(SavedClipIntelligenceService.self) private var clips
    @State private var collections: [String] = []
    @State private var loadError: String?
    @State private var reload = 0

    var body: some View {
        @Bindable var settings = siri.settings
        Group {
            Toggle("Share all clip collections", isOn: $settings.shareAllClipCollections)
            if !settings.shareAllClipCollections {
                ForEach(availableCollections, id: \.self) { collection in
                    Toggle(isOn: Binding(
                        get: { settings.clipCollections.contains(collection) },
                        set: { settings.setClipCollection(collection, shared: $0) })) {
                        Text(collection.isEmpty ? String(localized: "Unfiled Clips") : collection)
                    }
                }
                if collections.isEmpty && loadError == nil {
                    Text("Save clips into a collection to share it here.")
                        .foregroundStyle(.secondary)
                }
            }
            Toggle("Index saved clip text and notes in Spotlight", isOn: $settings.indexClipBody)
            Text("Only selected collections are available to Siri.")
                .foregroundStyle(.secondary)
            Text("Spotlight indexes clip metadata unless text indexing is enabled.")
                .foregroundStyle(.secondary)
            if let loadError {
                Text(loadError).foregroundStyle(Theme.Colors.destructive)
                Button("Retry") { reload &+= 1 }
            }
        }
        .disabled(!settings.enabled || !settings.shareClips)
        .task(id: reload) { await loadCollections() }
    }

    private var availableCollections: [String] {
        Set(collections + siri.settings.clipCollections).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
    }

    private func loadCollections() async {
        do {
            collections = try await clips.availableCollections()
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }
}
