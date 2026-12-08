// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import CoreGraphics
import Foundation

/// Connected display metadata in AX coordinate space.
struct TilingDisplay: Equatable, Hashable, Codable, Sendable, Identifiable {
    var uuid: String
    var name: String
    var frame: CGRect
    var visibleFrame: CGRect
    var isMain: Bool
    var isBuiltin: Bool

    var id: String { uuid }
    var isPortrait: Bool { visibleFrame.height > visibleFrame.width }

    /// Orders displays physically left-to-right, then top-to-bottom.
    static func physicallyOrdered(_ displays: [TilingDisplay]) -> [TilingDisplay] {
        displays.sorted { lhs, rhs in
            if abs(lhs.frame.minX - rhs.frame.minX) > 4 { return lhs.frame.minX < rhs.frame.minX }
            if abs(lhs.frame.minY - rhs.frame.minY) > 4 { return lhs.frame.minY < rhs.frame.minY }
            return lhs.uuid < rhs.uuid
        }
    }

    /// Disambiguates displays that share a product name ("left"/"right" or numbered).
    static func labels(
        for displays: [TilingDisplay], physicalDisambiguation: Bool
    ) -> [String: String] {
        let ordered = physicallyOrdered(displays)
        var counts: [String: Int] = [:]
        for display in ordered { counts[display.name, default: 0] += 1 }
        var seen: [String: Int] = [:]
        var result: [String: String] = [:]
        for display in ordered {
            let total = counts[display.name] ?? 1
            if total <= 1 {
                result[display.uuid] = display.name
                continue
            }
            let index = seen[display.name, default: 0]
            seen[display.name] = index + 1
            if physicalDisambiguation && total == 2 {
                let tag = index == 0 ? String(localized: "left") : String(localized: "right")
                result[display.uuid] = "\(display.name) (\(tag))"
            } else {
                result[display.uuid] = "\(display.name) \(index + 1)"
            }
        }
        return result
    }

    /// True only on laptops running strictly on their built-in display with no external monitor.
    static func isBuiltinOnlyTopology(_ displays: [TilingDisplay]) -> Bool {
        !displays.isEmpty && displays.allSatisfy(\.isBuiltin)
    }
}

/// A live desktop window read from Accessibility and CoreGraphics.
struct TilingLiveWindow: Equatable, Sendable {
    var windowID: UInt32
    var pid: Int32
    var bundleID: String
    var appName: String
    var title: String
    var documentPath: String?
    var frame: CGRect
    var isResizable: Bool
    var isDialog: Bool
    var isMinimized: Bool
    var isHiddenApp: Bool
    var isNativeFullScreen: Bool
    var isFocused: Bool
}

/// Residency mode of a managed window: mutually exclusive so a window is never tiled and floating.
enum TilingWindowResidency: Equatable, Codable, Sendable {
    case tiled(workspace: TilingWorkspaceID, slot: TilingSlotID)
    case floating(workspace: TilingWorkspaceID)
    case pinned(homeWorkspace: TilingWorkspaceID)
    case scratchpad(shownOn: TilingWorkspaceID?)
}

/// Logical window record kept by the engine across native-tab replacements and workspace switches.
struct TilingWindowRecord: Equatable, Codable, Sendable {
    var windowID: UInt32
    var pid: Int32
    var bundleID: String
    var appName: String
    var residency: TilingWindowResidency
    var lastFrame: CGRect
    var lastFloatFrame: CGRect?
    var forcedByRule: Bool
}

/// Per-workspace state: split tree, Fullscreen Layout mode, and remembered focus.
struct TilingWorkspaceState: Equatable, Codable, Sendable {
    var id: TilingWorkspaceID
    var tree: TilingLayoutTree
    var fullscreenLayout: Bool
    /// Held while every tile is temporarily hidden/minimized/native-fullscreen.
    var heldFullscreenLayout: Bool
    var rememberedTile: TilingSlotID?
    var rememberedFocusWindowID: UInt32?

    init(id: TilingWorkspaceID) {
        self.id = id
        self.tree = TilingLayoutTree()
        self.fullscreenLayout = false
        self.heldFullscreenLayout = false
        self.rememberedTile = nil
        self.rememberedFocusWindowID = nil
    }
}

/// Title-free UI snapshot consumed by Workspace HUD, Menu Bar, Window Overlay, and Switcher.
struct TilingUISnapshot: Equatable, Sendable {
    struct WindowChip: Equatable, Identifiable, Sendable {
        var windowID: UInt32
        var slot: TilingSlotID?
        var bundleID: String
        var appName: String
        var normalizedRect: CGRect
        var isFocused: Bool
        var isFloating: Bool
        var isPinned: Bool
        var isScratchpad: Bool
        var workspace: TilingWorkspaceID?

        var id: UInt32 { windowID }
    }

    struct WorkspaceSummary: Equatable, Identifiable, Sendable {
        var id: TilingWorkspaceID
        var displayUUID: String
        var isActive: Bool
        var isFullscreenLayout: Bool
        var isOccupied: Bool
        var tiles: [WindowChip]
        var floats: [WindowChip]
    }

    struct DisplaySummary: Equatable, Identifiable, Sendable {
        var id: String { display.uuid }
        var display: TilingDisplay
        var label: String
        var activeWorkspace: TilingWorkspaceID
        var workspaces: [WorkspaceSummary]
    }

    var isPaused: Bool
    var focusedDisplayUUID: String?
    var focusedWorkspace: TilingWorkspaceID?
    var focusedWindowID: UInt32?
    var displays: [DisplaySummary]
    var mruWindows: [WindowChip]
    var floatingOrbs: [WindowChip]
}

