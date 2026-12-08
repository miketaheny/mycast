// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import AppKit
@preconcurrency import ApplicationServices

/// Performs all Accessibility frame writes, back-to-front parking, reveal verification, focus, and tab detach.
@MainActor
enum TilingWindowApplier {
    struct ApplyResult {
        var learnedMinimums: [String: CGSize] = [:]
        var appliedFrames: [UInt32: CGRect] = [:]
        var failedWindowIDs: [UInt32] = []
    }

    /// Writes target frames grouped per app (frontmost app first) with AXEnhancedUserInterface suppressed.
    static func applyFrames(
        _ targets: [UInt32: CGRect],
        handles: [UInt32: TilingWindowSnapshot.LiveHandle],
        displayBoundsByWindow: [UInt32: CGRect]
    ) -> ApplyResult {
        var result = ApplyResult()
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let grouped = Dictionary(grouping: targets.keys) { handles[$0]?.live.pid ?? 0 }
        let orderedPIDs = grouped.keys.sorted { lhs, rhs in
            if lhs == frontPID { return true }
            if rhs == frontPID { return false }
            return lhs < rhs
        }

        for pid in orderedPIDs {
            guard let windowIDs = grouped[pid],
                let sampleHandle = windowIDs.compactMap({ handles[$0] }).first
            else { continue }
            let restoreEnhanced = AXWindowAccess.suppressEnhancedUserInterface(on: sampleHandle.applicationElement)
            defer { restoreEnhanced() }

            for windowID in windowIDs {
                guard let target = targets[windowID], let handle = handles[windowID] else { continue }
                let canvas = displayBoundsByWindow[windowID]
                if let actual = AXWindowAccess.write(
                    target, anchor: .topLeading, to: handle.element,
                    current: handle.live.frame, canResize: handle.canResize, canvas: canvas)
                {
                    result.appliedFrames[windowID] = actual
                    if handle.canResize,
                        actual.width > target.width + AXWindowAccess.clampTolerance
                            || actual.height > target.height + AXWindowAccess.clampTolerance
                    {
                        let learned = CGSize(
                            width: max(actual.width, target.width),
                            height: max(actual.height, target.height))
                        result.learnedMinimums[handle.live.bundleID] = learned
                    }
                } else {
                    result.failedWindowIDs.append(windowID)
                }
            }
        }
        return result
    }

    /// Parks windows off-screen back-to-front after durably writing each recovery frame to `ledger`.
    @discardableResult
    static func parkWindows(
        _ items: [(windowID: UInt32, workspace: TilingWorkspaceID, hostDisplay: CGRect, recoveryFrame: CGRect, isFloating: Bool, isScratchpad: Bool)],
        allDisplays: [CGRect],
        handles: [UInt32: TilingWindowSnapshot.LiveHandle],
        ledger: TilingParkingLedger
    ) -> [UInt32] {
        // Order back-to-front using WindowServer z-order so stacked Fullscreen windows never flash.
        let zOrder = TilingWindowSnapshot.onScreenWindowServerEntries().map(\.windowID)
        let zRank = Dictionary(uniqueKeysWithValues: zOrder.enumerated().map { ($0.element, $0.offset) })
        let ordered = items.sorted { (zRank[$0.windowID] ?? -1) > (zRank[$1.windowID] ?? -1) }

        var parkedIDs: [UInt32] = []
        let now = Date()
        for item in ordered {
            guard let handle = handles[item.windowID] else { continue }
            let record = TilingParkedRecord(
                windowID: item.windowID,
                pid: handle.live.pid,
                bundleID: handle.live.bundleID,
                workspace: item.workspace,
                recoveryFrame: item.recoveryFrame,
                wasFloating: item.isFloating,
                wasScratchpad: item.isScratchpad,
                parkedAt: now)
            // Invariant: recovery frame must reach disk BEFORE the window moves off-screen.
            guard ledger.record(record) else { continue }
            let origin = TilingParking.parkingOrigin(
                for: handle.live.frame.size, on: item.hostDisplay, avoiding: allDisplays)
            if AXWindowAccess.setPosition(origin, on: handle.element) {
                parkedIDs.append(item.windowID)
            } else {
                _ = ledger.remove(windowID: item.windowID)
            }
        }
        return parkedIDs
    }

    /// Reveals parked windows onto their target frames and confirms arrival via WindowServer.
    static func revealWindows(
        _ targets: [UInt32: CGRect],
        handles: [UInt32: TilingWindowSnapshot.LiveHandle],
        displayBoundsByWindow: [UInt32: CGRect],
        ledger: TilingParkingLedger
    ) -> (confirmed: [UInt32], failed: [UInt32]) {
        let applied = applyFrames(targets, handles: handles, displayBoundsByWindow: displayBoundsByWindow)
        let serverEntries = Dictionary(
            uniqueKeysWithValues: TilingWindowSnapshot.onScreenWindowServerEntries().map { ($0.windowID, $0.bounds) })

        var confirmed: [UInt32] = []
        var failed = applied.failedWindowIDs

        for (windowID, target) in targets where !failed.contains(windowID) {
            if let liveBounds = serverEntries[windowID] {
                let dx = abs(liveBounds.origin.x - target.origin.x)
                let dy = abs(liveBounds.origin.y - target.origin.y)
                if dx <= 32 && dy <= 32 {
                    confirmed.append(windowID)
                } else {
                    failed.append(windowID)
                }
            } else if applied.appliedFrames[windowID] != nil {
                confirmed.append(windowID)
            } else {
                failed.append(windowID)
            }
        }
        _ = ledger.removeAll(windowIDs: confirmed)
        return (confirmed, failed)
    }

