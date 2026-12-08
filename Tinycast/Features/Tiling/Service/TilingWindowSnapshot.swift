// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import AppKit
@preconcurrency import ApplicationServices
import ColorSync

/// Reads connected displays, live AX windows, CGWindowList z-order, and setup conflicts.
@MainActor
enum TilingWindowSnapshot {
    struct LiveHandle {
        var live: TilingLiveWindow
        var element: AXUIElement
        var applicationElement: AXUIElement
        var app: NSRunningApplication
        var canResize: Bool
    }

    struct EnvironmentConflict: Identifiable, Equatable {
        enum Kind: Equatable {
            case stageManager
            case macOSEdgeTiling
            case competingManager(bundleID: String, name: String)
        }

        var id: String
        var title: String
        var detail: String
        var kind: Kind
    }

    private static let competingManagers: [(bundleID: String, name: String)] = [
        ("bobko.aerospace", "AeroSpace"),
        ("com.koekeishiya.yabai", "yabai"),
        ("com.amethyst.Amethyst", "Amethyst"),
        ("anomaly.spaceman", "Spaceman")
    ]

    static func displays() -> [TilingDisplay] {
        let screens = NSScreen.screens
        let geometry = AXGeometry(screens: screens)
        let mainOrigin = screens.first { $0.frame.origin == .zero } ?? screens.first

        return screens.compactMap { screen in
            guard let rawID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
                let uuid = AXScreens.uuid(of: rawID)
            else { return nil }
            let isMain = (screen === mainOrigin)
            let isBuiltin = CGDisplayIsBuiltin(rawID) != 0
            return TilingDisplay(
                uuid: uuid,
                name: screen.localizedName,
                frame: geometry.flip(screen.frame),
                visibleFrame: geometry.flip(screen.visibleFrame),
                isMain: isMain,
                isBuiltin: isBuiltin)
        }
    }

    /// Reads all eligible windows of other regular applications via Accessibility.
    static func captureWindows() -> [LiveHandle] {
        guard Permissions.isAccessibilityTrusted() else { return [] }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ownPID && !$0.isTerminated
        }

