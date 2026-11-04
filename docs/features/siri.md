# Siri and App Intents

## Invariants

- `AppCore` owns `SiriCoordinator`, settings, content and launcher services. App Intents receive that
  same coordinator through AppDependencyManager; they do not own another feature instance.
- Integration and each private-content category default off. Every query and action checks live
  consent and the underlying feature switch. Private content actions require authentication.
- Queries do not create storage, flush an editor, change its selection, or start recording recovery.
  Notes queries include the current unsaved draft. Generation revalidates that source before saving.
- Actions use typed feature operations. Shell execution, extension execution, deletion, uninstalling,
  power controls and arbitrary launcher commands are not exposed.
- A completion means the effect finished. Audio finalization is separate from transcription. A write
  committed before cancellation is acknowledged without returning content whose access was revoked.
- Skills guide Siri; the action implementation enforces consent, permissions and destination checks.
  Generated material remains reviewable. Mycast does not automatically message or publish it.

## Supported operations

| Area | Operations | Completion boundary |
| --- | --- | --- |
| Notes | Find, open, create, summarize into a new Markdown note | Canonical file saved; editor presentation is separately guarded |
| Saved Clips | Find, preview, save supplied text/URL, summarize stored evidence | Saved authored clip or its existing preview; see [Clips](clips.md) for scope controls and expanded actions |
| Recordings | Find/open, start/stop, read transcript, generate recap draft | Capture active, audio finalized, or a separate recap note saved; transcription may still be processing |
| Applications | Find and launch installed application | Workspace launch completes; duplicate names retain distinct IDs |
| Quicklinks | Open configured quicklink with supplied arguments | Destination opened; clipboard and selected-text substitutions are rejected |
| Windows | Position a named application's window; apply saved layout | Named process/window revalidated; layout reports actual partial/failure outcome |
| Apple Shortcuts | Find and run current user-created shortcut | Shortcuts process finishes, retaining Shortcuts' own prompts |

Summaries use the configured AI default through the shared provider factory. Apple Automatic resolves
before generation; explicit On This Mac stays local. Source text is untrusted data and requests have
no web search or tools. The resolved provider is shown before generation and written into the new
summary note. A changed source, default model, consent or destination invalidates pending output.
Recap-as-Markdown-note is the implemented draft boundary; persistent draft/job entities in the
[recorded-notes plan](../ai/plans/2026-11-04-recorded-notes-siri.md) are later work.
PCC recording recap generation is currently unavailable after failed factual-accuracy acceptance.
The same gate covers Siri and in-app generation, including Automatic; it never silently changes the
selected route. Existing local/other-provider recap drafts remain available for review.

## Consent, identity and indexing

Settings → General → Siri has the master switch and separate Notes, Clips and recording transcript
switches. Notes and transcripts share authored text and metadata with Siri/Spotlight when enabled.
Clips additionally uses collection scope and a separate body-indexing choice; its current authority is
[Clips privacy](clips.md). These grants are machine-local and excluded from settings import/backup.

Entities are scoped to the app bundle channel. Clip and recording UUIDs are stable within their
channel-owned library; quicklinks and layouts retain their existing UUIDs. Note locators retain the
configured folder and filename. Renaming a note removes its old index entry, and switching folders
invalidates the old locator. No Markdown identity migration or frontmatter is introduced.

The dedicated Core Spotlight index is a disposable projection. Startup purges previous entries and
rebuilds enabled categories; save/delete/folder/scope changes reconcile additions and removals.
Disabled categories are purged. Cancellation marks the index for full reconciliation; errors trigger
a purge and visible retry. Index bookkeeping retains metadata and content digests, not transcript
bodies. Current note/recording scans still materialize source records while reconciling; incremental
large-library reads are an open item in the recorded-notes plan.

Entity discovery returns metadata. Authenticated actions retrieve text, and transferable text/URL
results support explicitly requested cross-app use. Clipboard history, raw audio, credentials and
unextracted attachment contents are excluded. Saving a URL does not archive its webpage.

Visible note, clip-preview and recording-detail views attach entity identifiers on macOS 27.3.
The current note draft is resolved at request time. Hidden-window behavior, competing surfaces and
Siri's interpretation of “this” require physical acceptance; source annotation is not proof of it.

## Toolchain and skills

The ordinary app remains macOS 26-compatible. `SIRI_AI_PREVIEW` conditionally adds the 27.3 tool
annotations and availability; set `MYCAST_SIRI_PREVIEW=SIRI_AI_PREVIEW` only with the matching SDK.
Use the development-signed AppleDevelopment configuration and the
[signing prerequisites](../signing.md#siri-ai-developer-preview-prerequisite).

One `Skills.skillsbundle` is declared in XcodeGen. `prepare-workspace` orchestrates existing apps,
quicklinks and layouts. `create-meeting-recap` finds/disambiguates a recording and creates a reviewable
note. Additional clip skills live in the same bundle. The XcodeGen resource uses Xcode's inferred
skills-bundle type. Xcode 27.3 runs `ProcessSkillsBundle` and writes
`Contents/Resources/Metadata.appintents/Skills.skillsc`; installed discovery is a separate check.

## Verification and remaining acceptance

`siri-test` uses isolated preferences and a fake index; it never publishes fixtures to live Spotlight.
It covers consent defaults/revocation, scope, stale IDs, reconciliation and truthful committed-action
results. Notes and recording harnesses cover no-side-effect queries, unsaved drafts, cancellation,
durable saves, capture readiness/finalization and generation provenance. See
[Siri/PCC acceptance](../testing.md#siri-and-private-cloud-compute) for the physical matrix.

On November 4, 2026, the development-signed Xcode 27.3 build passed signature, profile, PCC and Siri
prerequisite checks on macOS 27.3. Its extracted metadata contains 23 tool intents and five compiled
skills, including both requested workflows. Private content entities require authentication in that
metadata. The signed synthetic PCC request succeeded after Apple's local model assets became ready.
The installed app still requires its own session-scoped verification after explicit consent.

Siri Evaluations, Integration Advisor, onscreen-reference behavior and multi-step skill execution
remain separate physical acceptance checks. Evaluations execute real app actions, so use an isolated
synthetic library; compiling the optional target does not run them. Neither metadata extraction nor
signing establishes Siri's runtime behavior. No App Store or external TestFlight publication is included.

Sources: [Apple preview requirements](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview),
[custom actions and content](https://developer.apple.com/documentation/appintents/bringing-custom-actions-and-content-to-siri),
[app skills](https://developer.apple.com/documentation/appintents/orchestrating-complex-actions-with-app-skills).
