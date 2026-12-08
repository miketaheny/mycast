// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import Foundation

/// A virtual workspace identifier: numbered 1...10 or opt-in named A...Z.
struct TilingWorkspaceID: Hashable, Codable, Sendable, Identifiable, Comparable {
    enum Storage: Hashable, Sendable {
        case number(Int)
        case letter(String)
    }

    let storage: Storage

    var id: String { rawValue }

    var rawValue: String {
        switch storage {
        case .number(let value): String(value)
        case .letter(let value): value
        }
    }

    var isNamed: Bool {
        if case .letter = storage { return true }
        return false
    }

    var numberValue: Int? {
        if case .number(let value) = storage { return value }
        return nil
    }

    var letterValue: String? {
        if case .letter(let value) = storage { return value }
        return nil
    }

    /// Keycap label shown in menus and shortcuts (`0` for workspace 10).
    var keyCapLabel: String {
        switch storage {
        case .number(10): "0"
        case .number(let value): String(value)
        case .letter(let value): value
        }
    }

    static let numbered: [TilingWorkspaceID] = (1...10).map { TilingWorkspaceID(storage: .number($0)) }

    static let named: [TilingWorkspaceID] = (UnicodeScalar("A").value...UnicodeScalar("Z").value)
        .compactMap(UnicodeScalar.init)
        .map { TilingWorkspaceID(storage: .letter(String($0))) }

    static let allPossible: [TilingWorkspaceID] = numbered + named

    static func number(_ value: Int) -> TilingWorkspaceID? {
        guard (1...10).contains(value) else { return nil }
        return TilingWorkspaceID(storage: .number(value))
    }

    static func letter(_ raw: String) -> TilingWorkspaceID? {
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard upper.count == 1, let scalar = upper.unicodeScalars.first,
            scalar >= "A" && scalar <= "Z"
        else { return nil }
        return TilingWorkspaceID(storage: .letter(upper))
    }

    init?(rawValue: String) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let intValue = Int(trimmed), let numbered = Self.number(intValue) {
            self = numbered
            return
        }
        if let named = Self.letter(trimmed) {
            self = named
            return
        }
        return nil
    }

    private init(storage: Storage) {
        self.storage = storage
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intValue = try? container.decode(Int.self), let parsed = Self.number(intValue) {
            self = parsed
            return
        }
        let stringValue = try container.decode(String.self)
        guard let parsed = Self(rawValue: stringValue) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Invalid workspace identifier: \(stringValue)")
        }
        self = parsed
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    static func < (lhs: TilingWorkspaceID, rhs: TilingWorkspaceID) -> Bool {
        switch (lhs.storage, rhs.storage) {
        case (.number(let a), .number(let b)): a < b
        case (.number, .letter): true
        case (.letter, .number): false
        case (.letter(let a), .letter(let b)): a < b
        }
    }

    /// Orders workspaces with `customOrder` first, then remaining in default 1...10, A...Z order.
    static func ordered(
        _ workspaces: [TilingWorkspaceID], customOrder: [TilingWorkspaceID]
    ) -> [TilingWorkspaceID] {
        var rank: [TilingWorkspaceID: Int] = [:]
        for (index, id) in customOrder.enumerated() where rank[id] == nil {
            rank[id] = index
        }
        return workspaces.sorted { lhs, rhs in
            switch (rank[lhs], rank[rhs]) {
            case (let l?, let r?): l < r
            case (_?, nil): true
            case (nil, _?): false
            case (nil, nil): lhs < rhs
            }
        }
    }
}