        var handles: [LiveHandle] = []
        for app in apps {
            guard let bundleID = app.bundleIdentifier else { continue }
            let pid = app.processIdentifier
            let appElement = AXWindowAccess.application(for: pid, timeout: 0.5)
            let focusedElement = pid == frontPID ? AXWindowAccess.element(appElement, kAXFocusedWindowAttribute) : nil
            let focusedID = focusedElement.flatMap(AXWindowAccess.windowID(of:))

            for element in AXWindowAccess.windows(in: appElement) {
                guard AXWindowAccess.string(element, kAXRoleAttribute) == (kAXWindowRole as String),
                    let windowID = AXWindowAccess.windowID(of: element),
                    let frame = AXWindowAccess.frame(of: element)
                else { continue }

                let subrole = AXWindowAccess.string(element, kAXSubroleAttribute) ?? ""
                let isDialog = subrole == (kAXDialogSubrole as String)
                    || subrole == (kAXSystemDialogSubrole as String)
                    || subrole == (kAXFloatingWindowSubrole as String)
                if subrole == (kAXUnknownSubrole as String) { continue }
                let isStandard = subrole == (kAXStandardWindowSubrole as String) || isDialog
                guard isStandard else { continue }
                guard AXWindowAccess.isSettable(kAXPositionAttribute, on: element) else { continue }

                let canResize = AXWindowAccess.isSettable(kAXSizeAttribute, on: element)
                let isMinimized = AXWindowAccess.bool(element, kAXMinimizedAttribute) == true
                let isFullScreen = AXWindowAccess.isFullScreen(element)
                let title = AXWindowAccess.string(element, kAXTitleAttribute) ?? ""
                let doc = AXWindowAccess.string(element, kAXDocumentAttribute)

                let live = TilingLiveWindow(
                    windowID: windowID,
                    pid: pid,
                    bundleID: bundleID,
                    appName: app.localizedName ?? bundleID,
                    title: title,
                    documentPath: doc,
                    frame: frame,
                    isResizable: canResize,
                    isDialog: isDialog,
                    isMinimized: isMinimized,
                    isHiddenApp: app.isHidden,
                    isNativeFullScreen: isFullScreen,
                    isFocused: pid == frontPID && focusedID == windowID)
                handles.append(
                    LiveHandle(
                        live: live, element: element, applicationElement: appElement,
                        app: app, canResize: canResize))
            }
        }
        return handles
    }

    /// Front-to-back on-screen window IDs and bounds from WindowServer (fast, no AX round trips).
    static func onScreenWindowServerEntries() -> [(windowID: UInt32, pid: pid_t, bounds: CGRect, layer: Int)] {
        guard let raw = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        return raw.compactMap { dict in
            guard let id = dict[kCGWindowNumber as String] as? UInt32,
                let pid = dict[kCGWindowOwnerPID as String] as? pid_t,
                let layer = dict[kCGWindowLayer as String] as? Int,
                let boundsDict = dict[kCGWindowBounds as String] as? [String: Any],
                let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else { return nil }
            return (id, pid, rect, layer)
        }
    }

    /// Returns the frontmost layer-0 window ID under an AX-space point (excluding our own process).
    static func frontmostWindowID(at axPoint: CGPoint, excludingPID: pid_t) -> (windowID: UInt32, pid: pid_t)? {
        for entry in onScreenWindowServerEntries() where entry.layer == 0 {
            guard entry.bounds.contains(axPoint) else { continue }
            if entry.pid == excludingPID { return nil }
            return (entry.windowID, entry.pid)
        }
        return nil
    }

    /// Current pointer location in AX coordinate space (top-left origin, +Y down).
    static func currentPointerInAX() -> CGPoint {
        let screens = NSScreen.screens
        let primaryHeight = (screens.first { $0.frame.origin == .zero } ?? screens.first)?.frame.height ?? 0
        let cocoa = NSEvent.mouseLocation
        return CGPoint(x: cocoa.x, y: primaryHeight - cocoa.y)
    }

    /// Detects conflicting macOS settings or competing tiling window managers for the Setup Assistant.
    static func detectConflicts() -> [EnvironmentConflict] {
        var conflicts: [EnvironmentConflict] = []
        let wmDefaults = UserDefaults(suiteName: "com.apple.WindowManager")
        if wmDefaults?.bool(forKey: "GloballyEnabled") == true {
            conflicts.append(
                EnvironmentConflict(
                    id: "stage-manager",
                    title: String(localized: "Stage Manager is enabled"),
                    detail: String(localized: "Stage Manager repositions and hides windows automatically."),
                    kind: .stageManager))
        }
        if wmDefaults?.object(forKey: "EnableTilingByEdgeDrag") as? Bool == true {
            conflicts.append(
                EnvironmentConflict(
                    id: "edge-tiling",
                    title: String(localized: "macOS edge tiling is enabled"),
                    detail: String(localized: "Dragging windows to screen edges may conflict with tile dragging."),
                    kind: .macOSEdgeTiling))
        }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
        for manager in competingManagers where running.contains(manager.bundleID.lowercased()) {
            conflicts.append(
                EnvironmentConflict(
                    id: "wm-\(manager.bundleID)",
                    title: String(localized: "\(manager.name) is running"),
                    detail: String(localized: "Running two tiling window managers simultaneously can fight over window positions."),
                    kind: .competingManager(bundleID: manager.bundleID, name: manager.name)))
        }
        return conflicts
    }

    static func resolveConflict(_ kind: EnvironmentConflict.Kind) {
        switch kind {
        case .stageManager:
            if let defaults = UserDefaults(suiteName: "com.apple.WindowManager") {
                defaults.set(false, forKey: "GloballyEnabled")
            }
        case .macOSEdgeTiling:
            if let defaults = UserDefaults(suiteName: "com.apple.WindowManager") {
                defaults.set(false, forKey: "EnableTilingByEdgeDrag")
            }
        case .competingManager(let bundleID, _):
            for app in NSWorkspace.shared.runningApplications
            where app.bundleIdentifier?.caseInsensitiveCompare(bundleID) == .orderedSame {
                app.terminate()
            }
        }
    }
}
