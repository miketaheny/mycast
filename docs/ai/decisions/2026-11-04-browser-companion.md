# Combined Pensiv browser companion

Status: Retired by the user’s November 4, 2026 request to remove launcher capture integrations. This document is historical.

Status: implemented local preview. The user authorized building the combined extension in this
repo, preserving Niffl’s primary functionality and borrowing useful recorder companion features.

Use the current Niffl Chrome working tree as the base, retain its capture/native protocols and
browser persistence shapes, and import the recorder side panel with its durable note operations.
Brand the resulting extension with this repo’s Pensiv vector and violet palette. The detailed
[feature map and validation](../../features/browser-companion.md) are authoritative for scope.

Give the fork a separate stable Chrome identity and two exact-origin native-host aliases. This
allows the originals to remain installed and avoids changing source app allowlists or a user’s
existing host registrations. Aliases reuse installed helpers and existing authentication rather
than creating another clip database, recorder or AI pipeline. Installation remains an explicit
local setup step; repair is required after moving the installed companion binaries.

Keep Notes, Clips and recording storage under their existing native owners. A browser merge
does not establish a safe migration between those distinct data models. Unified native storage
would need its own data/migration design. Desktop surface shortcuts carry no captured content;
local arithmetic is evaluated with a bounded parser, never executable JavaScript.

Retain the capture popup as the default toolbar action and open recording notes explicitly in a
side panel. Namespace recorder messages and compose context menus in the root worker; give live
recording badges priority. This avoids the two source workers competing for messages, menus,
the toolbar action or the capture offscreen document.
