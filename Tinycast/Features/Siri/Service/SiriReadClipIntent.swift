import AppIntents

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriReadClipIntent: AppIntent {
    static let title: LocalizedStringResource = "Read Saved Clip in Mycast"
    static let description = IntentDescription("Return a saved clip’s retained text and coverage without fetching its webpage.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .background
    @Parameter(title: "Saved clip", description: "The saved clip whose retained content should be read.")
    var target: SiriClipEntity
    @Dependency private var clips: SavedClipIntelligenceService

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: try await clips.read(id: target.id))
    }
}
