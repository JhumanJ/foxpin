import Foundation

package enum ShortcutAction: String, CaseIterable, Sendable {
    case record, region, history, undo, escape

    package var defaultBinding: ShortcutBinding {
        switch self {
        case .record: ShortcutBinding(key: "r", modifiers: [.control, .option])
        case .region: ShortcutBinding(key: "4", modifiers: [.control, .option])
        case .history: ShortcutBinding(key: "v", modifiers: [.control, .option])
        case .undo: ShortcutBinding(key: "z", modifiers: [.control, .option])
        case .escape: ShortcutBinding(key: "\u{1B}", modifiers: [])
        }
    }
}

package struct ShortcutModifiers: OptionSet, Codable, Hashable, Sendable {
    package let rawValue: UInt8
    package init(rawValue: UInt8) { self.rawValue = rawValue }
    package static let control = Self(rawValue: 1)
    package static let option = Self(rawValue: 2)
    package static let shift = Self(rawValue: 4)
    package static let command = Self(rawValue: 8)

    package static let all: Self = [.control, .option, .shift, .command]

    package var label: String {
        var result = ""
        if contains(.control) { result += "⌃" }
        if contains(.option) { result += "⌥" }
        if contains(.shift) { result += "⇧" }
        if contains(.command) { result += "⌘" }
        return result
    }
}

/// Persist a logical key, never a keyboard position or localized display name.
/// Special keys use the same Unicode characters as AppKit menu equivalents.
package struct ShortcutBinding: Hashable, Codable, Sendable {
    package let key: String
    package let modifiers: ShortcutModifiers

    package init(key: String, modifiers: ShortcutModifiers) {
        self.key = key.lowercased()
        self.modifiers = modifiers
    }

    package var isEscape: Bool { key == "\u{1B}" && modifiers.isEmpty }

    package var isValid: Bool {
        guard key.unicodeScalars.count == 1, let scalar = key.unicodeScalars.first,
            key == key.lowercased(), modifiers.isSubset(of: .all)
        else { return false }
        if key == "\u{1B}" || (0xF704...0xF717).contains(scalar.value) { return true }
        // Never intercept ordinary typing, navigation or Shift + a character.
        guard !modifiers.intersection([.command, .control, .option]).isEmpty else { return false }
        if Self.symbols[key] != nil { return true }
        return scalar.properties.isAlphabetic || CharacterSet.decimalDigits.contains(scalar)
            || CharacterSet.punctuationCharacters.contains(scalar) || CharacterSet.symbols.contains(scalar)
    }

    private static let symbols = [
        " ": "␣", "\r": "↩", "\t": "⇥", "\u{7F}": "⌫", "\u{F728}": "⌦",
        "\u{F700}": "↑", "\u{F701}": "↓", "\u{F702}": "←", "\u{F703}": "→",
        "\u{F729}": "↖", "\u{F72B}": "↘", "\u{F72C}": "⇞", "\u{F72D}": "⇟",
    ]

    package var label: String {
        if key == "\u{1B}" { return modifiers.label + localizedText("Échap") }
        if let code = key.unicodeScalars.first?.value, (0xF704...0xF717).contains(code) {
            return modifiers.label + "F" + String(code - 0xF704 + 1)
        }
        return modifiers.label + (Self.symbols[key] ?? key.uppercased())
    }
}
