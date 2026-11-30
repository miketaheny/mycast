// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import AppKit
import Carbon

/// Single @MainActor coordinator owning automatic tiling, virtual workspaces, rules, HUD, overlay, and switcher.
@MainActor
@Observable
final class TilingCoordinator {
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let store: TilingStore
    @ObservationIgnored private let hotKeys: HotKeyManager
    @ObservationIgnored private let appIndex: AppIndex
    @ObservationIgnored private let paletteCoordinator: PaletteCoordinator
    @ObservationIgnored private let windowPlacementCoordinator: WindowPlacementCoordinator
    @ObservationIgnored private unowned let core: AppCore

    @ObservationIgnored private let parkingLedger: TilingParkingLedger
    @ObservationIgnored private let windowMemory: TilingWindowMemoryStore
    @ObservationIgnored private let journal: TilingJournal
    @ObservationIgnored private let stateFileURL: URL
    @ObservationIgnored private let monitor = TilingEventMonitor()
    @ObservationIgnored private let hudController = TilingHUDController()
    @ObservationIgnored private let overlayController = TilingOverlayController()
    @ObservationIgnored private let switcherController = TilingSwitcherController()

    @ObservationIgnored private var engine = TilingEngineState()
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private var seenBundles = Set<String>()
    @ObservationIgnored private var lastQuitByBundle: [String: Date] = [:]
    @ObservationIgnored private var firstSeenWindowAt: [UInt32: Date] = [:]
    @ObservationIgnored private var pendingTabDetach: (pid: Int32, target: TilingWorkspaceID, follow: Bool, expires: ContinuousClock.Instant)?
    @ObservationIgnored private var reconcileTask: Task<Void, Never>?
    @ObservationIgnored private var memorySettleTask: Task<Void, Never>?
    @ObservationIgnored private var placementHoldID: UUID?
    @ObservationIgnored private var externalPauseHolds = Set<UUID>()
    @ObservationIgnored private var manuallyPaused = false
    @ObservationIgnored private var manuallyResumedOnBuiltin = false
    @ObservationIgnored private var autoPausedForBuiltin = false
    @ObservationIgnored private var commandTabQuickTapTask: Task<Void, Never>?
    @ObservationIgnored private var commandTabOpenedTime: ContinuousClock.Instant?

    private(set) var isPaused = true
    private(set) var pauseReason: String?
    private(set) var snapshot: TilingUISnapshot?

    var isActivelyTiling: Bool {
        settings.tilingEnabled && !isPaused && externalPauseHolds.isEmpty
    }

    init(
        settings: AppSettings,
        store: TilingStore,
        hotKeys: HotKeyManager,
        appIndex: AppIndex,
        paletteCoordinator: PaletteCoordinator,
        windowPlacementCoordinator: WindowPlacementCoordinator,
        core: AppCore,
        supportDirectory: URL = AppPaths.applicationSupport()
    ) {
        self.settings = settings
        self.store = store
        self.hotKeys = hotKeys
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.windowPlacementCoordinator = windowPlacementCoordinator
        self.core = core
        self.parkingLedger = TilingParkingLedger(
            fileURL: supportDirectory.appendingPathComponent("tiling-parked-windows.json"))
        self.windowMemory = TilingWindowMemoryStore(
            fileURL: supportDirectory.appendingPathComponent("tiling-window-memory.json"))
        self.journal = TilingJournal(
            fileURL: supportDirectory.appendingPathComponent("tiling-journal.json"))
        self.stateFileURL = supportDirectory.appendingPathComponent("tiling-workspace-state.json")
        loadPersistedState()
    }

    // MARK: - Lifecycle

    func start() {
        startedAt = Date()
        applyCommandsPresence()
        recoverParkedWindowsIfNeeded()
        applyEnabled()
    }

    func applyCommandsPresence() {
        let enabled = settings.tilingEnabled
        let commands = Set(SettingsTab.tiling.ownedCommands)
        appIndex.setCommandsVisible(commands, enabled)
        appIndex.setCommandsListed(commands, enabled && settings.tilingShowInLauncher)
    }

    func applyEnabled() {
        applyCommandsPresence()
        guard settings.tilingEnabled else {
            stopAndRestore(reason: String(localized: "Tiling disabled"))
            return
        }
        guard Permissions.isAccessibilityTrusted() else {
            isPaused = true
            pauseReason = String(localized: "Accessibility permission required")
            refreshSnapshot(showHUD: false)
            return
        }
        if settings.tilingPauseOnBuiltinDisplay && !manuallyResumedOnBuiltin,
            TilingDisplay.isBuiltinOnlyTopology(TilingWindowSnapshot.displays())
        {
            autoPausedForBuiltin = true
            isPaused = true
            pauseReason = String(localized: "Paused on built-in display")
            beginMonitoring()
            refreshSnapshot(showHUD: false)
            return
        }
        if !manuallyPaused {
            resume()
        } else {
            beginMonitoring()
            refreshSnapshot(showHUD: false)
        }
    }

    func syncSettingsToMonitor() {
        monitor.focusFollowsMouse = settings.tilingFocusFollowsMouse
        monitor.trackpadSwipe = settings.tilingTrackpadSwipe
        monitor.optionClickKeepVisible = settings.tilingOptionClickKeepVisible
        monitor.windowOverlayEnabled = settings.tilingWindowOverlayEnabled
        monitor.overlayBaseModifier = settings.tilingBaseModifier
        monitor.commandTabEnabled = isActivelyTiling && settings.tilingCommandTabEnabled
        if isActivelyTiling {
            scheduleReconcileAndTile(immediate: true)
        }
    }

    func pause(manual: Bool) {
        if manual {
            manuallyPaused = true
            manuallyResumedOnBuiltin = false
            autoPausedForBuiltin = false
        }
        isPaused = true
        pauseReason = manual ? String(localized: "Paused") : String(localized: "Paused on built-in display")
        reconcileTask?.cancel()
        overlayController.hide()
        switcherController.hide()
        monitor.isCommandTabSessionOpen = false
        monitor.commandTabEnabled = false
        releasePlacementHold()
        let result = TilingWindowApplier.restoreAllParked(ledger: parkingLedger)
        journal.record(
            kind: .paused,
            summary: "manual=\(manual) restored=\(result.restored) remaining=\(result.remaining)",
            now: Date())
        refreshSnapshot(showHUD: false)
    }

    func resume() {
        guard settings.tilingEnabled else { return }
        guard Permissions.ensureAccessibility() else {
            isPaused = true
            pauseReason = String(localized: "Accessibility permission required")
            return
        }
        manuallyPaused = false
        autoPausedForBuiltin = false
        if TilingDisplay.isBuiltinOnlyTopology(TilingWindowSnapshot.displays()) {
            manuallyResumedOnBuiltin = true
        }
        isPaused = false
        pauseReason = nil
        acquirePlacementHold()
        beginMonitoring()
        syncSettingsToMonitor()
        journal.record(kind: .resumed, summary: "active", now: Date())
        reconcileAndApply(showHUD: true)
    }

    func togglePause() {
        if isPaused { resume() } else { pause(manual: true) }
    }

    /// Synchronous quit safety: every parked window comes home before Tinycast exits.
    func prepareForTermination() {
        reconcileTask?.cancel()
        memorySettleTask?.cancel()
        monitor.stop()
        hudController.hide()
        overlayController.hide()
        switcherController.hide()
        releasePlacementHold()
        savePersistedState()
        let result = TilingWindowApplier.restoreAllParked(ledger: parkingLedger)
        journal.record(
            kind: .stopped,
            summary: "restored=\(result.restored) remaining=\(result.remaining)",
            now: Date())
    }

    /// Temporarily pauses tiling while a Named Window Layout or Room places windows.
    func beginExternalArrangement() -> UUID {
        let id = UUID()
        externalPauseHolds.insert(id)
        reconcileTask?.cancel()
        monitor.commandTabEnabled = false
        return id
    }

    func endExternalArrangement(_ id: UUID) {
        externalPauseHolds.remove(id)
        guard externalPauseHolds.isEmpty, isActivelyTiling else { return }
        monitor.commandTabEnabled = settings.tilingCommandTabEnabled
    }

    /// Auto-floats a tiled window in place when a manual Window Management snap moves it.
    func handleExternalWindowCommand(on explicitID: UInt32?) {
        guard isActivelyTiling,
            let windowID = explicitID ?? focusedManagedWindowID(),
            let record = engine.windows[windowID],
            case .tiled(let ws, let slot) = record.residency
        else { return }
        if var state = engine.workspaces[ws] {
            state.tree.remove(slot)
            engine.workspaces[ws] = state
        }
        var updated = record
        updated.residency = .floating(workspace: ws)
        engine.windows[windowID] = updated
        reconcileAndApply(showHUD: false)
    }

