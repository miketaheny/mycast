// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import SwiftUI

/// Live health, Secure Input, parked-window count, and title-free arrangement journal ("doctor").
struct TilingDiagnosticsSheet: View {
    let onDismiss: () -> Void

    @Environment(AppCore.self) private var core
    @State private var report: TilingDiagnosticsReport?

    var body: some View {
        VStack(spacing: 0) {
            SettingsEditorHeader(
                title: "Tiling Diagnostics & Activity",
                subtitle: "Live tiling health, Secure Input status, and title-free arrangement history.")

            if let report {
                Form {
                    Section("Live Status") {
                        LabeledContent("Status") {
                            Text(
                                report.isPaused
                                    ? (report.pauseReason ?? String(localized: "Paused"))
                                    : String(localized: "Active"))
                        }
                        LabeledContent("Accessibility") {
                            Text(report.accessibilityTrusted ? String(localized: "Granted") : String(localized: "Missing"))
                                .foregroundStyle(report.accessibilityTrusted ? .green : .orange)
                        }
                        LabeledContent("Secure Input") {
                            if report.secureInputActive {
                                Text(report.secureInputHolder.map { String(localized: "Active (\($0))") }
                                    ?? String(localized: "Active"))
                                    .foregroundStyle(.orange)
                            } else {
                                Text("Off")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        LabeledContent("Managed Windows") {
                            Text(
                                String(
                                    localized: "\(report.managedWindowCount) tiled · \(report.floatingWindowCount) floating · \(report.pinnedWindowCount) pinned · \(report.scratchpadWindowCount) scratchpad"))
                                .monospacedDigit()
                        }
                        LabeledContent("Parked Recovery Ledger") {
                            Text(verbatim: "\(report.parkedLedgerCount)")
                                .monospacedDigit()
                        }
                    }

                    Section("Last 24 Hours") {
                        LabeledContent("Starts / Clean Stops") {
                            Text(verbatim: "\(report.startsLast24h) / \(report.cleanStopsLast24h)")
                                .monospacedDigit()
                        }
                        LabeledContent("Placement Recalls") {
                            Text(verbatim: "\(report.recallsLast24h)").monospacedDigit()
                        }
                        LabeledContent("Parked Restorations") {
                            Text(verbatim: "\(report.restorationsLast24h)").monospacedDigit()
                        }
                        LabeledContent("Anomalies / Rollbacks") {
                            Text(verbatim: "\(report.anomaliesLast24h)")
                                .monospacedDigit()
                                .foregroundStyle(report.anomaliesLast24h > 0 ? .orange : .secondary)
                        }
                    }

                    Section("Recent Activity (Title-Free)") {
                        if report.recentEvents.isEmpty {
                            Text("No arrangement events recorded yet.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(report.recentEvents) { event in
                                HStack {
                                    Text(event.kind.rawValue)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 120, alignment: .leading)
                                    Text(event.summary)
                                        .font(.caption.monospaced())
                                        .lineLimit(1)
                                    Spacer()
                                    Text(event.timestamp, style: .time)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                }
                .formStyle(.grouped)
            }

            HStack {
                Button("Mark Arrangement Wrong") {
                    core.tilingCoordinator.markArrangementWrong()
                    refresh()
                }
                Button("Restore Parked Windows") {
                    core.tilingCoordinator.restoreAllParkedWindows(showConfirmation: true)
                    refresh()
                }
                Spacer()
                Button("Refresh", action: refresh)
                Button("Done", action: onDismiss)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(Theme.Spacing.xl)
        }
        .frame(width: 560, height: 500)
        .onAppear(perform: refresh)
    }

    private func refresh() {
        report = core.tilingCoordinator.diagnosticsReport()
    }
}
