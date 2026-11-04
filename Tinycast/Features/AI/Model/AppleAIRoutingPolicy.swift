import Foundation

enum AppleAIWorkload: Sendable {
    case chat
    case textTransformation
    case recordingNotes
}

enum AppleAIRoutingPolicy {
    static let localByteLimit = 6_000
    static let requestByteLimit = 100_000
    static let localOutputTokens = 1_024
    static let tokenReserve = 256

    static func unavailability(for selection: AIModelSelection, workload: AppleAIWorkload) -> String? {
        guard workload == .recordingNotes,
            selection == .appleAutomatic || selection == .privateCloudCompute
        else { return nil }
        return String(localized: "Private Cloud Compute recording recaps are unavailable pending accuracy validation.")
    }

    static func selection(
        workload: AppleAIWorkload, inputBytes: Int, localFits: Bool
    ) -> AIModelSelection {
        if workload == .recordingNotes || inputBytes > localByteLimit || !localFits {
            return .privateCloudCompute
        }
        return .appleIntelligence
    }

    static func inputBytes(_ request: AIRequest) -> Int {
        (request.instructions?.utf8.count ?? 0)
            + request.messages.reduce(0) { $0 + $1.text.utf8.count }
    }

    static func chunkByteLimit(for selection: AIModelSelection) -> Int {
        selection == .privateCloudCompute ? 24_000 : 3_000
    }

    static func extractionOutputTokens(for selection: AIModelSelection) -> Int {
        selection == .privateCloudCompute ? 1_024 : 512
    }

    static func synthesisOutputTokens(for selection: AIModelSelection) -> Int {
        selection == .privateCloudCompute ? 2_048 : 1_024
    }

    static func accepts(_ request: AIRequest) -> Bool {
        !request.webSearch && request.tools.isEmpty
            && request.messages.allSatisfy {
                $0.images.isEmpty && $0.documents.isEmpty && $0.toolCalls.isEmpty
                    && $0.toolResult == nil
            }
    }
}
