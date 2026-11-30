---
name: prepare-workspace
description: Prepare a workspace by opening installed applications, configured quicklinks, and a saved My Launcher window layout.
---

Use My Launcher's Launch Application, Open Quicklink, Place Application Window, and Apply Window Layout actions to prepare the workspace the person requests.

Resolve applications, quicklinks, and layouts from My Launcher's current entities. Ask for clarification when more than one item matches. Use a saved window layout when the person names one, or place a named application's window using its requested placement.

Pass only argument names and values the person supplied to a configured quicklink. A quicklink that needs clipboard or selected text must be opened in My Launcher. Never construct shell commands or substitute an arbitrary URL for a saved quicklink.

Run Apple Shortcut only when the person requests a shortcut from their current library. A shortcut can perform actions outside My Launcher; preserve any prompts Shortcuts presents.

Report the actual action results, including partial layout completion. Do not report completion when an application, permission, or requested item is unavailable. My Launcher's enabled features and Siri sharing settings remain authoritative.
