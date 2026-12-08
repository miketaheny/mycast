// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import SwiftUI

/// Dedicated Settings › Tiling & Workspaces pane integrating all Spaceman features cleanly into My Launcher.
struct TilingSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppCore.self) private var core
    @Environment(TilingStore.self) private var store

    @State private var ruleEdit: TilingRuleEditRequest?
    @State private var setupPresented = false
    @State private var diagnosticsPresented = false
    @State private var customEdgesExpanded = false

    private var hasCustomEdgeGaps: Bool {
        settings.tilingTopGap >= 0 || settings.tilingBottomGap >= 0
            || settings.tilingLeftGap >= 0 || settings.tilingRightGap >= 0
    }

    var body: some View {
        @Bindable var settings = settings
        return Form {
            FeatureSwitchSection(
                anchor: .tilingTiling,
                enableTitle: "Enable automatic tiling & workspaces",
                enableSubtitle: "Tiles windows into virtual workspaces per display. Needs Accessibility. Pauses Remember window positions while active.",
                isEnabled: $settings.tilingEnabled,
                showsInLauncher: $settings.tilingShowInLauncher,
                showsIcon: true,
                showsHeader: false)

            statusSection

            Group {
                layoutSection
                surfacesSection
                interactionsSection
                TilingWorkspacesSection()
                TilingRulesSection(onEdit: { ruleEdit = TilingRuleEditRequest(rule: $0) })
                shortcutsSection
                FeatureCommandsSection(owner: .tiling, anchor: .tilingCommands)
                diagnosticsSection
            }
            .settingsEnabled(settings.tilingEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.tiling)
        .settingsEditorPanel(item: $ruleEdit) { request in
            TilingRuleEditorPanel(request: request, onDismiss: { ruleEdit = nil })
        }
        .settingsEditorPanel(isPresented: $setupPresented) {
            TilingSetupSheet(onDismiss: { setupPresented = false })
        }
        .settingsEditorPanel(isPresented: $diagnosticsPresented) {
            TilingDiagnosticsSheet(onDismiss: { diagnosticsPresented = false })
        }
        .onAppear {
            customEdgesExpanded = hasCustomEdgeGaps
        }
    }

    private var statusSection: some View {
        Section {
            LabeledContent {
                HStack(spacing: Theme.Spacing.sm) {
                    if settings.tilingEnabled {
                        Button(core.tilingCoordinator.isPaused ? "Resume Tiling" : "Pause Tiling") {
                            core.tilingCoordinator.togglePause()
                        }
                    }
                    Button("Arrange Open Windows…") {
                        setupPresented = true
                    }
                }
            } label: {
                SettingsRowTitle(.tilingTiling, "Status")
                if !settings.tilingEnabled {
                    Text("Off — manual Window Management snaps, Layouts, and Rooms work as usual.")
                } else if core.tilingCoordinator.isPaused {
                    Text(core.tilingCoordinator.pauseReason ?? String(localized: "Paused"))
                } else {
                    Text("Active — automatic tiling is managing open windows.")
                }
            }
        }
    }

    private var layoutSection: some View {
        @Bindable var settings = settings
        return Section {
            TilingLayoutPreviewView(
                mode: settings.tilingLayoutMode,
                spacing: core.tilingCoordinator.currentSpacing,
                showSingleWindowCap: false)
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))

            Picker(selection: $settings.tilingLayoutMode) {
                ForEach(TilingLayoutMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                SettingsRowTitle(.tilingLayout, "New window layout")
                Text(settings.tilingLayoutMode.detail)
            }

            LabeledContent {
                HStack(spacing: Theme.Spacing.sm) {
                    Text("\(settings.tilingInnerGap) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Stepper("Inner gap", value: $settings.tilingInnerGap, in: TilingSpacing.innerRange, step: 2)
                        .labelsHidden()
                }
            } label: {
                SettingsRowTitle(.tilingLayout, "Inner gap")
                Text("Space between neighboring tiled windows.")
            }

            LabeledContent {
                HStack(spacing: Theme.Spacing.sm) {
                    Text("\(settings.tilingOuterGap) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Stepper("Screen edge padding", value: $settings.tilingOuterGap, in: TilingSpacing.outerRange, step: 2)
                        .labelsHidden()
                }
            } label: {
                SettingsRowTitle(.tilingLayout, "Screen edge padding")
                Text("Outer padding around the tiled area on each display.")
            }

            DisclosureGroup("Customize edges separately", isExpanded: $customEdgesExpanded) {
                edgeGapRow("Top edge", value: $settings.tilingTopGap, fallback: settings.tilingOuterGap)
                edgeGapRow("Bottom edge", value: $settings.tilingBottomGap, fallback: settings.tilingOuterGap)
                edgeGapRow("Left edge", value: $settings.tilingLeftGap, fallback: settings.tilingOuterGap)
                edgeGapRow("Right edge", value: $settings.tilingRightGap, fallback: settings.tilingOuterGap)
            }

            Picker(selection: $settings.tilingSingleWindowMaxWidth) {
                Text("Off (Fill display)").tag(0)
                Text("1280 pt").tag(1280)
                Text("1440 pt").tag(1440)
                Text("1680 pt").tag(1680)
                Text("1920 pt").tag(1920)
                Text("2200 pt").tag(2200)
            } label: {
                SettingsRowTitle(.tilingLayout, "Single-window max width")
                Text("Centers a lone window or Fullscreen Layout at this width on wide displays.")
            }

            Picker(selection: $settings.tilingSingleWindowMaxHeight) {
                Text("Off (Full height)").tag(0)
                Text("900 pt").tag(900)
                Text("1050 pt").tag(1050)
                Text("1200 pt").tag(1200)
            } label: {
                SettingsRowTitle(.tilingLayout, "Single-window max height")
                Text("Also centers a lone window vertically when the display is taller.")
            }
        } header: {
            SettingsSectionHeader(.tilingLayout)
        }
    }

    private var surfacesSection: some View {
        @Bindable var settings = settings
        return Section {
            Picker(selection: $settings.tilingHUDStyle) {
                ForEach(TilingHUDStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            } label: {
                SettingsRowTitle(.tilingSurfaces, "Workspace HUD")
                Text("Non-activating Liquid Glass capsule shown on workspace switches and layout toggles.")
            }

            if settings.tilingHUDStyle != .off {
                Picker(selection: $settings.tilingHUDPosition) {
                    ForEach(TilingHUDPosition.allCases) { pos in
                        Text(pos.title).tag(pos)
                    }
                } label: {
                    SettingsRowTitle(.tilingSurfaces, "HUD position")
                }
            }

            Picker(selection: $settings.tilingMenuBarStyle) {
                ForEach(TilingMenuBarStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            } label: {
                SettingsRowTitle(.tilingSurfaces, "Menu bar indicator")
                Text("Shows active workspace glyphs in an independent menu bar item.")
            }

            Toggle(isOn: $settings.tilingPhysicalDisplayOrder) {
                SettingsRowTitle(.tilingSurfaces, "Physical display order")
                Text("Orders menu bar and HUD displays left to right, draws portrait glyphs tall, and labels same-named displays.")
            }

            Toggle(isOn: $settings.tilingWindowOverlayEnabled) {
                SettingsRowTitle(.tilingSurfaces, "Window overlay card")
                Text("Hold \(settings.tilingBaseModifier.symbols)⇧ to dim the pointed window and show quick workspace, float, pin, and swap buttons.")
            }

            Toggle(isOn: $settings.tilingCommandTabEnabled) {
                SettingsRowTitle(.tilingSurfaces, "Use visual workspace switcher for ⌘Tab")
                Text("Quick ⌘Tab jumps to the previous window on any workspace; holding ⌘ opens the desk switcher. Restores macOS ⌘Tab when paused or quit.")
            }
        } header: {
            SettingsSectionHeader(.tilingSurfaces)
        }
    }

    private var interactionsSection: some View {
        @Bindable var settings = settings
        return Section {
            Toggle(isOn: $settings.tilingPauseOnBuiltinDisplay) {
                SettingsRowTitle(.tilingInteractions, "Pause on built-in display")
                Text("Automatically pauses tiling on a laptop screen alone and resumes when an external display connects.")
            }

            Picker(selection: $settings.tilingTrackpadSwipe) {
                ForEach(TilingTrackpadSwipe.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                SettingsRowTitle(.tilingInteractions, "Trackpad workspace swipe")
                Text("Horizontal swipe steps through occupied workspaces on the display under the pointer.")
            }

            Picker(selection: $settings.tilingMouseFollowsFocus) {
                ForEach(TilingMouseFollowsFocus.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                SettingsRowTitle(.tilingInteractions, "Mouse follows focus")
                Text("Warps the pointer to the newly focused window on explicit keyboard actions.")
            }

            Toggle(isOn: $settings.tilingFocusFollowsMouse) {
                SettingsRowTitle(.tilingInteractions, "Focus follows mouse")
                Text("Focuses a visible tile when the pointer rests over it for 150 ms without clicking.")
            }

            Toggle(isOn: $settings.tilingRecentFocus) {
                SettingsRowTitle(.tilingInteractions, "Recent directional focus")
                Text("Picks the most recently focused bordering tile so moving left then right returns where you were.")
            }

            Toggle(isOn: $settings.tilingOptionClickKeepVisible) {
                SettingsRowTitle(.tilingInteractions, "Keep app visible on Option-click")
                Text("Prevents macOS from hiding the current app when Option-clicking another window.")
            }

            Toggle(isOn: $settings.tilingFloatFollowsDisplay) {
                SettingsRowTitle(.tilingInteractions, "Dragged floats follow their display")
                Text("Dragging a floating window to another display moves it to that display's active workspace.")
            }

            Toggle(isOn: $settings.tilingPortraitEdgeRows) {
                SettingsRowTitle(.tilingInteractions, "Portrait top & bottom edge drop rows")
                Text("Adds half-height top and bottom edge docking zones on portrait displays.")
            }

            Toggle(isOn: $settings.tilingEmptyWorkspaceFocus) {
                SettingsRowTitle(.tilingInteractions, "Focus empty workspaces on other displays")
                Text("Targets an empty workspace chosen on another display for subsequent workspace commands.")
            }

            Toggle(isOn: $settings.tilingScratchpadEnabled) {
                SettingsRowTitle(.tilingInteractions, "Enable Scratchpad")
                Text("Keep selected windows hidden off-screen and summon them centered on any workspace.")
            }
        } header: {
            SettingsSectionHeader(.tilingInteractions)
        }
    }

    private var shortcutsSection: some View {
        @Bindable var settings = settings
        return Section {
            Picker(selection: $settings.tilingBaseModifier) {
                ForEach(TilingBaseModifier.allCases) { mod in
                    Text(mod.title).tag(mod)
                }
            } label: {
                SettingsRowTitle(.tilingShortcuts, "Shortcut base modifier")
                Text(
                    settings.tilingBaseModifier.worksDuringSecureInput
                        ? String(localized: "Stays active during macOS Secure Input.")
                        : String(localized: "Plain Option pauses during Secure Input (password fields)."))
            }

            LabeledContent {
                HStack(spacing: Theme.Spacing.sm) {
                    Button("Apply Tiling Shortcuts") {
                        core.tilingCoordinator.applyShortcutPreset(base: settings.tilingBaseModifier)
                    }
                    Button("Clear") {
                        core.tilingCoordinator.clearTilingShortcuts()
                    }
                }
            } label: {
                SettingsRowTitle(.tilingShortcuts, "Tiling shortcut preset")
                Text("Binds workspaces 1–10, H/J/K/L focus & move, split axis, resize, float, fullscreen, and scratchpad without overwriting existing My Launcher shortcuts.")
            }
        } header: {
            SettingsSectionHeader(.tilingShortcuts)
        }
    }

    private var diagnosticsSection: some View {
        Section {
            LabeledContent {
                HStack(spacing: Theme.Spacing.sm) {
                    Button("Open Diagnostics…") {
                        diagnosticsPresented = true
                    }
                    Button("Restore Parked Windows") {
                        core.tilingCoordinator.restoreAllParkedWindows(showConfirmation: true)
                    }
                }
            } label: {
                SettingsRowTitle(.tilingDiagnostics, "Activity & recovery")
                Text("Inspect live tiling state, Secure Input, and restore any off-screen parked windows.")
            }
        } header: {
            SettingsSectionHeader(.tilingDiagnostics)
        }
    }

    private func edgeGapRow(
        _ title: LocalizedStringResource, value: Binding<Int>, fallback: Int
    ) -> some View {
        let isOverridden = value.wrappedValue >= 0
        return LabeledContent {
            HStack(spacing: Theme.Spacing.sm) {
                Text("\(isOverridden ? value.wrappedValue : fallback) pt")
                    .monospacedDigit()
                    .foregroundStyle(isOverridden ? .primary : .secondary)
                Stepper(
                    title.resolved(),
                    value: Binding(
                        get: { isOverridden ? value.wrappedValue : fallback },
                        set: { value.wrappedValue = $0 }),
                    in: TilingSpacing.outerRange,
                    step: 2
                )
                .labelsHidden()
                if isOverridden {
                    Button("Reset") { value.wrappedValue = -1 }
                        .buttonStyle(.borderless)
                }
            }
        } label: {
            Text(title)
        }
    }
}
