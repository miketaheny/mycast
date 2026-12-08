// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import AppKit
import Carbon
import SwiftUI

/// Liquid Glass Visual Workspace & Window Switcher (Spaceman's ⌘Tab Switcher + Desk Overview).
@MainActor
@Observable
final class TilingSwitcherState {
    enum FocusRow: Equatable {
        case apps
        case desks
    }

    var snapshot: TilingUISnapshot?
    var focusRow: FocusRow = .apps
    var selectedWindowID: UInt32?
    var selectedWorkspaceID: TilingWorkspaceID?
    var currentWorkspaceOnly = false
    var draggingWindowID: UInt32?
    var dropTargetWorkspace: TilingWorkspaceID?
    var dropTargetFloat = false
}

@MainActor
final class TilingSwitcherController {
    struct Actions {
        var onCommitWindow: (UInt32) -> Void
        var onCommitWorkspace: (TilingWorkspaceID) -> Void
        var onBringToCurrentWorkspace: (UInt32) -> Void
        var onToggleFloat: (UInt32) -> Void
        var onMoveWindowToWorkspace: (UInt32, TilingWorkspaceID) -> Void
        var onQuitApp: (String) -> Void
        var onHideApp: (String) -> Void
        var onDismiss: () -> Void
    }

    let state = TilingSwitcherState()
    private var panel: NSPanel?
    private var localKeyMonitor: Any?
    private var actions: Actions?

    var isVisible: Bool { panel != nil }

    func show(snapshot: TilingUISnapshot, initialBackwards: Bool = false, actions: Actions) {
        self.actions = actions
        state.snapshot = snapshot
        state.focusRow = .apps
        state.currentWorkspaceOnly = false
        let mru = snapshot.mruWindows
        if mru.count > 1 {
            state.selectedWindowID = initialBackwards ? mru.last?.windowID : mru[1].windowID
        } else {
            state.selectedWindowID = mru.first?.windowID
        }
        state.selectedWorkspaceID = state.selectedWindowID
            .flatMap { id in mru.first(where: { $0.windowID == id })?.workspace }
            ?? snapshot.focusedWorkspace

        openPanel()
    }

    func update(snapshot: TilingUISnapshot) {
        state.snapshot = snapshot
        if let selected = state.selectedWindowID,
            !snapshot.mruWindows.contains(where: { $0.windowID == selected })
        {
            state.selectedWindowID = snapshot.mruWindows.first?.windowID
        }
    }

    func commitAndHide() {
        guard isVisible else { return }
        let selectedWindow = state.selectedWindowID
        let selectedWS = state.selectedWorkspaceID
        let act = actions
        hide()
        if let selectedWindow {
            act?.onCommitWindow(selectedWindow)
        } else if let selectedWS {
            act?.onCommitWorkspace(selectedWS)
        }
    }

    func hide() {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        panel?.orderOut(nil)
        panel = nil
        state.draggingWindowID = nil
        state.dropTargetWorkspace = nil
        state.dropTargetFloat = false
    }

    func stepApp(backwards: Bool) {
        guard let snapshot = state.snapshot else { return }
        let list = filteredMRU(in: snapshot)
        guard !list.isEmpty else { return }
        // Group unique bundles in MRU order for app-row cycling.
        var uniqueApps: [TilingUISnapshot.WindowChip] = []
        var seen = Set<String>()
        for chip in list where seen.insert(chip.bundleID).inserted {
            uniqueApps.append(chip)
        }
        let currentBundle = state.selectedWindowID
            .flatMap { id in list.first(where: { $0.windowID == id })?.bundleID }
        let nextChip: TilingUISnapshot.WindowChip
        if let currentBundle, let idx = uniqueApps.firstIndex(where: { $0.bundleID == currentBundle }) {
            let nextIdx = (idx + (backwards ? -1 : 1) + uniqueApps.count) % uniqueApps.count
            nextChip = uniqueApps[nextIdx]
        } else {
            nextChip = uniqueApps[0]
        }
        state.focusRow = .apps
        state.selectedWindowID = nextChip.windowID
        state.selectedWorkspaceID = nextChip.workspace
    }

