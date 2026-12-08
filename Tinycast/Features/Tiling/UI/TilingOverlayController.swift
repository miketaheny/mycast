// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import AppKit
import SwiftUI

/// Non-activating Window Overlay: dims the pointed/focused window and shows quick workspace/mode controls.
@MainActor
final class TilingOverlayController {
    struct Actions {
        var onSendToWorkspace: (UInt32, TilingWorkspaceID) -> Void
        var onSendToNextEmpty: (UInt32) -> Void
        var onToggleFloat: (UInt32) -> Void
        var onTogglePin: (UInt32) -> Void
        var onToggleFullscreen: (UInt32) -> Void
        var onSendToScratchpad: (UInt32) -> Void
        var onSwapDirection: (UInt32, TilingDirection) -> Void
    }

    private var dimPanel: NSPanel?
    private var cardPanel: NSPanel?
    private(set) var targetWindowID: UInt32?

    var isVisible: Bool { cardPanel != nil }

    func show(
        windowID: UInt32,
        windowFrameAX: CGRect,
        record: TilingWindowRecord,
        snapshot: TilingUISnapshot,
        scratchpadEnabled: Bool,
        actions: Actions
    ) {
        let screens = NSScreen.screens
        let geometry = AXGeometry(screens: screens)
        let cocoaFrame = geometry.flip(windowFrameAX)
        targetWindowID = windowID

        // 1. Click-through dim wash strictly over the target window's bounds.
        let dim = dimPanel ?? makePanel(clickThrough: true)
        let dimView = RoundedRectangle(cornerRadius: Theme.Radius.roomCard, style: .continuous)
            .fill(Color.black.opacity(0.35))
            .motionScope()
        let dimHost = NSHostingView(rootView: dimView)
        dimHost.frame = NSRect(origin: .zero, size: cocoaFrame.size)
        dim.contentView = dimHost
        dim.setFrame(cocoaFrame, display: true)
        dim.orderFrontRegardless()
        dimPanel = dim

        // 2. Non-activating Liquid Glass card centered inside the visible window bounds.
        let card = cardPanel ?? makePanel(clickThrough: false)
        let cardView = TilingOverlayCardView(
            record: record,
            snapshot: snapshot,
            scratchpadEnabled: scratchpadEnabled,
            actions: actions
        ).motionScope()
        let cardHost = NSHostingView(rootView: cardView)
        let fitting = cardHost.fittingSize
        let size = CGSize(
            width: min(max(260, fitting.width), max(260, cocoaFrame.width - 24)),
            height: max(88, fitting.height))
        cardHost.frame = NSRect(origin: .zero, size: size)
        card.contentView = cardHost

        let screenFrame = screens.first(where: { $0.frame.intersects(cocoaFrame) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame ?? cocoaFrame
        var origin = CGPoint(
            x: (cocoaFrame.midX - size.width / 2).rounded(),
            y: (cocoaFrame.midY - size.height / 2).rounded())
        origin.x = max(screenFrame.minX + 12, min(origin.x, screenFrame.maxX - size.width - 12))
        origin.y = max(screenFrame.minY + 12, min(origin.y, screenFrame.maxY - size.height - 12))

        card.setFrame(NSRect(origin: origin, size: size), display: true)
        card.orderFrontRegardless()
        cardPanel = card
    }

    func hide() {
        targetWindowID = nil
        dimPanel?.orderOut(nil)
        dimPanel = nil
        cardPanel?.orderOut(nil)
        cardPanel = nil
    }

    private func makePanel(clickThrough: Bool) -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hasShadow = !clickThrough
        panel.ignoresMouseEvents = clickThrough
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        return panel
    }
}

private struct TilingOverlayCardView: View {
    let record: TilingWindowRecord
    let snapshot: TilingUISnapshot
    let scratchpadEnabled: Bool
    let actions: TilingOverlayController.Actions

    @State private var hoverHint: String?

    private var isFloating: Bool {
        if case .floating = record.residency { return true }
        return false
    }

    private var isPinned: Bool {
        if case .pinned = record.residency { return true }
        return false
    }

    private var isTiled: Bool {
        if case .tiled = record.residency { return true }
        return false
    }

    private var currentWorkspace: TilingWorkspaceID? {
        switch record.residency {
        case .tiled(let ws, _), .floating(let ws), .pinned(let ws): ws
        case .scratchpad(let shown): shown
        }
    }

