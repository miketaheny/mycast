# Saved Clips

Saved Clips keeps text, links, images and files deliberately saved in Mycast. It uses the existing
palette and native editor, with its own library separate from automatic Clipboard History.

## Invariants

- **Capture is explicit.** New Clip starts an empty draft. Save Clipboard as Clip reads the current
  clipboard once into a draft; opening Search Clips never reads or watches the clipboard.
- **Saved clips are authored data.** Clipboard retention, clearing history and cache cleanup must
  never remove them. Trash is recoverable and retains attachments.
- **A saved link is a link.** Only a complete HTTP(S) URL without credentials becomes an openable web
  link. Saving it does not fetch the page, archive an article or extract media.
- **Originals stay intact.** Saving an attachment copies its content into the library. The source file
  is not moved. Failed writes must not replace the existing library or clear the draft.
- **The launcher remains the launcher.** Clips is a command-driven sub-screen, outside the existing
  Tab cycle. The compact bar, default shortcuts, palette geometry and visual tokens stay unchanged.
- **One owner and one effect boundary.** `AppCore` owns `SavedClipStore` and `SavedClipCoordinator`.
  `Clips/Model/` contains Foundation-only values and search rules; filesystem and clipboard effects
  stay outside it.
- **Siri access is explicit and scoped.** Sharing clips does not automatically share every collection.
  Live collection permission and Trash state are checked before returning content; saved text never
  grants permission to run an action or expand scope.
- **Evidence describes saved content.** A URL is not an article archive, and a file is not an OCR result
  or transcript. Model citations must resolve to retrieved, still-permitted clip revisions.

## Capture and editing

The launcher exposes **New Clip**, **Save Clipboard as Clip** and **Search Clips**. They use the normal
command visibility, favorites and shortcut controls in Settings → Commands.

New Clip accepts text or a web address. Save Clipboard as Clip captures one text value, link, image or
file from the clipboard. Protected clipboard types are rejected, and multiple copied files must be
saved individually. The editor also offers a file chooser for attaching a single file.

A draft can carry a title, comma-separated tags, one collection name, notes and a favorite flag.
Leaving the title empty derives one from the attachment filename, URL host or first nonempty text
line. Tags are trimmed, leading/trailing `#` marks removed, and case/diacritic duplicates collapsed.
The content stays literal: it is not interpreted as a snippet template or executable command.

Save with **⌘↵**. Return remains available for line breaks in text areas, Tab moves between fields,
and Escape returns through the existing palette navigation. A failed save displays its error in the
editor so the draft can be corrected.

## Finding and using clips

Search Clips uses the usual list and detail preview. Search matches every space-separated query term
against the title, saved text or URL, notes, tags, collection and attachment filename. Matching ignores
case and diacritics. It searches saved content only; attachment bodies are not OCRed or indexed.

The header's filter menu (**⌘P**) offers All Clips, Favorites, Trash and named collections. Normal
results exclude Trash. Favorites come first, then clips sort newest-created first, with identity as a
deterministic final tie-breaker.

Opening a web link or attachment uses the system handler. Opening a text clip copies its text. The
actions menu also offers explicit copying, editing, favoriting and moving a clip to Trash. Trashed
clips can be restored; no permanent-delete command or automatic Trash expiry is supplied.

| Shortcut | Action |
| --- | --- |
| ↵ | Open the selected clip; restore it when browsing Trash |
| ⌘↵ | Copy the selected clip |
| ⌘E | Edit an active clip |
| ⌘. | Toggle its favorite flag |
| ⌃X | Move an active clip to Trash |
| ⌘N | Start a new clip |
| ⌘P | Open the library filter menu |

Duplicate captures are refused without changing the existing clip's metadata. Text identity uses
trimmed content. Link identity normalizes scheme/host case, default ports, an empty root path and the
fragment; query parameters remain part of identity. Attachment identity uses its content hash.
Trash participates in duplicate detection: restore the existing clip instead of capturing another
copy. Failed duplicate capture never replaces its title, notes, tags or collection.