    /// Restores every window recorded in `ledger` back to a connected display (synchronous for quit/pause).
    @discardableResult
    static func restoreAllParked(ledger: TilingParkingLedger) -> (restored: Int, remaining: Int) {
        guard !ledger.isEmpty, Permissions.isAccessibilityTrusted() else {
            return (0, ledger.entries.count)
        }
        let displays = TilingWindowSnapshot.displays().map(\.visibleFrame)
        let handles = Dictionary(
            uniqueKeysWithValues: TilingWindowSnapshot.captureWindows().map { ($0.live.windowID, $0) })
        let serverIDs = Set(TilingWindowSnapshot.onScreenWindowServerEntries().map(\.windowID))
        let runningPIDs = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))

        var restoredCount = 0
        var clearedIDs: [UInt32] = []

        for (windowID, entry) in ledger.entries {
            if let handle = handles[windowID] {
                let target = TilingParking.recoveryFrame(for: entry.recoveryFrame, on: displays)
                let restoreEnhanced = AXWindowAccess.suppressEnhancedUserInterface(on: handle.applicationElement)
                let written = AXWindowAccess.write(
                    target, anchor: .topLeading, to: handle.element,
                    current: handle.live.frame, canResize: handle.canResize, canvas: nil)
                restoreEnhanced()
                if written != nil {
                    clearedIDs.append(windowID)
                    restoredCount += 1
                }
            } else if !runningPIDs.contains(entry.pid) && !serverIDs.contains(windowID) {
                // Process exited and window server dropped the window; retire stale entry.
                clearedIDs.append(windowID)
            }
        }
        _ = ledger.removeAll(windowIDs: clearedIDs)
        return (restoredCount, ledger.entries.count)
    }

    /// Raises and focuses a window, optionally warping the pointer for Mouse Follows Focus.
    static func focusWindow(
        _ handle: TilingWindowSnapshot.LiveHandle,
        mouseFollowsFocus: TilingMouseFollowsFocus,
        displays: [TilingDisplay],
        onWarp: ((CGPoint) -> Void)? = nil
    ) {
        AXWindowAccess.focus(handle.element, in: handle.applicationElement, of: handle.app)
        guard mouseFollowsFocus != .off, NSEvent.pressedMouseButtons == 0 else { return }
        let pointer = TilingWindowSnapshot.currentPointerInAX()
        let frame = AXWindowAccess.frame(of: handle.element) ?? handle.live.frame
        let center = CGPoint(x: frame.midX.rounded(), y: frame.midY.rounded())
        switch mouseFollowsFocus {
        case .off:
            return
        case .display:
            let pointerDisplay = displays.first { $0.frame.contains(pointer) }?.uuid
            let targetDisplay = displays.first { $0.frame.contains(center) }?.uuid
            guard pointerDisplay != targetDisplay else { return }
            warpCursor(to: center, onWarp: onWarp)
        case .window:
            guard !frame.contains(pointer) else { return }
            warpCursor(to: center, onWarp: onWarp)
        }
    }

    static func warpCursor(to axPoint: CGPoint, onWarp: ((CGPoint) -> Void)? = nil) {
        guard NSEvent.pressedMouseButtons == 0 else { return }
        CGWarpMouseCursorPosition(axPoint)
        CGAssociateMouseAndMouseCursorPosition(1)
        onWarp?(axPoint)
    }

    /// Triggers the focused app's "Move Tab to New Window" menu command through Accessibility.
    static func triggerMoveTabToNewWindow(for app: NSRunningApplication) -> Bool {
        let appElement = AXWindowAccess.application(for: app.processIdentifier, timeout: 0.5)
        guard let menuBar = AXWindowAccess.element(appElement, kAXMenuBarAttribute) else { return false }
        guard let item = findMoveTabMenuItem(in: menuBar, depth: 0) else { return false }
        var enabled: CFTypeRef?
        if AXUIElementCopyAttributeValue(item, kAXEnabledAttribute as CFString, &enabled) == .success,
            (enabled as? Bool) == false
        {
            return false
        }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }

    private static let moveTabTitles: Set<String> = [
        "move tab to new window",
        "move tabs to new window"
    ]

    private static func findMoveTabMenuItem(in element: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth < 5 else { return nil }
        if let identifier = AXWindowAccess.string(element, kAXIdentifierAttribute),
            identifier == "moveTabToNewWindow:"
        {
            return element
        }
        if let title = AXWindowAccess.string(element, kAXTitleAttribute)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
            moveTabTitles.contains(title)
        {
            return element
        }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
            let children = value as? [AXUIElement]
        else { return nil }
        for child in children {
            if let found = findMoveTabMenuItem(in: child, depth: depth + 1) { return found }
        }
        return nil
    }
}
