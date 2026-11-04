import AppIntents

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriPrepareClipOrganizationIntent: AppIntent {
    static let title: LocalizedStringResource = "Review Clip Organization in Mycast"
    static let description = IntentDescription("Prepare collection and tag changes for review without saving them.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Saved clip", description: "The exact clip to prepare for review without saving changes.")
    var target: SiriClipEntity
    @Parameter(title: "Collection", description: "The shared collection proposed for this clip.")
    var collection: SiriClipCollectionEntity
    @Parameter(title: "Tags", description: "The complete proposed tag list; changes require Save in Mycast.")
    var tags: [String]
    @Dependency private var siri: SiriCoordinator
    @Dependency private var clips: SavedClipIntelligenceService

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let name = try collection.collectionName(scope: siri.bundleIdentifier)
        let message = try await clips.prepareOrganization(id: target.id, collection: name, tags: tags)
        return .result(dialog: "\(message)")
    }
}
