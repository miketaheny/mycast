import AppIntents

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriAskClipsIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Saved Clips in Mycast"
    static let description = IntentDescription("Answer a question using saved clip evidence and citations.")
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
