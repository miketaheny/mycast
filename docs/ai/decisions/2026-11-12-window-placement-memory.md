# Automatic window placement and named layouts

Status: Accepted for this implementation, November 12, 2026.

The user requested remembering app display, position and size for each display configuration,
plus named arrangements restored on demand. Existing Window Layouts already supply the named
snapshot, editor, launcher entry and shortcut; reuse them and expose capture as Save Current Layout….

Keep automatic memory separate from authored layouts. Key learned profiles by persistent display
identities and effective configuration, use existing point-space geometry and AX writes, and observe
window/display events only after an explicit local opt-in. Snapshotting the desktop on disconnect
would record macOS's temporary relocation, so suspend learning on reconfiguration and validate
configuration plus operation generation at save time. Ambiguous multi-window identity is skipped
rather than guessed. Bounded app-launch discovery is permitted; continuous polling is unnecessary.

Explicit named-layout runs pause the automatic service, then adopt the result as its learned
baseline when the display setup is unchanged. They never edit the named snapshot. Learned identities
and geometry stay local and out of backup/settings.json payloads; only the new enable preference
participates in the settings.json mirror. Backup imports cannot enable automatic movement.

This extends the previously explicit-only window placement behavior; named layouts themselves
remain on-demand. See [the feature contract](../../features/window-management.md#automatic-placement).
