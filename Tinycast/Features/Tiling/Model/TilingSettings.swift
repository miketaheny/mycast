// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import CoreGraphics
import Foundation

/// How newly opened tiled windows split the active workspace.
enum TilingLayoutMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case dwindle
    case columns

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dwindle: String(localized: "Dwindle")
        case .columns: String(localized: "Columns")
        }
    }

    var detail: String {
        switch self {
        case .dwindle:
            String(localized: "Splits the focused tile along its longer side.")
        case .columns:
            String(localized: "Adds new windows as equal side-by-side siblings.")
        }
    }
}

/// Visual style of the non-activating Workspace HUD capsule.
enum TilingHUDStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case icons
    case layouts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .icons: String(localized: "Icons")
        case .layouts: String(localized: "Layouts")
        }
    }
}

/// Screen edge where the Workspace HUD capsule appears.
enum TilingHUDPosition: String, CaseIterable, Identifiable, Codable, Sendable {
    case bottom
    case top

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bottom: String(localized: "Bottom")
        case .top: String(localized: "Top")
        }
    }
}

/// Appearance of the independent Tiling menu bar status item.
enum TilingMenuBarStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case full
    case compact
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .full: String(localized: "Full (All Displays)")
        case .compact: String(localized: "Compact (Focused)")
        case .off: String(localized: "Off")
        }
    }
}

/// Whether explicit keyboard workspace/focus commands warp the pointer.
enum TilingMouseFollowsFocus: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case display
    case window

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .display: String(localized: "Across Displays")
        case .window: String(localized: "Every Window")
        }
    }
}

/// Horizontal trackpad gesture for stepping through occupied workspaces.
enum TilingTrackpadSwipe: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case threeFinger
    case fourFinger

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .threeFinger: String(localized: "3-Finger Swipe")
        case .fourFinger: String(localized: "4-Finger Swipe")
        }
    }

    var fingerCount: Int {
        switch self {
        case .off: 0
        case .threeFinger: 3
        case .fourFinger: 4
        }
    }
}

/// Base modifier used by the Tiling shortcut preset and Window Overlay hold.
enum TilingBaseModifier: String, CaseIterable, Identifiable, Codable, Sendable {
    case option
    case controlOption
    case controlOptionCommand

    var id: String { rawValue }

    var title: String {
        switch self {
        case .option: "⌥ Option"
        case .controlOption: "⌃⌥ Control + Option"
        case .controlOptionCommand: "⌃⌥⌘ Control + Option + Command"
        }
    }

    var symbols: String {
        switch self {
        case .option: "⌥"
        case .controlOption: "⌃⌥"
        case .controlOptionCommand: "⌃⌥⌘"
        }
    }

    /// Plain Option shortcuts pause during macOS Secure Input; Control/Command chords stay active.
    var worksDuringSecureInput: Bool {
        self != .option
    }
}

/// Which display a workspace prefers to live on.
enum TilingDisplaySelector: Hashable, Codable, Sendable {
    case main
    case secondary
    case uuid(String)
    case name(String)

    var rawValue: String {
        switch self {
        case .main: "main"
        case .secondary: "secondary"
        case .uuid(let value): "uuid:" + value.lowercased()
        case .name(let value): "name:" + value
        }
    }

