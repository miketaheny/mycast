// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import AppKit
@preconcurrency import ApplicationServices
import Carbon
import Synchronization

/// Owns workspace, display, AX, pointer-drag, focus-follows-mouse, swipe, option-click, overlay, and ⌘Tab monitors.
@MainActor
final class TilingEventMonitor {
    struct Callbacks {
        var onWindowsChanged: () -> Void
        var onDisplaysChanged: () -> Void
        var onFocusChanged: () -> Void
        var onDragPreview: (UInt32, CGPoint, Bool) -> Void
        var onDragCommit: (UInt32, CGPoint, CGRect, CGRect) -> Void
        var onDragCancel: () -> Void
        var onHoverFocusTile: (UInt32) -> Void
        var onTrackpadSwipe: (Int, CGPoint) -> Void
        var onOverlayShow: () -> Void
        var onOverlayHide: () -> Void
        var onCommandTabPress: (Bool) -> Void
        var onCommandTabRelease: () -> Void
        var onCommandTabKey: (UInt16, NSEvent.ModifierFlags) -> Void
    }

    private var callbacks: Callbacks?
    private var notifications: [NotificationToken] = []
    private let displayMonitor = WindowPlacementDisplayMonitor()
    private var appObservers: [pid_t: WindowPlacementObserver] = [:]
    private var globalMonitors: [Any] = []
    private var localMonitors: [Any] = []

    // Pointer drag/resize tracking
    private var dragWindowID: UInt32?
    private var dragStartFrame: CGRect?
    private var dragLeftEdgeBand = false

    // Focus-follows-mouse dwell
    private var hoverTask: Task<Void, Never>?
    private var lastWarpPoint: CGPoint?
    private var lastPointerPoint: CGPoint = .zero

    // Window Overlay hold detection
    private var overlayHoldTask: Task<Void, Never>?
    private var overlayVisible = false
    private var overlaySuppressedUntilRelease = false
    private var lastShortcutTimestamp: ContinuousClock.Instant?

    // Trackpad swipe accumulation
    private var swipeAccumulatedX: CGFloat = 0
    private var swipeFiredInGesture = false

    // Off-main CGEventTap session for Option-click keep-visible & optional ⌘Tab switcher
    private var tapSession: TapSession?

    // Dynamic configuration flags
    var focusFollowsMouse = false
    var trackpadSwipe: TilingTrackpadSwipe = .off
    var optionClickKeepVisible = true {
        didSet { syncTapFlags() }
    }
    var windowOverlayEnabled = false
    var overlayBaseModifier: TilingBaseModifier = .option
    var commandTabEnabled = false {
        didSet { syncTapFlags() }
    }
    var isCommandTabSessionOpen = false {
        didSet { tapSession?.setCommandTabSessionOpen(isCommandTabSessionOpen) }
    }

    isolated deinit {
        tapSession?.stop()
    }

    func start(callbacks: Callbacks) {
        stop()
        self.callbacks = callbacks
        installSystemNotifications()
        installInputMonitors()
        reconcileAppObservers()
        syncTapFlags()
    }

    func stop() {
        hoverTask?.cancel()
        hoverTask = nil
        overlayHoldTask?.cancel()
        overlayHoldTask = nil
        if overlayVisible {
            overlayVisible = false
            callbacks?.onOverlayHide()
        }
        notifications.removeAll()
        displayMonitor.stop()
        for observer in appObservers.values { observer.stop() }
        appObservers.removeAll()
        for monitor in globalMonitors { NSEvent.removeMonitor(monitor) }
        globalMonitors.removeAll()
        for monitor in localMonitors { NSEvent.removeMonitor(monitor) }
        localMonitors.removeAll()
        tapSession?.stop()
        tapSession = nil
        dragWindowID = nil
        dragStartFrame = nil
        isCommandTabSessionOpen = false
        callbacks = nil
    }

    func recordShortcutFired() {
        lastShortcutTimestamp = ContinuousClock.now
        dismissOverlayIfNeeded(suppressUntilRelease: true)
    }

    func recordCursorWarp(at point: CGPoint) {
        lastWarpPoint = point
    }

