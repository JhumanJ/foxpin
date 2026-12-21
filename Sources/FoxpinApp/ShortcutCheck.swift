#if DEBUG
    import AppKit
    import Carbon.HIToolbox
    import FoxpinCore
    import FoxpinMac
    import SwiftUI

    extension ViewCheck {
        // Only this process receives the synthetic keys. Never register shortcuts
        // or request permissions on behalf of the developer running the fixture.
        static func checkShortcuts(folder: URL) async throws {
            let root = Product.home.appendingPathComponent("shortcuts-\(UUID().uuidString)")
            let model = Studio(settings: Preferences(), root: root)
            model.pointer.fixturePID = getpid()
            defer {
                model.close()
                try? FileManager.default.removeItem(at: root)
            }
            model.screen = .gestures
            model.fixedPreviewPermissions = true
            model.access = true
            let original = model.preferences
            let win = WorkspaceWindow.make(studio: model, origin: NSPoint(x: -30000, y: -30000))
            guard let host = win.contentView else { throw ArchiveError.invalid }
            defer { win.orderOut(nil) }
            win.appearance = NSAppearance(named: .aqua)
            try await render(host, to: folder.appendingPathComponent("shortcuts.png"))
            func press(_ code: Int, _ flags: NSEvent.ModifierFlags = []) throws {
                guard
                    let event = NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                        windowNumber: win.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                        isARepeat: false, keyCode: UInt16(code))
                else { throw ArchiveError.invalid }
                NSApp.sendEvent(event)
            }
            model.beginShortcutCapture(.record)
            try press(kVK_ANSI_4, [.control, .option])
            guard model.shortcutIssue?.action == .record, model.capturingShortcut == .record,
                model.preferences == original, model.phase == .idle
            else { throw ArchiveError.invalid }
            try await render(host, to: folder.appendingPathComponent("shortcut-conflict.png"))
            try press(kVK_Escape)
            guard model.capturingShortcut == nil, model.shortcutIssue == nil, model.shortcutMonitor == nil,
                model.preferences == original
            else { throw ArchiveError.invalid }
            model.beginShortcutCapture(.record)
            try press(kVK_ANSI_7)
            guard model.shortcutIssue != nil, model.preferences == original else { throw ArchiveError.invalid }
            try press(kVK_ANSI_1, .command)
            guard model.shortcutIssue != nil, model.preferences == original else { throw ArchiveError.invalid }
            try press(kVK_ANSI_7, [.command, .control])
            guard model.capturingShortcut == nil, model.preferences.shortcut(.record).label == "⌃⌘7" else {
                throw ArchiveError.invalid
            }
            model.preferences.pointingModifiers = [.shift, .option]
            model.beginShortcutCapture(.history)
            model.screen = .voice
            guard model.shortcutMonitor == nil, model.capturingShortcut == nil else { throw ArchiveError.invalid }
            model.screen = .gestures
            model.phase = .recording
            model.beginShortcutCapture(.history)
            model.restoreShortcuts()
            guard model.shortcutMonitor == nil, model.preferences.shortcut(.record).label == "⌃⌘7" else {
                throw ArchiveError.invalid
            }
            model.phase = .idle
            model.flush()
            guard try Preferences.load(root: root) == model.preferences else { throw ArchiveError.invalid }
            let page = VStack(alignment: .leading, spacing: 15) { GesturesView(studio: model) }
            _ = try await renderSettings(page, to: folder.appendingPathComponent("shortcuts-edited.png"))
            model.restoreShortcuts()
            model.flush()
            guard model.preferences == original, try Preferences.load(root: root) == original else {
                throw ArchiveError.invalid
            }
            print("Pointage · modification, conflit, annulation, persistance et réinitialisation vérifiés")
        }
    }
#endif
