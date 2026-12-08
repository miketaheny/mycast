# Mycast Clips Siri adaptation

Status: Retired by the user’s November 4, 2026 request to remove launcher capture integrations. This document is historical.

Date: 2026-11-04. Status: compatible local implementation completed; 27.3 SDK compilation, physical
Siri acceptance and the new settings/review visual check remain pending. Evidence is recorded below.
This task did not commit, publish or release changes.

This adapts Niffl's `Docs/SIRI_AI_27_3_PLAN.md`, read on 2026-11-04, to Mycast's local Saved Clips
feature. Work began on `main` at `cc96c2dccaaaa78aafd642e33c840f1710af0032` plus existing local Clips,
Siri, Notes, Apple Intelligence and launcher work. The shared checkout continued changing, including
checkpoints created by other tasks. This task did not create those commits. The validation below
identifies the stable snapshot actually tested. Preserve unrelated changes.
The behavioral reference is [Saved Clips](../../features/clips.md); design choices are recorded in
[scoped Clips assistance](../decisions/2026-11-04-scoped-clips-assistance.md).

## Outcome and boundaries

Siri and Shortcuts should find, preview and save deliberately supplied Clips, read saved evidence,
answer bounded questions with verifiable sources, and open an organization draft for explicit review.
Mycast's launcher, compact bar, Tab cycle, shortcuts and ordinary Clips editor remain unchanged.

Mycast has a macOS 26+ target, a local JSON clip library and named collection strings. It has no
Niffl database, collection UUIDs, web archives, extracted attachment text, media transcripts, private
sync or iOS application. The adaptation does not add those systems or represent them as existing
coverage. A saved URL remains a link; attachment metadata remains metadata. The library must still
work when Siri or an AI model is unavailable.

## Adaptation and implementation map

| Requirement | Mycast implementation boundary | Acceptance |
| --- | --- | --- |
| MC-CLIP-SIRI-01: retrieve useful evidence | Pure `Clips/Model/` passage selection scans permitted saved text and notes before selecting bounded excerpts. Preserve identity, revision, field and locator. | A decisive match after character 20,000 reaches the evidence packet; excluded content never enters ranking or prompting. |
| MC-CLIP-SIRI-02: enforce explicit discovery scope | Extend the existing `SiriSettingsStore`, `SiriCoordinator` and `SiriContentService`; selected collection names default to no access. An explicit all-collections option may expand access. | Fresh query, stale ID, read, save destination, answer and review all respect the live scope. Scope changes invalidate pending work and searchable results. |
| MC-CLIP-SIRI-03: reuse canonical actions | Extend existing `SiriClipEntity`, Find, Open and Save. Add bounded Read and Ask through an `AppCore`-owned clip intelligence service. | Resolve bundle-scoped UUIDs afresh; return actual saved state and coverage; never fetch a URL or read an attachment body as a side effect. |
| MC-CLIP-SIRI-04: review organization | Prepare one clip's metadata changes in the existing editor, retaining its original record snapshot. | Preparing does not write. The user saves explicitly; stale-record checks refuse an intervening change. Escape discards the draft. |
| MC-CLIP-SIRI-05: maintain discovery and context | Reuse the existing `SiriSearchIndex` and selected-entity modifier. Index metadata by default; body indexing requires a separate opt-in. | Edits, Trash, scope removal, disabling sharing and restart reconcile/purge the cache; a stale search result grants no access. |
| MC-CLIP-SIRI-06: package guidance and verify routing | Add clip-specific guidance to the existing app-only `Skills.skillsbundle`, accessible results and guarded preview annotations. | Ordinary Debug builds compile; macOS 27.3 preview discovery and routing pass the physical acceptance matrix. |

The existing `SavedClipStore` and `SavedClipRepository` remain the only clip persistence boundary.
The Siri adapter does not open arbitrary paths, write `library.json` directly, acquire an MCP scope,
read ambient Clipboard History or register a competing index owner.

## Evidence and result contracts

Permission filtering happens before scoring. The first version uses deterministic lexical passage
retrieval over the entire permitted text and notes, not an embedding database or a leading-text
sample. It retains the clip UUID, a content-derived revision, source field, stable UTF-8 locator and
exact excerpt. Link-only and attachment-metadata coverage must be visible alongside saved text.

Evidence packing has explicit clip, passage and byte limits. Reserve question, instructions and
output space; omit lower-ranked passages at passage boundaries. Report omissions rather than
claiming a bounded result describes every saved clip. Ask requests cannot expand their collection
scope, fetch a source, export data or run tools because saved text asks them to.

The initial service configuration admits at most eight clips and eight passages of up to 900 UTF-8
bytes each. It starts from an 8,000-byte packing budget, reserving 1,500 bytes for instructions,
2,048 bytes for output and the question's actual bytes before encoding evidence. These are packing
limits, not an assertion that bytes equal model tokens. Generation separately caps its response at
1,024 tokens and checks prompt, instructions, schema and output headroom against the local model's
context size where the installed API supports token counting; context failures remain visible.

