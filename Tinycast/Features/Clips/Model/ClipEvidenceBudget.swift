import Foundation

struct ClipEvidenceBudget: Equatable, Sendable {
    var contextBytes = 16_384
    var instructionBytes = 2_048
    var outputBytes = 2_048
    var maxClips = 8
    var maxPassages = 12
    var passageBytes = 1_200

    func evidenceBytes(question: String) throws -> Int {
        guard (1...8).contains(maxClips), (1...32).contains(maxPassages),
            (256...4_096).contains(passageBytes), (1...1_048_576).contains(contextBytes),
            instructionBytes >= 0, outputBytes >= 0, question.utf8.count <= 2_048,
            instructionBytes < contextBytes, outputBytes < contextBytes
        else { throw ClipEvidenceError.invalidBudget }
        let remaining = contextBytes - instructionBytes - outputBytes - question.utf8.count
        guard remaining >= 512 else { throw ClipEvidenceError.invalidBudget }
        return remaining
    }
}
