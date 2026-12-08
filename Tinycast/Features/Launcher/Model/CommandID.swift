import Foundation

enum CommandID: String, CaseIterable, Codable, Sendable {
    /// The palette's chat keeps the id it shipped with, so its hotkeys and fallback still reach it.
    case quickAI = "command:ai-chat"
    case aiChat = "command:ai-chat-window"
    case fixGrammar = "command:fix-grammar"
    case rewrite = "command:rewrite"
    case translate = "command:translate"
    case summarize = "command:summarize"
    case calculatorHistory = "command:calculator-history"
    case clipboardHistory = "command:clipboard-history"
    case pasteSequentially = "command:paste-sequentially"
    case searchEmoji = "command:search-emoji"
    case searchFiles = "command:search-files"
    case searchMenuItems = "command:search-menu-items"
    case switchWindows = "command:switch-windows"
    case switchWindowsBackwards = "command:switch-windows-backwards"
    case openCamera = "command:open-camera"
    case openInBrowser = "command:open-in-browser"
    case runShellCommand = "command:run-shell-command"
    case createCustomCommand = "command:create-custom-command"
    case searchCustomCommands = "command:search-custom-commands"
    case define = "command:define"
    case joinNextMeeting = "command:join-next-meeting"
    case mySchedule = "command:my-schedule"
    case createEvent = "command:create-event"
    case copyMeetingLink = "command:copy-meeting-link"
    case openInCalendar = "command:open-in-calendar"
    case showNotes = "command:show-notes"
    case createNote = "command:create-note"
    case searchNotes = "command:search-notes"
    case createWindowLayout = "command:create-window-layout"
    case captureWindowLayout = "command:capture-window-layout"
    case switchRoom = "command:switch-room"
    case createRoom = "command:create-room"
    case switchToPreviousRoom = "command:switch-to-previous-room"
    case tidyCurrentRoom = "command:tidy-current-room"
    case switchWorkspace = "command:switch-workspace"
    case tilingTogglePause = "command:tiling-toggle-pause"
    case tilingPreviousWorkspace = "command:tiling-previous-workspace"
    case tilingNextWorkspace = "command:tiling-next-workspace"
    case tilingPrevWorkspaceStep = "command:tiling-prev-workspace-step"
    case tilingMoveWindowNextWorkspace = "command:tiling-move-window-next-workspace"
    case tilingMoveWindowPrevWorkspace = "command:tiling-move-window-prev-workspace"
    case tilingMoveWorkspaceNextDisplay = "command:tiling-move-workspace-next-display"
    case tilingFocusNextWindow = "command:tiling-focus-next-window"
    case tilingFocusPreviousWindow = "command:tiling-focus-previous-window"
    case tilingFocusLeft = "command:tiling-focus-left"
    case tilingFocusDown = "command:tiling-focus-down"
    case tilingFocusUp = "command:tiling-focus-up"
    case tilingFocusRight = "command:tiling-focus-right"
    case tilingMoveTileLeft = "command:tiling-move-tile-left"
    case tilingMoveTileDown = "command:tiling-move-tile-down"
    case tilingMoveTileUp = "command:tiling-move-tile-up"
    case tilingMoveTileRight = "command:tiling-move-tile-right"
    case tilingToggleSplitAxis = "command:tiling-toggle-split-axis"
    case tilingShrinkTile = "command:tiling-shrink-tile"
    case tilingGrowTile = "command:tiling-grow-tile"
    case tilingBalanceSplit = "command:tiling-balance-split"
    case tilingToggleFullscreenLayout = "command:tiling-toggle-fullscreen-layout"
    case tilingToggleFloat = "command:tiling-toggle-float"
    case tilingTogglePin = "command:tiling-toggle-pin"
    case tilingMarkScratchpad = "command:tiling-mark-scratchpad"
    case tilingToggleScratchpad = "command:tiling-toggle-scratchpad"
    case tilingOpenSwitcher = "command:tiling-open-switcher"
    case tilingRetile = "command:tiling-retile"
    case tilingRestoreParked = "command:tiling-restore-parked"
    case createQuicklink = "command:create-quicklink"
    case searchQuicklinks = "command:search-quicklinks"
    case importQuicklinks = "command:import-quicklinks"
    case exportQuicklinks = "command:export-quicklinks"
    case searchSnippets = "command:search-snippets"
    case createSnippet = "command:create-snippet"
    case exportSettings = "command:export-settings"
    case importSettings = "command:import-settings"
    case importFromRaycast = "command:import-from-raycast"
    case checkForUpdates = "command:check-for-updates"
    case settings = "command:settings"
    case about = "command:about"
    case support = "command:support"
    case quit = "command:quit"

