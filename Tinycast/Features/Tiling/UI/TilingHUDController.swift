// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import AppKit
import SwiftUI

/// Non-activating Liquid Glass Workspace HUD capsule shown per display on workspace switches and layout changes.
@MainActor
final class TilingHUDController {
    private var panels: [String: NSPanel] = [:]
    private var hideTask: Task<Void, Never>?

    func show(
        snapshot: TilingUISnapshot,
        style: TilingHUDStyle,
        position: TilingHUDPosition,
        physicalDisplayOrder: Bool,
        onSelectWorkspace: @escaping (TilingWorkspaceID) -> Void
    ) {
        guard style != .off else {
            hide()
            return
        }
        hideTask?.cancel()
        let screens = NSScreen.screens
        let geometry = AXGeometry(screens: screens)
        var activeUUIDs = Set<String>()

        for displaySummary in snapshot.displays {
            let visibleWorkspaces = displaySummary.workspaces.filter { $0.isActive || $0.isOccupied }
            guard !visibleWorkspaces.isEmpty else { continue }
            guard let screen = screens.first(where: { AXScreens.uuid(of: $0) == displaySummary.display.uuid })
            else { continue }
            activeUUIDs.insert(displaySummary.display.uuid)

            let view = TilingHUDCapsuleView(
                summary: displaySummary,
                workspaces: visibleWorkspaces,
                style: style,
                physicalDisplayOrder: physicalDisplayOrder,
                onSelectWorkspace: onSelectWorkspace
            ).motionScope()

            let panel = panels[displaySummary.display.uuid] ?? makePanel()
            let host = NSHostingView(rootView: view)
            let fitting = host.fittingSize
            let size = CGSize(
                width: min(max(120, fitting.width), screen.visibleFrame.width - 48),
                height: max(48, fitting.height))
            host.frame = NSRect(origin: .zero, size: size)
            panel.contentView = host

            let visible = screen.visibleFrame
            let x = (visible.midX - size.width / 2).rounded()
            let y: CGFloat = position == .bottom
                ? visible.minY + 18
                : visible.maxY - size.height - 18
            _ = geometry
            panel.setFrame(NSRect(origin: CGPoint(x: x, y: y), size: size), display: true)
            panel.orderFrontRegardless()
            panels[displaySummary.display.uuid] = panel
        }

        for uuid in Array(panels.keys) where !activeUUIDs.contains(uuid) {
            panels.removeValue(forKey: uuid)?.orderOut(nil)
        }

        hideTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(1400)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.hide()
        }
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        for panel in panels.values { panel.orderOut(nil) }
        panels.removeAll()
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
        panel.ignoresMouseEvents = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        return panel
    }
}

private struct TilingHUDCapsuleView: View {
    let summary: TilingUISnapshot.DisplaySummary
    let workspaces: [TilingUISnapshot.WorkspaceSummary]
    let style: TilingHUDStyle
    let physicalDisplayOrder: Bool
    let onSelectWorkspace: (TilingWorkspaceID) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            ForEach(workspaces) { workspace in
                Button {
                    onSelectWorkspace(workspace.id)
                } label: {
                    pill(for: workspace)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Workspace \(workspace.id.rawValue)")
            }
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .background(GlassEffectView())
        .clipShape(Capsule())
    }

    @ViewBuilder
    private func pill(for workspace: TilingUISnapshot.WorkspaceSummary) -> some View {
        if style == .layouts {
            VStack(spacing: Theme.Spacing.xxs) {
                TilingMiniLayoutView(
                    workspace: workspace,
                    isPortrait: physicalDisplayOrder && summary.display.isPortrait,
                    size: physicalDisplayOrder && summary.display.isPortrait
                        ? CGSize(width: 34, height: 48)
                        : CGSize(width: 52, height: 34))
                Text(workspace.id.rawValue)
                    .font(.caption2.weight(workspace.isActive ? .semibold : .regular))
                    .foregroundStyle(workspace.isActive ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
            }
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, Theme.Spacing.xs)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                    .fill(workspace.isActive ? Theme.Colors.selection : Color.clear))
        } else {
            HStack(spacing: Theme.Spacing.xs) {
                Text(workspace.id.rawValue)
                    .font(.subheadline.weight(workspace.isActive ? .semibold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(workspace.isActive ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                if workspace.isFullscreenLayout {
                    Image(systemName: "rectangle.inset.filled")
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                let uniqueApps = uniqueBundles(in: workspace).prefix(4)
                ForEach(Array(uniqueApps), id: \.self) { bundleID in
                    TilingAppIconView(bundleID: bundleID, size: 16)
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.xs)
            .background(
                Capsule()
                    .fill(workspace.isActive ? Theme.Colors.selection : Color.clear))
        }
    }

    private func uniqueBundles(in workspace: TilingUISnapshot.WorkspaceSummary) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for chip in workspace.tiles + workspace.floats where seen.insert(chip.bundleID).inserted {
            result.append(chip.bundleID)
        }
        return result
    }
}

/// Miniature proportional tile layout renderer shared by the HUD, Visual Switcher, and Settings preview.
struct TilingMiniLayoutView: View {
    let workspace: TilingUISnapshot.WorkspaceSummary
    let isPortrait: Bool
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous)
                .fill(Theme.Colors.cardFill)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous)
                        .strokeBorder(
                            workspace.isActive ? Theme.Colors.border : Theme.Colors.cardStroke,
                            lineWidth: workspace.isActive ? 1.5 : 1))
            if workspace.isFullscreenLayout, !workspace.tiles.isEmpty {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Theme.Colors.controlSurface)
                    .padding(3)
                    .overlay {
                        if let lead = workspace.tiles.first(where: \.isFocused) ?? workspace.tiles.first {
                            TilingAppIconView(bundleID: lead.bundleID, size: min(size.width, size.height) * 0.45)
                        }
                    }
            } else {
                let inset: CGFloat = 3
                let innerW = max(1, size.width - inset * 2)
                let innerH = max(1, size.height - inset * 2)
                ForEach(workspace.tiles) { tile in
                    let rect = tile.normalizedRect
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(tile.isFocused ? Theme.Colors.selection : Theme.Colors.controlSurface)
                        .frame(
                            width: max(4, rect.width * innerW - 2),
                            height: max(4, rect.height * innerH - 2))
                        .overlay {
                            if rect.width * innerW >= 14 && rect.height * innerH >= 14 {
                                TilingAppIconView(bundleID: tile.bundleID, size: 10)
                            }
                        }
                        .offset(
                            x: inset + rect.minX * innerW + 1,
                            y: inset + rect.minY * innerH + 1)
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// Resolves an application's icon cleanly from its bundle identifier.
struct TilingAppIconView: View {
    let bundleID: String
    let size: CGFloat

    var body: some View {
        Group {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "macwindow")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: max(2, size * 0.2), style: .continuous))
    }
}
