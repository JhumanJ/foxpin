#if DEBUG
    import AppKit
    import FoxpinAudio
    import FoxpinCore
    import FoxpinMac

    private struct TestSpeech: TranscriptionEngine {
        let precision = Precision.text
        func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
            guard pcm.count == 420 * 16_000 else { throw Reason.invalidResponse }
            return SpeechResult("Sept minutes.")
        }
    }

    extension ViewCheck {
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
