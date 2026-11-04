import Foundation

typealias AppleAIRoutePresentation = @MainActor @Sendable (AppleAIResolvedRoute) throws -> Void

typealias AIProviderStream = AsyncThrowingStream<AIStreamEvent, Error>

/// Never main-bound: a stream does its own IO and decoding, and hands the main actor only events.
protocol AIProvider: Sendable {
    var outputTokenLimit: Int { get }
    func stream(_ request: AIRequest) -> AIProviderStream
}

extension AIProvider {
    var outputTokenLimit: Int { AIRequest.defaultMaxOutputTokens }
}