    static let defaultCompactBarCommands: [CommandID] = [
        .clipboardHistory, .searchEmoji, .searchFiles, .searchQuicklinks
    ]

    static let compactBarOptions: [CommandID] =
        defaultCompactBarCommands + [
            .searchSnippets, .showNotes, .mySchedule, .quickAI
        ]

    static let compactBarLimit = 4

    static func validCompactBarCommands(_ commands: [CommandID]) -> Bool {
        commands.count <= compactBarLimit && Set(commands).count == commands.count
            && commands.allSatisfy(compactBarOptions.contains)
    }

    static func compactBarCommands(from identifiers: [String]) -> [CommandID]? {
        let commands = identifiers.compactMap(CommandID.init(rawValue:))
        guard commands.count == identifiers.count, validCompactBarCommands(commands) else { return nil }
        return commands
    }

    var name: String { nameResource.resolved() }

    var englishName: String { nameResource.key }

    private var nameResource: LocalizedStringResource {
        switch self {
        case .quickAI: return "Quick AI"
        case .aiChat: return "AI Chat"
        case .fixGrammar: return BuiltInQuickAction.fixGrammar.titleResource
        case .rewrite: return BuiltInQuickAction.rewrite.titleResource
        case .translate: return BuiltInQuickAction.translate.titleResource
        case .summarize: return BuiltInQuickAction.summarize.titleResource
        case .calculatorHistory: return "Calculator History"
        case .clipboardHistory: return "Clipboard History"
        case .pasteSequentially: return "Paste Sequentially"
        case .searchEmoji: return "Search Emoji & Symbols"
        case .searchFiles: return "Search Files"
        case .searchMenuItems: return "Search Menu Bar Items"
        case .switchWindows: return "Switch Windows"
        case .switchWindowsBackwards: return "Switch Windows Backwards"
        case .openCamera: return "Open Camera"
        case .openInBrowser: return "Open in Browser"
        case .runShellCommand: return "Run Shell Command"
        case .createCustomCommand: return "Create Custom Command"
        case .searchCustomCommands: return "Search Custom Commands"
        case .define: return "Define Word"
        case .joinNextMeeting: return "Join Next Meeting"
        case .mySchedule: return "My Schedule"
        case .createEvent: return "Create Event"
        case .copyMeetingLink: return "Copy Meeting Link"
        case .openInCalendar: return "Open in Calendar"
        case .showNotes: return "Show Notes"
        case .createNote: return "Create Note"
        case .searchNotes: return "Search Notes"
        case .createWindowLayout: return "Create Window Layout"
        case .captureWindowLayout: return "Save Current Layout…"
        case .switchRoom: return "Switch Room"
        case .createRoom: return "Create Room"
        case .switchToPreviousRoom: return "Switch to Previous Room"
        case .tidyCurrentRoom: return "Tidy Current Room"
        case .switchWorkspace: return "Switch Workspace"
        case .tilingTogglePause: return "Pause or Resume Tiling"
        case .tilingPreviousWorkspace: return "Previous Workspace"
        case .tilingNextWorkspace: return "Next Workspace on Display"
        case .tilingPrevWorkspaceStep: return "Previous Workspace on Display"
        case .tilingMoveWindowNextWorkspace: return "Move Window to Next Workspace"
        case .tilingMoveWindowPrevWorkspace: return "Move Window to Previous Workspace"
        case .tilingMoveWorkspaceNextDisplay: return "Move Workspace to Next Display"
        case .tilingFocusNextWindow: return "Focus Next Window in Workspace"
        case .tilingFocusPreviousWindow: return "Focus Previous Window in Workspace"
        case .tilingFocusLeft: return "Focus Tile Left"
        case .tilingFocusDown: return "Focus Tile Down"
        case .tilingFocusUp: return "Focus Tile Up"
        case .tilingFocusRight: return "Focus Tile Right"
        case .tilingMoveTileLeft: return "Move Tile Left"
        case .tilingMoveTileDown: return "Move Tile Down"
        case .tilingMoveTileUp: return "Move Tile Up"
        case .tilingMoveTileRight: return "Move Tile Right"
        case .tilingToggleSplitAxis: return "Toggle Split Axis"
        case .tilingShrinkTile: return "Shrink Tile"
        case .tilingGrowTile: return "Grow Tile"
        case .tilingBalanceSplit: return "Balance Split"
        case .tilingToggleFullscreenLayout: return "Toggle Fullscreen Layout"
        case .tilingToggleFloat: return "Float or Tile Window"
        case .tilingTogglePin: return "Pin Window to All Workspaces"
        case .tilingMarkScratchpad: return "Send Window to Scratchpad"
        case .tilingToggleScratchpad: return "Toggle Scratchpad"
        case .tilingOpenSwitcher: return "Open Workspace Switcher"
        case .tilingRetile: return "Retile Workspace"
        case .tilingRestoreParked: return "Restore Parked Windows"
        case .createQuicklink: return "Create Quicklink"
        case .searchQuicklinks: return "Search Quicklinks"
        case .importQuicklinks: return "Import Quicklinks"
        case .exportQuicklinks: return "Export Quicklinks"
        case .searchSnippets: return "Search Snippets"
        case .createSnippet: return "Create Snippet"
        case .exportSettings: return "Export Backup"
        case .importSettings: return "Import Backup"
        case .importFromRaycast: return "Import from Raycast"
        case .checkForUpdates: return "Check for Updates"
        case .settings: return "My Launcher Settings"
        case .about: return "About My Launcher"
        case .support: return "Support My Launcher"
        case .quit: return "Quit My Launcher"
        }
    }

