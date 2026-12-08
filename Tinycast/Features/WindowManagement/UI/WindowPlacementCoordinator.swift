import AppKit
@preconcurrency import ApplicationServices

@MainActor
@Observable
final class WindowPlacementCoordinator {
    private struct WindowKey: Hashable {
        var pid: pid_t
        var hash: CFHashCode
    }

    private struct Binding {
        var recordID: UUID
        var ignoreUntil: ContinuousClock.Instant
    }

    private let settings: AppSettings
    private let store: WindowPlacementStore
    private let displays = WindowPlacementDisplayMonitor()
    private var notifications: [NotificationToken] = []
    private var observers: [pid_t: WindowPlacementObserver] = [:]
    private var bindings: [WindowKey: Binding] = [:]
    private var pending: [WindowKey: Task<Void, Never>] = [:]
    private var settling: Task<Void, Never>?
    private var discovery: Task<Void, Never>?
    private var session = WindowPlacementSession()
    private var layoutHolds: [UUID: WindowPlacementConfiguration] = [:]
    private var sleeping = false
    private var started = false

    private var enabled: Bool {
        started && settings.windowManagementEnabled && settings.windowPlacementEnabled
    }

    init(settings: AppSettings, store: WindowPlacementStore) {
        self.settings = settings
        self.store = store
    }

