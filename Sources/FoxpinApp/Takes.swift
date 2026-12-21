import AppKit
import FoxpinAudio
import FoxpinCore
import FoxpinMac

extension Studio {
    var now: UInt64 { DispatchTime.now().uptimeNanoseconds }
    var voice: Bool { mode != .silent }
    var readyHint: String {
        if !hud.pointing { return localizedText("Pointage suspendu · vos clics restent actifs") }
        if pointer.isArmed { return localizedText("Glissez pour délimiter une zone") }
        if mode == .target && hud.count == 0 {
            return localizedText("Visez l’élément avec %@ + clic", preferences.modifiers)
        }
        return localizedText("%@ + clic ou glisser pour pointer", preferences.modifiers)
    }
    func key(_ action: Shortcuts.Action, _ down: Bool) {
        guard !installing, capturingShortcut == nil else { return }
        switch action {
        case .record:
            let effect =
                down ? recordKey.press(now, recording: phase.live || phase == .preparing) : recordKey.release(now)
            pointer.holdingRecord = recordKey.holding
            if effect == .start { start(.voice) }
            if effect == .stop { stop() }
        case .history: if down { openScreen?(.history) }
        case .region:
            guard down else { return }
            if phase.live {
                armRegion()
            } else if !phase.busy {
                waitingForRegion = true
                start(.silent)
            }
        case .undo: if down { undo() }
        case .escape:
            guard down else { return }
            if pointer.selectingRegion {
                _ = pointer.cancelGesture()
                hud.caption = readyHint
            } else {
                cancel()
            }
        }
    }
    func offset(_ ticks: UInt64) -> Int {
        if voice { return mic.offset(at: ticks) }
        return RecordingClock(start: started, microphone: false).offset(at: ticks)
    }
    func start(_ requested: TakeMode) {
        guard !installing else { return }
        if phase == .finalizing {
            hud.caption = localizedText("Attendez la fin avant la prochaine prise")
            announce?(hud.caption)
            return
        }
        guard !phase.busy else { return }
        guard backup == nil else {
            openScreen?(.history)
            return
        }
        if requested != .silent && needsInstallation && Permissions.microphone == .notDetermined {
            openScreen?(.setup)
            return
        }
        if requested != .silent && preferences.engine == .local && !preferences.dictationLanguage.supportedLocally {
            openScreen?(.voice)
            notice = Reason.localLanguage.message
            return
        }
        stopShortcutCapture()
        mode = requested
        let id = UUID()
        sequence = id
        let setup = preferences
        stopAfterStart = false
        inputInterrupted = false
        lastFailure = nil
        failureID = nil
        pendingOrigin = nil
        activeEngine = nil
        dismissTask?.cancel()
        transient?.cancel()
        phase = .preparing
        hud.reset(voice: voice)
        hud.title = voice ? localizedText("Préparation du micro") : localizedText("Activation du pointage")
        hud.caption = localizedText("%@ pour annuler", preferences.shortcut(.escape).label)
        configureKeys()
        statusChanged?()
        showHUD?()
        activePolicy = setup.policy(once: once)
        let engine: Engine = voice ? setup.engine : .none
        timeline = Timeline(
            engine: engine, navigation: setup.navigation, id: id, dictation: setup.dictationLanguage,
            metadata: setup.metadataLanguage)
        if !voice {
            begin(id: id)
            return
        }
        Task {
            guard sequence == id else { return }
            if engine == .local && !canUseModel {
                failStart(.localModel)
                return
            }
            let provider = await Task.detached {
                try Engines.prepare(
                    engine, language: setup.dictationLanguage, glossary: setup.glossary,
                    environment: Self.development)
            }.result
            guard sequence == id else { return }
            switch provider {
            case .success(let value):
                if engine == .openAI { hasKey = true }
                activeEngine = value
            case .failure(let error):
                let reason = error as? Reason ?? .unavailable
                if reason == .missingKey { hasKey = false }
                failStart(reason)
                return
            }
            let allowed =
                Permissions.microphone == .notDetermined
                ? await Permissions.requestMic() : Permissions.microphone == .authorized
            guard sequence == id else { return }
            micAccess = Permissions.microphone
            guard allowed else {
                failStart(.permissionDenied)
                return
            }
            do { try mic.start() } catch {
                failStart(.audioInterrupted)
                return
            }
            if engine == .local {
                Task.detached(priority: .utility) { await Parakeet.preload() }
            }
            begin(id: id)
        }
    }
    func failStart(_ reason: Reason) {
        timeline?.cancel()
        timeline = nil
        activeEngine = nil
        sequence = nil
        phase = .recoverableFailure
        lastFailure = reason
        configureKeys()
        waitingForRegion = false
        hud.state = .failure
        hud.title = reason == .permissionDenied ? localizedText("Micro non autorisé") : reason.message
        hud.caption = localizedText("Le presse-papier est intact")
        hud.action = .voice
        announce?(hud.title)
        statusChanged?()
        dismissLater(7)
    }
    private func begin(id: UUID) {
        guard sequence == id else { return }
        started = now
        phase = .recording
        hud.state = .live
        pointer.recordModifiers = preferences.shortcut(.record).modifiers
        hud.pointing = pointer.start(pointing: preferences.pointingModifiers, navigation: activePolicy.navigation)
        hud.title = voice ? localizedText("Enregistrement") : localizedText("Sans micro")
        if !voice && !hud.pointing {
            timeline?.cancel()
            timeline = nil
            phase = .recoverableFailure
            hud.title = localizedText("Pointage suspendu")
            hud.caption = localizedText("Vos clics atteignent l’app · vérifiez Accessibilité")
            hud.action = .permissions
            hud.state = .failure
            announce?(hud.caption)
            waitingForRegion = false
            sequence = nil
            configureKeys()
            statusChanged?()
            dismissLater(7)
            return
        }
        hud.caption = readyHint
        announce?(hud.pointing ? hud.title + ". " + hud.caption : hud.caption)
        if waitingForRegion {
            waitingForRegion = false
            armRegion()
        }
        configureKeys()
        if activePolicy.navigation { observeApps() }
        statusChanged?()
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        ticker = timer
        RunLoop.main.add(timer, forMode: .common)
        if stopAfterStart { stop() }
    }
    func tick() {
        guard phase.live else { return }
        pointer.check()
        if activePolicy.navigation && pointer.enabled { sampleNavigation() }
        hud.elapsed = Int((now - started) / 1_000_000_000)
        if voice { hud.addLevel(Double(mic.level)) }
        if voice && now > started + 3_500_000_000 && mic.currentOffset == 0 {
            inputInterrupted = true
            stop()
        }
    }
    func armRegion() {
        guard pointer.enabled else {
            hud.caption = localizedText("Pointage suspendu · vos clics restent actifs")
            return
        }
        navigation.invalidate()
        pointer.arm()
        hud.caption = readyHint
        overlay.armed()
    }
    func stop() {
        if phase == .preparing {
            stopAfterStart = true
            return
        }
        guard phase.live, let timeline, delivery.begin(timeline.session.id) else { return }
        navigation.invalidate()
        // Gate.stop synchronously commits a captured down/drag before input is frozen.
        pointer.stop()
        let elapsed = offset(now)
        let samples = voice ? mic.stop() : []
        let duration = voice ? (samples.count + 15) / 16 : elapsed
        let engine = activeEngine
        shutdownInput()
        phase = .finalizing
        configureKeys()
        hud.state = .working
        hud.title = voice ? localizedText("Transcription en cours") : localizedText("Préparation du texte")
        let count = timeline.session.markers.count
        hud.caption = markerCountText(count) + " · " + localizedText("Vous pouvez continuer à travailler")
        statusChanged?()
        let retain = preferences.keepAudio
        let days = preferences.audioRetention
        let interrupted = inputInterrupted
        let id = timeline.session.id
        hud.action = voice ? .interrupt : .none
        processing = Task {
            let result = await finalizer.stop(
                timeline, samples: samples, durationMs: duration,
                engine: engine, keepAudio: retain, audioRetention: days, interrupted: interrupted)
            for task in enrichments.values { task.cancel() }
            enrichments.removeAll()
            self.timeline = nil
            activeEngine = nil
            sequence = nil
            finish(result, id: id)
        }
    }
    func interruptProcessing() {
        guard phase == .finalizing, let processing, !processing.isCancelled else { return }
        delivery.cancel()
        processing.cancel()
        hud.action = .none
        hud.title = localizedText("Interruption en cours")
        hud.caption = localizedText("Le presse-papier restera inchangé")
    }
    func shutdownInput() {
        stopAfterStart = false
        waitingForRegion = false
        current = nil
        anchor = nil
        pinnedWindow = nil
        ticker?.invalidate()
        ticker = nil
        transient?.cancel()
        once.removeAll()
        pendingOrigin = nil
        for observer in appObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        appObservers.removeAll()
        navigation = NavigationWatch()
        overlay.clear()
    }
    func cancel() {
        guard phase.live || phase == .preparing else { return }
        navigation.invalidate()
        pointer.stop(cancel: true)
        if phase.live && voice { _ = mic.stop() }
        timeline?.cancel()
        timeline = nil
        activeEngine = nil
        sequence = nil
        shutdownInput()
        for task in enrichments.values { task.cancel() }
        enrichments.removeAll()
        delivery.cancel()
        phase = .idle
        configureKeys()
        hud.state = .done
        hud.title = localizedText("Prise annulée")
        hud.caption = localizedText("Presse-papier inchangé")
        announce?(hud.title)
        statusChanged?()
        dismissLater(1.7)
    }
}
