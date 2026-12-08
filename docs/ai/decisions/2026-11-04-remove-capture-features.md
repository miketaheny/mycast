# Remove capture integrations from the launcher

On November 4, 2026 the user requested removing Saved Clips, the added Pensiv-style meeting
recording/transcription workflow, and the launcher's combined Chrome companion completely.
The prior capture and browser-companion decisions are superseded. Ordinary Notes, dictation,
clipboard history, AI chat, launcher Siri actions and Raycast extensions remain independent.

Removed code includes clip persistence/UI/evidence services, meeting recording/audio/playback UI,
related Siri entities/actions/settings/skills, browser sources/packaging/deep links and their
feature-specific tests. The dedicated Spotlight cache is purged at Siri startup, so retired
entity identities cannot retain access. A one-release migration retires capture consent defaults.
Existing authored data is not deleted; preserve any Clips and NoteRecordings directories for
manual recovery or later import in the separate applications. Removing code is not a library purge.

The requested flat vector logo is applied in `~/Vault/pensiv`, through that repository's canonical
brand source and generators. Its installed TestFlight app must receive artwork through a future
properly signed build, rather than modifying an App Store signature in place.

Validation: the Debug build, localization extraction, all eight languages and the lint script passed.
The 117-harness run passed 115 initially; two obsolete capture-case expectations were corrected
and their focused rechecks passed. Compiled installed intent metadata contains zero Clips, recording,
transcript or recap actions. The Developer ID installer was notarized, stapled and installed as
`/Applications/Pensiv Launcher.app`. Authored workspace data was backed up before replacement.
The separate Pensiv logo generator and renderer typecheck passed; its TestFlight installation was
not modified in place.
