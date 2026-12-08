// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import CoreGraphics
import Foundation

/// Remembers per-app workspace and floating placements across reboots and relaunches (0600 local).
struct TilingWindowMemory: Codable, Equatable, Sendable {
    static let maxApplications = 128
    static let maxWindowsPerApplication = 32
    static let maxTitleLength = 240
    static let frameTolerance: CGFloat = 8
    static let startupRecallWindow: TimeInterval = 60
    static let relaunchGraceWindow: TimeInterval = 30
    static let returningMoveWindow: TimeInterval = 120
    static let settleDelay: TimeInterval = 10

    struct Placement: Codable, Equatable, Sendable {
        var workspace: TilingWorkspaceID
        var isFloating: Bool
        var isPinned: Bool
        var lastFrame: CGRect
        var documentPath: String?
        var title: String?

        init(
            workspace: TilingWorkspaceID, isFloating: Bool, isPinned: Bool = false,
            lastFrame: CGRect, documentPath: String? = nil, title: String? = nil
        ) {
            self.workspace = workspace
            self.isFloating = isFloating
            self.isPinned = isPinned
            self.lastFrame = lastFrame
            self.documentPath = documentPath?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true
                ? nil : documentPath
            if let title {
                let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                self.title = trimmed.isEmpty ? nil : String(trimmed.prefix(TilingWindowMemory.maxTitleLength))
            } else {
                self.title = nil
            }
        }
    }

    struct AppRecord: Codable, Equatable, Sendable {
        var bundleID: String
        var placements: [Placement]
        var alwaysRecall: Bool
        var updatedAt: Date
    }

    struct CandidateWindow: Equatable, Sendable {
        var documentPath: String?
        var title: String?
        var frame: CGRect
    }

    var applications: [String: AppRecord] = [:]

    /// Records a settled arrangement for `bundleID`, evicting least-recently-changed apps past 128.
    mutating func remember(
        bundleID: String, placements: [Placement], now: Date, alwaysRecall: Bool? = nil
    ) {
        guard !placements.isEmpty else { return }
        let key = bundleID.lowercased()
        let bounded = Array(placements.prefix(Self.maxWindowsPerApplication))
        let existingAlways = applications[key]?.alwaysRecall ?? false
        applications[key] = AppRecord(
            bundleID: bundleID,
            placements: bounded,
            alwaysRecall: alwaysRecall ?? existingAlways,
            updatedAt: now)
        pruneIfNeeded()
    }

    mutating func markReturning(bundleID: String, now: Date) {
        let key = bundleID.lowercased()
        guard var record = applications[key] else { return }
        record.alwaysRecall = true
        record.updatedAt = now
        applications[key] = record
    }

    /// Whether a freshly observed app process qualifies to recall its remembered placements.
    func shouldRecall(
        bundleID: String,
        startedAt: Date,
        now: Date,
        seenInSession: Bool,
        lastQuitAt: Date?,
        previousProcessAlive: Bool,
        incomingWindowCount: Int
    ) -> Bool {
        guard let record = applications[bundleID.lowercased()], !record.placements.isEmpty else {
            return false
        }
        // 1. Startup recovery during first 60s for an unseen bundle.
        if !seenInSession, now.timeIntervalSince(startedAt) <= Self.startupRecallWindow {
            return true
        }
        // 2. Mid-session relaunch (within 30s of quit, or overlapping replacement process).
        if previousProcessAlive { return true }
        if let lastQuitAt, now.timeIntervalSince(lastQuitAt) <= Self.relaunchGraceWindow {
            return true
        }
        // 3. Restored multi-workspace arrangement reopening multiple windows at once.
        let workspaceCount = Set(record.placements.map(\.workspace)).count
        if workspaceCount >= 2 && incomingWindowCount >= 2 {
            return true
        }
        // 4. App previously moved back by hand shortly after opening.
        return record.alwaysRecall
    }

