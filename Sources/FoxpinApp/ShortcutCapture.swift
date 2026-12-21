import AppKit
import FoxpinCore
import FoxpinMac

extension ShortcutAction {
    var title: String {
        switch self {
        case .record: localizedText("Commencer ou arrêter")
        case .region: localizedText("Sélectionner une zone")
        case .undo: localizedText("Annuler le dernier repère")
        case .history: localizedText("Ouvrir l’historique")
        case .escape: localizedText("Annuler la zone en cours ou la prise")
        }
    }

    var symbol: String {
        switch self {
        case .record: "mic"
        case .region: "viewfinder"
        case .undo: "arrow.uturn.backward"
        case .history: "clock"
        case .escape: "escape"
        }
    }
}

extension Studio {
    // Listen only inside Foxpin and only while a specific control is armed.
    // Releasing our own hotkeys first lets us detect duplicates without firing them.
    func beginShortcutCapture(_ action: ShortcutAction) {
        guard screen == .gestures, settingsAvailable, !phase.busy, !installing else { return }
        stopShortcutCapture()
        keys.suspend()
        capturingShortcut = action
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, self.capturingShortcut != nil else { return event }
            guard event.type == .keyDown else {
                self.stopShortcutCapture()
                return event
            }
            self.receiveShortcut(event)
            return nil
        }
        if shortcutMonitor == nil { stopShortcutCapture() }
    }

    func receiveShortcut(_ event: NSEvent) {
        guard let action = capturingShortcut, !event.isARepeat else { return }
        guard !phase.busy, !installing, screen == .gestures else {
            stopShortcutCapture()
            return
        }
        guard let binding = ShortcutBinding(event: event) else {
            shortcutIssue = (action, localizedText("Ajoutez ⌃, ⌥ ou ⌘, ou utilisez une touche de fonction."))
            return
        }
        if binding.isEscape {
            stopShortcutCapture()
            return
        }
        applyShortcut(binding, to: action)
    }

    func applyShortcut(_ binding: ShortcutBinding, to action: ShortcutAction) {
        guard settingsAvailable, !phase.busy, !installing else { return }
        if let other = keys.conflict(binding, for: action, preferences: preferences) {
            shortcutIssue = (action, localizedText("Déjà utilisé pour « %@ ».", other.title))
            return
        }
        if binding.isReserved || !shortcutAvailable(binding) {
            shortcutIssue = (action, localizedText("%@ est indisponible. Essayez un autre raccourci.", binding.label))
            return
        }
        preferences.setShortcut(binding, for: action)
        stopShortcutCapture()
    }

    private func shortcutAvailable(_ binding: ShortcutBinding) -> Bool {
        #if DEBUG
            if pointer.fixturePID != nil { return true }
        #endif
        return keys.isAvailable(binding)
    }

    func stopShortcutCapture() {
        if shortcutIssue != nil { shortcutIssue = nil }
        guard capturingShortcut != nil else { return }
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
        shortcutMonitor = nil
        capturingShortcut = nil
        configureKeys()
    }

    func restoreShortcuts() {
        guard settingsAvailable, !phase.busy, !installing else { return }
        stopShortcutCapture()
        preferences.resetShortcuts()
    }
}
