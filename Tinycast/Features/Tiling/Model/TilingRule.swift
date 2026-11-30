// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import Foundation

/// Whether a bundle-level route rule moves only the app's first window or every new window.
enum TilingRouteScope: String, CaseIterable, Identifiable, Codable, Sendable {
    case first
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .first: String(localized: "First window only")
        case .all: String(localized: "Every new window")
        }
    }
}

/// What a matching window rule instructs the tiling engine to do.
enum TilingRuleAction: Hashable, Codable, Sendable {
    case float
    case pin
    case tile
    case route(workspace: TilingWorkspaceID, scope: TilingRouteScope)
    case ignore

    var kindTitle: String {
        switch self {
        case .float: String(localized: "Float")
        case .pin: String(localized: "Pin to All Workspaces")
        case .tile: String(localized: "Always Tile")
        case .route(let workspace, _): String(localized: "Route to Workspace \(workspace.rawValue)")
        case .ignore: String(localized: "Ignore")
        }
    }
}

/// Ordered first-match-wins rule matching bundle ID, exact title, and/or title substring.
struct TilingRule: Identifiable, Hashable, Codable, Sendable {
    var id: UUID
    var bundleID: String?
    var title: String?
    var titleContains: String?
    var action: TilingRuleAction

    init(
        id: UUID = UUID(), bundleID: String? = nil, title: String? = nil,
        titleContains: String? = nil, action: TilingRuleAction
    ) {
        self.id = id
        self.bundleID = Self.normalizedOptional(bundleID)
        self.title = Self.normalizedOptional(title)
        self.titleContains = Self.normalizedOptional(titleContains)
        self.action = action
    }

    var isValid: Bool {
        bundleID != nil || title != nil || titleContains != nil
    }

    var hasTitleMatcher: Bool {
        title != nil || titleContains != nil
    }

    func matches(bundleID candidateBundleID: String, title candidateTitle: String) -> Bool {
        guard isValid else { return false }
        if let expectedBundle = bundleID,
            expectedBundle.caseInsensitiveCompare(candidateBundleID) != .orderedSame
        {
            return false
        }
        if let expectedTitle = title, expectedTitle != candidateTitle {
            return false
        }
        if let needle = titleContains,
            candidateTitle.range(of: needle, options: .caseInsensitive) == nil
        {
            return false
        }
        return true
    }

    private static func normalizedOptional(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty
        else { return nil }
        return trimmed
    }
}

/// Built-in small utility, note, and password apps that float at their native size by default.
enum TilingDefaultFloatingBundles {
    static let all: [String] = [
        "com.apple.Stickies",
        "com.apple.calculator",
        "com.apple.Dictionary",
        "com.apple.clock",
        "com.apple.weather",
        "com.apple.systempreferences",
        "com.apple.Passwords",
        "com.apple.PhotoBooth",
        "com.apple.VoiceMemos",
        "com.apple.DigitalColorMeter",
        "com.apple.archiveutility",
        "com.apple.keychainaccess",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.raycast.macos",
        "com.runningwithcrayons.Alfred",
        "pl.maketheweb.cleanshotx",
        "anomaly.hex",
        "com.kitlangton.hex2"
    ]

    static func floatsByDefault(_ bundleID: String) -> Bool {
        all.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }
}

/// Effective disposition decided by user rules layered over built-in defaults.
struct TilingWindowDisposition: Equatable, Sendable {
    enum Management: Equatable, Sendable {
        case tile
        case float
        case pin
        case ignore
    }

    var management: Management
    var routedWorkspace: TilingWorkspaceID?
    var routeScope: TilingRouteScope
    var matchedRuleID: UUID?
    var overridesResizable: Bool
}

enum TilingRuleEngine {
    static func evaluate(
        bundleID: String, title: String, isResizable: Bool, isDialog: Bool,
        rules: [TilingRule]
    ) -> TilingWindowDisposition {
        let defaultFloats =
            isDialog || !isResizable || TilingDefaultFloatingBundles.floatsByDefault(bundleID)

        if let rule = rules.first(where: { $0.matches(bundleID: bundleID, title: title) }) {
            switch rule.action {
            case .ignore:
                return TilingWindowDisposition(
                    management: .ignore, routedWorkspace: nil, routeScope: .first,
                    matchedRuleID: rule.id, overridesResizable: false)
            case .float:
                return TilingWindowDisposition(
                    management: .float, routedWorkspace: nil, routeScope: .first,
                    matchedRuleID: rule.id, overridesResizable: false)
            case .pin:
                return TilingWindowDisposition(
                    management: .pin, routedWorkspace: nil, routeScope: .first,
                    matchedRuleID: rule.id, overridesResizable: false)
            case .tile:
                return TilingWindowDisposition(
                    management: .tile, routedWorkspace: nil, routeScope: .first,
                    matchedRuleID: rule.id, overridesResizable: true)
            case .route(let workspace, let scope):
                let effectiveScope: TilingRouteScope = rule.hasTitleMatcher ? .all : scope
                return TilingWindowDisposition(
                    management: defaultFloats ? .float : .tile,
                    routedWorkspace: workspace,
                    routeScope: effectiveScope,
                    matchedRuleID: rule.id,
                    overridesResizable: false)
            }
        }

        return TilingWindowDisposition(
            management: defaultFloats ? .float : .tile,
            routedWorkspace: nil,
            routeScope: .first,
            matchedRuleID: nil,
            overridesResizable: false)
    }
}
