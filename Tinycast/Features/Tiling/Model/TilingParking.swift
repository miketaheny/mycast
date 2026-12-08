// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import CoreGraphics
import Foundation

/// Pure off-screen parking geometry and durable crash-safe recovery ledger.
enum TilingParking {
    /// Picks a corner leaving a 1pt sliver on `host` while minimizing spill onto all displays.
    static func parkingOrigin(
        for size: CGSize, on host: CGRect, avoiding allDisplays: [CGRect]
    ) -> CGPoint {
        let others = allDisplays.filter { $0 != host }
        let candidates = [
            CGPoint(x: host.maxX - 1, y: host.maxY - 1),
            CGPoint(x: host.minX + 1 - size.width, y: host.maxY - 1),
            CGPoint(x: host.maxX - 1, y: host.minY + 1 - size.height),
            CGPoint(x: host.minX + 1 - size.width, y: host.minY + 1 - size.height)
        ]
        func spill(_ origin: CGPoint) -> CGFloat {
            let parked = CGRect(origin: origin, size: size)
            return others.reduce(0) { $0 + overlapArea($1, parked) }
        }
        return candidates.first { spill($0) == 0 }
            ?? candidates.min { spill($0) < spill($1) }
            ?? candidates[0]
    }

    /// Detects whether a window is sitting at a parking sliver edge (e.g. reopened by macOS after crash).
    static func isAtParkingEdge(_ frame: CGRect, on displays: [CGRect]) -> Bool {
        for display in displays {
            let visible = display.intersection(frame)
            if visible.isNull { continue }
            if visible.width <= 4 || visible.height <= 4 { return true }
        }
        return !displays.contains { !$0.intersection(frame).isNull }
    }

    /// Clamps a recovery frame back onto a connected display if its original display disconnected.
    static func recoveryFrame(for saved: CGRect, on displays: [CGRect]) -> CGRect {
        guard let fallback = displays.first else { return saved }
        if displays.contains(where: { overlapArea($0, saved) >= min(64, saved.width * saved.height * 0.25) }) {
            return saved
        }
        let width = min(saved.width, fallback.width)
        let height = min(saved.height, fallback.height)
        return CGRect(
            x: (fallback.midX - width / 2).rounded(),
            y: (fallback.midY - height / 2).rounded(),
            width: max(1, width.rounded()),
            height: max(1, height.rounded()))
    }

    /// Computes a centered floating frame (72% x 78%, capped at 1280x860, no bigger than previous tile).
    static func initialFloatFrame(in displayBounds: CGRect, previousTileFrame: CGRect?) -> CGRect {
        var width = min(1280, (displayBounds.width * 0.72).rounded())
        var height = min(860, (displayBounds.height * 0.78).rounded())
        if let tile = previousTileFrame {
            width = min(width, tile.width)
            height = min(height, tile.height)
        }
        width = max(320, min(width, displayBounds.width))
        height = max(240, min(height, displayBounds.height))
        return CGRect(
            x: (displayBounds.midX - width / 2).rounded(),
            y: (displayBounds.midY - height / 2).rounded(),
            width: width.rounded(),
            height: height.rounded())
    }

    /// Computes a centered Scratchpad summon frame (75% of display, clamped to display).
    static func scratchpadFrame(in displayBounds: CGRect, rememberedSize: CGSize?) -> CGRect {
        let size = rememberedSize ?? CGSize(
            width: (displayBounds.width * 0.75).rounded(),
            height: (displayBounds.height * 0.75).rounded())
        let width = max(320, min(size.width, displayBounds.width))
        let height = max(240, min(size.height, displayBounds.height))
        return CGRect(
            x: (displayBounds.midX - width / 2).rounded(),
            y: (displayBounds.midY - height / 2).rounded(),
            width: width.rounded(),
            height: height.rounded())
    }

    private static func overlapArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let shared = lhs.intersection(rhs)
        return shared.isNull ? 0 : shared.width * shared.height
    }
}

/// Durable recovery record persisted before any window moves off-screen (never holds titles).
struct TilingParkedRecord: Codable, Equatable, Sendable {
    var windowID: UInt32
    var pid: Int32
    var bundleID: String
    var workspace: TilingWorkspaceID
    var recoveryFrame: CGRect
    var wasFloating: Bool
    var wasScratchpad: Bool
    var parkedAt: Date
}

/// Persists parked windows synchronously with 0600 permissions and salvages corrupt arrays safely.
final class TilingParkingLedger {
    private let fileURL: URL
    private let quarantineURL: URL
    private(set) var entries: [UInt32: TilingParkedRecord] = [:]
    private(set) var salvagedCorruptCount = 0

    var isEmpty: Bool { entries.isEmpty }

    init(fileURL: URL) {
        self.fileURL = fileURL
        self.quarantineURL = fileURL.deletingLastPathComponent()
            .appendingPathComponent("tiling-parked-windows.corrupt.json")
        load()
    }

    @discardableResult
    func record(_ entry: TilingParkedRecord) -> Bool {
        var next = entries
        next[entry.windowID] = entry
        guard persist(next) else { return false }
        entries = next
        return true
    }

    @discardableResult
    func remove(windowID: UInt32) -> Bool {
        guard entries[windowID] != nil else { return true }
        var next = entries
        next.removeValue(forKey: windowID)
        guard persist(next) else { return false }
        entries = next
        return true
    }

    @discardableResult
    func removeAll(windowIDs: [UInt32]) -> Bool {
        var next = entries
        var changed = false
        for id in windowIDs where next.removeValue(forKey: id) != nil { changed = true }
        guard changed else { return true }
        guard persist(next) else { return false }
        entries = next
        return true
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else { return }
        if let decoded = try? JSONDecoder().decode([TilingParkedRecord].self, from: data) {
            entries = Dictionary(uniqueKeysWithValues: decoded.map { ($0.windowID, $0) })
            return
        }
        // Salvage valid entries if the file is still a JSON array; quarantine malformed elements.
        guard let rawArray = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return }
        var valid: [TilingParkedRecord] = []
        var corrupt: [Any] = []
        let decoder = JSONDecoder()
        for item in rawArray {
            if let itemData = try? JSONSerialization.data(withJSONObject: item),
                let record = try? decoder.decode(TilingParkedRecord.self, from: itemData)
            {
                valid.append(record)
            } else {
                corrupt.append(item)
            }
        }
        entries = Dictionary(uniqueKeysWithValues: valid.map { ($0.windowID, $0) })
        salvagedCorruptCount = corrupt.count
        if !corrupt.isEmpty, !FileManager.default.fileExists(atPath: quarantineURL.path),
            let corruptData = try? JSONSerialization.data(withJSONObject: corrupt, options: [.prettyPrinted])
        {
            writeSecurely(corruptData, to: quarantineURL)
        }
        if !valid.isEmpty { _ = persist(entries) }
    }

    private func persist(_ map: [UInt32: TilingParkedRecord]) -> Bool {
        let sorted = map.values.sorted { $0.windowID < $1.windowID }
        if sorted.isEmpty {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try? FileManager.default.removeItem(at: fileURL)
            }
            return true
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(sorted) else { return false }
        return writeSecurely(data, to: fileURL)
    }

    @discardableResult
    private func writeSecurely(_ data: Data, to url: URL) -> Bool {
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }
}
