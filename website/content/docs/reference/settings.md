---
title: Settings
description: Every Settings pane, what's in it, and the defaults.
---

Open Settings with <kbd>⌘</kbd><kbd>,</kbd> from the palette, the **Settings** command or the menu
bar icon. It's a regular, resizable window.

**The search field finds any setting by name**, and also by related words that aren't in its title:
`ocr` finds **Search text in images and PDFs**, and `caps lock` finds **Hyper Key**. Choosing a
result takes you straight to that setting.

There are 21 panes in four groups.

## General

### General

| Setting      | Default  |
| ------------ | -------- |
| App Launcher | **None** |

| Setting                           | Options                                                            | Default                           |
| --------------------------------- | ------------------------------------------------------------------ | --------------------------------- |
| Learned ranking                   | **Reset…** clears all learned ranking                              |                                   |
| Hyper Key                         | None · Caps Lock · Left or Right Control, Shift, Option or Command | **None**                          |
| Quick Press                       | Does Nothing · the original key · Trigger Escape                   | **Does Nothing**                  |
| Include Shift (⇧)                 | On · Off                                                           | **On**                            |
| Secure Input Compatibility        | On · Off (Caps Lock only)                                          | **Off**                           |
| Theme                             | System · Light · Dark                                              | **System**                        |
| Interface size                    | Default · Large · Larger                                           | **Default**                       |
| Background transparency           | Less to More, with Reset                                           | Middle                            |
| Compact mode                      | On · Off                                                           | Off                               |
| Compact Shortcuts                 | Zero to four ordered shortcuts, shown when Compact is selected      | Clipboard, Files, Snippets, Quicklinks |
| Follow the cursor across displays | On · Off                                                           | **On**                            |
| Drag to reposition                | On · Off                                                           | Off                               |
| Launch at login                   | On · Off                                                           | Off                               |
| Show in menu bar                  | On · Off                                                           | **On**                            |
| Pop to Root Search                | Immediately · After 5, 15, 30, 60 or 90 seconds                    | **Immediately**                   |
| Escape Key Behavior               | Navigate back or close window · Close window and pop to root       | **Navigate back or close window** |
| Auto-switch input source          | None, or any keyboard input source you have                        | **None**                          |

