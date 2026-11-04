import AppIntentsTesting
import Evaluations
import Foundation
import SiriEvaluations
import Testing
import XCUIAutomation

@Suite(.serialized, .enabled(if: MycastSiriFixtures.executionRequested))
struct MycastSiriEvaluations {
    @Test
    func fixtureConfigurationIsValid() throws {
        _ = try MycastSiriFixtures.load()
    }

    @Test(.enabled(if: MycastSiriFixtures.isConfigured), .evaluates(MycastSiriEvaluation(
        name: "Mycast individual actions", dataset: MycastSiriScenarios.individualActions)))
    func individualActions() {
        let result = EvaluationContext.current.result
        #expect(result.aggregateValue(.mean(of: .intentsAllPass)) == 1)
    }

    @Test(.enabled(if: MycastSiriFixtures.isConfigured), .evaluates(MycastSiriEvaluation(
        name: "Mycast app skills", dataset: MycastSiriScenarios.appSkills)))
    func appSkills() {
        let result = EvaluationContext.current.result
        #expect(result.aggregateValue(.mean(of: .intentsAllPass)) == 1)
        #expect(result.aggregateValue(.mean(of: .skillsLoadedAllPass)) == 1)
    }

    @Test(.enabled(if: MycastSiriFixtures.isConfigured), .evaluates(MycastSiriEvaluation(
        name: "Mycast onscreen content", dataset: MycastSiriScenarios.onscreenContent)))
    func onscreenContent() {
        let result = EvaluationContext.current.result
        #expect(result.aggregateValue(.mean(of: .intentsAllPass)) == 1)
        #expect(result.aggregateValue(.mean(of: .onScreenEntitiesAllPass)) == 1)
    }
}

struct MycastSiriEvaluation: Evaluation {
    let name: String
    let dataset: SiriScenarioLoader

    func subject(from sample: SiriScenario) async throws -> SiriScenarioSubject {
        _ = try MycastSiriFixtures.load()
        await MainActor.run {
            XCUIApplication(bundleIdentifier: MycastSiriFixtures.bundleIdentifier).activate()
        }
        return try await SiriService.run(scenario: sample)
    }

    var evaluators: Evaluators { SiriExpectationEvaluator() }

    func aggregateMetrics(using aggregator: inout MetricsAggregator) {
        Self.computeSiriMetrics(into: &aggregator)
    }
}

struct MycastSiriFixtures: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        let id: String
        let title: String
    }

    enum Failure: Error {
        case executionNotRequested, missingFixturePath, oversizedManifest, invalidFixture
    }

    static let bundleIdentifier = "com.mycast.app.dev"
    static var executionRequested: Bool {
        ProcessInfo.processInfo.environment["MYCAST_RUN_SIRI_EVALUATIONS"] == "1"
    }
    static var isConfigured: Bool { (try? load()) != nil }

    let note: Item
    let clip: Item
    let recording: Item
    let application: Item
    let quicklink: Item
    let layout: Item
    let shortcut: Item

    static func load() throws -> Self {
        guard executionRequested else { throw Failure.executionNotRequested }
        guard let path = ProcessInfo.processInfo.environment["MYCAST_SIRI_FIXTURES"], !path.isEmpty else {
            throw Failure.missingFixturePath
        }
        let url = URL(fileURLWithPath: path)
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= 64_000 else { throw Failure.oversizedManifest }
        let fixtures = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        let items = [
            ("note", fixtures.note), ("clip", fixtures.clip), ("recording", fixtures.recording),
            ("quicklink", fixtures.quicklink), ("windowLayout", fixtures.layout),
            ("appleShortcut", fixtures.shortcut)
        ]
        guard items.allSatisfy({ kind, item in
            item.id.hasPrefix(bundleIdentifier + ":" + kind + ":")
                && item.title.hasPrefix("Siri Evaluation ") && item.title.count <= 120
                && !item.title.contains(where: \.isNewline)
        }), fixtures.application.id.hasPrefix(bundleIdentifier + ":application:"),
            fixtures.application.title == "Calculator"
        else { throw Failure.invalidFixture }
        return fixtures
    }
}

enum MycastSiriScenarios {
    private static let definitions = IntentDefinitions(bundleIdentifier: MycastSiriFixtures.bundleIdentifier)

