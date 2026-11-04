import AppIntents

struct SiriClipCollectionEntity: AppEntity {
    #if SIRI_AI_PREVIEW
    @available(macOS 27.3, *)
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    #endif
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
