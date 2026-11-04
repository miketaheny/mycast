import Foundation

enum ClipEvidenceRetriever {
    static func retrieve(
        question: String, clips: [SavedClip], scope: ClipEvidenceScope,
        budget: ClipEvidenceBudget = ClipEvidenceBudget()
    ) throws -> ClipEvidencePacket {
        let limit = try budget.evidenceBytes(question: question)
        let terms = searchTerms(question)
        let isReading = question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let permitted = clips.filter(scope.permits)
        var candidates: [Candidate] = []
        var matched: Set<UUID> = []
        var candidateCount = 0
        for clip in permitted {
            try Task.checkCancellation()
            let revision = try ClipEvidencePassage.revision(of: clip)
            for (field, source) in sources(clip) where !source.isEmpty {
                let sourceHash = ClipEvidencePassage.hash(Data(source.utf8))
                for segment in segments(source, byteLimit: budget.passageBytes) {
                    candidateCount += 1
                    let score = relevance(segment.text, terms: terms)
                    guard score > 0 || isReading else { continue }
                    matched.insert(clip.id)
                    let passage = ClipEvidencePassage(
                        id: clip.id.uuidString + ":" + field.rawValue + ":" + String(segment.offset)
                            + ":" + String(revision.prefix(12)),
                        clipID: clip.id, title: String(clip.title.prefix(160)), revision: revision,
                        sourceHash: sourceHash, field: field, utf8Offset: segment.offset,
                        excerpt: segment.text, coverage: ClipEvidencePassage.coverage(of: clip))
                    candidates.append(Candidate(passage: passage, score: score))
                    candidates.sort(by: precedes)
                    if candidates.count > budget.maxPassages * 8 { candidates.removeLast() }
                }
            }
        }
        return try pack(
            candidates, question: question, permittedCount: permitted.count, matchedCount: matched.count,
            candidateCount: candidateCount, budget: budget, byteLimit: limit)
    }

    private static func pack(
        _ candidates: [Candidate], question: String, permittedCount: Int, matchedCount: Int,
        candidateCount: Int, budget: ClipEvidenceBudget, byteLimit: Int
    ) throws -> ClipEvidencePacket {
        var selected: [ClipEvidencePassage] = []
        var clipIDs: Set<UUID> = []
        func packet(_ passages: [ClipEvidencePassage]) throws -> ClipEvidencePacket {
            try ClipEvidencePacket(question: question, passages: passages, coverage: .init(
                permittedClipCount: permittedCount, matchedClipCount: matchedCount,
                includedClipCount: Set(passages.map(\.clipID)).count,
                omittedPassageCount: candidateCount - passages.count))
        }
        for candidate in candidates {
            let passage = candidate.passage
            guard selected.count < budget.maxPassages,
                clipIDs.contains(passage.clipID) || clipIDs.count < budget.maxClips else { continue }
            let proposed = selected + [passage]
            guard try packet(proposed).renderedEvidence.utf8.count <= byteLimit else { continue }
            selected = proposed
            clipIDs.insert(passage.clipID)
        }
        return try packet(selected)
    }

    private static func sources(_ clip: SavedClip) -> [(ClipEvidencePassage.Field, String)] {
        let metadata = [clip.title, clip.collection, clip.tags.joined(separator: ", "), clip.attachment?.filename ?? ""]
            .filter { !$0.isEmpty }.joined(separator: "\n")
        return [(.text, clip.text), (.notes, clip.notes), (.metadata, metadata)]
    }

    private static func searchTerms(_ question: String) -> [String] {
        let stopWords: Set<String> = [
            "a", "an", "and", "are", "as", "at", "be", "by", "do", "does", "for", "from", "how", "i", "in",
            "is", "it", "me", "my", "of", "on", "or", "say", "saved", "show", "that", "the", "their", "these",
            "this", "to", "was", "were", "what", "which", "with", "about", "clips", "articles"
        ]
        let words = folded(question).components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !stopWords.contains($0) }
        return Array(Set(words)).sorted()
    }

    private static func relevance(_ text: String, terms: [String]) -> Int {
        let folded = folded(text)
        return terms.reduce(0) { $0 + (folded.contains($1) ? 1 : 0) }
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func segments(_ text: String, byteLimit: Int) -> [Segment] {
        let scalars = text.unicodeScalars
        var segments: [Segment] = []
        var start = scalars.startIndex
        var offset = 0
        while start < scalars.endIndex {
            var end = start
            var bytes = 0
            while end < scalars.endIndex {
                let size = scalars[end].utf8.count
                guard bytes + size <= byteLimit else { break }
                bytes += size
                scalars.formIndex(after: &end)
            }
            segments.append(Segment(offset: offset, text: String(scalars[start..<end])))
            guard end < scalars.endIndex else { break }
            var overlap = 0
            while end > start && overlap < min(160, byteLimit / 4) {
                scalars.formIndex(before: &end)
                overlap += scalars[end].utf8.count
            }
            offset += bytes - overlap
            start = end
        }
        return segments
    }

    private static func precedes(_ lhs: Candidate, _ rhs: Candidate) -> Bool {
        if lhs.score != rhs.score { return lhs.score > rhs.score }
        if lhs.passage.clipID != rhs.passage.clipID { return lhs.passage.clipID.uuidString < rhs.passage.clipID.uuidString }
        if lhs.passage.field != rhs.passage.field { return lhs.passage.field.rawValue < rhs.passage.field.rawValue }
        return lhs.passage.utf8Offset < rhs.passage.utf8Offset
    }

    private struct Segment {
        let offset: Int
        let text: String
    }

    private struct Candidate {
        let passage: ClipEvidencePassage
        let score: Int
    }
}
