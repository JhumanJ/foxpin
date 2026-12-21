extension ShortcutBinding {
    // These are global bindings. Keep the host app's standard editing and
    // window commands, Foxpin's own navigation and system shortcuts usable.
    package var isReserved: Bool {
        switch modifiers {
        case .command: "azxcvqhwm,0123/ ".contains(key) || key == "\t"
        case [.command, .shift]: "zf345".contains(key) || key == "\t"
        case [.command, .option]: key == "\u{1B}" || key == " "
        case [.command, .control]: key == "q" || key == " "
        default: false
        }
    }
}