    init(rawValue: String) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed.lowercased() {
        case "main", "": self = .main
        case "secondary": self = .secondary
        default:
            if trimmed.lowercased().hasPrefix("uuid:") {
                self = .uuid(String(trimmed.dropFirst(5)).lowercased())
            } else if trimmed.lowercased().hasPrefix("name:") {
                self = .name(String(trimmed.dropFirst(5)))
            } else if UUID(uuidString: trimmed) != nil {
                self = .uuid(trimmed.lowercased())
            } else {
                self = .name(trimmed)
            }
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Persisted display preference for a workspace.
struct TilingWorkspaceAssignment: Hashable, Codable, Sendable, Identifiable {
    var workspace: TilingWorkspaceID
    var monitor: TilingDisplaySelector

    var id: TilingWorkspaceID { workspace }
}

/// Inner gap, outer screen-edge padding, per-edge overrides, and lone-window caps.
struct TilingSpacing: Equatable, Codable, Sendable {
    static let innerRange: ClosedRange<Int> = 0...48
    static let outerRange: ClosedRange<Int> = 0...128
    static let singleWindowCapRange: ClosedRange<Int> = 320...16384
    static let minimumTiledArea = CGSize(width: 320, height: 240)

    var inner: Int
    var outer: Int
    var top: Int?
    var bottom: Int?
    var left: Int?
    var right: Int?
    var singleWindowMaxWidth: Int
    var singleWindowMaxHeight: Int

    static let zero = TilingSpacing(
        inner: 0, outer: 0, top: nil, bottom: nil, left: nil, right: nil,
        singleWindowMaxWidth: 0, singleWindowMaxHeight: 0)

    var resolvedTop: Int { Self.clampOuter(top ?? outer) }
    var resolvedBottom: Int { Self.clampOuter(bottom ?? outer) }
    var resolvedLeft: Int { Self.clampOuter(left ?? outer) }
    var resolvedRight: Int { Self.clampOuter(right ?? outer) }
    var resolvedInner: Int { Self.clampInner(inner) }

    var resolvedSingleWindowMaxWidth: CGFloat? {
        singleWindowMaxWidth >= Self.singleWindowCapRange.lowerBound
            ? CGFloat(min(singleWindowMaxWidth, Self.singleWindowCapRange.upperBound)) : nil
    }

    var resolvedSingleWindowMaxHeight: CGFloat? {
        singleWindowMaxHeight >= Self.singleWindowCapRange.lowerBound
            ? CGFloat(min(singleWindowMaxHeight, Self.singleWindowCapRange.upperBound)) : nil
    }

    func sanitized() -> TilingSpacing {
        TilingSpacing(
            inner: Self.clampInner(inner),
            outer: Self.clampOuter(outer),
            top: top.map(Self.clampOuter),
            bottom: bottom.map(Self.clampOuter),
            left: left.map(Self.clampOuter),
            right: right.map(Self.clampOuter),
            singleWindowMaxWidth: Self.clampSingleCap(singleWindowMaxWidth),
            singleWindowMaxHeight: Self.clampSingleCap(singleWindowMaxHeight))
    }

    /// Computes the padded tiled canvas, giving way symmetrically before dropping below 320x240.
    func paddedRect(in visibleFrame: CGRect) -> CGRect {
        let minW = Self.minimumTiledArea.width
        let minH = Self.minimumTiledArea.height
        var padLeft = CGFloat(resolvedLeft)
        var padRight = CGFloat(resolvedRight)
        var padTop = CGFloat(resolvedTop)
        var padBottom = CGFloat(resolvedBottom)

        let availW = max(0, visibleFrame.width - minW)
        if padLeft + padRight > availW, padLeft + padRight > 0 {
            let scale = availW / (padLeft + padRight)
            padLeft = (padLeft * scale).rounded(.down)
            padRight = (padRight * scale).rounded(.down)
        }

        let availH = max(0, visibleFrame.height - minH)
        if padTop + padBottom > availH, padTop + padBottom > 0 {
            let scale = availH / (padTop + padBottom)
            padTop = (padTop * scale).rounded(.down)
            padBottom = (padBottom * scale).rounded(.down)
        }

        return CGRect(
            x: visibleFrame.minX + padLeft,
            y: visibleFrame.minY + padTop,
            width: max(1, visibleFrame.width - padLeft - padRight),
            height: max(1, visibleFrame.height - padTop - padBottom))
    }

    /// Applies single-window max width/height centering inside the padded area.
    func singleWindowFrame(in visibleFrame: CGRect) -> CGRect {
        let padded = paddedRect(in: visibleFrame)
        let width: CGFloat
        if let cap = resolvedSingleWindowMaxWidth, padded.width > cap {
            width = cap
        } else {
            width = padded.width
        }
        let height: CGFloat
        if let cap = resolvedSingleWindowMaxHeight, padded.height > cap {
            height = cap
        } else {
            height = padded.height
        }
        let x = padded.minX + ((padded.width - width) / 2).rounded()
        let y = padded.minY + ((padded.height - height) / 2).rounded()
        return CGRect(x: x, y: y, width: width, height: height)
    }

    static func clampInner(_ value: Int) -> Int {
        min(max(value, innerRange.lowerBound), innerRange.upperBound)
    }

    static func clampOuter(_ value: Int) -> Int {
        min(max(value, outerRange.lowerBound), outerRange.upperBound)
    }

    static func clampSingleCap(_ value: Int) -> Int {
        guard value > 0 else { return 0 }
        return min(max(value, singleWindowCapRange.lowerBound), singleWindowCapRange.upperBound)
    }
}

extension TilingWorkspaceID {
    var defaultDisplaySelector: TilingDisplaySelector {
        switch storage {
        case .number(let value) where value >= 6 && value <= 10: .secondary
        default: .main
        }
    }
}
