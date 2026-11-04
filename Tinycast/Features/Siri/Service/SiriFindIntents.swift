import AppIntents
import SwiftUI

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriFindNotesIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Notes in Mycast"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .background
    @Parameter(title: "Search") var query: String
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
struct SiriFindClipsIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Clips in Mycast"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .background
    @Parameter(title: "Search", description: "Words to find in saved clip titles, content, tags, or notes.")
    var query: String
    @Parameter(title: "Collection", description: "An optional shared collection to search.")
    var collection: SiriClipCollectionEntity?
    @Dependency private var siri: SiriCoordinator
    @Dependency private var clips: SavedClipIntelligenceService

    func perform() async throws -> some IntentResult & ReturnsValue<[SiriClipEntity]> & ShowsSnippetView {
        let name = try collection?.collectionName(scope: siri.bundleIdentifier)
        let matches = try await clips.find(query: query, collection: name)
        let records = Array(matches.prefix(20))
        return .result(value: records.map { SiriClipEntity(record: $0, scope: siri.bundleIdentifier) },
                       view: SiriClipSearchResultView(
                        records: records, total: matches.count, scope: siri.bundleIdentifier))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriFindRecordingsIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Recordings in Mycast"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .background
    @Parameter(title: "Search") var query: String
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ReturnsValue<[SiriRecordingEntity]> & ShowsSnippetView {
        let records = try await siri.records(kind: .recording, matching: query)
        return .result(value: records.map { SiriRecordingEntity(record: $0, scope: siri.bundleIdentifier) },
                       view: SiriSearchResultView(titles: records.map(\.title)))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriOpenNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Note in Mycast"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Note") var target: SiriNoteEntity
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
struct SiriOpenClipIntent: AppIntent {
    static let title: LocalizedStringResource = "Preview Saved Clip in Mycast"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Saved clip") var target: SiriClipEntity
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.open(kind: .clip, id: target.id))
        return .result(dialog: "\(result.message)",
                       view: SiriResultView(message: result.message, title: result.record?.title))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriOpenRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Recording in Mycast"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Recording") var target: SiriRecordingEntity
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.open(kind: .recording, id: target.id))
        return .result(dialog: "\(result.message)",
                       view: SiriResultView(message: result.message, title: result.record?.title))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriOpenApplicationIntent: AppIntent {
    static let title: LocalizedStringResource = "Launch Application in Mycast"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Application") var target: SiriApplicationEntity
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.open(kind: .application, id: target.id))
        return .result(dialog: "\(result.message)",
                       view: SiriResultView(message: result.message, title: result.record?.title))
    }
}