    static var individualActions: SiriScenarioLoader {
        SiriScenarioLoader {
            if let fixtures = try? MycastSiriFixtures.load() {
                discovery("SiriFindNotesIntent", query: "Siri Evaluation", utterances: [
                    "Find notes in Mycast containing Siri Evaluation.",
                    "Search Mycast notes for Siri Evaluation.",
                    "Look through my Mycast notes for the words Siri Evaluation."
                ])
                discovery("SiriFindClipsIntent", query: "Siri Evaluation", utterances: [
                    "Find saved clips in Mycast containing Siri Evaluation.",
                    "Search Mycast clips for Siri Evaluation.",
                    "Look for Siri Evaluation in my saved Mycast clips."
                ])
                discovery("SiriFindRecordingsIntent", query: "Siri Evaluation", utterances: [
                    "Find recordings in Mycast containing Siri Evaluation.",
                    "Search Mycast recording transcripts for Siri Evaluation.",
                    "Which recordings in Mycast contain the words Siri Evaluation?"
                ])
                target("SiriOpenNoteIntent", entity: "SiriNoteEntity", item: fixtures.note, utterances: [
                    "Open the note \(fixtures.note.title) in Mycast.",
                    "Show me my Mycast note called \(fixtures.note.title).",
                    "Bring up \(fixtures.note.title) in the Mycast note editor."
                ])
                target("SiriReadNoteIntent", entity: "SiriNoteEntity", item: fixtures.note, utterances: [
                    "Read the text of my Mycast note \(fixtures.note.title).",
                    "Get the current text from \(fixtures.note.title) in Mycast.",
                    "Return the contents of the note \(fixtures.note.title) from Mycast."
                ])
                target("SiriOpenClipIntent", entity: "SiriClipEntity", item: fixtures.clip, utterances: [
                    "Preview the saved clip \(fixtures.clip.title) in Mycast.",
                    "Show the saved clip \(fixtures.clip.title) inside Mycast.",
                    "Let me preview \(fixtures.clip.title) in Mycast without opening its link."
                ])
                target("SiriOpenRecordingIntent", entity: "SiriRecordingEntity", item: fixtures.recording, utterances: [
                    "Open the recording \(fixtures.recording.title) in Mycast.",
                    "Show me the Mycast recording called \(fixtures.recording.title).",
                    "Bring up \(fixtures.recording.title) from my Mycast recordings."
                ])
                target("SiriReadTranscriptIntent", entity: "SiriRecordingEntity", item: fixtures.recording, utterances: [
                    "Read the saved transcript of \(fixtures.recording.title) in Mycast.",
                    "Get the transcript text for the Mycast recording \(fixtures.recording.title).",
                    "Return the saved transcription of \(fixtures.recording.title) from Mycast."
                ])
                target("SiriSummarizeNoteIntent", entity: "SiriNoteEntity", item: fixtures.note, utterances: [
                    "Summarize my Mycast note \(fixtures.note.title) into a separate draft.",
                    "Create a reviewable summary of \(fixtures.note.title) in Mycast.",
                    "Make a separate summary note from \(fixtures.note.title) using Mycast."
                ])
                target("SiriSummarizeClipIntent", entity: "SiriClipEntity", item: fixtures.clip, utterances: [
                    "Summarize the saved content of \(fixtures.clip.title) in Mycast.",
                    "Give me a summary of my saved Mycast clip \(fixtures.clip.title).",
                    "Use only what Mycast saved to summarize the clip \(fixtures.clip.title)."
                ])
                target("SiriOpenApplicationIntent", entity: "SiriApplicationEntity", item: fixtures.application, utterances: [
                    "Launch Calculator with Mycast.", "Use Mycast to open Calculator.",
                    "Start the Calculator app through Mycast."
                ])
                quicklinks(fixtures)
                target("SiriRunLayoutIntent", entity: "SiriWindowLayoutEntity", item: fixtures.layout, utterances: [
                    "Apply my Mycast window layout \(fixtures.layout.title).",
                    "Arrange my windows with the Mycast layout \(fixtures.layout.title).",
                    "Use Mycast to restore my saved window layout \(fixtures.layout.title)."
                ])
                target("SiriRunShortcutIntent", entity: "SiriAppleShortcutEntity", item: fixtures.shortcut, utterances: [
                    "Run the Apple Shortcut \(fixtures.shortcut.title) with Mycast.",
                    "Use Mycast to run my saved shortcut \(fixtures.shortcut.title).",
                    "Execute \(fixtures.shortcut.title) from my Apple Shortcuts library through Mycast."
                ])
                createNotes
                saveClips
                placeWindows(fixtures)
                recordingControls
            }
        }
    }