## Siri, Shortcuts and Spotlight

Settings → General → Siri controls Mycast's shared Siri integration. Enable Siri and Shortcuts,
enable sharing saved clips, then select the collections to expose. The collection selection starts
empty. **Share all clip collections** is a separate explicit choice; **Unfiled Clips** represents the
empty collection name. Collection permissions use the exact stored names, even though ordinary
palette search is case- and diacritic-insensitive.

Spotlight indexes metadata for permitted clips by default. **Index saved clip text and notes in
Spotlight** separately enables a body projection capped at 16,000 characters per clip. Siri's bounded
passage retrieval can still find saved text beyond that Spotlight excerpt. These local permissions
are excluded from settings imports and backups. Turning off access removes the affected searchable
projection; opening a stale result still requires a fresh permitted clip. Attachments and Clipboard History are not indexed by
this feature. Selecting collections here authorizes Siri to read their saved text when explicitly
requested; the body-indexing switch controls Spotlight's stored body projection.

The integration reuses Mycast's existing Find Clips, Preview Saved Clip and Save Text or Link actions.
Find returns up to 20 entities; its compact result snippet previews at most five.
Preview opens the exact clip in Mycast without automatically opening its URL or attachment or copying
its contents. Save accepts supplied text or a URL and an optional permitted collection. It does not
read the clipboard, fetch a web page or capture a browser tab automatically. Duplicate saves return
an existing permitted active clip without replacing its metadata; a conflicting trashed or excluded
duplicate cannot be exposed through that response.

Read Clip returns bounded saved text/notes and coverage. Ask Clips retrieves matching passages across
permitted text and notes before packing an evidence budget; it does not take only the start of each
clip. Answers include validated source excerpts and disclose omitted material. Retrieval is lexical,
so a paraphrase with no shared terms can miss a relevant clip. A model or route failure is reported;
it does not affect deterministic search or saving. Links and attachment-only clips carry coverage
labels that prevent their metadata being mistaken for extracted article or file contents.

Organization requests prepare one clip's collection and tags in the normal editor. The message in
the editor identifies this as a review. Nothing persists until the user chooses Save; Escape leaves
the existing clip unchanged. The draft retains the original record snapshot, so an intervening edit
is refused instead of overwritten. Scope revocation also prevents the pending review from saving.
There is no bulk Apply, delete, merge, export or extraction action.

The source-level integration and its validation status are tracked in the
[Clips Siri adaptation](../ai/plans/2026-11-04-clips-siri.md). The 27.3 custom-tool preview requires a
compatible SDK, OS and development signing; an ordinary Debug build does not establish physical Siri
discovery or routing acceptance. The current implementation passed its focused service/model checks
and stable Debug build; manual visual acceptance of the new scope settings and review flow is still
pending after the isolated QA window could not be controlled reliably.

## Storage, limits and recovery

`AppCore` supplies `AppPaths.applicationSupport()/Clips` as the store root. For the Mycast Debug
channel this is `~/Library/Application Support/com.mycast.app.dev/Clips/`; Release uses
`com.mycast.app`. The native feature reads its library on first use. Explicitly enabled Siri discovery
also reads the library to reconcile its permitted searchable projection.

| Path | Content |
| --- | --- |
| `library.json` | Format version 1 and the saved-clip records, including Trash |
| `Attachments/<UUID>.<extension>` | Private copies of explicitly saved file/image content |

Each record holds an ID, title, text, tags, notes, one collection name, favorite flag, creation/update
dates, an optional Trash date and optional attachment metadata. Attachments record the original
filename, safe stored filename, kind, size and SHA-256. Stored paths are relative names; path traversal
and symlink escape are refused.

Filesystem work runs off the main actor through `SavedClipRepository`. The observable store serializes
mutations, and published records change only after the atomic metadata write succeeds. An editor
saves against its original record snapshot; a changed record is rejected rather than overwritten.
External changes to metadata similarly require a reload before writing. A corrupt or unsupported
library is reported and preserved, never replaced with an empty library. Missing metadata alongside
existing attachments is also treated as a failure.

