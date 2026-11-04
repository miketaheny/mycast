import Foundation
import Synchronization

@main
@MainActor
struct NoteGenerationTests {
    static var failures = 0
    static var passes = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func main() async throws {
        try chunksPreserveTheCompleteSource()
        try sourceBoundsRejectWithoutTruncation()
        try await shortSourceUsesOneSafeRequest()
        try await longSourceCoversEveryExcerpt()
        try await cloudChunksPreserveSourceAfterOverflow()
        try await persistentOverflowRemainsBounded()
        try await evidenceReductionRemainsBounded()
        try await failedStreamsDoNotBecomeNotes()
        await cancellationStopsFurtherRequests()
        print("\(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func chunksPreserveTheCompleteSource() throws {
        let inputs = [
            "", "short", String(repeating: "a", count: 17),
            String(repeating: "A sentence with a tail.\n\n", count: 18),
            String(repeating: "👩🏽‍💻 café e\u{301} 中文 한글 🏳️‍🌈\n", count: 15)
        ]
        for source in inputs {
            let chunks = try NoteGenerationPolicy.chunks(source, byteLimit: 37)
            expect(chunks.joined() == source, "chunking preserves every scalar and whitespace")
            expect(chunks.allSatisfy { !$0.isEmpty }, "chunking emits no empty pieces")
            expect(chunks.allSatisfy { $0.utf8.count <= 37 }, "every piece fits its byte limit")
        }
        let longWord = String(repeating: "é", count: 25)
        let chunks = try NoteGenerationPolicy.chunks(longWord, byteLimit: 11)
        expect(chunks.joined() == longWord, "long words split without corrupting UTF-8")
        expect(chunks.allSatisfy { $0.utf8.count <= 11 }, "long words still obey the limit")
        let grapheme = "a" + String(repeating: "\u{301}", count: 30)
        do {
            _ = try NoteGenerationPolicy.chunks(grapheme, byteLimit: 10)
            expect(false, "an oversized grapheme is refused instead of exceeding the request budget")
        } catch NoteGenerationPolicy.Failure.sourceTooLong {
            expect(true, "an oversized grapheme is refused")
        }
    }

    static func sourceBoundsRejectWithoutTruncation() throws {
        let transcript = "  A transcript\n"
        let notes = "My note\n\n"
        let source = try NoteGenerationPolicy.source(transcript: transcript, notes: notes)
        expect(source.contains(transcript), "transcript is retained verbatim")
        expect(source.hasSuffix(notes), "personal notes are retained verbatim")
        do {
            _ = try NoteGenerationPolicy.source(transcript: "\n ", notes: "\t")
            expect(false, "empty material cannot generate invented notes")
        } catch NoteGenerationPolicy.Failure.emptySource {
            expect(true, "empty material is refused")
        }
        do {
            _ = try NoteGenerationPolicy.source(
                transcript: String(repeating: "a", count: NoteGenerationPolicy.sourceByteLimit),
                notes: "one more")
            expect(false, "the source budget counts transcript and notes together")
        } catch NoteGenerationPolicy.Failure.sourceTooLong {
            expect(true, "oversized material is refused without a partial summary")
        }
    }

    static func shortSourceUsesOneSafeRequest() async throws {
        let provider = FixtureProvider { _, _ in
            [.reasoning("private reasoning"), .text("  ## Summary\n"), .text("Agreed to review."), .finished]
        }
        let result = try await NoteGenerationService.generate(
            transcript: "We agreed to review tomorrow.", notes: "Sam volunteered.", provider: provider)
        expect(result == "## Summary\nAgreed to review.", "only visible answer text becomes notes")
        let requests = provider.requests.withLock { $0 }
        expect(requests.count == 1, "short material uses one request")
        guard let request = requests.first else { return }
        expect(request.messages.count == 1, "generation has no stale chat history")
        expect(request.messages[0].text.contains("Sam volunteered."), "personal notes join the evidence")
        expect(request.instructions == NoteGenerationPolicy.synthesisInstructions, "grounding precedes source")
        expect(request.tools.isEmpty && !request.webSearch, "generation cannot request tools or web search")
        expect(request.conversationID == nil, "generation creates no persistent provider conversation")
    }

    static func longSourceCoversEveryExcerpt() async throws {
        let transcript = String(repeating: "Early evidence. ", count: 250)
            + "Important decision near the end."
            + String(repeating: " Supporting context. ", count: 90)
        let notes = "Owner named only in personal notes."
        let provider = FixtureProvider { request, index in
            if request.instructions == NoteGenerationPolicy.extractionInstructions {
                return [.text("Evidence from excerpt \(index + 1)."), .finished]
            }
            return [.text("## Summary\nReviewed all evidence."), .finished]
        }
        _ = try await NoteGenerationService.generate(transcript: transcript, notes: notes, provider: provider)
        let requests = provider.requests.withLock { $0 }
        let excerpts = requests.filter { $0.instructions == NoteGenerationPolicy.extractionInstructions }
        let carried = excerpts.compactMap { request -> String? in
            guard let text = request.messages.first?.text, let newline = text.firstIndex(of: "\n") else {
                return nil
            }
            return String(text[text.index(after: newline)...])
        }.joined()
        let source = try NoteGenerationPolicy.source(transcript: transcript, notes: notes)
        expect(carried == source, "every source byte reaches extraction, including late decisions and notes")
        expect(excerpts.count > 1, "long material is processed in bounded excerpts")
        expect(
            requests.allSatisfy { ($0.messages.first?.text.utf8.count ?? 0) < 3_100 },
            "every request keeps bounded source material")
        let synthesis = requests.last?.messages.first?.text ?? ""
        for index in excerpts.indices {
            expect(synthesis.contains("Evidence from excerpt \(index + 1)."), "all excerpts reach synthesis")
        }
    }

    static func failedStreamsDoNotBecomeNotes() async throws {
        let partial = FixtureProvider { _, _ in [.text("Incomplete draft")] }
        do {
            _ = try await NoteGenerationService.generate(transcript: "A source", provider: partial)
            expect(false, "an unfinished stream is not saved as complete notes")
        } catch NoteGenerationPolicy.Failure.incompleteResponse {
            expect(true, "unfinished stream is rejected")
        }
        let oversized = FixtureProvider { _, _ in
            [.text(String(repeating: "x", count: NoteGenerationPolicy.responseByteLimit + 1)), .finished]
        }
        do {
            _ = try await NoteGenerationService.generate(transcript: "A source", provider: oversized)
            expect(false, "a runaway provider response is bounded")
        } catch NoteGenerationPolicy.Failure.responseTooLong {
            expect(true, "runaway provider response is rejected")
        }
        let tools = FixtureProvider { _, _ in
            [.toolCallRequested(AIToolCall(id: "one", name: "run", arguments: "{}")), .finished]
        }
        do {
            _ = try await NoteGenerationService.generate(transcript: "A source", provider: tools)
            expect(false, "unexpected tool requests fail closed")
        } catch AIProviderError.malformedResponse {
            expect(true, "unexpected tool request is rejected")
        }
        let repetitive = FixtureProvider { request, _ in [.text(request.messages[0].text), .finished] }
        do {
            _ = try await NoteGenerationService.generate(
                transcript: String(repeating: "source ", count: 1_000), provider: repetitive)
            expect(false, "non-shrinking evidence cannot cause an endless request loop")
        } catch NoteGenerationPolicy.Failure.noReduction {
            expect(true, "non-shrinking evidence is rejected")
        }
        let empty = FixtureProvider { _, _ in [.thinking, .finished] }
        do {
            _ = try await NoteGenerationService.generate(transcript: "A source", provider: empty)
            expect(false, "a completed but empty stream is not a note")
        } catch AIProviderError.responseFailed {
            expect(true, "empty stream is rejected")
        }
        let unavailable = FixtureProvider { _, _ in throw AIProviderError.unavailable("Fixture unavailable") }
        do {
            _ = try await NoteGenerationService.generate(transcript: "A source", provider: unavailable)
            expect(false, "an unavailable provider must not reroute")
        } catch AIProviderError.unavailable(let reason) {
            expect(reason == "Fixture unavailable", "provider failure reaches the caller unchanged")
        }
        expect(unavailable.requests.withLock { $0.count } == 1, "failure never retries or switches providers")
    }

    static func evidenceReductionRemainsBounded() async throws {
        let transcript = String(repeating: "Detailed source material. ", count: 700)
        let source = try NoteGenerationPolicy.source(transcript: transcript, notes: "")
        let originalParts = try NoteGenerationPolicy.chunks(source).count
        let provider = FixtureProvider { request, _ in
            if request.instructions == NoteGenerationPolicy.extractionInstructions {
                return [.text(String(repeating: "Supported evidence. ", count: 40)), .finished]
            }
            return [.text("## Summary\nAll parts considered."), .finished]
        }
        _ = try await NoteGenerationService.generate(transcript: transcript, provider: provider)
        let requests = provider.requests.withLock { $0 }
        let extractions = requests.filter { $0.instructions == NoteGenerationPolicy.extractionInstructions }
        expect(extractions.count > originalParts, "evidence too large for synthesis is reduced again")
        expect(requests.count < NoteGenerationPolicy.requestLimit, "hierarchical reduction terminates")
        expect(
            requests.allSatisfy { ($0.messages.first?.text.utf8.count ?? 0) < 3_100 },
            "reduction requests obey the same source budget")
        expect(requests.allSatisfy { $0.tools.isEmpty && !$0.webSearch }, "every reduction remains tool-free")
    }

    static func cloudChunksPreserveSourceAfterOverflow() async throws {
        let transcript = String(repeating: "Decision and owner. ", count: 2_000) + "Final commitment."
        let provider = FixtureProvider { request, index in
            if index == 0 { throw AIProviderError.contextWindowExceeded }
            if request.instructions == NoteGenerationPolicy.extractionInstructions {
                return [.text("Retained evidence from part \(index)."), .finished]
            }
            return [.text("Complete recap."), .finished]
        }
        _ = try await NoteGenerationService.generate(
            transcript: transcript, provider: provider, chunkByteLimit: 24_000,
            extractionOutputTokens: 1_024, synthesisOutputTokens: 2_048)
        let requests = provider.requests.withLock { $0 }
        expect(requests[0].messages[0].text.utf8.count > 12_000, "PCC starts with its larger byte budget")
        let retried = requests.dropFirst().filter { $0.instructions == NoteGenerationPolicy.extractionInstructions }
        let reconstructed = retried.map { String($0.messages[0].text.split(separator: "\n", maxSplits: 1)[1]) }.joined()
        let complete = try NoteGenerationPolicy.source(transcript: transcript, notes: "")
        expect(reconstructed == complete,
            "context overflow restarts from complete source without losing an excerpt")
        expect(retried.allSatisfy { $0.messages[0].text.utf8.count <= 12_100 },
            "context overflow halves extraction bytes before retry")
        expect(requests.last?.instructions == NoteGenerationPolicy.synthesisInstructions,
            "all retry evidence reaches final synthesis")
        expect(retried.allSatisfy { $0.maxOutputTokens == 1_024 } && requests.last?.maxOutputTokens == 2_048,
            "provider output budgets survive overflow retries")
    }

    static func persistentOverflowRemainsBounded() async throws {
        let provider = FixtureProvider { _, _ in throw AIProviderError.contextWindowExceeded }
        do {
            _ = try await NoteGenerationService.generate(
                transcript: "An unusually token-heavy request.", provider: provider, chunkByteLimit: 24_000)
            expect(false, "persistent overflow must fail")
        } catch AIProviderError.contextWindowExceeded {
            expect(provider.requests.withLock { $0.count } == 8,
                "overflow retries stop at the minimum chunk budget")
        }
    }

    static func cancellationStopsFurtherRequests() async {
        let provider = FixtureProvider { _, _ in [.text("Evidence."), .finished] }
        let handle = Mutex<Task<String, Error>?>(nil)
        let task = Task {
            try await NoteGenerationService.generate(
                transcript: String(repeating: "source ", count: 1_000), provider: provider
            ) { completed, _ in
                if completed == 1 { handle.withLock { $0?.cancel() } }
            }
        }
        handle.withLock { $0 = task }
        do {
            _ = try await task.value
            expect(false, "cancellation between extraction requests stops generation")
        } catch is CancellationError {
            expect(true, "cancellation propagates to the caller")
        } catch {
            expect(false, "unexpected cancellation error: \(error)")
        }
        expect(provider.requests.withLock { $0.count } == 1, "no later excerpt or synthesis runs after cancel")
        handle.withLock { $0 = nil }
    }

    private final class FixtureProvider: AIProvider {
        let requests = Mutex<[AIRequest]>([])
        let reply: @Sendable (AIRequest, Int) throws -> [AIStreamEvent]

        init(reply: @escaping @Sendable (AIRequest, Int) throws -> [AIStreamEvent]) {
            self.reply = reply
        }

        func stream(_ request: AIRequest) -> AIProviderStream {
            let index = requests.withLock { requests in
                let index = requests.count
                requests.append(request)
                return index
            }
            return AIProviderStream { continuation in
                do {
                    for event in try reply(request, index) { continuation.yield(event) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}
