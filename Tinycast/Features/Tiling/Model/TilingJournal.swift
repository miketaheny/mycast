// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import Foundation

/// Title-free arrangement journal and diagnostics summary ("doctor") for tiling health.
struct TilingJournalEvent: Identifiable, Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case started
        case paused
        case resumed
        case stopped
        case switchedWorkspace
        case movedWindow
        case recalledPlacement
        case restoredParked
        case rollback
        case anomaly
        case userMarkedWrong
    }

    var id: UUID
    var timestamp: Date
    var kind: Kind
    /// Bundle IDs, workspace IDs, counts — never window titles.
    var summary: String

    init(id: UUID = UUID(), timestamp: Date, kind: Kind, summary: String) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.summary = summary
    }
}

struct TilingDiagnosticsReport: Equatable, Sendable {
    var generatedAt: Date
    var isEnabled: Bool
    var isPaused: Bool
    var pauseReason: String?
    var accessibilityTrusted: Bool
    var secureInputActive: Bool
    var secureInputHolder: String?
    var managedWindowCount: Int
    var floatingWindowCount: Int
    var pinnedWindowCount: Int
    var scratchpadWindowCount: Int
    var parkedLedgerCount: Int
    var activeWorkspacesByDisplay: [String: TilingWorkspaceID]
    var startsLast24h: Int
    var cleanStopsLast24h: Int
    var recallsLast24h: Int
    var restorationsLast24h: Int
    var anomaliesLast24h: Int
    var recentEvents: [TilingJournalEvent]
}

final class TilingJournal {
    static let maxEntries = 200
    private let fileURL: URL?
    private(set) var events: [TilingJournalEvent] = []

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL
        load()
    }

    func record(kind: TilingJournalEvent.Kind, summary: String, now: Date) {
        let entry = TilingJournalEvent(timestamp: now, kind: kind, summary: summary)
        events.append(entry)
        if events.count > Self.maxEntries {
            events.removeFirst(events.count - Self.maxEntries)
        }
        save()
    }

    func summaryCounts(since cutoff: Date) -> (
        starts: Int, cleanStops: Int, recalls: Int, restorations: Int, anomalies: Int
    ) {
        let recent = events.filter { $0.timestamp >= cutoff }
        return (
            starts: recent.filter { $0.kind == .started }.count,
            cleanStops: recent.filter { $0.kind == .stopped }.count,
            recalls: recent.filter { $0.kind == .recalledPlacement }.count,
            restorations: recent.filter { $0.kind == .restoredParked }.count,
            anomalies: recent.filter { $0.kind == .anomaly || $0.kind == .rollback || $0.kind == .userMarkedWrong }.count
        )
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([TilingJournalEvent].self, from: data)
        else { return }
        events = Array(decoded.suffix(Self.maxEntries))
    }

    private func save() {
        guard let fileURL else { return }
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(events) else { return }
        try? data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
