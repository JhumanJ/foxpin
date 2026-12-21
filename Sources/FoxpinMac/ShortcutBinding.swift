import AppKit
import Carbon.HIToolbox
import FoxpinCore

extension ShortcutModifiers {
    package init(flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.command) { insert(.command) }
    }

    package var flags: NSEvent.ModifierFlags {
        var result: NSEvent.ModifierFlags = []
        if contains(.control) { result.insert(.control) }
        if contains(.option) { result.insert(.option) }
        if contains(.shift) { result.insert(.shift) }
        if contains(.command) { result.insert(.command) }
        return result
    }

    var carbon: UInt32 {
        var result = 0
        if contains(.control) { result |= controlKey }
        if contains(.option) { result |= optionKey }
        if contains(.shift) { result |= shiftKey }
        if contains(.command) { result |= cmdKey }
        return UInt32(result)
    }
}

extension ShortcutBinding {
    @MainActor package init?(event: NSEvent) {
        guard event.type == .keyDown, !event.isARepeat, let key = ShortcutLayout().keys[event.keyCode] else {
            return nil
        }
        self.init(key: key, modifiers: ShortcutModifiers(flags: event.modifierFlags))
        guard isValid else { return nil }
    }

    package var keyEquivalent: String { key }
    package var flags: NSEvent.ModifierFlags { modifiers.flags }
}

/// Use the same translation for capture, conflict detection and registration.
/// Keep the number row stable (including on AZERTY), but follow layout changes
/// for letters. Translate without modifiers so Option and Shift are counted once.
@MainActor struct ShortcutLayout {
    let keys: [UInt16: String]

    private static let fixedKeys: [UInt16: String] = {
        var result: [Int: String] = [
            kVK_Escape: "\u{1B}", kVK_Space: " ", kVK_Return: "\r", kVK_Tab: "\t",
            kVK_Delete: "\u{7F}", kVK_ForwardDelete: "\u{F728}", kVK_UpArrow: "\u{F700}",
            kVK_DownArrow: "\u{F701}", kVK_LeftArrow: "\u{F702}", kVK_RightArrow: "\u{F703}",
            kVK_Home: "\u{F729}", kVK_End: "\u{F72B}", kVK_PageUp: "\u{F72C}", kVK_PageDown: "\u{F72D}",
        ]
        let numbers = [
            kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
            kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
        ]
        for (index, code) in numbers.enumerated() { result[code] = String(index) }
        let functions = [
            kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
            kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
        ]
        for (index, code) in functions.enumerated() {
            if let scalar = UnicodeScalar(0xF704 + index) { result[code] = String(scalar) }
        }
        return Dictionary(uniqueKeysWithValues: result.map { (UInt16($0.key), $0.value) })
    }()

    private static let ansi = Dictionary(
        uniqueKeysWithValues: zip(
            "abcdefghijklmnopqrstuvwxyz".map(String.init),
            [
                kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G,
                kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M, kVK_ANSI_N,
                kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U,
                kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z,
            ].map(UInt16.init)))

    init() {
        var result = Self.fixedKeys
        if let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let prop = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        {
            let data = Unmanaged<CFData>.fromOpaque(prop).takeUnretainedValue()
            if CFDataGetLength(data) >= MemoryLayout<UCKeyboardLayout>.size, let bytes = CFDataGetBytePtr(data) {
                withExtendedLifetime(source) {
                    let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
                    for code in UInt16(0)...50 where result[code] == nil {
                        var state: UInt32 = 0
                        var count = 0
                        var chars = [UniChar](repeating: 0, count: 4)
                        let status = UCKeyTranslate(
                            layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                            OptionBits(kUCKeyTranslateNoDeadKeysMask), &state, chars.count, &count, &chars)
                        if status == noErr, count == 1 {
                            result[code] = String(utf16CodeUnits: chars, count: count).lowercased()
                        }
                    }
                }
            }
        }
        for (letter, code) in Self.ansi where result[code] == nil { result[code] = letter }
        keys = result
    }

    func code(for key: String) -> UInt16? {
        // Some input sources have no Latin letters. Preserve access to defaults there.
        keys.compactMap { $0.value == key ? $0.key : nil }.min() ?? Self.ansi[key]
    }
}
