#if DEBUG
    import AppKit
    import FoxpinAudio
    import FoxpinCore
    import FoxpinMac

    /// A disposable application process. The test driver kills only the child it
    /// started, then launches a fresh instance against the same isolated home.
    @MainActor enum RecoveryCheck {
        private struct PausedSpeech: TranscriptionEngine {
            let precision = Precision.text
            func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
                if pcm.startIndex > 0 { try await Task.sleep(for: .seconds(60)) }
                return SpeechResult("Première phrase.")
            }
        }

        static func run() async {
            let root = Product.home
            guard let mode = CommandLine.arguments.last,
                ProcessInfo.processInfo.environment["FOXPIN_HOME"] == root.path,
                root.path.hasPrefix(FileManager.default.currentDirectoryPath + "/build/.ui-check.")
            else { exit(2) }
            do {
                let png = try Data(contentsOf: root.appendingPathComponent("example.png"))
                let board = NSPasteboard.withUniqueName()
                let studio = Studio(settings: Preferences(), root: root, clipboard: board)
                studio.pointer.fixturePID = getpid()
                let silent = mode.hasSuffix("silent")
                if mode.hasPrefix("restore-") {
                    let before = board.changeCount
                    studio.restoreRecordings()
                    let deadline = ContinuousClock.now.advanced(by: .seconds(10))
                    while !studio.historyLoaded && ContinuousClock.now < deadline {
                        try await Task.sleep(for: .milliseconds(30))
                    }
                    guard studio.sessions.count == 1, let session = studio.sessions.first,
                        session.markers.map(\.number) == [1, 3], session.actions.count == 1,
                        try studio.archive.reader(session.id).cropData(1) == png,
                        board.changeCount == before
                    else { throw ArchiveError.invalid }
                    if silent {
                        guard session.audio == nil else { throw ArchiveError.invalid }
                    } else {
                        let audio = try studio.archive.reader(session.id).audioData()
                        guard try RecordingFile.decode(audio).count == 420 * 16_000 else { throw ArchiveError.invalid }
                    }
                    if mode == "restore-speech" {
                        guard session.transcript == "Première phrase.", session.speech.count == 2,
                            session.speech.last?.failure != nil, session.status == .partial
                        else { throw ArchiveError.invalid }
                    }
                    board.releaseGlobally()
                    print("SIGKILL · \(mode) · repères, capture et données disponibles après redémarrage")
                    exit(0)
                }
                let timeline = Timeline(engine: silent ? .none : .local, navigation: true)
                studio.mode = silent ? .silent : .voice
                studio.timeline = timeline
                studio.phase = .recording
                studio.protectRecording(timeline)
                if !silent {
                    studio.activeEngine = PausedSpeech()
                    studio.mic.simulateInput([Float](repeating: 0.125, count: 209 * 16_000))
                    studio.mic.simulateInput([Float](repeating: 0, count: 2 * 16_000))
                    studio.mic.simulateInput([Float](repeating: 0.25, count: 209 * 16_000))
                }
                guard let first = timeline.reserve(point: Point(40, 40), offset: 210_000),
                    var marker = timeline.marker(for: first)
                else { throw ArchiveError.invalid }
                marker.app = Application("Finder", "com.apple.finder")
                marker.ax = AXTarget("AXButton", label: "Partager")
                timeline.publish(first, marker, images: ImagePair(crop: png), finished: true)
                _ = timeline.reserve(point: Point(50, 50), offset: 211_000)
                _ = timeline.undo()
                guard let third = timeline.reserve(point: Point(50, 60), offset: 212_000),
                    let other = timeline.marker(for: third)
                else { throw ArchiveError.invalid }
                timeline.publish(third, other, finished: true)
                timeline.action(.init(.click, 213_000))
                if mode == "speech" { studio.key(.escape, true) }
                try await Task.sleep(for: .seconds(40))
                withExtendedLifetime(studio) { exit(3) }
            } catch {
                print("Recovery check failed", error)
                exit(1)
            }
        }
    }
#endif
