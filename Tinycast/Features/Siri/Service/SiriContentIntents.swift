import AppIntents
import SwiftUI

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriCreateNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Create Note in My Launcher"
    static let description = IntentDescription("Create a Markdown note from supplied text and open it for review.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Title", description: "An optional title for the new note.", default: "") var name: String
    @Parameter(title: "Text", description: "The text to save in the new Markdown note.") var text: String
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ReturnsValue<SiriNoteEntity?> & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.createNote(title: name, text: text))
        let entity = result.record.map { SiriNoteEntity(record: $0, scope: siri.bundleIdentifier) }
        return .result(value: entity, dialog: "\(result.message)",
                       view: SiriResultView(message: result.message, title: result.record?.title))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriSummarizeNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Summarize Note in My Launcher"
    static let description = IntentDescription("Create a separate summary note for review without replacing the source.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Note", description: "The shared note to summarize, including unsaved editor changes.")
    var target: SiriNoteEntity
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ReturnsValue<SiriNoteEntity?> & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.summarize(kind: .note, id: target.id))
        let entity = result.record.map { SiriNoteEntity(record: $0, scope: siri.bundleIdentifier) }
        return .result(value: entity, dialog: "\(result.message)",
                       view: SiriResultView(message: result.message, title: result.record?.title))
    }
}