    var sfSymbol: String {
        switch self {
        case .quickAI: return "sparkles"
        case .aiChat: return "bubble.left.and.bubble.right.fill"
        case .fixGrammar: return BuiltInQuickAction.fixGrammar.symbol
        case .rewrite: return BuiltInQuickAction.rewrite.symbol
        case .translate: return BuiltInQuickAction.translate.symbol
        case .summarize: return BuiltInQuickAction.summarize.symbol
        case .calculatorHistory: return "plus.forwardslash.minus"
        case .clipboardHistory: return "list.clipboard.fill"
        case .pasteSequentially: return "arrow.right.doc.on.clipboard"
        case .searchEmoji: return "face.smiling.inverse"
        case .searchFiles: return "doc.text.magnifyingglass"
        case .searchMenuItems: return "menubar.rectangle"
        case .switchWindows, .switchWindowsBackwards: return "macwindow.on.rectangle"
        case .openCamera: return "camera.fill"
        case .openInBrowser: return "globe"
        case .runShellCommand, .createCustomCommand, .searchCustomCommands: return "terminal.fill"
        case .define: return "book.closed.fill"
        case .joinNextMeeting: return "video.fill"
        case .mySchedule: return "calendar"
        case .createEvent: return "calendar.badge.plus"
        case .copyMeetingLink: return "link"
        case .openInCalendar: return "calendar.badge.clock"
        case .showNotes: return "text.page.fill"
        case .createNote: return "note.text.badge.plus"
        case .searchNotes: return "text.magnifyingglass"
        case .createWindowLayout: return "plus.rectangle.on.rectangle.fill"
        case .captureWindowLayout: return "macwindow.badge.plus"
        case .switchRoom: return "door.left.hand.open"
        case .createRoom: return "rectangle.stack.fill.badge.plus"
        case .switchToPreviousRoom: return "arrowshape.turn.up.backward.fill"
        case .tidyCurrentRoom: return "rectangle.grid.2x2.fill"
        case .switchWorkspace: return "rectangle.split.2x2"
        case .tilingTogglePause: return "pause.rectangle"
        case .tilingPreviousWorkspace: return "arrow.uturn.backward.square"
        case .tilingNextWorkspace: return "arrow.right.square"
        case .tilingPrevWorkspaceStep: return "arrow.left.square"
        case .tilingMoveWindowNextWorkspace: return "arrow.right.to.line"
        case .tilingMoveWindowPrevWorkspace: return "arrow.left.to.line"
        case .tilingMoveWorkspaceNextDisplay: return "rectangle.on.rectangle.angled"
        case .tilingFocusNextWindow: return "macwindow.on.rectangle"
        case .tilingFocusPreviousWindow: return "macwindow.on.rectangle"
        case .tilingFocusLeft: return "arrow.left.circle"
        case .tilingFocusDown: return "arrow.down.circle"
        case .tilingFocusUp: return "arrow.up.circle"
        case .tilingFocusRight: return "arrow.right.circle"
        case .tilingMoveTileLeft: return "rectangle.lefthalf.inset.filled.arrow.left"
        case .tilingMoveTileDown: return "arrow.down.square"
        case .tilingMoveTileUp: return "arrow.up.square"
        case .tilingMoveTileRight: return "rectangle.righthalf.inset.filled.arrow.right"
        case .tilingToggleSplitAxis: return "rectangle.split.2x1"
        case .tilingShrinkTile: return "minus.rectangle"
        case .tilingGrowTile: return "plus.rectangle"
        case .tilingBalanceSplit: return "equal.square"
        case .tilingToggleFullscreenLayout: return "rectangle.inset.filled"
        case .tilingToggleFloat: return "macwindow.on.rectangle"
        case .tilingTogglePin: return "pin"
        case .tilingMarkScratchpad: return "tray.and.arrow.down"
        case .tilingToggleScratchpad: return "tray.full"
        case .tilingOpenSwitcher: return "rectangle.3.group"
        case .tilingRetile: return "arrow.clockwise"
        case .tilingRestoreParked: return "arrow.uturn.up.square"
        case .createQuicklink: return "link.badge.plus"
        case .searchQuicklinks: return Quicklink.sfSymbol
        case .importQuicklinks: return "square.and.arrow.down.fill"
        case .exportQuicklinks: return "square.and.arrow.up.fill"
        case .searchSnippets: return "curlybraces"
        case .createSnippet: return "plus.rectangle.on.rectangle.fill"
        case .exportSettings: return "square.and.arrow.up.fill"
        case .importSettings: return "square.and.arrow.down.fill"
        case .importFromRaycast: return "arrow.down.doc.fill"
        case .checkForUpdates: return "arrow.down.circle.fill"
        case .settings: return "gearshape.fill"
        case .about: return "info.circle.fill"
        case .support: return "heart.fill"
        case .quit: return "power"
        }
    }

