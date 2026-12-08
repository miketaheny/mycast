import AppKit
@preconcurrency import ApplicationServices

@MainActor
final class WindowPlacementObserver {
    struct Window {
        var element: AXUIElement
        var frame: CGRect
        var identities: [String]
        var hash: CFHashCode { CFHash(element) }
    }

    let app: NSRunningApplication
    let application: AXUIElement
    var onChange: ((WindowPlacementObserver, String, CFHashCode) -> Void)?
    private var observer: AXObserver?
    private var observed: [AXUIElement] = []
    private var active = false

    init(app: NSRunningApplication) {
        self.app = app
        application = AXWindowAccess.application(for: app.processIdentifier, timeout: 0.1)
    }

    @discardableResult
    func start() -> Bool {
        guard !active else { return true }
        let result = AXObserverCreate(app.processIdentifier, { _, element, notification, context in
            guard let context else { return }
            let owner = Unmanaged<WindowPlacementObserver>.fromOpaque(context).takeUnretainedValue()
            let name = notification as String
            let hash = CFHash(element)
            Task { @MainActor in
                guard owner.active else { return }
                owner.onChange?(owner, name, hash)
            }
        }, &observer)
        guard result == .success, let observer else { return false }
        active = true
        for notification in [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification] {
            add(notification, to: application)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        return true
    }

    func stop() {
        active = false
        guard let observer else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observed.removeAll()
        self.observer = nil
    }

    func windows() -> [Window] {
        let elements = AXWindowAccess.windows(in: application)
        for old in observed where !elements.contains(where: { CFEqual($0, old) }) {
            for notification in Self.windowNotifications {
                if let observer { AXObserverRemoveNotification(observer, old, notification as CFString) }
            }
        }
        for element in elements where !observed.contains(where: { CFEqual($0, element) }) {
            for notification in Self.windowNotifications { add(notification, to: element) }
        }
        observed = elements
        return elements.compactMap { element in
            AXUIElementSetMessagingTimeout(element, 0.1)
            guard AXWindowAccess.string(element, kAXSubroleAttribute) == (kAXStandardWindowSubrole as String),
                AXWindowAccess.bool(element, kAXMinimizedAttribute) != true,
                !AXWindowAccess.isFullScreen(element),
                AXWindowAccess.isSettable(kAXPositionAttribute, on: element),
                let frame = AXWindowAccess.frame(of: element), frame.width > 0, frame.height > 0
            else { return nil }
            return Window(element: element, frame: frame, identities: identities(element))
        }
    }

    private func identities(_ element: AXUIElement) -> [String] {
        [kAXDocumentAttribute, kAXIdentifierAttribute, kAXTitleAttribute].compactMap { attribute in
            if let value = AXWindowAccess.string(element, attribute), !value.isEmpty, value.count <= 2048 {
                return attribute + ":" + value
            }
            return nil
        }
    }

    private func add(_ notification: String, to element: AXUIElement) {
        guard let observer else { return }
        AXObserverAddNotification(
            observer, element, notification as CFString, Unmanaged.passUnretained(self).toOpaque())
    }

    private static let windowNotifications = [
        kAXMovedNotification, kAXResizedNotification, kAXUIElementDestroyedNotification,
        kAXTitleChangedNotification, kAXWindowDeminiaturizedNotification
    ]
}
