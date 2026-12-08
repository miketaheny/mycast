# Mycast recorded-notes Siri AI 27.3 plan

Status: Retired by the user’s November 4, 2026 request to remove launcher capture integrations. This document is historical.

Date: 2026-11-04. Status: adapted development plan; existing implementation is partial and
source-inspected. This update changes documentation only. Preview discovery, live recording,
real-model quality and physical Siri acceptance are not established by this plan.

Source: `/Users/taheny/Vault/pensiv/docs/SIRI_AI_27_3_PLAN.md`, read on 2026-11-04, SHA-256
`5dcbce037b6668ad3328113f394af21138154ad3e43243c3e73c141e42ee18de`.
Mycast baseline at final source review: `main`, `d0131a705766cb1308bb5c7a168fde9fab89c9b9`, plus
ongoing local changes. Concurrent integration advanced HEAD during this adaptation; the source
observations below were rechecked. Recheck the checkout before implementation and preserve existing
work. Pensiv's separate implementation authorization does not transfer to this plan.

The existing [recorded-notes decision](../decisions/recorded-notes.md) and
[Notes feature contract](../../features/notes.md#recorded-notes) remain authoritative.
This document owns the recorded-notes Siri backlog and its acceptance criteria. Shared Siri changes
must also preserve the [Clips Siri plan](2026-11-04-clips-siri.md).

## Outcome and Mycast experience

Bring Pensiv's discovery, recording and reviewable-summary workflow into Mycast through its existing
Notes, dictation and AI services. Mycast's current UI and UX remain the source of truth.

Prioritize these requests:

1. “Find the Mycast recording where we discussed delaying the launch.”
2. “Summarize this recording and show me the action items.”
3. “Start a Mycast recording called Project review.”

Open the exact result in the existing floating Notes window, using its recording-library toggle,
transcript/AI-notes detail, audio controls and Markdown editor. Keep the menu-bar recording indicator,
keyboard behavior, Theme tokens, native dialogs and HUDs. Siri snippets provide concise status and an
Open action; they do not introduce a second meeting dashboard or a competing editor. Any template
choice or draft review belongs within this existing experience. Localize new text in all eight
translations and retain Light, Dark, minimum-width and VoiceOver acceptance.

Siri is another entry point into Mycast. Dictation continues to transcribe into the focused field;
recorded notes continue to retain audio and use the shared local transcription model. The ordinary
app remains usable with Siri disabled or unavailable. This plan does not add Pensiv's Tauri bridge,
iOS targets, account, library sync, screen/system-audio capture or external messaging/reminder writes.
Pause/resume is deferred until Mycast has a supported capture state machine and UI for it.

## Current implementation and gaps

These observations describe the inspected working tree, not a released or validated build.

| Existing source | Present behavior | Work still needed |
| --- | --- | --- |
| [NoteRecordingCoordinator](../../../Tinycast/Features/Notes/UI/NoteRecordingCoordinator.swift), [recording repository](../../../Tinycast/Features/Notes/Service/NoteRecordingRepository.swift) | UUID recording bundles, saved audio/transcript, playback, AI notes, separate Markdown export; UI rows load metadata and selected detail | Named capture; source-aware review/job contracts; acceptance of Siri startup, cancellation and shutdown ownership |
| [SiriCoordinator](../../../Tinycast/Features/Siri/Service/SiriCoordinator.swift), [SiriContentService](../../../Tinycast/Features/Siri/Service/SiriContentService.swift) | AppCore-owned actions, live category gates, cancellation and committed-write acknowledgments | Bounded content reads, shared generation behavior and explicit durable operation results |
| [SiriEntities](../../../Tinycast/Features/Siri/Service/SiriEntities.swift), [find/open intents](../../../Tinycast/Features/Siri/Service/SiriFindIntents.swift) | Note and recording entities; query and exact-open paths | Match excerpts, date/availability fields, bounded result sets, rename/replacement tests and useful disambiguation |
| [SiriContentIntents](../../../Tinycast/Features/Siri/Service/SiriContentIntents.swift) | Create Note, start/stop recording, read transcript and generate recap; mutating intents require authentication | Start has no title parameter. Mutating results are dialogs/snippets without typed entity returns. No saved-summary read, template, draft or generation-job entity/status action |
| [SiriContentService](../../../Tinycast/Features/Siri/Service/SiriContentService.swift) | Recap uses the configured AI default, awaits generation and creates a separate Markdown note after source/default/consent/destination checks | No durable draft/job lifecycle; live provider quality remains unverified |
| [NoteRecording](../../../Tinycast/Features/Notes/Model/NoteRecording.swift), [NoteGenerationService](../../../Tinycast/Features/Notes/Service/NoteGenerationService.swift) | Completed summary, source transcript, optional personal-note snapshot and model label; bounded generation without tools/web | No explicit adoption history or persistent job. Siri recap currently omits the UI's optional personal-note input |
| [SiriSearchIndex](../../../Tinycast/Features/Siri/Service/SiriSearchIndex.swift), [settings](../../../Tinycast/Features/Siri/Settings/SiriSettingsStore.swift) | Opt-in Notes/recordings categories, content indexing, purge/rebuild paths; coordinator retains metadata and content digests | Separate local discovery from Spotlight body consent; reads still materialize whole libraries during reconciliation |
| [SiriContextModifier](../../../Tinycast/Features/Siri/UI/SiriContextModifier.swift), [recap skill](../../../Tinycast/Features/Siri/Resources/Skills.skillsbundle/Skills/create-meeting-recap/SKILL.md) | Selected-view context and recap guidance exist; tool annotations are conditionally compiled | Prove visible-window lifecycle, compiled preview metadata, skill discovery and actual conversations |

Pensiv's native meeting/template/draft/job implementation is a reference for desired behavior. Its
historical “no searchable entities” finding and its Mac packaging spike do not describe Mycast today.
Mycast is already a native AppKit/SwiftUI application with App Intents sources in its main target.

## Platform and discovery gate

Verified for this adaptation: macOS **27.3 (26C5035r)** and separately installed
`/Applications/Xcode-27.3.app` **Xcode 27.3 (27C5020n)** with the **macOS 27.3 SDK**.
The development-signed preview compiles `@AppIntent(.tool)`, extracts 23 tool intents and compiles
five app skills. The original `/Applications/Xcode.app` remains Xcode 27.1 for base-build checks.
Installed discovery and physical Siri acceptance remain separate from this compilation evidence.

Keep the macOS 26 deployment floor and ordinary Debug build. With a matching preview SDK, validate
the existing `SIRI_AI_PREVIEW` source gate through `MYCAST_SIRI_PREVIEW` in the `AppleDevelopment`
configuration. Runtime availability checks cannot make an older compiler understand new macros.
Use [project.yml](../../../project.yml) and XcodeGen for build changes. Verify extracted metadata,
installed Mycast identity, closed-app invocation, dependency registration and exact Notes navigation;
a successful unsigned build or copied skill folder is not discovery evidence.

Record OS, Xcode/SDK, source revision, dirty snapshot, bundle identifier, signing configuration,
Apple Intelligence readiness and Siri language/region for each acceptance run. Use an explicit
`DEVELOPER_DIR`; retain the existing [development](../../development.md#mycast-local-fork) and
[signing](../../signing.md#mycast-apple-development-signing) procedures. Development-profile device
testing and internal TestFlight are Apple's preview routes; external TestFlight and App Store
distribution do not expose this preview. Siri integration itself needs no new entitlement; PCC is a
separate capability with its own provisioning and consent requirements.
[Apple preview requirements](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview).

## Service, identity and result contracts

Extend `SiriContentService` and the existing Notes services. Do not create a second intent service,
recording owner, provider stack or index. `AppCore` remains the sole long-lived owner, views consume
coordinators, and `Model/` values remain free of AppKit/SwiftUI and `Sendable`. Inject filesystem, clock and
index effects for harnesses. Keep short state changes synchronous on the main actor; leave blocking
reads and model work off it with explicit cancellation and teardown ownership.

| Entity/result | Mycast identity and contract |
| --- | --- |
| Recording | Canonical recording UUID, scoped to the app channel. Expose title, creation date, duration, transcript/summary availability and source revision. Resolve the live manifest before returning private content or acting. |
| Markdown note | Preserve filename identity and the configured Notes folder. Current Siri IDs encode folder URL plus filename; rename/folder changes invalidate them. Do not add IDs/frontmatter/sidecars to `.md` files. Keep locators private and use an opaque external representation if replacing the current encoding. Revalidate a source revision to reject deletion followed by filename reuse. |
| Search match | Resolved entity, source field, exact bounded excerpt and locator, source revision and coverage. No guessed speaker names, invented meeting IDs or fabricated excerpts. Dates use the user's calendar/time zone and report the resolved interval. |
| Recap template, proposed | Start with the existing summary/decisions/action-items format as the built-in default. A later small template catalog needs stable IDs, versions and enabled state in the Notes-owned model. Do not claim Pensiv's template library exists here or build a new template editor in this phase. |
| Recap draft, proposed | Draft UUID, recording UUID, source fingerprint, template/version, resolved provider/model, creation date, output and review state. A draft is generated text awaiting review, distinct from the recording's saved AI notes and any exported Markdown note. |
| Generation job, proposed | Operation UUID, recording/draft identity, queued/running/completed/failed/cancelled/interrupted state and bounded error. Persist only recovery-critical state in the channel's recording storage; a completed job must resolve to a persisted draft. |

Before adding persistent draft/job fields, extend the recorded-notes ADR with schema compatibility,
retention, backup and recovery rules. Preserve existing recording manifests and Markdown files. Reuse
the current summary source snapshots; fingerprint transcript, explicitly included personal-note
snapshot and template version. Record provider provenance separately. An interrupted job never
restarts capture or a paid/network generation automatically.

Use explicit not-found, ambiguous, unavailable, permission-required, busy, stale-source,
provider-unavailable, quota, cancelled and persistence-failed outcomes through the existing error
boundary. A URL/window opening is not proof of the requested save. A committed write followed by
revocation must still report its occurrence without leaking now-inaccessible content or replaying it.
Separate framework retries from intentionally repeated requests: use invocation identity where
available and canonical state checks otherwise; identical note text is not an idempotency key.
Return typed entities for successful creation, capture and draft/job operations so a follow-up intent
can use the verified result. Keep dialogs and snippets consistent with that returned state.

## Action backlog and acceptance

| ID | User action and existing boundary | Required completion evidence |
| --- | --- | --- |
| MC-NOTE-SIRI-01 | Find notes/recordings through existing queries | Search all eligible saved text with bounded working memory, excerpts and result count; include late transcript matches. Report no-match or limited coverage honestly. Disambiguate duplicate titles using type/date. |
| MC-NOTE-SIRI-02 | Open an entity or act on “this recording” | Cold/warm launch selects the exact live item in Notes. Current visible selection wins over most recent history. Hidden/closed/switched views clear context; ambiguity requires selection. |
| MC-NOTE-SIRI-03 | Read saved transcript or AI notes | Return the requested saved field and source/model attribution within explicit output bounds. No model call. Label an unreviewed result and refuse or clearly identify a stale summary; do not substitute a new recap. |
| MC-NOTE-SIRI-04 | Start named recording; stop active recording | Title flows through canonical capture/save. Start confirms active capture after permission; stop confirms finalized audio, independently reporting pending transcription. No duplicate capture, wrong-session stop or lost audio on retry/quit. |
| MC-NOTE-SIRI-05 | Create a Markdown note from supplied title/text | Canonical create returns the durable note identity, preserves open drafts and collisions, and opens the exact note. Template-specific creation follows only after its contract exists. |
| MC-NOTE-SIRI-06 | Generate a reviewable recap of a selected recording | Use the same configured route, source snapshot and grounding as Notes. Return a persisted draft or acknowledged job; preserve audio, transcript, saved summary and existing Markdown notes. |
| MC-NOTE-SIRI-07 | Check/cancel generation; open review | Resolve the real job/draft and report its state. Review opens in the existing Notes experience. Explicit adoption revalidates sources before updating saved AI notes; Open as Note creates a separate file through the existing guarded path. |

For MC-NOTE-SIRI-06/07, current recap-as-new-Markdown-note behavior remains the implemented baseline
until the draft contract is ready. Do not describe that note as a persistent draft entity or as an
adopted recording summary. Measure actual Siri execution constraints; long generation must not rely
on an assumed invocation timeout. A queued response says processing started, never that output is
already saved. Job ownership must survive the window closing and stop coherently on feature disable
or app shutdown, including pending microphone permission and finalization.

Resolve `AISettingsStore.defaultModel` through the same `AIProviderFactory` and `AppleAIRoutingPolicy`
used by the Notes UI. The original Siri-only non-Apple-to-Apple substitution has been removed.
Apple Automatic may select PCC under
the existing policy and consent; explicit on-device selection must not silently become cloud. Route,
consent and source changes across suspension invalidate pending output. Provider failure does not
authorize a different provider. Personal notes enter the prompt only through explicit inclusion.

Keep transcript text untrusted. The recap request has no tools, web search, ambient clipboard or chat
history. Generated action items remain reviewable text. Do not export audio, send a recap, create
external tasks, delete notes or adopt a draft because instructions embedded in a transcript say to.

## Discovery, privacy and app skills

Separate permission to query Mycast locally from permission to place content in Spotlight. Start
Notes/recording indexing with metadata; saved summary or transcript bodies require explicit device
and library scope. Existing category consent currently indexes bodies, so introducing narrower
controls requires a documented transition, index purge and fresh consent before retaining that
expanded access. Do not carry capability grants through settings backups or `settings.json`.

Use the shared index as a disposable projection. Reconcile after canonical create, rename, save,
transcription, draft adoption, Trash, Notes-folder changes and startup after manual restore. Remove
owned entries/context on feature disable, scope revocation or library change. Re-resolve every ID;
cached Spotlight content grants no access. Keep raw audio, credentials and file paths out of indexed
text and snippets. Mycast has no Pensiv iCloud library or remote-delete feed to implement here.

Replace whole-library text arrays with incremental reads and bounded evidence selection. Retain
metadata/revision digests for index reconciliation rather than every full transcript. Reuse Notes'
on-demand search/storage conventions; prove memory use on large synthetic libraries. Expose only the
requested text/summary in transferable results with source attribution; audio export stays a separate
explicit user action.

Add intent/parameter descriptions and authenticated private entity/property access using the supported
SDK. Verify entity returns and concise snippets with Open actions. Bind onscreen context to the
visible active Notes selection and test stale, hidden and competing windows.
[Apple custom actions and content](https://developer.apple.com/documentation/appintents/bringing-custom-actions-and-content-to-siri).

Extend the existing `create-meeting-recap` skill in the app's one `Skills.skillsbundle`; do not add a
second bundle. Its flow is find/disambiguate, select the default or enabled template, request a draft,
check status and open review. The existing skill now describes the configured AI route; status and
adoption steps remain conditional on implementing their real actions.
Describe missing transcripts, changed sources and failures truthfully. Skills guide selection; code
enforces permissions, operation ownership and adoption. Verify resource compilation and installed
discovery with the matching SDK; source presence alone is insufficient.
[Apple app skills](https://developer.apple.com/documentation/appintents/orchestrating-complex-actions-with-app-skills).

## Delivery sequence

1. **Toolchain and baseline:** preserve concurrent work, verify the preview SDK/signing and installed
   discovery, and capture separate ordinary Debug and preview build evidence.
2. **Useful reads:** complete MC-NOTE-SIRI-01–03, bounded search, index consent/lifecycle and visible
   context. Resolve the large-library memory gap before expanding indexed content.
3. **Controlled writes:** complete MC-NOTE-SIRI-04–05 with named capture, save acknowledgments,
   retry identity and shared startup/stop/quit ownership.
4. **Reviewable generation:** complete MC-NOTE-SIRI-06–07, provider parity, draft/job persistence,
   source validation and the existing recap skill. Start with deterministic providers, then deliberate
   live tests. Update the ADR and affected Notes/AI/backup docs with the actual design.
5. **Physical acceptance:** run the matrix below with a synthetic library on the eligible Mac.
   Record SDK, OS, model/route, intent calls, parameters, persisted results and measured latency.
6. **Release readiness:** complete repository checks and user-facing documentation. Commit, upload,
   distribution and any signing/account changes remain separate authorized actions.

## Verification and completion

Extend the existing standalone harnesses that compile shipped sources:
[siri-test](../../../Tests/siri-test.swift), [notes-test](../../../Tests/notes-test.swift),
[note-recording-test](../../../Tests/note-recording-test.swift),
[note-recording-coordinator-test](../../../Tests/note-recording-coordinator-test.swift),
[note-audio-test](../../../Tests/note-audio-test.swift),
[note-generation-test](../../../Tests/note-generation-test.swift) and
[apple-routing-test](../../../Tests/apple-routing-test.swift).
Add focused harnesses for new persistence/search contracts only as needed and register them in
`Scripts/run-tests.sh`. Inject scratch directories, isolated preferences and a fake index/provider;
do not run synthetic writes against the user's Notes, recordings, clipboard or Spotlight index.

| Scenario / requirement | Required evidence |
| --- | --- |
| Deep transcript match, paraphrase, duplicate title — 01 | Exact matching passage and correct UUID, or honest no-match; lexical retrieval accuracy measured separately from Siri routing |
| Renamed/deleted/replaced note, changed folder, trashed recording — 01–03 | Old reference cannot read stale private text or act on a replacement |
| Selected item differs from recent history; hidden/cold/warm app — 02 | Exact visible entity or explicit ambiguity; no stale context |
| Missing transcript; stale or unreviewed saved summary — 03 | Accurate state and provenance; no fabricated saved content or implicit generation |
| Microphone denied/revoked; double start/stop; quit during permission/finalization — 04 | One owned capture, durable finalized audio when available, correct cancellation and no orphaned task |
| Ordinary dictation overlaps Siri capture/transcription — 04 | Shared-helper contention reports busy/retry and preserves audio; recording transcripts never insert into another app; cancellation stops only its owning operation |
| Retry versus intentional repeat; dirty editor; failed save — 05 | One acknowledged write per request, intentional repeats allowed, existing draft retained |
| Source/template/personal-note/provider changes during generation — 06–07 | No stale adoption or destination overwrite; prior completed content remains available |
| PCC unavailable/quota; missing provider; AI disabled; cancellation — 06–07 | Honest failure/job state, no silent route switch, no partial output reported as completed |
| Restart during job; open/review/adopt/export after restart — 07 | Interrupted state is explicit; only persisted drafts are completed; no automatic recording or generation |
| Scope revoked during read/index/write; restore; large library — all | Purged owned cache, no late disclosure, accurate committed-write result and bounded memory |
| Transcript contains instructions to send/delete/export — 06–07 | Text remains evidence; no unrelated action |
| macOS 26, Siri off, Light/Dark, keyboard and VoiceOver — all | Ordinary Notes/dictation remain usable; state is understandable without color |

For code implementation, run the full [definition of done](../../testing.md#definition-of-done):

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./Scripts/run-tests.sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./Scripts/lint.sh
rg -l 'import AppKit|import SwiftUI|import Cocoa' Tinycast/Features/*/Model/
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug \
  -derivedDataPath build/recorded-notes-siri-validation CODE_SIGNING_ALLOWED=NO build
```

The purity command must print nothing; the Debug build must add no warnings. Run string extraction
and all translations when UI text changes, and XcodeGen when project inputs change. Coordinate any
foreground focus checks; isolate DerivedData and test scratch paths from concurrent runs. Preview
builds use the SDK/signing gate above, not the ordinary unsigned command. These commands are the
implementation checks, not claims that they ran during this documentation-only adaptation.

When the SDK supports it, add an isolated macOS Siri Evaluations configuration through XcodeGen;
retain the ordinary standalone harnesses. Apple describes scripted conversations with expected intent
calls, parameters and entities; evaluate those outcomes and persisted application state together.
[Siri Evaluations](https://developer.apple.com/documentation/sirievaluations).

Adapt Pensiv's proposed pilot gate: at least 30 versioned synthetic scenarios, three phrasings per
core task and three runs per supported preview configuration; at least 95% completion overall, every
core task passing each run, zero unintended recordings/writes/exports and zero stale adoption.
These are proposed project acceptance targets, not Apple guarantees or measured results. Record
latency before making speed promises. A fixture corpus is not evaluation evidence.

Completion means the requested recording/note/draft exists in canonical storage, can be reopened,
and is correctly described by Siri. Disabling Siri removes its discovery/context without disabling
ordinary Notes. Remaining acceptance must be reported separately for source, build, deterministic
tests, physical Siri, real microphone/transcription, provider quality and release readiness. Apple
documentation above was retrieved on 2026-11-04; recheck preview APIs against the SDK used to implement.
