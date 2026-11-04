import Foundation
import Observation

@MainActor
@Observable
final class SavedClipIntelligenceService {
    private let store: SavedClipStore
    private let settings: SiriSettingsStore
    private let bundleIdentifier: String
    private let permits: @MainActor () -> Bool
    private let generate: @MainActor (ClipEvidencePacket) async throws -> ClipGeneratedAnswer
    private let review: @MainActor (SavedClip, SavedClip, @escaping @MainActor @Sendable () -> Bool) throws -> Void

    init(
        store: SavedClipStore, settings: SiriSettingsStore, bundleIdentifier: String,
        permits: @escaping @MainActor () -> Bool,
        generate: @escaping @MainActor (ClipEvidencePacket) async throws -> ClipGeneratedAnswer,
        review: @escaping @MainActor (
            SavedClip, SavedClip, @escaping @MainActor @Sendable () -> Bool
        ) throws -> Void
    ) {
        self.store = store
        self.settings = settings
        self.bundleIdentifier = bundleIdentifier
        self.permits = permits
        self.generate = generate
        self.review = review
    }

    func availableCollections() async throws -> [String] {
        Array(Set(try await store.readOnlyClips().filter { !$0.isTrashed }.map(\.collection))).sorted()
    }

    func records() async throws -> [SiriRecord] {
        try await permittedClips().map(record(for:))
    }

    func find(query: String, collection: String? = nil) async throws -> [SiriRecord] {
        guard query.utf8.count <= 2_000 else { throw SavedClipError.contentTooLarge }
        let clips = try await permittedClips(collection: collection)
        return SavedClip.matching(clips, query: query).map(record(for:))
    }

    func requireAllowed(_ id: UUID) async throws -> SavedClip {
        guard let clip = try await permittedClips().first(where: { $0.id == id }) else {
            throw SiriFailure.staleReference
        }
        return clip
    }

    func record(for clip: SavedClip) -> SiriRecord {
        SiriRecord(
            id: clip.id.uuidString, kind: .clip, title: clip.title,
            text: [clip.text, clip.notes].filter { !$0.isEmpty }.joined(separator: "\n\n"),
            modifiedAt: clip.updatedAt, keywords: clip.tags + [clip.collection],
            clipMetadata: SiriClipMetadata(
                collection: clip.collection, coverage: coverageLabel(clip), sourceURL: clip.linkURL,
                kind: clip.attachment?.kind.rawValue ?? (clip.linkURL == nil ? "text" : "link"),
                indexBody: settings.indexClipBody))
    }

    func save(title: String, text: String, collection: String? = nil) async throws -> SiriActionResult {
        let destination = (collection ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let revision = try permissionRevision()
        guard settings.allowsClip(collection: destination) else { throw SiriFailure.disabled }
        try await store.reload()
        try validate(revision)
        let now = Date()
        let draft = SavedClip(
            id: UUID(), title: title, text: text, collection: destination, createdAt: now, updatedAt: now)
        if let duplicate = store.clips.first(where: { $0.duplicateKey == draft.duplicateKey }) {
            guard !duplicate.isTrashed, settings.allowsClip(collection: duplicate.collection) else {
                throw SavedClipError.duplicateClip
            }
            return SiriActionResult(message: String(localized: "This clip is already saved."), record: record(for: duplicate))
        }
        let saved = try await store.save(draft, replacing: nil, permitsApply: { [weak self] in
            guard let self else { return false }
            return permits() && settings.clipScopeRevision == revision && settings.allowsClip(collection: destination)
        })
        guard permits(), settings.clipScopeRevision == revision else {
            return SiriActionResult(message: String(localized: "Clip saved"), didCommit: true)
        }
        let status = saved.linkURL == nil
            ? String(localized: "Text saved.") + " " + String(localized: "No external content was fetched.")
            : String(localized: "Link saved.") + " " + String(localized: "The page has not been archived.")
        return SiriActionResult(message: status, record: record(for: saved), didCommit: true)
    }

    func read(id: String) async throws -> String {
        let revision = try permissionRevision()
        let clip = try await requireAllowed(rawID(id))
        let packet = try await Self.evidence(question: "", clips: [clip])
        guard try await requireAllowed(clip.id) == clip else { throw SavedClipError.staleClip }
        try validate(revision)
        let contents = packet.passages.map { "[\(fieldLabel($0.field))] \($0.excerpt)" }.joined(separator: "\n\n")
        return [clip.title, coverageLabel(clip), contents, coverageSummary(packet)].joined(separator: "\n\n")
    }

    func ask(question: String, collection: String? = nil) async throws -> String {
        let revision = try permissionRevision()
        guard !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SavedClipError.emptyContent
        }
        let clips = try await permittedClips(collection: collection)
        return try await answer(question: question, clips: clips, revision: revision)
    }

    func summarize(id: String) async throws -> String {
        let revision = try permissionRevision()
        let clip = try await requireAllowed(rawID(id))
        return try await answer(question: "", clips: [clip], revision: revision)
    }

