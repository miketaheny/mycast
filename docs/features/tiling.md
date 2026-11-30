# Tiling & Workspaces

**Tiling & Workspaces** adds automatic tiling window management and instant virtual workspaces
inside macOS, without requiring SIP removal or fighting native macOS Spaces. Windows live in
numbered workspaces (`1`–`10`) and optional named workspaces (`A`–`Z`) assigned to displays, tile
automatically in **Dwindle** (BSP) or **Columns** layouts, and switch instantaneously by parking
inactive windows just off-screen behind a crash-safe parking ledger.

Inspired by and adapted from [Spaceman](https://github.com/anomalyco/spaceman) by Kit Langton under
its MIT licence; [NOTICE.md](../../NOTICE.md) lists the adapted modules.

## Invariants

- **Off by default and never silently enabled by backup import.** `tilingEnabled` and
  `tilingCommandTabEnabled` ship `false` and are explicitly excluded from settings backup import
  (`SettingsBackupCoverage.deliberatelyExcluded`) because automatic window movement and `⌘Tab`
  interception are machine-local capabilities.
- **A window's way back is on disk before it parks.** `TilingParkingLedger.record` writes
  synchronously with POSIX mode `0600` before `TilingWindowApplier.parkWindows` moves any window to
  a parking corner. Every parked window returns on quit (`prepareForTermination`), when tiling is
  disabled, and on startup after a crash (`recoverParkedWindowsIfNeeded`).
- **Reveal before hide, and respect native macOS windows.** Switching workspaces reveals incoming
  windows before parking outgoing ones so the screen never flashes empty; native fullscreen windows,
  sheets, dialogs, and built-in floating apps (`TilingDefaultFloatingBundles`) are never forced into
  the tile tree.
- **Harmonious with existing Window Management features:**
  - While tiling is actively running, `TilingCoordinator` holds an arrangement lease on
    `WindowPlacementCoordinator` so Automatic Window Placement does not fight tiled frames.
  - While a Named Window Layout or a Room runs, `WindowLayoutCoordinator` / `RoomCoordinator` holds
    an external-arrangement lease (`beginExternalArrangement`) so tiling does not override them.
  - Running a manual Window Management snap or custom window size on a tiled window auto-floats that
    window in place so the remaining tiles cleanly re-flow around it.
- **No `MainActor.assumeIsolated`.** `TilingEventMonitor`'s event tap for Option-click keep-visible
  and optional `⌘Tab` switching runs on a dedicated `Thread` with `Synchronization.Mutex`-backed
  state, mirroring `CommandEscapeTap`, and hops to `@MainActor` asynchronously.
- **Privacy in logs and snapshots.** `TilingJournal` and `TilingUISnapshot` never record raw window
  titles; `tiling-parking-ledger.json` and `tiling-window-memory.json` are stored in Application
  Support with mode `0600` (owner-only).
- **`Model/` stays Foundation + CoreGraphics + Carbon.** Every pure module under
  `Tinycast/Features/Tiling/Model/` compiles directly in `Tests/tiling-test.swift` without AppKit
  or SwiftUI.

## Layout

| File | Role |
| --- | --- |
| `Model/TilingWorkspaceID.swift` | Numbered `1`–`10` + opt-in named `A`–`Z` IDs, default display selectors, custom order |
| `Model/TilingSettings.swift` | Layout mode, HUD, Menu Bar, Mouse Follows Focus, Trackpad Swipe, Base Modifier, Spacing |
| `Model/TilingRule.swift` | First-match-wins per-app/title rules (`float`, `pin`, `tile`, `route`, `ignore`) + default float list |
| `Model/TilingLayoutTree.swift` | **Pure.** Dwindle BSP & Columns trees, proportional weights, split origins, min-size fallback, Fullscreen Layout, drag classification |
| `Model/TilingNavigation.swift` | **Pure.** Spatial directional focus, cross-display focus, recent-focus tie-breaking, workspace cycle |
| `Model/TilingParking.swift` | **Pure.** Multi-display parking corner solver, edge detection, disconnected-display clamping, `0600` parking ledger |
| `Model/TilingWindowMemory.swift` | **Pure.** Relaunch recall (`tiling-window-memory.json`), 6-tier matching cascade, 4 recall gates |
| `Model/TilingJournal.swift` | **Pure.** Title-free arrangement journal and 24-hour diagnostics summary |
| `Model/TilingWorkspaceModel.swift` | **Pure.** `TilingEngineState`: native-tab slot replacement, workspace switching, repeat cycle, back-and-forth, scratchpad, smart initial arrangement |
| `Model/TilingCommand.swift` | **Pure.** Shortcut preset planner with non-US plain-Option character protection and conflict skipping |
| `Model/TilingStore.swift` | `@MainActor @Observable` `UserDefaults` store for rules, display assignments, named workspaces and order |
| `Service/TilingWindowSnapshot.swift` | AX + CGWindowList capture, display topology (`CGDisplayIsBuiltin`), conflict detection & fixes |
| `Service/TilingWindowApplier.swift` | Frontmost-first AX frame writes, `AXEnhancedUserInterface` suppression, back-to-front parking, focus & cursor warp, native tab breakout |
| `Service/TilingEventMonitor.swift` | Workspace/display/AX observers, drag/resize tracking, focus-follows-mouse dwell, 3/4-finger swipe, overlay modifier hold, `⌘Tab` & Option-click tap |
| `Service/TilingSettingsFile.swift` | `settings.json` mirror bindings for tiling rules, workspace assignments and workspace order |
| `UI/TilingCoordinator.swift` | Single `@MainActor @Observable` owner on `AppCore` |
| `UI/TilingHUDController.swift` | Non-activating Liquid Glass Workspace HUD (Icons & Layouts mini-preview modes) |
| `UI/TilingOverlayController.swift` | Dim wash + floating Liquid Glass Window Overlay card on `modifier+Shift` hold |
| `UI/TilingSwitcherController.swift` | Visual Workspace & Window Switcher (optional `⌘Tab` replacement or command palette trigger) |
| `UI/TilingMenuBarView.swift` | Independent `MenuBarExtra` workspace indicator and menu |
| `UI/WorkspacesScreen.swift` | `PaletteMode.workspaces` Command Palette screen |
| `Settings/TilingSettingsView.swift` | Settings › Tiling & Workspaces pane + `TilingLayoutPreviewView`, `TilingWorkspacesSection`, `TilingRulesSection`, `TilingSetupSheet`, `TilingDiagnosticsSheet` |

## Surfaces & Controls

- **Settings › Tiling & Workspaces**: Master switch, Pause/Resume, Auto-Pause on Built-In Display,
  conflict diagnostics (Stage Manager, macOS edge tiling, competing tilers), live interactive layout
  preview, Dwindle/Columns mode, gap & padding sliders with single-window max width/height, HUD &
  Menu Bar styles, Window Overlay & Visual Switcher (`⌘Tab`) toggles, Focus Follows Mouse, Mouse
  Follows Focus, Trackpad Swipe, Scratchpad, Base Modifier + one-click Shortcut Preset installer,
  Workspaces & Display Assignments, Window Rules, and Diagnostics & Recovery sheet.
- **Workspaces Command Palette screen** (`PaletteMode.workspaces`): Fuzzy search workspaces and open
  apps, `↵` switch, `⌘↵` move focused window, `⌘K` actions (including Send Active Tab to Workspace).
- **Workspace HUD**: Non-activating Liquid Glass capsule per display showing either app icons or
  proportional mini-layouts, clickable to switch workspaces.
- **Window Overlay**: Holding `baseModifier + Shift` over a window shows a Liquid Glass action card
  with workspace chips grouped by display, `+` next empty workspace, Float, Pin, Fullscreen Layout,
  Scratchpad, and directional swap controls.
- **Visual Workspace & Window Switcher**: Shows MRU apps and visual desk cards with proportional tile
  previews, floating/scratchpad indicators, full keyboard navigation, and drag-to-move/float.
- **Menu Bar Indicator**: Optional independent `MenuBarExtra` scene (`Full`, `Compact`, or `Off`)
  reflecting active workspace, portrait/fullscreen/paused glyphs, and quick workspace switching.

## Verification

`Tests/tiling-test.swift` runs in `./Scripts/run-tests.sh` and compiles the shipped `Model/` files
directly, verifying workspace IDs & display defaults, Dwindle/Columns layout math, split-origin
collapse, minimum-size stacking, drag-drop classification, spatial & cross-display navigation,
parking corner avoidance & ledger corruption recovery, relaunch memory matching & recall gates,
rule evaluation, native-tab replacement reconciliation, scratchpad & fullscreen hold flows, and
shortcut preset conflict/non-US Option protection.
