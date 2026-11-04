import Foundation

struct ClipEvidencePacket: Equatable, Sendable {
    struct Coverage: Codable, Equatable, Sendable {
        let permittedClipCount: Int
        let matchedClipCount: Int
        let includedClipCount: Int
        let omittedPassageCount: Int

        var hasOmissions: Bool { omittedPassageCount > 0 || includedClipCount < matchedClipCount }
    }

    let question: String
    let passages: [ClipEvidencePassage]
    let coverage: Coverage
    let renderedEvidence: String

    init(question: String, passages: [ClipEvidencePassage], coverage: Coverage) throws {
        self.question = question
        self.passages = passages
        self.coverage = coverage
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Payload(passages: passages, coverage: coverage))
        guard let rendered = String(data: data, encoding: .utf8) else { throw ClipEvidenceError.invalidBudget }
        renderedEvidence = rendered
    }

    func validateCitations(
        _ ids: [String], clips: [SavedClip], scope: ClipEvidenceScope
    ) throws -> [ClipEvidencePassage] {
        guard !ids.isEmpty, ids.count <= passages.count, Set(ids).count == ids.count else {
            throw ClipEvidenceError.invalidCitation
        }
        var validated: [ClipEvidencePassage] = []
        for id in ids {
            guard let passage = passages.first(where: { $0.id == id }) else {
                throw ClipEvidenceError.invalidCitation
            }
            guard let clip = clips.first(where: { $0.id == passage.clipID }), scope.permits(clip),
                try ClipEvidencePassage.revision(of: clip) == passage.revision
            else { throw ClipEvidenceError.staleEvidence }
            validated.append(passage)
        }
        return validated
    }

    private struct Payload: Encodable {
        let passages: [ClipEvidencePassage]
        let coverage: Coverage
    }
}
