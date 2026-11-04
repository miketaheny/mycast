import Foundation

@main
@MainActor
struct ClipIntelligenceTests {
    static var passes = 0
    static var failures = 0
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func main() async throws {
        try await scopeAndIdentity()
        try await evidenceAndValidation()
        try await duplicateCapture()
        try await organizationReview()
        try await repositoryPermission()
        print("\(passes)/\(passes + failures) passed")
        if failures > 0 { exit(1) }
    }

    static func scopeAndIdentity() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        let shared = try await fixture.seed("Shared information", collection: "Work")
        _ = try await fixture.seed("Private information", collection: "Private")
        await rejects("discovery denied by default", matching: isDisabled) { try await fixture.service.records() }
        fixture.settings.enabled = true
        fixture.settings.shareClips = true
        expect(try await fixture.service.records().isEmpty, "sharing category alone exposes no collections")
        fixture.settings.setClipCollection("Work", shared: true)
        let records = try await fixture.service.records()
        expect(records.map(\.id) == [shared.id.uuidString], "only selected collection is discoverable")
        expect(records[0].clipMetadata?.indexBody == false, "body indexing remains separate and off by default")
        await rejects("explicit disallowed collection rejected", matching: isDisabled) {
            try await fixture.service.find(query: "", collection: "Private")
        }
        let foreignID = fixture.service.record(for: shared).scopedID(bundleIdentifier: "com.example.other")
        await rejects("cross-channel entity reference rejected", matching: isStale) {
            try await fixture.service.read(id: foreignID)
        }
        let read = try await fixture.service.read(id: fixture.scoped(shared))
        expect(read.contains("Shared information"), "read resolves exact permitted entity")
        fixture.settings.setClipCollection("Work", shared: false)
        await rejects("stale ID cannot bypass new scope", matching: isStale) {
            try await fixture.service.read(id: fixture.scoped(shared))
        }
        fixture.settings.shareAllClipCollections = true
        expect(try await fixture.service.records().count == 2, "explicit all-collections choice expands scope")
    }

    static func evidenceAndValidation() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        fixture.enable("Work")
        let deep = try await fixture.seed(
            String(repeating: "Opening material. ", count: 1_600) + "Quiet keyboard switches use dampening foam.",
            collection: "Work")
        _ = try await fixture.seed("Quiet keyboard restricted-sentinel", collection: "Private")
        fixture.onGenerate = { packet in
            expect(packet.passages.contains { $0.utf8Offset > 20_000 && $0.excerpt.contains("dampening foam") },
                   "service supplies the deep matching passage")
            expect(!packet.renderedEvidence.contains("restricted-sentinel"), "generation cannot see excluded clips")
            return ClipGeneratedAnswer(answer: "Dampening foam.", citations: packet.passages.map(\.id), route: "Synthetic")
        }
        let answer = try await fixture.service.ask(question: "quiet keyboard switches", collection: "Work")
        expect(answer.contains("Dampening foam.") && answer.contains("Sources") && answer.contains("Synthetic"),
               "answer includes validated sources and route")
        expect(answer.contains("dampening foam"), "actual cited source passage accompanies answer")
        fixture.onGenerate = { _ in ClipGeneratedAnswer(answer: "Fabricated.", citations: ["invented"], route: "Synthetic") }
        await rejects("unknown model citation rejects response", matching: { $0 as? ClipEvidenceError == .invalidCitation }) {
            try await fixture.service.ask(question: "quiet keyboard")
        }
        fixture.onGenerate = { packet in
            var changed = deep
            changed.notes = "New revision"
            try await fixture.store.save(changed, replacing: deep)
            return ClipGeneratedAnswer(answer: "Old answer.", citations: packet.passages.map(\.id), route: "Synthetic")
        }
        await rejects("generation result cannot cite an edited source",
                      matching: { $0 as? ClipEvidenceError == .staleEvidence }) {
            try await fixture.service.ask(question: "quiet keyboard")
        }
        fixture.onGenerate = { packet in
            fixture.settings.setClipCollection("Work", shared: false)
            return ClipGeneratedAnswer(answer: "Revoked answer.", citations: packet.passages.map(\.id), route: "Synthetic")
        }
        await rejects("generation result fails after collection revocation", matching: isDisabled) {
            try await fixture.service.ask(question: "quiet keyboard")
        }
        fixture.settings.setClipCollection("Work", shared: true)
        fixture.onGenerate = { packet in
            fixture.settings.shareClips = false
            fixture.settings.shareClips = true
            return ClipGeneratedAnswer(answer: "Old permission.", citations: packet.passages.map(\.id), route: "Synthetic")
        }
        await rejects("off-on consent transition invalidates in-flight result", matching: isDisabled) {
            try await fixture.service.ask(question: "quiet keyboard")
        }
        fixture.onGenerate = { _ in throw ClipEvidenceError.invalidCitation }
        let noMatch = try await fixture.service.ask(question: "unfindableterm")
        expect(noMatch.contains("No matching"), "no-match response does not call the model")
    }

    static func duplicateCapture() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        fixture.enable("Work")
        let result = try await fixture.service.save(title: "Article", text: "https://example.com/article", collection: "Work")
        expect(result.didCommit && result.record != nil && result.message.contains("not been archived"),
               "link save reports actual persisted coverage")
        let before = try Data(contentsOf: fixture.root.appending(path: "library.json"))
        let repeated = try await fixture.service.save(
            title: "Changed title", text: "https://example.com/article", collection: "Work")
        expect(!repeated.didCommit && repeated.record?.id == result.record?.id,
               "retry returns canonical duplicate without mutation")
        expect(try Data(contentsOf: fixture.root.appending(path: "library.json")) == before,
               "duplicate leaves all metadata bytes unchanged")
        let hidden = try await fixture.seed("Private unique content", collection: "Private")
        await rejects("excluded duplicate has no discoverable return entity",
                      matching: { $0 as? SavedClipError == .duplicateClip }) {
            try await fixture.service.save(title: "Attempt", text: hidden.text, collection: "Work")
        }
        expect(fixture.store.clips.first(where: { $0.id == hidden.id }) == hidden,
               "excluded duplicate preserves private metadata")
        await rejects("save cannot target a disallowed collection", matching: isDisabled) {
            try await fixture.service.save(title: "Denied", text: "New text", collection: "Private")
        }
    }

    static func organizationReview() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        fixture.enable("Work")
        fixture.settings.setClipCollection("Research", shared: true)
        let source = try await fixture.seed("Keep original source.", collection: "Work")
        let before = try Data(contentsOf: fixture.root.appending(path: "library.json"))
        let message = try await fixture.service.prepareOrganization(
            id: fixture.scoped(source), collection: "Research", tags: ["#Idea", "idea", " Review "])
        guard let review = fixture.pendingReview else { expect(false, "review opened"); return }
        expect(message.contains("Review and save"), "proposal reports review, not completed organization")
        expect(review.original == source && review.draft.collection == "Research",
               "review contains original and exact proposed change")
        expect(review.draft.tags == ["Idea", "Review"] && review.draft.text == source.text,
               "review normalizes only requested metadata")
        expect(try Data(contentsOf: fixture.root.appending(path: "library.json")) == before,
               "preparing review writes no library data")
        expect(review.permitsSave(), "fresh review is eligible for explicit save")
        fixture.settings.setClipCollection("Research", shared: false)
        expect(!review.permitsSave(), "revoking destination blocks pending review save")
        await rejects("revoked review cannot persist", matching: { $0 is CancellationError }) {
            try await fixture.store.save(review.draft, replacing: review.original, permitsApply: review.permitsSave)
        }
        fixture.settings.setClipCollection("Research", shared: true)
        _ = try await fixture.service.prepareOrganization(id: fixture.scoped(source), collection: "Research", tags: [])
        guard let freshReview = fixture.pendingReview else { return }
        var edited = source
        edited.notes = "Changed while review was open"
        try await fixture.store.save(edited, replacing: source)
        await rejects("edited source blocks old review", matching: { $0 as? SavedClipError == .staleClip }) {
            try await fixture.store.save(freshReview.draft, replacing: freshReview.original,
                                         permitsApply: freshReview.permitsSave)
        }
        expect(fixture.store.clips[0].collection == "Work", "failed review preserves current collection")
    }

    static func repositoryPermission() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        let clip = SavedClip(id: UUID(), title: "Denied", text: "Never written", createdAt: now, updatedAt: now)
        await rejects("commit permission is enforced by repository", matching: { $0 is CancellationError }) {
            try await fixture.store.save(clip, replacing: nil, permitsApply: { false })
        }
        expect(!FileManager.default.fileExists(atPath: fixture.root.appending(path: "library.json").path),
               "denied repository commit creates no library")
        expect(fixture.store.clips.isEmpty, "denied commit publishes no clip")
    }

    static func isDisabled(_ error: Error) -> Bool {
        if case SiriFailure.disabled = error { return true }
        return false
    }

    static func isStale(_ error: Error) -> Bool {
        if case SiriFailure.staleReference = error { return true }
        return false
    }

    static func expect(_ condition: Bool, _ message: String) {
        if condition { passes += 1 } else { failures += 1; print("FAIL: \(message)") }
    }

    static func rejects<T>(
        _ message: String, matching: (Error) -> Bool, operation: () async throws -> T
    ) async {
        do {
            _ = try await operation()
            expect(false, message)
        } catch {
            expect(matching(error), message + ": " + String(describing: error))
        }
    }

    @MainActor
    final class Fixture {
        struct Review {
            let original: SavedClip
            let draft: SavedClip
            let permitsSave: @MainActor @Sendable () -> Bool
        }

        let root = FileManager.default.temporaryDirectory.appending(path: "clip-intelligence-" + UUID().uuidString)
        let suite = "clip-intelligence-" + UUID().uuidString
        let store: SavedClipStore
        let settings: SiriSettingsStore
        var permitted = true
        var pendingReview: Review?
        var onGenerate: ((ClipEvidencePacket) async throws -> ClipGeneratedAnswer)?
        private var cachedService: SavedClipIntelligenceService?
        var service: SavedClipIntelligenceService {
            if let cachedService { return cachedService }
            let created = SavedClipIntelligenceService(
                store: store, settings: settings, bundleIdentifier: "com.mycast.clip-test",
                permits: { [unowned self] in permitted },
                generate: { [unowned self] packet in
                    if let onGenerate { return try await onGenerate(packet) }
                    return ClipGeneratedAnswer(answer: "Fixture answer", citations: packet.passages.map(\.id), route: "Synthetic")
                }, review: { [unowned self] original, draft, permitsSave in
                    pendingReview = Review(original: original, draft: draft, permitsSave: permitsSave)
                })
            cachedService = created
            return created
        }

        init() {
            store = SavedClipStore(root: root)
            guard let defaults = UserDefaults(suiteName: suite) else { preconditionFailure("No isolated fixture preferences") }
            settings = SiriSettingsStore(defaults: defaults)
        }

        func enable(_ collection: String) {
            settings.enabled = true
            settings.shareClips = true
            settings.setClipCollection(collection, shared: true)
        }

        func scoped(_ clip: SavedClip) -> String {
            service.record(for: clip).scopedID(bundleIdentifier: "com.mycast.clip-test")
        }

        func seed(_ text: String, collection: String) async throws -> SavedClip {
            try await store.save(SavedClip(
                id: UUID(), title: "Fixture " + collection, text: text, collection: collection,
                createdAt: now, updatedAt: now), replacing: nil)
        }

        func cleanup() {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
    }
}
