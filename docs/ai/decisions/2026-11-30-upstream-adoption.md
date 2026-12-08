# Upstream adoption (`ede02bf3` → `ea30b309`)

Status: Completed, November 30, 2026.

Adopted all user-selected upstream bug fixes and features from `abue-ammar/tinycast` through
`ea30b309` (`v0.17.0` + `#2005`), plus unported fixes from the `cc96c2dc..ede02bf3` window, while
preserving My Launcher's identity, retired capture features, Siri/Apple PCC routing, automatic
window placement memory, and `Tiling & Workspaces`.

## Baseline for future monthly reviews

Superseded by [2026-12-08-upstream-adoption.md](2026-12-08-upstream-adoption.md).


- **Reviewed upstream HEAD:** `ea30b309809b1337a7716c4239a28a119d831fc5` (`v0.17.0` + `#2005`).
- Future monthly runs of [.agents/skills/upstream-review/SKILL.md](../../../.agents/skills/upstream-review/SKILL.md)
  start from `ea30b309..upstream/main`.

## Adopted scope

- **Phase 1 — Bug fixes, Liquid Glass polish & extension runtime:**
  - `#1944` (unregister hotkeys of disabled features), `#1932` (macOS 27 Toggle Hidden Files),
    `#1922` (Calendar XPC reload guard), `#1950` (Quicklinks `ALTER TABLE` & deleted clipboard file
    OCR), `#1961` (Hyper chords Caps Lock), `#1947` (return 🎤 Dictation key to macOS).
  - `#1913`, `#1971`, `#1829`, `#1905` (Notes Writing Tools reopen fix, macOS 27.2 title-bar drag,
    dragged height persistence, caret out of hidden Markdown syntax, off-main word count).
  - `#1904`, `#1787`, `#1998`, `#1977`, `#1971` (sandboxed staged image capture, HTML/RTF clipboard
    copies, dialog default button focus, preferred-language translation weighting & missing language
    reporting, emoji arrow chords, Esc-cancelled Apple Shortcut silence, `SlotChordReveal`).
  - `#1828`, `#1818`, `#1806`, `#1882`, `#1788` (fullscreen Space menus, SwiftUI text area probe
    crash, Toggle System Appearance toast, quicklink hotkey re-press hide, exit-127 hint overlap).
  - `#1835`, `#1839`, `#1844`, `#1872` (Liquid Glass sharp corners, SwiftUI `⌘K` menu clip, compact
    bar glass shadow mask).
  - `#1765`, `#1767`, `#1822`, `#1841` (extension `os.networkInterfaces`, CryptoKit AES-GCM, spawn
    stdio FDs, Form `storeValue`, rebuilt `RaycastRuntime.generated.js`).
- **Phase 2 — Self-contained features:**
  - `#1908`, `#1928`, `#1933`, `#2005` (Calculator v2: regional grouping widths, constants, molar
    mass, text functions, bracketed phrases, `sats`, bare `c`/`f` & `º`, fast paths).
  - `#1939`, `#1988` (File Search folder-path matching, hidden files toggle, agent worktree ignores,
    pasted/partial path resolution).
  - `#1951`, `#1993` (keyboard-driven snippet argument prompt; save confirmation HUDs).
  - `#1781`, `#1976`, `#1985`, `#1987` (Move to Edge, portrait vertical thirds, *Switch to Previous
    Room*, *Tidy Current Room*, shared AppCore pill `HUDPresenter`).
  - `#1843` (bilingual dictionary layout & Thesaurus switcher).
  - `#1766`, `#1795` (AI *Expand thinking* toggle; OpenCode v2 MCP support).
  - `#1753` (built-in command deeplinks with input & ask-once consent).
  - `#1989` (AI plan usage menu bar gauge & alerts).
- **Phase 3 — Visual system & Backup v2:**
  - `#1938`, `#1975`, `#1971` (SF Symbols `IconTile` pack, System vs Colorful icon style, Settings
    list tiles).
  - `#1971`, `#1973` (Backup format v2 per-feature slices, strict `slice(for:)` import isolation,
    *Not Included* disclosure, Raycast 2.0 passphrase path).
- **Phase 4 — iCloud Sync & Clipboard iCloud Sync:**
  - `#1940`, `#1978` (`CKSyncEngine` private-database sync for settings/content and opt-in
    Clipboard Text & Images).
- **Phase 5 — Multi-process Settings & palette `⌘,` fix:**
  - `#1966`, `#1967`, `#1968`, `#1979` (`--role=settings` process, `SharedStateMirror`,
    `LaunchedExecutable` same-build guard, `ProcessDisplayName`, palette `⌘,` dismissal).
- **Phase 6 — Redesigned onboarding & styled DMG:**
  - `#1996`, `#1997` (interactive onboarding wizard with replayable Welcome Guide & optional
    Spotlight shortcut replacement; styled DMG layout scripts).

## Local adaptations

- **Identity & schemes:** Preserved `My Launcher` product name, `com.mycast.app` /
  `com.mycast.app.dev` bundle IDs, and channel URL schemes `mycast://` / `mycast-dev://`.
- **CloudKit entitlements:** Added `iCloud.$(TINYCAST_BUNDLE_IDENTIFIER)` and APS entitlements to
  `Tinycast/Tinycast-PCC.entitlements` (and `TinycastCloud.entitlements`), keeping
  `Tinycast/Tinycast.entitlements` self-signed friendly. Excluded My Launcher-local keys
  (`windowPlacementEnabled`, all `tiling*` keys, Siri grants, PCC verification) from iCloud Sync in
  `SyncSettingScope`.
- **Multi-process Settings:** Wired `TilingStore`, `WindowPlacementStore`, `SiriSettingsStore`,
  `AppSettings` (`windowPlacementEnabled`, all `tiling*` keys), and `AISettingsStore`
  (`privateCloudEnabled`) into `SharedStateMirror` / `reloadDefaultsStores()`.
- **Room & Tiling harmony:** Preserved `tilingCoordinator.beginExternalArrangement()` leases in
  `RoomCoordinator.enter(_:on:)`, classified all Tiling hotkeys and commands in
  `AppCore.allowsHotKeyAction`, `HotKeyAction+EntryID`, `DeepLinkConsentPolicy`, `CommandID.tint`,
  and `SettingsTab` (`.tiling`).
- **Skipped upstream-only items:** `com.abueammar.tinycast` bundle-ID migration (`#1910`, `#1912`,
  `#1931`), `tinycast.dev` currency rate proxy (`#1842`), upstream release updater/Homebrew cask
  (`#1803`, `#1808`, `#1817`, `#1836`, `#1918`), website, issue templates, and Support artwork
  (`c2690533`).
