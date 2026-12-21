import AppKit
import FoxpinCore
import FoxpinMac

@main struct FoxpinApplication {
    @MainActor static func main() {
        let application = NSApplication.shared
        // Normal launches keep a Dock icon, including after the last window closes.
        let args = CommandLine.arguments.dropFirst()
        var background = args.first == "--check-permissions" || args.first == "--check-interface"
        #if DEBUG
            let checks = [
                "--render-check", "--self-annotation-check", "--native-check", "--native-target", "--web-surface-check",
                "--test-install", "--test-install-child",
            ]
            if args.contains(where: checks.contains) && !args.contains("--check-foreground") {
                background = true
            }
        #endif
        application.setActivationPolicy(background ? .accessory : .regular)
        if CommandLine.arguments.dropFirst().first == "--check-permissions" {
            AppLanguage.configure((try? Preferences.load(root: Product.home))?.interfaceLanguage)
            DispatchQueue.global(qos: .userInitiated).async {
                print(Diagnostics.report())
                exit(0)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                print(localizedText("Délai dépassé"))
                exit(5)
            }
            application.run()
            exit(0)
        }
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
