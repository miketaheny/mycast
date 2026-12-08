---
name: upstream-review
description: >-
  Audits upstream abue-ammar/tinycast commits against this My Launcher fork,
  filters out upstream-only changes, recommends bug fixes and features without
  modifying files, asks which items to include, and builds a phased adoption
  plan. Use when the user asks to review upstream tinycast, check for upstream
  updates or fixes, or run the monthly upstream sync audit.
---

# Upstream Tinycast Review

Review new commits in `upstream` (`https://github.com/abue-ammar/tinycast.git`),
identify bug fixes and features worth porting into **My Launcher**, and build a
phased plan from the user's selections.

> **Read-only until approved:** Never edit repository files during the review
> step. Present recommendations, ask which items to include, and create a plan
> first.

## Steps

### 1. Check local state and fetch upstream

```sh
git status --short
git remote -v
git fetch upstream
```

- Confirm the `upstream` remote points to `abue-ammar/tinycast`.
- Note any uncommitted local work before recommending next steps so nothing
  in-flight is lost or confused with committed history.

### 2. Load fork invariants and the last reviewed SHA

Read all active decision documents in `docs/ai/decisions/`:

- Find the most recent `*-upstream-*.md` file to get the **last reviewed
  upstream commit SHA** and list of previously adopted PRs.
- Load current fork invariants so recommendations respect local choices:
  - **Identity:** `My Launcher`, bundle IDs `com.mycast.app` /
    `com.mycast.app.dev`, channel deeplink schemes (`mycast://` /
    `mycast-dev://`).
  - **AI & Siri/PCC:** `.appleIntelligence` on-device, `.appleAutomatic` and
    `.privateCloudCompute` consent/verification, Siri opt-in controls, and
    `ChatPresetStore` owned in `Service/`.
  - **Retired features:** Do not reintroduce Saved Clips, meeting recording, or
    the Chrome companion.
  - **Fork-only features:** Preserve `WindowPlacementMemory` and
    `Tinycast/Features/Tiling/` unless the user explicitly chooses otherwise.

### 3. Inspect upstream commits since the last review

```sh
LAST_SHA=<sha-from-latest-upstream-decision-doc>
git log --no-merges --format="=== %h | %ad | %s ===%n%b" --date=short "${LAST_SHA}..upstream/main"
```

If an earlier review skipped items between `git merge-base HEAD upstream/main`
and `$LAST_SHA`, spot-check whether any unported fixes are now relevant or
prerequisites for newer commits.

### 4. Filter and cross-check against the local tree

Exclude upstream-only items (list them briefly under **Explicitly Skipped** so
the user knows they were reviewed):

- Bundle ID moves or handoff migrations targeting `com.abueammar.tinycast`.
- Hosted upstream proxies (e.g., `tinycast.dev` currency rate endpoints).
- Upstream auto-updater, release signing, Homebrew cask, website, GitHub
  issue/vouch templates, and sponsorship/tip UI.

Cross-check candidate commits against local files (including any uncommitted
changes) so already-ported fixes and features are never re-recommended.

### 5. Present recommendations and ask what to include

Group recommendations clearly with PR numbers, commit SHAs, effort/risk, and
My Launcher adaptation notes:

1. **Bug Fixes & Stability** (low-risk, high-value)
2. **New Features** (low-to-medium effort)
3. **Larger / Architectural Features** (cross-cutting, signing/IPC/schema
   trade-offs)
4. **Explicitly Skipped** (with brief reasons)

Ask the user which items to include (using multi-select checklists when
available) before editing any files.

### 6. Build the phased plan and record the checkpoint after adoption

Once the user selects items:

1. Sequence phases by dependency order (bug fixes and runtime first,
   self-contained features next, cross-cutting UI/backup/sync/IPC changes last)
   so shared schemas (`SettingsFileSchema`, `SettingsBackup`, `SharedDomain`)
   are updated cleanly.
2. Call out prerequisites up front (uncommitted changes, CloudKit entitlements,
   URL schemes, localization, XcodeGen).
3. After implementation is complete, write a new decision document at
   `docs/ai/decisions/YYYY-MM-DD-upstream-adoption.md` recording the new
   reviewed `upstream/main` SHA so the next monthly run starts cleanly from it.
4. Run the full verification gate (using Xcode 27.3 `DEVELOPER_DIR` if
   `xcode-select` points to Command Line Tools):
   - `xcodegen generate` (whenever `project.yml` changed)
   - `./Scripts/run-tests.sh`
   - Debug `xcodebuild` with zero new warnings
   - `./Scripts/lint.sh`
   - `grep -rln 'import AppKit\|import SwiftUI\|import Cocoa' Tinycast/Features/*/Model/` returns nothing
   - `./Scripts/sync-strings.sh` with all 8 languages translated
