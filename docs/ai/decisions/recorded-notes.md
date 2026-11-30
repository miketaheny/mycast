# Recorded notes within Mycast Notes

Status: Retired by the user’s November 4, 2026 request to remove launcher capture integrations. This document is historical.

Date: 2026-11-04  
Status: Implemented in the working tree; live audio/model and visual acceptance remain pending.  
Supersedes: None.

## Context

The requested scope adds Pensiv's base recording, transcription, and AI-note workflow using the
dictation and Notes features already in Mycast. The user confirmed microphone recordings, transcripts,
and AI notes; system-audio capture is outside this change. Mycast's current experience remains the
interface authority. Pensiv is a capability reference, not a replacement interface or storage stack.

Existing Notes are plain Markdown files whose filenames are their identities. Existing dictation
keeps at most five minutes of audio in memory and inserts text into a target field. Mycast already owns
a local Core ML transcription helper and a provider layer for text generation. Moving long recording
state into dictation or embedding audio metadata in Markdown would change those established contracts.

## Decision

Keep recorded notes within `Features/Notes/`, owned by `AppCore.noteRecordings` through
`NoteRecordingCoordinator`, and expose the library from the existing Notes title bar. Reuse the panel,
design tokens, chosen microphone, selected dictation model and AI-provider settings. Capture is an
explicit action independent of the global Dictation switch; it does not request Accessibility or
capture system audio.

Write microphone audio to a durable CAF and normalize imported audio in bounded buffers. Borrow the
single existing `DictationModelStore` for local transcription. Store each recording under a UUID in
the app channel's `NoteRecordings` Application Support directory, with `audio.caf` and `recording.json`
together. Markdown Notes retain their existing format and configurable folder. Library rows retain
metadata only; selecting a recording loads its text on demand and search matches titles.

Generate AI notes only on request through the selected existing provider. Supply transcript text and
an optional snapshot of the open note, with task-specific grounding instructions and no tools or web
search. Preserve original audio and completed text through errors and cancellation. Save the summary's
input transcript and personal-note snapshot, and mark a prior summary stale when re-transcription
changes its source. Open as Note creates a separate Markdown file, using existing collision and
draft-preservation rules.

## Consequences

The workflow needs no Pensiv installation, shared Pensiv library or third-party dependency. Long
capture does not grow a recording-sized memory buffer. A recording can outlive the window, so the
existing Notes menu-bar item provides an active-recording indicator and Stop Recording even when its
usual preference is off. Disable and quit finalize capture and cancel processing before helper teardown.

The recording library is not part of existing `.tinycast` or settings backups. Manual backup must keep
its full directory, including both files for every UUID. Exported Markdown notes and recordings have
independent deletion lifecycles. Recovery marks interrupted metadata for retry rather than claiming
to resume work or reconstruct unsaved partial transcripts. Fixed 60-second transcription boundaries
still require real-audio quality checks, and generated claims require user review.

The implementation evidence is the uncommitted change based on Mycast
`cc96c2dccaaaa78aafd642e33c840f1710af0032`, principally `NoteRecordingCoordinator`,
`NoteAudioCapture`, `NoteAudioReader`, `NoteRecordingRepository`, and `NoteGenerationService`.
The inspected Pensiv source was a locally modified checkout based on
`e81d0261d75e060b6e4b0d25a3ff46da523f171f`; it informed capabilities, not claims of Mycast parity.
No release, migration of existing data, or Pensiv account/library connection is implied.

Behavior, storage, acceptance IDs and remaining verification are maintained in
[Notes](../../features/notes.md#recorded-notes), with the executable/manual checks in
[testing](../../testing.md#recorded-notes).
