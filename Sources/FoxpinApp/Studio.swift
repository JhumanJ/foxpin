import AVFoundation
import AppKit
import Combine
import FoxpinAudio
import FoxpinCore
import FoxpinMac

@MainActor final class Studio: ObservableObject {
    @Published var preferences: Preferences {
        didSet {
            guard preferences != oldValue else { return }
            if preferences.engine != oldValue.engine { clearConnectionTest() }
            if preferences.interfaceLanguage != oldValue.interfaceLanguage {
                AppLanguage.configure(preferences.interfaceLanguage)
                languageChanged?()
            }
            if preferences.shortcutOverrides != oldValue.shortcutOverrides
                || preferences.undoKey != oldValue.undoKey
                || preferences.pointingModifiers != oldValue.pointingModifiers
            {
                configureKeys()
                statusChanged?()
            }
            if oldValue.chrome && !preferences.chrome { disconnectChrome() }
            if preferences.allSites != oldValue.allSites {
                report = ChromeReport()
                pendingOrigin = nil
            }
            if preferences.retention != oldValue.retention { refreshHistory(prune: true) }
            if preferences.origins != oldValue.origins || preferences.chrome != oldValue.chrome
                || preferences.excludedApps != oldValue.excludedApps
                || preferences.excludedDomains != oldValue.excludedDomains
                || preferences.localSites != oldValue.localSites
            {
                siteIcons.synchronize(studio: self)
            }
            saveTask?.cancel()
            saveTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                self?.flush()
            }
        }
    }
    @Published var phase = Phase.idle
    @Published var screen = Screen.setup {
        didSet {
            if screen != oldValue {
                stopShortcutCapture()
                clearConnectionTest()
                notice = nil
            }
        }
    }
    @Published var updates: AppUpdates?
    @Published var installing = false
    @Published var useCurrentCopy = false
    @Published var waitingFor: SystemAccess?
    @Published var voiceOnlySetup = false
    @Published var revisitedStep: Preferences.ContextStep?
    @Published var askedFor = Set<SystemAccess>()
    @Published var requestingMic = false
    @Published var installationError: String?
    @Published var pendingReplacement: Data?
    let installation: AppInstallation
    let permissionGuide = PermissionGuide()
    @Published var locationChoice: SystemAccess?
    @Published var sessions: [Session] = []
    @Published var selected: String?
    @Published var preview = ""
    @Published var notice: String?
    @Published private var conflictingKeys: [Shortcuts.Action] = []
    var conflicts: [String] { conflictingKeys.map { preferences.shortcut($0).label } }
    @Published var capturingShortcut: ShortcutAction?
    @Published var shortcutIssue: (action: ShortcutAction, message: String)?
    var shortcutMonitor: Any?
    @Published var hasKey = false
    enum ConnectionTest: Equatable {
        case idle, testing, success
        case failure(Reason)
    }
    @Published private(set) var connectionTest = ConnectionTest.idle
    private var connectionTask: Task<Void, Never>?
    // The draft stays in the secure field. Read the stored secret only on an explicit test.
    var openAIProbe: @Sendable (String?) async throws -> Void = { draft in
        let key = try draft ?? APIKey.load(allowEnvironment: Studio.development)
        try Task.checkCancellation()
        try await OpenAIEngine(key: key).testConnection()
    }
    enum ModelActivity: Equatable {
        case idle
        case transfer(Double)
        case preparing, cancelling, removing
        var cancellable: Bool {
            switch self {
            case .transfer, .preparing: true
            default: false
            }
        }
    }
    @Published var modelActivity = ModelActivity.idle
    @Published var modelState = Parakeet.ModelState.missing
    @Published var modelCheckFailed = false
    private var modelTask: Task<Void, Never>?
    private var modelRequest = UUID()
    var hasModel: Bool { modelActivity == .idle && modelState == .installed && !modelCheckFailed }
    var canManageModel: Bool { modelActivity == .idle && !phase.busy && !installing }
    var canUseModel: Bool { modelActivity == .idle && !modelCheckFailed && Parakeet.installed }
    @Published var access = Permissions.accessibility
    @Published var screenAccess = Permissions.screen
    @Published var micAccess = Permissions.microphone
    @Published var report = ChromeReport()
    @Published var diagnosing = false
    @Published var devTools = DevToolsState.offline
    var chrome = ChromeConnection()
    private var chromeTask: Task<Void, Never>?
    private var chromeSession = UUID()
    @Published var pendingOrigin: String? {
        didSet {
            guard oldValue != pendingOrigin else { return }
            hud.siteOffer?.close()
            hud.siteOffer = pendingOrigin.map { SiteOffer(origin: $0, studio: self) }
        }
    }
    var deferredOrigins = Set<String>()
    @Published var once = Set<String>() {
        didSet {
            if once != oldValue { siteIcons.synchronize(studio: self) }
        }
    }
    @Published var agentState: [Agent: SkillInstaller.State] = [:]
    @Published var installedCLI = false
    @Published var failureID: String?
    @Published var backup: Finalized?
    @Published var oldReview: LegacyReview?

    let siteIcons: SiteIcons
    let archive: ArchiveStore
    let finalizer: Finalizer
    let mic = Microphone()
    var checkpoint: AudioCheckpoint?
    var checkpointTask: Task<Void, Never>?
    var contextTask: Task<Void, Never>?
    let keys = Shortcuts()
    let pointer = PointerListener()
    let delivery = Delivery()
    let clipboard: NSPasteboard?
    func copyText(_ text: String) -> Bool { Clipboard.write(text, to: clipboard ?? .general) }
    let hud = HUDState()
    let overlay = Overlay()
    var openScreen: ((Screen) -> Void)?
    var languageChanged: (() -> Void)?
    var statusChanged: (() -> Void)?
    var announce: ((String) -> Void)?
    var showHUD: (() -> Void)?
    var hideHUD: (() -> Void)?
    var mode: TakeMode = .voice
    var started: UInt64 = 0
    var timeline: Timeline?
    var activeEngine: (any TranscriptionEngine)?
    var activePolicy = Policy() {
        didSet {
            // A grant can be removed during a take. Do not compare witnesses
            // obtained under two different sets of permissions.
            navigation.invalidate()
        }
    }
    var recordKey = RecordKey()
    var current: Inspection?
    var anchor: Point?
    var pinnedWindow: WindowAnchor?
    var dragStarted = false
    var inputInterrupted = false
    var lastAudioOffset = 0
    var lastAudioProgress: UInt64 = 0
    var enrichments: [Inspection: Task<Void, Never>] = [:]
    var navigation = NavigationWatch()
    var appObservers: [NSObjectProtocol] = []
    var ticker: Timer?
    var processing: Task<Void, Never>?
    var transient: Task<Void, Never>?
    var dismissTask: Task<Void, Never>?
    var sequence: UUID?
    var stopAfterStart = false
    var historyGeneration = UUID()
    var expiryTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    var historyLoaded = false
    var initialPreference: Preferences
    let settingsAvailable: Bool
    var lastFailure: Reason?
    var waitingForRegion = false

    init(
        settings: Preferences? = nil, root: URL = Product.home, clipboard: NSPasteboard? = nil,
        installation: AppInstallation = AppInstallation(), siteIcons: SiteIcons? = nil
    ) {
        self.siteIcons = siteIcons ?? SiteIcons()
        self.installation = installation
        self.clipboard = clipboard
        let loaded = settings ?? (try? Preferences.load(root: root, previous: Preferences.previousHome(for: root)))
        settingsAvailable = loaded != nil
        var setup = loaded ?? Preferences()
        if loaded == nil {
            setup.keepAudio = false
            setup.navigation = false
            setup.strict = true
            setup.imageMode = .off
        }
        AppLanguage.configure(setup.interfaceLanguage)
        preferences = setup
        initialPreference = setup
        archive = ArchiveStore(root: root)
        finalizer = Finalizer(archive: archive, compress: { try RecordingFile.compressed($0) })
    }

    func launch(returnTo screen: Screen? = nil) {
        keys.handle = { [weak self] action, down in self?.key(action, down) }
        pointer.receive = { [weak self] input in self?.receive(input) }
        mic.interrupted = { [weak self] in
            guard let self, self.phase.live else { return }
            self.inputInterrupted = true
            self.stop()
        }
        configureKeys()
        refreshPermissions()
        refreshVoice()
        restoreRecordings()
        refreshAgents()
        siteIcons.start(studio: self)
        openGuide(returnTo: screen)
    }

    func openGuide(returnTo screen: Screen? = nil) {
        let resume = preferences.resumeAccess.flatMap(SystemAccess.init(rawValue:))
        let inGuide = preferences.resumeInGuide == true
        preferences.beginGuide()
        if let resume {
            askedFor.insert(resume)
            // A single step reopened from Home has no pending first-run sequence.
            if inGuide && preferences.contextStep == nil {
                if resume == .capture { revisitedStep = .capture }
                if resume == .automation { revisitedStep = .chrome }
            }
            voiceOnlySetup = !access && (resume == .microphone || (inGuide && preferences.contextStep != nil))
            waitingFor = resume
            if step(for: resume) == .granted || resume == .automation { finishAccessStep() }
        }
        // Every explicit launch opens a usable window, even on an already configured Mac.
        let next: Screen =
            switch resume {
            case .capture: inGuide ? .setup : .permissions
            case .automation: inGuide ? .setup : .chrome
            case .accessibility, .microphone: screen == .permissions ? .permissions : .setup
            case nil: screen ?? .setup
            }
        openScreen?(needsInstallation ? .setup : next)
    }
    func configureKeys() {
        #if DEBUG
            // A PID-scoped fixture must never register global shortcuts.
            if pointer.fixturePID != nil { return }
        #endif
        guard capturingShortcut == nil else { return }
        conflictingKeys = keys.configure(recording: phase.live || phase == .preparing, preferences: preferences)
    }
    func close() {
        disconnectChrome()
        clearConnectionTest()
        cancelModelDownload()
        siteIcons.stop()
        stopShortcutCapture()
        permissionGuide.dismiss()
        if phase.live || phase == .preparing { stop() }
        keys.remove()
        flush()
    }
    func flush() {
        guard settingsAvailable, preferences != initialPreference else { return }
        do {
            try preferences.save(root: archive.root)
            initialPreference = preferences
        } catch { notice = localizedText("Impossible d’enregistrer les réglages.") }
    }
    #if DEBUG
        var fixedPreviewPermissions = false
        @Published var previewMicrophones = MicrophoneInputs(
            devices: [
                MicrophoneInput(id: "builtin", name: "MacBook Pro"),
                MicrophoneInput(id: "usb", name: "USB Microphone"),
            ], defaultUID: "builtin")
    #endif
    func refreshPermissions() {
        #if DEBUG
            if fixedPreviewPermissions { return }
        #endif
        let trusted = Permissions.accessibility
        let captured = Permissions.screen
        let microphone = Permissions.microphone
        if access != trusted {
            access = trusted
            if trusted {
                voiceOnlySetup = false
                if hud.action == .pointingAccess { retryPointing() }
            }
        }
        if screenAccess != captured { screenAccess = captured }
        if micAccess != microphone { micAccess = microphone }
        if modelActivity == .idle { refreshModel() }
        if let waitingFor, step(for: waitingFor) == .granted { finishAccessStep() }
    }
    private var keyGeneration = UUID()
    func refreshVoice() {
        let request = UUID()
        keyGeneration = request
        Task {
            let exists = await Task.detached { APIKey.exists(allowEnvironment: Self.development) }.value
            if request == keyGeneration { hasKey = exists }
        }
    }
    nonisolated static var development: Bool {
        #if DEBUG
            return true
        #else
            return false
        #endif
    }
    func canTestConnection(draft: String) -> Bool {
        preferences.engine == .openAI && !phase.busy && !installing && connectionTest != .testing
            && (draft.isEmpty ? hasKey : !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    @discardableResult func testConnection(draft: String) -> Task<Void, Never>? {
        guard canTestConnection(draft: draft) else { return nil }
        let probe = openAIProbe
        notice = nil
        connectionTest = .testing
        connectionTask = Task { [weak self] in
            let result: ConnectionTest
            do {
                try Task.checkCancellation()
                try await probe(draft.isEmpty ? nil : draft.trimmingCharacters(in: .whitespacesAndNewlines))
                result = .success
            } catch is CancellationError {
                result = .idle
            } catch {
                result = .failure(error as? Reason ?? .network)
            }
            guard !Task.isCancelled, let self else { return }
            connectionTask = nil
            if draft.isEmpty, result == .failure(.missingKey) { hasKey = false }
            connectionTest = result
            switch result {
            case .success: announce?(localizedText("Connexion réussie"))
            case .failure(let reason): announce?(reason.message)
            default: break
            }
        }
        return connectionTask
    }
    func clearConnectionTest() {
        connectionTask?.cancel()
        connectionTask = nil
        if connectionTest != .idle { connectionTest = .idle }
    }
    @discardableResult func storeKey(_ value: String) -> Bool {
        clearConnectionTest()
        do {
            keyGeneration = UUID()
            try APIKey.set(value)
            hasKey = !value.isEmpty
            notice =
                hasKey
                ? localizedText("Clé enregistrée dans le Trousseau.") : localizedText("Clé supprimée du Trousseau.")
            return true
        } catch {
            notice = (error as? Reason)?.message ?? localizedText("Écriture dans le Trousseau impossible.")
            return false
        }
    }
    private func refreshModel() {
        let state = Parakeet.modelState
        if state != modelState { modelState = state }
        if state == .missing && modelCheckFailed { modelCheckFailed = false }
    }

    typealias ModelDownload = (@escaping @Sendable (Parakeet.SetupProgress) -> Void) async throws -> Void
    func downloadModel(using download: @escaping ModelDownload = Parakeet.download) {
        guard canManageModel, !hasModel else { return }
        let request = UUID()
        modelRequest = request
        modelActivity = .transfer(0)
        notice = nil
        modelTask = Task { [self] in
            defer { finishModelOperation() }
            do {
                try Task.checkCancellation()
                try await download { [weak self] value in
                    Task { @MainActor in
                        guard let self, self.modelRequest == request, case .transfer(let prior) = self.modelActivity
                        else { return }
                        switch value {
                        case .transfer(let fraction): self.modelActivity = .transfer(max(prior, fraction))
                        case .preparing: self.modelActivity = .preparing
                        }
                    }
                }
                modelCheckFailed = false
                notice = localizedText("Modèle local prêt.")
            } catch {
                if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                    notice = localizedText("Téléchargement annulé.")
                } else {
                    modelCheckFailed = modelActivity == .preparing || Parakeet.installed
                    notice =
                        modelCheckFailed
                        ? localizedText(
                            "Le modèle est présent mais ne peut pas être chargé. Réessayez ou vérifiez ses fichiers.")
                        : localizedText("Téléchargement interrompu. Vérifiez la connexion et l’espace disponible.")
                }
            }
        }
    }
    func cancelModelDownload() {
        guard modelActivity.cancellable else { return }
        modelActivity = .cancelling
        modelTask?.cancel()
    }
    func removeModel() {
        guard canManageModel, modelState != .missing else { return }
        modelActivity = .removing
        notice = nil
        modelTask = Task {
            defer { finishModelOperation() }
            do {
                try await Parakeet.removeModel()
                modelCheckFailed = false
                notice = localizedText("Parakeet supprimé de ce Mac.")
            } catch Reason.busy {
                notice = Reason.busy.message
            } catch {
                notice = localizedText(
                    "Impossible de supprimer Parakeet. Vérifiez les droits sur le dossier des modèles.")
            }
        }
    }
    private func finishModelOperation() {
        modelTask = nil
        refreshModel()
        modelActivity = .idle
    }

    func offerChromeForTake() {
        guard phase.live, !stopAfterStart, !needsInstallation, !diagnosing,
            preferences.chrome, activePolicy.chrome, devTools == .offline,
            !activePolicy.excludedApps.contains("com.google.chrome"),
            !activePolicy.excludedApps.contains("google chrome"), chrome.running()
        else { return }
        hud.chromePrompt = .offer
    }

    func connectChromeForTake() {
        guard phase.live, activePolicy.chrome, hud.chromePrompt?.pending == false, devTools == .offline else { return }
        checkChrome(consent: true, expectedOrigin: nil, duringTake: true)
    }

    func dismissChromePrompt() {
        if hud.chromePrompt?.pending == true {
            cancelChromeConnection()
        }
        hud.chromePrompt = nil
    }

    func diagnose(consent: Bool, expectedOrigin: String? = nil) {
        guard !phase.busy else { return }
        checkChrome(consent: consent, expectedOrigin: expectedOrigin, duringTake: false)
    }

    private func checkChrome(consent: Bool, expectedOrigin: String?, duringTake: Bool) {
        guard !diagnosing, preferences.chrome else { return }
        if consent && needsInstallation {
            locationChoice = .automation
            return
        }
        diagnosing = true
        if duringTake { hud.chromePrompt = .waiting(.offline) }
        let policy = duringTake ? activePolicy : preferences.policy(once: once)
        chromeTask = Task { [self] in
            guard !Task.isCancelled else { return }
            var outcome = await chrome.diagnose(policy, consent, expectedOrigin)
            guard !Task.isCancelled else { return }
            if consent, outcome.reason == .devToolsDisconnected, let pid = outcome.pid {
                let key = UUID()
                chromeSession = key
                do {
                    try await chrome.connect(
                        pid,
                        { [weak self] state in
                            guard let self, self.chromeSession == key else { return }
                            self.devTools = state
                            if duringTake, state != .connected {
                                self.hud.chromePrompt = .waiting(state)
                                if let message = self.hud.chromePrompt?.message { self.announce?(message) }
                            }
                        },
                        { [weak self] in
                            guard let self, self.chromeSession == key else { return }
                            self.devTools = .offline
                            self.report = ChromeReport(reason: .devToolsDisconnected)
                            self.pendingOrigin = nil
                        })
                    guard !Task.isCancelled else { return }
                    if duringTake {
                        // Keep the user in Chrome. Only subsequent markers should
                        // inspect the page, without a second, centre-page probe.
                        diagnosing = false
                        hud.chromePrompt = nil
                        report = ChromeReport()
                        announce?(localizedText("Chrome est prêt"))
                        return
                    }
                    guard !phase.busy else {
                        diagnosing = false
                        return
                    }
                    outcome = await chrome.diagnose(preferences.policy(once: once), false, expectedOrigin)
                } catch {
                    guard !Task.isCancelled else { return }
                    devTools = .offline
                    outcome.reason = error as? Reason ?? .devToolsDisconnected
                }
                if !duringTake, !Task.isCancelled, !phase.busy,
                    NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
                {
                    NSApp.activate()
                }
            }
            guard !Task.isCancelled else { return }
            if duringTake {
                diagnosing = false
                hud.chromePrompt = .failed(outcome.guidance.title)
                announce?(outcome.guidance.title)
                return
            }
            applyChromeReport(outcome)
        }
    }

    private func cancelChromeConnection() {
        chromeSession = UUID()
        chromeTask?.cancel()
        chromeTask = nil
        chrome.disconnect()
        diagnosing = false
        devTools = .offline
    }

    func disconnectChrome() {
        cancelChromeConnection()
        hud.chromePrompt = nil
        report = ChromeReport()
        pendingOrigin = nil
    }

    func applyChromeReport(_ outcome: ChromeReport) {
        defer { diagnosing = false }
        guard preferences.chrome, !phase.busy else { return }
        report = outcome
        // A closed window or a different site's consent prompt doesn't undo setup.
        if outcome.automation == .denied || outcome.reason == .permissionDenied {
            preferences.chromeSetupComplete = false
        } else if outcome.dom == true {
            preferences.chromeSetupComplete = true
        }
        if waitingFor == .automation && outcome.automation != .denied { finishAccessStep() }
        pendingOrigin = outcome.allowed == false ? outcome.origin : nil
    }
    func authorize(_ origin: String, always: Bool) {
        guard canOfferSite(origin) else { return }
        if always {
            if !preferences.origins.contains(origin) { preferences.origins.append(origin) }
        } else {
            once.insert(origin)
        }
        if phase.live { activePolicy.origins.insert(origin) }
        pendingOrigin = nil
        let next = localizedText("Site autorisé. Pointez à nouveau la cible.")
        notice = always ? next : localizedText("Autorisation valable jusqu’à la fin de la prise.")
        if phase.live {
            transient?.cancel()
            hud.caption = next
            announce?(next)
            transient = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
                guard let self, self.phase.live, self.hud.caption == next else { return }
                self.hud.caption = self.readyHint
            }
        }
    }
    func refreshAgents() {
        let installer = SkillInstaller()
        for agent in Agent.allCases { agentState[agent] = installer.status(agent) }
        let link = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/foxpin")
        installedCLI =
            link.resolvingSymlinksInPath() == Resources.cli.resolvingSymlinksInPath()
            && FileManager.default.isExecutableFile(atPath: link.path)
    }
    func installCLI() {
        do {
            let url = try Resources.installCLI()
            notice = localizedText("CLI installé dans %@. Vérifiez votre PATH.", url.path)
        } catch { notice = error.localizedDescription }
        refreshAgents()
    }
    func manageSkill(_ agent: Agent, uninstall: Bool) {
        do {
            if uninstall { try SkillInstaller().uninstall(agent) } else { try SkillInstaller().install(agent) }
            notice =
                uninstall
                ? localizedText("Skill retiré.") : localizedText("Skill installé. Rechargez l’agent si nécessaire.")
        } catch { notice = error.localizedDescription }
        refreshAgents()
    }
}
