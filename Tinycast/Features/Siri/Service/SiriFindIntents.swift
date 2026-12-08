import AppIntents
import SwiftUI

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriFindNotesIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Notes in My Launcher"
    static let description = IntentDescription("Find shared notes by words in their title or current text.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .background
    @Parameter(title: "Search", description: "Words to match in shared note titles or text.") var query: String
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ReturnsValue<[SiriNoteEntity]> & ShowsSnippetView {
        let records = try await siri.records(kind: .note, matching: query)
        return .result(value: records.map { SiriNoteEntity(record: $0, scope: siri.bundleIdentifier) },
                       view: SiriSearchResultView(titles: records.map(\.title)))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriOpenNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Note in My Launcher"
    static let description = IntentDescription("Open the exact shared note in My Launcher’s note editor.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Note", description: "The shared note to open for reading or editing.") var target: SiriNoteEntity
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.open(kind: .note, id: target.id))
        return .result(dialog: "\(result.message)",
                       view: SiriResultView(message: result.message, title: result.record?.title))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriOpenApplicationIntent: AppIntent {
    static let title: LocalizedStringResource = "Launch Application in My Launcher"
    static let description = IntentDescription("Open the selected installed application, resolving duplicate names by identity.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Application", description: "The exact installed application to launch.") var target: SiriApplicationEntity
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.open(kind: .application, id: target.id))
        return .result(dialog: "\(result.message)",
                       view: SiriResultView(message: result.message, title: result.record?.title))
    }
}
