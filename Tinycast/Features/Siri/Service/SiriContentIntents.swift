import AppIntents
import SwiftUI

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriCreateNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Create Note in Mycast"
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
struct SiriSaveClipIntent: AppIntent {
    static let title: LocalizedStringResource = "Save Text or Link as Clip in Mycast"
    static let description = IntentDescription("Save supplied text or a URL as a clip without fetching its webpage.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Title", description: "An optional title for the saved clip.", default: "")
    var name: String
    @Parameter(title: "Text", description: "Supplied text or a URL; saving a link does not fetch its page.")
    var text: String
    @Parameter(title: "Collection", description: "An optional shared destination collection; otherwise Unfiled Clips.")
    var collection: SiriClipCollectionEntity?
    @Dependency private var siri: SiriCoordinator
    @Dependency private var clips: SavedClipIntelligenceService

    func perform() async throws -> some IntentResult & ReturnsValue<SiriClipEntity?> & ProvidesDialog & ShowsSnippetView {
        let destination = try collection?.collectionName(scope: siri.bundleIdentifier) ?? ""
        let result = try await clips.save(title: name, text: text, collection: destination)
        let entity = result.record.map { SiriClipEntity(record: $0, scope: siri.bundleIdentifier) }
        return .result(value: entity, dialog: "\(result.message)",
                       view: SiriResultView(message: result.message, title: result.record?.title))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriStartRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Recording in Mycast"
    static let description = IntentDescription("Start microphone recording after Mycast confirms permission and capture.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ReturnsValue<SiriRecordingEntity?> & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.startRecording)
        let entity = result.record.map { SiriRecordingEntity(record: $0, scope: siri.bundleIdentifier) }
        return .result(value: entity, dialog: "\(result.message)",
                       view: SiriResultView(message: result.message, title: result.record?.title))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriStopRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Recording in Mycast"
    static let description = IntentDescription(
        "Stop the active recording and save its audio; transcription may still be processing.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ReturnsValue<SiriRecordingEntity?> & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.stopRecording)
        let entity = result.record.map { SiriRecordingEntity(record: $0, scope: siri.bundleIdentifier) }
        return .result(value: entity, dialog: "\(result.message)",
                       view: SiriResultView(message: result.message, title: result.record?.title))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriSummarizeNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Summarize Note in Mycast"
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

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriSummarizeClipIntent: AppIntent {
    static let title: LocalizedStringResource = "Summarize Clip in Mycast"
    static let description = IntentDescription("Summarize only the retained content of a saved clip.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Clip", description: "The saved clip to summarize using its retained content only.")
    var target: SiriClipEntity
    @Dependency private var clips: SavedClipIntelligenceService

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: try await clips.summarize(id: target.id))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriReadTranscriptIntent: AppIntent {
    static let title: LocalizedStringResource = "Read Recording Transcript in Mycast"
    static let description = IntentDescription("Return a recording’s saved transcript without generating or sending anything.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .background
    @Parameter(title: "Recording", description: "The shared recording whose saved transcript should be returned.")
    var target: SiriRecordingEntity
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let result = try await siri.perform(.readTranscript(id: target.id))
        return .result(value: result.text ?? "")
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriGenerateRecapIntent: AppIntent {
    static let title: LocalizedStringResource = "Generate Recording Recap in Mycast"
    static let description = IntentDescription("Create a reviewable recap note from a recording’s existing transcript.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Recording", description: "The shared recording to use as the recap source.")
    var target: SiriRecordingEntity
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ReturnsValue<SiriNoteEntity?> & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.generateRecap(id: target.id))
        let entity = result.record.map { SiriNoteEntity(record: $0, scope: siri.bundleIdentifier) }
        return .result(value: entity, dialog: "\(result.message)",
                       view: SiriResultView(message: result.message, title: result.record?.title))
    }
}