/// Pure, deterministic state machine governing workspaces, tiling, tabs, scratchpad, and history.
struct TilingEngineState: Codable, Equatable, Sendable {
    var nextSlotRaw: UInt64 = 1
    var workspaces: [TilingWorkspaceID: TilingWorkspaceState] = [:]
    var windows: [UInt32: TilingWindowRecord] = [:]
    /// Active workspace currently shown on each display UUID.
    var activeByDisplay: [String: TilingWorkspaceID] = [:]
    /// Per-display lane history for replacement when a workspace moves off a display.
    var displayHistory: [String: [TilingWorkspaceID]] = [:]
    /// Global workspace back-and-forth history (most recent last).
    var focusHistory: [TilingWorkspaceID] = []
    /// Most-recently-focused window IDs across all workspaces (most recent first).
    var windowMRU: [UInt32] = []
    /// Most-recently-focused tile slots (most recent first) for recent-focus directional navigation.
    var tileRecency: [TilingSlotID] = []
    /// Scratchpad queue in summon order.
    var scratchpadQueue: [UInt32] = []
    /// Learned minimum window sizes keyed by bundle ID.
    var learnedMinimums: [String: CGSize] = [:]
    /// Empty workspace explicitly chosen on another display (when `emptyWorkspaceFocus` is enabled).
    var focusedEmptyWorkspace: TilingWorkspaceID?

    mutating func allocateSlot() -> TilingSlotID {
        let id = TilingSlotID(rawValue: nextSlotRaw)
        nextSlotRaw += 1
        return id
    }

    // MARK: - Display & Workspace Resolution

    func enabledWorkspaces(
        assignments: [TilingWorkspaceAssignment], rules: [TilingRule], extraNamed: [TilingWorkspaceID]
    ) -> [TilingWorkspaceID] {
        var set = Set(TilingWorkspaceID.numbered)
        for assignment in assignments { set.insert(assignment.workspace) }
        for rule in rules {
            if case .route(let ws, _) = rule.action { set.insert(ws) }
        }
        for id in extraNamed { set.insert(id) }
        // Retain any named workspace still referenced by active state or live windows.
        for ws in activeByDisplay.values { set.insert(ws) }
        for (ws, state) in workspaces where !state.tree.isEmpty || state.fullscreenLayout {
            set.insert(ws)
        }
        for window in windows.values {
            switch window.residency {
            case .tiled(let ws, _), .floating(let ws), .pinned(let ws): set.insert(ws)
            case .scratchpad(let shown):
                if let shown { set.insert(shown) }
            }
        }
        return set.sorted()
    }

    func resolveDisplay(
        for workspace: TilingWorkspaceID,
        displays: [TilingDisplay],
        assignments: [TilingWorkspaceAssignment]
    ) -> TilingDisplay? {
        guard !displays.isEmpty else { return nil }
        let mainDisplay = displays.first(where: \.isMain) ?? displays[0]
        let secondaryDisplay = displays.first(where: { $0.uuid != mainDisplay.uuid }) ?? mainDisplay
        let selector = assignments.first(where: { $0.workspace == workspace })?.monitor
            ?? workspace.defaultDisplaySelector

        switch selector {
        case .main:
            return mainDisplay
        case .secondary:
            return secondaryDisplay
        case .uuid(let uuid):
            return displays.first(where: { $0.uuid.caseInsensitiveCompare(uuid) == .orderedSame }) ?? mainDisplay
        case .name(let name):
            return displays.first(where: { $0.name == name }) ?? mainDisplay
        }
    }

    func workspaces(
        on display: TilingDisplay,
        allDisplays: [TilingDisplay],
        assignments: [TilingWorkspaceAssignment],
        rules: [TilingRule],
        extraNamed: [TilingWorkspaceID],
        customOrder: [TilingWorkspaceID]
    ) -> [TilingWorkspaceID] {
        let enabled = enabledWorkspaces(assignments: assignments, rules: rules, extraNamed: extraNamed)
        let assigned = enabled.filter {
            resolveDisplay(for: $0, displays: allDisplays, assignments: assignments)?.uuid == display.uuid
        }
        return TilingWorkspaceID.ordered(assigned, customOrder: customOrder)
    }

    mutating func ensureActiveWorkspaces(
        displays: [TilingDisplay],
        assignments: [TilingWorkspaceAssignment],
        rules: [TilingRule],
        extraNamed: [TilingWorkspaceID],
        customOrder: [TilingWorkspaceID]
    ) {
        for display in displays {
            let owned = workspaces(
                on: display, allDisplays: displays, assignments: assignments,
                rules: rules, extraNamed: extraNamed, customOrder: customOrder)
            if let current = activeByDisplay[display.uuid], owned.contains(current) {
                continue
            }
            if let first = owned.first {
                activeByDisplay[display.uuid] = first
                recordDisplayHistory(first, on: display.uuid)
            }
        }
    }

    // MARK: - Window Adoption & Reconciliation

