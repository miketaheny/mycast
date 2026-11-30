// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import Carbon.HIToolbox
import Foundation

/// Pure shortcut preset planner for Tiling & Workspaces with non-US Option-character protection.
enum TilingShortcutPreset {
    /// Characters whose sole keyboard-layout chord on plain Option must not be hijacked.
    static let protectedOptionCharacters: Set<String> = ["@", "[", "]", "{", "}", "|", "\\", "~"]

    struct Chord: Hashable, Sendable {
        var keyCode: Int
        var modifiers: Int
    }

    enum Target: Hashable, Sendable {
        case switchWorkspace(TilingWorkspaceID)
        case moveToWorkspace(TilingWorkspaceID)
        case command(String)
    }

    struct Entry: Equatable, Sendable {
        var target: Target
        var chord: Chord
        var plainOptionCharacter: String?
    }

    struct Plan: Equatable, Sendable {
        var toApply: [Entry]
        var skippedProtected: [Entry]
        var skippedConflicts: [Entry]
    }

    static func modifierMask(for base: TilingBaseModifier, withShift: Bool = false) -> Int {
        let baseMask: Int
        switch base {
        case .option: baseMask = optionKey
        case .controlOption: baseMask = controlKey | optionKey
        case .controlOptionCommand: baseMask = controlKey | optionKey | cmdKey
        }
        return withShift ? (baseMask | shiftKey) : baseMask
    }

    static func defaultEntries(
        base: TilingBaseModifier,
        scratchpadEnabled: Bool,
        enabledNamedWorkspaces: [TilingWorkspaceID] = []
    ) -> [Entry] {
        let primary = modifierMask(for: base, withShift: false)
        let shifted = modifierMask(for: base, withShift: true)
        let numberCodes: [(Int, Int)] = [
            (1, kVK_ANSI_1), (2, kVK_ANSI_2), (3, kVK_ANSI_3), (4, kVK_ANSI_4), (5, kVK_ANSI_5),
            (6, kVK_ANSI_6), (7, kVK_ANSI_7), (8, kVK_ANSI_8), (9, kVK_ANSI_9), (10, kVK_ANSI_0)
        ]

        var entries: [Entry] = []
        for (number, code) in numberCodes {
            if let ws = TilingWorkspaceID.number(number) {
                entries.append(Entry(target: .switchWorkspace(ws), chord: Chord(keyCode: code, modifiers: primary)))
                entries.append(Entry(target: .moveToWorkspace(ws), chord: Chord(keyCode: code, modifiers: shifted)))
            }
        }
        for ws in enabledNamedWorkspaces {
            if let letter = ws.letterValue, let code = ansiLetterKeyCode(letter) {
                entries.append(Entry(target: .switchWorkspace(ws), chord: Chord(keyCode: code, modifiers: primary)))
                entries.append(Entry(target: .moveToWorkspace(ws), chord: Chord(keyCode: code, modifiers: shifted)))
            }
        }

        let coreActions: [(String, Int, Int)] = [
            ("command:tiling-previous-workspace", kVK_Tab, primary),
            ("command:tiling-move-workspace-next-display", kVK_Tab, shifted),
            ("command:tiling-focus-next-window", kVK_ANSI_Grave, primary),
            ("command:tiling-focus-previous-window", kVK_ANSI_Grave, shifted),
            ("command:tiling-focus-left", kVK_ANSI_H, primary),
            ("command:tiling-focus-down", kVK_ANSI_J, primary),
            ("command:tiling-focus-up", kVK_ANSI_K, primary),
            ("command:tiling-focus-right", kVK_ANSI_L, primary),
            ("command:tiling-move-tile-left", kVK_ANSI_H, shifted),
            ("command:tiling-move-tile-down", kVK_ANSI_J, shifted),
            ("command:tiling-move-tile-up", kVK_ANSI_K, shifted),
            ("command:tiling-move-tile-right", kVK_ANSI_L, shifted),
            ("command:tiling-toggle-split-axis", kVK_ANSI_Slash, primary),
            ("command:tiling-shrink-tile", kVK_ANSI_Minus, primary),
            ("command:tiling-grow-tile", kVK_ANSI_Equal, primary),
            ("command:tiling-toggle-fullscreen-layout", kVK_ANSI_F, shifted),
            ("command:tiling-toggle-float", kVK_Space, shifted)
        ]
        for (rawCommand, code, mods) in coreActions {
            entries.append(Entry(target: .command(rawCommand), chord: Chord(keyCode: code, modifiers: mods)))
        }

        if scratchpadEnabled {
            entries.append(Entry(
                target: .command("command:tiling-toggle-scratchpad"),
                chord: Chord(keyCode: kVK_ANSI_Backslash, modifiers: primary)))
            entries.append(Entry(
                target: .command("command:tiling-mark-scratchpad"),
                chord: Chord(keyCode: kVK_ANSI_Backslash, modifiers: shifted)))
        }
        return entries
    }

    /// Computes which bindings can safely register without hijacking protected Option keys or external chords.
    static func plan(
        base: TilingBaseModifier,
        scratchpadEnabled: Bool,
        enabledNamedWorkspaces: [TilingWorkspaceID],
        externalOccupied: Set<Chord>,
        characterForPlainOption: (Int) -> String? = { _ in nil }
    ) -> Plan {
        let candidates = defaultEntries(
            base: base, scratchpadEnabled: scratchpadEnabled,
            enabledNamedWorkspaces: enabledNamedWorkspaces)
        var toApply: [Entry] = []
        var skippedProtected: [Entry] = []
        var skippedConflicts: [Entry] = []
        var claimed = externalOccupied

        for var entry in candidates {
            if base == .option, let typed = characterForPlainOption(entry.chord.keyCode),
                protectedOptionCharacters.contains(typed)
            {
                entry.plainOptionCharacter = typed
                skippedProtected.append(entry)
                continue
            }
            if claimed.contains(entry.chord) {
                skippedConflicts.append(entry)
                continue
            }
            claimed.insert(entry.chord)
            toApply.append(entry)
        }
        return Plan(
            toApply: toApply, skippedProtected: skippedProtected, skippedConflicts: skippedConflicts)
    }

    static func ansiLetterKeyCode(_ letter: String) -> Int? {
        switch letter.uppercased() {
        case "A": kVK_ANSI_A
        case "B": kVK_ANSI_B
        case "C": kVK_ANSI_C
        case "D": kVK_ANSI_D
        case "E": kVK_ANSI_E
        case "F": kVK_ANSI_F
        case "G": kVK_ANSI_G
        case "H": kVK_ANSI_H
        case "I": kVK_ANSI_I
        case "J": kVK_ANSI_J
        case "K": kVK_ANSI_K
        case "L": kVK_ANSI_L
        case "M": kVK_ANSI_M
        case "N": kVK_ANSI_N
        case "O": kVK_ANSI_O
        case "P": kVK_ANSI_P
        case "Q": kVK_ANSI_Q
        case "R": kVK_ANSI_R
        case "S": kVK_ANSI_S
        case "T": kVK_ANSI_T
        case "U": kVK_ANSI_U
        case "V": kVK_ANSI_V
        case "W": kVK_ANSI_W
        case "X": kVK_ANSI_X
        case "Y": kVK_ANSI_Y
        case "Z": kVK_ANSI_Z
        default: nil
        }
    }
}
