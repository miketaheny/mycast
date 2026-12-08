// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import SwiftUI

/// Guided setup & initial arrangement sheet inspired by Spaceman's Setup Tour.
struct TilingSetupSheet: View {
    let onDismiss: () -> Void

    @Environment(AppCore.self) private var core
    @Environment(AppSettings.self) private var settings
    @State private var accessibilityTrusted = Permissions.isAccessibilityTrusted()
    @State private var conflicts: [TilingWindowSnapshot.EnvironmentConflict] = []
    @State private var placements: [TilingEngineState.SuggestedPlacement] = []

    var body: some View {
        VStack(spacing: 0) {
            SettingsEditorHeader(
                title: "Arrange Open Windows & Start Tiling",
                subtitle: "Review suggested workspace groups and check for conflicting window managers before starting.")

            Form {
                Section("System Checks") {
                    LabeledContent {
                        if accessibilityTrusted {
                            Label("Granted", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Button("Grant Access…") {
                                _ = Permissions.ensureAccessibility()
                                accessibilityTrusted = Permissions.isAccessibilityTrusted()
                            }
                        }
                    } label: {
                        Text("Accessibility permission")
                        Text("Required to read and tile windows across workspaces.")
                    }

                    ForEach(conflicts) { conflict in
                        LabeledContent {
                            Button(conflictActionTitle(conflict.kind)) {
                                TilingWindowSnapshot.resolveConflict(conflict.kind)
                                refreshEnvironment()
                            }
                        } label: {
                            Label(conflict.title, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(conflict.detail)
                        }
                    }
                }

                Section("Suggested Workspace Arrangement") {
                    if placements.isEmpty {
                        Text("No open standard windows found right now.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach($placements) { $item in
                            HStack(spacing: Theme.Spacing.md) {
                                TilingAppIconView(bundleID: item.bundleID, size: 20)
                                Text(item.appName)
                                    .lineLimit(1)
                                Spacer()
                                Picker(
                                    "Workspace for \(item.appName)",
                                    selection: Binding(
                                        get: { item.floats ? "float" : (item.workspace?.rawValue ?? "1") },
                                        set: { choice in
                                            if choice == "float" {
                                                item.floats = true
                                                item.workspace = nil
                                            } else {
                                                item.floats = false
                                                item.workspace = TilingWorkspaceID(rawValue: choice)
                                            }
                                        })
                                ) {
                                    Text("Float").tag("float")
                                    ForEach(TilingWorkspaceID.numbered) { ws in
                                        Text("Workspace \(ws.rawValue)").tag(ws.rawValue)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 140)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Start Without Rearranging") {
                    settings.tilingEnabled = true
                    core.tilingCoordinator.resume()
                    onDismiss()
                }
                Spacer()
                Button("Cancel", role: .cancel, action: onDismiss)
                    .keyboardShortcut(.escape, modifiers: [])
                Button("Arrange & Start") {
                    core.tilingCoordinator.applySuggestedArrangement(placements)
                    onDismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!accessibilityTrusted)
                .keyboardShortcut(.return, modifiers: [.command])
            }
            .padding(Theme.Spacing.xl)
        }
        .frame(width: 560, height: 500)
        .onAppear(perform: refreshEnvironment)
    }

    private func refreshEnvironment() {
        accessibilityTrusted = Permissions.isAccessibilityTrusted()
        conflicts = TilingWindowSnapshot.detectConflicts()
        let live = TilingWindowSnapshot.captureWindows().map(\.live)
        placements = TilingEngineState.suggestedArrangement(for: live)
    }

    private func conflictActionTitle(_ kind: TilingWindowSnapshot.EnvironmentConflict.Kind) -> String {
        switch kind {
        case .stageManager, .macOSEdgeTiling: String(localized: "Turn Off")
        case .competingManager: String(localized: "Quit")
        }
    }
}
