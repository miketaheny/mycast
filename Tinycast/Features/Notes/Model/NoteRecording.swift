import Foundation

struct NoteRecording: Codable, Equatable, Identifiable, Sendable {
    enum Status: String, Codable, Sendable {
        case recording, ready, transcribing, transcribed, generating, failed

        var isInterruptedOnLaunch: Bool {
            self == .recording || self == .transcribing || self == .generating
        }
    }

    let id: UUID
    let createdAt: Date
    var title: String
    var duration: TimeInterval = 0
    var personalNotes = ""
    var transcript = ""
    var summary = ""
    var summaryTranscript = ""
    var summaryModel: String?
    var status: Status = .recording
    var failure: String?

    var summaryIsCurrent: Bool { !summary.isEmpty && summaryTranscript == transcript }

    var metadata: Self {
        var result = self
        result.personalNotes = ""
        result.transcript = ""
        result.summary = ""
        result.summaryTranscript = ""
        return result
    }

    func recovered(message: String) -> Self {
        guard status.isInterruptedOnLaunch else { return self }
        var result = self
        result.status = transcript.isEmpty ? .ready : .transcribed
        result.failure = message
        return result
    }
}
