# Siri and App Intents

## Invariants

- Siri is off by default and Notes sharing requires separate local consent.
- Every entity resolves live against its permitted source; stale IDs never grant access.
- User content is untrusted data and generation requests have no tools or web search.
- Writes require current permission and source/destination checks after suspension.
- Shell execution, extension execution, deletion, uninstall and power actions are not exposed.

## Supported operations

Notes can be found, opened, created and summarized into a new Markdown note. The configured AI
provider is shown and source/consent/destination checks guard generated output. The launcher can
find/open applications, run configured quicklinks with explicit arguments, position windows,
apply saved layouts and run Apple Shortcuts. Normal feature permissions and prompts still apply.

Settings → General → Siri has the master switch and Notes-sharing control. These grants stay on
this Mac and cannot be imported through settings backup. The dedicated Spotlight cache is purged
and rebuilt on startup from permitted Notes; disabling Notes sharing removes those entries.
Notes are selected through their live entities; automatic onscreen capture context is not exposed. Other libraries are not exposed.

Saved Clips and meeting-recording actions, entity types, skills, index content and controls were
removed at the user's request. The previous capture plans are historical. Original recording/audio
and clip library files remain preserved outside active feature use; see the
[removal decision](../ai/decisions/2026-11-04-remove-capture-features.md).

The app supports macOS 26. The custom-tool preview uses Xcode/macOS 27.3 and a development-signed
build with `MYCAST_SIRI_PREVIEW=SIRI_AI_PREVIEW`; ordinary Developer ID builds retain compatible
Shortcuts actions. See [signing](../signing.md). Compiled metadata and synthetic harnesses do not
establish physical Siri routing or generation quality.
