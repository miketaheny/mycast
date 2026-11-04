import AppIntents
import CryptoKit
import Observation

@MainActor
@Observable
final class SiriCoordinator {
    let settings: SiriSettingsStore
    nonisolated let bundleIdentifier: String
    private(set) var indexError: String?
    private(set) var isIndexing = false
    private var isStarted = false
    @ObservationIgnored var onRevoked: ((Set<SiriCategory>) -> Void)?
    private let provideRecords: @MainActor (SiriRecordKind) async throws -> [SiriRecord]
    private let performAction: @MainActor (SiriAction) async throws -> SiriActionResult
    private let featureEnabled: @MainActor (SiriCategory) -> Bool
    @ObservationIgnored private let index: any SiriIndexing
    @ObservationIgnored private var indexTask: Task<Void, Never>?
    @ObservationIgnored private var indexed: [String: IndexEntry] = [:]
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var consentRevision = 0
    @ObservationIgnored private var clipConsentRevision = 0
    @ObservationIgnored private var consent: [Bool] = []
    @ObservationIgnored private var needsInitialPurge = true
    @ObservationIgnored private var operations: [UUID: (SiriCategory, Task<SiriActionResult, Error>)] = [:]

    init(
        settings: SiriSettingsStore, bundleIdentifier: String,
        records: @escaping @MainActor (SiriRecordKind) async throws -> [SiriRecord],
        perform: @escaping @MainActor (SiriAction) async throws -> SiriActionResult,
        featureEnabled: @escaping @MainActor (SiriCategory) -> Bool,
        index: (any SiriIndexing)? = nil
    ) {
        self.settings = settings
        self.bundleIdentifier = bundleIdentifier
        provideRecords = records
        performAction = perform
        self.featureEnabled = featureEnabled
        self.index = index ?? SiriSearchIndex(bundleIdentifier: bundleIdentifier)
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        needsInitialPurge = true
        AppDependencyManager.shared.add(dependency: self)
        settings.onChange = { [weak self] in self?.invalidate() }
        invalidate()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        consentRevision &+= 1
        generation &+= 1
        let previous = indexTask
        previous?.cancel()
        indexTask = Task { [weak self] in
            await previous?.value
            guard let self, !isStarted else { return }
            await finishIndexingForStop()
        }
        for (_, task) in operations.values { task.cancel() }
        onRevoked?(Set(SiriCategory.allCases))
        settings.onChange = nil
    }

    func allows(_ category: SiriCategory) -> Bool {
        isStarted && settings.allows(category) && featureEnabled(category)
    }

    func records(
        kind: SiriRecordKind, matching query: String = "", identifiers: [String]? = nil
    ) async throws -> [SiriRecord] {
        guard allows(kind.category) else { throw SiriFailure.disabled }
        let revision = consentRevision
        let requested = try identifiers.map { identifiers in
            try identifiers.map {
                guard let id = SiriRecord.rawID($0, kind: kind, bundleIdentifier: bundleIdentifier)
                else { throw SiriFailure.staleReference }
                return id
            }
        }
        let records = try await provideRecords(kind)
        try Task.checkCancellation()
        guard revision == consentRevision, allows(kind.category) else { throw SiriFailure.disabled }
        let ids = requested.map(Set.init)
        return records.filter {
            $0.kind == kind && (ids?.contains($0.id) ?? $0.matches(query))
        }
    }

    func perform(_ action: SiriAction) async throws -> SiriActionResult {
        guard allows(action.category) else { throw SiriFailure.disabled }
        let revision = consentRevision
        let action = try unscoped(action)
        let operationID = UUID()
        let task = Task { try await performAction(action) }
        operations[operationID] = (action.category, task)
        defer { operations.removeValue(forKey: operationID) }
        let result = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        if result.didCommit,
            Task.isCancelled || task.isCancelled || revision != consentRevision || !allows(action.category) {
            invalidate()
            return SiriActionResult(message: result.message, didCommit: true)
        }
        try Task.checkCancellation()
        guard revision == consentRevision, allows(action.category) else { throw SiriFailure.disabled }
        invalidate()
        return result
    }

    func refreshIndex() { invalidate() }

    func waitForIndex() async { await indexTask?.value }

    func waitForOperations() async {
        let pending = operations.values.map { $0.1 }
        for task in pending { _ = await task.result }
    }

    private func finishIndexingForStop() async {
        do {
            if needsInitialPurge {
                try await index.removeAll()
                indexed = [:]
                return
            }
            for kind in SiriRecordKind.allCases where kind.isContent {
                guard !settings.allows(kind.category) || !featureEnabled(kind.category) else { continue }
                try await index.purge(kind)
                indexed = indexed.filter { $0.value.record.kind != kind }
            }
        } catch {
            indexError = error.localizedDescription
        }
    }

