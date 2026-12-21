#if DEBUG
    import AppKit
    import FoxpinCore
    import FoxpinMac

    /// Exercise the same install, Launch Services handoff and subsequent restart as
    /// the two UI buttons. Only a fresh test directory may receive the app or data.
    @MainActor enum InstallCheck {
        static var root: URL? {
            let arguments = CommandLine.arguments
            guard arguments.contains("--test-install") || arguments.contains("--test-install-child"),
                let path = ProcessInfo.processInfo.environment["FOXPIN_INSTALL_TEST_ROOT"]
            else { return nil }
            let root = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath()
            guard root.lastPathComponent.hasPrefix(".install-check."),
                ["/tmp", "/private/tmp"].contains(root.deletingLastPathComponent().path),
                Product.home.resolvingSymlinksInPath().path
                    == root.appendingPathComponent("Archives").resolvingSymlinksInPath().path,
                FileManager.default.fileExists(atPath: root.appendingPathComponent("isolated-test").path)
            else { return nil }
            return root
        }

        static func environment(_ root: URL) -> [String: String] {
            [
                "FOXPIN_HOME": root.appendingPathComponent("Archives").path,
                "FOXPIN_SKILL_HOME": root.appendingPathComponent("Agents").path,
                "FOXPIN_INSTALL_TEST_ROOT": root.path,
            ]
        }

        private static func focusedWindow() async throws -> NSWindow {
            for _ in 0..<50 {
                try await Task.sleep(for: .milliseconds(50))
                if NSApp.activationPolicy() == .regular, NSApp.isActive,
                    let window = NSApp.keyWindow, window.title == "Foxpin", window.isVisible,
                    !window.isMiniaturized, window.isOnActiveSpace, window.occlusionState.contains(.visible)
                {
                    return window
                }
            }
            throw Reason.timeout
        }

        static func run(studio: Studio, workspace: WorkspaceWindow, checkInterface: () -> Bool) async {
            let plan = studio.installation
            guard let root, plan.destination == AppInstallation(home: root).destination else { exit(2) }
            let staged = root.appendingPathComponent("installed")
            let finished = root.appendingPathComponent("restarted")
            let fm = FileManager.default
            do {
                let isChild = CommandLine.arguments.contains("--test-install-child")
                let foreground = CommandLine.arguments.contains("--check-foreground")
                let revisit = fm.fileExists(atPath: root.appendingPathComponent("revisit").path)
                let restarting = !revisit && fm.fileExists(atPath: staged.path)
                guard studio.preferences.engine == .local, studio.modelActivity == .idle,
                    !fm.fileExists(atPath: Product.home.appendingPathComponent("models").path)
                else { throw ArchiveError.invalid }
                if revisit && !isChild {
                    guard !plan.inApplications, plan.isReadOnlyVolume, await Relaunch.openInstalledCopy(of: plan)
                    else { exit(12) }
                    NSApp.terminate(nil)
                    return
                }
                let destination = Relaunch.destination(in: CommandLine.arguments)
                if isChild {
                    guard let parent = Relaunch.parent(in: CommandLine.arguments), plan.inApplications,
                        plan.source.resolvingSymlinksInPath().path == plan.destination.resolvingSymlinksInPath().path
                    else { exit(3) }
                    await Relaunch.waitForExit(of: parent)
                    guard NSRunningApplication(processIdentifier: parent)?.isTerminated != false, checkInterface(),
                        try Preferences.load(root: Product.home).glossary == "Foxpin fixture"
                    else { exit(4) }
                    let expected: Screen = restarting ? .permissions : (foreground || revisit ? .setup : .agents)
                    guard destination == expected else { exit(9) }
                } else {
                    guard !plan.inApplications, !fm.fileExists(atPath: plan.destination.path) else { exit(5) }
                }
                if foreground {
                    studio.openScreen = { [weak studio] screen in
                        if let studio { workspace.open(screen, studio: studio) }
                    }
                    studio.openGuide(returnTo: isChild ? destination : nil)
                    guard studio.screen == destination else { exit(10) }
                    let window = try await focusedWindow()
                    if restarting {
                        // Closing the window must preserve both the app and its current section.
                        window.performClose(nil)
                        guard !window.isVisible, NSApp.activationPolicy() == .regular,
                            NSApp.delegate?.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: false) == false,
                            try await focusedWindow() === window, studio.screen == .permissions
                        else { exit(11) }
                    }
                    let step = revisit ? "revisit" : (restarting ? "reopen" : (isChild ? "installed" : "source"))
                    try Data("visible".utf8).write(to: root.appendingPathComponent("focus-" + step))
                }
                if revisit {
                    try Data("revisit OK".utf8).write(
                        to: root.appendingPathComponent("revisited"), options: .withoutOverwriting)
                    exit(0)
                }
                if restarting {
                    try Data("restart OK".utf8).write(to: finished, options: .withoutOverwriting)
                    exit(0)
                }
                if isChild {
                    try Data("install OK".utf8).write(to: staged, options: .withoutOverwriting)
                }
                studio.screen = isChild ? .permissions : (foreground ? .setup : .agents)
                studio.preferences.glossary = "Foxpin fixture"
                studio.installOrRestart(restart: isChild)
                for _ in 0..<240 {
                    try await Task.sleep(for: .milliseconds(100))
                    if let message = studio.installationError {
                        try Data(message.utf8).write(to: root.appendingPathComponent("failure"))
                        exit(6)
                    }
                }
                exit(7)
            } catch {
                try? Data("Échec du contrôle d’installation · \(error)".utf8)
                    .write(to: root.appendingPathComponent("failure"))
                print(error)
                exit(8)
            }
        }
    }
#endif