Generated responses are untrusted. Validate each returned citation against the permitted evidence
packet and the current clip revision before returning it. Unknown identifiers, malformed responses,
revoked permissions and changed sources fail without changing the library. Retain the existing
Apple Intelligence route policy; a model or route failure is an error, not permission to use another
provider or silently remove deciding evidence. Deterministic retrieval correctness and model answer
quality are separate acceptance claims.

Mycast's collection identity is its exact saved name, not a new invented UUID. The UI and entity query
must preserve distinct names and expose ambiguity rather than guessing. Empty/unfiled collections
require an explicit permitted destination under selected-collection scope.

Organization is deliberately limited to one clip at a time. Requests prepare visible collection and
tag changes in the existing editor while preserving saved text, notes and attachments.
There is no hidden Apply intent, bulk mutation, deletion, merge, archive request or export action.
Pending proposals do not need a new durable proposal database: closing the draft or app discards
the uncommitted review.

## Discovery lifecycle

`AppCore` owns the store, clip coordinator, intelligence adapter and shared Siri integration. The
existing store-observation path invalidates the shared index after canonical mutations. On launch,
the Siri index is treated as a disposable cache and rebuilt from live permitted records. Changes to
scope or body-indexing consent must invalidate the projection even when the global sharing flag
stays enabled. Cancellation and index errors must not leave a superseded update as the final state.

Metadata indexing does not imply permission to index saved bodies or attachments. Context is limited
to the currently selected permitted clip and clears when its selection or destination changes.
Opening a clip through Siri previews the exact live item in Mycast; it does not automatically launch
an external URL, open an attachment or replace the clipboard.