    /// Reconciles live windows against logical slots, preserving slots across native-tab switches.
    mutating func reconcile(
        liveWindows: [TilingLiveWindow],
        displays: [TilingDisplay],
        layoutMode: TilingLayoutMode,
        spacing: TilingSpacing,
        assignments: [TilingWorkspaceAssignment],
        rules: [TilingRule],
        extraNamed: [TilingWorkspaceID],
        customOrder: [TilingWorkspaceID],
        pendingTabDetach: (pid: Int32, target: TilingWorkspaceID)? = nil,
        recalledWorkspaces: [UInt32: (workspace: TilingWorkspaceID, floating: Bool, pinned: Bool)] = [:]
    ) {
        ensureActiveWorkspaces(
            displays: displays, assignments: assignments, rules: rules,
            extraNamed: extraNamed, customOrder: customOrder)
        let liveByID = Dictionary(uniqueKeysWithValues: liveWindows.map { ($0.windowID, $0) })
        let activeSet = Set(activeByDisplay.values)

        // 1. Detect native-tab replacements: one window of an app disappeared and one appeared at its frame.
        let disappeared = windows.values.filter { liveByID[$0.windowID] == nil }
        let newlyAppeared = liveWindows.filter { windows[$0.windowID] == nil && !$0.isMinimized && !$0.isNativeFullScreen }
        var replacedIncoming = Set<UInt32>()

        for oldRecord in disappeared {
            let oldWorkspace: TilingWorkspaceID? = workspace(of: oldRecord.residency)
            if let oldWorkspace, !activeSet.contains(oldWorkspace) {
                // Hidden-workspace windows stay registered unless their process vanished.
                continue
            }
            let sameAppIncoming = newlyAppeared.filter {
                $0.pid == oldRecord.pid && !replacedIncoming.contains($0.windowID)
            }
            if sameAppIncoming.count == 1, let incoming = sameAppIncoming.first,
                framesCloseForTabReplacement(oldRecord.lastFrame, incoming.frame)
            {
                replacedIncoming.insert(incoming.windowID)
                replacePhysicalWindow(oldID: oldRecord.windowID, with: incoming)
            }
        }

        // 2. Retire truly closed windows on visible workspaces (or dead processes).
        let livePIDs = Set(liveWindows.map(\.pid))
        for record in Array(windows.values) where liveByID[record.windowID] == nil {
            let ws = workspace(of: record.residency)
            let isOnActive = ws.map { activeSet.contains($0) } ?? true
            if isOnActive || !livePIDs.contains(record.pid) {
                retireWindow(
                    windowID: record.windowID, layoutMode: layoutMode,
                    displays: displays, assignments: assignments, spacing: spacing)
            }
        }

        // 3. Update existing live windows (focus, frames, minimized/fullscreen holds).
        for live in liveWindows {
            guard var record = windows[live.windowID] else { continue }
            if live.isMinimized || live.isNativeFullScreen {
                if case .tiled(let ws, let slot) = record.residency {
                    var state = workspaces[ws] ?? TilingWorkspaceState(id: ws)
                    let display = resolveDisplay(for: ws, displays: displays, assignments: assignments)
                    _ = state.tree.remove(
                        slot, mode: layoutMode,
                        displayBounds: display?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900),
                        spacing: spacing)
                    if state.tree.isEmpty && state.fullscreenLayout {
                        state.heldFullscreenLayout = true
                        state.fullscreenLayout = false
                    }
                    workspaces[ws] = state
                    windows.removeValue(forKey: live.windowID)
                }
                continue
            }
            record.lastFrame = live.frame
            if case .floating = record.residency { record.lastFloatFrame = live.frame }
            if case .pinned = record.residency { record.lastFloatFrame = live.frame }
            windows[live.windowID] = record
            if live.isFocused {
                recordFocus(windowID: live.windowID)
            }
        }

