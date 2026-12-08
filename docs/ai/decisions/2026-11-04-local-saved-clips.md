# Native saved clips inside Mycast

Status: Retired by the user’s November 4, 2026 request to remove launcher capture integrations. This document is historical.

Date: 2026-11-04  
Status: Implemented in the working tree; validation is tracked with the change.  
Supersedes: None.

## Context

The requested change adds Niffl-style clip functionality while preserving Mycast's existing
experience. The user explicitly chose saved clips inside Mycast over connecting to an existing Niffl
library. Saved content must survive Clipboard History retention and clearing.

Mycast owns features through `AppCore`, uses the existing palette and native editors, supports macOS
26 and later, and has no third-party dependencies. Importing another app's storage and service stack
would add ownership and deployment requirements unrelated to this capture workflow.

## Decision

Implement the feature under `Features/Clips/` with pure clip/search models, a durable local store and
a palette coordinator. Expose New Clip, Save Clipboard as Clip and Search Clips through the existing
command catalog. Keep the default compact bar, Tab cycle, global shortcuts and visual tokens intact.

Save clips independently of Clipboard History in the app channel's Application Support directory.
Copy attachments on an explicit save, retain recoverable Trash, preserve existing records on duplicate
capture and surface corrupt-library/write failures instead of resetting authored data.

Use Mycast's existing list/preview, editor, actions menu and focus/navigation behavior. No new
standalone library window or Niffl data connection is introduced.

## Consequences

The capture/search workflow works without Niffl, external services or additional permissions for
ordinary text capture. The library is local to this Mycast channel and is separate from Niffl's data.
Saving a URL does not imply the page was archived, and an attachment does not imply its text was
extracted. Cloud sync, web archives, media extraction and AI organization are outside this change.

The existing `.tinycast` backup categories do not include saved clips. The feature's documentation
must identify the library location and full-folder backup boundary rather than imply automatic backup
coverage.

Behavior, storage details and verification are maintained in
[Saved Clips](../../features/clips.md), not duplicated here.