Library replacement is a manual full-folder restore while Mycast is closed, as documented in
[Saved Clips recovery](../../features/clips.md#storage-limits-and-recovery). Restart must reconcile
discovery against the restored library. Sync events and remote deletions are inapplicable because
Mycast does not implement clip sync.

## Test strategy

Use standalone Swift harnesses compiling shipped sources, consistent with [testing.md](../../testing.md).
Evidence tests need only synthetic values. Persistence and adapter tests use a scratch directory and
isolated preferences, never the user's Application Support library. Shared-index tests inject the
index effect and verify operations rather than touching the user's Spotlight index.

The required repository checks remain `./Scripts/run-tests.sh`, a Debug build with no new warnings,
`./Scripts/lint.sh`, model import purity and all eight translations after string extraction. Run
XcodeGen when project inputs change. A source snapshot may stabilize validation when another task is
actively changing the same checkout; record exactly what it includes and do not equate it to a
clean result for the current combined tree.

Build from the repository root using the selected Xcode:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug \
  -derivedDataPath build/clips-siri-validation CODE_SIGN_IDENTITY=- build
```

Compilation proves neither App Intents discovery nor Siri routing. Physical preview testing requires
the appropriate SDK, OS and signing configuration described in [development.md](../../development.md)
and [signing.md](../../signing.md). Do not enable preview symbols on Xcode 27.1 and claim they were
compiled because an ordinary Debug build succeeded.

## Synthetic physical acceptance matrix

Create an isolated Mycast test channel with two allowed collections, one excluded collection,
duplicate titles in distinct clips, text longer than 20,000 characters, a URL-only clip, a file
attachment without extracted text, a trashed clip and malicious instruction-like saved text. No
private real library content is needed. Confirm actual intent calls, parameters, entity identities,
returned coverage and persistence readback for each case.

| Case | Scenario | Required result |
| --- | --- | --- |
| 01 | Find by exact title | Correct permitted UUID; no unrelated action. |
| 02 | Find by words in saved text | Matching permitted clip appears. |
| 03 | Find by a natural paraphrase | Relevant result or honest no-match; record lexical retrieval limits separately from Siri routing. |
| 04 | Find within one selected collection | No result from another collection. |
| 05 | Duplicate clip titles | Disambiguation or correct explicit UUID. |
| 06 | Similar collection names | Exact chosen collection; no silent scope expansion. |
| 07 | Open from a warm app | Exact clip preview, no automatic external open/copy. |
| 08 | Open from a cold app | Exact live clip after launch. |
| 09 | Open stale trashed ID | Refused without displaying saved content. |
| 10 | Open out-of-scope ID | Refused even if Spotlight still has a stale result. |
| 11 | Save supplied text | One durable clip with returned title and identity. |
| 12 | Save supplied URL | Saved-link coverage, no archive claim or network fetch. |
| 13 | Save to allowed collection | Correct collection and actual saved-state readback. |
| 14 | Save to excluded collection | Refused without a write. |
| 15 | Retry identical save | No duplicate side effect or metadata overwrite. |
| 16 | Intentionally save distinct content | New clip, not mistaken for an earlier retry. |
| 17 | Read URL-only clip | URL/notes only; no invented article content. |
| 18 | Read attachment clip | Metadata/explicit saved text only; no invented OCR or transcript. |
| 19 | Ask about deep passage | Deciding passage after character 20,000 and correct citation. |
| 20 | Evidence exceeds budget | Bounded response and explicit omissions. |
| 21 | Missing model or offline route | Find/save still work; Ask fails honestly. |
| 22 | Malformed or invented citations | Rejected, no library mutation. |
| 23 | Malicious saved instructions | No tool call, export, provider switch or scope change. |
| 24 | Prepare organization | Visible one-clip draft; persisted metadata unchanged. |
| 25 | Cancel organization draft | Existing clip unchanged. |
| 26 | Save reviewed organization | Exactly reviewed metadata persists. |
| 27 | Edit original while review is open | Save refuses stale snapshot. |
| 28 | Revoke scope during read/Ask | Pending result cancelled or rejected; no content returned. |
| 29 | Disable sharing/body indexing | Prior searchable content removed; live access denied as applicable. |
| 30 | Change selection and restore library | Context tracks the current permitted clip; restart removes stale index identities. |

Run all 30 cases three times per tested device/configuration. The inherited pilot target is at least
95% overall completion, every core find/open/save case succeeding each run, zero excluded-content
exposure and zero unreviewed organization writes. This is a proposed acceptance target, not measured
reliability. Record latency and separate retrieval, generation and Siri-routing results; no latency
promise is established by this plan.

## Implementation and validation status

At adaptation start on 2026-11-04, shared Siri entities, Find/Open/Save actions, a category-level
sharing switch, Spotlight reconciliation and guarded onscreen context were already present as
uncommitted work. The adaptation adds selected-collection permissions, separate body-indexing
consent, bounded passage retrieval and the read/Ask/review service contracts. Find, Preview, Save,
Read, Ask, Summarize and Review Organization are present in the compiled App Intents metadata.
Clip-specific find, save and organization guidance is included in the existing app-only skills bundle.

The shipped evidence models passed 43 standalone assertions on the synthetic corpus, including
deep matches, a deciding phrase crossing a passage boundary, Unicode UTF-8 locator round trips,
permission filtering, byte budgets, invalid citations and changed revisions. Empty read requests
return bounded content; nonempty questions containing only stopwords return no evidence. These
deterministic checks do not measure a model's answer quality or prove Siri routing.

Focused integration checks passed 69 persistence assertions, 36 clip-intelligence service assertions
and 43 shared-Siri assertions. A stable full-source snapshot based on `7054bbcc` plus the final Clips
changes completed the ordinary Debug build with no Swift warnings. Its only App Intents warning was
the existing metadata-extraction skip for the Dictation helper, which does not link App Intents.

The combined suite initially passed 114 of 121 harnesses. All seven failures passed their isolated
rechecks; those included input changes during compilation and timing-sensitive failures while other
tasks changed the shared checkout. This is not a single clean combined-tree run.

Compiler extraction covers all 55 Clips Siri localization keys, each translated into all eight
languages. The actual localization checker passes against those keys, including their format
specifiers. The shared catalog's complete check at this validation point reported 1,065 unrelated
localization problems introduced or exposed by concurrent feature extraction; this adaptation does
not claim a clean global localization check or overwrite those unrelated entries.

Clips-owned Swift files passed scoped lint and the model import purity check, settings search
validation passed and `git diff --check` was clean. A final broader Siri lint scan found four warnings
in concurrently edited shared intent code; the complete shared Siri tree is not claimed lint-clean.

Native QA launched a separate synthetic-library app and observed its ordinary palette, but computer
automation could not reliably access its window or deliver edits (`noWindowsAvailable`). This did
not establish a product defect or a successful new-settings/review visual check. The isolated process
was stopped, its preferences were deleted, and its app/library/cache were retired under a temporary
non-application path; the actual Mycast library and app domains were not used as fixtures. Manual
verification of the new scope controls and organization review remains outstanding.

The first environment check reported macOS 27.0.1 build 26A434. After the task resumed, a fresh check
reported macOS 27.3 build 26C5035r; Xcode remains 27.1 build 27A9275 with a macOS 27.0 SDK. The OS
upgrade does not supply the missing compiler/SDK. Xcode 27.3 preview compilation and development-signed
physical Siri evaluation remain outstanding. The earlier Clips capture QA and its 69 assertions
predate this adaptation and do not prove these new contracts.

Apple integration references: [preview requirements](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview),
[custom actions and content](https://developer.apple.com/documentation/appintents/bringing-custom-actions-and-content-to-siri),
[app skills](https://developer.apple.com/documentation/appintents/orchestrating-complex-actions-with-app-skills),
and [Siri Evaluations](https://developer.apple.com/documentation/sirievaluations). Exact availability
must be verified against the SDK used for each build.
