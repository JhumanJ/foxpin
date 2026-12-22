import AVFoundation
import AppKit
import FoxpinCore
import FoxpinMac

/// Start the new bundle before leaving this one, then let its delegate wait for
/// the previous instance to release the menu item, archive and global shortcuts.
@MainActor enum Relaunch {
    static func parent(in arguments: [String]) -> pid_t? {
        guard arguments.count >= 3, arguments[1] == "--continue-setup",
            let parent = pid_t(arguments[2]), parent > 1, parent != getpid()
        else { return nil }
        return parent
    }
    static func waitForExit(of parent: pid_t) async {
        guard let app = NSRunningApplication(processIdentifier: parent),
            app.bundleIdentifier == Product.bundleID
        else { return }
        for _ in 0..<120 {
            if app.isTerminated || Task.isCancelled { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    static func destination(in arguments: [String]) -> Screen {
        guard let flag = arguments.firstIndex(of: "--return-to"), arguments.indices.contains(flag + 1),
            let tab = Screen(rawValue: arguments[flag + 1]), tab.isSettings
        else { return .setup }
        return tab
    }

    /// Opening a second copy of this exact build should never restart onboarding.
    /// A different or unverifiable bundle still goes through the normal installer.
    static func openInstalledCopy(of plan: AppInstallation) async -> Bool {
        guard !plan.inApplications,
            let url = await Task.detached(
                priority: .userInitiated,
                operation: {
                    plan.identicalInstallation()
                }
            ).value
        else { return false }
        do {
            _ = try await open(url, trial: false, screen: .setup)
            return true
        } catch {
            return false
        }
    }

    static func open(_ url: URL, trial: Bool, screen: Screen) async throws -> NSRunningApplication {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = true
        config.hides = false
        config.arguments = ["--continue-setup", String(getpid())] + (trial ? ["--trial"] : [])
        if screen.isSettings { config.arguments += ["--return-to", screen.rawValue] }
        #if DEBUG
            if let root = InstallCheck.root {
                config.activates = CommandLine.arguments.contains("--check-foreground")
                if config.activates { config.arguments += ["--check-foreground"] }
                config.environment = InstallCheck.environment(root)
                config.arguments += ["--test-install-child"]
            }
        #endif
        let child = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        guard child.processIdentifier != getpid(), child.bundleIdentifier == Product.bundleID,
            child.bundleURL?.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path
        else { throw AppInstallation.Failure.invalidBundle }
        // Transfer focus while the installer is still alive. Waiting for its
        // termination before asking for activation can leave the child behind Finder.
        if config.activates && NSApp.isActive {
            NSApp.yieldActivation(to: child)
            _ = child.activate(from: .current, options: [])
        }
        return child
    }
}

extension Studio {
    var needsInstallation: Bool { !installation.inApplications && !useCurrentCopy }
    var contextStep: Preferences.ContextStep? {
        revisitedStep ?? (access || voiceOnlySetup ? preferences.contextStep : nil)
    }

    func revisitContext(_ step: Preferences.ContextStep) {
        guard !phase.busy, !installing, !requestingMic, !diagnosing, preferences.contextStep == nil else { return }
        if waitingFor != nil { finishAccessStep() }
        revisitedStep = step
    }

    var voiceConfigured: Bool {
        preferences.engine == .local ? hasModel && preferences.dictationLanguage.supportedLocally : hasKey
    }
    var voiceReady: Bool { voiceConfigured && micAccess == .authorized }
    var canRestart: Bool {
        !phase.busy && !installing && backup == nil && modelActivity == .idle && !requestingMic && !diagnosing
            && connectionTest != .testing
    }

    func installOrRestart(restart: Bool = false, approved: Data? = nil) {
        guard canRestart else { return }
        installationError = nil
        flush()
        guard !settingsAvailable || initialPreference == preferences else {
            installationError = localizedText("Impossible d’enregistrer vos réglages. Vérifiez le dossier de données.")
            return
        }
        let plan = installation
        installing = true
        Task {
            defer { installing = false }
            do {
                let app = try await Task.detached(priority: .userInitiated) {
                    if restart { return plan.source }
                    return try plan.install(replacing: approved)
                }.value
                do {
                    _ = try await Relaunch.open(app, trial: restart && useCurrentCopy, screen: screen)
                    installing = false
                    NSApp.terminate(nil)
                } catch {
                    installationError = localizedText(
                        "La copie est prête. Quittez Foxpin, puis ouvrez l’application dans le Finder.")
                    NSWorkspace.shared.activateFileViewerSelecting([app])
                }
            } catch AppInstallation.Failure.needsConfirmation(let signature) {
                pendingReplacement = signature
            } catch {
                installationError = error.localizedDescription
            }
        }
    }

    func step(for item: SystemAccess) -> SystemAccess.Next {
        item.next(
            allowed: item == .accessibility ? access : screenAccess,
            asked: askedFor.contains(item), mic: micAccess, automation: report.automation)
    }

    func canAsk(_ item: SystemAccess) -> Bool {
        let resumePointing = item == .accessibility && phase.live && !hud.pointing && !needsInstallation
        return !installing && !requestingMic && (!phase.busy || resumePointing)
    }

    func ask(_ item: SystemAccess) {
        guard canAsk(item) else { return }
        if needsInstallation {
            locationChoice = item
            return
        }
        refreshPermissions()
        let next = step(for: item)
        if next == .granted || next == .restricted { return }
        if next == .chrome {
            screen = .chrome
            return
        }
        if screen != .setup && screen != .permissions && item != .automation { screen = .permissions }
        permissionGuide.dismiss()
        askedFor.insert(item)
        waitingFor = item
        preferences.resumeAccess = item.rawValue
        preferences.resumeInGuide = screen == .setup && (item == .capture || item == .automation) ? true : nil
        flush()
        if next == .settings {
            openSettings(item)
            return
        }
        switch item {
        case .accessibility, .capture:
            // Go directly to the list. A second modal prompt would cover the drop target.
            openSettings(item)
        case .microphone:
            requestingMic = true
            Task {
                _ = await Permissions.requestMic()
                requestingMic = false
                refreshPermissions()
            }
        case .automation: break
        }
    }
    func finishAccessStep() {
        let confirmed = waitingFor.flatMap { step(for: $0) == .granted ? $0 : nil }
        let completedCapture = confirmed == .capture && preferences.resumeInGuide == true
        permissionGuide.finish(confirmed)
        waitingFor = nil
        preferences.resumeAccess = nil
        preferences.resumeInGuide = nil
        if completedCapture { completeContext(.capture) }
    }

    func advanceContext(_ step: Preferences.ContextStep) {
        guard (revisitedStep ?? preferences.contextStep) == step else { return }
        if waitingFor == (step == .capture ? .capture : .automation) { finishAccessStep() }
        completeContext(step)
    }

    private func completeContext(_ step: Preferences.ContextStep) {
        if revisitedStep == step {
            revisitedStep = nil
        } else if preferences.contextStep == step {
            preferences.advanceGuide()
        } else {
            return
        }
        flush()
    }

    private func openSettings(_ item: SystemAccess) {
        if NSWorkspace.shared.open(item.settingsURL) {
            permissionGuide.present(item, in: self)
        } else {
            // Keep the system route available if macOS cannot resolve the settings link.
            notice = localizedText(
                "Ouvrez Réglages Système › Confidentialité et sécurité, puis choisissez %@.", item.title)
            if item == .accessibility { Permissions.requestAccessibility() }
            if item == .capture { Permissions.requestScreen() }
        }
    }

    func monitorAccess(_ item: SystemAccess) async {
        // AX and screen preflight need no interaction. Never send Apple Events
        // or request access on a timer. The Chrome diagnostic remains explicit.
        guard item != .automation else { return }
        for _ in 0..<120 {
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard !Task.isCancelled, waitingFor == item else { return }
            if permissionGuide.model == nil { refreshPermissions() }
        }
    }

    func startFromWindow(_ mode: TakeMode) {
        guard !phase.busy else { return }
        start(mode)
    }
}
