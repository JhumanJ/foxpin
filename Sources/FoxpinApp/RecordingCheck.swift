#if DEBUG
    import AppKit
    import FoxpinAudio
    import FoxpinCore
    import FoxpinMac
    import SwiftUI

    private struct TestSpeech: TranscriptionEngine {
        let precision = Precision.text
        func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
            guard pcm.count == 420 * 16_000 else { throw Reason.invalidResponse }
            return SpeechResult("Sept minutes.")
        }
    }

    extension ViewCheck {
        /// No real browser, permission request, audio device or global shortcut.
        static func checkChromePrompt(folder: URL) async throws {
            let studio = Studio(settings: Preferences(), root: Product.home.appendingPathComponent("prompt"))
            studio.useCurrentCopy = true
            studio.pointer.fixturePID = getpid()
            let hud = studio.hud
            hud.state = .live
            hud.pointing = true
            studio.phase = .recording
            hud.caption = studio.readyHint
            var requests = 0
            var closures = 0
            studio.chrome.running = { true }
            studio.chrome.disconnect = { closures += 1 }
            studio.chrome.diagnose = { policy, consent, expected in
                requests += 1
                guard policy.chrome, consent, expected == nil else { return ChromeReport(reason: .excluded) }
                var report = ChromeReport(reason: .devToolsDisconnected)
                report.pid = 42
                return report
            }
            studio.chrome.connect = { _, _, _ in throw Reason.devToolsDisconnected }
            studio.offerChromeForTake()
            guard hud.chromePrompt == nil else { throw ArchiveError.invalid }
            studio.preferences.chrome = true
            studio.activePolicy = studio.preferences.policy(once: [])
            studio.activePolicy.excludedApps = ["google chrome"]
            studio.offerChromeForTake()
            guard hud.chromePrompt == nil else { throw ArchiveError.invalid }
            studio.activePolicy.excludedApps = []
            studio.chrome.running = { false }
            studio.offerChromeForTake()
            guard hud.chromePrompt == nil else { throw ArchiveError.invalid }
            studio.chrome.running = { true }
            studio.pointingSuspended(trusted: false)
            studio.offerChromeForTake()
            guard hud.chromePrompt == .offer, requests == 0, hud.action == .pointingAccess,
                studio.canAsk(.accessibility), !studio.canAsk(.capture), !studio.canAsk(.microphone)
            else { throw ArchiveError.invalid }
            let pill = VStack(spacing: 6) {
                PillAccessory(
                    hud: hud, action: { _ in },
                    connectChrome: studio.connectChromeForTake, dismissChrome: studio.dismissChromePrompt)
                Pill(hud: hud, stop: {}, undo: {}, action: { _ in })
            }
            _ = try await renderSettings(pill, to: folder.appendingPathComponent("pill-chrome-suspended.png")) { view in
                if Permissions.accessibility {
                    let controls = buttons(view)
                    guard controls["Ouvrir Accessibilité"] != nil, controls["Connecter"] != nil else {
                        throw ArchiveError.invalid
                    }
                }
            }
            studio.dismissChromePrompt()
            studio.connectChromeForTake()
            guard hud.chromePrompt == nil, requests == 0, closures == 0, studio.phase.live,
                hud.action == .pointingAccess
            else {
                throw ArchiveError.invalid
            }
            if Permissions.accessibility {
                // Simulate returning from System Settings with the grant restored.
                studio.refreshPermissions()
                guard studio.pointer.enabled, hud.pointing, hud.action == .none, hud.chromePrompt == nil else {
                    throw ArchiveError.invalid
                }
                studio.pointer.stop()
            }
            studio.pointingSuspended(trusted: true)
            guard hud.action == .retryPointing else { throw ArchiveError.invalid }
            if Permissions.accessibility {
                studio.hudAction(.retryPointing)
                guard studio.pointer.enabled, hud.pointing, hud.action == .none, !studio.canAsk(.accessibility)
                else { throw ArchiveError.invalid }
                studio.pointer.stop()
            } else {
                hud.pointing = true
                hud.action = .none
                hud.caption = studio.readyHint
            }
            studio.offerChromeForTake()
            _ = try await renderSettings(pill, to: folder.appendingPathComponent("pill-chrome.png")) { view in
                if Permissions.accessibility {
                    guard buttons(view)["Connecter"]?.accessibilityPerformPress?() == true else {
                        print("Boutons de la pastille Chrome", buttons(view).keys)
                        throw ArchiveError.invalid
                    }
                } else {
                    studio.connectChromeForTake()
                }
            }
            func wait(_ condition: () -> Bool) async throws {
                for _ in 0..<100 {
                    if condition() { return }
                    try await Task.sleep(for: .milliseconds(10))
                }
                throw Reason.timeout
            }
            try await wait {
                if case .failed = hud.chromePrompt { return true }
                return false
            }
            guard studio.phase.live, !studio.diagnosing, requests == 1 else { throw ArchiveError.invalid }

            var stale: (@MainActor @Sendable (DevToolsState) -> Void)?
            studio.chrome.connect = { _, progress, _ in
                stale = progress
                progress(.settings)
                try await Task.sleep(for: .seconds(5))
            }
            studio.connectChromeForTake()
            studio.connectChromeForTake()
            try await wait { hud.chromePrompt == .waiting(.settings) }
            studio.shutdownInput()
            stale?(.connected)
            guard requests == 2, closures == 1, hud.chromePrompt == nil, studio.devTools == .offline,
                !studio.diagnosing
            else { throw ArchiveError.invalid }

            var closed: (@MainActor @Sendable () -> Void)?
            studio.chrome.connect = { pid, progress, onClose in
                guard pid == 42 else { throw ArchiveError.invalid }
                closed = onClose
                progress(.approval)
                guard hud.chromePrompt == .waiting(.approval) else { throw ArchiveError.invalid }
                progress(.connected)
            }
            studio.offerChromeForTake()
            studio.connectChromeForTake()
            try await wait { studio.devTools == .connected && !studio.diagnosing }
            studio.shutdownInput()
            studio.offerChromeForTake()
            guard requests == 3, closures == 1, hud.chromePrompt == nil, studio.phase.live else {
                throw ArchiveError.invalid
            }
            closed?()
            studio.offerChromeForTake()
            guard hud.chromePrompt == .offer else { throw ArchiveError.invalid }
            studio.dismissChromePrompt()
            print("Prise · Chrome et Accessibilité pendant la suspension, refus, annulation et reconnexion")
        }

        /// Drive the real stop path, including the microphone buffer and final pasteboard
        /// write, without acquiring the microphone or registering a system shortcut.
        static func checkEscape() async throws {
            let home = Product.home.appendingPathComponent("stop-" + UUID().key)
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let studio = Studio(settings: Preferences(), root: home, clipboard: board)
            studio.pointer.fixturePID = getpid()
            defer { studio.close() }
            studio.phase = .preparing
            studio.key(.escape, true)
            guard studio.stopAfterStart else { throw Reason.invalidResponse }
            studio.stopAfterStart = false
            let timeline = Timeline(engine: .local)
            studio.timeline = timeline
            studio.activeEngine = TestSpeech()
            studio.phase = .recording
            studio.protectRecording(timeline)
            let id = timeline.session.id
            let url = home.appendingPathComponent("recovery/\(id).pcm")
            let chunk = [Float](repeating: 0.125, count: 16_000)
            studio.mic.simulateInput(chunk)
            let firstWrite = ContinuousClock.now.advanced(by: .seconds(5))
            while !FileManager.default.fileExists(atPath: url.path) && ContinuousClock.now < firstWrite {
                try await Task.sleep(for: .milliseconds(50))
            }
            guard FileManager.default.fileExists(atPath: url.path) else { throw ArchiveError.missing }
            for _ in 1..<420 { studio.mic.simulateInput(chunk) }
            let before = board.changeCount
            studio.key(.escape, false)
            guard studio.phase.live else { throw Reason.invalidResponse }
            studio.key(.escape, true)
            studio.key(.escape, true)
            studio.stop()
            await studio.processing?.value
            guard studio.phase == .copied, board.changeCount == before + 1,
                board.string(forType: .string) == "Sept minutes.", try studio.archive.recent().count == 1,
                !FileManager.default.fileExists(atPath: url.path)
            else { throw Reason.invalidResponse }
            let entry = try studio.archive.reader(id)
            guard entry.session.durationMs == 420_000,
                try RecordingFile.decode(entry.audioData()).count == 420 * 16_000
            else { throw Reason.invalidResponse }
            print("Double Échap · 7 minutes, 1 archive, 1 copie, sauvegarde temporaire retirée")

            let interrupted = Session(engine: .openAI, now: Date().addingTimeInterval(-10 * 86_400))
            do {
                let draft = try RecordingBackup(root: home, session: interrupted)
                try draft.append(chunk[...])
            }
            // Invalidate any earlier history read still in flight.
            studio.historyGeneration = UUID()
            studio.historyLoaded = false
            studio.phase = .idle
            studio.restoreRecordings()
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while !studio.historyLoaded && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            guard studio.failureID == interrupted.id, studio.selected == interrupted.id,
                studio.sessions.count == 2, try studio.archive.reader(interrupted.id).session.audio != nil,
                board.changeCount == before + 1
            else { throw Reason.invalidResponse }
            print("Récupération au lancement · audio dans l’historique, presse-papier préservé")

            let stalled = Timeline(engine: .local)
            studio.phase = .recording
            studio.timeline = stalled
            studio.mic.simulateInput(chunk)
            studio.checkMicrophone(at: 1_000_000_000)
            studio.checkMicrophone(at: 4_000_000_000)
            guard studio.phase.live else { throw Reason.invalidResponse }
            studio.checkMicrophone(at: 5_000_000_000)
            await studio.processing?.value
            let stopped = try studio.archive.reader(stalled.session.id)
            guard studio.phase == .recoverableFailure, stopped.session.warnings.contains(.audioInterrupted),
                stopped.session.durationMs == 1_000, try RecordingFile.decode(stopped.audioData()).count == chunk.count,
                try board.string(forType: .string) == stopped.prompt()
            else { throw Reason.invalidResponse }
            print("Micro figé après le démarrage · arrêt, copie et conservation du signal reçu")
        }
    }
#endif
