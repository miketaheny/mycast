import AppKit

/// The one funnel from a palette row or a global hotkey to the mover.
@MainActor
final class WindowCommandCoordinator {
    private let settings: AppSettings
    private let paletteCoordinator: PaletteCoordinator
    private let windowMover: WindowMover
    private let spaceSwitcher: SpaceSwitcher
    private let customSizes: CustomWindowSizeStore
    private let onManualWindowCommand: () -> Void

    init(
        settings: AppSettings, paletteCoordinator: PaletteCoordinator, windowMover: WindowMover,
        spaceSwitcher: SpaceSwitcher, customSizes: CustomWindowSizeStore,
        onManualWindowCommand: @escaping () -> Void = {}
    ) {
        self.settings = settings
        self.paletteCoordinator = paletteCoordinator
        self.windowMover = windowMover
        self.spaceSwitcher = spaceSwitcher
        self.customSizes = customSizes
        self.onManualWindowCommand = onManualWindowCommand
    }

    func runWindowCommand(id: WindowCommand.ID) {
        guard settings.windowManagementEnabled else { return }
        if let direction = SpaceDirection(id) {
            // Restoring focus reactivates an app elsewhere, pulling its Space forward.
            if paletteCoordinator.isVisible { paletteCoordinator.hidePalette(restoreFocus: false) }
            spaceSwitcher.perform(direction)
            return
        }
        onManualWindowCommand()
        windowMover.perform(
            id, target: handOffTarget(), gap: CGFloat(settings.windowGap),
            cycle: settings.windowCycle, wrapsDisplays: settings.windowWrapsDisplays,
            keepsProportions: settings.windowKeepsProportions)
    }

    func placeWindow(id: WindowCommand.ID, application: NSRunningApplication) throws {
        guard settings.windowManagementEnabled else { throw SiriFailure.disabled }
        guard let command = WindowCommandCatalog.command(id: id),
            command.kind == .geometry || command.kind == .restore,
            !application.isTerminated
        else { throw SiriFailure.unavailable }
        guard Permissions.isAccessibilityTrusted() else {
            throw SiriFailure.operation(String(localized: "Enable My Launcher Accessibility access before arranging windows."))
        }
        guard windowMover.perform(
            id, target: .external(application), gap: CGFloat(settings.windowGap), cycle: settings.windowCycle,
            wrapsDisplays: settings.windowWrapsDisplays, keepsProportions: settings.windowKeepsProportions)
        else { throw SiriFailure.noWindow }
    }

    /// The same funnel for a custom size, so the feature switch gates it identically.
    func runCustomWindowSize(id: UUID) {
        guard let size = customSizes.size(id: id) else { return }
        runWindowSize(size)
    }

    func runWindowSize(_ size: CustomWindowSize) {
        guard settings.windowManagementEnabled else { return }
        onManualWindowCommand()
        windowMover.perform(size, target: handOffTarget(), gap: CGFloat(settings.windowGap))
    }

    /// The window to place, read before the palette hides and hands focus back to it.
    private func handOffTarget() -> WindowTarget? {
        guard paletteCoordinator.isVisible else { return WindowTarget.current() }
        let target = WindowTarget.behindPalette(
            ownWindow: paletteCoordinator.previousOwnWindow, app: paletteCoordinator.targetApp)
        paletteCoordinator.hidePalette(restoreFocus: true)
        return target
    }
}
