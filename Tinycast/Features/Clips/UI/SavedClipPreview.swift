import SwiftUI

struct SavedClipPreview: View {
    let clip: SavedClip?
    @Environment(SavedClipCoordinator.self) private var coordinator
    @Environment(\.metrics) private var metrics

    var body: some View {
        if let clip {
            ScrollView {
                VStack(alignment: .leading, spacing: metrics.spacing.lg) {
                    Text(clip.title)
                        .font(metrics.typography.rowTitle)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .textSelection(.enabled)
                    if let url = coordinator.store.attachmentURL(for: clip) {
                        FilePreviewStage(path: url.path)
                            .frame(maxHeight: metrics.size.clipboardMediaHeight)
                            .id(url)
                            .accessibilityLabel(clip.attachment?.filename ?? clip.title)
                    } else if clip.attachment != nil {
                        Text(SavedClipError.invalidAttachment.localizedDescription)
                            .font(metrics.typography.rowTrailing)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    if !clip.text.isEmpty {
                        Text(String(clip.text.prefix(Self.previewLimit)))
                            .font(metrics.typography.rowTrailing)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if clip.text.count > Self.previewLimit {
                            Text("Preview shortened. Copy or edit the clip to access all saved text.")
                                .font(metrics.typography.rowTrailing)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                    }
                    if clip.linkURL != nil {
                        Label("Link saved", systemImage: "link")
                            .font(metrics.typography.rowTrailing)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    if !clip.notes.isEmpty {
                        Divider()
                        Text("Notes")
                            .font(metrics.typography.sectionHeader)
                            .foregroundStyle(Theme.Colors.textSecondary)
                        Text(String(clip.notes.prefix(Self.previewLimit)))
                            .font(metrics.typography.rowTrailing)
                            .textSelection(.enabled)
                    }
                    metadata(clip)
                }
                .padding(metrics.spacing.lg)
                .hideNativeScrollers()
            }
            .edgeDissolve()
            .thinScrollbar()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(clip.id)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func metadata(_ clip: SavedClip) -> some View {
        VStack(alignment: .leading, spacing: metrics.spacing.sm) {
            Divider()
            if !clip.collection.isEmpty { Label(clip.collection, systemImage: "folder") }
            if !clip.tags.isEmpty { Label(clip.tags.joined(separator: ", "), systemImage: "tag") }
            if let attachment = clip.attachment {
                Label(attachment.filename, systemImage: "paperclip")
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            HStack {
                Text("Saved")
                Text(clip.createdAt, format: .dateTime.month(.abbreviated).day().year().hour().minute())
            }
            .accessibilityElement(children: .combine)
            if clip.isTrashed {
                Text("This clip is in Trash. Restore it to return it to your library.")
            }
        }
        .font(metrics.typography.rowTrailing)
        .foregroundStyle(Theme.Colors.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private static let previewLimit = 16_000
}