    func prepareOrganization(id: String, collection: String, tags: [String]) async throws -> String {
        let revision = try permissionRevision()
        let original = try await requireAllowed(rawID(id))
        let destination = collection.trimmingCharacters(in: .whitespacesAndNewlines)
        let tags = SavedClip.normalizedTags(tags)
        guard settings.allowsClip(collection: destination) else { throw SiriFailure.disabled }
        guard destination.utf8.count <= 4096, tags.count <= 100,
            tags.allSatisfy({ $0.utf8.count <= 256 }) else { throw SavedClipError.contentTooLarge }
        try await store.reload()
        try validate(revision)
        guard store.clips.contains(original) else { throw SavedClipError.staleClip }
        var draft = original
        draft.collection = destination
        draft.tags = tags
        try review(original, draft, { [weak self] in
            guard let self else { return false }
            return permits() && settings.clipScopeRevision == revision
                && settings.allowsClip(collection: original.collection)
                && settings.allowsClip(collection: destination)
        })
        return String(localized: "Organization draft opened.") + " "
            + String(localized: "Review and save in Mycast to apply it.")
    }

    private func permittedClips(collection: String? = nil) async throws -> [SavedClip] {
        let revision = try permissionRevision()
        if let collection, !settings.allowsClip(collection: collection) { throw SiriFailure.disabled }
        let clips = try await store.readOnlyClips()
        try validate(revision)
        return clips.filter {
            !$0.isTrashed && settings.allowsClip(collection: $0.collection)
                && (collection == nil || $0.collection == collection)
        }
    }

    private func answer(question: String, clips: [SavedClip], revision: Int) async throws -> String {
        try validate(revision)
        let packet = try await Self.evidence(question: question, clips: clips)
        let live = try await permittedClips()
        try validate(revision)
        guard clips.allSatisfy({ live.contains($0) }) else { throw SavedClipError.staleClip }
        guard !packet.passages.isEmpty else {
            return String(localized: "No matching saved evidence was found in the shared clips.")
        }
        try validate(revision)
        let result = try await generate(packet)
        try validate(revision)
        let current = try await permittedClips()
        try validate(revision)
        let citations = try packet.validateCitations(
            result.citations, clips: current, scope: ClipEvidenceScope(allowedClipIDs: Set(current.map(\.id))))
        guard !result.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            result.answer.utf8.count <= 8_192 else { throw SiriFailure.unavailable }
        let sources = citations.enumerated().map { offset, passage in
            "[\(offset + 1)] \(passage.title) — \(fieldLabel(passage.field)) @\(passage.utf8Offset)\n\(passage.excerpt)"
        }.joined(separator: "\n\n")
        return [result.answer, String(localized: "Sources"), sources, coverageSummary(packet), result.route]
            .joined(separator: "\n\n")
    }

    @concurrent
    nonisolated private static func evidence(question: String, clips: [SavedClip]) async throws -> ClipEvidencePacket {
        try Task.checkCancellation()
        return try ClipEvidenceRetriever.retrieve(
            question: question, clips: clips, scope: ClipEvidenceScope(allowedClipIDs: Set(clips.map(\.id))),
            budget: ClipEvidenceBudget(contextBytes: 8_000, instructionBytes: 1_500, outputBytes: 2_048,
                                       maxClips: 8, maxPassages: 8, passageBytes: 900))
    }

    private func permissionRevision() throws -> Int {
        guard permits(), settings.allows(.clips) else { throw SiriFailure.disabled }
        return settings.clipScopeRevision
    }

    private func validate(_ revision: Int) throws {
        try Task.checkCancellation()
        guard permits(), settings.allows(.clips), settings.clipScopeRevision == revision else {
            throw SiriFailure.disabled
        }
    }

    private func rawID(_ scoped: String) throws -> UUID {
        guard let raw = SiriRecord.rawID(scoped, kind: .clip, bundleIdentifier: bundleIdentifier),
            let id = UUID(uuidString: raw) else { throw SiriFailure.staleReference }
        return id
    }

    private func fieldLabel(_ field: ClipEvidencePassage.Field) -> String {
        switch field {
        case .text: String(localized: "Text")
        case .notes: String(localized: "Notes")
        case .metadata: String(localized: "Metadata")
        }
    }

    private func coverageLabel(_ clip: SavedClip) -> String {
        if clip.linkURL != nil { return String(localized: "Link and saved notes only; the page is not archived.") }
        if clip.attachment != nil {
            return String(localized: "Saved text and attachment metadata only; attachment contents are not read.")
        }
        return String(localized: "Saved text and notes")
    }

    private func coverageSummary(_ packet: ClipEvidencePacket) -> String {
        let count = packet.coverage.includedClipCount
        let summary = String(localized: "Evidence from \(count) shared clips.") + " "
            + String(localized: "Only saved text and metadata were used.")
        return packet.coverage.hasOmissions
            ? summary + " " + String(localized: "Some saved material was omitted to fit the answer budget.") : summary
    }
}
