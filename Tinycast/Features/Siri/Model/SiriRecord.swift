import Foundation

enum SiriCategory: String, CaseIterable, Sendable {
    case notes, clips, recordings, launcher
}

enum SiriRecordKind: String, CaseIterable, Codable, Sendable {
    case note, clip, recording, application, quicklink, windowLayout, appleShortcut

    var category: SiriCategory {
        switch self {
        case .note: .notes
        case .clip: .clips
        case .recording: .recordings
        case .application, .quicklink, .windowLayout, .appleShortcut: .launcher
        }
    }

    var isContent: Bool { category != .launcher }
}

struct SiriRecord: Equatable, Sendable {
    let id: String
    let kind: SiriRecordKind
    let title: String
    var text: String = ""
    var modifiedAt: Date = .distantPast
    var keywords: [String] = []
    var clipMetadata: SiriClipMetadata?

    func scopedID(bundleIdentifier: String) -> String {
        bundleIdentifier + ":" + kind.rawValue + ":" + Data(id.utf8).base64EncodedString()
    }

    static func rawID(_ scopedID: String, kind: SiriRecordKind, bundleIdentifier: String) -> String? {
        let prefix = bundleIdentifier + ":" + kind.rawValue + ":"
        guard scopedID.hasPrefix(prefix),
            let data = Data(base64Encoded: String(scopedID.dropFirst(prefix.count))),
            let value = String(data: data, encoding: .utf8), !value.isEmpty
        else { return nil }
        return value
    }

    func matches(_ query: String) -> Bool {
        let terms = query.split(whereSeparator: \.isWhitespace)
        let content = ([title, text] + keywords).joined(separator: " ")
        return terms.allSatisfy {
            content.range(of: String($0), options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}

enum SiriWindowPlacement: String, CaseIterable, Sendable {
    case leftHalf, rightHalf, topHalf, bottomHalf
    case topLeftQuarter, topRightQuarter, bottomLeftQuarter, bottomRightQuarter
    case firstThird, centerThird, lastThird, firstTwoThirds, lastTwoThirds
    case maximize, center, restore, nextDisplay, previousDisplay
}

enum SiriAction: Sendable {
    case open(kind: SiriRecordKind, id: String)
    case createNote(title: String, text: String)
    case saveClip(title: String, text: String)
    case summarize(kind: SiriRecordKind, id: String)
    case startRecording, stopRecording
    case readTranscript(id: String)
    case generateRecap(id: String)
    case openQuicklink(id: String, arguments: [String: String])
    case placeWindow(applicationID: String, placement: SiriWindowPlacement)
    case runLayout(id: String)
    case runShortcut(id: String)

    var category: SiriCategory {
        switch self {
        case .open(let kind, _), .summarize(let kind, _): kind.category
        case .createNote: .notes
        case .saveClip: .clips
        case .startRecording, .stopRecording, .readTranscript, .generateRecap: .recordings
        case .openQuicklink, .placeWindow, .runLayout, .runShortcut: .launcher
        }
    }
}

struct SiriActionResult: Sendable {
    let message: String
    var record: SiriRecord?
    var text: String?
    var didCommit = false
}

enum SiriFailure: Error, LocalizedError {
    case disabled, unavailable, staleReference, busy, invalidArguments, ambientInput, noWindow
    case operation(String)

    var errorDescription: String? {
        switch self {
        case .disabled: String(localized: "Enable this category in Mycast’s Siri settings first.")
        case .unavailable: String(localized: "This Mycast feature is unavailable.")
        case .staleReference: String(localized: "This item is no longer available. Search again in Mycast.")
        case .busy: String(localized: "Mycast is busy. Try again when the current operation finishes.")
        case .invalidArguments: String(localized: "Provide one value for each named quicklink argument.")
        case .ambientInput: String(localized: "This quicklink needs clipboard or selected text. Open it in Mycast.")
        case .noWindow: String(localized: "The selected application has no available window.")
        case .operation(let message): message
        }
    }
}

enum SiriArgumentPolicy {
    static func arguments(names: [String], values: [String]) throws -> [String: String] {
        guard names.count == values.count else { throw SiriFailure.invalidArguments }
        let names = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard names.allSatisfy({ !$0.isEmpty }), Set(names).count == names.count
        else { throw SiriFailure.invalidArguments }
        return Dictionary(uniqueKeysWithValues: zip(names, values))
    }
}
