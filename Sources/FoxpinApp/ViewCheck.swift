#if DEBUG
    import AppKit
    import SwiftUI
    import Sparkle
    import FoxpinAudio
    import FoxpinCore
    import FoxpinMac

    /// Offline visual regression fixture. Render only a synthetic home in a non-key, off-screen window.
    @MainActor enum ViewCheck {
        static func run(_ studio: Studio, folder: URL) async {
            guard ProcessInfo.processInfo.environment["FOXPIN_HOME"] != nil,
                folder.path.hasPrefix(FileManager.default.currentDirectoryPath + "/build/")
            else { exit(2) }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try await AppleEventCheck.run()
                studio.sessions = try studio.archive.recent()
                studio.selected = "70c45c31-3ecd-49e1-9af0-b44e139783f8"
                if let id = studio.selected { studio.preview = try studio.archive.reader(id).prompt() }
                let export = studio.preview
                try await checkEscape()
                try await prepareAccessibility()
                try await checkChromePrompt(folder: folder)
                try await checkUpdates(studio)
                try await checkHistoryRetention(folder: folder)
                try await checkMicrophones(folder: folder)
                try await checkLanguages(folder: folder)
                try await checkSiteIcons(folder: folder)
                try await checkSiteOffers(folder: folder)
                try await checkShortcuts(folder: folder)
                guard studio.needsInstallation else { throw ArchiveError.invalid }
                studio.preferences.chrome = true
                studio.diagnose(consent: true)
                guard studio.locationChoice == .automation, !studio.diagnosing else { throw ArchiveError.invalid }
                studio.locationChoice = nil
                studio.preferences.chrome = false
                studio.fixedPreviewPermissions = true
                studio.access = false
                studio.screenAccess = false
                studio.micAccess = .notDetermined
                let win = WorkspaceWindow.make(studio: studio, origin: NSPoint(x: -30000, y: -30000))
                guard let host = win.contentView, win.titlebarSeparatorStyle == .none else {
                    throw ArchiveError.invalid
                }
                win.appearance = NSAppearance(named: .aqua)
                for tab in Screen.allCases {
                    // Still images should always show the highlight at its destination.
                    withTransaction(\.disablesAnimations, true) { studio.screen = tab }
                    if tab == .chrome { studio.preferences.chrome = true }
                    try await render(host, to: folder.appendingPathComponent("\(tab.icon).png"))
                }
                studio.screen = .chrome
                studio.report = ChromeReport(reason: .noWindow)
                studio.report.automation = .authorized
                try await render(host, to: folder.appendingPathComponent("chrome-window.png"))
                studio.preferences.allSites = false
                studio.report.automation = .authorized
                studio.devTools = .connected
                studio.report.reason = .originDenied
                studio.report.origin = "https://example.org"
                studio.report.allowed = false
                try await render(host, to: folder.appendingPathComponent("chrome-origin.png"))
                studio.preferences.allSites = true
                studio.report.automation = .authorized
                studio.report.origin = "https://example.org"
                studio.report.allowed = true
                studio.devTools = .connected
                studio.report.dom = true
                studio.report.vue = .unseen
                try await render(host, to: folder.appendingPathComponent("chrome-ready.png"))
                studio.report.sourceAnnotation = .template
                try await render(host, to: folder.appendingPathComponent("chrome-annotation.png"))
                studio.report.sourceAnnotation = nil
                studio.report.react = .center
                try await render(host, to: folder.appendingPathComponent("chrome-react.png"))
                studio.report.vue = .nearby
                try await render(host, to: folder.appendingPathComponent("chrome-mixed.png"))
                studio.report.vue = .nearbyDevtools
                studio.report.nuxt = .nearbyTemplate
                studio.report.react = .devtools
                try await render(host, to: folder.appendingPathComponent("chrome-nuxt.png"))
                studio.report.vue = .template
                studio.report.nuxt = .inspector
                studio.report.react = nil
                try await render(host, to: folder.appendingPathComponent("chrome-inspector.png"))
                studio.report.nuxt = nil
                studio.report.vue = .devtools
                try await render(host, to: folder.appendingPathComponent("chrome-devtools.png"))
                studio.report.vue = .styles
                studio.report.vueStyle = .ancestor
                try await render(host, to: folder.appendingPathComponent("chrome-vue.png"))
                studio.report.vueStyle = nil
                studio.report.vue = .runtime
                try await render(host, to: folder.appendingPathComponent("chrome-runtime.png"))
                studio.report = ChromeReport()
                studio.devTools = .settings
                studio.diagnosing = true
                try await render(host, to: folder.appendingPathComponent("chrome-debugging.png"))
                studio.devTools = .approval
                try await render(host, to: folder.appendingPathComponent("chrome-approval.png"))
                studio.diagnosing = false
                studio.devTools = .offline
                studio.report = ChromeReport(reason: .devToolsDisconnected)
                studio.report.automation = .authorized
                try await render(host, to: folder.appendingPathComponent("chrome-disconnected.png"))
                studio.report = ChromeReport()
                studio.screen = .voice
                studio.preferences.engine = .openAI
                try await checkOpenAI(studio, host: host, folder: folder)
                studio.preferences.engine = .local
                studio.modelActivity = .transfer(0)
                try await render(host, to: folder.appendingPathComponent("model-connecting.png"))
                studio.modelActivity = .transfer(0.37)
                try await render(host, to: folder.appendingPathComponent("model-downloading.png"))
                studio.modelActivity = .preparing
                try await render(host, to: folder.appendingPathComponent("preparing.png"))
                studio.modelActivity = .idle
                studio.modelState = .partial
                try await render(host, to: folder.appendingPathComponent("model-resume.png"))
                studio.modelState = .installed
                try await render(host, to: folder.appendingPathComponent("model-installed.png"))
                studio.modelState = .missing
                studio.preferences.engine = .openAI
                studio.screen = .agents
                try await Task.sleep(for: .milliseconds(90))
                studio.screen = .setup
                studio.preferences.chrome = false
                win.alphaValue = 0
                win.ignoresMouseEvents = true
                win.order(.below, relativeTo: 0)
                try await exercise(studio, host: host)
                win.orderOut(nil)
                win.alphaValue = 1
                try await render(host, to: folder.appendingPathComponent("onboarding.png"))
                // Show the stable installed path, never the developer's checkout.
                let installed = AppInstallation(source: studio.installation.destination)
                var guideSettings = Preferences()
                guideSettings.hasSeenGuide = true
                let guide = Studio(settings: guideSettings, installation: installed)
                guide.fixedPreviewPermissions = true
                guide.useCurrentCopy = true
                guide.access = false
                guide.screenAccess = false
                guide.micAccess = .notDetermined
                guide.askedFor.insert(.accessibility)
                guide.waitingFor = .accessibility
                let help = WorkspaceWindow.make(studio: guide, origin: NSPoint(x: -30000, y: -30000))
                help.appearance = NSAppearance(named: .aqua)
                guard let content = help.contentView, installed.displayPath == "~/Applications/Foxpin.app",
                    guide.step(for: .accessibility) == .settings
                else { throw ArchiveError.invalid }
                func checkHelp(_ item: SystemAccess, prefix: String) async throws {
                    try await render(content, to: folder.appendingPathComponent("\(prefix)-help.png"))
                    guard Permissions.accessibility else { return }
                    let finder = "Afficher Foxpin dans le Finder"
                    let restart = "Fermer et rouvrir Foxpin"
                    let restartHelp = "macOS demande de rouvrir Foxpin"
                    let stuck = "Déjà activé mais ça ne marche pas ?"
                    let labels = buttons(content)
                    guard labels[finder] == nil, labels[restart] == nil, labels["Relancer Foxpin"] == nil,
                        labels[stuck] != nil, (labels[restartHelp] != nil) == (item == .capture),
                        labels[item == .capture ? "Plus tard" : "Continuer sans le pointage"] != nil,
                        labels["Ajouter Foxpin avec le bouton +"]?.accessibilityPerformPress?() == true
                    else {
                        print("Aide initiale", prefix, labels.keys)
                        throw ArchiveError.invalid
                    }
                    try await render(content, to: folder.appendingPathComponent("\(prefix)-missing.png"))
                    let manual = buttons(content)
                    guard manual[finder] != nil, manual[restart] == nil,
                        manual[stuck]?.accessibilityPerformPress?() == true
                    else { throw ArchiveError.invalid }
                    try await render(content, to: folder.appendingPathComponent("\(prefix)-recovery.png"))
                    let recovery = buttons(content)
                    guard recovery[finder] == nil, recovery[restart] == nil, recovery["Relancer Foxpin"] == nil
                    else { throw ArchiveError.invalid }
                    if item == .capture {
                        guard recovery[restartHelp]?.accessibilityPerformPress?() == true
                        else { throw ArchiveError.invalid }
                        try await render(content, to: folder.appendingPathComponent("capture-restart.png"))
                        let reopened = buttons(content)
                        guard reopened[restart] != nil, reopened[finder] == nil else { throw ArchiveError.invalid }
                    }
                    guard guide.waitingFor == item, !guide.installing
                    else { throw ArchiveError.invalid }
                }
                try await checkHelp(.accessibility, prefix: "access")
                guide.finishAccessStep()
                // macOS reopened Foxpin after the user granted the mic without enabling pointing.
                guide.preferences.resumeAccess = SystemAccess.microphone.rawValue
                guide.micAccess = .authorized
                var resumedScreen: Screen?
                guide.openScreen = { resumedScreen = $0 }
                guide.openGuide()
                guard resumedScreen == .setup, !guide.access, guide.voiceOnlySetup,
                    guide.waitingFor == nil, guide.preferences.resumeAccess == nil
                else { throw ArchiveError.invalid }
                // Simulate both outcomes of macOS reopening the app after screen capture setup.
                guide.access = true
                guide.preferences.resumeAccess = SystemAccess.capture.rawValue
                resumedScreen = nil
                guide.openGuide()
                guard resumedScreen == .permissions, guide.waitingFor == .capture,
                    guide.preferences.resumeAccess == SystemAccess.capture.rawValue,
                    guide.step(for: .capture) == .settings, !guide.voiceOnlySetup
                else { throw ArchiveError.invalid }
                guide.screen = .permissions
                help.setContentSize(NSSize(width: 980, height: 900))
                try await checkHelp(.capture, prefix: "capture")
                guide.screenAccess = true
                resumedScreen = nil
                guide.openGuide()
                guard resumedScreen == .permissions, guide.step(for: .capture) == .granted,
                    guide.waitingFor == nil, guide.preferences.resumeAccess == nil
                else { throw ArchiveError.invalid }
                try await render(content, to: folder.appendingPathComponent("capture-granted.png"))
                if Permissions.accessibility {
                    let granted = buttons(content)
                    guard granted["Plus tard"] == nil, granted["Fermer et rouvrir Foxpin"] == nil,
                        granted["Ajouter Foxpin avec le bouton +"] == nil
                    else { throw ArchiveError.invalid }
                }
                help.close()
                studio.access = true
                studio.waitingFor = nil
                studio.micAccess = .notDetermined
                try await checkContextGuide(studio, host: host, folder: folder)
                try await render(host, to: folder.appendingPathComponent("microphone-setup.png"))
                studio.micAccess = .denied
                try await render(host, to: folder.appendingPathComponent("silent.png"))
                if Permissions.accessibility {
                    let actions = buttons(host)
                    guard actions["Ouvrir les réglages du micro"] != nil, actions["Annoter sans micro"] != nil
                    else { throw ArchiveError.invalid }
                }
                studio.micAccess = .authorized
                studio.preferences.engine = Preferences().engine
                try await render(host, to: folder.appendingPathComponent("engine-local.png"))
                guard studio.preferences.engine == .local, !studio.voiceReady, studio.modelActivity == .idle,
                    !Permissions.accessibility || buttons(host)["Télécharger"] != nil
                else { throw ArchiveError.invalid }
                studio.modelState = .installed
                guard studio.voiceReady else { throw ArchiveError.invalid }
                studio.preferences.dictationLanguage = .ja
                try await render(host, to: folder.appendingPathComponent("engine-unsupported.png"))
                guard !studio.voiceReady, studio.preferences.engine == .local else { throw ArchiveError.invalid }
                if Permissions.accessibility {
                    let options = buttons(host)
                    guard options["Parakeet · Recommandé"] == nil, options["Parakeet sur ce Mac"] != nil,
                        options["Langues"] != nil, options["OpenAI"] != nil
                    else { throw ArchiveError.invalid }
                }
                studio.modelState = .missing
                studio.preferences.dictationLanguage = .technical
                studio.preferences.engine = .openAI
                try await render(host, to: folder.appendingPathComponent("engine-setup.png"))
                studio.hasKey = true
                try await render(host, to: folder.appendingPathComponent("ready.png"))
                win.appearance = NSAppearance(named: .darkAqua)
                win.setContentSize(NSSize(width: 900, height: 610))
                try await render(host, to: folder.appendingPathComponent("ready-dark.png"))
                studio.useCurrentCopy = false
                try await render(host, to: folder.appendingPathComponent("welcome-dark.png"))
                studio.useCurrentCopy = true
                studio.access = false
                studio.micAccess = .restricted
                studio.hasKey = false
                studio.screenAccess = true
                studio.screen = .permissions
                try await render(host, to: folder.appendingPathComponent("access-dark.png"))
                studio.screen = .history
                win.setContentSize(NSSize(width: 980, height: 710))
                try await render(host, to: folder.appendingPathComponent("dark.png"))
                if let original = studio.sessions.first(where: { $0.id == studio.selected }),
                    original.speech.count >= 2,
                    let uuid = UUID.canonical(original.id)
                {
                    var interrupted = Session(id: uuid, engine: .openAI, now: original.createdAt)
                    interrupted.durationMs = original.durationMs
                    interrupted.markers = original.markers
                    interrupted.speech = original.speech
                    interrupted.speech[1].failure = .network
                    interrupted.speech[1].text = ""
                    interrupted.speech[1].words = nil
                    interrupted.finish(interrupted.speech)
                    interrupted.audio = "audio.m4a"
                    studio.sessions = [interrupted]
                    studio.preview = Composer.render(interrupted)
                    win.setContentSize(NSSize(width: 900, height: 610))
                    try await render(host, to: folder.appendingPathComponent("partial.png"))
                    interrupted.speech[1].failure = .openAICredits
                    studio.sessions = [interrupted]
                    studio.preview = Composer.render(interrupted)
                    try await render(host, to: folder.appendingPathComponent("openai-history.png"))
                }
                let brand = NSHostingView(
                    rootView:
                        HStack(spacing: 0) {
                            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 128, height: 128)
                                .padding(8).background(Color.paper)
                            ForEach([false, true], id: \.self) { dark in
                                Image(nsImage: Brand.menu).renderingMode(.template)
                                    .foregroundStyle(dark ? .white : .black)
                                    .frame(width: 84, height: 144)
                                    .background(dark ? Color.ink : Color.white)
                            }
                        })
                win.contentView = brand
                win.setContentSize(NSSize(width: 312, height: 144))
                try await render(brand, to: folder.appendingPathComponent("menu.png"))
                let hud = studio.hud
                hud.reset(voice: true)
                hud.count = 4
                hud.state = .live
                hud.elapsed = 14
                hud.pointing = true
                hud.caption = "#4 · Publier · Vue"
                hud.levels = [0.1, 0.2, 0.65, 0.8, 0.3, 0.4, 0.2, 0.6, 0.8, 0.5, 0.1, 0.2]
                let pill = NSHostingView(rootView: Pill(hud: hud, stop: {}, undo: {}, action: { _ in }))
                win.contentView = pill
                win.setContentSize(NSSize(width: 452, height: 86))
                try await render(pill, to: folder.appendingPathComponent("pill.png"))
                hud.pointing = false
                hud.caption = studio.readyHint
                try await render(pill, to: folder.appendingPathComponent("warning.png"))
                hud.state = .working
                hud.title = "Transcription en cours"
                hud.caption = "4 repères · vous pouvez continuer à travailler"
                try await render(pill, to: folder.appendingPathComponent("processing.png"))
                try await checkPermissionGuide(folder: folder)
                let name = "net.nahum.foxpin.tests." + UUID().key
                let board = NSPasteboard(name: NSPasteboard.Name(name))
                guard Clipboard.write(export, to: board) else { throw ArchiveError.invalid }
                try Data(name.utf8).write(to: Product.home.appendingPathComponent("pasteboard-name"))
                print("Rendus terminés")
                exit(0)
            } catch {
                print(error)
                exit(1)
            }
        }
        static func renderSettings<Content: View>(
            _ content: Content, to file: URL, check: ((NSView) throws -> Void)? = nil
        ) async throws -> CGFloat {
            let view = NSHostingView(
                rootView:
                    content.padding(20).frame(width: 710).fixedSize().background(Color.surface).tint(Color.rust)
                    .environment(\.locale, AppLanguage.current.locale))
            let size = view.fittingSize
            let window = NSWindow(
                contentRect: NSRect(origin: NSPoint(x: -30000, y: -30000), size: size),
                styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = view
            window.setContentSize(size)
            try await render(view, to: file)
            try check?(view)
            return size.height
        }

        /// Both paths use a synthetic secret and an offline transport, never the Keychain.
        private static func checkOpenAI(_ studio: Studio, host: NSView, folder: URL) async throws {
            let original = studio.openAIProbe
            defer {
                studio.openAIProbe = original
                studio.clearConnectionTest()
                studio.hasKey = false
            }
            guard !studio.hasKey, !studio.canTestConnection(draft: ""),
                !studio.canTestConnection(draft: "  "), studio.canTestConnection(draft: "fixture")
            else { throw ArchiveError.invalid }
            studio.openAIProbe = { draft in
                guard draft == "fixture" else { throw Reason.missingKey }
                try await OpenAIEngine(
                    key: "fixture", transport: { _ in HTTPReply(200, Data(#"{"text":""}"#.utf8)) }
                ).testConnection()
            }
            let task = studio.testConnection(draft: "  fixture ")
            guard studio.connectionTest == .testing, !studio.canRestart,
                studio.testConnection(draft: "duplicate") == nil
            else { throw ArchiveError.invalid }
            await task?.value
            guard studio.connectionTest == .success, !studio.hasKey, studio.canRestart else {
                throw ArchiveError.invalid
            }
            studio.clearConnectionTest()
            studio.hasKey = true
            studio.openAIProbe = { draft in
                guard draft == nil else { throw Reason.rejectedKey }
                try await OpenAIEngine(
                    key: "fixture",
                    transport: { _ in HTTPReply(429, Data(#"{"error":{"code":"insufficient_quota"}}"#.utf8)) }
                ).testConnection()
            }
            await studio.testConnection(draft: "")?.value
            guard studio.connectionTest == .failure(.openAIQuota), studio.hasKey else { throw ArchiveError.invalid }
            try await render(host, to: folder.appendingPathComponent("openai-quota.png"))
            // A late result from a replaced key must not overwrite the next test.
            studio.openAIProbe = { _ in
                try? await Task.sleep(for: .seconds(10))
                throw Reason.rejectedKey
            }
            let stale = studio.testConnection(draft: "old")
            await Task.yield()
            studio.clearConnectionTest()
            studio.openAIProbe = { draft in if draft != nil { throw Reason.rejectedKey } }
            await studio.testConnection(draft: "")?.value
            await stale?.value
            guard studio.connectionTest == .success else { throw ArchiveError.invalid }
            try await render(host, to: folder.appendingPathComponent("openai-success.png"))
            studio.preferences.engine = .local
            guard studio.connectionTest == .idle, !studio.canTestConnection(draft: "") else {
                throw ArchiveError.invalid
            }
            studio.preferences.engine = .openAI
            studio.phase = .recording
            guard !studio.canTestConnection(draft: "fixture") else { throw ArchiveError.invalid }
            studio.phase = .idle
            print("OpenAI · clé saisie ou enregistrée, test unique, quota, succès et annulation hors ligne")
        }

        /// The unstarted controller reads Info.plist without scheduling network activity.
        private static func checkUpdates(_ studio: Studio) async throws {
            guard let service = studio.updates else { throw ArchiveError.invalid }
            let updater = service.controller.updater
            guard updater.updateCheckInterval == 86400, !updater.allowsAutomaticUpdates,
                !updater.automaticallyDownloadsUpdates,
                updater.feedURL?.absoluteString
                    == "https://github.com/JhumanJ/foxpin/releases/latest/download/appcast.xml",
                service.responds(to: #selector(SPUUpdaterDelegate.updater(_:mayPerform:))),
                service.responds(to: #selector(SPUUpdaterDelegate.updater(_:shouldProceedWithUpdate:updateCheck:))),
                service.responds(
                    to: #selector(SPUUpdaterDelegate.updater(_:shouldPostponeRelaunchForUpdate:untilInvokingBlock:)))
            else { throw ArchiveError.invalid }
            try service.updater(updater, mayPerform: .updates)
            for phase in [Phase.preparing, .recording, .finalizing] {
                studio.phase = phase
                guard !studio.canCheckForUpdates else { throw ArchiveError.invalid }
                do {
                    try service.updater(updater, mayPerform: .updatesInBackground)
                    throw ArchiveError.invalid
                } catch CocoaError.userCancelled {}
            }
            var resumed = 0
            guard service.postponeIfBusy({ resumed += 1 }) else { throw ArchiveError.invalid }
            studio.phase = .recoverableFailure
            studio.backup = .empty
            try await Task.sleep(for: .milliseconds(50))
            guard resumed == 0 else { throw ArchiveError.invalid }
            studio.modelActivity = .transfer(0.5)
            studio.backup = nil
            try await Task.sleep(for: .milliseconds(50))
            guard resumed == 0 else { throw ArchiveError.invalid }
            studio.modelActivity = .idle
            studio.phase = .idle
            try await Task.sleep(for: .milliseconds(50))
            guard resumed == 1, !service.postponeIfBusy({ resumed += 1 }) else { throw ArchiveError.invalid }
            service.updaterWillRelaunchApplication(updater)
            studio.start(.silent)
            guard studio.installing, studio.phase == .idle else { throw ArchiveError.invalid }
            service.updater(updater, didFinishUpdateCycleFor: .updates, error: CocoaError(.userCancelled))
            guard !studio.installing, studio.canRestart else { throw ArchiveError.invalid }
            print("Sparkle · contrôles, report de relance et protection des prises vérifiés hors ligne")
        }

        static func checkHistoryRetention(folder: URL) async throws {
            let root = Product.home.appendingPathComponent("retention-\(UUID().key)")
            let studio = Studio(root: root)
            defer {
                studio.expiryTask?.cancel()
                studio.close()
                try? FileManager.default.removeItem(at: root)
            }
            guard studio.preferences.retention == 1, studio.preferences.keepAudio else { throw ArchiveError.invalid }
            func height(enabled: Bool) async throws -> CGFloat {
                studio.preferences.keepAudio = enabled
                let view = VStack(alignment: .leading, spacing: 15) { HistoryRetentionView(studio: studio) }
                return try await renderSettings(
                    view, to: folder.appendingPathComponent(enabled ? "audio-on.png" : "audio-off.png"))
            }
            let withoutAudio = try await height(enabled: false)
            let withAudio = try await height(enabled: true)
            guard withoutAudio > 0, withAudio == withoutAudio else { throw ArchiveError.invalid }

            // A plain refresh should schedule cleanup even with no audio deadlines.
            var old = Session(engine: .none, now: Date().addingTimeInterval(-86_401))
            old.markers = [Marker(number: 1, offsetMs: 0, point: Point(15, 20))]
            old.finish([])
            let crop = try ArchiveReader(id: "70c45c31-3ecd-49e1-9af0-b44e139783f8").cropData(2)
            try studio.archive.save(Snapshot(old, images: [1: ImagePair(crop: crop)]))
            var fresh = Session(engine: .local)
            fresh.durationMs = 100
            fresh.finish([SpeechSpan(0, 100, text: "À conserver.")])
            try studio.archive.save(Snapshot(fresh), audio: Data([1]))
            studio.refreshHistory()
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while studio.sessions.map(\.id) != [fresh.id] && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            guard studio.sessions.map(\.id) == [fresh.id],
                !FileManager.default.fileExists(atPath: root.appendingPathComponent("sessions/\(old.id)").path),
                try studio.archive.reader(fresh.id).audioData() == Data([1])
            else { throw ArchiveError.invalid }
            print("Historique · délai unique de 24 h, nettoyage automatique sans audio et prise récente préservée")
        }

        /// Exercise automatic icon requests with a synthetic cache and a local fetch stub only.
        private static func checkSiteIcons(folder: URL) async throws {
            let root = Product.home.appendingPathComponent("site-check-\(UUID().uuidString)", isDirectory: true)
            try ArchiveStore.ensurePrivate(root)
            defer { try? FileManager.default.removeItem(at: root) }
            let origin = "https://foxpin.example"
            let missing = "https://studio.example:8452"
            let unavailable = "https://no-icon.example"
            let excluded = "https://app.private.example"
            let temporary = "https://docs.example"
            let added = "https://tools.example"
            let late = "https://slow.example"
            var settings = Preferences()
            settings.chrome = true
            settings.origins = [origin, missing, unavailable, excluded]
            settings.excludedDomains = "private.example"
            try settings.save(root: root)
            guard let icon = SiteIcon(origin: origin, root: root),
                let transient = SiteIcon(origin: temporary, root: root),
                let delayed = SiteIcon(origin: late, root: root),
                let rep = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: 52, pixelsHigh: 52,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                    bytesPerRow: 0, bitsPerPixel: 0), let graphics = NSGraphicsContext(bitmapImageRep: rep)
            else { throw ArchiveError.invalid }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics
            NSApp.applicationIconImage.draw(in: CGRect(x: 0, y: 0, width: 52, height: 52))
            NSGraphicsContext.restoreGraphicsState()
            guard let data = rep.representation(using: .png, properties: [:]) else { throw ArchiveError.invalid }
            try icon.save(data)
            var requests: [String] = []
            weak var model: Studio?
            let icons = SiteIcons { site in
                let source = Privacy.origin(site.address) ?? site.address
                requests.append(source)
                if source == unavailable { throw ArchiveError.unavailable }
                // A server can still send a valid response after cancellation.
                if source == late, let model { model.siteIcons.revoke(late, studio: model) }
                return data
            }
            let reopened = Studio(root: root, siteIcons: icons)
            model = reopened
            defer { icons.stop() }
            func waitForIcons() async throws {
                let deadline = ContinuousClock.now + .seconds(3)
                while !icons.isIdle {
                    guard ContinuousClock.now < deadline else { throw ArchiveError.unavailable }
                    try await Task.sleep(for: .milliseconds(5))
                }
            }
            reopened.pendingOrigin = "https://not-yet-authorized.example"
            icons.start(studio: reopened)
            icons.start(studio: reopened)
            try await waitForIcons()
            guard requests.sorted() == [missing, unavailable].sorted(),
                Set(icons.images.keys) == [origin, missing],
                SiteIcon(origin: missing, root: root)?.cached() == data
            else { throw ArchiveError.invalid }

            // A broad grant permits explicit markers, without visiting their sites for icons.
            guard reopened.preferences.allSites else { throw ArchiveError.invalid }
            reopened.authorize(added, always: true)
            icons.synchronize(studio: reopened)
            try await waitForIcons()
            guard requests.sorted() == [missing, unavailable].sorted(),
                reopened.preferences.origins == settings.origins,
                reopened.preferences.policy(once: []).permits(added)
            else { throw ArchiveError.invalid }
            reopened.preferences.allSites = false
            reopened.authorize(added, always: true)
            reopened.authorize(temporary, always: false)
            try await waitForIcons()
            guard requests.sorted() == [missing, unavailable, added, temporary].sorted(),
                Set(icons.images.keys) == [origin, missing, added, temporary],
                SiteIcon(origin: added, root: root)?.cached() == data, transient.cached() == nil
            else { throw ArchiveError.invalid }
            let page = VStack(alignment: .leading, spacing: 15) {
                SitePermissions(studio: reopened, icons: icons)
            }
            _ = try await renderSettings(page, to: folder.appendingPathComponent("site-icons.png")) { view in
                // The fallback is a monogram, with no load/retry action for the user.
                if Permissions.accessibility, buttons(view).keys.contains(where: { $0 != localizedText("Retirer") }) {
                    throw ArchiveError.invalid
                }
            }
            guard icons.images[temporary] != nil else { throw ArchiveError.invalid }
            reopened.shutdownInput()
            reopened.authorize(late, always: true)
            try await waitForIcons()
            icons.revoke(origin, studio: reopened)
            reopened.flush()
            try await waitForIcons()
            guard requests.sorted() == [missing, unavailable, added, temporary, late].sorted(),
                icon.cached() == nil, transient.cached() == nil, delayed.cached() == nil,
                Set(icons.images.keys) == [missing, added], reopened.once.isEmpty,
                try Preferences.load(root: root).origins == [missing, unavailable, excluded, added]
            else { throw ArchiveError.invalid }
            reopened.preferences.chrome = false
            reopened.authorize("https://disabled.example", always: false)
            try await waitForIcons()
            guard requests.count == 5, icons.images.isEmpty else { throw ArchiveError.invalid }
            reopened.preferences.excludedApps = "com.google.Chrome"
            reopened.preferences.chrome = true
            try await waitForIcons()
            guard requests.count == 5, icons.images.isEmpty else { throw ArchiveError.invalid }
            reopened.shutdownInput()
            reopened.preferences.excludedApps = ""
            try await waitForIcons()
            guard requests.count == 5, Set(icons.images.keys) == [missing, added] else { throw ArchiveError.invalid }
            print("Sites · cache, chargement automatique, repli, exclusions et retrait vérifiés hors ligne")
        }

        /// A live take with synthetic denials only. No menu tracking, Chrome, microphone or network.
        private static func checkSiteOffers(folder: URL) async throws {
            let root = Product.home.appendingPathComponent("site-offers-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let known = "https://studio.example:8452"
            let story = "https://studio.example:8454"
            let other = "https://another.example"
            var settings = Preferences()
            settings.chrome = true
            settings.allSites = false
            settings.origins = [known]
            settings.excludedDomains = "private.example"
            let studio = Studio(settings: settings, root: root)
            let timeline = Timeline(engine: .none)
            studio.timeline = timeline
            studio.phase = .recording
            studio.activePolicy = settings.policy(once: [])
            let hud = studio.hud
            hud.state = .live
            hud.pointing = true
            hud.elapsed = 360
            func denied(_ origin: String) throws -> Marker {
                guard let ticket = timeline.reserve(point: Point(100, 100), offset: 200),
                    var marker = timeline.marker(for: ticket)
                else { throw ArchiveError.invalid }
                marker.warnings = [.originDenied]
                guard timeline.publish(ticket, marker, finished: true) else { throw ArchiveError.invalid }
                studio.updateSiteOffer(origin, marker: marker)
                return marker
            }
            guard !studio.canOfferSite(known), !studio.canOfferSite("https://a.private.example"),
                !studio.canOfferSite(story + "/iframe.html?id=example--story"),
                !studio.canOfferSite("http://127.0.0.1:8454"), studio.canOfferSite(story)
            else { throw ArchiveError.invalid }
            let first = try denied(story)
            guard let stale = hud.siteOffer else { throw ArchiveError.invalid }
            _ = try denied(other)
            studio.updateSiteOffer(story, marker: first)
            stale.allowAlways()
            guard let next = hud.siteOffer, next.origin == other, studio.preferences.origins == [known]
            else { throw ArchiveError.invalid }
            next.deferSite()
            _ = try denied(other)
            guard hud.siteOffer == nil, !studio.activePolicy.permits(other) else { throw ArchiveError.invalid }
            for _ in 4...31 { _ = try denied(story) }
            guard let offer = hud.siteOffer else { throw ArchiveError.invalid }
            hud.count = timeline.session.markers.count
            hud.caption = studio.readyHint
            let pill = Pill(hud: hud, stop: {}, undo: {}, action: { _ in })
            _ = try await renderSettings(pill, to: folder.appendingPathComponent("pill-site.png"))
            let menu = NSMenu()
            offer.addChoices(to: menu)
            guard menu.items.count == 4, menu.items[0].title == story,
                let once = menu.items[1].action, NSApp.sendAction(once, to: menu.items[1].target, from: menu.items[1]),
                studio.once == [story], studio.preferences.origins == [known], studio.activePolicy.permits(story),
                studio.hud.siteOffer == nil, studio.phase.live, timeline.session.markers.count == 31,
                hud.caption == localizedText("Site autorisé. Pointez à nouveau la cible.")
            else { throw ArchiveError.invalid }
            studio.shutdownInput()
            studio.timeline = Timeline(engine: .none)
            studio.activePolicy = settings.policy(once: [])
            guard !studio.activePolicy.permits(story), studio.once.isEmpty, studio.canOfferSite(other)
            else { throw ArchiveError.invalid }
            studio.pendingOrigin = story
            offer.allowAlways()
            guard studio.preferences.origins == [known], let renewed = hud.siteOffer else { throw ArchiveError.invalid }
            renewed.allowAlways()
            studio.shutdownInput()
            studio.flush()
            guard try Preferences.load(root: root).origins == [known, story] else { throw ArchiveError.invalid }
            print("Accès pendant la prise · site exact, 31 repères, menu périmé, report, choix temporaire et durable")

            studio.phase = .idle
            studio.preferences.localSites = false
            studio.pendingOrigin = other
            studio.report = ChromeReport(reason: .originDenied)
            studio.preferences.allSites = true
            guard !studio.report.hasResult, studio.pendingOrigin == nil, !studio.canOfferSite(other),
                studio.preferences.origins == [known, story], !studio.preferences.localSites
            else { throw ArchiveError.invalid }
            let settingsPage = VStack(alignment: .leading, spacing: 15) { ChromeView(studio: studio) }
            _ = try await renderSettings(settingsPage, to: folder.appendingPathComponent("chrome-all-sites.png"))
            studio.siteIcons.revoke(story, studio: studio)
            guard studio.preferences.policy(once: []).permits(story), studio.preferences.origins == [known] else {
                throw ArchiveError.invalid
            }
            studio.preferences.allSites = false
            guard !studio.preferences.localSites, studio.canOfferSite(story), !studio.canOfferSite(known) else {
                throw ArchiveError.invalid
            }
            print("Tous les sites · diagnostic effacé, réglage local conservé, retrait d’une autorisation individuelle")
        }

        /// No live names, recording, permission request or change to the Mac input.
        private static func checkMicrophones(folder: URL) async throws {
            let root = Product.home.appendingPathComponent("inputs-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let studio = Studio(settings: Preferences(), root: root)
            studio.fixedPreviewPermissions = true
            let picker = MicrophonePicker(studio: studio)
            let devices = studio.previewMicrophones.devices
            guard picker.selection.wrappedValue == nil, picker.defaultLabel.contains("MacBook Pro"),
                picker.warning == nil
            else { throw ArchiveError.invalid }
            studio.previewMicrophones = MicrophoneInputs(devices: devices, defaultUID: "usb")
            guard picker.defaultLabel.contains("USB Microphone"), picker.selection.wrappedValue == nil else {
                throw ArchiveError.invalid
            }
            picker.selection.wrappedValue = "usb"
            studio.flush()
            let reopened = Studio(root: root)
            reopened.fixedPreviewPermissions = true
            reopened.micAccess = .authorized
            let restored = MicrophonePicker(studio: reopened)
            guard restored.selection.wrappedValue == "usb", restored.defaultLabel.contains("MacBook Pro") else {
                throw ArchiveError.invalid
            }
            reopened.phase = .recording
            restored.selection.wrappedValue = nil
            guard restored.selection.wrappedValue == "usb" else { throw ArchiveError.invalid }
            reopened.phase = .idle
            reopened.previewMicrophones = MicrophoneInputs(devices: [devices[0]], defaultUID: "builtin")
            guard restored.warning != nil, restored.selection.wrappedValue == "usb" else { throw ArchiveError.invalid }
            _ = try await renderSettings(
                Card { restored }, to: folder.appendingPathComponent("microphone-unavailable.png"))
            reopened.previewMicrophones = MicrophoneInputs(devices: devices, defaultUID: "builtin")
            guard restored.warning == nil, restored.selection.wrappedValue == "usb" else { throw ArchiveError.invalid }
            let secondUSB = MicrophoneInput(id: "usb2", name: devices[1].name)
            reopened.previewMicrophones = MicrophoneInputs(devices: devices + [secondUSB], defaultUID: secondUSB.id)
            guard restored.defaultLabel.contains("USB Microphone (2)"), restored.selection.wrappedValue == "usb" else {
                throw ArchiveError.invalid
            }
            restored.selection.wrappedValue = nil
            reopened.previewMicrophones = MicrophoneInputs(devices: [], defaultUID: nil)
            guard restored.selection.wrappedValue == nil, restored.warning != nil else { throw ArchiveError.invalid }
            print("Microphone · entrée du Mac, choix fixe, réouverture, verrouillage et débranchement vérifiés")
        }

        /// Reopen a new model from a dedicated synthetic home for each language.
        /// UI, speech and export choices must stay independent across launches.
        private static func checkLanguages(folder: URL) async throws {
            let previous = AppLanguage.current
            defer { AppLanguage.configure(previous) }
            let root = Product.home.appendingPathComponent("language-check-\(UUID().uuidString)", isDirectory: true)
            try ArchiveStore.ensurePrivate(root)
            defer { try? FileManager.default.removeItem(at: root) }
            let labels: [AppLanguage: (String, String)] = [
                .fr: ("Langues", "Confidentialité"), .en: ("Languages", "Privacy"),
                .es: ("Idiomas", "Privacidad"), .de: ("Sprachen", "Datenschutz"),
                .zh: ("语言", "隐私"), .ja: ("言語", "プライバシー"),
                .pt: ("Idiomas", "Privacidade"), .it: ("Lingue", "Privacy"),
                .ko: ("언어", "개인정보 보호"), .ru: ("Языки", "Приватность"),
            ]
            var renders = Set<String>()
            for language in AppLanguage.allCases {
                let settings = Studio(settings: Preferences(), root: root)
                settings.preferences.interfaceLanguage = language
                settings.preferences.dictationLanguage = language == .de ? .fr : .de
                settings.preferences.metadataLanguage = language == .en ? .ja : .en
                settings.preferences.retention = 3
                settings.flush()
                let saved = try Preferences.load(root: root)
                guard AppLanguage.current == language, saved == settings.preferences else { throw ArchiveError.invalid }
                AppLanguage.configure(language == .fr ? .en : .fr)
                let reopened = Studio(root: root)
                reopened.fixedPreviewPermissions = true
                guard reopened.settingsAvailable, reopened.preferences == saved, AppLanguage.current == language,
                    let expected = labels[language], localizedText("Langues") == expected.0,
                    Screen.privacy.title == expected.1
                else {
                    print(
                        "Réouverture ou libellés incorrects", language.rawValue, localizedText("Langues"),
                        Screen.privacy.title)
                    throw ArchiveError.invalid
                }
                reopened.updates = AppUpdates(studio: reopened)
                let page = VStack(alignment: .leading, spacing: 15) {
                    UpdateSettings(studio: reopened)
                    Card { MicrophonePicker(studio: reopened) }
                    LanguageSettings(studio: reopened)
                    Text(Screen.privacy.title).font(.title2.bold())
                    PrivacyView(studio: reopened)
                }
                let file = folder.appendingPathComponent("settings-\(language.rawValue).png")
                _ = try await renderSettings(page, to: file)
                let image = try Data(contentsOf: file)
                guard image.count > 5000, renders.insert(image.digest).inserted else { throw ArchiveError.invalid }
                guard reopened.preferences.engine == .local, reopened.modelActivity == .idle else {
                    throw ArchiveError.invalid
                }
                let voice = VStack(alignment: .leading, spacing: 15) {
                    VoiceEngineEditor(studio: reopened, guided: true)
                }
                _ = try await renderSettings(
                    voice, to: folder.appendingPathComponent("parakeet-\(language.rawValue).png"))
                reopened.preferences.engine = .openAI
                reopened.hasKey = true
                reopened.openAIProbe = { _ in throw Reason.openAISpendingLimit }
                await reopened.testConnection(draft: "")?.value
                guard reopened.connectionTest == .failure(.openAISpendingLimit) else { throw ArchiveError.invalid }
                _ = try await renderSettings(
                    voice, to: folder.appendingPathComponent("openai-\(language.rawValue).png"))
                _ = try await renderSettings(
                    DevToolsHint(state: .settings).frame(width: 610),
                    to: folder.appendingPathComponent("chrome-guide-\(language.rawValue).png"))
                reopened.preferences.chrome = true
                reopened.devTools = .connected
                reopened.report = styleDiagnostic
                _ = try await renderSettings(
                    VStack(spacing: 10) { ChromeView(studio: reopened, guided: true) }.frame(width: 610),
                    to: folder.appendingPathComponent("chrome-status-\(language.rawValue).png"))
            }
            print("Réglages · \(renders.count) interfaces, dictée et métadonnées indépendantes après réouverture")
        }
        /// Query this app to materialize the SwiftUI accessibility tree, then
        /// traverse the NSHostingView. SwiftUI nodes implement only a subset
        /// of the optional AppKit accessibility methods.
        static func buttons(_ node: AnyObject, depth: Int = 0) -> [String: AnyObject] {
            guard depth < 32 else { return [:] }
            var found: [String: AnyObject] = [:]
            let role = node.accessibilityRole?()
            let label = node.accessibilityLabel?() ?? node.accessibilityTitle?() ?? ""
            if role == .button || role == .checkBox, !label.isEmpty { found[label] = node }
            for child in node.accessibilityChildren?() ?? [] {
                found.merge(buttons(child as AnyObject, depth: depth + 1)) { current, _ in current }
            }
            return found
        }
        static func prepareAccessibility() async throws {
            guard Permissions.accessibility else { return }
            let status = await Task.detached {
                let app = AXUIElementCreateApplication(getpid())
                AXUIElementSetMessagingTimeout(app, 1)
                var windows: CFTypeRef?
                return AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windows).rawValue
            }.value
            guard status == 0 else { throw ArchiveError.unavailable }
        }
        static func exercise(_ studio: Studio, host: NSView) async throws {
            studio.preferences.beginGuide()
            if !Permissions.accessibility {
                print("Navigation AX non disponible. Rendus sans demandes de droits.")
                studio.useCurrentCopy = true
                return
            }
            func press(_ label: String) async throws {
                try await Task.sleep(for: .milliseconds(130))
                let controls = buttons(host)
                guard let target = controls[label], target.accessibilityPerformPress?() == true else {
                    print("Échec du bouton", label, controls.keys)
                    throw ArchiveError.invalid
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            try await press("Continuer sans installer")
            guard studio.useCurrentCopy else { throw ArchiveError.invalid }
            let labels = buttons(host).keys
            guard labels.contains("Autoriser le pointage"), !labels.contains("Autoriser le micro"),
                !labels.contains("Fermer et rouvrir Foxpin"), !labels.contains("Relancer Foxpin")
            else {
                print("Accès absents", labels)
                throw ArchiveError.invalid
            }
            try await press("Continuer sans le pointage")
            guard studio.contextStep == .capture, buttons(host)["Autoriser les captures"] != nil else {
                throw ArchiveError.invalid
            }
            try await press("Plus tard")
            guard studio.contextStep == .chrome, buttons(host)["Activer et tester Chrome"] != nil else {
                throw ArchiveError.invalid
            }
            try await press("Plus tard")
            guard studio.voiceOnlySetup, buttons(host)["Autoriser le micro"] != nil else { throw ArchiveError.invalid }
            try await press("Revenir au pointage")
            guard !studio.voiceOnlySetup else { throw ArchiveError.invalid }
            try await press("Historique")
            guard studio.screen == .history else { throw ArchiveError.invalid }
            try await press("Texte à coller")
            try await press("Repères")
            try await press("Réglages")
            guard studio.screen == .agents else { throw ArchiveError.invalid }
            try await press("Accès")
            guard studio.screen == .permissions, buttons(host)["Autoriser · Accessibilité"] != nil,
                buttons(host)["Autoriser · Microphone"] != nil,
                buttons(host)["Autoriser · Enregistrement de l’écran"] != nil
            else { throw ArchiveError.invalid }
            try await press("Voix")
            guard studio.screen == .voice else { throw ArchiveError.invalid }
            try await press("Parakeet · Recommandé")
            guard studio.preferences.engine == .local else { throw ArchiveError.invalid }
            guard VoiceEngineEditor.apiKeysURL.absoluteString == "https://platform.openai.com/api-keys" else {
                throw ArchiveError.invalid
            }
            // Exercise the real Cancel button with a suspended, offline transfer.
            for preparing in [false, true] {
                studio.downloadModel { progress in
                    if preparing { progress(.preparing) }
                    try await Task.sleep(for: .seconds(10))
                }
                guard !studio.canRestart, !studio.canManageModel, !studio.hasModel else { throw ArchiveError.invalid }
                try await press("Annuler")
                guard studio.modelActivity == .idle, studio.notice == localizedText("Téléchargement annulé."),
                    !studio.modelCheckFailed, studio.modelState == .missing
                else { throw ArchiveError.invalid }
            }
            studio.modelState = .partial
            try await Task.sleep(for: .milliseconds(130))
            guard buttons(host)["Reprendre"] != nil, buttons(host)["Supprimer le modèle"] != nil else {
                throw ArchiveError.invalid
            }
            studio.modelState = .installed
            studio.phase = .finalizing
            studio.removeModel()
            guard studio.modelActivity == .idle && studio.hasModel else { throw ArchiveError.invalid }
            studio.phase = .idle
            studio.modelState = .missing
            print("Parakeet · annulation au démarrage et en préparation, reprise, garde pendant transcription")
            try await press("OpenAI")
            guard studio.preferences.engine == .openAI else { throw ArchiveError.invalid }
            let originalProbe = studio.openAIProbe
            studio.openAIProbe = { _ in throw Reason.openAICredits }
            studio.hasKey = true
            try await press("Tester la connexion")
            guard studio.connectionTest == .failure(.openAICredits) else { throw ArchiveError.invalid }
            studio.openAIProbe = originalProbe
            studio.hasKey = false
            try await press("Pointage")
            guard studio.screen == .gestures, studio.connectionTest == .idle else { throw ArchiveError.invalid }
            let original = studio.preferences
            studio.pointer.fixturePID = getpid()
            defer { studio.pointer.fixturePID = nil }
            try await press("Contrôle")
            guard studio.preferences.pointingModifiers == [.control, .option] else { throw ArchiveError.invalid }
            try await press("Modifier le raccourci · Sélectionner une zone")
            guard studio.capturingShortcut == .region else { throw ArchiveError.invalid }
            try await press("Annuler")
            guard studio.capturingShortcut == nil else { throw ArchiveError.invalid }
            try await press("Rétablir les raccourcis par défaut")
            guard studio.preferences == original else { throw ArchiveError.invalid }
            try await press("Accueil")
            guard studio.screen == .setup, studio.askedFor.isEmpty else { throw ArchiveError.invalid }
            // Exercise the reverse route, including the direct jump back to the last settings pane.
            try await press("Réglages")
            guard studio.screen == .gestures else { throw ArchiveError.invalid }
            try await press("Historique")
            guard studio.screen == .history else { throw ArchiveError.invalid }
            try await press("Accueil")
            guard studio.screen == .setup else { throw ArchiveError.invalid }
            studio.preferences.hasSeenGuide = false
            studio.preferences.beginGuide()
            print("Navigation AppKit · essai, 3 accès, historique, réglages, choix du moteur et accueil vérifiés")
        }

        private static var styleDiagnostic: ChromeReport {
            var report = ChromeReport()
            report.automation = .authorized
            report.allowed = true
            report.dom = true
            report.vue = .styles
            report.vueStyle = .ancestor
            return report
        }

        static func checkContextGuide(_ studio: Studio, host: NSView, folder: URL) async throws {
            func checkCards(_ view: NSView, _ name: String, capture: Bool, chrome: Bool) async throws {
                try await render(view, to: folder.appendingPathComponent("\(name).png"))
                guard Permissions.accessibility else { return }
                let actions = buttons(view)
                guard actions["Réglages"] != nil,
                    (actions["Configurer les captures d’écran"] != nil) == capture,
                    (actions["Configurer Chrome"] != nil) == chrome
                else {
                    print("Raccourcis d’accueil", name, actions.keys)
                    throw ArchiveError.invalid
                }
            }

            func action(_ label: String) async throws {
                if Permissions.accessibility {
                    let controls = buttons(host)
                    guard controls[label]?.accessibilityPerformPress?() == true else {
                        print("Étape facultative", label, controls.keys)
                        throw ArchiveError.invalid
                    }
                    try await Task.sleep(for: .milliseconds(130))
                } else if let step = studio.preferences.contextStep {
                    studio.advanceContext(step)
                }
            }
            studio.screenAccess = false
            studio.preferences.chrome = false
            studio.preferences.hasSeenGuide = false
            studio.preferences.beginGuide()
            let original = studio.preferences
            try await render(host, to: folder.appendingPathComponent("setup-capture.png"))
            guard studio.preferences.contextStep == .capture, studio.waitingFor == nil else {
                throw ArchiveError.invalid
            }
            try await action("Plus tard")
            try await render(host, to: folder.appendingPathComponent("setup-chrome.png"))
            guard studio.preferences.contextStep == .chrome, !studio.screenAccess, !studio.preferences.chrome,
                studio.preferences.allSites, studio.askedFor.isEmpty, !studio.diagnosing
            else { throw ArchiveError.invalid }
            if Permissions.accessibility {
                // Changing the draft then skipping must never grant access.
                let all = localizedText("Autoriser tous les sites")
                let local = localizedText("Sites locaux")
                guard buttons(host)[local] == nil else { throw ArchiveError.invalid }
                try await action(all)
                try await render(host, to: folder.appendingPathComponent("setup-chrome-restricted.png"))
                guard buttons(host)[local] != nil, studio.preferences.allSites == original.allSites else {
                    throw ArchiveError.invalid
                }
            }
            try await action("Plus tard")
            guard studio.preferences.contextStep == nil, !studio.preferences.chrome, !studio.diagnosing,
                studio.preferences.origins == original.origins, studio.preferences.localSites == original.localSites,
                studio.preferences.allSites == original.allSites,
                !Permissions.accessibility || buttons(host)["Autoriser le micro"] != nil
            else { throw ArchiveError.invalid }

            // Return from macOS after a denied or approved screen request. Never open Settings or Chrome here.
            studio.preferences = original
            studio.preferences.resumeAccess = SystemAccess.capture.rawValue
            studio.preferences.resumeInGuide = true
            studio.openScreen = { [weak studio] in studio?.screen = $0 }
            studio.openGuide()
            guard studio.screen == .setup, studio.waitingFor == .capture, studio.preferences.contextStep == .capture
            else { throw ArchiveError.invalid }
            try await render(host, to: folder.appendingPathComponent("setup-capture-help.png"))
            studio.permissionGuide.present(.capture, in: studio)
            studio.permissionGuide.model?.action(.later)
            guard studio.waitingFor == nil, studio.preferences.contextStep == .chrome,
                studio.preferences.resumeInGuide == nil, !studio.screenAccess
            else { throw ArchiveError.invalid }
            studio.preferences.contextStep = .capture
            studio.preferences.resumeAccess = SystemAccess.capture.rawValue
            studio.preferences.resumeInGuide = true
            studio.screenAccess = true
            studio.openGuide()
            guard studio.screen == .setup, studio.preferences.contextStep == .chrome, studio.waitingFor == nil,
                studio.preferences.resumeAccess == nil, !studio.diagnosing
            else { throw ArchiveError.invalid }
            studio.preferences.chrome = true
            studio.preferences.allSites = false
            studio.devTools = .connected
            studio.report = ChromeReport(reason: .originDenied)
            studio.report.automation = .authorized
            studio.report.origin = "https://example.org"
            studio.report.allowed = false
            try await render(host, to: folder.appendingPathComponent("setup-chrome-site.png"))
            studio.devTools = .offline
            var disabled = ChromeReport(reason: .devToolsDisconnected)
            disabled.automation = .authorized
            studio.applyChromeReport(disabled)
            try await render(host, to: folder.appendingPathComponent("setup-chrome-disconnected.png"))
            try await action("Plus tard")
            guard studio.preferences.contextStep == nil, !studio.diagnosing, studio.preferences.chrome else {
                throw ArchiveError.invalid
            }
            let completed = studio.preferences
            guard !completed.chromeSetupComplete else { throw ArchiveError.invalid }
            try await checkCards(host, "setup-chrome-only", capture: false, chrome: true)
            studio.preferences.contextStep = .chrome
            studio.devTools = .connected
            studio.applyChromeReport(styleDiagnostic)
            guard studio.preferences.chromeSetupComplete else { throw ArchiveError.invalid }
            try await render(host, to: folder.appendingPathComponent("setup-chrome-styles.png"))
            if Permissions.accessibility {
                let actions = buttons(host)
                guard actions["Continuer"] != nil, actions["Vérifier à nouveau"] != nil else {
                    throw ArchiveError.invalid
                }
            }
            studio.report.vueStyle = nil
            studio.report.vue = .nearbyTemplate
            studio.report.nuxt = .nearbyTemplate
            try await render(host, to: folder.appendingPathComponent("setup-chrome-ready.png"))
            try await action("Continuer")
            guard studio.preferences.contextStep == nil, studio.preferences.chrome, !studio.diagnosing,
                studio.preferences.origins == original.origins
            else { throw ArchiveError.invalid }
            // A partial Vue result is enough. A new app instance has no in-memory report.
            studio.flush()
            let reopened = Studio(root: studio.archive.root)
            reopened.fixedPreviewPermissions = true
            reopened.useCurrentCopy = true
            reopened.access = true
            reopened.screenAccess = true
            reopened.micAccess = .authorized
            reopened.hasKey = true
            reopened.modelState = .installed
            reopened.openGuide()
            guard reopened.voiceReady, reopened.preferences.chromeSetupComplete,
                reopened.contextStep == nil, !reopened.report.hasResult, !reopened.diagnosing
            else { throw ArchiveError.invalid }
            let window = WorkspaceWindow.make(studio: reopened, origin: NSPoint(x: -30000, y: -30000))
            window.appearance = NSAppearance(named: .aqua)
            guard let home = window.contentView else { throw ArchiveError.invalid }
            try await checkCards(home, "setup-configured", capture: false, chrome: true)
            window.close()
            studio.screenAccess = false
            try await checkCards(host, "setup-capture-only", capture: true, chrome: false)

            // A skipped Chrome test and missing screen access leave both shortcuts available.
            studio.devTools = .offline
            studio.preferences = completed
            studio.report = ChromeReport()
            studio.openGuide()
            guard studio.contextStep == nil, !studio.diagnosing else { throw ArchiveError.invalid }
            try await checkCards(host, "setup-revisit", capture: true, chrome: true)
            if Permissions.accessibility {
                try await action("Configurer Chrome")
            } else {
                studio.revisitContext(.chrome)
            }
            guard studio.contextStep == .chrome, !studio.diagnosing, studio.preferences == completed else {
                throw ArchiveError.invalid
            }
            try await render(host, to: folder.appendingPathComponent("setup-chrome-existing.png"))
            if Permissions.accessibility { try await action("Plus tard") } else { studio.advanceContext(.chrome) }
            guard studio.contextStep == nil, studio.preferences == completed else { throw ArchiveError.invalid }
            if Permissions.accessibility {
                try await action("Configurer les captures d’écran")
            } else {
                studio.revisitContext(.capture)
            }
            studio.screenAccess = true
            try await render(host, to: folder.appendingPathComponent("setup-screen-existing.png"))
            guard studio.contextStep == .capture, studio.waitingFor == nil else { throw ArchiveError.invalid }
            if Permissions.accessibility { try await action("Continuer") } else { studio.advanceContext(.capture) }
            guard studio.contextStep == nil, studio.preferences == completed else { throw ArchiveError.invalid }
            studio.access = false
            studio.screenAccess = false
            studio.preferences.resumeAccess = SystemAccess.capture.rawValue
            studio.preferences.resumeInGuide = true
            studio.openGuide()
            guard studio.contextStep == .capture, studio.waitingFor == .capture else { throw ArchiveError.invalid }
            studio.screenAccess = true
            studio.openGuide()
            guard studio.contextStep == nil, studio.preferences == completed else { throw ArchiveError.invalid }
            // Skipping Accessibility on first run must still expose both optional steps.
            studio.voiceOnlySetup = true
            studio.preferences.hasSeenGuide = false
            studio.preferences.beginGuide()
            try await render(host, to: folder.appendingPathComponent("setup-screen-voice.png"))
            guard studio.contextStep == .capture else { throw ArchiveError.invalid }
            try await action("Continuer")
            guard studio.contextStep == .chrome, !studio.diagnosing else { throw ArchiveError.invalid }
            try await action("Plus tard")
            guard studio.contextStep == nil, studio.preferences == completed else { throw ArchiveError.invalid }
            studio.preferences.imageMode = .off
            studio.revisitContext(.capture)
            guard studio.contextStep == .capture, studio.preferences.imageMode == .off else {
                throw ArchiveError.invalid
            }
            studio.advanceContext(.capture)
            studio.devTools = .offline
            studio.preferences = completed
            studio.voiceOnlySetup = false
            studio.access = true
            studio.preferences.chrome = false
            studio.screenAccess = false
            print("Guide · étapes facultatives, reprise macOS, site et DevTools sans demande d’accès")
        }

        static func render(_ host: NSView, to file: URL) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(180))
            host.displayIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                throw ArchiveError.unavailable
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let data = rep.representation(using: .png, properties: [:]) else { throw ArchiveError.unavailable }
            try data.write(to: file, options: .atomic)
        }
    }
#endif
