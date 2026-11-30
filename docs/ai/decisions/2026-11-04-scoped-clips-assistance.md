# Scoped Siri assistance for saved clips

Status: Retired by the user’s November 4, 2026 request to remove launcher capture integrations. This document is historical.

Date: 2026-11-04  
Status: Implemented locally following the request to adapt and execute the Niffl Siri plan;
preview and visual acceptance limits are tracked in the adapted plan.

Supersedes: The exclusion of AI organization from the original saved-clips change only; the local
storage, capture, attachment and launcher decisions in [local saved clips](2026-11-04-local-saved-clips.md)
remain in force.

## Context

Niffl's Siri plan assumes a shared library, extracted content, persistent collection UUIDs, passage
embeddings, organization proposals and native Mac/iOS targets. Mycast instead has a macOS launcher,
a local JSON saved-clip store, collection names and a shared Siri integration for several features.
Copying Niffl's architecture would introduce systems unrelated to the requested Clips workflow.

The user requested both adaptation and implementation while preserving Mycast's experience. The
installed Xcode 27.1 cannot establish acceptance of the plan's 27.3-only Siri preview.

## Decision

Extend Mycast's existing Siri owner, entities, index and settings. Keep `SavedClipStore` and
`SavedClipRepository` as the canonical read/write boundary, and own any new long-lived clip service
on `AppCore`. Native Clips navigation and editor remain the destinations for open and review.

Discovery is local, explicit and separate from MCP or backup settings. Selected collections begin
empty; exposing all collections requires an explicit choice. Spotlight stores metadata by default,
with saved body text behind a separate opt-in. Resolve live scope and clip identity for every action,
including stale search results, and revalidate after asynchronous work.

Use bounded deterministic passage retrieval first. Scan permitted saved text and notes in full before
selecting matching excerpts; retain content revision, source field and locator. Validate generated
citations against retrieved, still-permitted evidence. This adds no embedding store and makes
retrieval independently testable without a model or Siri. Saved source text is evidence, never an
instruction to execute an action or expand access.

Organization prepares one clip's metadata in the existing editor. Preparation has no write effect;
explicit Save uses the editor's original snapshot and existing atomic/stale-write checks. There is
no new bulk Apply surface, durable proposal database or ability to silently rewrite saved content.

Retain the macOS 26 deployment floor. Compile ordinary App Intents with the installed SDK and keep
27.3 custom-tool annotations behind the existing preview build condition. Document physical Siri
acceptance separately from source, model and build tests.

## Consequences and alternatives

The user gains scoped assistance without changing launcher habits or connecting to Niffl. Search and
capture remain usable offline and without AI. A link is still a link, and attachment metadata does
not claim extracted content. Exact collection names remain Mycast's existing identity model.

Lexical retrieval may miss paraphrases; this limitation must be measured separately from Siri's
routing and model quality. A future semantic index would need its own evidence and lifecycle case.
The one-clip review boundary is less powerful than Niffl's bulk proposals but reuses a visible,
revision-checked workflow and preserves the requested Mycast experience.

No archive fetch, OCR, media transcription, Niffl sync, cross-app file export, iOS target, bulk delete
or release is added by this adaptation. The [adapted plan](../plans/2026-11-04-clips-siri.md) owns
requirement and acceptance tracking; [Saved Clips](../../features/clips.md) owns user-facing behavior.