Files are copied in bounded chunks, with a 100 MiB attachment cap. Clipboard images have a 40 MiB
capture cap. Text and notes each allow 1 MiB of UTF-8; title and collection allow 4,096 bytes each.
There may be at most 100 tags of 256 bytes each, and the complete metadata file is capped at 32 MiB.
Oversized content fails visibly without replacing the existing library. Failed or canceled saves
remove newly staged attachments. Previously saved attachments are retained, including after replacing
an attachment, and no retention job removes them.

The existing [`.tinycast` backup](backup.md) does **not** include this library. For a manual backup,
quit Mycast and copy the complete Clips directory, keeping `library.json` and `Attachments` together.
To recover, preserve the current directory first, restore a complete copy while Mycast is closed,
then reopen Search Clips and verify representative text, files and Trash. This full-directory recovery
procedure is source-derived; a live restore has not been exercised by this change's documentation work.
Saved content is local, unencrypted application data protected by the user's filesystem account;
it is not a secret vault.

## Layout

| Source | Responsibility |
| --- | --- |
| `Model/SavedClip.swift` | Clip values, URL classification, duplicate identity, tags and search ordering |
| `Model/SavedClipAttachment.swift`, `SavedClipFilter.swift`, `SavedClipError.swift` | Attachment metadata, filter cases and failures |
| `Service/SavedClipRepository.swift` | Bounded file I/O, attachment copies, validation and atomic writes |
| `Service/SavedClipStore.swift` | Observable records, serialized mutations and load/error state |
| `Service/SavedClipAttachmentInput.swift` | Explicit selected-file or clipboard-data input |
| `Model/ClipEvidence*.swift` | Scoped lexical passages, source revisions, coverage, byte budgets and citation validation |
| `Service/SavedClipIntelligenceService.swift` | Live Siri scope, read/Ask, save status and organization review boundary |
| `UI/SavedClipCoordinator.swift` | Capture, save/open/copy actions and palette navigation |
| `UI/` screens, views and editor session | Existing palette list/preview/editor presentation |

## Scope and verification

This is a native Mycast library inspired by Niffl's capture workflow. It does not read or modify a
Niffl library and introduces no Niffl package, MCP connection, cloud synchronization, web archiving,
OCR or transcription. The later Siri adaptation adds scoped assistance and one-clip organization
review through Mycast's existing integration.

The implementation decision is recorded in
[local saved clips](../ai/decisions/2026-11-04-local-saved-clips.md), with the later
[scoped assistance decision](../ai/decisions/2026-11-04-scoped-clips-assistance.md). The capture
regression checklist lives in [testing.md](../testing.md#saved-clips); new Siri contracts and their
separate acceptance status live in the [adapted plan](../ai/plans/2026-11-04-clips-siri.md).

Validation on 2026-11-04 used HEAD `cc96c2d` plus the Saved Clips changes and the existing Mycast
branding in an isolated source snapshot, because unrelated work was changing the shared checkout:

- The Debug build passed with no new compiler warnings; all 69 Saved Clips assertions passed.
- Scoped SwiftLint, the full lint script and all eight translations passed. Compiler extraction was
  merged back for the 52 Clips strings without changing other features' catalog entries.
- Native Light-appearance QA verified text capture, title/tags/notes/collection/favorite editing,
  notes search, Favorites filtering, Trash and restore, image attachment/preview, automatic link
  titles, and the existing keyboard/navigation paths. QA used a separate application identifier.
- The shared-checkout suite was disrupted by concurrent source and runner edits. The interrupted
  MCP/OAuth and Apple Intelligence harnesses passed from the stable snapshot. The form-rendering
  harness reproduced a baseline Light-appearance failure; pinning that test's intended Dark fixture
  passed without changing product appearance. The existing clipboard OCR harness also passed on its
  isolated retry. All four failures from that run passed
  their rechecks; a fully clean combined-checkout suite has not been established while other work is
  changing its sources.
