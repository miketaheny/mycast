import Foundation

enum SnippetDefaultAction: String, CaseIterable, Identifiable, Sendable {
    case paste
    case copy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paste: String(localized: "Paste")
        case .copy: String(localized: "Copy to Clipboard")
        }
    }

    var alternate: Self { self == .paste ? .copy : .paste }
}
