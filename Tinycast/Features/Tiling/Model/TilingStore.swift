// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import Foundation

/// Persists user-authored tiling rules, workspace display assignments, named workspaces, and order.
@MainActor
@Observable
final class TilingStore {
    struct Payload: Codable, Equatable, Sendable {
        var rules: [TilingRule] = []
        var assignments: [TilingWorkspaceAssignment] = []
        var namedWorkspaces: [TilingWorkspaceID] = []
        var workspaceOrder: [TilingWorkspaceID] = []
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let storageKey: String

    private(set) var rules: [TilingRule] = []
    private(set) var assignments: [TilingWorkspaceAssignment] = []
    private(set) var namedWorkspaces: [TilingWorkspaceID] = []
    private(set) var workspaceOrder: [TilingWorkspaceID] = []

    init(defaults: UserDefaults = .standard, storageKey: String = "tilingConfiguration") {
        self.defaults = defaults
        self.storageKey = storageKey
        load()
    }

    var payload: Payload {
        Payload(
            rules: rules, assignments: assignments,
            namedWorkspaces: namedWorkspaces, workspaceOrder: workspaceOrder)
    }

    func replace(with payload: Payload) {
        rules = payload.rules.filter(\.isValid)
        assignments = deduplicatedAssignments(payload.assignments)
        namedWorkspaces = Array(Set(payload.namedWorkspaces.filter(\.isNamed))).sorted()
        workspaceOrder = deduplicatedWorkspaces(payload.workspaceOrder)
        save()
    }

    // MARK: - Rules

    func addRule(_ rule: TilingRule) {
        guard rule.isValid else { return }
        rules.append(rule)
        if case .route(let ws, _) = rule.action, ws.isNamed, !namedWorkspaces.contains(ws) {
            namedWorkspaces.append(ws)
            namedWorkspaces.sort()
        }
        save()
    }

    func updateRule(_ rule: TilingRule) {
        guard rule.isValid, let index = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        rules[index] = rule
        if case .route(let ws, _) = rule.action, ws.isNamed, !namedWorkspaces.contains(ws) {
            namedWorkspaces.append(ws)
            namedWorkspaces.sort()
        }
        save()
    }

    func deleteRule(id: UUID) {
        rules.removeAll { $0.id == id }
        save()
    }

    func moveRules(from source: IndexSet, to destination: Int) {
        let items = source.sorted().map { rules[$0] }
        for index in source.sorted(by: >) { rules.remove(at: index) }
        let removedBefore = source.filter { $0 < destination }.count
        let insertIndex = max(0, min(rules.count, destination - removedBefore))
        rules.insert(contentsOf: items, at: insertIndex)
        save()
    }

    // MARK: - Workspaces

    func setAssignment(_ selector: TilingDisplaySelector?, for workspace: TilingWorkspaceID) {
        assignments.removeAll { $0.workspace == workspace }
        if let selector, selector != workspace.defaultDisplaySelector {
            assignments.append(TilingWorkspaceAssignment(workspace: workspace, monitor: selector))
            assignments.sort { $0.workspace < $1.workspace }
        }
        save()
    }

    func selector(for workspace: TilingWorkspaceID) -> TilingDisplaySelector {
        assignments.first(where: { $0.workspace == workspace })?.monitor
            ?? workspace.defaultDisplaySelector
    }

    func addNamedWorkspace(_ workspace: TilingWorkspaceID) {
        guard workspace.isNamed, !namedWorkspaces.contains(workspace) else { return }
        namedWorkspaces.append(workspace)
        namedWorkspaces.sort()
        save()
    }

    func removeNamedWorkspace(_ workspace: TilingWorkspaceID) {
        namedWorkspaces.removeAll { $0 == workspace }
        assignments.removeAll { $0.workspace == workspace }
        workspaceOrder.removeAll { $0 == workspace }
        save()
    }

    func setWorkspaceOrder(_ order: [TilingWorkspaceID]) {
        workspaceOrder = deduplicatedWorkspaces(order)
        save()
    }

    var allEnabledWorkspaces: [TilingWorkspaceID] {
        var set = Set(TilingWorkspaceID.numbered)
        for ws in namedWorkspaces { set.insert(ws) }
        for assignment in assignments { set.insert(assignment.workspace) }
        for rule in rules {
            if case .route(let ws, _) = rule.action { set.insert(ws) }
        }
        return TilingWorkspaceID.ordered(Array(set), customOrder: workspaceOrder)
    }

    private func deduplicatedAssignments(
        _ input: [TilingWorkspaceAssignment]
    ) -> [TilingWorkspaceAssignment] {
        var seen = Set<TilingWorkspaceID>()
        var kept: [TilingWorkspaceAssignment] = []
        for entry in input where seen.insert(entry.workspace).inserted {
            kept.append(entry)
        }
        return kept.sorted { $0.workspace < $1.workspace }
    }

    private func deduplicatedWorkspaces(_ input: [TilingWorkspaceID]) -> [TilingWorkspaceID] {
        var seen = Set<TilingWorkspaceID>()
        return input.filter { seen.insert($0).inserted }
    }

    func reload() {
        let previous = payload
        guard let data = defaults.data(forKey: storageKey),
            let decoded = try? JSONDecoder().decode(Payload.self, from: data)
        else { return }
        let next = Payload(
            rules: decoded.rules.filter(\.isValid),
            assignments: deduplicatedAssignments(decoded.assignments),
            namedWorkspaces: Array(Set(decoded.namedWorkspaces.filter(\.isNamed))).sorted(),
            workspaceOrder: deduplicatedWorkspaces(decoded.workspaceOrder))
        guard next != previous else { return }
        rules = next.rules
        assignments = next.assignments
        namedWorkspaces = next.namedWorkspaces
        workspaceOrder = next.workspaceOrder
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
            let decoded = try? JSONDecoder().decode(Payload.self, from: data)
        else { return }
        rules = decoded.rules.filter(\.isValid)
        assignments = deduplicatedAssignments(decoded.assignments)
        namedWorkspaces = Array(Set(decoded.namedWorkspaces.filter(\.isNamed))).sorted()
        workspaceOrder = deduplicatedWorkspaces(decoded.workspaceOrder)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(payload) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
