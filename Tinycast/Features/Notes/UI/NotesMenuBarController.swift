import AppKit

@MainActor
final class NotesMenuBarController: NSObject {
    private unowned let coordinator: NotesCoordinator
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let stopRecordingItem = NSMenuItem(
        title: String(localized: "Stop Recording"), action: #selector(stopRecording), keyEquivalent: "")

    init(coordinator: NotesCoordinator) {
        self.coordinator = coordinator
        super.init()
        status.autosaveName = "Notes"
        menu.addItem(item(.createNote, action: #selector(createNote)))
        menu.addItem(item(.searchNotes, action: #selector(searchNotes)))
        stopRecordingItem.target = self
        menu.addItem(stopRecordingItem)
        guard let button = status.button else { return }
        refresh()
        button.target = self
        button.action = #selector(click)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    func remove() {
        menu.cancelTracking()
        NSStatusBar.system.removeStatusItem(status)
    }

    func refresh() {
        let recording = coordinator.recordings.isRecording
        status.button?.image = NSImage(
            systemSymbolName: recording ? "record.circle" : CommandID.showNotes.sfSymbol,
            accessibilityDescription: recording ? String(localized: "Recording") : String(localized: "Notes"))
        stopRecordingItem.isHidden = !recording
        stopRecordingItem.isEnabled = !coordinator.recordings.isBusy
    }

    @objc private func stopRecording() {
        coordinator.recordings.stopRecording()
    }

    private func item(_ command: CommandID, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: command.name, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func click(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent,
            event.type == .rightMouseUp || !event.modifierFlags.isDisjoint(with: [.control, .option])
        else { return coordinator.toggle() }
        // Attached only for this click, so a plain click stays free to toggle the window.
        status.menu = menu
        sender.performClick(nil)
        status.menu = nil
    }

    @objc private func createNote() {
        coordinator.createNote()
    }

    @objc private func searchNotes() {
        coordinator.searchNotes()
    }
}