    func restoreAllParkedWindows(showConfirmation: Bool) {
        let result = TilingWindowApplier.restoreAllParked(ledger: parkingLedger)
        journal.record(
            kind: .restoredParked,
            summary: "restored=\(result.restored) remaining=\(result.remaining)",
            now: Date())
        if showConfirmation {
            let msg = result.restored > 0
                ? String(localized: "Restored \(result.restored) parked windows")
                : String(localized: "No parked windows to restore")
            core.showMessage(msg, tone: .neutral)
        }
    }

    private func recoverParkedWindowsIfNeeded() {
        guard !parkingLedger.isEmpty, Permissions.isAccessibilityTrusted() else { return }
        let result = TilingWindowApplier.restoreAllParked(ledger: parkingLedger)
        journal.record(
            kind: .restoredParked,
            summary: "startup restored=\(result.restored) remaining=\(result.remaining)",
            now: Date())
    }

    private func stopAndRestore(reason: String) {
        reconcileTask?.cancel()
        memorySettleTask?.cancel()
        monitor.stop()
        hudController.hide()
        overlayController.hide()
        switcherController.hide()
        releasePlacementHold()
        isPaused = true
        pauseReason = reason
        let result = TilingWindowApplier.restoreAllParked(ledger: parkingLedger)
        if result.restored > 0 {
            journal.record(
                kind: .restoredParked,
                summary: "disabled restored=\(result.restored)",
                now: Date())
        }
        snapshot = nil
    }

    private func acquirePlacementHold() {
        guard placementHoldID == nil else { return }
        placementHoldID = windowPlacementCoordinator.beginArrangement()
    }

    private func releasePlacementHold() {
        guard let hold = placementHoldID else { return }
        placementHoldID = nil
        windowPlacementCoordinator.endArrangement(hold)
    }

    // MARK: - Monitoring

    private func beginMonitoring() {
        monitor.focusFollowsMouse = settings.tilingFocusFollowsMouse
        monitor.trackpadSwipe = settings.tilingTrackpadSwipe
        monitor.optionClickKeepVisible = settings.tilingOptionClickKeepVisible
        monitor.windowOverlayEnabled = settings.tilingWindowOverlayEnabled
        monitor.overlayBaseModifier = settings.tilingBaseModifier
        monitor.commandTabEnabled = isActivelyTiling && settings.tilingCommandTabEnabled

        monitor.start(
            callbacks: TilingEventMonitor.Callbacks(
                onWindowsChanged: { [weak self] in self?.scheduleReconcileAndTile(immediate: false) },
                onDisplaysChanged: { [weak self] in self?.handleDisplaysChanged() },
                onFocusChanged: { [weak self] in self?.handleFocusChanged() },
                onDragPreview: { [weak self] id, pt, armed in self?.handleDragPreview(id, pointer: pt, armed: armed) },
                onDragCommit: { [weak self] id, pt, start, end in self?.handleDragCommit(id, pointer: pt, start: start, end: end) },
                onDragCancel: { [weak self] in self?.retileNow() },
                onHoverFocusTile: { [weak self] id in self?.handleHoverFocus(windowID: id) },
                onTrackpadSwipe: { [weak self] dir, pt in self?.handleTrackpadSwipe(direction: dir, pointer: pt) },
                onOverlayShow: { [weak self] in self?.showWindowOverlay() },
                onOverlayHide: { [weak self] in self?.overlayController.hide() },
                onCommandTabPress: { [weak self] back in self?.handleCommandTabPress(backwards: back) },
                onCommandTabRelease: { [weak self] in self?.handleCommandTabRelease() },
                onCommandTabKey: { [weak self] code, flags in self?.switcherController.handleKey(keyCode: code, flags: flags) }
            ))
    }

    private func handleDisplaysChanged() {
        let displays = TilingWindowSnapshot.displays()
        if settings.tilingPauseOnBuiltinDisplay {
            let builtinOnly = TilingDisplay.isBuiltinOnlyTopology(displays)
            if builtinOnly && !isPaused && !manuallyResumedOnBuiltin {
                autoPausedForBuiltin = true
                pause(manual: false)
                core.showMessage(String(localized: "Tiling paused — built-in display"), tone: .neutral)
                return
            }
            if !builtinOnly {
                manuallyResumedOnBuiltin = false
                if autoPausedForBuiltin && !manuallyPaused && settings.tilingEnabled {
                    autoPausedForBuiltin = false
                    resume()
                    core.showMessage(String(localized: "Tiling resumed — external display"), tone: .success)
                    return
                }
            }
        }
        if isActivelyTiling { scheduleReconcileAndTile(immediate: false) }
    }

    private func handleFocusChanged() {
        guard isActivelyTiling else { return }
        let handles = TilingWindowSnapshot.captureWindows()
        if let focused = handles.first(where: { $0.live.isFocused }) {
            engine.recordFocus(windowID: focused.live.windowID)
            refreshSnapshot(showHUD: false)
        }
    }

    // MARK: - Reconcile & Apply

    private func scheduleReconcileAndTile(immediate: Bool) {
        guard isActivelyTiling else { return }
        reconcileTask?.cancel()
        reconcileTask = Task { [weak self] in
            if !immediate {
                do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
            }
            guard let self, !Task.isCancelled, self.isActivelyTiling else { return }
            self.reconcileAndApply(showHUD: false)
        }
    }

    func reconcileAndApply(showHUD: Bool) {
        guard isActivelyTiling else { return }
        let displays = TilingWindowSnapshot.displays()
        guard !displays.isEmpty else { return }
        let handles = TilingWindowSnapshot.captureWindows()
        let handleMap = Dictionary(uniqueKeysWithValues: handles.map { ($0.live.windowID, $0) })
        let liveWindows = handles.map(\.live)
        let now = Date()

        // Track newly observed timestamps for returning-app recall detection.
        for live in liveWindows where firstSeenWindowAt[live.windowID] == nil {
            firstSeenWindowAt[live.windowID] = now
        }

        // Check window memory recall for newly launched apps.
        var recalled: [UInt32: (workspace: TilingWorkspaceID, floating: Bool, pinned: Bool)] = [:]
        let unknownByBundle = Dictionary(grouping: liveWindows.filter { engine.windows[$0.windowID] == nil }) {
            $0.bundleID
        }
        let enabledSet = Set(store.allEnabledWorkspaces)
        for (bundleID, incoming) in unknownByBundle {
            let key = bundleID.lowercased()
            let wasSeen = seenBundles.contains(key)
            let hasOtherWindows = engine.windows.values.contains {
                $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame
            }
            if !hasOtherWindows, windowMemory.memory.shouldRecall(
                bundleID: bundleID, startedAt: startedAt, now: now,
                seenInSession: wasSeen, lastQuitAt: lastQuitByBundle[key],
                previousProcessAlive: false, incomingWindowCount: incoming.count)
            {
                let candidates = incoming.map {
                    TilingWindowMemory.CandidateWindow(
                        documentPath: $0.documentPath, title: $0.title, frame: $0.frame)
                }
                let matched = windowMemory.memory.match(
                    bundleID: bundleID, candidates: candidates, enabledWorkspaces: enabledSet)
                for (index, placement) in matched {
                    let windowID = incoming[index].windowID
                    recalled[windowID] = (placement.workspace, placement.isFloating, placement.isPinned)
                }
                if !matched.isEmpty {
                    journal.record(
                        kind: .recalledPlacement,
                        summary: "\(bundleID) count=\(matched.count)",
                        now: now)
                }
            }
            seenBundles.insert(key)
        }

        // Clear expired pending tab detach.
        if let pending = pendingTabDetach, ContinuousClock.now > pending.expires {
            pendingTabDetach = nil
        }
        let activePending = pendingTabDetach.map { ($0.pid, $0.target) }
        let existingIDs = Set(engine.windows.keys)

        engine.reconcile(
            liveWindows: liveWindows,
            displays: displays,
            layoutMode: settings.tilingLayoutMode,
            spacing: currentSpacing,
            assignments: store.assignments,
            rules: store.rules,
            extraNamed: store.namedWorkspaces,
            customOrder: store.workspaceOrder,
            pendingTabDetach: activePending,
            recalledWorkspaces: recalled)

        // If a pending detached tab was claimed, clear it and follow if requested.
        if let pending = pendingTabDetach {
            let claimed = liveWindows.first { $0.pid == pending.pid && !existingIDs.contains($0.windowID) }
            if let claimed {
                pendingTabDetach = nil
                if pending.follow {
                    switchToWorkspace(pending.target, allowRepeatCycle: false)
                    if let handle = handleMap[claimed.windowID] {
                        TilingWindowApplier.focusWindow(
                            handle, mouseFollowsFocus: settings.tilingMouseFollowsFocus,
                            displays: displays, onWarp: { [weak self] in self?.monitor.recordCursorWarp(at: $0) })
                    }
                }
            }
        }

        applyCurrentLayouts(displays: displays, handleMap: handleMap)
        savePersistedState()
        scheduleMemorySettle(liveWindows: liveWindows)
        refreshSnapshot(showHUD: showHUD)
    }

