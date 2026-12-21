import AppKit
import FoxpinCore
import FoxpinMac
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private var item: NSStatusItem!
    #if DEBUG
        private let studio = Studio(
            installation: InstallCheck.root.map { AppInstallation(home: $0) } ?? AppInstallation())
    #else
        private let studio = Studio()
    #endif
    private let workspace = WorkspaceWindow()
    private let pill = PillController()
    private var pruneTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.dropFirst().first == "--check-interface" {
            if CommandLine.arguments.contains("--expect-image") {
                guard studio.installation.isReadOnlyVolume, studio.needsInstallation else { exit(1) }
                print("Image en lecture seule · installation proposée avant le lien du CLI")
            }
            exit(checkInterface() ? 0 : 1)
        }
        #if DEBUG
            if CommandLine.arguments.contains("--test-install")
                || CommandLine.arguments.contains("--test-install-child")
            {
                Task { await InstallCheck.run(studio: studio, workspace: workspace) { self.checkInterface() } }
                return
            }
            if CommandLine.arguments.contains("--recovery-check") {
                Task { await RecoveryCheck.run() }
                return
            }
            if CommandLine.arguments.contains("--self-annotation-check") {
                guard ProcessInfo.processInfo.environment["FOXPIN_HOME"] != nil,
                    ProcessInfo.processInfo.environment["FOXPIN_NATIVE_CHECK"] == "1"
                else { exit(2) }
                Task {
                    do {
                        try await SelfAnnotationCheck.run()
                        exit(0)
                    } catch {
                        print("Contrôle de Foxpin impossible", error)
                        exit(1)
                    }
                }
                return
            }
            if CommandLine.arguments.contains("--native-check") || CommandLine.arguments.contains("--web-surface-check")
            {
                Task { await NativeCheck.run() }
                return
            }
            if CommandLine.arguments.contains("--native-target") {
                NativeCheck.showTarget()
                return
            }
            if let index = CommandLine.arguments.firstIndex(of: "--render-check"),
                CommandLine.arguments.indices.contains(index + 1)
            {
                let folder = URL(fileURLWithPath: CommandLine.arguments[index + 1])
                guard checkInterface() else {
                    print("Échec du contrôle du menu")
                    exit(1)
                }
                Task { await ViewCheck.run(studio, folder: folder) }
                return
            }
        #endif
        Task {
            let parent = Relaunch.parent(in: CommandLine.arguments)
            if let parent {
                await Relaunch.waitForExit(of: parent)
                studio.useCurrentCopy = CommandLine.arguments.contains("--trial")
            }
            await launch(showGuide: parent != nil)
        }
    }

    private func launch(showGuide: Bool) async {
        // A permission preflight uses the same bundle ID in accessory mode.
        // Only a regular instance can actually receive and show the workspace.
        if let current = NSRunningApplication.runningApplications(withBundleIdentifier: Product.bundleID).first(where: {
            $0.processIdentifier != getpid() && !$0.isTerminated && $0.activationPolicy == .regular
        }) {
            if NSApp.isActive { NSApp.yieldActivation(to: current) }
            _ = current.activate(from: .current, options: [])
            // Activation alone doesn't reopen a window the user closed.
            if let url = current.bundleURL { NSWorkspace.shared.open(url) }
            NSApp.terminate(nil)
            return
        }
        if !showGuide, await Relaunch.openInstalledCopy(of: studio.installation) {
            NSApp.terminate(nil)
            return
        }
        studio.startUpdates()
        installMenuBar()
        installStatusItem()
        studio.languageChanged = { [weak self] in
            self?.installMenuBar()
            self?.updateStatus()
        }
        studio.openScreen = { [weak self] screen in
            guard let self else { return }
            self.workspace.open(screen, studio: self.studio)
        }
        studio.statusChanged = { [weak self] in self?.updateStatus() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(layoutChanged), name: NSTextInputContext.keyboardSelectionDidChangeNotification,
            object: nil)
        studio.announce = { [weak self] value in self?.pill.announce(value) }
        studio.showHUD = { [weak self] in
            guard let self else { return }
            self.pill.show(self.studio)
        }
        studio.hideHUD = { [weak self] in
            guard let self else { return }
            self.pill.hide(self.studio)
        }
        studio.launch(returnTo: showGuide ? Relaunch.destination(in: CommandLine.arguments) : nil)
        updateStatus()
        pruneTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self, !self.studio.phase.busy { self.studio.refreshHistory(prune: true) }
            }
        }
    }

    private func installMenuBar() {
        let bar = NSMenu()
        let edit = NSMenu(title: localizedText("Édition"))
        for (name, selector, key) in [
            (localizedText("Annuler la dernière action"), "undo:", "z"), (localizedText("Rétablir"), "redo:", "Z"),
            (localizedText("Couper"), "cut:", "x"),
            (localizedText("Copier"), "copy:", "c"), (localizedText("Coller"), "paste:", "v"),
            (localizedText("Tout sélectionner"), "selectAll:", "a"),
        ] {
            edit.addItem(withTitle: name, action: Selector(selector), keyEquivalent: key)
        }
        let appMenu = NSMenu(title: "Foxpin")
        appMenu.addItem(withTitle: localizedText("Afficher Foxpin"), action: #selector(self.home), keyEquivalent: "0")
            .target = self
        let settings = appMenu.addItem(
            withTitle: localizedText("Réglages…"), action: #selector(self.settings), keyEquivalent: ",")
        settings.target = self
        if studio.updatesAvailable {
            appMenu.addItem(
                withTitle: localizedText("Rechercher des mises à jour…"), action: #selector(checkForUpdates),
                keyEquivalent: ""
            ).target = self
        }
        let reveal = appMenu.addItem(
            withTitle: localizedText("Afficher Foxpin dans le Finder"), action: #selector(self.reveal),
            keyEquivalent: "f")
        reveal.target = self
        reveal.keyEquivalentModifierMask = [.command, .shift]
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: localizedText("Masquer Foxpin"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(
            withTitle: localizedText("Réduire"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        appMenu.addItem(
            withTitle: localizedText("Fermer"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(
            withTitle: localizedText("Quitter Foxpin"), action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        for sub in [appMenu, edit] {
            let root = NSMenuItem()
            root.submenu = sub
            bar.addItem(root)
        }
        NSApp.mainMenu = bar
    }
    @objc private func checkForUpdates() { studio.checkForUpdates() }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action != #selector(checkForUpdates) || studio.canCheckForUpdates
    }
    @objc private func layoutChanged() { studio.configureKeys() }
    func applicationDidBecomeActive(_ notification: Notification) { studio.refreshPermissions() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Preserve the step, the selected settings pane and any unsaved field.
        workspace.open(studio.screen, studio: studio)
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        for (title, action) in [
            (localizedText("Afficher Foxpin"), #selector(home)), (localizedText("Historique"), #selector(history)),
            (localizedText("Réglages…"), #selector(settings)),
            (localizedText("Afficher dans le Finder"), #selector(reveal)),
        ] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        return menu
    }
    @objc func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([studio.installation.source])
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if studio.updates?.relaunching == true {
            return studio.phase.busy || studio.backup != nil || studio.modelActivity != .idle
                ? .terminateCancel : .terminateNow
        }
        if studio.phase == .finalizing || studio.installing || studio.modelActivity == .removing {
            return .terminateCancel
        }
        if studio.phase.busy {
            // Keep the process alive through transcription and the archive write.
            studio.stop()
            return .terminateCancel
        }
        if studio.backup != nil {
            studio.openScreen?(.history)
            return .terminateCancel
        }
        return .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) { studio.close() }
    private func installStatusItem(visible: Bool = true) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if !visible { item.isVisible = false }
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        updateStatus()
    }
    private func updateStatus() {
        let label: String
        switch studio.phase {
        case .preparing: label = localizedText("Préparation")
        case .finalizing: label = localizedText("Traitement")
        case .recording: label = studio.hud.voice ? localizedText("Enregistrement") : localizedText("Pointage")
        case .recoverableFailure: label = localizedText("Prise à vérifier")
        case .copied: label = localizedText("Prise copiée")
        case .idle: label = studio.preferences.shortcut(.record).label
        }
        item.button?.image = Brand.menu
        item.button?.contentTintColor = studio.phase.live ? Brand.accent : nil
        item.button?.toolTip = "Foxpin · \(label)"
        item.button?.setAccessibilityLabel("Foxpin · \(label)")
    }

    /// Check the real AppKit menu without launching a take, loading the archive or installing shortcuts.
    private func checkInterface() -> Bool {
        // The synchronous --check-interface process exits before Sparkle can
        // schedule a check on the next run loop. Longer fixtures never start it.
        let service = AppUpdates(studio: studio)
        studio.updates = service
        let checkStartup =
            CommandLine.arguments.dropFirst().first == "--check-interface"
            && !studio.installation.isReadOnlyVolume
        if checkStartup {
            do {
                try service.controller.updater.start()
            } catch {
                print(error.localizedDescription)
                return false
            }
        }
        installMenuBar()
        installStatusItem(visible: false)
        defer { NSStatusBar.system.removeStatusItem(item) }
        guard let menu = item.menu, let button = item.button, let symbol = button.image, symbol.isTemplate,
            symbol.size == NSSize(width: 18, height: 18), symbol === Brand.menu,
            symbol.representations.contains(where: { $0.pixelsWide == 36 && $0.pixelsHigh == 36 }),
            button.toolTip == "Foxpin · " + studio.preferences.shortcut(.record).label,
            NSApp.applicationIconImage?.isValid == true,
            Brand.symbol.isValid, Brand.symbol.size.width == 512
        else { return false }
        menuNeedsUpdate(menu)
        func matches(_ title: String, _ action: ShortcutAction) -> Bool {
            let binding = studio.preferences.shortcut(action)
            guard let row = menu.item(withTitle: title) else { return false }
            return row.keyEquivalent.lowercased() == binding.keyEquivalent.lowercased()
                && row.keyEquivalentModifierMask == binding.flags
        }
        let updateTitle = localizedText("Rechercher des mises à jour…")
        guard let appUpdate = NSApp.mainMenu?.items.first?.submenu?.item(withTitle: updateTitle),
            appUpdate.action == #selector(checkForUpdates),
            let statusUpdate = menu.item(withTitle: updateTitle), statusUpdate.action == #selector(checkForUpdates),
            !checkStartup || (validateMenuItem(appUpdate) && statusUpdate.isEnabled)
        else { return false }
        let titles = Set(menu.items.map(\.title))
        guard
            [
                localizedText("Démarrer une prise"), localizedText("Note sur un élément"),
                localizedText("Annoter sans micro"), localizedText("Historique"), localizedText("Réglages…"),
                localizedText("Accueil"), localizedText("Quitter Foxpin"),
            ]
            .allSatisfy(titles.contains),
            matches(localizedText("Démarrer une prise"), .record),
            matches(localizedText("Délimiter une zone"), .region),
            matches(localizedText("Historique"), .history)
        else { return false }
        func hasSingleStop(_ shortcut: ShortcutAction) -> Bool {
            let rows = menu.items.filter { $0.action == #selector(stopTake) }
            return rows.count == 1 && rows[0].isEnabled && matches(localizedText("Terminer et copier"), shortcut)
        }
        let openScreen = studio.openScreen
        defer {
            studio.stopAfterStart = false
            studio.openScreen = openScreen
            studio.backup = nil
            studio.phase = .idle
        }
        studio.phase = .preparing
        menuNeedsUpdate(menu)
        guard hasSingleStop(.escape), applicationShouldTerminate(NSApp) == .terminateCancel, studio.stopAfterStart
        else { return false }
        studio.phase = .recording
        updateStatus()
        menuNeedsUpdate(menu)
        guard !validateMenuItem(appUpdate), menu.item(withTitle: updateTitle)?.isEnabled == false,
            button.image === Brand.menu, button.contentTintColor != nil,
            hasSingleStop(.record), applicationShouldTerminate(NSApp) == .terminateCancel,
            matches(localizedText("Annuler le dernier repère"), .undo),
            menu.item(withTitle: localizedText("Démarrer une prise")) == nil
        else { return false }
        studio.phase = .finalizing
        menuNeedsUpdate(menu)
        guard applicationShouldTerminate(NSApp) == .terminateCancel,
            menu.item(withTitle: localizedText("Quitter Foxpin"))?.isEnabled == false
        else { return false }
        studio.phase = .recoverableFailure
        studio.backup = .unsaved(Snapshot(Session(engine: .local)), [], replacing: false)
        var destination: Screen?
        studio.openScreen = { destination = $0 }
        guard applicationShouldTerminate(NSApp) == .terminateCancel, destination == .history, studio.backup != nil
        else { return false }
        studio.backup = nil
        guard applicationShouldTerminate(NSApp) == .terminateNow else { return false }
        let bundle = Bundle.main.bundleURL
        let drag = PermissionDragIcon(bundleURL: bundle)
        guard let item = drag.makeDraggingItem(), let file = item.item as? NSURL,
            file.isFileURL, file.path == bundle.resolvingSymlinksInPath().standardizedFileURL.path
        else { return false }
        print("Guide des accès · URL du bundle courant vérifiée")
        print("Foxpin · icône, symbole et menu 18 pt · repos et prise vérifiés")
        return true
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(
            _ name: String, _ symbol: String, _ action: Selector?, _ shortcut: ShortcutAction? = nil,
            command: String = "", enabled: Bool = true
        ) -> NSMenuItem {
            let binding = shortcut.map { studio.preferences.shortcut($0) }
            let row = NSMenuItem(title: name, action: action, keyEquivalent: binding?.keyEquivalent ?? command)
            row.isEnabled = enabled && action != nil && !studio.installing
            row.target = self
            if let binding { row.keyEquivalentModifierMask = binding.flags }
            if !symbol.isEmpty { row.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            menu.addItem(row)
            return row
        }
        if studio.phase.live {
            _ = add(
                studio.hud.pointing
                    ? localizedText("Pointage actif") + " · " + markerCountText(studio.hud.count)
                    : localizedText("Pointage suspendu · clics transmis"), "", nil)
            _ = add(localizedText("Terminer et copier"), "stop.fill", #selector(stopTake), .record)
            _ = add(
                localizedText("Délimiter une zone"), "viewfinder", #selector(region), .region,
                enabled: studio.hud.pointing)
            _ = add(
                localizedText("Annuler le dernier repère"), "arrow.uturn.backward", #selector(undo),
                .undo, enabled: studio.hud.count > 0)
        } else if studio.phase.busy {
            _ = add(studio.hud.title, "clock", nil)
            if studio.phase == .preparing {
                _ = add(localizedText("Terminer et copier"), "stop.fill", #selector(stopTake), .escape)
            }
        } else {
            if studio.backup != nil || studio.failureID != nil {
                _ = add(localizedText("Revoir la dernière prise"), "exclamationmark.circle", #selector(history))
                menu.addItem(.separator())
            }
            _ = add(
                localizedText("Démarrer une prise"), "mic", #selector(startTake), .record, enabled: studio.backup == nil
            )
            _ = add(
                localizedText("Note sur un élément"), "cursorarrow.rays", #selector(note), enabled: studio.backup == nil
            )
            _ = add(localizedText("Annoter sans micro"), "scope", #selector(silent), enabled: studio.backup == nil)
            _ = add(
                localizedText("Délimiter une zone"), "viewfinder", #selector(region), .region,
                enabled: studio.backup == nil
            )
        }
        if let origin = studio.pendingOrigin {
            menu.addItem(.separator())
            _ = add(String(origin.prefix(70)), "globe", nil)
            _ = add(localizedText("Autoriser pour la prise"), "clock", #selector(allowOnce))
            _ = add(localizedText("Toujours autoriser cette origine"), "checkmark.circle", #selector(allowAlways))
        }
        menu.addItem(.separator())
        _ = add(localizedText("Accueil"), "house", #selector(home))
        _ = add(localizedText("Historique"), "clock.arrow.circlepath", #selector(history), .history)
        if !studio.phase.busy, let latest = studio.sessions.first, latest.status == .complete {
            _ = add(localizedText("Recopier la dernière prise"), "doc.on.doc", #selector(recopy))
        }
        let picture = add(localizedText("Captures locales"), "photo", nil)
        picture.isEnabled = !studio.phase.busy || studio.phase.live
        let imageMenu = NSMenu()
        imageMenu.autoenablesItems = false
        for (choice, title) in [
            (ImageMode.off, localizedText("Sans image")), (.crop, localizedText("Recadrage seul")),
            (.window, localizedText("Recadrage et fenêtre")),
        ] {
            let row = imageMenu.addItem(withTitle: title, action: #selector(images(_:)), keyEquivalent: "")
            row.target = self
            row.representedObject = choice.rawValue
            row.isEnabled = !studio.phase.live || choice == .off
            row.state = studio.preferences.imageMode == choice ? .on : .off
        }
        picture.submenu = imageMenu
        _ = add(localizedText("Réglages…"), "gearshape", #selector(settings), command: ",")
        if studio.updatesAvailable {
            _ = add(
                localizedText("Rechercher des mises à jour…"), "arrow.triangle.2.circlepath",
                #selector(checkForUpdates), enabled: studio.canCheckForUpdates)
        }
        menu.addItem(.separator())
        _ = add(
            localizedText("Quitter Foxpin"), "", #selector(quit), command: "q", enabled: studio.phase != .finalizing)
    }
    @objc func startTake() { studio.start(.voice) }
    @objc func stopTake() { studio.stop() }
    @objc func note() { studio.start(.target) }
    @objc func silent() { studio.start(.silent) }
    @objc func region() { studio.key(.region, true) }
    @objc func undo() { studio.undo() }
    @objc func allowOnce() { if let origin = studio.pendingOrigin { studio.authorize(origin, always: false) } }
    @objc func allowAlways() { if let origin = studio.pendingOrigin { studio.authorize(origin, always: true) } }
    @objc func history() { studio.openScreen?(.history) }
    @objc func recopy() { if let id = studio.sessions.first?.id { studio.recopy(id) } }
    @objc func home() { studio.openScreen?(.setup) }
    @objc func settings() { studio.openScreen?(.permissions) }
    @objc func images(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let mode = ImageMode(rawValue: raw) else { return }
        if studio.phase.live {
            guard mode == .off else { return }
            studio.activePolicy.images = .off
            if studio.hud.pointing { studio.hud.caption = localizedText("Captures désactivées pour la suite") }
        }
        studio.preferences.imageMode = mode
    }
    @objc func quit() { NSApplication.shared.terminate(nil) }
}