    private var isWorkspaceFullscreen: Bool {
        guard let currentWorkspace else { return false }
        return snapshot.displays
            .flatMap(\.workspaces)
            .first(where: { $0.id == currentWorkspace })?.isFullscreenLayout ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                TilingAppIconView(bundleID: record.bundleID, size: 20)
                Text(record.appName)
                    .font(.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                if let hoverHint {
                    Text(hoverHint)
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            // Workspace chips grouped by display
            HStack(spacing: Theme.Spacing.md) {
                ForEach(Array(snapshot.displays.enumerated()), id: \.element.id) { index, display in
                    let chips = display.workspaces.filter {
                        $0.isActive || $0.isOccupied || $0.id == currentWorkspace
                    }
                    if !chips.isEmpty {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            if snapshot.displays.count > 1 {
                                Text(String(localized: "Display \(index + 1)"))
                                    .font(.caption2)
                                    .foregroundStyle(Theme.Colors.textTertiary)
                            }
                            HStack(spacing: Theme.Spacing.xs) {
                                ForEach(chips) { ws in
                                    overlayChip(
                                        label: ws.id.rawValue,
                                        isActive: ws.id == currentWorkspace,
                                        hint: String(localized: "Send to workspace \(ws.id.rawValue)")
                                    ) {
                                        actions.onSendToWorkspace(record.windowID, ws.id)
                                    }
                                }
                                if index == 0 {
                                    overlayChip(
                                        label: "+",
                                        isActive: false,
                                        hint: String(localized: "Send to next empty workspace")
                                    ) {
                                        actions.onSendToNextEmpty(record.windowID)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Mode & Swap controls
            HStack(spacing: Theme.Spacing.xs) {
                overlayIconButton(
                    symbol: "macwindow.on.rectangle",
                    isActive: isFloating,
                    hint: isFloating ? String(localized: "Tile window") : String(localized: "Float window")
                ) {
                    actions.onToggleFloat(record.windowID)
                }

                overlayIconButton(
                    symbol: isPinned ? "pin.fill" : "pin",
                    isActive: isPinned,
                    hint: isPinned ? String(localized: "Unpin window") : String(localized: "Pin to every workspace")
                ) {
                    actions.onTogglePin(record.windowID)
                }

                if isTiled {
                    overlayIconButton(
                        symbol: "rectangle.inset.filled",
                        isActive: isWorkspaceFullscreen,
                        hint: String(localized: "Toggle Fullscreen Layout")
                    ) {
                        actions.onToggleFullscreen(record.windowID)
                    }
                }

                if scratchpadEnabled {
                    overlayIconButton(
                        symbol: "tray.and.arrow.down",
                        isActive: false,
                        hint: String(localized: "Send to Scratchpad")
                    ) {
                        actions.onSendToScratchpad(record.windowID)
                    }
                }

                if isTiled {
                    Divider().frame(height: 16)
                    overlayIconButton(symbol: "arrow.left", isActive: false, hint: String(localized: "Swap left")) {
                        actions.onSwapDirection(record.windowID, .left)
                    }
                    overlayIconButton(symbol: "arrow.up", isActive: false, hint: String(localized: "Swap up")) {
                        actions.onSwapDirection(record.windowID, .up)
                    }
                    overlayIconButton(symbol: "arrow.down", isActive: false, hint: String(localized: "Swap down")) {
                        actions.onSwapDirection(record.windowID, .down)
                    }
                    overlayIconButton(symbol: "arrow.right", isActive: false, hint: String(localized: "Swap right")) {
                        actions.onSwapDirection(record.windowID, .right)
                    }
                }
            }
        }
        .padding(Theme.Spacing.xl)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous))
    }

    private func overlayChip(
        label: String, isActive: Bool, hint: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(verbatim: label)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .frame(minWidth: 24, minHeight: 24)
                .padding(.horizontal, Theme.Spacing.xs)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                        .fill(isActive ? Theme.Colors.primaryAction : Theme.Colors.controlSurface))
                .foregroundStyle(isActive ? Color.white : Theme.Colors.textPrimary)
        }
        .buttonStyle(.plain)
        .onHover { hovering in hoverHint = hovering ? hint : nil }
        .accessibilityLabel(hint)
    }

    private func overlayIconButton(
        symbol: String, isActive: Bool, hint: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                        .fill(isActive ? Theme.Colors.primaryAction : Theme.Colors.controlSurface))
                .foregroundStyle(isActive ? Color.white : Theme.Colors.textPrimary)
        }
        .buttonStyle(.plain)
        .onHover { hovering in hoverHint = hovering ? hint : nil }
        .accessibilityLabel(hint)
    }
}