    func applyEnabled() {
        guard settings.windowManagementEnabled, settings.windowPlacementEnabled else {
            stop()
            return
        }
        guard !started else { return }
        started = true
        displays.onChange = { [weak self] in self?.scheduleSettle() }
        displays.start()
        observe(NSApplication.didChangeScreenParametersNotification, center: .default) {
            $0.scheduleSettle()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            observe(name, center: workspace) { $0.discoverApplications() }
        }
        observe(NSWorkspace.didTerminateApplicationNotification, center: workspace) { $0.reconcile() }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            observe(name, center: workspace) {
                $0.sleeping = true
                $0.suspend()
            }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observe(name, center: workspace) {
                $0.sleeping = false
                $0.scheduleSettle()
            }
        }
        scheduleSettle()
    }

    func requestPermission() {
        if settings.windowPlacementEnabled { _ = Permissions.ensureAccessibility() }
    }

    func stop() {
        started = false
        suspend()
        discovery?.cancel()
        discovery = nil
        displays.stop()
        notifications.removeAll()
        for observer in observers.values { observer.stop() }
        observers.removeAll()
        layoutHolds.removeAll()
        sleeping = false
    }

    func beginArrangement() -> UUID {
        let id = UUID()
        layoutHolds[id] = WindowPlacementDisplays.configuration()
        suspend()
        return id
    }

    func endArrangement(_ id: UUID) {
        guard let configuration = layoutHolds.removeValue(forKey: id), layoutHolds.isEmpty else { return }
        scheduleSettle(rememberCurrent: configuration == WindowPlacementDisplays.configuration())
    }

    private func observe(
        _ name: Notification.Name, center: NotificationCenter,
        action: @escaping @MainActor (WindowPlacementCoordinator) -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.started else { return }
                action(self)
            }
        }
        notifications.append(NotificationToken(token, center: center))
    }

    private func suspend() {
        session.suspend()
        settling?.cancel()
        settling = nil
        for task in pending.values { task.cancel() }
        pending.removeAll()
        bindings.removeAll()
    }

    private func scheduleSettle(rememberCurrent: Bool = false) {
        suspend()
        guard enabled, !sleeping, layoutHolds.isEmpty else { return }
        let generation = session.generation
        settling = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            guard let self, !Task.isCancelled, self.enabled, !self.sleeping,
                self.layoutHolds.isEmpty, self.session.generation == generation
            else { return }
            let configuration = WindowPlacementDisplays.configuration()
            guard self.session.settle(configuration, generation: generation) else { return }
            self.reconcile()
            for observer in self.observers.values {
                self.refresh(observer, rememberCurrent: rememberCurrent)
            }
            if self.session.generation == generation { self.settling = nil }
        }
    }

    private func discoverApplications() {
        guard enabled, !sleeping, layoutHolds.isEmpty else { return }
        if session.configuration == nil {
            if settling == nil { scheduleSettle() }
            return
        }
        discovery?.cancel()
        discovery = Task { [weak self] in
            for delay in [0.0, 0.3, 0.7, 1.5, 3.0] {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard let self, self.enabled, !Task.isCancelled, self.session.configuration != nil else { return }
                self.reconcile()
                for observer in self.observers.values
                where !self.bindings.keys.contains(where: { $0.pid == observer.app.processIdentifier }) {
                    self.refresh(observer)
                }
                if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                    let observer = self.observers[pid]
                {
                    self.refresh(observer)
                }
            }
        }
    }

    private func reconcile() {
        let apps = WindowInventory.candidates()
        let pids = Set(apps.map(\.processIdentifier))
        for pid in Array(observers.keys) where !pids.contains(pid) {
            observers.removeValue(forKey: pid)?.stop()
            for key in Array(bindings.keys) where key.pid == pid {
                bindings.removeValue(forKey: key)
                pending.removeValue(forKey: key)?.cancel()
            }
        }
        guard Permissions.isAccessibilityTrusted(), session.configuration != nil else { return }
        for app in apps where observers[app.processIdentifier] == nil {
            let observer = WindowPlacementObserver(app: app)
            observer.onChange = { [weak self] observer, notification, hash in
                self?.receive(observer, notification: notification, hash: hash)
            }
            if observer.start() { observers[app.processIdentifier] = observer }
        }
    }

    private func receive(_ observer: WindowPlacementObserver, notification: String, hash: CFHashCode) {
        let key = WindowKey(pid: observer.app.processIdentifier, hash: hash)
        if notification == kAXMovedNotification || notification == kAXResizedNotification {
            guard enabled, !sleeping, layoutHolds.isEmpty,
                let binding = bindings[key], ContinuousClock.now >= binding.ignoreUntil,
                NSWorkspace.shared.frontmostApplication?.processIdentifier == key.pid
            else { return }
            scheduleRemember(key, observer: observer)
        } else {
            refresh(observer)
        }
    }

    private func refresh(_ observer: WindowPlacementObserver, rememberCurrent: Bool = false) {
        let configuration = WindowPlacementDisplays.configuration()
        guard enabled, !sleeping, layoutHolds.isEmpty, session.configuration == configuration else {
            if session.configuration != nil { scheduleSettle() }
            return
        }
        guard observers[observer.app.processIdentifier] === observer,
            let bundleID = observer.app.bundleIdentifier
        else { return }
        let windows = observer.windows()
        let live = Set(windows.map(\.hash))
        for key in Array(bindings.keys) where key.pid == observer.app.processIdentifier && !live.contains(key.hash) {
            bindings.removeValue(forKey: key)
            pending.removeValue(forKey: key)?.cancel()
        }
        let geometry = AXGeometry(screens: NSScreen.screens)
        let screens = AXScreens.layoutScreens(geometry: geometry)
        for window in windows {
            let key = WindowKey(pid: observer.app.processIdentifier, hash: window.hash)
            if bindings[key] == nil {
                let identity = uniqueIdentity(window, among: windows)
                let claimed = Set(bindings.filter { $0.key.pid == key.pid }.values.map(\.recordID))
                let record = store.memory.match(
                    bundleID: bundleID, identity: identity, singleWindow: windows.count == 1,
                    excluding: claimed, in: configuration)
                if !rememberCurrent, let record,
                    let screen = screens.first(where: { $0.display.uuid == record.entry.display.uuid }),
                    let frame = WindowLayoutGeometry.resolve(record.entry, on: screen.screen, gap: 0),
                    session.permits(WindowPlacementDisplays.configuration(), generation: session.generation)
                {
                    let restore = AXWindowAccess.suppressEnhancedUserInterface(on: observer.application)
                    _ = AXWindowAccess.write(
                        frame, anchor: record.entry.anchor.placement, to: window.element,
                        current: window.frame, canResize: AXWindowAccess.isSettable(kAXSizeAttribute, on: window.element),
                        canvas: screen.screen.visibleFrame)
                    restore()
                }
                bindings[key] = Binding(
                    recordID: record?.id ?? UUID(),
                    ignoreUntil: ContinuousClock.now.advanced(by: .seconds(record == nil || rememberCurrent ? 0 : 1)))
                if record == nil || rememberCurrent { scheduleRemember(key, observer: observer) }
            }
        }
    }

    private func uniqueIdentity(
        _ window: WindowPlacementObserver.Window, among windows: [WindowPlacementObserver.Window]
    ) -> String? {
        window.identities.first { identity in
            windows.filter { $0.identities.contains(identity) }.count == 1
        }
    }

    private func scheduleRemember(_ key: WindowKey, observer: WindowPlacementObserver) {
        pending[key]?.cancel()
        let generation = session.generation
        pending[key] = Task { [weak self, weak observer] in
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            guard let self, let observer, !Task.isCancelled, self.enabled,
                self.observers[key.pid] === observer,
                self.session.permits(WindowPlacementDisplays.configuration(), generation: generation),
                let configuration = self.session.configuration, let binding = self.bindings[key]
            else { return }
            if NSEvent.pressedMouseButtons != 0 {
                self.scheduleRemember(key, observer: observer)
                return
            }
            let windows = observer.windows()
            guard let window = windows.first(where: { $0.hash == key.hash }),
                let bundleID = observer.app.bundleIdentifier
            else { return }
            let geometry = AXGeometry(screens: NSScreen.screens)
            let screens = AXScreens.layoutScreens(geometry: geometry)
            guard let host = WindowPlacementEngine.screen(containing: window.frame, in: screens.map(\.screen)),
                let screen = screens.first(where: { $0.screen.id == host.id }),
                self.session.permits(WindowPlacementDisplays.configuration(), generation: generation)
            else { return }
            let entry = WindowLayoutGeometry.entry(
                bundleID: bundleID, display: screen.display, frame: window.frame, on: screen.screen)
            self.store.remember(
                WindowPlacementMemory.Record(
                    id: binding.recordID, identity: self.uniqueIdentity(window, among: windows), entry: entry),
                in: configuration)
            self.pending.removeValue(forKey: key)
        }
    }
}