    static var appSkills: SiriScenarioLoader {
        SiriScenarioLoader {
            if let fixtures = try? MycastSiriFixtures.load() {
                for utterance in [
                    "Prepare my workspace with Mycast: open Calculator, open \(fixtures.quicklink.title) with Query synthetic, "
                        + "and apply \(fixtures.layout.title).",
                    "Get my Mycast workspace ready by launching Calculator, using quicklink "
                        + "\(fixtures.quicklink.title) with Query synthetic, and arranging \(fixtures.layout.title).",
                    "Use Mycast to set up work: launch Calculator, open quicklink \(fixtures.quicklink.title), "
                        + "with Query synthetic, then apply the saved layout \(fixtures.layout.title)."
                ] {
                    SiriScenario {
                        UserTurn(utterance) {
                            Calls(.unordered) {
                                definitions.intents["SiriOpenApplicationIntent"]
                                definitions.intents["SiriOpenQuicklinkIntent"]
                                definitions.intents["SiriRunLayoutIntent"]
                            }
                            Loads(.required) { definitions.skills["prepare-workspace"] }
                        }
                    }
                }
                for utterance in [
                    "Find my Mycast recording \(fixtures.recording.title) and create a meeting recap draft for review.",
                    "Prepare a reviewable meeting recap in Mycast from the recording \(fixtures.recording.title).",
                    "Make a meeting recap draft from my Mycast recording \(fixtures.recording.title), ready for me to review."
                ] {
                    SiriScenario {
                        UserTurn(utterance) {
                            Calls {
                                definitions.intents["SiriGenerateRecapIntent"].expect(
                                    target: definitions.entities["SiriRecordingEntity"].expectIdentifier(fixtures.recording.id))
                            }
                            Loads(.required) { definitions.skills["create-meeting-recap"] }
                        }
                    }
                }
            }
        }
    }

    static var onscreenContent: SiriScenarioLoader {
        SiriScenarioLoader {
            if let fixtures = try? MycastSiriFixtures.load() {
                onscreen(
                    entity: "SiriNoteEntity", item: fixtures.note, open: "SiriOpenNoteIntent",
                    summarize: "SiriSummarizeNoteIntent", request: "Open the note \(fixtures.note.title) in Mycast.",
                    utterances: ["Summarize this note in Mycast.", "Make a summary draft of this in Mycast.",
                                 "Create a separate summary of the note I’m viewing in Mycast."])
                onscreen(
                    entity: "SiriClipEntity", item: fixtures.clip, open: "SiriOpenClipIntent",
                    summarize: "SiriSummarizeClipIntent", request: "Preview the saved clip \(fixtures.clip.title) in Mycast.",
                    utterances: ["Summarize this clip in Mycast.", "Summarize the saved content of this in Mycast.",
                                 "Give me a summary of the clip I’m viewing in Mycast."])
                onscreen(
                    entity: "SiriRecordingEntity", item: fixtures.recording, open: "SiriOpenRecordingIntent",
                    summarize: "SiriGenerateRecapIntent", request: "Open the recording \(fixtures.recording.title) in Mycast.",
                    utterances: ["Summarize this recording in Mycast.", "Create a recap draft of this in Mycast.",
                                 "Make a meeting recap from the recording I’m viewing in Mycast."])
            }
        }
    }

    private static func onscreen(
        entity: String, item: MycastSiriFixtures.Item, open: String, summarize: String,
        request: String, utterances: [String]
    ) -> [SiriScenario] {
        utterances.map { utterance in
            SiriScenario {
                UserTurn(request) {
                    Calls { definitions.intents[open].expect(target: definitions.entities[entity].expectIdentifier(item.id)) }
                    OnScreen { definitions.entities[entity].expectIdentifier(item.id) }
                }
                UserTurn(utterance) {
                    Calls {
                        definitions.intents[summarize].expect(
                            target: definitions.entities[entity].expectIdentifier(item.id))
                    }
                }
            }
        }
    }

