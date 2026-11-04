import AppIntents
import SwiftUI

extension SiriWindowPlacement: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Window placement"
    static let caseDisplayRepresentations: [SiriWindowPlacement: DisplayRepresentation] = [
        .leftHalf: "Left Half", .rightHalf: "Right Half", .topHalf: "Top Half", .bottomHalf: "Bottom Half",
        .topLeftQuarter: "Top Left Quarter", .topRightQuarter: "Top Right Quarter",
        .bottomLeftQuarter: "Bottom Left Quarter", .bottomRightQuarter: "Bottom Right Quarter",
        .firstThird: "First Third", .centerThird: "Center Third", .lastThird: "Last Third",
        .firstTwoThirds: "First Two Thirds", .lastTwoThirds: "Last Two Thirds",
        .maximize: "Maximize", .center: "Center", .restore: "Restore Window",
        .nextDisplay: "Move to Next Display", .previousDisplay: "Move to Previous Display"
    ]
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriOpenQuicklinkIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Quicklink in Mycast"
    static let description = IntentDescription("Open a configured quicklink using supplied arguments without reading clipboard or selected text.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Quicklink", description: "The enabled quicklink configured in Mycast.") var target: SiriQuicklinkEntity
    @Parameter(title: "Argument names", description: "The quicklink’s named arguments in value order.", default: [])
    var names: [String]
    @Parameter(title: "Argument values", description: "One supplied value for each argument name, in matching order.", default: [])
    var values: [String]
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let arguments = try SiriArgumentPolicy.arguments(names: names, values: values)
        let result = try await siri.perform(.openQuicklink(id: target.id, arguments: arguments))
        return .result(dialog: "\(result.message)", view: SiriResultView(message: result.message, title: nil))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriPlaceWindowIntent: AppIntent {
    static let title: LocalizedStringResource = "Place Application Window with Mycast"
    static let description = IntentDescription("Move a window belonging to the named application using Mycast’s window controls.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Application", description: "The installed application whose window should move.")
    var application: SiriApplicationEntity
    @Parameter(title: "Placement", description: "The requested window size, position, or display.")
    var placement: SiriWindowPlacement
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.placeWindow(applicationID: application.id, placement: placement))
        return .result(dialog: "\(result.message)", view: SiriResultView(message: result.message, title: nil))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriRunLayoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Apply Window Layout with Mycast"
    static let description = IntentDescription("Apply an existing saved window layout and report any partial completion.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Window layout", description: "The existing layout saved in Mycast.") var target: SiriWindowLayoutEntity
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.runLayout(id: target.id))
        return .result(dialog: "\(result.message)", view: SiriResultView(message: result.message, title: nil))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
@AppIntent(.tool)
#endif
struct SiriRunShortcutIntent: AppIntent {
    static let title: LocalizedStringResource = "Run Apple Shortcut with Mycast"
    static let description = IntentDescription("Run a shortcut from the current user’s Shortcuts library and wait for its result.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Apple Shortcut", description: "The saved Apple Shortcut to run, preserving its own permission prompts.")
    var target: SiriAppleShortcutEntity
    @Dependency private var siri: SiriCoordinator

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let result = try await siri.perform(.runShortcut(id: target.id))
        return .result(dialog: "\(result.message)", view: SiriResultView(message: result.message, title: nil))
    }
}

#if SIRI_AI_PREVIEW
@available(macOS 27.3, *)
#endif
struct MycastAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SiriFindNotesIntent(), phrases: ["Find notes in \(.applicationName)"],
                    shortTitle: "Find Notes", systemImageName: "note.text")
        AppShortcut(intent: SiriFindClipsIntent(), phrases: ["Find clips in \(.applicationName)"],
                    shortTitle: "Find Clips", systemImageName: "doc.on.clipboard")
        AppShortcut(intent: SiriCreateNoteIntent(), phrases: ["Create a note in \(.applicationName)"],
                    shortTitle: "Create Note", systemImageName: "square.and.pencil")
        AppShortcut(intent: SiriStartRecordingIntent(), phrases: ["Start recording in \(.applicationName)"],
                    shortTitle: "Start Recording", systemImageName: "mic")
        AppShortcut(intent: SiriStopRecordingIntent(), phrases: ["Stop recording in \(.applicationName)"],
                    shortTitle: "Stop Recording", systemImageName: "stop.circle")
        AppShortcut(intent: SiriOpenApplicationIntent(), phrases: ["Launch an app with \(.applicationName)"],
                    shortTitle: "Launch Application", systemImageName: "app")
        AppShortcut(intent: SiriOpenQuicklinkIntent(), phrases: ["Open a quicklink in \(.applicationName)"],
                    shortTitle: "Open Quicklink", systemImageName: "link")
        AppShortcut(intent: SiriPlaceWindowIntent(), phrases: ["Place a window with \(.applicationName)"],
                    shortTitle: "Place Window", systemImageName: "macwindow")
        AppShortcut(intent: SiriRunLayoutIntent(), phrases: ["Apply a layout with \(.applicationName)"],
                    shortTitle: "Apply Layout", systemImageName: "rectangle.3.group")
        AppShortcut(intent: SiriRunShortcutIntent(), phrases: ["Run a shortcut with \(.applicationName)"],
                    shortTitle: "Run Shortcut", systemImageName: "command")
    }
}
