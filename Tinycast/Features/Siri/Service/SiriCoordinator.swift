import AppIntents
import Observation

@MainActor
@Observable
final class SiriCoordinator {
    let settings: SiriSettingsStore
    nonisolated let bundleIdentifier: String
    private(set) var indexError: String?
    private(set) var isIndexing = false
    @ObservationIgnored var onRevoked: ((Set<SiriCategory>) -> Void)?
    private let provideRecords: @MainActor (SiriRecordKind) async throws -> [SiriRecord]
    private let performAction: @MainActor (SiriAction) async throws -> SiriActionResult
    private let featureEnabled: @MainActor (SiriCategory) -> Bool
    @ObservationIgnored private let index: any SiriIndexing
    @ObservationIgnored private var indexTask: Task<Void, Never>?
    @ObservationIgnored private var indexed: [String: SiriRecord] = [:]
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
        AppDependencyManager.shared.add(dependency: self)
        settings.onChange = { [weak self] in self?.invalidate() }
        invalidate()
    }

    func stop() {
        indexTask?.cancel()
        for (_, task) in operations.values { task.cancel() }
        onRevoked?(Set(SiriCategory.allCases))
        settings.onChange = nil
    }

    func allows(_ category: SiriCategory) -> Bool {
        settings.allows(category) && featureEnabled(category)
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
        if result.didCommit, revision != consentRevision || !allows(action.category) {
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

    func invalidate() {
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
                indexed = indexed.filter { $0.value.kind != kind }
            }
            for kind in SiriRecordKind.allCases where kind.isContent && allows(kind.category) {
                let fresh = try await provideRecords(kind)
                try validate(revision)
                let current = Dictionary(uniqueKeysWithValues: fresh.filter { $0.kind == kind }.map {
                    ($0.scopedID(bundleIdentifier: bundleIdentifier), $0)
                })
                let stale = indexed.filter { $0.value.kind == kind && current[$0.key] == nil }
                try await index.remove(Array(stale.values))
                for key in stale.keys { indexed.removeValue(forKey: key) }
                try validate(revision)
                let changed = current.filter { indexed[$0.key] != $0.value }.map(\.value)
                try await index.add(changed, kind: kind)
                for record in changed { indexed[record.scopedID(bundleIdentifier: bundleIdentifier)] = record }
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