    private func applyCurrentLayouts(
        displays: [TilingDisplay],
        handleMap: [UInt32: TilingWindowSnapshot.LiveHandle]
    ) {
        let activeSet = Set(engine.activeByDisplay.values)
        let spacing = currentSpacing
        var frameTargets: [UInt32: CGRect] = [:]
        var boundsByWindow: [UInt32: CGRect] = [:]

        for display in displays {
            guard let activeWS = engine.activeByDisplay[display.uuid],
                let state = engine.workspaces[activeWS]
            else { continue }
            var minimums: [TilingSlotID: CGSize] = [:]
            for record in engine.windows.values {
                if case .tiled(let ws, let slot) = record.residency, ws == activeWS,
                    let minSize = engine.learnedMinimums[record.bundleID]
                {
                    minimums[slot] = minSize
                }
            }
            let layout = state.tree.layoutFrames(
                in: display.visibleFrame, spacing: spacing,
                minimumSizes: minimums, fullscreenLayout: state.fullscreenLayout)
            for record in engine.windows.values {
                if case .tiled(let ws, let slot) = record.residency, ws == activeWS,
                    let rect = layout.frames[slot]
                {
                    frameTargets[record.windowID] = rect
                    boundsByWindow[record.windowID] = display.visibleFrame
                }
            }
        }

        let applied = TilingWindowApplier.applyFrames(
            frameTargets, handles: handleMap, displayBoundsByWindow: boundsByWindow)
        for (bundleID, minSize) in applied.learnedMinimums {
            engine.learnedMinimums[bundleID] = minSize
        }

        // Park any window belonging to a hidden workspace (excluding pinned windows).
        let allDisplayFrames = displays.map(\.frame)
        var toPark: [(UInt32, TilingWorkspaceID, CGRect, CGRect, Bool, Bool)] = []
        for record in engine.windows.values {
            guard let handle = handleMap[record.windowID],
                !handle.live.isMinimized, !handle.live.isNativeFullScreen
            else { continue }
            switch record.residency {
            case .tiled(let ws, _) where !activeSet.contains(ws):
                if !TilingParking.isAtParkingEdge(handle.live.frame, on: allDisplayFrames),
                    let display = engine.resolveDisplay(for: ws, displays: displays, assignments: store.assignments)
                {
                    toPark.append((record.windowID, ws, display.visibleFrame, record.lastFrame, false, false))
                }
            case .floating(let ws) where !activeSet.contains(ws):
                if !TilingParking.isAtParkingEdge(handle.live.frame, on: allDisplayFrames),
                    let display = engine.resolveDisplay(for: ws, displays: displays, assignments: store.assignments)
                {
                    toPark.append((record.windowID, ws, display.visibleFrame, record.lastFloatFrame ?? record.lastFrame, true, false))
                }
            case .scratchpad(shownOn: nil):
                if !TilingParking.isAtParkingEdge(handle.live.frame, on: allDisplayFrames),
                    let display = displays.first
                {
                    toPark.append((
                        record.windowID, engine.activeByDisplay.values.first ?? TilingWorkspaceID.number(1)!,
                        display.visibleFrame, record.lastFloatFrame ?? record.lastFrame, true, true))
                }
            default:
                break
            }
        }
        if !toPark.isEmpty {
            TilingWindowApplier.parkWindows(
                toPark, allDisplays: allDisplayFrames, handles: handleMap, ledger: parkingLedger)
        }
    }

    // MARK: - User Actions (Palette, Hotkeys, HUD, Overlay, Menu Bar)

    func switchToWorkspace(_ target: TilingWorkspaceID, allowRepeatCycle: Bool = true) {
        guard ensureTilingActive() else { return }
        monitor.recordShortcutFired()
        let displays = TilingWindowSnapshot.displays()
        let handles = Dictionary(
            uniqueKeysWithValues: TilingWindowSnapshot.captureWindows().map { ($0.live.windowID, $0) })
        let focusedID = handles.values.first(where: { $0.live.isFocused })?.live.windowID

        let previousState = engine
        let outcome = engine.switchToWorkspace(
            target, displays: displays, assignments: store.assignments,
            focusedWindowID: focusedID, allowRepeatCycle: allowRepeatCycle,
            emptyWorkspaceFocusEnabled: settings.tilingEmptyWorkspaceFocus)

        switch outcome {
        case .noChange:
            refreshSnapshot(showHUD: true)
            return
        case .cycledTile(_, let focusID), .focusedExisting(_, let focusID?):
            if let handle = handles[focusID] {
                TilingWindowApplier.focusWindow(
                    handle, mouseFollowsFocus: settings.tilingMouseFollowsFocus,
                    displays: displays, onWarp: { [weak self] in self?.monitor.recordCursorWarp(at: $0) })
            }
            refreshSnapshot(showHUD: true)
            return
        case .focusedExisting(_, nil):
            refreshSnapshot(showHUD: true)
            return
        case .switched(let displayUUID, let outgoing, let incoming, let focusID):
            guard let display = displays.first(where: { $0.uuid == displayUUID }) else { return }
            // Reveal incoming windows BEFORE parking outgoing windows; roll back if reveal fails.
            let incomingTargets = targetsForWorkspace(incoming, on: display)
            let boundsMap = Dictionary(uniqueKeysWithValues: incomingTargets.keys.map { ($0, display.visibleFrame) })
            let reveal = TilingWindowApplier.revealWindows(
                incomingTargets, handles: handles, displayBoundsByWindow: boundsMap, ledger: parkingLedger)
            if !reveal.failed.isEmpty && reveal.confirmed.isEmpty && !incomingTargets.isEmpty {
                engine = previousState
                journal.record(kind: .rollback, summary: "switch \(outgoing.rawValue)->\(incoming.rawValue)", now: Date())
                core.showMessage(String(localized: "Workspace switch cancelled — an app did not respond"), tone: .danger)
                return
            }

            // Park outgoing workspace windows back-to-front.
            let allDisplayFrames = displays.map(\.frame)
            var outgoingToPark: [(UInt32, TilingWorkspaceID, CGRect, CGRect, Bool, Bool)] = []
            for record in engine.windows.values {
                switch record.residency {
                case .tiled(let ws, _) where ws == outgoing:
                    outgoingToPark.append((record.windowID, outgoing, display.visibleFrame, record.lastFrame, false, false))
                case .floating(let ws) where ws == outgoing:
                    outgoingToPark.append((
                        record.windowID, outgoing, display.visibleFrame,
                        record.lastFloatFrame ?? record.lastFrame, true, false))
                default:
                    break
                }
            }
            if !outgoingToPark.isEmpty {
                TilingWindowApplier.parkWindows(
                    outgoingToPark, allDisplays: allDisplayFrames, handles: handles, ledger: parkingLedger)
            }

            if let focusID, let handle = handles[focusID] {
                TilingWindowApplier.focusWindow(
                    handle, mouseFollowsFocus: settings.tilingMouseFollowsFocus,
                    displays: displays, onWarp: { [weak self] in self?.monitor.recordCursorWarp(at: $0) })
            } else if settings.tilingMouseFollowsFocus != .off {
                let center = CGPoint(x: display.visibleFrame.midX, y: display.visibleFrame.midY)
                TilingWindowApplier.warpCursor(to: center, onWarp: { [weak self] in self?.monitor.recordCursorWarp(at: $0) })
            }

            journal.record(kind: .switchedWorkspace, summary: "\(outgoing.rawValue)->\(incoming.rawValue)", now: Date())
            savePersistedState()
            refreshSnapshot(showHUD: true)
        }
    }

    func backAndForth() {
        guard ensureTilingActive() else { return }
        guard let target = engine.backAndForthTarget(currentWorkspace: currentFocusedWorkspace()) else { return }
        switchToWorkspace(target, allowRepeatCycle: false)
    }

