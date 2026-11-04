import AppIntents

struct SiriClipCollectionQuery: EntityStringQuery {
    @Dependency private var siri: SiriCoordinator
    @Dependency private var clips: SavedClipIntelligenceService

    func entities(for identifiers: [String]) async throws -> [SiriClipCollectionEntity] {
        let requested = Set(identifiers)
        return try await collections().filter { requested.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [SiriClipCollectionEntity] {
        try await collections().filter {
            string.isEmpty || $0.name.range(of: string, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }.prefix(20).map { $0 }
    }

    func suggestedEntities() async throws -> [SiriClipCollectionEntity] {
        Array(try await collections().prefix(20))
    }

    private func collections() async throws -> [SiriClipCollectionEntity] {
        let records = try await clips.records()
        let names = Set(records.compactMap { $0.clipMetadata?.collection })
        return names.sorted().map { SiriClipCollectionEntity(name: $0, scope: siri.bundleIdentifier) }
    }
}
