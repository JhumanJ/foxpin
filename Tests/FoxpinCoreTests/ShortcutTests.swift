import AppKit
import Carbon.HIToolbox
import FoxpinMac
import Testing

@testable import FoxpinCore

struct ShortcutTests {
    @Test func legacyPreferencesAndResetAfterRelaunch() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        var original = Preferences()
        original.glossary = "Foxpin"
        original.retention = 90
        original.strict = true
        original.navigation = true

        var legacy = original
        legacy.undoKey = "U"
        legacy.requireControl = true
        try legacy.save(root: home)
        let json = try #require(JSONSerialization.jsonObject(with: Coding.encoder.encode(legacy)) as? [String: Any])
        #expect(json["shortcutOverrides"] == nil && json["customPointingModifiers"] == nil)
        var settings = try Preferences.load(root: home)
        #expect(settings.shortcut(.undo).label == "⌃⌥U")
        #expect(settings.pointingModifiers == [.control, .option])

        let bindings: [ShortcutAction: ShortcutBinding] = [
            .record: ShortcutBinding(key: "p", modifiers: [.control, .command]),
            .region: ShortcutBinding(key: "7", modifiers: [.control, .option]),
            .history: ShortcutBinding(key: "j", modifiers: [.option, .shift]),
            .undo: ShortcutBinding(key: "u", modifiers: [.control, .shift]),
            .escape: ShortcutBinding(key: "\u{F711}", modifiers: []),
        ]
        #expect(bindings.count == ShortcutAction.allCases.count)
        for (action, binding) in bindings { settings.setShortcut(binding, for: action) }
        settings.pointingModifiers = [.shift, .command]
        try settings.save(root: home)
        var restored = try Preferences.load(root: home)
        #expect(restored == settings)
        #expect(restored.modifiers == "⇧⌘")
        for (action, binding) in bindings { #expect(restored.shortcut(action) == binding) }

        restored.setShortcut(ShortcutAction.undo.defaultBinding, for: .undo)
        #expect(restored.shortcut(.undo).label == "⌃⌥Z")
        #expect(restored.shortcut(.record).label == "⌃⌘P")
        restored.resetShortcuts()
        try restored.save(root: home)
        #expect(try Preferences.load(root: home) == original)
        for action in ShortcutAction.allCases { #expect(restored.shortcut(action) == action.defaultBinding) }
    }

    @Test func noBareTextOrInvalidPointingModifiers() throws {
        var settings = Preferences()
        for binding in [
            ShortcutBinding(key: "a", modifiers: []),
            ShortcutBinding(key: "9", modifiers: .shift),
            ShortcutBinding(key: " ", modifiers: []),
            ShortcutBinding(key: "ab", modifiers: .command),
            ShortcutBinding(key: "z", modifiers: .command),
            ShortcutBinding(key: "q", modifiers: .command),
            ShortcutBinding(key: "v", modifiers: ShortcutModifiers(rawValue: 128)),
            ShortcutAction.escape.defaultBinding,
        ] {
            settings.setShortcut(binding, for: .record)
            #expect(settings.shortcut(.record) == ShortcutAction.record.defaultBinding)
        }
        for raw in UInt8(1)...ShortcutModifiers.all.rawValue {
            let modifiers = ShortcutModifiers(rawValue: raw)
            settings.pointingModifiers = modifiers
            let restored = try JSONDecoder().decode(Preferences.self, from: Coding.encoder.encode(settings))
            #expect(restored.pointingModifiers == modifiers)
            settings.pointingModifiers = []
            settings.pointingModifiers = ShortcutModifiers(rawValue: 64)
            #expect(settings.pointingModifiers == modifiers)
        }
    }

    @Test func staleOrUnsafeOverridesNeverBindUnmodifiedClicksOrTyping() throws {
        var original = Preferences()
        original.strict = true
        var json = try #require(JSONSerialization.jsonObject(with: Coding.encoder.encode(original)) as? [String: Any])
        json["customPointingModifiers"] = 0
        json["shortcutOverrides"] = [
            "record": ["key": "z", "modifiers": ShortcutModifiers.command.rawValue],
            "escape": ["key": "a", "modifiers": 0],
        ]
        let restored = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(restored.pointingModifiers == .option && restored.strict)
        #expect(restored.shortcut(.record) == ShortcutAction.record.defaultBinding)
        #expect(restored.shortcut(.escape).isEscape)
    }

    @MainActor @Test func captureAndConflictsWithoutGlobalRegistration() throws {
        func capture(_ code: Int, _ flags: NSEvent.ModifierFlags = [], repeated: Bool = false) throws
            -> ShortcutBinding?
        {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                    context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: repeated,
                    keyCode: UInt16(code)))
            return ShortcutBinding(event: event)
        }

        // AZERTY's number row still records the digit at the corresponding physical position.
        let four = try #require(try capture(kVK_ANSI_4, [.control, .option, .capsLock]))
        #expect(four == ShortcutAction.region.defaultBinding)
        #expect(four.keyEquivalent == "4" && four.flags == [.control, .option])
        #expect(try capture(kVK_Escape)?.isEscape == true)
        #expect(try capture(kVK_F14, [.function])?.label == "F14")
        #expect(try capture(kVK_RightArrow, [.option, .numericPad, .function])?.label == "⌥→")
        #expect(try capture(kVK_ANSI_R, [.shift]) == nil)
        #expect(try capture(kVK_Escape, repeated: true) == nil)

        let keys = Shortcuts()
        defer { keys.remove() }
        var settings = Preferences()
        #expect(keys.conflict(four, for: .record, preferences: settings) == .region)
        #expect(keys.conflict(four, for: .region, preferences: settings) == nil)
        let f14 = try #require(try capture(kVK_F14))
        settings.setShortcut(f14, for: .undo)
        #expect(keys.conflict(f14, for: .escape, preferences: settings) == .undo)
        #expect(keys.conflict(ShortcutAction.undo.defaultBinding, for: .escape, preferences: settings) == nil)
        #expect(!keys.isAvailable(ShortcutBinding(key: "v", modifiers: .command)))
    }
}
