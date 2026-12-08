// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import AppKit
import SwiftUI

struct TilingRuleEditRequest: Identifiable {
    let id = UUID()
    let rule: TilingRule?
}

/// Ordered first-match-wins Window Rules section + editor panel + default floating utilities disclosure.
struct TilingRulesSection: View {
    let onEdit: (TilingRule?) -> Void

    @Environment(TilingStore.self) private var store
    @State private var showBuiltInFloats = false

    var body: some View {
        Section {
            if store.rules.isEmpty {
                Text("No custom rules yet. Built-in utilities float automatically; all other standard windows tile.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.rules) { rule in
                    HStack(spacing: Theme.Spacing.md) {
                        if let bundleID = rule.bundleID {
                            TilingAppIconView(bundleID: bundleID, size: 20)
                        } else {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                                .frame(width: 20, height: 20)
                                .foregroundStyle(.secondary)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(ruleSummary(rule))
                                .lineLimit(1)
                            Text(rule.action.kindTitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Edit") { onEdit(rule) }
                            .buttonStyle(.borderless)
                        Button(role: .destructive) {
                            store.deleteRule(id: rule.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Delete rule")
                    }
                }
                .onMove { source, destination in
                    store.moveRules(from: source, to: destination)
                }
            }

            Button {
                onEdit(nil)
            } label: {
                SettingsRowTitle(.tilingRules, "Add Window Rule…")
            }

            DisclosureGroup(
                String(localized: "Built-in Floating Utilities (\(TilingDefaultFloatingBundles.all.count))"),
                isExpanded: $showBuiltInFloats
            ) {
                Text(TilingDefaultFloatingBundles.all.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        } header: {
            SettingsSectionHeader(.tilingRules)
        } footer: {
            Text("Rules run top to bottom and the first match wins. Use Always Tile to override a built-in floating utility.")
        }
    }

    private func ruleSummary(_ rule: TilingRule) -> String {
        var parts: [String] = []
        if let bundle = rule.bundleID {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle),
                let name = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleName") as? String
            {
                parts.append(name)
            } else {
                parts.append(bundle)
            }
        }
        if let title = rule.title { parts.append("title = “\(title)”") }
        if let contains = rule.titleContains { parts.append("title contains “\(contains)”") }
        return parts.joined(separator: " · ")
    }
}

struct TilingRuleEditorPanel: View {
    let request: TilingRuleEditRequest
    let onDismiss: () -> Void

    @Environment(TilingStore.self) private var store

    @State private var bundleID: String
    @State private var title: String
    @State private var titleContains: String
    @State private var actionKind: ActionKind
    @State private var workspace: TilingWorkspaceID
    @State private var routeScope: TilingRouteScope
    @State private var validationError: String?

    enum ActionKind: String, CaseIterable, Identifiable {
        case float, pin, tile, route, ignore
        var id: String { rawValue }
        var title: String {
            switch self {
            case .float: String(localized: "Float")
            case .pin: String(localized: "Pin to All Workspaces")
            case .tile: String(localized: "Always Tile")
            case .route: String(localized: "Route to Workspace")
            case .ignore: String(localized: "Ignore (Unmanaged)")
            }
        }
    }

    init(request: TilingRuleEditRequest, onDismiss: @escaping () -> Void) {
        self.request = request
        self.onDismiss = onDismiss
        let existing = request.rule
        _bundleID = State(initialValue: existing?.bundleID ?? "")
        _title = State(initialValue: existing?.title ?? "")
        _titleContains = State(initialValue: existing?.titleContains ?? "")
        switch existing?.action {
        case .pin:
            _actionKind = State(initialValue: .pin)
            _workspace = State(initialValue: TilingWorkspaceID.number(1)!)
            _routeScope = State(initialValue: .first)
        case .tile:
            _actionKind = State(initialValue: .tile)
            _workspace = State(initialValue: TilingWorkspaceID.number(1)!)
            _routeScope = State(initialValue: .first)
        case .ignore:
            _actionKind = State(initialValue: .ignore)
            _workspace = State(initialValue: TilingWorkspaceID.number(1)!)
            _routeScope = State(initialValue: .first)
        case .route(let ws, let scope):
            _actionKind = State(initialValue: .route)
            _workspace = State(initialValue: ws)
            _routeScope = State(initialValue: scope)
        case .float, nil:
            _actionKind = State(initialValue: .float)
            _workspace = State(initialValue: TilingWorkspaceID.number(1)!)
            _routeScope = State(initialValue: .first)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsEditorHeader(
                title: request.rule == nil ? "New Window Rule" : "Edit Window Rule",
                subtitle: "Match by application bundle ID, exact title, or title substring.")

            Form {
                Section("Match") {
                    HStack {
                        TextField("Bundle ID (e.g. com.apple.Safari)", text: $bundleID)
                        Menu("Running Apps") {
                            ForEach(runningAppChoices, id: \.bundleID) { app in
                                Button(app.name) { bundleID = app.bundleID }
                            }
                        }
                        .fixedSize()
                    }
                    TextField("Exact window title (optional)", text: $title)
                    TextField("Window title contains (optional, case-insensitive)", text: $titleContains)
                }

                Section("Action") {
                    Picker("Action", selection: $actionKind) {
                        ForEach(ActionKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }

                    if actionKind == .route {
                        Picker("Workspace", selection: $workspace) {
                            ForEach(TilingWorkspaceID.allPossible) { ws in
                                Text("Workspace \(ws.rawValue)").tag(ws)
                            }
                        }
                        Picker("Apply to", selection: $routeScope) {
                            ForEach(TilingRouteScope.allCases) { scope in
                                Text(scope.title).tag(scope)
                            }
                        }
                    }
                }

                if let validationError {
                    Text(validationError)
                        .foregroundStyle(.red)
                        .font(.caption)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onDismiss)
                    .keyboardShortcut(.escape, modifiers: [])
                Button("Save", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: [.command])
            }
            .padding(Theme.Spacing.xl)
        }
        .frame(width: 480, height: 420)
    }

    private var runningAppChoices: [(name: String, bundleID: String)] {
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> (String, String)? in
                guard let bundle = app.bundleIdentifier, seen.insert(bundle).inserted else { return nil }
                return (app.localizedName ?? bundle, bundle)
            }
            .sorted { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
    }

    private func save() {
        let action: TilingRuleAction
        switch actionKind {
        case .float: action = .float
        case .pin: action = .pin
        case .tile: action = .tile
        case .ignore: action = .ignore
        case .route: action = .route(workspace: workspace, scope: routeScope)
        }
        let candidate = TilingRule(
            id: request.rule?.id ?? UUID(),
            bundleID: bundleID,
            title: title,
            titleContains: titleContains,
            action: action)
        guard candidate.isValid else {
            validationError = String(localized: "Specify at least a Bundle ID, Title, or Title Contains filter.")
            return
        }
        if request.rule == nil {
            store.addRule(candidate)
        } else {
            store.updateRule(candidate)
        }
        onDismiss()
    }
}
