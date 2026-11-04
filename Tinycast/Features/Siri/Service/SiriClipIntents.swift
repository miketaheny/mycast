import AppIntents

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriReadClipIntent: AppIntent {
    static let title: LocalizedStringResource = "Read Saved Clip in Mycast"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .background
    @Parameter(title: "Saved clip", description: "The saved clip whose retained content should be read.")
    var target: SiriClipEntity
    @Dependency private var clips: SavedClipIntelligenceService

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: try await clips.read(id: target.id))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriAskClipsIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Saved Clips in Mycast"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .background
    @Parameter(title: "Question", description: "A question to answer from saved clip evidence, with citations.")
    var question: String
    @Parameter(title: "Collection", description: "An optional shared collection that limits the evidence.")
    var collection: SiriClipCollectionEntity?
    @Dependency private var siri: SiriCoordinator
    @Dependency private var clips: SavedClipIntelligenceService

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let name = try collection?.collectionName(scope: siri.bundleIdentifier)
        return .result(value: try await clips.ask(question: question, collection: name))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriPrepareClipOrganizationIntent: AppIntent {
    static let title: LocalizedStringResource = "Review Clip Organization in Mycast"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Saved clip", description: "The exact clip to prepare for review without saving changes.")
    var target: SiriClipEntity
    @Parameter(title: "Collection", description: "The shared collection proposed for this clip.")
    var collection: SiriClipCollectionEntity
    @Parameter(title: "Tags", description: "The complete proposed tag list. Changes require Save in Mycast.")
    var tags: [String]
    @Dependency private var siri: SiriCoordinator
    @Dependency private var clips: SavedClipIntelligenceService

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let name = try collection.collectionName(scope: siri.bundleIdentifier)
        let message = try await clips.prepareOrganization(id: target.id, collection: name, tags: tags)
        return .result(dialog: "\(message)")
    }
}