    func stepWorkspace(direction: Int) {
        guard ensureTilingActive() else { return }
        let displays = TilingWindowSnapshot.displays()
        guard let currentWS = currentFocusedWorkspace(),
            let display = engine.resolveDisplay(for: currentWS, displays: displays, assignments: store.assignments),
            let nextWS = engine.stepWorkspace(
                from: currentWS, direction: direction, includeEmpty: false,
                display: display, allDisplays: displays, assignments: store.assignments,
                rules: store.rules, extraNamed: store.namedWorkspaces, customOrder: store.workspaceOrder)
        else { return }
        switchToWorkspace(nextWS, allowRepeatCycle: false)
    }

    func moveFocusedWindow(to target: TilingWorkspaceID, follow: Bool = false) {
        guard ensureTilingActive(), let windowID = focusedManagedWindowID() else { return }
        moveWindow(windowID, to: target, follow: follow)
    }

    func moveWindow(_ windowID: UInt32, to target: TilingWorkspaceID, follow: Bool = false) {
        guard ensureTilingActive() else { return }
        monitor.recordShortcutFired()
        let displays = TilingWindowSnapshot.displays()
        if let firstSeen = firstSeenWindowAt[windowID],
            Date().timeIntervalSince(firstSeen) <= TilingWindowMemory.returningMoveWindow,
            let bundleID = engine.windows[windowID]?.bundleID
        {
            windowMemory.update { $0.markReturning(bundleID: bundleID, now: Date()) }
        }
        guard engine.moveWindow(
            windowID, to: target, layoutMode: settings.tilingLayoutMode,
            displays: displays, assignments: store.assignments, spacing: currentSpacing)
        else { return }
        journal.record(kind: .movedWindow, summary: "win=\(windowID)->\(target.rawValue)", now: Date())
        if follow {
            switchToWorkspace(target, allowRepeatCycle: false)
        } else {
            reconcileAndApply(showHUD: true)
        }
    }

    func moveFocusedWindowStep(direction: Int, follow: Bool = false) {
        guard ensureTilingActive(), let windowID = focusedManagedWindowID(),
            let currentWS = currentFocusedWorkspace()
        else { return }
        let displays = TilingWindowSnapshot.displays()
        guard let display = engine.resolveDisplay(for: currentWS, displays: displays, assignments: store.assignments),
            let nextWS = engine.stepWorkspace(
                from: currentWS, direction: direction, includeEmpty: true,
                display: display, allDisplays: displays, assignments: store.assignments,
                rules: store.rules, extraNamed: store.namedWorkspaces, customOrder: store.workspaceOrder)
        else { return }
        moveWindow(windowID, to: nextWS, follow: follow)
    }

    func moveFocusedTab(to target: TilingWorkspaceID, follow: Bool = false) {
        guard ensureTilingActive() else { return }
        monitor.recordShortcutFired()
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
            frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return }

