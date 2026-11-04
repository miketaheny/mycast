import SwiftUI

struct SavedClipListScreen: PaletteScreen {
    let coordinator: SavedClipCoordinator
    let vm: PaletteState
    let metrics: InterfaceMetrics
    let openMenuCorner: MenuPanelCorner?
    let openActions: () -> Void
    let openInputMenu: (PopoverMenuContent, MenuPanelCorner, Int) -> Void

    var rows: [SavedClip] {
        SavedClip.matching(
            coordinator.store.clips, query: vm.query, filter: coordinator.filter,
            collection: coordinator.collection)
    }
    var primaryActionTitle: String {
        guard let clip = clip(at: vm.selection) else { return String(localized: "Open Clip") }
        return primaryTitle(for: clip)
    }
    let actsWithoutRows = true

    func hasPrimaryAction(at selection: Int) -> Bool { clip(at: selection) != nil }
    func hasActions(at selection: Int) -> Bool { true }

    private func clip(at selection: Int) -> SavedClip? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    private func primaryTitle(for clip: SavedClip) -> String {
        if clip.isTrashed { return String(localized: "Restore Clip") }
        return clip.attachment == nil && clip.linkURL == nil
            ? String(localized: "Copy Clip") : String(localized: "Open Clip")
    }

    func activate(at selection: Int) {
        guard let clip = clip(at: selection) else { return }
        if clip.isTrashed { coordinator.restore(clip) } else { coordinator.open(clip) }
    }

    func secondary(at selection: Int) -> Bool {
        guard let clip = clip(at: selection) else { return false }
        coordinator.copy(clip)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        if shortcut == .newItem {
            coordinator.createClip()
            return true
        }
        guard let clip = clip(at: selection) else { return false }
        switch shortcut {
        case .copyPath: coordinator.copy(clip)
        case .edit where !clip.isTrashed: coordinator.editClip(clip)
        case .pin where !clip.isTrashed: coordinator.toggleFavorite(clip)
        case .delete where !clip.isTrashed: coordinator.trash(clip)
        default: return false
        }
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        var items: [PopoverMenuItem] = []
        if let clip = clip(at: selection) {
            if clip.isTrashed {
                items.append(PopoverMenuItem(
                    title: String(localized: "Restore Clip"), systemImage: "arrow.uturn.backward", shortcut: "↵"
                ) { coordinator.restore(clip) })
            } else {
                items.append(PopoverMenuItem(
                    title: primaryTitle(for: clip), systemImage: clip.symbol, shortcut: "↵"
                ) { coordinator.open(clip) })
                items.append(PopoverMenuItem(
                    title: String(localized: "Edit Clip"), systemImage: "pencil", shortcut: "⌘E"
                ) { coordinator.editClip(clip) })
                items.append(PopoverMenuItem(
                    title: clip.isFavorite ? String(localized: "Remove Favorite") : String(localized: "Add Favorite"),
                    systemImage: clip.isFavorite ? "star.slash" : "star", shortcut: "⌘."
                ) { coordinator.toggleFavorite(clip) })
            }
            if clip.isTrashed || clip.attachment != nil || clip.linkURL != nil {
                items.append(PopoverMenuItem(
                    title: String(localized: "Copy Clip"), systemImage: "doc.on.clipboard", shortcut: "⌘↵"
                ) { coordinator.copy(clip) })
            }
        }
        items.append(PopoverMenuItem(
            title: String(localized: "New Clip"), systemImage: "plus", startsSection: true, shortcut: "⌘N"
        ) { coordinator.createClip() })
        items.append(PopoverMenuItem(
            title: String(localized: "Save Clipboard as Clip"), systemImage: "clipboard"
        ) { coordinator.createClip(fromClipboard: true) })
        if let clip = clip(at: selection), !clip.isTrashed {
            items.append(PopoverMenuItem(
                title: String(localized: "Move to Trash"), systemImage: "trash", startsSection: true,
                shortcut: "⌃X", isDestructive: true
            ) { coordinator.trash(clip) })
        }
        return PopoverMenuContent(header: clip(at: selection)?.title, items: items)
    }

    func headerAccessory(
        at selection: Int, focus: FocusState<String?>.Binding
    ) -> PaletteHeaderAccessory? {
        PaletteHeaderAccessory(
            width: metrics.size.clipboardListWidth / 2, fieldNames: [], firstIncompleteField: nil,
            placement: .besideSearchField,
            view: AnyView(SavedClipFilterButton(
                coordinator: coordinator, openMenuCorner: openMenuCorner,
                onChange: { vm.resetToken = UUID() }, openInputMenu: openInputMenu)))
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(content(selection: selection, scroll: scroll).task { await coordinator.loadLibrary() })
    }

    @ViewBuilder private func content(selection: Int, scroll: ScrollIntent) -> some View {
        let rows = rows
        if !coordinator.store.isLoaded && coordinator.store.errorMessage == nil {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if rows.isEmpty {
            VStack(spacing: metrics.spacing.lg) {
                EmptyResults(text: coordinator.store.errorMessage
                    ?? (vm.query.isEmpty ? String(localized: "No saved clips here") : String(localized: "No matching clips")))
                HStack(spacing: metrics.spacing.xl) {
                    if coordinator.store.errorMessage != nil {
                        Button("Retry") { Task { await coordinator.loadLibrary() } }
                    }
                    Button("New Clip") { coordinator.createClip() }
                    Button("Save Clipboard as Clip") { coordinator.createClip(fromClipboard: true) }
                }
                .buttonStyle(.plain)
                .font(metrics.typography.rowTitle)
                .padding(.bottom, metrics.spacing.xxl)
            }
        } else {
            HStack(spacing: 0) {
                SavedClipListView(
                    clips: rows, selectedID: clip(at: selection)?.id, scroll: scroll,
                    onSelect: { clip in
                        if let index = rows.firstIndex(where: { $0.id == clip.id }) { vm.selection = index }
                    }, onActivate: { activate(at: vm.selection) },
                    onActions: { clip in
                        if let index = rows.firstIndex(where: { $0.id == clip.id }) { vm.selection = index }
                        openActions()
                    })
                    .frame(width: metrics.size.clipboardListWidth)
                Rectangle().fill(Theme.Colors.separator).frame(width: Theme.Size.hairline)
                SavedClipPreview(clip: clip(at: selection)).environment(coordinator)
                    .siriContext(record: clip(at: selection).map {
                        SiriRecord(id: $0.id.uuidString, kind: .clip, title: $0.title, text: $0.text)
                    })
            }
        }
    }
}
