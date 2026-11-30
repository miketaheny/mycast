// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import SwiftUI

struct WorkspacePaletteRow: Identifiable, Equatable {
    var id: String { workspace.rawValue }
    var workspace: TilingWorkspaceID
    var displayLabel: String
    var isActive: Bool
    var isFullscreenLayout: Bool
    var appNames: [String]
    var tileCount: Int
    var floatCount: Int
}

/// Command palette screen (`PaletteMode.workspaces`) for searching, switching, and sending windows/tabs.
struct WorkspacesScreen: PaletteScreen {
    let coordinator: TilingCoordinator
    let store: TilingStore
    let vm: PaletteState

    var rows: [WorkspacePaletteRow] {
        let snapshot = coordinator.snapshot
        let allSummaries = snapshot?.displays.flatMap { display in
            display.workspaces.map { (display.label, $0) }
        } ?? []

        let baseRows: [WorkspacePaletteRow]
        if !allSummaries.isEmpty {
            baseRows = allSummaries.map { label, summary in
                let apps = uniqueAppNames(summary.tiles + summary.floats)
                return WorkspacePaletteRow(
                    workspace: summary.id,
                    displayLabel: label,
                    isActive: summary.isActive,
                    isFullscreenLayout: summary.isFullscreenLayout,
                    appNames: apps,
                    tileCount: summary.tiles.count,
                    floatCount: summary.floats.count)
            }
        } else {
            baseRows = store.allEnabledWorkspaces.map { id in
                WorkspacePaletteRow(
                    workspace: id,
                    displayLabel: "",
                    isActive: false,
                    isFullscreenLayout: false,
                    appNames: [],
                    tileCount: 0,
                    floatCount: 0)
            }
        }

        let trimmed = vm.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return baseRows.sorted { lhs, rhs in
                if lhs.isActive != rhs.isActive { return lhs.isActive }
                let lhsOcc = lhs.tileCount + lhs.floatCount > 0
                let rhsOcc = rhs.tileCount + rhs.floatCount > 0
                if lhsOcc != rhsOcc { return lhsOcc }
                return false
            }
        }
        let query = FuzzyMatch.Query(trimmed)
        return baseRows.filter { row in
            FuzzyMatch.match(query, candidate: "Workspace \(row.workspace.rawValue)") != nil
                || FuzzyMatch.match(query, candidate: row.displayLabel) != nil
                || row.appNames.contains { FuzzyMatch.match(query, candidate: $0) != nil }
        }
    }

    var primaryActionTitle: String { String(localized: "Switch Workspace") }

    private func row(at selection: Int) -> WorkspacePaletteRow? {
        let items = rows
        return items.indices.contains(selection) ? items[selection] : nil
    }

    func hasActions(at selection: Int) -> Bool { row(at: selection) != nil }

    func activate(at selection: Int) {
        guard let item = row(at: selection) else { return }
        coordinator.switchToWorkspace(item.workspace, allowRepeatCycle: false)
    }

    func secondary(at selection: Int) -> Bool {
        guard let item = row(at: selection) else { return false }
        coordinator.moveFocusedWindow(to: item.workspace, follow: false)
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let item = row(at: selection) else { return nil }
        return PopoverMenuContent(
            header: String(localized: "Workspace \(item.workspace.rawValue)"),
            items: [
                PopoverMenuItem(
                    title: String(localized: "Switch to Workspace"),
                    systemImage: "rectangle.split.2x2",
                    shortcut: "↵"
                ) {
                    coordinator.switchToWorkspace(item.workspace, allowRepeatCycle: false)
                },
                PopoverMenuItem(
                    title: String(localized: "Move Focused Window Here"),
                    systemImage: "arrow.right.square",
                    shortcut: "⌘↵"
                ) {
                    coordinator.moveFocusedWindow(to: item.workspace, follow: false)
                },
                PopoverMenuItem(
                    title: String(localized: "Move Window & Follow"),
                    systemImage: "arrow.up.forward.square"
                ) {
                    coordinator.moveFocusedWindow(to: item.workspace, follow: true)
                },
                PopoverMenuItem(
                    title: String(localized: "Send Active Tab Here"),
                    systemImage: "macwindow.on.rectangle"
                ) {
                    coordinator.moveFocusedTab(to: item.workspace, follow: false)
                },
                PopoverMenuItem(
                    title: String(localized: "Toggle Fullscreen Layout"),
                    systemImage: "rectangle.inset.filled",
                    startsSection: true
                ) {
                    coordinator.switchToWorkspace(item.workspace, allowRepeatCycle: false)
                    coordinator.toggleFullscreenLayout()
                },
                PopoverMenuItem(
                    title: coordinator.isPaused
                        ? String(localized: "Resume Tiling")
                        : String(localized: "Pause Tiling"),
                    systemImage: coordinator.isPaused ? "play.fill" : "pause.fill",
                    startsSection: true
                ) {
                    coordinator.togglePause()
                }
            ])
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let items = rows
        let selectedID = items.indices.contains(selection) ? items[selection].id : nil
        return AnyView(content(rows: items, selectedID: selectedID, scroll: scroll))
    }

    @ViewBuilder
    private func content(
        rows: [WorkspacePaletteRow], selectedID: String?, scroll: ScrollIntent
    ) -> some View {
        if rows.isEmpty {
            EmptyResults(text: String(localized: "No matching workspaces"))
        } else {
            WorkspacesListView(
                rows: rows, selectedID: selectedID, scroll: scroll,
                onActivate: { row in
                    coordinator.switchToWorkspace(row.workspace, allowRepeatCycle: false)
                })
        }
    }

    private func uniqueAppNames(_ chips: [TilingUISnapshot.WindowChip]) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        for chip in chips where seen.insert(chip.appName).inserted {
            names.append(chip.appName)
        }
        return names
    }
}

