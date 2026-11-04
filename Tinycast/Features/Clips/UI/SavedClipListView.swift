import SwiftUI

struct SavedClipListView: View {
    let clips: [SavedClip]
    let selectedID: UUID?
    let scroll: ScrollIntent
    let onSelect: (SavedClip) -> Void
    let onActivate: () -> Void
    let onActions: (SavedClip) -> Void
    @Environment(\.metrics) private var metrics

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    SectionHeader(title: String(localized: "Saved Clips"), isFirst: true)
                    ForEach(clips) { clip in
                        SavedClipRow(clip: clip, selected: clip.id == selectedID)
                            .selectionFrame(clip.id == selectedID)
                            .contentShape(Rectangle())
                            .onTapGesture { onSelect(clip) }
                            .simultaneousGesture(TapGesture(count: 2).onEnded {
                                onSelect(clip)
                                onActivate()
                            })
                            .onRightClick { onActions(clip) }
                            .id(clip.id.uuidString)
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAddTraits(clip.id == selectedID ? [.isSelected] : [])
                            .accessibilityAction {
                                onSelect(clip)
                                onActivate()
                            }
                            .accessibilityAction(named: Text("Actions")) { onActions(clip) }
                    }
                }
                .padding(.horizontal, metrics.spacing.md)
                .padding(.top, metrics.spacing.xs)
                .padding(.bottom, metrics.spacing.md)
                .hideNativeScrollers()
                .scrollOriginAnchor()
            }
            .edgeDissolve()
            .thinScrollbar()
            .scrollFollowsSelection(
                scroll, row: selectedID?.uuidString, atOrigin: selectedID == clips.first?.id, proxy: proxy)
        }
    }
}

private struct SavedClipRow: View {
    let clip: SavedClip
    let selected: Bool
    @Environment(\.metrics) private var metrics
    @State private var hovered = false

    var body: some View {
        IconCache.observeStyle()
        return HStack(spacing: metrics.spacing.lg) {
            Image(nsImage: IconCache.symbolIcon(named: clip.symbol))
                .resizable()
                .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                Text(clip.title).font(metrics.typography.rowTitle).lineLimit(1)
                Text(clip.attachment?.filename ?? clip.linkURL?.host ?? String(clip.text.prefix(160)))
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: metrics.spacing.sm)
            if clip.isFavorite {
                SymbolImage(name: "star.fill", size: metrics.scaled(12))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityLabel("Favorite")
            }
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.sm)
        .background(RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
            .fill(selected ? Theme.Colors.selection : hovered ? Theme.Colors.rowHover : .clear))
        .armedHover($hovered)
    }
}
