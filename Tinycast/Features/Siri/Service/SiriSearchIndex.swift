import AppIntents
import CoreSpotlight

@MainActor
protocol SiriIndexing: AnyObject {
    func removeAll() async throws
    func add(_ records: [SiriRecord], kind: SiriRecordKind) async throws
    func remove(_ records: [SiriRecord]) async throws
    func purge(_ kind: SiriRecordKind) async throws
}

@MainActor
final class SiriSearchIndex: SiriIndexing {
    private let bundleIdentifier: String

    init(bundleIdentifier: String) {
        self.bundleIdentifier = bundleIdentifier
    }

    func removeAll() async throws {
        let index = CSSearchableIndex(name: bundleIdentifier + ".siri")
        try await index.deleteAllSearchableItems()
    }

    func add(_ records: [SiriRecord], kind: SiriRecordKind) async throws {
        guard !records.isEmpty else { return }
        let index = CSSearchableIndex(name: bundleIdentifier + ".siri")
        switch kind {
        case .note:
            try await index.indexAppEntities(records.map {
                SiriNoteEntity(record: $0, scope: bundleIdentifier, indexContent: true)
            })
        case .clip:
            try await index.indexAppEntities(records.map {
                SiriClipEntity(record: $0, scope: bundleIdentifier, indexContent: true)
            })
        case .recording:
            try await index.indexAppEntities(records.map {
                SiriRecordingEntity(record: $0, scope: bundleIdentifier, indexContent: true)
            })
        case .application, .quicklink, .windowLayout, .appleShortcut: break
        }
    }

    func remove(_ records: [SiriRecord]) async throws {
        for kind in SiriRecordKind.allCases where kind.isContent {
            let index = CSSearchableIndex(name: bundleIdentifier + ".siri")
            let ids = records.filter { $0.kind == kind }.map { $0.scopedID(bundleIdentifier: bundleIdentifier) }
            guard !ids.isEmpty else { continue }
            switch kind {
            case .note: try await index.deleteAppEntities(identifiedBy: ids, ofType: SiriNoteEntity.self)
            case .clip: try await index.deleteAppEntities(identifiedBy: ids, ofType: SiriClipEntity.self)
            case .recording: try await index.deleteAppEntities(identifiedBy: ids, ofType: SiriRecordingEntity.self)
            case .application, .quicklink, .windowLayout, .appleShortcut: break
            }
        }
    }

    func purge(_ kind: SiriRecordKind) async throws {
        let index = CSSearchableIndex(name: bundleIdentifier + ".siri")
        switch kind {
        case .note: try await index.deleteAppEntities(ofType: SiriNoteEntity.self)
        case .clip: try await index.deleteAppEntities(ofType: SiriClipEntity.self)
        case .recording: try await index.deleteAppEntities(ofType: SiriRecordingEntity.self)
        case .application, .quicklink, .windowLayout, .appleShortcut: break
        }
    }

}
