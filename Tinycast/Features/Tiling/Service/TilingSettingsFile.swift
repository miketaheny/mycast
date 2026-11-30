// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import Foundation

/// Serializes tiling rules, workspace assignments, and order to/from `settings.json`.
@MainActor
struct TilingSettingsFile {
    let store: TilingStore

    func rulesBinding(for key: SettingsFileKey) -> SettingsFileBinding {
        SettingsFileBinding(
            key,
            read: {
                .array(store.rules.map(Self.encodeRule))
            },
            write: { json in
                guard let items = json.items else { return [.invalidValue(key)] }
                var decoded: [TilingRule] = []
                var issues: [SettingsFileIssue] = []
                for item in items {
                    if let rule = Self.decodeRule(item), rule.isValid {
                        decoded.append(rule)
                    } else {
                        issues.append(.invalidEntry(key, String(localized: "Skipped an invalid tiling rule")))
                    }
                }
                var payload = store.payload
                payload.rules = decoded
                store.replace(with: payload)
                return issues
            })
    }

    func assignmentsBinding(for key: SettingsFileKey) -> SettingsFileBinding {
        SettingsFileBinding(
            key,
            read: {
                .array(
                    store.assignments.map { entry in
                        .object([
                            "workspace": .string(entry.workspace.rawValue),
                            "monitor": .string(entry.monitor.rawValue)
                        ])
                    })
            },
            write: { json in
                guard let items = json.items else { return [.invalidValue(key)] }
                var decoded: [TilingWorkspaceAssignment] = []
                var issues: [SettingsFileIssue] = []
                for item in items {
                    guard let wsRaw = item["workspace"]?.string,
                        let ws = TilingWorkspaceID(rawValue: wsRaw),
                        let monRaw = item["monitor"]?.string,
                        !monRaw.isEmpty
                    else {
                        issues.append(.invalidEntry(key, String(localized: "Skipped an invalid workspace assignment")))
                        continue
                    }
                    decoded.append(
                        TilingWorkspaceAssignment(
                            workspace: ws, monitor: TilingDisplaySelector(rawValue: monRaw)))
                }
                var payload = store.payload
                payload.assignments = decoded
                store.replace(with: payload)
                return issues
            })
    }

    func workspaceOrderBinding(for key: SettingsFileKey) -> SettingsFileBinding {
        SettingsFileBinding(
            key,
            read: {
                .array(store.workspaceOrder.map { .string($0.rawValue) })
            },
            write: { json in
                guard let items = json.items else { return [.invalidValue(key)] }
                var parsed: [TilingWorkspaceID] = []
                for item in items {
                    if let raw = item.string, let id = TilingWorkspaceID(rawValue: raw) {
                        parsed.append(id)
                    } else if let num = item.int, let id = TilingWorkspaceID.number(num) {
                        parsed.append(id)
                    }
                }
                store.setWorkspaceOrder(parsed)
                return []
            })
    }

    private static func encodeRule(_ rule: TilingRule) -> SettingsFileJSON {
        var members: [SettingsFileJSON.Member] = []
        if let bundleID = rule.bundleID {
            members.append(.init(key: "bundleID", value: .string(bundleID)))
        }
        if let title = rule.title {
            members.append(.init(key: "title", value: .string(title)))
        }
        if let titleContains = rule.titleContains {
            members.append(.init(key: "titleContains", value: .string(titleContains)))
        }
        switch rule.action {
        case .float:
            members.append(.init(key: "action", value: .string("float")))
        case .pin:
            members.append(.init(key: "action", value: .string("pin")))
        case .tile:
            members.append(.init(key: "action", value: .string("tile")))
        case .ignore:
            members.append(.init(key: "action", value: .string("ignore")))
        case .route(let ws, let scope):
            members.append(.init(key: "action", value: .string("route")))
            members.append(.init(key: "workspace", value: .string(ws.rawValue)))
            if scope == .all {
                members.append(.init(key: "windows", value: .string("all")))
            }
        }
        return .object(members)
    }

    private static func decodeRule(_ json: SettingsFileJSON) -> TilingRule? {
        guard let actionRaw = json["action"]?.string else { return nil }
        let bundleID = json["bundleID"]?.string
        let title = json["title"]?.string
        let titleContains = json["titleContains"]?.string
        let action: TilingRuleAction
        switch actionRaw.lowercased() {
        case "float": action = .float
        case "pin": action = .pin
        case "tile": action = .tile
        case "ignore": action = .ignore
        case "route":
            guard let wsRaw = json["workspace"]?.string,
                let ws = TilingWorkspaceID(rawValue: wsRaw)
            else { return nil }
            let scope: TilingRouteScope = json["windows"]?.string == "all" ? .all : .first
            action = .route(workspace: ws, scope: scope)
        default: return nil
        }
        return TilingRule(bundleID: bundleID, title: title, titleContains: titleContains, action: action)
    }
}