    func reconcileAppObservers() {
        guard Permissions.isAccessibilityTrusted() else { return }
        let apps = WindowInventory.candidates()
        let pids = Set(apps.map(\.processIdentifier))
        for pid in Array(appObservers.keys) where !pids.contains(pid) {
            appObservers.removeValue(forKey: pid)?.stop()
        }
        for app in apps where appObservers[app.processIdentifier] == nil {
            let observer = WindowPlacementObserver(app: app)
            observer.onChange = { [weak self] _, notification, _ in
                guard let self else { return }
                if notification == kAXFocusedWindowChangedNotification {
                    self.callbacks?.onFocusChanged()
                } else {
                    self.callbacks?.onWindowsChanged()
                }
            }
            if observer.start() {
                appObservers[app.processIdentifier] = observer
            }
        }
    }

    func syncTapFlags() {
        let needsTap = callbacks != nil && (optionClickKeepVisible || commandTabEnabled)
        guard needsTap, Permissions.isAccessibilityTrusted() else {
            tapSession?.stop()
            tapSession = nil
            return
        }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        if let existing = tapSession, existing.isActive {
            existing.updateConfig(
                optionClickKeepVisible: optionClickKeepVisible,
                commandTabEnabled: commandTabEnabled,
                frontPID: frontPID)
            return
        }
        let session = TapSession(
            ownPID: ProcessInfo.processInfo.processIdentifier,
            optionClickKeepVisible: optionClickKeepVisible,
            commandTabEnabled: commandTabEnabled,
            frontPID: frontPID,
            onCommandTabPress: { [weak self] backwards in
                self?.callbacks?.onCommandTabPress(backwards)
            },
            onCommandTabRelease: { [weak self] in
                self?.callbacks?.onCommandTabRelease()
            },
            onCommandTabKey: { [weak self] keyCode, rawFlags in
                self?.callbacks?.onCommandTabKey(keyCode, NSEvent.ModifierFlags(rawValue: rawFlags))
            })
        tapSession = session
        let thread = Thread { session.run() }
        thread.name = "com.tinycast.tiling-event-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private func installSystemNotifications() {
        displayMonitor.onChange = { [weak self] in self?.callbacks?.onDisplaysChanged() }
        displayMonitor.start()

        let appToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.callbacks?.onDisplaysChanged() }
        }
        notifications.append(NotificationToken(appToken, center: .default))

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let windowEvents: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ]
        for name in windowEvents {
            let token = workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reconcileAppObservers()
                    self?.callbacks?.onWindowsChanged()
                }
            }
            notifications.append(NotificationToken(token, center: workspaceCenter))
        }

        let activateToken = workspaceCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reconcileAppObservers()
                if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
                    self?.tapSession?.setFrontPID(pid)
                }
                self?.callbacks?.onFocusChanged()
            }
        }
        notifications.append(NotificationToken(activateToken, center: workspaceCenter))

        let spaceToken = workspaceCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.callbacks?.onWindowsChanged() }
        }
        notifications.append(NotificationToken(spaceToken, center: workspaceCenter))
    }

    private func installInputMonitors() {
        let dragMask: NSEvent.EventTypeMask = [
            .leftMouseDown, .leftMouseDragged, .leftMouseUp,
            .mouseMoved, .flagsChanged, .keyDown, .scrollWheel
        ]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: dragMask, handler: { [weak self] event in
            Task { @MainActor [weak self] in self?.handleEvent(event) }
        }) {
            globalMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: { [weak self] event in
            self?.handleEvent(event)
            return event
        }) {
            localMonitors.append(local)
        }
    }

    private func handleEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            dismissOverlayIfNeeded(suppressUntilRelease: false)
            beginPointerTrack()
        case .leftMouseDragged:
            continuePointerTrack()
        case .leftMouseUp:
            endPointerTrack()
        case .mouseMoved:
            handleMouseMoved()
        case .flagsChanged:
            handleFlagsChanged(event.modifierFlags)
        case .keyDown:
            if overlayVisible || overlayHoldTask != nil {
                dismissOverlayIfNeeded(suppressUntilRelease: true)
            }
        case .scrollWheel:
            handleTrackpadSwipe(event)
        default:
            break
        }
    }

    // MARK: - Drag & Resize

    private func beginPointerTrack() {
        let pointer = TilingWindowSnapshot.currentPointerInAX()
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let hit = TilingWindowSnapshot.frontmostWindowID(at: pointer, excludingPID: ownPID),
            let bounds = TilingWindowSnapshot.onScreenWindowServerEntries()
                .first(where: { $0.windowID == hit.windowID })?.bounds
        else {
            dragWindowID = nil
            dragStartFrame = nil
            return
        }
        dragWindowID = hit.windowID
        dragStartFrame = bounds
        dragLeftEdgeBand = false
    }

    private func continuePointerTrack() {
        guard let windowID = dragWindowID, let startFrame = dragStartFrame else { return }
        let pointer = TilingWindowSnapshot.currentPointerInAX()
        let displays = TilingWindowSnapshot.displays()
        if let host = displays.first(where: { $0.frame.contains(pointer) }) {
            let band: CGFloat = 64
            let nearEdge = pointer.x <= host.frame.minX + band || pointer.x >= host.frame.maxX - band
            if !nearEdge { dragLeftEdgeBand = true }
        }
        if let current = TilingWindowSnapshot.onScreenWindowServerEntries()
            .first(where: { $0.windowID == windowID })?.bounds,
            abs(current.origin.x - startFrame.origin.x) > 4
                || abs(current.origin.y - startFrame.origin.y) > 4
        {
            callbacks?.onDragPreview(windowID, pointer, dragLeftEdgeBand)
        }
    }

    private func endPointerTrack() {
        guard let windowID = dragWindowID, let startFrame = dragStartFrame else { return }
        dragWindowID = nil
        dragStartFrame = nil
        let pointer = TilingWindowSnapshot.currentPointerInAX()
        guard let finalBounds = TilingWindowSnapshot.onScreenWindowServerEntries()
            .first(where: { $0.windowID == windowID })?.bounds
        else {
            callbacks?.onDragCancel()
            return
        }
        let moved = abs(finalBounds.origin.x - startFrame.origin.x) > 2
            || abs(finalBounds.origin.y - startFrame.origin.y) > 2
            || abs(finalBounds.width - startFrame.width) > 2
            || abs(finalBounds.height - startFrame.height) > 2
        if moved {
            callbacks?.onDragCommit(windowID, pointer, startFrame, finalBounds)
        }
    }

    // MARK: - Focus Follows Mouse

    private func handleMouseMoved() {
        guard focusFollowsMouse, NSEvent.pressedMouseButtons == 0, !overlayVisible else { return }
        let pointer = TilingWindowSnapshot.currentPointerInAX()
        if let warp = lastWarpPoint {
            let dist = hypot(pointer.x - warp.x, pointer.y - warp.y)
            if dist < 6 { return }
            lastWarpPoint = nil
        }
        guard hypot(pointer.x - lastPointerPoint.x, pointer.y - lastPointerPoint.y) >= 2 else { return }
        lastPointerPoint = pointer

        hoverTask?.cancel()
        hoverTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            guard let self, !Task.isCancelled, self.focusFollowsMouse,
                NSEvent.pressedMouseButtons == 0, !self.overlayVisible
            else { return }
            let resting = TilingWindowSnapshot.currentPointerInAX()
            let displays = TilingWindowSnapshot.displays()
            if let host = displays.first(where: { $0.frame.contains(resting) }),
                resting.y < host.visibleFrame.minY
            {
                return
            }
            let ownPID = ProcessInfo.processInfo.processIdentifier
            guard let hit = TilingWindowSnapshot.frontmostWindowID(at: resting, excludingPID: ownPID)
            else { return }
            self.callbacks?.onHoverFocusTile(hit.windowID)
        }
    }

    // MARK: - Trackpad Swipe

    private func handleTrackpadSwipe(_ event: NSEvent) {
        guard trackpadSwipe != .off, NSEvent.pressedMouseButtons == 0 else { return }
        if event.phase == .began {
            swipeAccumulatedX = 0
            swipeFiredInGesture = false
        }
        guard !swipeFiredInGesture else {
            if event.phase == .ended || event.phase == .cancelled {
                swipeAccumulatedX = 0
                swipeFiredInGesture = false
            }
            return
        }
        let requiredTouches = trackpadSwipe.fingerCount
        let touches = event.touches(matching: .touching, in: nil).count
        guard touches == requiredTouches else { return }
        swipeAccumulatedX += event.scrollingDeltaX
        let threshold: CGFloat = 90
        if abs(swipeAccumulatedX) >= threshold {
            swipeFiredInGesture = true
            let natural = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
            let swipedLeft = swipeAccumulatedX < 0
            let stepDirection: Int = natural ? (swipedLeft ? 1 : -1) : (swipedLeft ? -1 : 1)
            callbacks?.onTrackpadSwipe(stepDirection, TilingWindowSnapshot.currentPointerInAX())
        }
    }

    // MARK: - Window Overlay Hold Detection

    private func handleFlagsChanged(_ flags: NSEvent.ModifierFlags) {
        guard windowOverlayEnabled else { return }
        let relevant = flags.intersection([.option, .shift, .control, .command])
        let required = overlayModifierFlags(for: overlayBaseModifier)

        if relevant == required, NSEvent.pressedMouseButtons == 0 {
            guard !overlaySuppressedUntilRelease, !overlayVisible, overlayHoldTask == nil else { return }
            let recentlyFiredShortcut = lastShortcutTimestamp.map {
                ContinuousClock.now - $0 < .seconds(2)
            } ?? false
            let delayMs = recentlyFiredShortcut ? 320 : 150
            overlayHoldTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(delayMs)) } catch { return }
                guard let self, !Task.isCancelled, !self.overlaySuppressedUntilRelease,
                    NSEvent.pressedMouseButtons == 0
                else { return }
                self.overlayHoldTask = nil
                self.overlayVisible = true
                self.callbacks?.onOverlayShow()
            }
        } else {
            if relevant.isEmpty { overlaySuppressedUntilRelease = false }
            dismissOverlayIfNeeded(suppressUntilRelease: false)
        }
    }

    private func dismissOverlayIfNeeded(suppressUntilRelease: Bool) {
        overlayHoldTask?.cancel()
        overlayHoldTask = nil
        if suppressUntilRelease { overlaySuppressedUntilRelease = true }
        if overlayVisible {
            overlayVisible = false
            callbacks?.onOverlayHide()
        }
    }

    private func overlayModifierFlags(for base: TilingBaseModifier) -> NSEvent.ModifierFlags {
        switch base {
        case .option: [.option, .shift]
        case .controlOption: [.control, .option, .shift]
        case .controlOptionCommand: [.control, .option, .command, .shift]
        }
    }

    // MARK: - Off-Main CGEventTap Session

    fileprivate final class TapSession: Sendable {
        // Core Foundation allows cross-thread run-loop control; only the worker uses the port.
        private struct Installation: @unchecked Sendable {
            let port: CFMachPort
            let runLoop: CFRunLoop
        }

        private struct State {
            var isActive = true
            var installation: Installation?
            var optionClickKeepVisible: Bool
            var commandTabEnabled: Bool
            var commandTabSessionOpen = false
            var frontPID: pid_t
        }

        private let ownPID: pid_t
        private let state: Mutex<State>
        private let onCommandTabPress: @MainActor @Sendable (Bool) -> Void
        private let onCommandTabRelease: @MainActor @Sendable () -> Void
        private let onCommandTabKey: @MainActor @Sendable (UInt16, UInt) -> Void

        init(
            ownPID: pid_t,
            optionClickKeepVisible: Bool,
            commandTabEnabled: Bool,
            frontPID: pid_t,
            onCommandTabPress: @escaping @MainActor @Sendable (Bool) -> Void,
            onCommandTabRelease: @escaping @MainActor @Sendable () -> Void,
            onCommandTabKey: @escaping @MainActor @Sendable (UInt16, UInt) -> Void
        ) {
            self.ownPID = ownPID
            self.state = Mutex(
                State(
                    optionClickKeepVisible: optionClickKeepVisible,
                    commandTabEnabled: commandTabEnabled,
                    frontPID: frontPID))
            self.onCommandTabPress = onCommandTabPress
            self.onCommandTabRelease = onCommandTabRelease
            self.onCommandTabKey = onCommandTabKey
        }

        var isActive: Bool { state.withLock { $0.isActive } }

        func updateConfig(optionClickKeepVisible: Bool, commandTabEnabled: Bool, frontPID: pid_t) {
            state.withLock {
                $0.optionClickKeepVisible = optionClickKeepVisible
                $0.commandTabEnabled = commandTabEnabled
                $0.frontPID = frontPID
            }
        }

        func setFrontPID(_ pid: pid_t) {
            state.withLock { $0.frontPID = pid }
        }

        func setCommandTabSessionOpen(_ open: Bool) {
            state.withLock { $0.commandTabSessionOpen = open }
        }

        func stop() {
            state.withLock { state in
                state.isActive = false
                guard let runLoop = state.installation?.runLoop else { return }
                CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) {
                    CFRunLoopStop(CFRunLoopGetCurrent())
                }
                CFRunLoopWakeUp(runLoop)
            }
        }

        func reenable() {
            state.withLock { state in
                guard state.isActive, let port = state.installation?.port else { return }
                CGEvent.tapEnable(tap: port, enable: true)
            }
        }

        func run() {
            autoreleasepool {
                defer {
                    state.withLock {
                        $0.isActive = false
                        $0.installation = nil
                    }
                }
                let mask: CGEventMask =
                    (1 << CGEventType.leftMouseDown.rawValue)
                    | (1 << CGEventType.keyDown.rawValue)
                    | (1 << CGEventType.flagsChanged.rawValue)
                guard isActive,
                    let port = CGEvent.tapCreate(
                        tap: .cgSessionEventTap,
                        place: .headInsertEventTap,
                        options: .defaultTap,
                        eventsOfInterest: mask,
                        callback: tilingEventTapCallback,
                        userInfo: Unmanaged.passUnretained(self).toOpaque())
                else { return }
                defer {
                    CGEvent.tapEnable(tap: port, enable: false)
                    CFMachPortInvalidate(port)
                }
                guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0),
                    let runLoop = CFRunLoopGetCurrent()
                else { return }
                CFRunLoopAddSource(runLoop, source, .defaultMode)
                defer { CFRunLoopRemoveSource(runLoop, source, .defaultMode) }
                let shouldRun = state.withLock { state in
                    guard state.isActive else { return false }
                    state.installation = Installation(port: port, runLoop: runLoop)
                    return true
                }
                guard shouldRun else { return }
                CFRunLoopRun()
            }
        }

        func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
            let snapshot = state.withLock { $0 }
            guard snapshot.isActive else { return Unmanaged.passUnretained(event) }

            if type == .leftMouseDown, snapshot.optionClickKeepVisible,
                event.flags.contains(.maskAlternate)
            {
                let point = event.location
                if point.y > 28, let hitPID = Self.frontmostPID(at: point, excludingPID: ownPID),
                    hitPID != snapshot.frontPID
                {
                    event.flags.remove(.maskAlternate)
                }
                return Unmanaged.passUnretained(event)
            }

            if snapshot.commandTabEnabled {
                if type == .keyDown {
                    let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
                    let flags = event.flags
                    let isCmdOnly = flags.contains(.maskCommand)
                        && !flags.contains(.maskControl) && !flags.contains(.maskAlternate)
                    if isCmdOnly && keyCode == UInt16(kVK_Tab) {
                        let backwards = flags.contains(.maskShift)
                        Task { @MainActor [weak self] in
                            guard let self, self.isActive else { return }
                            self.onCommandTabPress(backwards)
                        }
                        return nil
                    }
                    if snapshot.commandTabSessionOpen {
                        let rawFlags = UInt(flags.rawValue)
                        Task { @MainActor [weak self] in
                            guard let self, self.isActive else { return }
                            self.onCommandTabKey(keyCode, rawFlags)
                        }
                        return nil
                    }
                } else if type == .flagsChanged, snapshot.commandTabSessionOpen,
                    !event.flags.contains(.maskCommand)
                {
                    Task { @MainActor [weak self] in
                        guard let self, self.isActive else { return }
                        self.onCommandTabRelease()
                    }
                }
            }
            return Unmanaged.passUnretained(event)
        }

        private static func frontmostPID(at point: CGPoint, excludingPID: pid_t) -> pid_t? {
            guard let raw = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
            else { return nil }
            for dict in raw {
                guard let layer = dict[kCGWindowLayer as String] as? Int, layer == 0,
                    let pid = dict[kCGWindowOwnerPID as String] as? pid_t,
                    let boundsDict = dict[kCGWindowBounds as String] as? [String: Any],
                    let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                    rect.contains(point)
                else { continue }
                return pid == excludingPID ? nil : pid
            }
            return nil
        }
    }
}

private func tilingEventTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let session = Unmanaged<TilingEventMonitor.TapSession>.fromOpaque(userInfo).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        session.reenable()
        return Unmanaged.passUnretained(event)
    }
    return session.handle(type: type, event: event)
}