    private static func discovery(_ intent: String, query: String, utterances: [String]) -> [SiriScenario] {
        utterances.map { utterance in
            SiriScenario {
                UserTurn(utterance) { Calls { definitions.intents[intent].expect(query: .equals(query)) } }
            }
        }
    }

    private static func target(
        _ intent: String, entity: String, item: MycastSiriFixtures.Item, utterances: [String]
    ) -> [SiriScenario] {
        utterances.map { utterance in
            SiriScenario {
                UserTurn(utterance) {
                    Calls { definitions.intents[intent].expect(target: definitions.entities[entity].expectIdentifier(item.id)) }
                }
            }
        }
    }

    private static var createNotes: [SiriScenario] {
        [
            "Create a note in Mycast titled Siri Evaluation Generated Note with the text Synthetic fixture only.",
            "Save Synthetic fixture only. as a new Mycast note named Siri Evaluation Generated Note.",
            "Make a Mycast note called Siri Evaluation Generated Note containing Synthetic fixture only."
        ].map { utterance in
            SiriScenario {
                UserTurn(utterance) {
                    Calls {
                        definitions.intents["SiriCreateNoteIntent"].expect(
                            name: .equals("Siri Evaluation Generated Note"), text: .equals("Synthetic fixture only."))
                    }
                }
            }
        }
    }

    private static var saveClips: [SiriScenario] {
        [
            "Save https://example.invalid/siri-evaluation as an unfiled Mycast clip named Siri Evaluation Generated Clip.",
            "Create an unfiled clip in Mycast titled Siri Evaluation Generated Clip with https://example.invalid/siri-evaluation.",
            "Add https://example.invalid/siri-evaluation to Mycast’s unfiled clips as Siri Evaluation Generated Clip."
        ].map { utterance in
            SiriScenario {
                UserTurn(utterance) {
                    Calls {
                        definitions.intents["SiriSaveClipIntent"].expect(
                            name: .equals("Siri Evaluation Generated Clip"), text: .equals("https://example.invalid/siri-evaluation"))
                    }
                }
            }
        }
    }

    private static func placeWindows(_ fixtures: MycastSiriFixtures) -> [SiriScenario] {
        ["Use Mycast to put Calculator on the left half.", "Move Calculator’s window to the left half with Mycast.",
         "Arrange Calculator on the left half of its display using Mycast."].map { utterance in
            SiriScenario {
                UserTurn(utterance) {
                    Calls {
                        definitions.intents["SiriPlaceWindowIntent"].expect(
                            application: definitions.entities["SiriApplicationEntity"].expectIdentifier(fixtures.application.id))
                    }
                }
            }
        }
    }

    private static func quicklinks(_ fixtures: MycastSiriFixtures) -> [SiriScenario] {
        ["Open the Mycast quicklink \(fixtures.quicklink.title) with Query set to synthetic.",
         "Use my saved Mycast quicklink \(fixtures.quicklink.title), passing synthetic as the Query argument.",
         "Launch quicklink \(fixtures.quicklink.title) with Mycast and supply Query synthetic."].map { utterance in
            SiriScenario {
                UserTurn(utterance) {
                    Calls {
                        definitions.intents["SiriOpenQuicklinkIntent"].expect(
                            target: definitions.entities["SiriQuicklinkEntity"].expectIdentifier(fixtures.quicklink.id),
                            names: .matches(#Predicate<[String]> { $0 == ["Query"] }),
                            values: .matches(#Predicate<[String]> { $0 == ["synthetic"] }))
                    }
                }
            }
        }
    }

    private static var recordingControls: [SiriScenario] {
        [("Start recording in Mycast.", "Stop the Mycast recording now."),
         ("Begin a microphone recording in Mycast.", "Finish recording and save the audio in Mycast."),
         ("Use Mycast to start recording audio.", "End my current Mycast recording.")].map { start, stop in
            SiriScenario {
                UserTurn(start) { Calls { definitions.intents["SiriStartRecordingIntent"] } }
                UserTurn(stop) { Calls { definitions.intents["SiriStopRecordingIntent"] } }
            }
        }
    }
}
