import SwiftUI

struct SavedClipFilterButton: View {
    let coordinator: SavedClipCoordinator
    let openMenuCorner: MenuPanelCorner?
    let onChange: () -> Void
    let openInputMenu: (PopoverMenuContent, MenuPanelCorner, Int) -> Void
    @State private var frame = CGRect.zero

    var body: some View {
        HeaderMenuButton(
            title: coordinator.collection ?? title(coordinator.filter),
            systemImage: "line.3.horizontal.decrease",
            isOpen: openMenuCorner == .belowControl(frame, trailing: true),
            help: String(localized: "Filter saved clips  ⌘P"), action: showMenu)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .onChange(of: coordinator.filterMenuRequest) { showMenu() }
    }

    private func showMenu() {
        var items = SavedClipFilter.allCases.map { filter in
            PopoverMenuItem(
                title: title(filter),
                systemImage: coordinator.filter == filter && coordinator.collection == nil
                    ? "checkmark" : symbol(filter)
            ) {
                coordinator.filter = filter
                coordinator.collection = nil
                onChange()
            }
        }
        let collections = Set(coordinator.store.clips.filter { !$0.isTrashed }
            .map(\.collection).filter { !$0.isEmpty }).sorted {
                $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
            }
        for (index, collection) in collections.enumerated() {
            items.append(PopoverMenuItem(
                title: collection, systemImage: coordinator.collection == collection ? "checkmark" : "folder",
                startsSection: index == 0
            ) {
                coordinator.filter = .all
                coordinator.collection = collection
                onChange()
            })
        }
        openInputMenu(PopoverMenuContent(items: items), .belowControl(frame, trailing: true), 0)
    }

    private func title(_ filter: SavedClipFilter) -> String {
        switch filter {
        case .all: String(localized: "All Clips")
        case .favorites: String(localized: "Favorites")
        case .trash: String(localized: "Trash")
        }
    }

    private func symbol(_ filter: SavedClipFilter) -> String {
        switch filter {
        case .all: "square.stack"
        case .favorites: "star"
        case .trash: "trash"
        }
    }
}