    var tint: IconTint {
        switch self {
        case .quickAI, .aiChat: return .purple
        case .fixGrammar, .rewrite, .translate, .summarize, .clipboardHistory, .pasteSequentially:
            return .indigo
        case .calculatorHistory, .checkForUpdates: return .green
        case .searchEmoji: return .orange
        case .searchFiles, .openInBrowser, .createQuicklink, .searchQuicklinks, .importQuicklinks,
            .exportQuicklinks:
            return .blue
        case .searchMenuItems, .switchWindows, .switchWindowsBackwards, .runShellCommand,
            .createCustomCommand, .searchCustomCommands:
            return .graphite
        case .openCamera, .settings, .about: return .gray
        case .define, .searchSnippets, .createSnippet: return .brown
        case .joinNextMeeting, .mySchedule, .createEvent, .copyMeetingLink, .openInCalendar, .quit:
            return .red
        case .showNotes, .createNote, .searchNotes: return .yellow
        case .createWindowLayout, .captureWindowLayout, .switchRoom, .createRoom,
            .switchToPreviousRoom, .tidyCurrentRoom,
            .switchWorkspace, .tilingTogglePause, .tilingPreviousWorkspace, .tilingNextWorkspace,
            .tilingPrevWorkspaceStep, .tilingMoveWindowNextWorkspace,
            .tilingMoveWindowPrevWorkspace, .tilingMoveWorkspaceNextDisplay,
            .tilingFocusNextWindow, .tilingFocusPreviousWindow, .tilingFocusLeft,
            .tilingFocusDown, .tilingFocusUp, .tilingFocusRight, .tilingMoveTileLeft,
            .tilingMoveTileDown, .tilingMoveTileUp, .tilingMoveTileRight,
            .tilingToggleSplitAxis, .tilingShrinkTile, .tilingGrowTile, .tilingBalanceSplit,
            .tilingToggleFullscreenLayout, .tilingToggleFloat, .tilingTogglePin,
            .tilingMarkScratchpad, .tilingToggleScratchpad, .tilingOpenSwitcher,
            .tilingRetile, .tilingRestoreParked:
            return .mint
        case .exportSettings, .importSettings, .importFromRaycast: return .cyan
        case .support: return .pink
        }
    }

    /// Exhaustive, so a fifth shipped action cannot reach the launcher without a row here.
    init(_ action: BuiltInQuickAction) {
        switch action {
        case .fixGrammar: self = .fixGrammar
        case .rewrite: self = .rewrite
        case .translate: self = .translate
        case .summarize: self = .summarize
        }
    }

    var builtInQuickAction: BuiltInQuickAction? {
        switch self {
        case .fixGrammar: return .fixGrammar
        case .rewrite: return .rewrite
        case .translate: return .translate
        case .summarize: return .summarize
        default: return nil
        }
    }

    /// Queries this command wins until the user opens a rival more.
    var boostedTerms: Set<String> {
        switch self {
        case .quickAI: ["ai"]
        case .aiChat: ["chat"]
        default: []
        }
    }

    /// Suggested, highest first, until the user's own habits fill the section.
    var suggestionPriority: Int? {
        switch self {
        case .clipboardHistory: 80
        case .searchFiles: 70
        case .mySchedule: 60
        case .searchEmoji: 50
        case .createQuicklink, .createSnippet: 30
        default: nil
        }
    }

    /// Query-driven: the typed text is their input, so they are built where offered, never listed.
    var isQueryDriven: Bool {
        self == .openInBrowser || self == .runShellCommand
    }

    /// A chord carries no query, and none should be able to terminate the app outright.
    var hotKeyAction: HotKeyAction? {
        isQueryDriven || self == .quit ? nil : .command(self)
    }
}
