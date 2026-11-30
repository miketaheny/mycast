import Foundation

struct WindowPlacementMemory: Codable, Sendable {
    struct Record: Codable, Sendable {
        var id: UUID
        var identity: String?
        var entry: WindowLayoutEntry
    }

    struct Profile: Codable, Sendable {
        var configuration: WindowPlacementConfiguration
        var records: [Record]
    }

    private(set) var profiles: [Profile] = []
    static let profileLimit = 16
    static let recordLimit = 128

    func match(
        bundleID: String, identity: String?, singleWindow: Bool, excluding claimed: Set<UUID>,
        in configuration: WindowPlacementConfiguration
    ) -> Record? {
        let records = profiles.first { $0.configuration == configuration }?.records
            .filter { $0.entry.bundleID == bundleID } ?? []
        if let identity {
            let exact = records.filter { $0.identity == identity }
            if exact.count == 1 { return claimed.contains(exact[0].id) ? nil : exact[0] }
        }
        guard singleWindow, records.count == 1, !claimed.contains(records[0].id) else { return nil }
        return records[0]
    }

    mutating func remember(_ record: Record, in configuration: WindowPlacementConfiguration) {
        guard !configuration.displays.isEmpty,
            configuration.displays.contains(where: { $0.uuid == record.entry.display.uuid }),
            record.entry.widthFraction.isFinite, record.entry.heightFraction.isFinite,
            record.entry.offset.x.isFinite, record.entry.offset.y.isFinite,
            !WindowLayoutEntry.sanitized([record.entry]).isEmpty
        else { return }
        let previous = profiles.first { $0.configuration == configuration }
        var records = previous?.records.filter { $0.id != record.id } ?? []
        records.append(record)
        profiles.removeAll { $0.configuration == configuration }
        profiles.append(Profile(configuration: configuration, records: Array(records.suffix(Self.recordLimit))))
        profiles = Array(profiles.suffix(Self.profileLimit))
    }
}