private struct WorkspacesListView: View {
    @Environment(\.metrics) private var metrics
    let rows: [WorkspacePaletteRow]
    let selectedID: String?
    let scroll: ScrollIntent
    let onActivate: (WorkspacePaletteRow) -> Void

    private var firstRowSelected: Bool { selectedID != nil && selectedID == rows.first?.id }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        WorkspaceRowView(row: row, selected: row.id == selectedID)
                            .selectionFrame(row.id == selectedID)
                            .contentShape(Rectangle())
                            .onTapGesture { onActivate(row) }
                    }
                }
                .padding(.horizontal, metrics.spacing.md)
                .padding(.vertical, metrics.spacing.md)
                .hideNativeScrollers()
                .scrollOriginAnchor()
            }
            .edgeDissolve()
            .thinScrollbar()
            .scrollFollowsSelection(scroll, row: selectedID, atOrigin: firstRowSelected, proxy: proxy)
        }
    }
}

private struct WorkspaceRowView: View {
    @Environment(\.metrics) private var metrics
    let row: WorkspacePaletteRow
    let selected: Bool
    @State private var hovered = false

    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    private var subtitle: String {
        var parts: [String] = []
        if row.isActive { parts.append(String(localized: "Active")) }
        if row.isFullscreenLayout { parts.append(String(localized: "Fullscreen Layout")) }
        if !row.displayLabel.isEmpty { parts.append(row.displayLabel) }
        if !row.appNames.isEmpty {
            parts.append(row.appNames.joined(separator: ", "))
        } else {
            parts.append(String(localized: "Empty"))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous)
                    .fill(row.isActive ? Theme.Colors.primaryAction : Theme.Colors.controlSurface)
                Text(row.workspace.rawValue)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(row.isActive ? Color.white : Theme.Colors.textPrimary)
            }
            .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)

            VStack(alignment: .leading, spacing: 0) {
                Text(String(localized: "Workspace \(row.workspace.rawValue)"))
                    .font(metrics.typography.rowTitle)
                    .lineLimit(1)
                Text(subtitle)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: metrics.spacing.md)
            let count = row.tileCount + row.floatCount
            if count > 0 {
                Text(String(localized: "\(count) windows"))
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.sm)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous).fill(fill))
        .armedHover($hovered)
        .accessibilityElement(children: .combine)
    }
}