    func handleKey(keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        guard let snapshot = state.snapshot else { return }
        let shift = flags.contains(.shift)
        switch Int(keyCode) {
        case kVK_Escape:
            hide()
            actions?.onDismiss()
        case kVK_Return:
            commitAndHide()
        case kVK_Tab:
            stepApp(backwards: shift)
        case kVK_ANSI_Grave:
            cycleSameAppWindow(in: snapshot, backwards: shift)
        case kVK_LeftArrow, kVK_ANSI_H:
            if shift && Int(keyCode) == kVK_ANSI_H {
                if let bundle = selectedChip(in: snapshot)?.bundleID { actions?.onHideApp(bundle) }
            } else {
                stepWorkspace(in: snapshot, delta: -1)
            }
        case kVK_RightArrow, kVK_ANSI_L:
            stepWorkspace(in: snapshot, delta: 1)
        case kVK_DownArrow, kVK_ANSI_J:
            if state.focusRow == .apps {
                state.focusRow = .desks
            } else {
                stepWindowInSelectedWorkspace(in: snapshot)
            }
        case kVK_UpArrow, kVK_ANSI_K:
            state.focusRow = .apps
        case kVK_ANSI_D:
            state.currentWorkspaceOnly.toggle()
        case kVK_ANSI_M:
            if let id = state.selectedWindowID { actions?.onBringToCurrentWorkspace(id) }
        case kVK_ANSI_F:
            if let id = state.selectedWindowID { actions?.onToggleFloat(id) }
        case kVK_ANSI_Q:
            if let bundle = selectedChip(in: snapshot)?.bundleID { actions?.onQuitApp(bundle) }
        case kVK_ANSI_1...kVK_ANSI_9:
            if let number = digitForKeyCode(Int(keyCode)), let ws = TilingWorkspaceID.number(number) {
                selectWorkspace(ws, in: snapshot)
            }
        default:
            break
        }
    }

    private func openPanel() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let currentPanel = panel ?? makePanel()
        let content = TilingSwitcherView(
            state: state,
            onSelectWindow: { [weak self] id in
                self?.state.selectedWindowID = id
                self?.commitAndHide()
            },
            onSelectWorkspace: { [weak self] ws in
                self?.state.selectedWindowID = nil
                self?.state.selectedWorkspaceID = ws
                self?.commitAndHide()
            },
            onDropToWorkspace: { [weak self] windowID, ws in
                self?.actions?.onMoveWindowToWorkspace(windowID, ws)
            },
            onDropToFloat: { [weak self] windowID in
                self?.actions?.onToggleFloat(windowID)
            }
        ).motionScope()

        let host = NSHostingView(rootView: content)
        let width = min(screen.visibleFrame.width - 64, 960)
        let height: CGFloat = 310
        host.frame = NSRect(origin: .zero, size: CGSize(width: width, height: height))
        currentPanel.contentView = host
        let x = (screen.visibleFrame.midX - width / 2).rounded()
        let y = (screen.visibleFrame.midY - height / 2).rounded()
        currentPanel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        currentPanel.orderFrontRegardless()
        panel = currentPanel

