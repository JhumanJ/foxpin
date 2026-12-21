import Carbon.HIToolbox
import CoreFoundation
import Foundation
import FoxpinCore

@MainActor package final class Shortcuts {
    package typealias Action = ShortcutAction

    private struct Registration {
        let binding: ShortcutBinding
        let code: UInt16
        let ref: EventHotKeyRef
    }
    private static let signature: OSType = 0x4658_504e
    private var handler: EventHandlerRef?
    private var refs: [Action: Registration] = [:]
    private var modifiedEscape: [EventHotKeyRef] = []
    private func removeModifiedEscape() {
        for ref in modifiedEscape { UnregisterEventHotKey(ref) }
        modifiedEscape.removeAll()
    }
    package var handle: ((Action, Bool) -> Void)?
    package init() {
        var specs = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, pointer -> OSStatus in
                guard let event, let pointer else { return OSStatus(eventNotHandledErr) }
                var key = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &key)
                guard status == noErr, key.signature == 0x4658_504e, key.id < Action.allCases.count else {
                    return OSStatus(eventNotHandledErr)
                }
                let action = Action.allCases[Int(key.id)]
                let owner = Unmanaged<Shortcuts>.fromOpaque(pointer).takeUnretainedValue()
                let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                MainActor.assumeIsolated { owner.handle?(action, down) }
                return noErr
            }, specs.count, &specs, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    private func register(_ binding: ShortcutBinding, code: UInt16, id: UInt32) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(code), binding.modifiers.carbon, EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        return status == noErr ? ref : nil
    }

    package func conflict(_ binding: ShortcutBinding, for action: Action, preferences: Preferences) -> Action? {
        let layout = ShortcutLayout()
        let code = layout.code(for: binding.key)
        return Action.allCases.first { other in
            guard other != action else { return false }
            let existing = preferences.shortcut(other)
            return binding == existing
                || (code != nil && existing.modifiers == binding.modifiers && layout.code(for: existing.key) == code)
        }
    }

    package func isAvailable(_ binding: ShortcutBinding) -> Bool {
        guard binding.isValid, !binding.isReserved, let code = ShortcutLayout().code(for: binding.key) else {
            return false
        }
        if refs.values.contains(where: { $0.binding == binding && $0.code == code }) { return true }
        guard let probe = register(binding, code: code, id: .max) else { return false }
        UnregisterEventHotKey(probe)
        return true
    }

    package func configure(recording: Bool, preferences: Preferences) -> [Action] {
        removeModifiedEscape()
        let layout = ShortcutLayout()
        // Release changed combinations before claiming any replacements, e.g.
        // when resetting swapped keys. Don't lose the key-up of a held record key.
        for (action, registration) in refs {
            let needed = recording || (action != .escape && action != .undo)
            let current = preferences.shortcut(action)
            if !needed || current != registration.binding
                || (!(recording && action == .record) && registration.code != layout.code(for: current.key))
            {
                UnregisterEventHotKey(registration.ref)
                refs.removeValue(forKey: action)
            }
        }

        var failed = [Action]()
        for (index, action) in Action.allCases.enumerated() {
            if refs[action] != nil || (!recording && (action == .undo || action == .escape)) { continue }
            let binding = preferences.shortcut(action)
            guard let code = layout.code(for: binding.key),
                let ref = register(binding, code: code, id: UInt32(index))
            else {
                failed.append(action)
                continue
            }
            refs[action] = Registration(binding: binding, code: code, ref: ref)
        }

        if recording, let escape = refs[.escape], escape.binding.isEscape,
            let index = Action.allCases.firstIndex(of: .escape)
        {
            // Reserve aliases last. Never take priority over an explicit choice.
            let held = preferences.shortcut(.record).modifiers
            let aliases: Set<ShortcutModifiers> = [
                preferences.pointingModifiers, held, preferences.pointingModifiers.union(held),
            ]
            for modifiers in aliases where !modifiers.isEmpty {
                let binding = ShortcutBinding(key: escape.binding.key, modifiers: modifiers)
                guard !binding.isReserved, let ref = register(binding, code: escape.code, id: UInt32(index)) else {
                    continue
                }
                modifiedEscape.append(ref)
            }
        }
        return failed
    }

    package func suspend() {
        removeModifiedEscape()
        for registration in refs.values { UnregisterEventHotKey(registration.ref) }
        refs.removeAll()
    }

    package func remove() {
        suspend()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}
