import Foundation

struct SiriClipMetadata: Equatable, Sendable {
    let collection: String
    let coverage: String
    let sourceURL: URL?
    let kind: String
    let indexBody: Bool
}
