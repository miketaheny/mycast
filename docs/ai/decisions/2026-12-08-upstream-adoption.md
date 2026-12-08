# Upstream adoption (`ea30b309` → `c892e0cc`)

Status: Completed, December 8, 2026.

Adopted every app change upstream `abue-ammar/tinycast` shipped through `c892e0cc` (`v0.19.1` plus
website commits), except the move to Swift Testing.

## Baseline for future monthly reviews

- **Reviewed upstream HEAD:** `c892e0cc` (`v0.19.1` + website polish).
- Future runs of [.agents/skills/upstream-review/SKILL.md](../../../.agents/skills/upstream-review/SKILL.md)
  start from `c892e0cc..upstream/main`.

## Adopted

- `#2039`, `#2042`: Quick Look (⌘Y and a ⌘K row) in File Search and Clipboard History, through the
  shared `PaletteQuickLookController` and `Platform/QuickLookPolicy`.
- `#2048`: one Escape clears the query and collapses an expanded compact bar.
- `#2038`: Accessibility is optional in onboarding; a modifier-tap shortcut still needs it.
- `#2037`: OpenCode's model catalog waits for its plugins through a private `opencode serve`.
- From `#2075`, the iCloud Sync feature doc, with My Launcher's local-only keys added.

## Local adaptations

- Upstream's Swift Testing suites became harness checks: `opencode-catalog-test` (new), and Quick
  Look cases in `file-search-test` and `clipboard-test`.
- Onboarding keeps the My Launcher wording.

## Skipped

- `#2030` (move the tests to Swift Testing): it deletes `Scripts/run-tests.sh` and the standalone
  harnesses `AGENTS.md` requires. Upstream fixes now arrive with Swift Testing tests, so each port
  rewrites its test as a harness. Revisit if that cost grows.
- Website, PR template and typo commits; `#2075`'s pinned-entries wording for Clear History.

## Local divergence recorded alongside

Notes now renames an unnamed note's file after its first line (see
[notes.md](../../features/notes.md#derived-titles)); upstream keeps `Untitled N.md` and shows the
first line only as a display title. Expect conflicts in `NotesStore` and `NoteTitle` when porting
upstream Notes changes.