        // 4. Adopt newly appeared windows according to pending tab detach, rules, recall, or active display.
        let enabledSet = Set(enabledWorkspaces(assignments: assignments, rules: rules, extraNamed: extraNamed))
        for live in newlyAppeared where !replacedIncoming.contains(live.windowID) {
            guard !live.isMinimized, !live.isHiddenApp, !live.isNativeFullScreen else { continue }
            let disposition = TilingRuleEngine.evaluate(
                bundleID: live.bundleID, title: live.title,
                isResizable: live.isResizable, isDialog: live.isDialog, rules: rules)
            if disposition.management == .ignore { continue }

            let hostDisplay = display(containing: live.frame, in: displays)
                ?? displays.first(where: \.isMain) ?? displays.first
            let fallbackWS = hostDisplay.flatMap { activeByDisplay[$0.uuid] }
                ?? TilingWorkspaceID.number(1)!

            var targetWS = fallbackWS
            var management = disposition.management

            if let pending = pendingTabDetach, pending.pid == live.pid, enabledSet.contains(pending.target) {
                targetWS = pending.target
            } else if let routed = disposition.routedWorkspace, enabledSet.contains(routed) {
                let appAlreadyHasWindow = windows.values.contains {
                    $0.bundleID.caseInsensitiveCompare(live.bundleID) == .orderedSame
                }
                if disposition.routeScope == .all || !appAlreadyHasWindow {
                    targetWS = routed
                }
            } else if let recalled = recalledWorkspaces[live.windowID], enabledSet.contains(recalled.workspace) {
                targetWS = recalled.workspace
                if recalled.pinned { management = .pin } else if recalled.floating { management = .float }
            }

            adoptWindow(
                live, workspace: targetWS, management: management,
                forcedByRule: disposition.matchedRuleID != nil,
                layoutMode: layoutMode, displays: displays, assignments: assignments, spacing: spacing)
        }
    }

    private mutating func adoptWindow(
        _ live: TilingLiveWindow, workspace ws: TilingWorkspaceID,
        management: TilingWindowDisposition.Management, forcedByRule: Bool,
        layoutMode: TilingLayoutMode, displays: [TilingDisplay],
        assignments: [TilingWorkspaceAssignment], spacing: TilingSpacing
    ) {
        switch management {
        case .ignore:
            return
        case .float:
            windows[live.windowID] = TilingWindowRecord(
                windowID: live.windowID, pid: live.pid, bundleID: live.bundleID,
                appName: live.appName, residency: .floating(workspace: ws),
                lastFrame: live.frame, lastFloatFrame: live.frame, forcedByRule: forcedByRule)
        case .pin:
            windows[live.windowID] = TilingWindowRecord(
                windowID: live.windowID, pid: live.pid, bundleID: live.bundleID,
                appName: live.appName, residency: .pinned(homeWorkspace: ws),
                lastFrame: live.frame, lastFloatFrame: live.frame, forcedByRule: forcedByRule)
        case .tile:
            let slot = allocateSlot()
            var state = workspaces[ws] ?? TilingWorkspaceState(id: ws)
            if state.heldFullscreenLayout {
                state.fullscreenLayout = true
                state.heldFullscreenLayout = false
            }
            let display = resolveDisplay(for: ws, displays: displays, assignments: assignments)
            let bounds = display?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            state.tree.insert(
                slot, mode: layoutMode, anchor: state.rememberedTile,
                displayBounds: bounds, spacing: spacing)
            state.rememberedTile = slot
            workspaces[ws] = state
            windows[live.windowID] = TilingWindowRecord(
                windowID: live.windowID, pid: live.pid, bundleID: live.bundleID,
                appName: live.appName, residency: .tiled(workspace: ws, slot: slot),
                lastFrame: live.frame, lastFloatFrame: nil, forcedByRule: forcedByRule)
        }
        if live.isFocused { recordFocus(windowID: live.windowID) }
    }

    private mutating func replacePhysicalWindow(oldID: UInt32, with incoming: TilingLiveWindow) {
        guard var record = windows.removeValue(forKey: oldID) else { return }
        record.windowID = incoming.windowID
        record.lastFrame = incoming.frame
        windows[incoming.windowID] = record
        if let idx = windowMRU.firstIndex(of: oldID) { windowMRU[idx] = incoming.windowID }
        if let idx = scratchpadQueue.firstIndex(of: oldID) { scratchpadQueue[idx] = incoming.windowID }
        for (ws, var state) in workspaces where state.rememberedFocusWindowID == oldID {
            state.rememberedFocusWindowID = incoming.windowID
            workspaces[ws] = state
        }
    }

    mutating func retireWindow(
        windowID: UInt32, layoutMode: TilingLayoutMode,
        displays: [TilingDisplay], assignments: [TilingWorkspaceAssignment], spacing: TilingSpacing
    ) {
        guard let record = windows.removeValue(forKey: windowID) else { return }
        windowMRU.removeAll { $0 == windowID }
        scratchpadQueue.removeAll { $0 == windowID }
        if case .tiled(let ws, let slot) = record.residency {
            tileRecency.removeAll { $0 == slot }
            var state = workspaces[ws] ?? TilingWorkspaceState(id: ws)
            let display = resolveDisplay(for: ws, displays: displays, assignments: assignments)
            _ = state.tree.remove(
                slot, mode: layoutMode,
                displayBounds: display?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900),
                spacing: spacing)
            if state.rememberedTile == slot { state.rememberedTile = state.tree.slots.last }
            if state.rememberedFocusWindowID == windowID { state.rememberedFocusWindowID = nil }
            if state.tree.isEmpty { state.fullscreenLayout = false }
            workspaces[ws] = state
        }
    }

    // MARK: - Workspace Actions

    enum SwitchOutcome: Equatable, Sendable {
        case switched(displayUUID: String, from: TilingWorkspaceID, to: TilingWorkspaceID, focusWindowID: UInt32?)
        case focusedExisting(workspace: TilingWorkspaceID, focusWindowID: UInt32?)
        case cycledTile(workspace: TilingWorkspaceID, focusWindowID: UInt32)
        case noChange
    }

    mutating func switchToWorkspace(
        _ target: TilingWorkspaceID,
        displays: [TilingDisplay],
        assignments: [TilingWorkspaceAssignment],
        focusedWindowID: UInt32?,
        allowRepeatCycle: Bool,
        emptyWorkspaceFocusEnabled: Bool
    ) -> SwitchOutcome {
        guard let targetDisplay = resolveDisplay(for: target, displays: displays, assignments: assignments)
        else { return .noChange }

        let currentOnTarget = activeByDisplay[targetDisplay.uuid]
        let focusedWS = focusedWindowID.flatMap { windows[$0].flatMap { workspace(of: $0.residency) } }
        let focusedDisplayUUID = focusedWS.flatMap {
            resolveDisplay(for: $0, displays: displays, assignments: assignments)?.uuid
        }

        if currentOnTarget == target {
            let orderedTiles = tileWindowIDs(in: target)
            if allowRepeatCycle, focusedWS == target, orderedTiles.count > 1,
                let nextID = TilingNavigation.cycleWindow(
                    current: focusedWindowID, ordered: orderedTiles, backwards: false)
            {
                recordFocus(windowID: nextID)
                return .cycledTile(workspace: target, focusWindowID: nextID)
            }
            if focusedDisplayUUID != targetDisplay.uuid {
                if let focusID = preferredFocusWindow(in: target) {
                    recordFocus(windowID: focusID)
                    return .focusedExisting(workspace: target, focusWindowID: focusID)
                }
                if emptyWorkspaceFocusEnabled { focusedEmptyWorkspace = target }
                return .focusedExisting(workspace: target, focusWindowID: nil)
            }
            return .noChange
        }

        // Hide any shown scratchpad window on the outgoing workspace.
        if let outgoing = currentOnTarget {
            hideShownScratchpad(on: outgoing)
        }

        let previous = currentOnTarget ?? target
        activeByDisplay[targetDisplay.uuid] = target
        recordDisplayHistory(target, on: targetDisplay.uuid)
        recordWorkspaceHistory(target)

        if let focusID = preferredFocusWindow(in: target) {
            focusedEmptyWorkspace = nil
            recordFocus(windowID: focusID)
            return .switched(
                displayUUID: targetDisplay.uuid, from: previous, to: target, focusWindowID: focusID)
        }
        if emptyWorkspaceFocusEnabled && focusedDisplayUUID != targetDisplay.uuid {
            focusedEmptyWorkspace = target
        } else {
            focusedEmptyWorkspace = nil
        }
        return .switched(
            displayUUID: targetDisplay.uuid, from: previous, to: target, focusWindowID: nil)
    }

    mutating func backAndForthTarget(currentWorkspace: TilingWorkspaceID?) -> TilingWorkspaceID? {
        guard let currentWorkspace else { return focusHistory.last }
        return focusHistory.last(where: { $0 != currentWorkspace })
    }

    mutating func moveWindow(
        _ windowID: UInt32, to target: TilingWorkspaceID,
        layoutMode: TilingLayoutMode, displays: [TilingDisplay],
        assignments: [TilingWorkspaceAssignment], spacing: TilingSpacing
    ) -> Bool {
        guard var record = windows[windowID] else { return false }
        let source = workspace(of: record.residency)
        guard source != target else { return false }

        // Remove from source residency.
        if case .tiled(let oldWS, let oldSlot) = record.residency {
            var oldState = workspaces[oldWS] ?? TilingWorkspaceState(id: oldWS)
            let oldDisplay = resolveDisplay(for: oldWS, displays: displays, assignments: assignments)
            _ = oldState.tree.remove(
                oldSlot, mode: layoutMode,
                displayBounds: oldDisplay?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900),
                spacing: spacing)
            if oldState.rememberedTile == oldSlot { oldState.rememberedTile = oldState.tree.slots.last }
            if oldState.tree.isEmpty { oldState.fullscreenLayout = false }
            workspaces[oldWS] = oldState
            tileRecency.removeAll { $0 == oldSlot }
        } else if case .scratchpad = record.residency {
            scratchpadQueue.removeAll { $0 == windowID }
        }

        let targetDisplay = resolveDisplay(for: target, displays: displays, assignments: assignments)
        let targetBounds = targetDisplay?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        switch record.residency {
        case .floating, .pinned:
            record.residency = .floating(workspace: target)
        case .tiled, .scratchpad:
            let newSlot = allocateSlot()
            var newState = workspaces[target] ?? TilingWorkspaceState(id: target)
            if newState.heldFullscreenLayout {
                newState.fullscreenLayout = true
                newState.heldFullscreenLayout = false
            }
            newState.tree.insert(
                newSlot, mode: layoutMode, anchor: newState.rememberedTile,
                displayBounds: targetBounds, spacing: spacing)
            newState.rememberedTile = newSlot
            workspaces[target] = newState
            record.residency = .tiled(workspace: target, slot: newSlot)
        }
        windows[windowID] = record
        return true
    }

    // MARK: - Float, Pin, Fullscreen Layout, Scratchpad

    mutating func toggleFloat(
        windowID: UInt32, layoutMode: TilingLayoutMode,
        displays: [TilingDisplay], assignments: [TilingWorkspaceAssignment], spacing: TilingSpacing
    ) -> CGRect? {
        guard var record = windows[windowID] else { return nil }
        switch record.residency {
        case .tiled(let ws, let slot):
            var state = workspaces[ws] ?? TilingWorkspaceState(id: ws)
            let display = resolveDisplay(for: ws, displays: displays, assignments: assignments)
            let bounds = display?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            let tileFrame = state.tree.layoutFrames(in: bounds, spacing: spacing).frames[slot]
            _ = state.tree.remove(slot, mode: layoutMode, displayBounds: bounds, spacing: spacing)
            if state.rememberedTile == slot { state.rememberedTile = state.tree.slots.last }
            if state.tree.isEmpty { state.fullscreenLayout = false }
            workspaces[ws] = state
            tileRecency.removeAll { $0 == slot }

            let floatFrame = record.lastFloatFrame
                .map { TilingParking.recoveryFrame(for: $0, on: [bounds]) }
                ?? TilingParking.initialFloatFrame(in: bounds, previousTileFrame: tileFrame)
            record.residency = .floating(workspace: ws)
            record.lastFloatFrame = floatFrame
            record.lastFrame = floatFrame
            windows[windowID] = record
            return floatFrame

        case .floating(let ws), .pinned(let ws):
            let slot = allocateSlot()
            var state = workspaces[ws] ?? TilingWorkspaceState(id: ws)
            let display = resolveDisplay(for: ws, displays: displays, assignments: assignments)
            let bounds = display?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            state.tree.insert(
                slot, mode: layoutMode, anchor: state.rememberedTile,
                displayBounds: bounds, spacing: spacing)
            state.rememberedTile = slot
            workspaces[ws] = state
            record.residency = .tiled(workspace: ws, slot: slot)
            windows[windowID] = record
            return state.tree.layoutFrames(
                in: bounds, spacing: spacing, fullscreenLayout: state.fullscreenLayout).frames[slot]

        case .scratchpad(let shownOn):
            let ws = shownOn ?? activeByDisplay.values.first ?? TilingWorkspaceID.number(1)!
            scratchpadQueue.removeAll { $0 == windowID }
            let slot = allocateSlot()
            var state = workspaces[ws] ?? TilingWorkspaceState(id: ws)
            let display = resolveDisplay(for: ws, displays: displays, assignments: assignments)
            let bounds = display?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            state.tree.insert(
                slot, mode: layoutMode, anchor: state.rememberedTile,
                displayBounds: bounds, spacing: spacing)
            workspaces[ws] = state
            record.residency = .tiled(workspace: ws, slot: slot)
            windows[windowID] = record
            return state.tree.layoutFrames(in: bounds, spacing: spacing).frames[slot]
        }
    }

    mutating func togglePin(
        windowID: UInt32, layoutMode: TilingLayoutMode,
        displays: [TilingDisplay], assignments: [TilingWorkspaceAssignment], spacing: TilingSpacing
    ) -> Bool {
        guard var record = windows[windowID] else { return false }
        switch record.residency {
        case .pinned(let home):
            record.residency = .floating(workspace: home)
            windows[windowID] = record
            return false
        case .floating(let ws):
            record.residency = .pinned(homeWorkspace: ws)
            windows[windowID] = record
            return true
        case .tiled(let ws, _):
            _ = toggleFloat(
                windowID: windowID, layoutMode: layoutMode,
                displays: displays, assignments: assignments, spacing: spacing)
            guard var floated = windows[windowID] else { return false }
            floated.residency = .pinned(homeWorkspace: ws)
            windows[windowID] = floated
            return true
        case .scratchpad(let shownOn):
            let ws = shownOn ?? activeByDisplay.values.first ?? TilingWorkspaceID.number(1)!
            scratchpadQueue.removeAll { $0 == windowID }
            record.residency = .pinned(homeWorkspace: ws)
            windows[windowID] = record
            return true
        }
    }

    @discardableResult
    mutating func toggleFullscreenLayout(on workspace: TilingWorkspaceID) -> Bool {
        var state = workspaces[workspace] ?? TilingWorkspaceState(id: workspace)
        guard !state.tree.isEmpty else { return false }
        state.fullscreenLayout.toggle()
        state.heldFullscreenLayout = false
        workspaces[workspace] = state
        return state.fullscreenLayout
    }

    enum ScratchpadAction: Equatable, Sendable {
        case parked(windowID: UInt32, fallbackFocus: UInt32?)
        case summoned(windowID: UInt32, frame: CGRect)
        case hidden(windowID: UInt32, fallbackFocus: UInt32?)
        case untaggedAndTiled(windowID: UInt32, workspace: TilingWorkspaceID)
        case empty
    }

    mutating func markOrUnmarkScratchpad(
        windowID: UInt32, currentWorkspace: TilingWorkspaceID,
        layoutMode: TilingLayoutMode, displays: [TilingDisplay],
        assignments: [TilingWorkspaceAssignment], spacing: TilingSpacing
    ) -> ScratchpadAction {
        guard var record = windows[windowID] else { return .empty }
        if case .scratchpad = record.residency {
            scratchpadQueue.removeAll { $0 == windowID }
            let slot = allocateSlot()
            var state = workspaces[currentWorkspace] ?? TilingWorkspaceState(id: currentWorkspace)
            let display = resolveDisplay(for: currentWorkspace, displays: displays, assignments: assignments)
            let bounds = display?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            state.tree.insert(
                slot, mode: layoutMode, anchor: state.rememberedTile,
                displayBounds: bounds, spacing: spacing)
            workspaces[currentWorkspace] = state
            record.residency = .tiled(workspace: currentWorkspace, slot: slot)
            windows[windowID] = record
            return .untaggedAndTiled(windowID: windowID, workspace: currentWorkspace)
        }

        let oldWS = workspace(of: record.residency) ?? currentWorkspace
        if case .tiled(let ws, let slot) = record.residency {
            var state = workspaces[ws] ?? TilingWorkspaceState(id: ws)
            let display = resolveDisplay(for: ws, displays: displays, assignments: assignments)
            _ = state.tree.remove(
                slot, mode: layoutMode,
                displayBounds: display?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900),
                spacing: spacing)
            if state.rememberedTile == slot { state.rememberedTile = state.tree.slots.last }
            if state.tree.isEmpty { state.fullscreenLayout = false }
            workspaces[ws] = state
            tileRecency.removeAll { $0 == slot }
        }
        record.residency = .scratchpad(shownOn: nil)
        windows[windowID] = record
        scratchpadQueue.removeAll { $0 == windowID }
        scratchpadQueue.append(windowID)
        return .parked(windowID: windowID, fallbackFocus: preferredFocusWindow(in: oldWS))
    }

    mutating func toggleScratchpad(
        on workspace: TilingWorkspaceID, displayBounds: CGRect
    ) -> ScratchpadAction {
        scratchpadQueue.removeAll { windows[$0] == nil }
        guard !scratchpadQueue.isEmpty else { return .empty }

        // If one is already shown on this workspace, hide it and rotate it to the back.
        if let shownID = scratchpadQueue.first(where: {
            if case .scratchpad(let shown) = windows[$0]?.residency { return shown == workspace }
            return false
        }), var record = windows[shownID] {
            record.residency = .scratchpad(shownOn: nil)
            windows[shownID] = record
            scratchpadQueue.removeAll { $0 == shownID }
            scratchpadQueue.append(shownID)
            return .hidden(windowID: shownID, fallbackFocus: preferredFocusWindow(in: workspace))
        }

        let nextID = scratchpadQueue[0]
        guard var record = windows[nextID] else { return .empty }
        let frame = TilingParking.scratchpadFrame(
            in: displayBounds, rememberedSize: record.lastFloatFrame?.size)
        record.residency = .scratchpad(shownOn: workspace)
        record.lastFloatFrame = frame
        record.lastFrame = frame
        windows[nextID] = record
        return .summoned(windowID: nextID, frame: frame)
    }

    mutating func hideShownScratchpad(on workspace: TilingWorkspaceID) {
        for id in scratchpadQueue {
            if case .scratchpad(let shown) = windows[id]?.residency, shown == workspace {
                windows[id]?.residency = .scratchpad(shownOn: nil)
            }
        }
    }

    // MARK: - Stepping & Queries

    func stepWorkspace(
        from current: TilingWorkspaceID,
        direction: Int,
        includeEmpty: Bool,
        display: TilingDisplay,
        allDisplays: [TilingDisplay],
        assignments: [TilingWorkspaceAssignment],
        rules: [TilingRule],
        extraNamed: [TilingWorkspaceID],
        customOrder: [TilingWorkspaceID]
    ) -> TilingWorkspaceID? {
        let all = workspaces(
            on: display, allDisplays: allDisplays, assignments: assignments,
            rules: rules, extraNamed: extraNamed, customOrder: customOrder)
        let stops = includeEmpty
            ? all
            : all.filter { $0 == current || isOccupied($0) }
        guard let index = stops.firstIndex(of: current) else { return nil }
        let target = index + direction
        guard stops.indices.contains(target) else { return nil }
        return stops[target]
    }

    func nextEmptyWorkspace(
        on display: TilingDisplay,
        allDisplays: [TilingDisplay],
        assignments: [TilingWorkspaceAssignment],
        rules: [TilingRule],
        extraNamed: [TilingWorkspaceID],
        customOrder: [TilingWorkspaceID]
    ) -> TilingWorkspaceID? {
        let all = workspaces(
            on: display, allDisplays: allDisplays, assignments: assignments,
            rules: rules, extraNamed: extraNamed, customOrder: customOrder)
        let active = activeByDisplay[display.uuid]
        return all.first { $0 != active && !isOccupied($0) }
    }

    func isOccupied(_ workspace: TilingWorkspaceID) -> Bool {
        if let state = workspaces[workspace], !state.tree.isEmpty { return true }
        return windows.values.contains {
            if case .floating(let ws) = $0.residency { return ws == workspace }
            return false
        }
    }

    func tileWindowIDs(in workspace: TilingWorkspaceID) -> [UInt32] {
        guard let slots = workspaces[workspace]?.tree.slots else { return [] }
        return slots.compactMap { slot in
            windows.values.first {
                if case .tiled(let ws, let s) = $0.residency { return ws == workspace && s == slot }
                return false
            }?.windowID
        }
    }

    func floatingWindowIDs(in workspace: TilingWorkspaceID) -> [UInt32] {
        windows.values
            .filter {
                if case .floating(let ws) = $0.residency { return ws == workspace }
                return false
            }
            .sorted { $0.windowID < $1.windowID }
            .map(\.windowID)
    }

    func orderedCycleWindowIDs(in workspace: TilingWorkspaceID) -> [UInt32] {
        tileWindowIDs(in: workspace) + floatingWindowIDs(in: workspace)
    }

    func preferredFocusWindow(in workspace: TilingWorkspaceID) -> UInt32? {
        if let remembered = workspaces[workspace]?.rememberedFocusWindowID,
            windows[remembered] != nil,
            self.workspace(of: windows[remembered]!.residency) == workspace
        {
            return remembered
        }
        if let tile = workspaces[workspace]?.rememberedTile,
            let id = windows.values.first(where: {
                if case .tiled(let ws, let s) = $0.residency { return ws == workspace && s == tile }
                return false
            })?.windowID
        {
            return id
        }
        return orderedCycleWindowIDs(in: workspace).first
    }

    func workspace(of residency: TilingWindowResidency) -> TilingWorkspaceID? {
        switch residency {
        case .tiled(let ws, _), .floating(let ws), .pinned(let ws): ws
        case .scratchpad(let shown): shown
        }
    }

    mutating func recordFocus(windowID: UInt32) {
        guard let record = windows[windowID] else { return }
        windowMRU.removeAll { $0 == windowID }
        windowMRU.insert(windowID, at: 0)
        switch record.residency {
        case .tiled(let ws, let slot):
            tileRecency.removeAll { $0 == slot }
            tileRecency.insert(slot, at: 0)
            var state = workspaces[ws] ?? TilingWorkspaceState(id: ws)
            state.rememberedTile = slot
            state.rememberedFocusWindowID = windowID
            workspaces[ws] = state
            recordWorkspaceHistory(ws)
            focusedEmptyWorkspace = nil
        case .floating(let ws):
            var state = workspaces[ws] ?? TilingWorkspaceState(id: ws)
            state.rememberedFocusWindowID = windowID
            workspaces[ws] = state
            recordWorkspaceHistory(ws)
            focusedEmptyWorkspace = nil
        case .pinned, .scratchpad:
            focusedEmptyWorkspace = nil
        }
    }

    // MARK: - Snapshot Generation (Title-Free)

    func uiSnapshot(
        isPaused: Bool,
        displays: [TilingDisplay],
        spacing: TilingSpacing,
        assignments: [TilingWorkspaceAssignment],
        rules: [TilingRule],
        extraNamed: [TilingWorkspaceID],
        customOrder: [TilingWorkspaceID],
        physicalDisplayOrder: Bool,
        focusedWindowID: UInt32?
    ) -> TilingUISnapshot {
        let orderedDisplays = physicalDisplayOrder ? TilingDisplay.physicallyOrdered(displays) : displays
        let labels = TilingDisplay.labels(for: displays, physicalDisambiguation: physicalDisplayOrder)
        let activeFocus = focusedWindowID ?? windowMRU.first

        var displaySummaries: [TilingUISnapshot.DisplaySummary] = []
        var focusedDisplayUUID: String?
        var focusedWorkspace: TilingWorkspaceID?

        for display in orderedDisplays {
            let owned = workspaces(
                on: display, allDisplays: displays, assignments: assignments,
                rules: rules, extraNamed: extraNamed, customOrder: customOrder)
            let active = activeByDisplay[display.uuid] ?? owned.first ?? TilingWorkspaceID.number(1)!
            var wsSummaries: [TilingUISnapshot.WorkspaceSummary] = []

            for ws in owned {
                let state = workspaces[ws] ?? TilingWorkspaceState(id: ws)
                let layout = state.tree.layoutFrames(
                    in: display.visibleFrame, spacing: spacing, fullscreenLayout: state.fullscreenLayout)
                let tileChips: [TilingUISnapshot.WindowChip] = state.tree.slots.compactMap { slot in
                    guard let record = windows.values.first(where: {
                        if case .tiled(let rws, let s) = $0.residency { return rws == ws && s == slot }
                        return false
                    }) else { return nil }
                    let rect = layout.frames[slot] ?? display.visibleFrame
                    let norm = normalize(rect, in: display.visibleFrame)
                    if record.windowID == activeFocus {
                        focusedDisplayUUID = display.uuid
                        focusedWorkspace = ws
                    }
                    return TilingUISnapshot.WindowChip(
                        windowID: record.windowID, slot: slot, bundleID: record.bundleID,
                        appName: record.appName, normalizedRect: norm,
                        isFocused: record.windowID == activeFocus,
                        isFloating: false, isPinned: false, isScratchpad: false, workspace: ws)
                }
                let floatChips: [TilingUISnapshot.WindowChip] = floatingWindowIDs(in: ws).compactMap { id in
                    guard let record = windows[id] else { return nil }
                    if record.windowID == activeFocus {
                        focusedDisplayUUID = display.uuid
                        focusedWorkspace = ws
                    }
                    return TilingUISnapshot.WindowChip(
                        windowID: record.windowID, slot: nil, bundleID: record.bundleID,
                        appName: record.appName, normalizedRect: normalize(record.lastFrame, in: display.visibleFrame),
                        isFocused: record.windowID == activeFocus,
                        isFloating: true, isPinned: false, isScratchpad: false, workspace: ws)
                }
                wsSummaries.append(
                    TilingUISnapshot.WorkspaceSummary(
                        id: ws, displayUUID: display.uuid, isActive: ws == active,
                        isFullscreenLayout: state.fullscreenLayout,
                        isOccupied: !tileChips.isEmpty || !floatChips.isEmpty,
                        tiles: tileChips, floats: floatChips))
            }

            displaySummaries.append(
                TilingUISnapshot.DisplaySummary(
                    display: display, label: labels[display.uuid] ?? display.name,
                    activeWorkspace: active, workspaces: wsSummaries))
        }

        if let empty = focusedEmptyWorkspace {
            focusedWorkspace = empty
            focusedDisplayUUID = resolveDisplay(for: empty, displays: displays, assignments: assignments)?.uuid
        } else if focusedWorkspace == nil, let firstDisplay = displaySummaries.first {
            focusedDisplayUUID = firstDisplay.display.uuid
            focusedWorkspace = firstDisplay.activeWorkspace
        }

        let mruChips: [TilingUISnapshot.WindowChip] = windowMRU.compactMap { id in
            guard let record = windows[id] else { return nil }
            let isFloat: Bool
            let isPin: Bool
            let isScratch: Bool
            let slot: TilingSlotID?
            switch record.residency {
            case .tiled(_, let s): (isFloat, isPin, isScratch, slot) = (false, false, false, s)
            case .floating: (isFloat, isPin, isScratch, slot) = (true, false, false, nil)
            case .pinned: (isFloat, isPin, isScratch, slot) = (true, true, false, nil)
            case .scratchpad: (isFloat, isPin, isScratch, slot) = (true, false, true, nil)
            }
            return TilingUISnapshot.WindowChip(
                windowID: record.windowID, slot: slot, bundleID: record.bundleID,
                appName: record.appName, normalizedRect: CGRect(x: 0, y: 0, width: 1, height: 1),
                isFocused: record.windowID == activeFocus, isFloating: isFloat,
                isPinned: isPin, isScratchpad: isScratch, workspace: workspace(of: record.residency))
        }

        let orbChips = windows.values
            .filter {
                switch $0.residency {
                case .floating, .pinned, .scratchpad: true
                case .tiled: false
                }
            }
            .sorted { $0.windowID < $1.windowID }
            .map { record -> TilingUISnapshot.WindowChip in
                let isPin: Bool
                let isScratch: Bool
                switch record.residency {
                case .pinned: (isPin, isScratch) = (true, false)
                case .scratchpad: (isPin, isScratch) = (false, true)
                default: (isPin, isScratch) = (false, false)
                }
                return TilingUISnapshot.WindowChip(
                    windowID: record.windowID, slot: nil, bundleID: record.bundleID,
                    appName: record.appName, normalizedRect: CGRect(x: 0, y: 0, width: 1, height: 1),
                    isFocused: record.windowID == activeFocus, isFloating: true,
                    isPinned: isPin, isScratchpad: isScratch, workspace: workspace(of: record.residency))
            }

        return TilingUISnapshot(
            isPaused: isPaused,
            focusedDisplayUUID: focusedDisplayUUID,
            focusedWorkspace: focusedWorkspace,
            focusedWindowID: activeFocus,
            displays: displaySummaries,
            mruWindows: mruChips,
            floatingOrbs: orbChips)
    }

    // MARK: - Smart Initial Arrangement Planner (Setup Tour)

    struct SuggestedPlacement: Identifiable, Equatable, Sendable {
        var id: UInt32 { windowID }
        var windowID: UInt32
        var bundleID: String
        var appName: String
        var workspace: TilingWorkspaceID?
        var floats: Bool
    }

    /// Categorizes open windows into workspaces (1 Browsers, 2 Code/Term, 3 Chat/Mail, 4 Docs, 5 Media).
    static func suggestedArrangement(for liveWindows: [TilingLiveWindow]) -> [SuggestedPlacement] {
        liveWindows.compactMap { window in
            guard !window.isMinimized, !window.isNativeFullScreen else { return nil }
            let bundle = window.bundleID.lowercased()
            if window.isDialog || !window.isResizable || TilingDefaultFloatingBundles.floatsByDefault(bundle) {
                return SuggestedPlacement(
                    windowID: window.windowID, bundleID: window.bundleID,
                    appName: window.appName, workspace: nil, floats: true)
            }
            let workspaceNumber: Int
            if Self.browserBundles.contains(where: { bundle.contains($0) }) {
                workspaceNumber = 1
            } else if Self.codeBundles.contains(where: { bundle.contains($0) }) {
                workspaceNumber = 2
            } else if Self.chatBundles.contains(where: { bundle.contains($0) }) {
                workspaceNumber = 3
            } else if Self.docBundles.contains(where: { bundle.contains($0) }) {
                workspaceNumber = 4
            } else if Self.mediaBundles.contains(where: { bundle.contains($0) }) {
                workspaceNumber = 5
            } else {
                workspaceNumber = 1
            }
            return SuggestedPlacement(
                windowID: window.windowID, bundleID: window.bundleID, appName: window.appName,
                workspace: TilingWorkspaceID.number(workspaceNumber), floats: false)
        }
    }

    private static let browserBundles = [
        "safari", "chrome", "arc", "firefox", "brave", "vivaldi", "edge", "zen", "dia", "orion"
    ]
    private static let codeBundles = [
        "xcode", "vscode", "cursor", "zed", "ghostty", "iterm", "terminal", "warp", "wezterm",
        "alacritty", "kitty", "jetbrains", "nova", "sublime", "windsurf"
    ]
    private static let chatBundles = [
        "slack", "discord", "messages", "mail", "spark", "mimestream", "superhuman", "telegram",
        "whatsapp", "signal", "teams", "zoom"
    ]
    private static let docBundles = [
        "notes", "obsidian", "notion", "craft", "bear", "pages", "numbers", "keynote",
        "preview", "finder", "linear", "figma", "sketch"
    ]
    private static let mediaBundles = [
        "music", "spotify", "podcasts", "tv", "vlc", "iina", "quicktime", "photos"
    ]

    // MARK: - Helpers

    private func normalize(_ rect: CGRect, in container: CGRect) -> CGRect {
        guard container.width > 0, container.height > 0 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        return CGRect(
            x: max(0, min(1, (rect.minX - container.minX) / container.width)),
            y: max(0, min(1, (rect.minY - container.minY) / container.height)),
            width: max(0.05, min(1, rect.width / container.width)),
            height: max(0.05, min(1, rect.height / container.height)))
    }

    private func framesCloseForTabReplacement(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) <= 6 && abs(lhs.origin.y - rhs.origin.y) <= 6
    }

    private func display(containing frame: CGRect, in displays: [TilingDisplay]) -> TilingDisplay? {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        if let exact = displays.first(where: { $0.frame.contains(center) }) { return exact }
        return displays.max { lhs, rhs in
            let a = lhs.frame.intersection(frame)
            let b = rhs.frame.intersection(frame)
            let areaA = a.isNull ? 0 : a.width * a.height
            let areaB = b.isNull ? 0 : b.width * b.height
            return areaA < areaB
        }
    }

    private mutating func recordDisplayHistory(_ workspace: TilingWorkspaceID, on displayUUID: String) {
        var list = displayHistory[displayUUID] ?? []
        list.removeAll { $0 == workspace }
        list.append(workspace)
        if list.count > 16 { list.removeFirst(list.count - 16) }
        displayHistory[displayUUID] = list
    }

    private mutating func recordWorkspaceHistory(_ workspace: TilingWorkspaceID) {
        if focusHistory.last == workspace { return }
        focusHistory.removeAll { $0 == workspace }
        focusHistory.append(workspace)
        if focusHistory.count > 24 { focusHistory.removeFirst(focusHistory.count - 24) }
    }
}
