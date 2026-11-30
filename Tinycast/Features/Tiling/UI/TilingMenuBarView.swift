// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import SwiftUI

/// Independent menu bar workspace indicator for Automatic Tiling (Full, Compact, or Off).
struct TilingMenuBarLabel: View {
    @Environment(AppCore.self) private var core
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let coordinator = core.tilingCoordinator
        let snapshot = coordinator.snapshot
        let style = settings.tilingMenuBarStyle

        HStack(spacing: 4) {
            if let snapshot, !snapshot.displays.isEmpty {
                if style == .compact {
                    let focused = snapshot.displays.first { $0.display.uuid == snapshot.focusedDisplayUUID }
                        ?? snapshot.displays[0]
                    workspaceBadge(for: focused, paused: snapshot.isPaused)
                } else {
                    ForEach(snapshot.displays) { display in
                        workspaceBadge(for: display, paused: snapshot.isPaused)
                    }
                }
            } else {
                Image(systemName: coordinator.isPaused ? "rectangle.split.2x2" : "rectangle.split.2x2.fill")
                    .opacity(coordinator.isPaused ? 0.45 : 1.0)
            }
        }
        .accessibilityLabel(String(localized: "Tiling Workspaces"))
    }

    private func workspaceBadge(for display: TilingUISnapshot.DisplaySummary, paused: Bool) -> some View {
        let activeWS = display.workspaces.first { $0.id == display.activeWorkspace }
        let isFull = activeWS?.isFullscreenLayout == true
        let symbol: String
        if isFull {
            symbol = "rectangle.inset.filled"
        } else if settings.tilingPhysicalDisplayOrder && display.display.isPortrait {
            symbol = "rectangle.portrait.split.2x1"
        } else {
            symbol = "rectangle.split.2x1"
        }
        return HStack(spacing: 2) {
            Image(systemName: symbol)
            Text(display.activeWorkspace.rawValue)
                .monospacedDigit()
        }
        .opacity(paused ? 0.45 : 1.0)
        .accessibilityLabel(
            String(localized: "Workspace \(display.activeWorkspace.rawValue) on \(display.label)"))
    }
}

struct TilingMenuBarMenu: View {
    @Environment(AppCore.self) private var core
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let coordinator = core.tilingCoordinator
        if !Permissions.isAccessibilityTrusted() {
            Button("Grant Accessibility Permission…") {
                _ = Permissions.ensureAccessibility()
            }
            Divider()
        } else if let snapshot = coordinator.snapshot, !snapshot.isPaused {
            ForEach(snapshot.displays) { display in
                if snapshot.displays.count > 1 {
                    Text(display.label)
                        .font(.caption)
                }
                let shown = display.workspaces.filter { $0.isActive || $0.isOccupied }
                ForEach(shown) { ws in
                    let apps = uniqueAppNames(in: ws)
                    let label = apps.isEmpty
                        ? String(localized: "Workspace \(ws.id.rawValue)")
                        : String(localized: "Workspace \(ws.id.rawValue) — \(apps)")
                    Button {
                        coordinator.switchToWorkspace(ws.id, allowRepeatCycle: false)
                    } label: {
                        HStack {
                            if ws.isActive {
                                Image(systemName: "checkmark")
                            }
                            Text(label)
                        }
                    }
                }
                Divider()
            }
        }

        if coordinator.isPaused {
            Button("Resume Tiling") { coordinator.resume() }
        } else {
            Button("Pause Tiling") { coordinator.pause(manual: true) }
        }

        Button("Open Workspace Switcher") {
            coordinator.openWorkspaceSwitcher()
        }

        Toggle(
            "Workspace HUD",
            isOn: Binding(
                get: { settings.tilingHUDStyle != .off },
                set: { enabled in
                    settings.tilingHUDStyle = enabled ? .icons : .off
                }))

        Divider()

        Button("Restore All Parked Windows") {
            coordinator.restoreAllParkedWindows(showConfirmation: true)
        }

        Button("Tiling & Workspaces Settings…") {
            core.settingsCoordinator.showSettings(tab: .tiling)
        }
    }

    private func uniqueAppNames(in ws: TilingUISnapshot.WorkspaceSummary) -> String {
        var seen = Set<String>()
        var names: [String] = []
        for chip in ws.tiles + ws.floats where seen.insert(chip.appName).inserted {
            names.append(chip.appName)
        }
        return names.prefix(3).joined(separator: ", ")
    }
}
