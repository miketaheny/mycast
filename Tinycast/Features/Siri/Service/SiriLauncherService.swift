import AppKit

@MainActor
final class SiriLauncherService {
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let quicklinks: QuicklinkStore
    private let layouts: WindowLayoutStore
    private let quicklinkCoordinator: QuicklinkCoordinator
    private let shortcutCoordinator: AppleShortcutCoordinator
    private let windowCoordinator: WindowCommandCoordinator
    private let layoutCoordinator: WindowLayoutCoordinator
    private let permits: @MainActor () -> Bool

    init(
        settings: AppSettings, appIndex: AppIndex, quicklinks: QuicklinkStore,
        layouts: WindowLayoutStore, quicklinkCoordinator: QuicklinkCoordinator,
        shortcutCoordinator: AppleShortcutCoordinator, windowCoordinator: WindowCommandCoordinator,
        layoutCoordinator: WindowLayoutCoordinator, permits: @escaping @MainActor () -> Bool
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.quicklinks = quicklinks
        self.layouts = layouts
        self.quicklinkCoordinator = quicklinkCoordinator
        self.shortcutCoordinator = shortcutCoordinator
        self.windowCoordinator = windowCoordinator
        self.layoutCoordinator = layoutCoordinator
        self.permits = permits
    }

    func records(kind: SiriRecordKind) async throws -> [SiriRecord] {
        guard permits() else { throw SiriFailure.disabled }
        switch kind {
        case .application:
            return appIndex.apps.filter { $0.kind == .application }.map {
                SiriRecord(id: $0.id, kind: .application, title: $0.name)
            }
        case .quicklink:
            guard settings.quicklinksEnabled else { return [] }
            return quicklinks.quicklinks.filter(\.isEnabled).map {
                SiriRecord(id: $0.id.uuidString, kind: .quicklink, title: $0.name)
            }
        case .windowLayout:
            guard settings.windowManagementEnabled else { return [] }
            return layouts.layouts.map { SiriRecord(id: $0.id.uuidString, kind: .windowLayout, title: $0.name) }
        case .appleShortcut:
            guard settings.appleShortcutsEnabled else { return [] }
            let shortcuts = try await shortcutCoordinator.currentLibrary()
            guard permits() else { throw SiriFailure.disabled }
            return shortcuts.map { SiriRecord(id: $0.id.uuidString, kind: .appleShortcut, title: $0.name) }
        case .note, .clip, .recording: return []
        }
    }

    func perform(_ action: SiriAction) async throws -> SiriActionResult {
        guard permits() else { throw SiriFailure.disabled }
        try Task.checkCancellation()
        switch action {
        case .open(.application, let id):
            let app = try application(id)
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.allowsRunningApplicationSubstitution = false
            _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: configuration)
            return SiriActionResult(message: String(localized: "Application opened."), didCommit: true)
        case .openQuicklink(let id, let arguments):
            try await quicklinkCoordinator.openQuicklink(id: uuid(id), explicitValues: arguments, permits: permits)
            return SiriActionResult(message: String(localized: "Quicklink opened."), didCommit: true)
        case .placeWindow(let id, let placement):
            let app = try application(id)
            guard let running = NSWorkspace.shared.runningApplications.first(where: {
                $0.bundleURL?.standardizedFileURL.resolvingSymlinksInPath()
                    == app.url.standardizedFileURL.resolvingSymlinksInPath()
            }) else { throw SiriFailure.noWindow }
            try windowCoordinator.placeWindow(id: placement.command, application: running)
            return SiriActionResult(message: String(localized: "Window placement applied."), didCommit: true)
        case .runLayout(let id):
            let message = try await layoutCoordinator.runWindowLayout(id: uuid(id), permits: permits)
            return SiriActionResult(message: message, didCommit: true)
        case .runShortcut(let id):
            try await shortcutCoordinator.run(id: uuid(id), permits: permits)
            return SiriActionResult(message: String(localized: "Shortcut finished."), didCommit: true)
        default: throw SiriFailure.unavailable
        }
    }

    private func application(_ id: String) throws -> AppEntry {
        guard let app = appIndex.apps.first(where: { $0.id == id && $0.kind == .application }),
            FileManager.default.fileExists(atPath: app.url.path)
        else { throw SiriFailure.staleReference }
        return app
    }

    private func uuid(_ id: String) throws -> UUID {
        guard let uuid = UUID(uuidString: id) else { throw SiriFailure.staleReference }
        return uuid
    }
}

extension SiriWindowPlacement {
    var command: WindowCommand.ID {
        switch self {
        case .leftHalf: .leftHalf
        case .rightHalf: .rightHalf
        case .topHalf: .topHalf
        case .bottomHalf: .bottomHalf
        case .topLeftQuarter: .topLeftQuarter
        case .topRightQuarter: .topRightQuarter
        case .bottomLeftQuarter: .bottomLeftQuarter
        case .bottomRightQuarter: .bottomRightQuarter
        case .firstThird: .firstThird
        case .centerThird: .centerThird
        case .lastThird: .lastThird
        case .firstTwoThirds: .firstTwoThirds
        case .lastTwoThirds: .lastTwoThirds
        case .maximize: .maximize
        case .center: .center
        case .restore: .restore
        case .nextDisplay: .nextDisplay
        case .previousDisplay: .previousDisplay
        }
    }
}
