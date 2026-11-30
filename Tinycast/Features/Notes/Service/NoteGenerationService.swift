import Foundation

enum NoteGenerationService {
    @concurrent
    static func generate(
        transcript: String, notes: String = "", provider: any AIProvider,
        chunkByteLimit: Int = NoteGenerationPolicy.chunkByteLimit,
        extractionOutputTokens: Int = 512, synthesisOutputTokens: Int = 1_024,
        onProgress: @MainActor @Sendable (Int, Int) -> Void = { _, _ in }
    ) async throws -> String {
        try Task.checkCancellation()
        let source = try NoteGenerationPolicy.source(transcript: transcript, notes: notes)
        var completed = 0
        var limit = chunkByteLimit
        while true {
            do {
                return try await generatePass(
                    source: source, provider: provider, chunkByteLimit: limit,
                    extractionOutputTokens: extractionOutputTokens, synthesisOutputTokens: synthesisOutputTokens,
                    completed: &completed, onProgress: onProgress)
            } catch AIProviderError.contextWindowExceeded {
                guard limit > 256 else { throw AIProviderError.contextWindowExceeded }
                limit = max(256, limit / 2)
            }
        }
    }

    private static func generatePass(
        source original: String, provider: any AIProvider, chunkByteLimit: Int,
        extractionOutputTokens: Int, synthesisOutputTokens: Int,
        completed: inout Int, onProgress: @MainActor @Sendable (Int, Int) -> Void
    ) async throws -> String {
        var source = original
        var chunks = try NoteGenerationPolicy.chunks(source, byteLimit: chunkByteLimit)
        var planned = chunks.count > 1 ? chunks.count + 1 : 1
        planned += completed
        await onProgress(completed, planned)

        while chunks.count > 1 {
            var evidence: [String] = []
            for (index, chunk) in chunks.enumerated() {
                try Task.checkCancellation()
                guard completed < NoteGenerationPolicy.requestLimit - 1 else {
                    throw NoteGenerationPolicy.Failure.requestLimit
                }
                completed += 1
                let text = try await response(
                    instructions: NoteGenerationPolicy.extractionInstructions,
                    source: "Excerpt \(index + 1) of \(chunks.count):\n\(chunk)",
                    maxOutputTokens: extractionOutputTokens, provider: provider)
                evidence.append(text)
                await onProgress(completed, planned)
            }
            let reduced = evidence.joined(separator: "\n\n")
            guard reduced.utf8.count < source.utf8.count else {
                throw NoteGenerationPolicy.Failure.noReduction
            }
            source = reduced
            chunks = try NoteGenerationPolicy.chunks(source, byteLimit: chunkByteLimit)
            if chunks.count > 1 {
                planned += chunks.count
                guard planned <= NoteGenerationPolicy.requestLimit else {
                    throw NoteGenerationPolicy.Failure.requestLimit
                }
                await onProgress(completed, planned)
            }
        }

        try Task.checkCancellation()
        guard completed < NoteGenerationPolicy.requestLimit else {
            throw NoteGenerationPolicy.Failure.requestLimit
        }
        completed += 1
        let result = try await response(
            instructions: NoteGenerationPolicy.synthesisInstructions, source: source,
            maxOutputTokens: synthesisOutputTokens, provider: provider)
        try Task.checkCancellation()
        await onProgress(completed, completed)
        return result
    }

    private static func response(
        instructions: String, source: String, maxOutputTokens: Int, provider: any AIProvider
    ) async throws -> String {
        try Task.checkCancellation()
        let request = AIRequest(
            instructions: instructions, messages: [AIMessage(role: .user, text: source)],
            maxOutputTokens: maxOutputTokens, webSearch: false, tools: [])
        var text = ""
        var bytes = 0
        var finished = false
        for try await event in provider.stream(request) {
            try Task.checkCancellation()
            switch event {
            case .text(let delta):
                bytes += delta.utf8.count
                guard bytes <= NoteGenerationPolicy.responseByteLimit else {
                    throw NoteGenerationPolicy.Failure.responseTooLong
                }
                text += delta
            case .finished:
                finished = true
            case .toolCallRequested, .toolCall, .toolResult, .searching, .searched:
                throw AIProviderError.malformedResponse
            case .thinking, .reasoning, .usage, .responseOutput:
                break
            }
        }
        try Task.checkCancellation()
        guard finished else { throw NoteGenerationPolicy.Failure.incompleteResponse }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AIProviderError.responseFailed(String(localized: "The model returned nothing."))
        }
        return trimmed
    }
}
