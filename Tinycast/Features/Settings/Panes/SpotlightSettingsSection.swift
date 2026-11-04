import SwiftUI

struct SpotlightSettingsSection: View {
    var body: some View {
        Section {
            DisclosureGroup {
                setup
            } label: {
                SettingsRowTitle(.generalSpotlight, "Use Mycast with ⌘Space")
            }
            DisclosureGroup {
                restore
            } label: {
                SettingsRowTitle(.generalSpotlight, "Restore Spotlight")
            }
            DisclosureGroup {
                performance
            } label: {
                SettingsRowTitle(.generalSpotlight, "Reduce Spotlight background work")
            }
        } header: {
            SettingsSectionHeader(.generalSpotlight)
        } footer: {
            Text("Changing the shortcut does not stop Spotlight indexing.")
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("1. Open System Settings → Keyboard → Keyboard Shortcuts → Spotlight.")
            Text("Turn off Show Spotlight search, or assign it a different shortcut.")
            keyboardSettingsButton
            Text("2. Quit other launchers or remove their ⌘Space shortcut, including other copies of Mycast.")
            Text("3. Click Show Launcher above, then press ⌘Space to record it.")
            Text("4. Turn on Launch at login below so Mycast is available after you sign in.")
            Text("""
                Close Settings and press ⌘Space to test; if it fails, check Keyboard Shortcuts → Input Sources \
                for conflicts, then record the shortcut again.
                """)
            Text("""
                For files in Mycast, enable File Search, grant Full Disk Access, choose Search Scopes, \
                and turn on Show in launcher in Settings → File Search.
                """)
            Text("You can keep Spotlight’s menu bar access and its separate ⌥⌘Space Finder search shortcut.")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, Theme.Spacing.sm)
    }

    private var restore: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("""
                1. Click Mycast’s Show Launcher recorder and press Delete to clear it, or record a different shortcut.
                """)
            Text("""
                2. In System Settings → Keyboard → Keyboard Shortcuts → Spotlight, turn on Show Spotlight search \
                and set it to ⌘Space.
                """)
            keyboardSettingsButton
            Text("3. Close Settings and press ⌘Space to check that Spotlight opens.")
            Text("If you no longer want Mycast to start automatically, turn off Launch at login below.")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, Theme.Spacing.sm)
    }

    private var performance: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Only adjust indexing if Spotlight is causing sustained CPU or disk activity in Activity Monitor.")
            Text("After a macOS update or initial setup, allow indexing to finish before changing its settings.")
            Text("""
                In System Settings → Spotlight → Search Privacy, exclude specific high-churn folders or external \
                volumes you do not need in Spotlight, such as build output.
                """)
            Button("Open Spotlight Settings…") {
                AppLauncher.openSettingsPane(bundleID: "com.apple.Spotlight-Settings.extension")
            }
            Text("""
                Excluded locations disappear from Spotlight and Finder search; excluding the whole startup disk \
                also affects app update notifications.
                """)
            Text("Turning off result categories changes what Spotlight shows; it is not an indexing off switch.")
            Text("Mycast’s File Search uses a separate filename index with its own Search Scopes and Ignore Patterns.")
            Text("""
                To undo an exclusion, remove it from Search Privacy; reindexing can temporarily increase background work.
                """)
            Text("Leave system-wide indexing enabled and avoid disabling Spotlight services or repeatedly rebuilding its index.")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, Theme.Spacing.sm)
    }

    private var keyboardSettingsButton: some View {
        Button("Open Keyboard Settings…") {
            AppLauncher.openSettingsPane(bundleID: "com.apple.Keyboard-Settings.extension")
        }
    }
}