    func invalidate() {
        guard isStarted else { return }
        let current = SiriCategory.allCases.map(allows)
        let clipsChanged = clipConsentRevision != settings.clipScopeRevision
        if consent != current || clipsChanged {
            var revoked = Set(SiriCategory.allCases.enumerated().compactMap { offset, category in
                consent.indices.contains(offset) && consent[offset] && !current[offset] ? category : nil
            })
            if clipsChanged { revoked.insert(.clips) }
            clipConsentRevision = settings.clipScopeRevision
            consent = current
            consentRevision &+= 1
            for (category, task) in operations.values where revoked.contains(category) { task.cancel() }
            if !revoked.isEmpty { onRevoked?(revoked) }
        }
        generation &+= 1
        let revision = generation
        let previous = indexTask
        previous?.cancel()
        indexTask = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            await updateIndex(revision: revision)
        }
    }

    private func updateIndex(revision: Int) async {
        isIndexing = true
        defer { isIndexing = false }
        do {
            if needsInitialPurge {
                try await index.removeAll()
                indexed = [:]
                needsInitialPurge = false
            }
            try validate(revision)
            for kind in SiriRecordKind.allCases where kind.isContent && !allows(kind.category) {
                try await index.purge(kind)
                indexed = indexed.filter { $0.value.record.kind != kind }
            }
            for kind in SiriRecordKind.allCases where kind.isContent && allows(kind.category) {
                let fresh = try await provideRecords(kind)
                try validate(revision)
                let current = try await Self.indexEntries(fresh, kind: kind, scope: bundleIdentifier)
                try validate(revision)
                let stale = indexed.filter { $0.value.record.kind == kind && current[$0.key] == nil }
                try await index.remove(stale.values.map(\.record))
                for key in stale.keys { indexed.removeValue(forKey: key) }
                try validate(revision)
                let changedIDs = Set(current.filter { indexed[$0.key] != $0.value }.map(\.key))
                let changed = fresh.filter { changedIDs.contains($0.scopedID(bundleIdentifier: bundleIdentifier)) }
                try await index.add(changed, kind: kind)
                for id in changedIDs { indexed[id] = current[id] }
                try validate(revision)
            }
            indexError = nil
        } catch is CancellationError {
            needsInitialPurge = true
        } catch {
            needsInitialPurge = true
            indexError = error.localizedDescription
            do {
                try await index.removeAll()
                indexed = [:]
            } catch {
                indexError = error.localizedDescription
            }
        }
    }

    private func validate(_ revision: Int) throws {
        try Task.checkCancellation()
        guard revision == generation else { throw CancellationError() }
    }

    private struct IndexEntry: Equatable, Sendable {
        var record: SiriRecord
        let contentDigest: Data
    }

    @concurrent
    private static func indexEntries(
        _ records: [SiriRecord], kind: SiriRecordKind, scope: String
    ) async throws -> [String: IndexEntry] {
        var entries: [String: IndexEntry] = [:]
        for record in records where record.kind == kind {
            try Task.checkCancellation()
            var metadata = record
            metadata.text = ""
            let digest = Data(SHA256.hash(data: Data(record.text.utf8)))
            entries[record.scopedID(bundleIdentifier: scope)] = IndexEntry(record: metadata, contentDigest: digest)
        }
        return entries
    }

    private func unscoped(_ action: SiriAction) throws -> SiriAction {
        func raw(_ id: String, _ kind: SiriRecordKind) throws -> String {
            guard let result = SiriRecord.rawID(id, kind: kind, bundleIdentifier: bundleIdentifier)
            else { throw SiriFailure.staleReference }
            return result
        }
        switch action {
        case .open(let kind, let id): return .open(kind: kind, id: try raw(id, kind))
        case .summarize(let kind, let id): return .summarize(kind: kind, id: try raw(id, kind))
        case .readTranscript(let id): return .readTranscript(id: try raw(id, .recording))
        case .generateRecap(let id): return .generateRecap(id: try raw(id, .recording))
        case .openQuicklink(let id, let arguments):
            return .openQuicklink(id: try raw(id, .quicklink), arguments: arguments)
        case .placeWindow(let id, let placement):
            return .placeWindow(applicationID: try raw(id, .application), placement: placement)
        case .runLayout(let id): return .runLayout(id: try raw(id, .windowLayout))
        case .runShortcut(let id): return .runShortcut(id: try raw(id, .appleShortcut))
        case .createNote, .saveClip, .startRecording, .stopRecording: return action
        }
    }
}