    /// Matches incoming windows to remembered placements using Spaceman's six-tier cascade.
    func match(
        bundleID: String, candidates: [CandidateWindow],
        enabledWorkspaces: Set<TilingWorkspaceID>
    ) -> [Int: Placement] {
        guard let record = applications[bundleID.lowercased()] else { return [:] }
        let eligible = record.placements.filter { enabledWorkspaces.contains($0.workspace) }
        guard !eligible.isEmpty else { return [:] }

        var remaining = Array(eligible.enumerated())
        var assignments: [Int: Placement] = [:]

        func claim(candidateIndex: Int, predicate: (Placement) -> Bool) -> Bool {
            guard assignments[candidateIndex] == nil,
                let pos = remaining.firstIndex(where: { predicate($0.element) })
            else { return false }
            assignments[candidateIndex] = remaining.remove(at: pos).element
            return true
        }

        // Tier 1: Exact AXDocument path
        for (idx, candidate) in candidates.enumerated() {
            if let doc = candidate.documentPath, !doc.isEmpty {
                _ = claim(candidateIndex: idx) { $0.documentPath == doc }
            }
        }
        // Tier 2: Exact window title
        for (idx, candidate) in candidates.enumerated() {
            if let title = candidate.title, !title.isEmpty {
                _ = claim(candidateIndex: idx) { $0.title == title }
            }
        }
        // Tier 3: Fuzzy normalized title
        for (idx, candidate) in candidates.enumerated() {
            if let norm = normalizeTitle(candidate.title) {
                _ = claim(candidateIndex: idx) {
                    guard let savedNorm = normalizeTitle($0.title) else { return false }
                    return savedNorm == norm || savedNorm.contains(norm) || norm.contains(savedNorm)
                }
            }
        }
        // Tier 4: Frame within 8pt
        for (idx, candidate) in candidates.enumerated() {
            _ = claim(candidateIndex: idx) { framesMatch($0.lastFrame, candidate.frame) }
        }
        // Tier 5: Size alone within 8pt
        for (idx, candidate) in candidates.enumerated() {
            _ = claim(candidateIndex: idx) { sizesMatch($0.lastFrame.size, candidate.frame.size) }
        }
        // Tier 6: Creation order
        for idx in candidates.indices {
            _ = claim(candidateIndex: idx) { _ in true }
        }
        return assignments
    }

    private func framesMatch(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) <= Self.frameTolerance
            && abs(lhs.origin.y - rhs.origin.y) <= Self.frameTolerance
            && sizesMatch(lhs.size, rhs.size)
    }

    private func sizesMatch(_ lhs: CGSize, _ rhs: CGSize) -> Bool {
        abs(lhs.width - rhs.width) <= Self.frameTolerance
            && abs(lhs.height - rhs.height) <= Self.frameTolerance
    }

    private func normalizeTitle(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let folded = raw
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return folded.isEmpty ? nil : folded
    }

    private mutating func pruneIfNeeded() {
        guard applications.count > Self.maxApplications else { return }
        let sortedKeys = applications
            .sorted { $0.value.updatedAt > $1.value.updatedAt }
            .map(\.key)
        for key in sortedKeys.dropFirst(Self.maxApplications) {
            applications.removeValue(forKey: key)
        }
    }
}

/// File-backed store for `TilingWindowMemory` with strict 0600 permissions.
final class TilingWindowMemoryStore {
    private let fileURL: URL
    private(set) var memory = TilingWindowMemory()

    init(fileURL: URL) {
        self.fileURL = fileURL
        load()
    }

    func update(_ body: (inout TilingWindowMemory) -> Void) {
        body(&memory)
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode(TilingWindowMemory.self, from: data)
        else { return }
        memory = decoded
    }

    private func save() {
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(memory) else { return }
        do {
            try data.write(to: fileURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            // Advisory cache: failure is non-fatal.
        }
    }
}