        if TilingWindowApplier.triggerMoveTabToNewWindow(for: frontApp) {
            pendingTabDetach = (
                pid: frontApp.processIdentifier,
                target: target,
                follow: follow,
                expires: ContinuousClock.now.advanced(by: .milliseconds(800)))
            Task { [weak self] in
                for delay in [120, 260, 450, 750] {
                    do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                    guard let self, self.pendingTabDetach != nil else { return }
                    self.reconcileAndApply(showHUD: true)
                }
            }
        } else {
            // Single tab or app without native tabs: fall back to moving the whole window.
            moveFocusedWindow(to: target, follow: follow)
        }
    }

    func moveWorkspaceToNextDisplay(backwards: Bool = false) {
        guard ensureTilingActive() else { return }
        monitor.recordShortcutFired()
        let displays = TilingDisplay.physicallyOrdered(TilingWindowSnapshot.displays())
        guard displays.count >= 2, let ws = currentFocusedWorkspace(),
            let currentDisplay = engine.resolveDisplay(for: ws, displays: displays, assignments: store.assignments),
            let idx = displays.firstIndex(where: { $0.uuid == currentDisplay.uuid })
        else { return }
        let targetDisplay = displays[(idx + (backwards ? -1 : 1) + displays.count) % displays.count]
        store.setAssignment(.uuid(targetDisplay.uuid), for: ws)
        engine.activeByDisplay[targetDisplay.uuid] = ws
        if let replacement = engine.displayHistory[currentDisplay.uuid]?.last(where: { $0 != ws })
            ?? engine.workspaces(
                on: currentDisplay, allDisplays: displays, assignments: store.assignments,
                rules: store.rules, extraNamed: store.namedWorkspaces, customOrder: store.workspaceOrder).first
        {
            engine.activeByDisplay[currentDisplay.uuid] = replacement
        }
        reconcileAndApply(showHUD: true)
    }

    func focusDirection(_ direction: TilingDirection) {
        guard ensureTilingActive() else { return }
        monitor.recordShortcutFired()
        let displays = TilingWindowSnapshot.displays()
        let handles = Dictionary(
            uniqueKeysWithValues: TilingWindowSnapshot.captureWindows().map { ($0.live.windowID, $0) })

        var candidates: [TilingNavigation.TileCandidate] = []
        for display in displays {
            guard let activeWS = engine.activeByDisplay[display.uuid] else { continue }
            for record in engine.windows.values {
                if case .tiled(let ws, let slot) = record.residency, ws == activeWS,
                    let handle = handles[record.windowID]
                {
                    candidates.append(
                        TilingNavigation.TileCandidate(
                            workspace: ws, slot: slot, frame: handle.live.frame, displayUUID: display.uuid))
                }
            }
        }

        if let focusedID = focusedManagedWindowID(),
            let record = engine.windows[focusedID],
            case .tiled(let ws, let slot) = record.residency
        {
            // Fullscreen Layout steps linearly through the tile stack before crossing displays.
            if engine.workspaces[ws]?.fullscreenLayout == true,
                let slots = engine.workspaces[ws]?.tree.slots,
                let nextSlot = TilingNavigation.fullscreenStackStep(from: slot, direction: direction, tileOrder: slots),
                let nextRecord = engine.windows.values.first(where: {
                    if case .tiled(let rws, let s) = $0.residency { return rws == ws && s == nextSlot }
                    return false
                }),
                let handle = handles[nextRecord.windowID]
            {
                engine.recordFocus(windowID: nextRecord.windowID)
                TilingWindowApplier.focusWindow(
                    handle, mouseFollowsFocus: settings.tilingMouseFollowsFocus,
                    displays: displays, onWarp: { [weak self] in self?.monitor.recordCursorWarp(at: $0) })
                refreshSnapshot(showHUD: false)
                return
            }

            if let current = candidates.first(where: { $0.slot == slot }),
                let target = TilingNavigation.directionalTarget(
                    from: current, direction: direction, candidates: candidates,
                    recentOrder: engine.tileRecency, prefersRecentFocus: settings.tilingRecentFocus),
                let targetRecord = engine.windows.values.first(where: {
                    if case .tiled(let rws, let s) = $0.residency { return rws == target.workspace && s == target.slot }
                    return false
                }),
                let handle = handles[targetRecord.windowID]
            {
                engine.recordFocus(windowID: targetRecord.windowID)
                TilingWindowApplier.focusWindow(
                    handle, mouseFollowsFocus: settings.tilingMouseFollowsFocus,
                    displays: displays, onWarp: { [weak self] in self?.monitor.recordCursorWarp(at: $0) })
                refreshSnapshot(showHUD: false)
            }
        } else if let currentWS = currentFocusedWorkspace(),
            let originDisplay = engine.resolveDisplay(for: currentWS, displays: displays, assignments: store.assignments),
            let target = TilingNavigation.crossDisplayTarget(
                fromDisplayBounds: originDisplay.visibleFrame, direction: direction,
                candidates: candidates.filter { $0.displayUUID != originDisplay.uuid }),
            let targetRecord = engine.windows.values.first(where: {
                if case .tiled(let rws, let s) = $0.residency { return rws == target.workspace && s == target.slot }
                return false
            }),
            let handle = handles[targetRecord.windowID]
        {
            engine.recordFocus(windowID: targetRecord.windowID)
            TilingWindowApplier.focusWindow(
                handle, mouseFollowsFocus: settings.tilingMouseFollowsFocus,
                displays: displays, onWarp: { [weak self] in self?.monitor.recordCursorWarp(at: $0) })
            refreshSnapshot(showHUD: false)
        }
    }

    func focusCycle(backwards: Bool) {
        guard ensureTilingActive(), let ws = currentFocusedWorkspace() else { return }
        monitor.recordShortcutFired()
        let ordered = engine.orderedCycleWindowIDs(in: ws)
        guard let nextID = TilingNavigation.cycleWindow(
            current: focusedManagedWindowID(), ordered: ordered, backwards: backwards)
        else { return }
        let displays = TilingWindowSnapshot.displays()
        let handles = Dictionary(
            uniqueKeysWithValues: TilingWindowSnapshot.captureWindows().map { ($0.live.windowID, $0) })
        if let handle = handles[nextID] {
            engine.recordFocus(windowID: nextID)
            TilingWindowApplier.focusWindow(
                handle, mouseFollowsFocus: settings.tilingMouseFollowsFocus,
                displays: displays, onWarp: { [weak self] in self?.monitor.recordCursorWarp(at: $0) })
            refreshSnapshot(showHUD: false)
        }
    }

    func moveTileDirection(_ direction: TilingDirection, windowID explicitID: UInt32? = nil) {
        guard ensureTilingActive(), let windowID = explicitID ?? focusedManagedWindowID(),
            let record = engine.windows[windowID],
            case .tiled(let ws, let slot) = record.residency
        else { return }
        monitor.recordShortcutFired()
        guard engine.workspaces[ws]?.fullscreenLayout != true else {
            core.showMessage(String(localized: "Exit Fullscreen Layout before reordering tiles"), tone: .neutral)
            return
        }
        var state = engine.workspaces[ws] ?? TilingWorkspaceState(id: ws)
        if state.tree.move(slot, direction: direction) {
            engine.workspaces[ws] = state
            reconcileAndApply(showHUD: false)
            return
        }
        // At outer workspace edge: move across to the adjacent display's active workspace.
        let displays = TilingWindowSnapshot.displays()
        if let currentDisplay = engine.resolveDisplay(for: ws, displays: displays, assignments: store.assignments),
            let neighborDisplay = adjacentDisplay(from: currentDisplay, direction: direction, in: displays),
            let targetWS = engine.activeByDisplay[neighborDisplay.uuid]
        {
            moveWindow(windowID, to: targetWS, follow: false)
        }
    }

    func toggleSplitAxis() {
        guard ensureTilingActive(), let ws = currentFocusedWorkspace() else { return }
        monitor.recordShortcutFired()
        var state = engine.workspaces[ws] ?? TilingWorkspaceState(id: ws)
        state.fullscreenLayout = false
        state.tree.toggleRootAxis()
        engine.workspaces[ws] = state
        reconcileAndApply(showHUD: true)
    }

    func resizeTile(delta: CGFloat) {
        guard ensureTilingActive(), let windowID = focusedManagedWindowID(),
            let record = engine.windows[windowID],
            case .tiled(let ws, let slot) = record.residency
        else { return }
        monitor.recordShortcutFired()
        guard engine.workspaces[ws]?.fullscreenLayout != true else {
            core.showMessage(String(localized: "Exit Fullscreen Layout before resizing tiles"), tone: .neutral)
            return
        }
        let displays = TilingWindowSnapshot.displays()
        guard let display = engine.resolveDisplay(for: ws, displays: displays, assignments: store.assignments)
        else { return }
        var state = engine.workspaces[ws] ?? TilingWorkspaceState(id: ws)
        if state.tree.resize(slot: slot, delta: delta, in: display.visibleFrame, spacing: currentSpacing) {
            engine.workspaces[ws] = state
            reconcileAndApply(showHUD: false)
        }
    }

    func balanceSplit() {
        guard ensureTilingActive(), let windowID = focusedManagedWindowID(),
            let record = engine.windows[windowID],
            case .tiled(let ws, let slot) = record.residency
        else { return }
        monitor.recordShortcutFired()
        guard engine.workspaces[ws]?.fullscreenLayout != true else {
            core.showMessage(String(localized: "Exit Fullscreen Layout before balancing splits"), tone: .neutral)
            return
        }
        var state = engine.workspaces[ws] ?? TilingWorkspaceState(id: ws)
        if state.tree.balance(around: slot) {
            engine.workspaces[ws] = state
            reconcileAndApply(showHUD: false)
        }
    }

    func toggleFullscreenLayout(windowID explicitID: UInt32? = nil) {
        guard ensureTilingActive() else { return }
        monitor.recordShortcutFired()
        let ws: TilingWorkspaceID?
        if let explicitID, let record = engine.windows[explicitID] {
            ws = engine.workspace(of: record.residency)
        } else {
            ws = currentFocusedWorkspace()
        }
        guard let ws else { return }
        let enabled = engine.toggleFullscreenLayout(on: ws)
        reconcileAndApply(showHUD: true)
        if let explicitID {
            let handles = Dictionary(
                uniqueKeysWithValues: TilingWindowSnapshot.captureWindows().map { ($0.live.windowID, $0) })
            if let handle = handles[explicitID] {
                AXWindowAccess.raise(handle.element, in: handle.applicationElement)
            }
        }
        _ = enabled
    }

    func toggleFloat(windowID explicitID: UInt32? = nil) {
        guard ensureTilingActive(), let windowID = explicitID ?? focusedManagedWindowID() else { return }
        monitor.recordShortcutFired()
        let displays = TilingWindowSnapshot.displays()
        guard let targetFrame = engine.toggleFloat(
            windowID: windowID, layoutMode: settings.tilingLayoutMode,
            displays: displays, assignments: store.assignments, spacing: currentSpacing)
        else { return }
        let handles = Dictionary(
            uniqueKeysWithValues: TilingWindowSnapshot.captureWindows().map { ($0.live.windowID, $0) })
        if handles[windowID] != nil {
            _ = TilingWindowApplier.applyFrames(
                [windowID: targetFrame], handles: handles, displayBoundsByWindow: [:])
        }
        reconcileAndApply(showHUD: false)
    }

    func togglePin(windowID explicitID: UInt32? = nil) {
        guard ensureTilingActive(), let windowID = explicitID ?? focusedManagedWindowID() else { return }
        monitor.recordShortcutFired()
        let displays = TilingWindowSnapshot.displays()
        let pinned = engine.togglePin(
            windowID: windowID, layoutMode: settings.tilingLayoutMode,
            displays: displays, assignments: store.assignments, spacing: currentSpacing)
        core.showMessage(
            pinned ? String(localized: "Window pinned to all workspaces") : String(localized: "Window unpinned"),
            tone: .neutral)
        reconcileAndApply(showHUD: false)
    }

    func markOrUnmarkScratchpad(windowID explicitID: UInt32? = nil) {
        guard ensureTilingActive(), settings.tilingScratchpadEnabled,
            let windowID = explicitID ?? focusedManagedWindowID(),
            let currentWS = currentFocusedWorkspace()
        else { return }
        monitor.recordShortcutFired()
        let displays = TilingWindowSnapshot.displays()
        let handles = Dictionary(
            uniqueKeysWithValues: TilingWindowSnapshot.captureWindows().map { ($0.live.windowID, $0) })
        let action = engine.markOrUnmarkScratchpad(
            windowID: windowID, currentWorkspace: currentWS,
            layoutMode: settings.tilingLayoutMode, displays: displays,
            assignments: store.assignments, spacing: currentSpacing)

        switch action {
        case .parked(let id, let fallback):
            if let display = engine.resolveDisplay(for: currentWS, displays: displays, assignments: store.assignments),
                let record = engine.windows[id]
            {
                TilingWindowApplier.parkWindows(
                    [(id, currentWS, display.visibleFrame, record.lastFrame, true, true)],
                    allDisplays: displays.map(\.frame), handles: handles, ledger: parkingLedger)
            }
            if let fallback, let handle = handles[fallback] {
                TilingWindowApplier.focusWindow(
                    handle, mouseFollowsFocus: settings.tilingMouseFollowsFocus,
                    displays: displays, onWarp: { [weak self] in self?.monitor.recordCursorWarp(at: $0) })
            }
            reconcileAndApply(showHUD: false)
        case .untaggedAndTiled:
            reconcileAndApply(showHUD: false)
        default:
            break
        }
    }

    func toggleScratchpad() {
        guard ensureTilingActive(), settings.tilingScratchpadEnabled,
            let currentWS = currentFocusedWorkspace()
        else { return }
        monitor.recordShortcutFired()
        let displays = TilingWindowSnapshot.displays()
        guard let display = engine.resolveDisplay(for: currentWS, displays: displays, assignments: store.assignments)
        else { return }
        let handles = Dictionary(
            uniqueKeysWithValues: TilingWindowSnapshot.captureWindows().map { ($0.live.windowID, $0) })
        let action = engine.toggleScratchpad(on: currentWS, displayBounds: display.visibleFrame)
        switch action {
        case .empty:
            core.showMessage(String(localized: "Scratchpad is empty"), tone: .neutral)
        case .summoned(let id, let frame):
            _ = TilingWindowApplier.revealWindows(
                [id: frame], handles: handles, displayBoundsByWindow: [id: display.visibleFrame],
                ledger: parkingLedger)
            if let handle = handles[id] {
                TilingWindowApplier.focusWindow(
                    handle, mouseFollowsFocus: settings.tilingMouseFollowsFocus,
                    displays: displays, onWarp: { [weak self] in self?.monitor.recordCursorWarp(at: $0) })
            }
            refreshSnapshot(showHUD: false)
        case .hidden(let id, let fallback):
            if let record = engine.windows[id] {
                TilingWindowApplier.parkWindows(
                    [(id, currentWS, display.visibleFrame, record.lastFloatFrame ?? record.lastFrame, true, true)],
                    allDisplays: displays.map(\.frame), handles: handles, ledger: parkingLedger)
            }
            if let fallback, let handle = handles[fallback] {
                TilingWindowApplier.focusWindow(
                    handle, mouseFollowsFocus: settings.tilingMouseFollowsFocus,
                    displays: displays, onWarp: { [weak self] in self?.monitor.recordCursorWarp(at: $0) })
            }
            refreshSnapshot(showHUD: false)
        default:
            break
        }
    }

    func retileNow() {
        guard isActivelyTiling else { return }
        reconcileAndApply(showHUD: false)
    }

    func openWorkspaceSwitcher() {
        guard ensureTilingActive() else { return }
        refreshSnapshot(showHUD: false)
        guard let snapshot else { return }
        showSwitcher(snapshot: snapshot, backwards: false)
    }

    func showWorkspacesPalette() {
        guard settings.tilingEnabled else { return }
        refreshSnapshot(showHUD: false)
        paletteCoordinator.togglePalette(mode: .workspaces)
    }

    func applySuggestedArrangement(_ placements: [TilingEngineState.SuggestedPlacement]) {
        guard Permissions.ensureAccessibility() else { return }
        settings.tilingEnabled = true
        manuallyPaused = false
        isPaused = false
        pauseReason = nil
        let displays = TilingWindowSnapshot.displays()
        let handles = TilingWindowSnapshot.captureWindows()
        let handleByID = Dictionary(uniqueKeysWithValues: handles.map { ($0.live.windowID, $0) })

        engine = TilingEngineState()
        engine.ensureActiveWorkspaces(
            displays: displays, assignments: store.assignments,
            rules: store.rules, extraNamed: store.namedWorkspaces, customOrder: store.workspaceOrder)

        for item in placements {
            guard let handle = handleByID[item.windowID] else { continue }
            if item.floats {
                let ws = item.workspace ?? TilingWorkspaceID.number(1)!
                engine.windows[item.windowID] = TilingWindowRecord(
                    windowID: item.windowID, pid: handle.live.pid, bundleID: handle.live.bundleID,
                    appName: handle.live.appName, residency: .floating(workspace: ws),
                    lastFrame: handle.live.frame, lastFloatFrame: handle.live.frame, forcedByRule: false)
            } else if let ws = item.workspace {
                let slot = engine.allocateSlot()
                var state = engine.workspaces[ws] ?? TilingWorkspaceState(id: ws)
                let display = engine.resolveDisplay(for: ws, displays: displays, assignments: store.assignments)
                let bounds = display?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
                state.tree.insert(
                    slot, mode: settings.tilingLayoutMode, anchor: state.rememberedTile,
                    displayBounds: bounds, spacing: currentSpacing)
                state.rememberedTile = slot
                engine.workspaces[ws] = state
                engine.windows[item.windowID] = TilingWindowRecord(
                    windowID: item.windowID, pid: handle.live.pid, bundleID: handle.live.bundleID,
                    appName: handle.live.appName, residency: .tiled(workspace: ws, slot: slot),
                    lastFrame: handle.live.frame, lastFloatFrame: nil, forcedByRule: false)
            }
        }
        acquirePlacementHold()
        beginMonitoring()
        reconcileAndApply(showHUD: true)
    }

    // MARK: - Pointer, Hover, Swipe, Overlay, ⌘Tab Handlers

    private func handleDragPreview(_ windowID: UInt32, pointer: CGPoint, armed: Bool) {
        // Non-destructive drag classification happens on mouse-up to keep siblings crisp.
        _ = (windowID, pointer, armed)
    }

    private func handleDragCommit(_ windowID: UInt32, pointer: CGPoint, start: CGRect, end: CGRect) {
        guard isActivelyTiling, let record = engine.windows[windowID] else { return }
        let displays = TilingWindowSnapshot.displays()

        // Dragged float following its new display.
        if case .floating(let oldWS) = record.residency {
            guard settings.tilingFloatFollowsDisplay else { return }
            let center = CGPoint(x: end.midX, y: end.midY)
            guard let targetDisplay = displays.first(where: { $0.frame.contains(center) }),
                let oldDisplay = engine.resolveDisplay(for: oldWS, displays: displays, assignments: store.assignments),
                targetDisplay.uuid != oldDisplay.uuid,
                let targetWS = engine.activeByDisplay[targetDisplay.uuid]
            else { return }
            engine.windows[windowID]?.residency = .floating(workspace: targetWS)
            engine.windows[windowID]?.lastFloatFrame = end
            engine.windows[windowID]?.lastFrame = end
            refreshSnapshot(showHUD: true)
            return
        }

        guard case .tiled(let ws, let slot) = record.residency,
            engine.workspaces[ws]?.fullscreenLayout != true
        else {
            retileNow()
            return
        }

        // Check if this was a resize gesture (size changed significantly).
        let dw = abs(end.width - start.width)
        let dh = abs(end.height - start.height)
        if dw > 8 || dh > 8 {
            if let display = engine.resolveDisplay(for: ws, displays: displays, assignments: store.assignments) {
                var state = engine.workspaces[ws] ?? TilingWorkspaceState(id: ws)
                if dw > 8 {
                    _ = state.tree.resize(
                        slot: slot, axis: .horizontal, targetPoints: end.width,
                        in: display.visibleFrame, spacing: currentSpacing)
                }
                if dh > 8 {
                    _ = state.tree.resize(
                        slot: slot, axis: .vertical, targetPoints: end.height,
                        in: display.visibleFrame, spacing: currentSpacing)
                }
                engine.workspaces[ws] = state
            }
            reconcileAndApply(showHUD: false)
            return
        }

        // Cross-display drop moves the tile to the destination display's active workspace.
        if let targetDisplay = displays.first(where: { $0.frame.contains(pointer) }),
            let sourceDisplay = engine.resolveDisplay(for: ws, displays: displays, assignments: store.assignments),
            targetDisplay.uuid != sourceDisplay.uuid,
            let targetWS = engine.activeByDisplay[targetDisplay.uuid]
        {
            moveWindow(windowID, to: targetWS, follow: false)
            return
        }

        // Same-display drag: classify edge dock, nest, or swap.
        if let display = engine.resolveDisplay(for: ws, displays: displays, assignments: store.assignments) {
            var state = engine.workspaces[ws] ?? TilingWorkspaceState(id: ws)
            if let zone = state.tree.classifyDrop(
                dragged: slot, pointer: pointer, displayBounds: display.visibleFrame,
                spacing: currentSpacing, portraitEdgeRows: settings.tilingPortraitEdgeRows,
                armedEdgeBands: true)
            {
                _ = state.tree.applyDrop(
                    slot, zone: zone, displayBounds: display.visibleFrame, spacing: currentSpacing)
                engine.workspaces[ws] = state
            }
        }
        reconcileAndApply(showHUD: false)
    }

    private func handleHoverFocus(windowID: UInt32) {
        guard isActivelyTiling, let record = engine.windows[windowID] else { return }
        guard case .tiled(let ws, _) = record.residency,
            engine.activeByDisplay.values.contains(ws)
        else { return }
        let handles = Dictionary(
            uniqueKeysWithValues: TilingWindowSnapshot.captureWindows().map { ($0.live.windowID, $0) })
        if let handle = handles[windowID], !handle.live.isFocused {
            engine.recordFocus(windowID: windowID)
            AXWindowAccess.focus(handle.element, in: handle.applicationElement, of: handle.app)
            refreshSnapshot(showHUD: false)
        }
    }

    private func handleTrackpadSwipe(direction: Int, pointer: CGPoint) {
        guard isActivelyTiling else { return }
        let displays = TilingWindowSnapshot.displays()
        guard let display = displays.first(where: { $0.frame.contains(pointer) }) ?? displays.first,
            let current = engine.activeByDisplay[display.uuid],
            let next = engine.stepWorkspace(
                from: current, direction: direction, includeEmpty: false,
                display: display, allDisplays: displays, assignments: store.assignments,
                rules: store.rules, extraNamed: store.namedWorkspaces, customOrder: store.workspaceOrder)
        else { return }
        switchToWorkspace(next, allowRepeatCycle: false)
    }

    private func showWindowOverlay() {
        guard isActivelyTiling else { return }
        refreshSnapshot(showHUD: false)
        guard let snapshot else { return }
        let pointer = TilingWindowSnapshot.currentPointerInAX()
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let targetID = TilingWindowSnapshot.frontmostWindowID(at: pointer, excludingPID: ownPID)?.windowID
            ?? focusedManagedWindowID()
        guard let targetID, let record = engine.windows[targetID] else { return }
        let liveFrame = TilingWindowSnapshot.onScreenWindowServerEntries()
            .first(where: { $0.windowID == targetID })?.bounds ?? record.lastFrame

        overlayController.show(
            windowID: targetID,
            windowFrameAX: liveFrame,
            record: record,
            snapshot: snapshot,
            scratchpadEnabled: settings.tilingScratchpadEnabled,
            actions: TilingOverlayController.Actions(
                onSendToWorkspace: { [weak self] id, ws in
                    self?.moveWindow(id, to: ws, follow: false)
                    self?.overlayController.hide()
                },
                onSendToNextEmpty: { [weak self] id in
                    guard let self else { return }
                    let displays = TilingWindowSnapshot.displays()
                    if let ws = self.engine.workspace(of: record.residency),
                        let display = self.engine.resolveDisplay(for: ws, displays: displays, assignments: self.store.assignments),
                        let empty = self.engine.nextEmptyWorkspace(
                            on: display, allDisplays: displays, assignments: self.store.assignments,
                            rules: self.store.rules, extraNamed: self.store.namedWorkspaces,
                            customOrder: self.store.workspaceOrder)
                    {
                        self.moveWindow(id, to: empty, follow: false)
                        self.overlayController.hide()
                    }
                },
                onToggleFloat: { [weak self] id in
                    self?.toggleFloat(windowID: id)
                    self?.showWindowOverlay()
                },
                onTogglePin: { [weak self] id in
                    self?.togglePin(windowID: id)
                    self?.showWindowOverlay()
                },
                onToggleFullscreen: { [weak self] id in
                    self?.toggleFullscreenLayout(windowID: id)
                    self?.showWindowOverlay()
                },
                onSendToScratchpad: { [weak self] id in
                    self?.markOrUnmarkScratchpad(windowID: id)
                    self?.overlayController.hide()
                },
                onSwapDirection: { [weak self] id, dir in
                    self?.moveTileDirection(dir, windowID: id)
                    self?.showWindowOverlay()
                }
            ))
    }

    private func handleCommandTabPress(backwards: Bool) {
        guard isActivelyTiling else { return }
        if switcherController.isVisible {
            switcherController.stepApp(backwards: backwards)
            return
        }
        refreshSnapshot(showHUD: false)
        guard let snapshot else { return }
        monitor.isCommandTabSessionOpen = true
        commandTabOpenedTime = ContinuousClock.now
        commandTabQuickTapTask?.cancel()
        commandTabQuickTapTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            guard let self, !Task.isCancelled, self.monitor.isCommandTabSessionOpen else { return }
            self.showSwitcher(snapshot: snapshot, backwards: backwards)
        }
    }

    private func handleCommandTabRelease() {
        commandTabQuickTapTask?.cancel()
        commandTabQuickTapTask = nil
        let wasQuickTap = !switcherController.isVisible
        monitor.isCommandTabSessionOpen = false
        if wasQuickTap {
            // Quick tap (<120ms): switch directly to the previous window on any workspace.
            if let second = engine.windowMRU.dropFirst().first {
                focusSpecificWindow(windowID: second)
            }
        } else {
            switcherController.commitAndHide()
        }
    }

    private func showSwitcher(snapshot: TilingUISnapshot, backwards: Bool) {
        switcherController.show(
            snapshot: snapshot,
            initialBackwards: backwards,
            actions: TilingSwitcherController.Actions(
                onCommitWindow: { [weak self] id in
                    self?.monitor.isCommandTabSessionOpen = false
                    self?.focusSpecificWindow(windowID: id)
                },
                onCommitWorkspace: { [weak self] ws in
                    self?.monitor.isCommandTabSessionOpen = false
                    self?.switchToWorkspace(ws, allowRepeatCycle: false)
                },
                onBringToCurrentWorkspace: { [weak self] id in
                    guard let self, let current = self.currentFocusedWorkspace() else { return }
                    self.moveWindow(id, to: current, follow: false)
                    if let snap = self.snapshot { self.switcherController.update(snapshot: snap) }
                },
                onToggleFloat: { [weak self] id in
                    self?.toggleFloat(windowID: id)
                    if let snap = self?.snapshot { self?.switcherController.update(snapshot: snap) }
                },
                onMoveWindowToWorkspace: { [weak self] id, ws in
                    self?.moveWindow(id, to: ws, follow: false)
                    if let snap = self?.snapshot { self?.switcherController.update(snapshot: snap) }
                },
                onQuitApp: { bundleID in
                    NSWorkspace.shared.runningApplications
                        .first(where: { $0.bundleIdentifier == bundleID })?.terminate()
                },
                onHideApp: { bundleID in
                    NSWorkspace.shared.runningApplications
                        .first(where: { $0.bundleIdentifier == bundleID })?.hide()
                },
                onDismiss: { [weak self] in
                    self?.monitor.isCommandTabSessionOpen = false
                }
            ))
    }

    private func focusSpecificWindow(windowID: UInt32) {
        guard let record = engine.windows[windowID] else { return }
        if let ws = engine.workspace(of: record.residency), !engine.activeByDisplay.values.contains(ws) {
            switchToWorkspace(ws, allowRepeatCycle: false)
        }
        let displays = TilingWindowSnapshot.displays()
        let handles = Dictionary(
            uniqueKeysWithValues: TilingWindowSnapshot.captureWindows().map { ($0.live.windowID, $0) })
        if let handle = handles[windowID] {
            engine.recordFocus(windowID: windowID)
            TilingWindowApplier.focusWindow(
                handle, mouseFollowsFocus: settings.tilingMouseFollowsFocus,
                displays: displays, onWarp: { [weak self] in self?.monitor.recordCursorWarp(at: $0) })
            refreshSnapshot(showHUD: false)
        }
    }

    // MARK: - Shortcut Preset

    func applyShortcutPreset(base: TilingBaseModifier) {
        settings.tilingBaseModifier = base
        let allTilingEntries = TilingShortcutPreset.defaultEntries(
            base: base, scratchpadEnabled: true,
            enabledNamedWorkspaces: TilingWorkspaceID.named)
        let tilingActions = Set(allTilingEntries.compactMap { Self.hotKeyAction(for: $0.target) })

        var externalOccupied = Set<TilingShortcutPreset.Chord>()
        for action in HotKeyAction.builtInActions where !tilingActions.contains(action) {
            if let shortcut = hotKeys.binding(for: action)?.shortcut {
                externalOccupied.insert(
                    TilingShortcutPreset.Chord(
                        keyCode: shortcut.carbonKeyCode, modifiers: shortcut.carbonModifiers))
            }
        }
        let plan = TilingShortcutPreset.plan(
            base: base,
            scratchpadEnabled: settings.tilingScratchpadEnabled,
            enabledNamedWorkspaces: store.namedWorkspaces,
            externalOccupied: externalOccupied)

        for action in tilingActions { hotKeys.setBinding(nil, for: action) }
        for entry in plan.toApply {
            guard let action = Self.hotKeyAction(for: entry.target) else { continue }
            let binding = HotKeyBinding.combo(
                KeyShortcut(carbonKeyCode: entry.chord.keyCode, carbonModifiers: entry.chord.modifiers))
            hotKeys.setBinding(binding, for: action)
        }
        let appliedCount = plan.toApply.count
        let skipped = plan.skippedConflicts.count + plan.skippedProtected.count
        if skipped > 0 {
            core.showMessage(
                String(localized: "Applied \(appliedCount) tiling shortcuts (\(skipped) skipped due to conflicts)"),
                tone: .neutral)
        } else {
            core.showMessage(String(localized: "Applied \(appliedCount) tiling shortcuts"), tone: .success)
        }
    }

    func clearTilingShortcuts() {
        let all = TilingShortcutPreset.defaultEntries(
            base: settings.tilingBaseModifier, scratchpadEnabled: true,
            enabledNamedWorkspaces: TilingWorkspaceID.named)
        for entry in all {
            if let action = Self.hotKeyAction(for: entry.target) {
                hotKeys.setBinding(nil, for: action)
            }
        }
        core.showMessage(String(localized: "Cleared tiling shortcuts"), tone: .neutral)
    }

    private static func hotKeyAction(for target: TilingShortcutPreset.Target) -> HotKeyAction? {
        switch target {
        case .switchWorkspace(let id): .tilingSwitchWorkspace(id: id)
        case .moveToWorkspace(let id): .tilingMoveToWorkspace(id: id)
        case .command(let raw): CommandID(rawValue: raw).map { .command($0) }
        }
    }

    // MARK: - Diagnostics

    func diagnosticsReport() -> TilingDiagnosticsReport {
        let now = Date()
        let cutoff = now.addingTimeInterval(-86_400)
        let counts = journal.summaryCounts(since: cutoff)
        var tiledCount = 0
        var floatCount = 0
        var pinCount = 0
        var scratchCount = 0
        for record in engine.windows.values {
            switch record.residency {
            case .tiled: tiledCount += 1
            case .floating: floatCount += 1
            case .pinned: pinCount += 1
            case .scratchpad: scratchCount += 1
            }
        }
        let secureActive = IsSecureEventInputEnabled()
        return TilingDiagnosticsReport(
            generatedAt: now,
            isEnabled: settings.tilingEnabled,
            isPaused: isPaused,
            pauseReason: pauseReason,
            accessibilityTrusted: Permissions.isAccessibilityTrusted(),
            secureInputActive: secureActive,
            secureInputHolder: secureActive ? NSWorkspace.shared.frontmostApplication?.localizedName : nil,
            managedWindowCount: tiledCount,
            floatingWindowCount: floatCount,
            pinnedWindowCount: pinCount,
            scratchpadWindowCount: scratchCount,
            parkedLedgerCount: parkingLedger.entries.count,
            activeWorkspacesByDisplay: engine.activeByDisplay,
            startsLast24h: counts.starts,
            cleanStopsLast24h: counts.cleanStops,
            recallsLast24h: counts.recalls,
            restorationsLast24h: counts.restorations,
            anomaliesLast24h: counts.anomalies,
            recentEvents: Array(journal.events.suffix(30).reversed()))
    }

    func markArrangementWrong() {
        journal.record(
            kind: .userMarkedWrong,
            summary: "windows=\(engine.windows.count) parked=\(parkingLedger.entries.count)",
            now: Date())
        core.showMessage(String(localized: "Recorded diagnostic snapshot"), tone: .neutral)
    }

    // MARK: - Private Helpers

    var currentSpacing: TilingSpacing {
        TilingSpacing(
            inner: settings.tilingInnerGap,
            outer: settings.tilingOuterGap,
            top: settings.tilingTopGap >= 0 ? settings.tilingTopGap : nil,
            bottom: settings.tilingBottomGap >= 0 ? settings.tilingBottomGap : nil,
            left: settings.tilingLeftGap >= 0 ? settings.tilingLeftGap : nil,
            right: settings.tilingRightGap >= 0 ? settings.tilingRightGap : nil,
            singleWindowMaxWidth: settings.tilingSingleWindowMaxWidth,
            singleWindowMaxHeight: settings.tilingSingleWindowMaxHeight
        ).sanitized()
    }

    private func ensureTilingActive() -> Bool {
        guard settings.tilingEnabled else { return false }
        guard !isPaused else {
            core.showMessage(String(localized: "Tiling is paused"), tone: .neutral)
            return false
        }
        guard Permissions.ensureAccessibility() else { return false }
        return true
    }

    private func focusedManagedWindowID() -> UInt32? {
        let handles = TilingWindowSnapshot.captureWindows()
        if let focused = handles.first(where: { $0.live.isFocused })?.live.windowID,
            engine.windows[focused] != nil
        {
            return focused
        }
        return engine.windowMRU.first(where: { engine.windows[$0] != nil })
    }

    private func currentFocusedWorkspace() -> TilingWorkspaceID? {
        if let empty = engine.focusedEmptyWorkspace { return empty }
        if let id = focusedManagedWindowID(), let record = engine.windows[id] {
            return engine.workspace(of: record.residency)
        }
        return engine.activeByDisplay.values.first
    }

    private func targetsForWorkspace(_ workspace: TilingWorkspaceID, on display: TilingDisplay) -> [UInt32: CGRect] {
        var targets: [UInt32: CGRect] = [:]
        if let state = engine.workspaces[workspace] {
            let layout = state.tree.layoutFrames(
                in: display.visibleFrame, spacing: currentSpacing, fullscreenLayout: state.fullscreenLayout)
            for record in engine.windows.values {
                if case .tiled(let ws, let slot) = record.residency, ws == workspace,
                    let rect = layout.frames[slot]
                {
                    targets[record.windowID] = rect
                }
            }
        }
        for record in engine.windows.values {
            if case .floating(let ws) = record.residency, ws == workspace {
                let frame = record.lastFloatFrame ?? record.lastFrame
                targets[record.windowID] = TilingParking.recoveryFrame(for: frame, on: [display.visibleFrame])
            }
        }
        return targets
    }

    private func adjacentDisplay(
        from origin: TilingDisplay, direction: TilingDirection, in displays: [TilingDisplay]
    ) -> TilingDisplay? {
        let others = displays.filter { $0.uuid != origin.uuid }
        return others.filter { candidate in
            switch direction {
            case .left: candidate.frame.midX < origin.frame.midX
            case .right: candidate.frame.midX > origin.frame.midX
            case .up: candidate.frame.midY < origin.frame.midY
            case .down: candidate.frame.midY > origin.frame.midY
            }
        }.min { lhs, rhs in
            hypot(lhs.frame.midX - origin.frame.midX, lhs.frame.midY - origin.frame.midY)
                < hypot(rhs.frame.midX - origin.frame.midX, rhs.frame.midY - origin.frame.midY)
        }
    }

    private func refreshSnapshot(showHUD: Bool) {
        let displays = TilingWindowSnapshot.displays()
        let snap = engine.uiSnapshot(
            isPaused: isPaused,
            displays: displays,
            spacing: currentSpacing,
            assignments: store.assignments,
            rules: store.rules,
            extraNamed: store.namedWorkspaces,
            customOrder: store.workspaceOrder,
            physicalDisplayOrder: settings.tilingPhysicalDisplayOrder,
            focusedWindowID: focusedManagedWindowID())
        snapshot = snap
        if showHUD && isActivelyTiling && settings.tilingHUDStyle != .off {
            hudController.show(
                snapshot: snap,
                style: settings.tilingHUDStyle,
                position: settings.tilingHUDPosition,
                physicalDisplayOrder: settings.tilingPhysicalDisplayOrder,
                onSelectWorkspace: { [weak self] ws in self?.switchToWorkspace(ws, allowRepeatCycle: false) })
        }
    }

    private func scheduleMemorySettle(liveWindows: [TilingLiveWindow]) {
        memorySettleTask?.cancel()
        let liveByID = Dictionary(uniqueKeysWithValues: liveWindows.map { ($0.windowID, $0) })
        memorySettleTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(10)) } catch { return }
            guard let self, !Task.isCancelled, self.isActivelyTiling else { return }
            let now = Date()
            let grouped = Dictionary(grouping: self.engine.windows.values) { $0.bundleID }
            self.windowMemory.update { memory in
                for (bundleID, records) in grouped {
                    let placements: [TilingWindowMemory.Placement] = records.compactMap { record in
                        guard let ws = self.engine.workspace(of: record.residency) else { return nil }
                        let live = liveByID[record.windowID]
                        let isFloat: Bool
                        let isPin: Bool
                        switch record.residency {
                        case .floating: (isFloat, isPin) = (true, false)
                        case .pinned: (isFloat, isPin) = (true, true)
                        default: (isFloat, isPin) = (false, false)
                        }
                        return TilingWindowMemory.Placement(
                            workspace: ws, isFloating: isFloat, isPinned: isPin,
                            lastFrame: record.lastFrame,
                            documentPath: live?.documentPath, title: live?.title)
                    }
                    memory.remember(bundleID: bundleID, placements: placements, now: now)
                }
            }
        }
    }

    private func loadPersistedState() {
        guard let data = try? Data(contentsOf: stateFileURL),
            let decoded = try? JSONDecoder().decode(TilingEngineState.self, from: data)
        else { return }
        engine = decoded
    }

    private func savePersistedState() {
        let directory = stateFileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(engine) else { return }
        try? data.write(to: stateFileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stateFileURL.path)
    }
}
