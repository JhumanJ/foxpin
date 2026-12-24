import AppKit
import FoxpinAudio
import FoxpinCore
import FoxpinMac

extension Studio {
    var now: UInt64 { DispatchTime.now().uptimeNanoseconds }
    var voice: Bool { mode != .silent }
    var readyHint: String {
        if !hud.pointing { return localizedText("Pointage suspendu · clics transmis") }
        if pointer.isArmed { return localizedText("Glissez pour délimiter une zone") }
        if pendingOrigin != nil { return "Chrome · " + localizedText("Accès au site") }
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
        case .escape: if down { stop() }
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
        hud.reset(voice: voice, mode: preferences.pillMode)
        hud.title = voice ? localizedText("Préparation du micro") : localizedText("Activation du pointage")
        hud.caption = localizedText("%@ pour arrêter", preferences.shortcut(.escape).label)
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
            do {
                try mic.start(inputUID: setup.microphoneUID)
            } catch MicrophoneInputError.unavailable {
                failStart(.microphoneUnavailable)
                return
            } catch {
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
    func pointingSuspended(trusted: Bool = Permissions.accessibility) {
        access = trusted
        hud.pointing = false
        hud.action = trusted ? .retryPointing : .pointingAccess
        hud.caption = readyHint
    }

    private func startPointing() {
        guard pointer.start(pointing: preferences.pointingModifiers, navigation: activePolicy.navigation) else {
            pointingSuspended()
            return
        }
        hud.pointing = true
        hud.action = .none
        hud.caption = readyHint
    }

    func retryPointing() {
        guard phase.live, !hud.pointing else { return }
        startPointing()
        announce?(hud.caption)
        statusChanged?()
    }

    private func begin(id: UUID) {
        guard sequence == id else { return }
        started = now
        lastAudioOffset = 0
        lastAudioProgress = started
        phase = .recording
        pointer.recordModifiers = preferences.shortcut(.record).modifiers
        startPointing()
        hud.title = voice ? localizedText("Enregistrement") : localizedText("Sans micro")
        if !voice && !hud.pointing {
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
        hud.state = .live
        if let timeline { protectRecording(timeline) }
        offerChromeForTake()
        let instructions = hud.pointing ? hud.title + ". " + hud.caption : hud.caption
        announce?(instructions + (hud.chromePrompt.map { ". " + $0.message } ?? ""))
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
    func protectRecording(_ timeline: Timeline) {
        let copy = AudioCheckpoint(root: archive.root, session: timeline.session)
        checkpoint = copy
        // At most one snapshot in flight and one pending signal, even during
        // rapid scrolling. No image processing or file I/O in the event tap.
        let (changes, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        timeline.changed = { signal.yield(()) }
        contextTask = Task { [weak self, weak timeline] in
            var warned = false
            for await _ in changes {
                guard let timeline, !Task.isCancelled else { break }
                do {
                    try await copy.update(timeline.checkpoint)
                } catch {
                    if !warned { self?.warnAboutBackup(for: copy) }
                    warned = true
                }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { break }
            }
        }
        guard voice else { return }
        checkpointTask = Task.detached(priority: .utility) { [weak self, mic] in
            var warned = false
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(250))
                    try await copy.update(from: mic)
                } catch {
                    if Task.isCancelled { return }
                    if !warned { await self?.warnAboutBackup(for: copy) }
                    warned = true
                }
            }
        }
    }

    private func warnAboutBackup(for copy: AudioCheckpoint? = nil) {
        if let copy, checkpoint !== copy { return }
        let message = localizedText("Sauvegarde temporaire impossible. Gardez Foxpin ouvert.")
        notice = message
        hud.caption = message
        hud.backupWarning = message
        announce?(message)
    }

    func tick() {
        guard phase.live else { return }
        pointer.check()
        if activePolicy.navigation && pointer.enabled { sampleNavigation() }
        let elapsed = Int((now - started) / 1_000_000_000)
        if hud.elapsed != elapsed {
            hud.elapsed = elapsed
            if hud.mode == .hidden { statusChanged?() }
        }
        if voice { hud.addLevel(Double(mic.level)) }
        if voice { checkMicrophone(at: now) }
    }

    func checkMicrophone(at time: UInt64) {
        let offset = mic.currentOffset
        if offset > lastAudioOffset {
            lastAudioOffset = offset
            lastAudioProgress = time
        } else if time > lastAudioProgress + 3_500_000_000 {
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
        timeline.changed = nil
        contextTask?.cancel()
        contextTask = nil
        checkpointTask?.cancel()
        checkpointTask = nil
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
        let interrupted = inputInterrupted
        let id = timeline.session.id
        hud.action = .none
        let copy = checkpoint
        processing = Task {
            // Finish the local safety copy before starting recognition. The
            // original samples remain in memory even if the disk is unavailable.
            do { try await copy?.flush(samples) } catch { warnAboutBackup() }
            // Save a pending click immediately, even if its accessibility request
            // still needs the sealing timeout to complete.
            if !timeline.session.markers.isEmpty {
                do { try await copy?.seal(timeline.checkpoint) } catch { warnAboutBackup() }
            }
            let result = await finalizer.stop(
                timeline, samples: samples, durationMs: duration,
                engine: engine, keepAudio: retain, interrupted: interrupted,
                sealed: { snapshot in
                    do { try await copy?.seal(snapshot) } catch { await self.warnAboutBackup(for: copy) }
                },
                progress: { speech in
                    do { try await copy?.progress(speech) } catch { await self.warnAboutBackup(for: copy) }
                })
            for task in enrichments.values { task.cancel() }
            enrichments.removeAll()
            self.timeline = nil
            activeEngine = nil
            sequence = nil
            await finish(result, id: id)
        }
    }
    func shutdownInput() {
        dismissChromePrompt()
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
        deferredOrigins.removeAll()
        for observer in appObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        appObservers.removeAll()
        navigation = NavigationWatch()
        overlay.clear()
    }
}