        if localKeyMonitor == nil {
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
                self?.handleKey(keyCode: event.keyCode, flags: event.modifierFlags)
                return nil
            }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        return panel
    }

    private func filteredMRU(in snapshot: TilingUISnapshot) -> [TilingUISnapshot.WindowChip] {
        guard state.currentWorkspaceOnly, let current = snapshot.focusedWorkspace else {
            return snapshot.mruWindows
        }
        return snapshot.mruWindows.filter { $0.workspace == current }
    }

    private func selectedChip(in snapshot: TilingUISnapshot) -> TilingUISnapshot.WindowChip? {
        guard let id = state.selectedWindowID else { return nil }
        return snapshot.mruWindows.first { $0.windowID == id }
    }

    private func cycleSameAppWindow(in snapshot: TilingUISnapshot, backwards: Bool) {
        guard let current = selectedChip(in: snapshot) else { return }
        let sameApp = filteredMRU(in: snapshot).filter { $0.bundleID == current.bundleID }
        guard sameApp.count > 1,
            let idx = sameApp.firstIndex(where: { $0.windowID == current.windowID })
        else { return }
        let next = sameApp[(idx + (backwards ? -1 : 1) + sameApp.count) % sameApp.count]
        state.selectedWindowID = next.windowID
        state.selectedWorkspaceID = next.workspace
    }

    private func stepWorkspace(in snapshot: TilingUISnapshot, delta: Int) {
        let all = snapshot.displays.flatMap(\.workspaces)
        guard !all.isEmpty else { return }
        let current = state.selectedWorkspaceID ?? snapshot.focusedWorkspace
        let index = current.flatMap { id in all.firstIndex(where: { $0.id == id }) } ?? 0
        let next = all[(index + delta + all.count) % all.count]
        selectWorkspace(next.id, in: snapshot)
    }

    private func selectWorkspace(_ id: TilingWorkspaceID, in snapshot: TilingUISnapshot) {
        state.focusRow = .desks
        state.selectedWorkspaceID = id
        let ws = snapshot.displays.flatMap(\.workspaces).first { $0.id == id }
        state.selectedWindowID = ws?.tiles.first?.windowID ?? ws?.floats.first?.windowID
    }

    private func stepWindowInSelectedWorkspace(in snapshot: TilingUISnapshot) {
        guard let wsID = state.selectedWorkspaceID,
            let ws = snapshot.displays.flatMap(\.workspaces).first(where: { $0.id == wsID })
        else { return }
        let windows = (ws.tiles + ws.floats).map(\.windowID)
        state.selectedWindowID = TilingNavigation.cycleWindow(
            current: state.selectedWindowID, ordered: windows, backwards: false)
    }

    private func digitForKeyCode(_ code: Int) -> Int? {
        switch code {
        case kVK_ANSI_1: 1
        case kVK_ANSI_2: 2
        case kVK_ANSI_3: 3
        case kVK_ANSI_4: 4
        case kVK_ANSI_5: 5
        case kVK_ANSI_6: 6
        case kVK_ANSI_7: 7
        case kVK_ANSI_8: 8
        case kVK_ANSI_9: 9
        default: nil
        }
    }
}

private struct TilingSwitcherView: View {
    let state: TilingSwitcherState
    let onSelectWindow: (UInt32) -> Void
    let onSelectWorkspace: (TilingWorkspaceID) -> Void
    let onDropToWorkspace: (UInt32, TilingWorkspaceID) -> Void
    let onDropToFloat: (UInt32) -> Void

    var body: some View {
        if let snapshot = state.snapshot {
            VStack(spacing: Theme.Spacing.xl) {
                appRowPill(snapshot: snapshot)
                desksAndOrbsRow(snapshot: snapshot)
                footerLegend
            }
            .padding(Theme.Spacing.xl)
        }
    }

    private func appRowPill(snapshot: TilingUISnapshot) -> some View {
        let mru = state.currentWorkspaceOnly
            ? snapshot.mruWindows.filter { $0.workspace == snapshot.focusedWorkspace }
            : snapshot.mruWindows
        var apps: [(chip: TilingUISnapshot.WindowChip, count: Int)] = []
        var counts: [String: Int] = [:]
        for item in mru { counts[item.bundleID, default: 0] += 1 }
        var seen = Set<String>()
        for item in mru where seen.insert(item.bundleID).inserted {
            apps.append((item, counts[item.bundleID] ?? 1))
        }
        let selectedAppName = state.selectedWindowID
            .flatMap { id in mru.first(where: { $0.windowID == id })?.appName }
            ?? apps.first?.chip.appName ?? ""

        return VStack(spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.md) {
                ForEach(apps.prefix(12), id: \.chip.bundleID) { entry in
                    let isSelected = state.selectedWindowID.flatMap { id in
                        mru.first(where: { $0.windowID == id })?.bundleID == entry.chip.bundleID
                    } ?? false
                    Button {
                        onSelectWindow(entry.chip.windowID)
                    } label: {
                        VStack(spacing: Theme.Spacing.xxs) {
                            TilingAppIconView(bundleID: entry.chip.bundleID, size: 44)
                            HStack(spacing: 3) {
                                ForEach(0..<min(entry.count, 4), id: \.self) { _ in
                                    Circle()
                                        .fill(isSelected ? Theme.Colors.textPrimary : Theme.Colors.textTertiary)
                                        .frame(width: 4, height: 4)
                                }
                            }
                            .frame(height: 5)
                        }
                        .padding(Theme.Spacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                                .fill(isSelected ? Theme.Colors.selection : Color.clear))
                    }
                    .buttonStyle(.plain)
                    .draggable(String(entry.chip.windowID))
                }
            }
            if !selectedAppName.isEmpty {
                Text(selectedAppName)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.md)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
    }

