import AppIntents

struct SiriClipCollectionEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Clip Collection"
    static let defaultQuery = SiriClipCollectionQuery()
    let id: String
    @Property(title: "Name") var name: String

    init(name: String, scope: String) {
        id = scope + ":clipCollection:" + Data(name.utf8).base64EncodedString()
        self.name = name
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name.isEmpty ? String(localized: "Unfiled Clips") : name)")
    }

    func collectionName(scope: String) throws -> String {
        let prefix = scope + ":clipCollection:"
        guard id.hasPrefix(prefix),
            let data = Data(base64Encoded: String(id.dropFirst(prefix.count))),
            let collection = String(data: data, encoding: .utf8)
        else { throw SiriFailure.staleReference }
        return collection
    }
}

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