See [The palette](/docs/palette), [Learned ranking](/docs/launcher#learned-ranking) and
[Hotkeys](/docs/reference/hotkeys#hyper-key).

### Spotlight & ⌘Space

In the Mycast fork, **General → Spotlight & ⌘Space** provides searchable setup, restoration and
performance instructions, with buttons to open Keyboard and Spotlight settings.

**Use Mycast with ⌘Space:**

1. Open **System Settings → Keyboard → Keyboard Shortcuts → Spotlight** and turn off
   **Show Spotlight search**, or give it a different shortcut.
2. Quit competing launchers or remove their ⌘Space binding, including other copies of Mycast.
3. In Mycast's **General → Show Launcher**, click the recorder and press ⌘Space.
4. Enable **Launch at login**, close Settings and test the shortcut from another app.

If it still conflicts, check **Keyboard Shortcuts → Input Sources**, resolve the conflict and record
the shortcut again. You can retain Spotlight's menu bar access and its separate ⌥⌘Space Finder
search shortcut. See Apple's [keyboard shortcut settings](https://support.apple.com/guide/mac-help/mchlp2262/mac)
and [Spotlight shortcuts](https://support.apple.com/guide/mac-help/spotlight-keyboard-shortcuts-mh26783/mac).

For file results, enable **File Search**, grant Full Disk Access, choose **Search Scopes**, and turn
on **Show in launcher** in Mycast's File Search settings. Its [filename index](/docs/features/file-search)
is independent of Spotlight and has its own ignore patterns.

**Restore Spotlight:** click Mycast's **Show Launcher** recorder and press Delete, or assign another
shortcut first. Then enable **Show Spotlight search** in macOS Keyboard Shortcuts and set it to
⌘Space. Close Settings and test it. Turn off Mycast's **Launch at login** if you no longer want it to
start automatically.

**Reduce background work only if needed:** changing the shortcut does not stop indexing. Check
Activity Monitor for sustained CPU or disk activity, and let initial or post-update indexing finish
before changing settings. In **System Settings → Spotlight → Search Privacy**, exclude specific
folders or external volumes you do not need in Spotlight, such as generated build output. This removes
them from Spotlight and Finder search; excluding the whole startup disk also affects app update
notifications. Remove an exclusion to restore coverage, allowing time for reindexing. See Apple's
[Search Privacy guidance](https://support.apple.com/guide/mac-help/mchl1bb43b84/mac).

Turning off result categories controls displayed results, not indexing. Leave system-wide indexing
enabled and avoid disabling Spotlight services or repeatedly rebuilding the index. Spotlight
exclusions do not change Mycast's separate File Search scopes or ignore patterns.

### Permissions

Shows whether **Accessibility** and **Calendars** access is granted, and opens the right System
Settings pane. See [Permissions](/docs/permissions).

## Launcher

| Pane            | What's in it                                                                                                    |
| --------------- | --------------------------------------------------------------------------------------------------------------- |
| Applications    | [Search Scopes](/docs/launcher#search-scopes), **Enable Applications**, and a row per app                       |
| System Settings | **Enable System Settings**, and a row per pane                                                                  |
| System Actions  | **Enable System Actions**, and a row per action                                                                 |
| Commands        | **Enable Commands**, a row per built-in command, and [Custom Commands](/docs/launcher/commands#custom-commands) |
| Quicklinks      | [Quicklinks](/docs/launcher/quicklinks) switch, its commands, behavior, import and export                       |
| Fallbacks       | Which [fallbacks](/docs/launcher/fallbacks) show under a search, and their order                                |

Most rows have a launcher checkbox, a shortcut recorder and an [alias](/docs/launcher/aliases)
field. Long lists have a filter field.

The **Enable …** switch at the top of a pane turns off every row **and** every shortcut in it. A
row's checkbox only hides that row from search.

## Features

Everything here is **off** by default, except Clipboard and Emoji & Symbols.

| Pane                                                  | Switch                            | Other settings                                                                                                                                                                                                                                   |
| ----------------------------------------------------- | --------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| [AI](/docs/ai)                                        | Enable AI                         | Providers, Default model, Reasoning effort, Web search, Tool call rounds, Opens to, Start a new conversation after, Keep conversations, System prompt, [MCP servers](/docs/ai/mcp), AI commands                                                  |
| [Quick Actions](/docs/ai/quick-actions)               | Enable Quick Actions              | Actions (Replace or Preview, shortcut, prompt, model), Add Quick Action, Model, Translate to                                                                                                                                                     |
| [File Search](/docs/features/file-search)             | Enable File Search                | Show in launcher (**Off**), Commands, Search Scopes, Ignore Patterns                                                                                                                                                                             |
| [Notes](/docs/features/notes)                         | Enable Notes                      | Notes commands                                                                                                                                                                                                                                   |
| [Snippets](/docs/features/snippets)                   | Enable snippets                   | Show in launcher, snippet commands, New Snippet, Snippets Folder                                                                                                                                                                                 |
| [Navigation](/docs/features/navigation)               | Enable navigation                 | Commands, Show Apple menu items (**Off**), Disabled Applications                                                                                                                                                                                 |
| [Window Management](/docs/features/window-management) | Enable window management          | Show in launcher, Cycling (**None**), Gap between windows (**0**), window commands, [Window Layouts](/docs/features/window-layouts), [Rooms](/docs/features/rooms)                                                                               |
| [Clipboard](/docs/features/clipboard)                 | Enable Clipboard History (**On**) | Clipboard commands, Keep history for (**3 Months**), Search text in images and PDFs (**Off**), Default action (**Paste**), Disabled Applications, Clear history                                                                                  |
| [Emoji & Symbols](/docs/features/emoji)               | _(always on)_                     | Emoji commands, Emoji Skin Tone (**Default**)                                                                                                                                                                                                    |
| [Calendar](/docs/features/calendar)                   | Join meetings from Tinycast       | Show in launcher, Upcoming meetings in launcher (**5 next**), Days to Show (**Today and Tomorrow**), Show the join card (**5 minutes**), Auto Join Meetings (**Off**), Camera Preview (**Off**), menu bar settings, Calendar commands, Calendars |
| [Extensions](/docs/extensions)                        | Enable extensions                 | Show in launcher, Compatibility, installed extensions, Install, Registries, Package manager, Storage                                                                                                                                             |

## Advanced

**Backup.** Export a backup, import one, or
[import from Raycast](/docs/reference/import-from-raycast). See [Backup & restore](/docs/reference/backup).

**About.** Version, license, **Check for Updates**, links to the project, and **Support**. See
[Updates](/docs/reference/updates).
