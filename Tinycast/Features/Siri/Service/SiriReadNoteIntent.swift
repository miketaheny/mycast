import AppIntents

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriReadNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Read Note in My Launcher"
    static let description = IntentDescription("Return a shared note’s current text for explicitly requested use in another app.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .background
    @Parameter(title: "Note", description: "The shared note whose text should be returned, including unsaved changes.")
    var target: SiriNoteEntity
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let records = try await siri.records(kind: .note, identifiers: [target.id])
        guard let record = records.first else { throw SiriFailure.staleReference }
        return .result(value: record.text)
    }
}