    private func desksAndOrbsRow(snapshot: TilingUISnapshot) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.xl) {
                ForEach(snapshot.displays) { display in
                    HStack(spacing: Theme.Spacing.md) {
                        let desks = display.workspaces.filter {
                            $0.isActive || $0.isOccupied || $0.id == state.selectedWorkspaceID
                        }
                        ForEach(desks) { ws in
                            deskCard(ws: ws, isPortrait: display.display.isPortrait)
                        }
                    }
                }
                if !snapshot.floatingOrbs.isEmpty || state.draggingWindowID != nil {
                    floatingOrbsView(orbs: snapshot.floatingOrbs)
                }
            }
            .padding(.horizontal, Theme.Spacing.sm)
        }
        .opacity(state.focusRow == .desks || state.draggingWindowID != nil ? 1.0 : 0.85)
    }

    private func deskCard(ws: TilingUISnapshot.WorkspaceSummary, isPortrait: Bool) -> some View {
        let isSelected = state.selectedWorkspaceID == ws.id
        let isDrop = state.dropTargetWorkspace == ws.id
        let cardSize = isPortrait ? CGSize(width: 72, height: 100) : CGSize(width: 118, height: 74)
        return Button {
            onSelectWorkspace(ws.id)
        } label: {
            ZStack(alignment: .topLeading) {
                TilingMiniLayoutView(workspace: ws, isPortrait: isPortrait, size: cardSize)
                Text(ws.id.rawValue)
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(isSelected ? Theme.Colors.primaryAction : Theme.Colors.controlSurface))
                    .foregroundStyle(isSelected ? Color.white : Theme.Colors.textPrimary)
                    .padding(5)
            }
            .padding(Theme.Spacing.xs)
            .background(GlassEffectView())
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
                    .strokeBorder(
                        isDrop || isSelected ? Theme.Colors.primaryAction : Color.clear,
                        lineWidth: 2))
        }
        .buttonStyle(.plain)
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first, let windowID = UInt32(raw) else { return false }
            onDropToWorkspace(windowID, ws.id)
            return true
        } isTargeted: { targeted in
            state.dropTargetWorkspace = targeted ? ws.id : nil
        }
    }

    private func floatingOrbsView(orbs: [TilingUISnapshot.WindowChip]) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            ForEach(orbs.prefix(6)) { orb in
                Button {
                    onSelectWindow(orb.windowID)
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        TilingAppIconView(bundleID: orb.bundleID, size: 24)
                            .padding(Theme.Spacing.md)
                            .background(GlassEffectView())
                            .clipShape(Circle())
                        if orb.isPinned || orb.isScratchpad {
                            Image(systemName: orb.isPinned ? "pin.fill" : "tray.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.Colors.textPrimary)
                                .padding(3)
                                .background(Circle().fill(Theme.Colors.primaryAction))
                        }
                    }
                }
                .buttonStyle(.plain)
                .draggable(String(orb.windowID))
            }
        }
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first, let windowID = UInt32(raw) else { return false }
            onDropToFloat(windowID)
            return true
        } isTargeted: { targeted in
            state.dropTargetFloat = targeted
        }
    }

    private var footerLegend: some View {
        HStack(spacing: Theme.Spacing.lg) {
            Text("Tab / ⇧Tab: Apps")
            Text("← →: Workspaces")
            Text("M: Bring here")
            Text("F: Float")
            Text("D: Current workspace")
            Text("Esc: Close")
        }
        .font(.caption2)
        .foregroundStyle(Theme.Colors.textSecondary)
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.xs)
        .background(GlassEffectView())
        .clipShape(Capsule())
    }
}
