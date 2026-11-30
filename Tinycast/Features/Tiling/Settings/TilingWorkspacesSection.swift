// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import SwiftUI

/// Settings section for assigning numbered (1-10) and opt-in named (A-Z) workspaces to displays.
struct TilingWorkspacesSection: View {
    @Environment(TilingStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @State private var displays: [TilingDisplay] = []
    @State private var letterToAdd: String = "A"
    @State private var orderText: String = ""
    @State private var orderError: String?

    var body: some View {
        let availableLetters = TilingWorkspaceID.named.filter { !store.namedWorkspaces.contains($0) }
        return Section {
            ForEach(store.allEnabledWorkspaces) { workspace in
                workspaceRow(workspace)
            }

            if !availableLetters.isEmpty {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.sm) {
                        Picker("Named workspace", selection: $letterToAdd) {
                            ForEach(availableLetters) { letter in
                                Text(letter.rawValue).tag(letter.rawValue)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        Button("Add") {
                            if let id = TilingWorkspaceID.letter(letterToAdd) {
                                store.addNamedWorkspace(id)
                                if let next = TilingWorkspaceID.named.first(where: { !store.namedWorkspaces.contains($0) }) {
                                    letterToAdd = next.rawValue
                                }
                            }
                        }
                    }
                } label: {
                    SettingsRowTitle(.tilingWorkspaces, "Add named workspace (A–Z)")
                    Text("Opt-in letter workspaces can be routed, assigned to displays, and bound to shortcuts.")
                }
            }

            LabeledContent {
                HStack(spacing: Theme.Spacing.sm) {
                    TextField("1 2 3 4 5 Q W E", text: $orderText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 190)
                        .onSubmit(commitWorkspaceOrder)
                    Button("Apply") { commitWorkspaceOrder() }
                }
            } label: {
                SettingsRowTitle(.tilingWorkspaces, "Workspace order")
                Text(orderError ?? String(localized: "Sets the order used by the HUD, menu bar, and swipes."))
                    .foregroundStyle(orderError == nil ? Color.secondary : Color.red)
            }
        } header: {
            SettingsSectionHeader(.tilingWorkspaces)
        } footer: {
            Text("Workspaces 1–5 default to Main and 6–10 to Secondary. Missing displays fall back to Main while keeping their saved assignments.")
        }
        .onAppear {
            displays = TilingDisplay.physicallyOrdered(TilingWindowSnapshot.displays())
            orderText = store.workspaceOrder.map(\.rawValue).joined(separator: " ")
            if let next = TilingWorkspaceID.named.first(where: { !store.namedWorkspaces.contains($0) }) {
                letterToAdd = next.rawValue
            }
        }
    }

    private func workspaceRow(_ workspace: TilingWorkspaceID) -> some View {
        let currentSelector = store.selector(for: workspace)
        let choices = displayChoices(including: currentSelector)
        return LabeledContent {
            HStack(spacing: Theme.Spacing.sm) {
                Picker(
                    "Display for workspace \(workspace.rawValue)",
                    selection: Binding(
                        get: { currentSelector },
                        set: { store.setAssignment($0, for: workspace) })
                ) {
                    ForEach(choices, id: \.selector) { choice in
                        Text(choice.label).tag(choice.selector)
                    }
                }
                .labelsHidden()
                .fixedSize()

                if workspace.isNamed {
                    Button(role: .destructive) {
                        store.removeNamedWorkspace(workspace)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("Remove named workspace")
                }
            }
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Text(workspace.rawValue)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .frame(width: 22, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous)
                            .fill(Theme.Colors.controlSurface))
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Workspace \(workspace.rawValue)"))
                    if currentSelector != workspace.defaultDisplaySelector {
                        Text(String(localized: "Default: \(defaultLabel(for: workspace.defaultDisplaySelector))"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private struct DisplayChoice: Hashable {
        var selector: TilingDisplaySelector
        var label: String
    }

    private func displayChoices(including current: TilingDisplaySelector) -> [DisplayChoice] {
        let labels = TilingDisplay.labels(
            for: displays, physicalDisambiguation: settings.tilingPhysicalDisplayOrder)
        var choices: [DisplayChoice] = [
            DisplayChoice(selector: .main, label: String(localized: "Main Display")),
            DisplayChoice(selector: .secondary, label: String(localized: "Secondary Display"))
        ]
        for display in displays where !display.isMain {
            let selector = TilingDisplaySelector.uuid(display.uuid)
            let label = labels[display.uuid] ?? display.name
            choices.append(DisplayChoice(selector: selector, label: label))
        }
        if !choices.contains(where: { $0.selector == current }) {
            choices.append(
                DisplayChoice(
                    selector: current,
                    label: String(localized: "Disconnected Display (\(current.rawValue))")))
        }
        return choices
    }

    private func defaultLabel(for selector: TilingDisplaySelector) -> String {
        switch selector {
        case .main: String(localized: "Main")
        case .secondary: String(localized: "Secondary")
        default: selector.rawValue
        }
    }

    private func commitWorkspaceOrder() {
        let tokens = orderText
            .split { $0.isWhitespace || $0 == "," }
            .map(String.init)
        var parsed: [TilingWorkspaceID] = []
        for token in tokens {
            guard let id = TilingWorkspaceID(rawValue: token) else {
                orderError = String(localized: "Unknown workspace “\(token)”. Use 1–10 or A–Z.")
                return
            }
            if !parsed.contains(id) { parsed.append(id) }
        }
        orderError = nil
        store.setWorkspaceOrder(parsed)
        orderText = parsed.map(\.rawValue).joined(separator: " ")
    }
}
