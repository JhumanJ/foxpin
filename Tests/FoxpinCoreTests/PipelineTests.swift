import AppKit
import Foundation
import FoxpinAudio
import FoxpinCore
import FoxpinMac
import Testing

/// A repeatable recording with one real cut. Only the recognizer and system hits are replaced.
private actor TakeEngine: TranscriptionEngine {
    nonisolated let precision = Precision.text
    private let failure: Int?
    private(set) var calls: [Int] = []

    init(failure: Int? = nil) { self.failure = failure }
    func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
        let n = Int(((pcm.max() ?? 0) * 10).rounded())
        calls.append(n)
        if n == failure { throw Reason.network }
        return SpeechResult(n == 1 ? "Ce bouton-là," : "finalement garde-le.")
    }
}

@MainActor
struct PipelineTests {
    var recording: [Float] {
        Array(repeating: 0.1, count: 19_200) + Array(repeating: 0, count: 6400) + Array(repeating: 0.2, count: 22_400)
    }

    private func pipeline(_ folder: URL) -> Finalizer {
        Finalizer(archive: ArchiveStore(root: folder), compress: { try RecordingFile.compressed($0) })
    }

    @Test func stopRetryRecopy() async throws {
        let folder = try makeTemp()
        defer { try? FileManager.default.removeItem(at: folder) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("travail précédent", forType: .string)
        let before = board.changeCount
        let recorder = Timeline(engine: .openAI, navigation: true)
        let finalizer = pipeline(folder)
        let delivery = Delivery()
        let id = recorder.session.id
        #expect(delivery.begin(id))
        #expect(!delivery.begin(id))
        let first = try #require(recorder.reserve(point: Point(708, 268), offset: 1400))
        var target = try #require(recorder.marker(for: first))
        target.app = Application("Google Chrome", "com.google.Chrome")
        target.ax = AXTarget("AXButton", label: "Publier")
        target.web = Acceptance.sample().markers[0].web
        #expect(recorder.publish(first, target, finished: true))
        let removed = try #require(recorder.reserve(point: Point(799, 270), offset: 1400))
        #expect(recorder.undo() == removed.number)
        for t in 0..<30 { recorder.action(.init(.click, 1500 + t * 30)) }
        let last = try #require(recorder.reserve(point: Point(25, 41), offset: 2990))
        var native = try #require(recorder.marker(for: last))
        native.app = Application("Finder", "com.apple.finder")
        native.ax = AXTarget("AXButton", label: "Partager")
        let bytes = Acceptance.png(112, 60)
        let pending = Task { @MainActor in
            try await Task.sleep(for: .milliseconds(20))
            return recorder.publish(last, native, images: ImagePair(crop: bytes), finished: true)
        }
        let offline = TakeEngine(failure: 2)
        let partial = await finalizer.stop(
            recorder, samples: recording, durationMs: 3000, engine: offline, keepAudio: false)
        #expect(try await pending.value)
        #expect(await offline.calls.sorted() == [1, 2])
        guard case .archived(let saved) = partial else {
            Issue.record("Missing recovery archive")
            return
        }
        #expect(saved.session.audio == "audio.m4a")
        #expect(saved.session.status == .partial)
        #expect(saved.session.markers.map(\.number) == [1, 3])
        #expect(saved.session.actions.count == 30)
        #expect(!saved.prompt.contains("00:01.400") && saved.prompt.contains("⟦"))
        #expect(saved.session.speech.last?.startMs == 1400 && saved.session.speech.last?.endMs == 3000)
        #expect(saved.session.audioExpiresAt == nil)
        #expect(saved.prompt.contains("PublishActions.vue:42:7"))
        #expect(!saved.prompt.contains("[#2]"))
        #expect(!recorder.publish(last, native, finished: true))
        #expect(delivery.finish(id, result: partial) { Clipboard.write($0, to: board) } == true)
        #expect(board.changeCount == before + 1)
        #expect(board.string(forType: .string) == saved.prompt)
        let retry = TakeEngine()
        #expect(delivery.begin(id))
        let complete = try await finalizer.retry(
            id, engine: retry, keepAudio: false, decompress: { try RecordingFile.decode($0) })
        #expect(await retry.calls == [2])
        let reader = try finalizer.archive.reader(id)
        #expect(reader.session.transcript == "Ce bouton-là, finalement garde-le.")
        #expect(reader.session.markers.map(\.id) == [first.marker, last.marker])
        #expect(reader.session.markers.map(\.offsetMs) == [1400, 2990])
        #expect(try reader.marker(1).web?.components?.last?.name == "BaseButton")
        #expect(try reader.cropData(3) == bytes)
        #expect(throws: ArchiveError.marker) { try reader.screenshot(2) }
        #expect(reader.session.audio == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("sessions/\(id)/audio.m4a").path))
        #expect(
            delivery.finish(UUID().key, result: complete) { _ in
                Issue.record("Foreign take")
                return true
            } == nil)
        #expect(delivery.finish(id, result: complete) { Clipboard.write($0, to: board) } == true)
        let after = board.changeCount
        #expect(delivery.finish(id, result: complete) { Clipboard.write($0, to: board) } == nil)
        #expect(board.changeCount == after)
        let exact = try reader.prompt()
        #expect(exact.contains("Ce bouton-là, [#1] finalement garde-le. [#3]"))
        #expect(board.string(forType: .string) == exact)
        board.clearContents()
        #expect(Clipboard.write(try finalizer.archive.reader(id).prompt(), to: board))
        #expect(board.string(forType: .string)?.utf8.elementsEqual(exact.utf8) == true)
    }

    @Test func successfulTakeSurvivesFailedRetranscription() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let finalizer = pipeline(home)
        let t = Timeline(engine: .openAI)
        let first = await finalizer.stop(t, samples: recording, durationMs: 3000, engine: TakeEngine(), keepAudio: true)
        guard case .archived(let saved) = first else {
            Issue.record("Archive expected")
            return
        }
        let oldAudio = try finalizer.archive.reader(t.session.id).audioData()
        await #expect(throws: Reason.network) {
            try await finalizer.retry(
                t.session.id, engine: TakeEngine(failure: 2), keepAudio: false,
                decompress: { try RecordingFile.decode($0) })
        }
        let stillValid = try finalizer.archive.reader(t.session.id)
        #expect(try stillValid.prompt() == saved.prompt)
        #expect(try stillValid.audioData() == oldAudio)
        #expect(stillValid.session.status == .complete)
        let delivery = Delivery()
        #expect(delivery.begin(saved.session.id))
        #expect(delivery.finish(saved.session.id, result: first) { _ in false } == false)
        #expect(delivery.finish(saved.session.id, result: first) { _ in true } == nil)
    }

    @Test(arguments: [Float.zero, 0.0004])
    func quietRecordingsSurviveAndCanBeRetried(_ signal: Float) async throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(at: root) }
        let finalizer = pipeline(root)
        let engine = TakeEngine()
        let take = Timeline(engine: .openAI)
        let samples = Array(repeating: signal, count: 64000)
        let delivery = Delivery()
        #expect(delivery.begin(take.session.id))
        let result = await finalizer.stop(take, samples: samples, durationMs: 4000, engine: engine, keepAudio: false)
        guard case .archived(let saved) = result else {
            Issue.record("A quiet microphone is still a recording")
            return
        }
        #expect(saved.session.speechFailure == .noSpeech && saved.session.status == .failed)
        #expect(saved.session.transcript.isEmpty && !saved.prompt.isEmpty && saved.session.audioExpiresAt == nil)
        #expect(await engine.calls.isEmpty)
        let reader = try finalizer.archive.reader(take.session.id)
        #expect(try RecordingFile.decode(reader.audioData()).count == samples.count)
        var copied = ""
        #expect(
            delivery.finish(take.session.id, result: result) {
                copied = $0
                return true
            } == true)
        #expect(copied == saved.prompt)
        let duplicate = await finalizer.stop(take, samples: samples, durationMs: 4000, engine: engine, keepAudio: false)
        guard case .duplicate = duplicate else {
            Issue.record("Second stop must be ignored")
            return
        }
        #expect(try finalizer.archive.recent().count == 1)
        let retried = try await finalizer.retry(
            take.session.id, engine: engine, keepAudio: false, decompress: { try RecordingFile.decode($0) })
        guard case .archived(let recovered) = retried else {
            Issue.record("Explicit retry failed")
            return
        }
        #expect(await engine.calls == [0])
        #expect(recovered.session.status == .complete && recovered.session.audio == nil)
    }

    @Test func explicitRetryOfCrashRecoveryKeepsPartialSpeechAndQuietIntervals() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let service = pipeline(home)
        var crash = Session(engine: .openAI)
        crash.durationMs = 601_000
        crash.warnings = [.audioInterrupted]
        crash.finish([])
        try service.archive.save(Snapshot(crash), audio: Data([1]))
        let engine = TakeEngine(failure: 2)
        let result = try await service.retry(crash.id, engine: engine, keepAudio: false) { _ in
            var audio = [Float](repeating: 0.0001, count: 601_000 * 16)
            audio[600_000 * 16] = 0.2
            return audio
        }
        guard case .archived(let saved) = result else {
            Issue.record("Partial recovery lost")
            return
        }
        #expect(await engine.calls.sorted() == [0, 2])
        #expect(saved.session.speech.map(\.startMs) == [0, 600_000])
        #expect(saved.session.transcript == "finalement garde-le.")
        #expect(saved.session.status == .partial && saved.session.audio != nil)
        #expect(saved.session.speechFailure == .network)
    }

    @Test func interruptionKeepsAudioAndCopiesWhatIsAvailable() async throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(at: root) }
        let finalizer = pipeline(root)
        let engine = TakeEngine()
        let interrupted = Timeline(engine: .openAI)
        let c = await finalizer.stop(
            interrupted, samples: recording, durationMs: 3000, engine: engine,
            keepAudio: false, interrupted: true)
        guard case .archived(let saved) = c else {
            Issue.record("No interrupted take")
            return
        }
        #expect(saved.session.canCopyAutomatically)
        #expect(saved.prompt.contains("Prise interrompue"))
        #expect(saved.session.audio != nil)
        let d = try await finalizer.retry(
            interrupted.session.id, engine: engine, keepAudio: false, decompress: { try RecordingFile.decode($0) })
        guard case .archived(let recovered) = d else {
            Issue.record("Retry lost")
            return
        }
        #expect(recovered.session.canCopyAutomatically)
    }

    @Test func saveFailureRetainsAnIndependentFallback() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let blocked = home.appendingPathComponent("not a folder")
        try Data([1]).write(to: blocked)
        let finalizer = pipeline(blocked)
        let t = Timeline(engine: .none)
        let ticket = try #require(t.reserve(point: Point(125, 200), offset: 340))
        var target = try #require(t.marker(for: ticket))
        target.app = Application("Finder", "com.apple.finder")
        target.ax = AXTarget("AXButton", label: "Partager")
        #expect(t.publish(ticket, target, images: ImagePair(crop: Acceptance.png()), finished: true))
        let result = await finalizer.stop(t, samples: [], durationMs: 375, engine: nil, keepAudio: false)
        guard case .unsaved(let snapshot, let samples, let replacing) = result else {
            Issue.record("No backup")
            return
        }
        #expect(!replacing)
        let backup = Composer.emergency(snapshot.session)
        #expect(backup.contains("Partager"))
        let delivery = Delivery()
        #expect(delivery.begin(t.session.id))
        #expect(delivery.finish(t.session.id, result: result) { $0 == backup } == true)
        #expect(delivery.finish(t.session.id, result: result) { _ in true } == nil)
        for unavailable in [t.session.id, "foxpin inspect", "screenshot", "📷"] {
            #expect(!backup.contains(unavailable))
        }
        let restored = await pipeline(home).persist(snapshot, samples: samples, keepAudio: false, replacing: replacing)
        guard case .archived(let saved) = restored else {
            Issue.record("Retry did not save")
            return
        }
        #expect(saved.session.id == t.session.id)
        #expect(saved.prompt.contains("📷"))
    }
}

private actor BlockedEngine: TranscriptionEngine {
    nonisolated let precision = Precision.text
    private(set) var started = false
    func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
        started = true
        try await Task.sleep(for: .seconds(2))
        return SpeechResult("Ne doit jamais être copié")
    }
}

extension PipelineTests {
    @Test func cancelledUploadCanBeRetried() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let service = pipeline(home)
        let engine = BlockedEngine()
        let t = Timeline(engine: .openAI)
        let task = Task {
            await service.stop(t, samples: recording, durationMs: 3000, engine: engine, keepAudio: false)
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        while !(await engine.started) && ContinuousClock.now < deadline { await Task.yield() }
        task.cancel()
        let result = await task.value
        guard case .archived(let saved) = result else {
            Issue.record("Voice lost")
            return
        }
        #expect(saved.session.speech.first?.failure == .cancelled)
        #expect(saved.session.canCopyAutomatically)
        #expect(saved.session.audio == "audio.m4a")
        let retry = try await service.retry(
            t.session.id, engine: TakeEngine(), keepAudio: false,
            decompress: { try RecordingFile.decode($0) })
        guard case .archived(let recovered) = retry else {
            Issue.record("Recovery lost")
            return
        }
        #expect(recovered.session.canCopyAutomatically)
        #expect(recovered.session.audio == nil)
    }

    @Test func passiveActivityAloneCannotReplaceClipboard() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let t = Timeline(engine: .none, navigation: true)
        t.action(.init(.click, 40))
        t.action(.init(.scroll, 50))
        t.action(.init(.scroll, 80))
        t.action(.init(.switchApp, 90, app: "Finder"))
        t.action(.init(.page, 95, page: "https://example.org/demo"))
        t.action(.init(.modal, 100, role: "AXDialog", page: "https://example.org/demo"))
        let result = await pipeline(home).stop(t, samples: [], durationMs: 110, engine: nil, keepAudio: false)
        guard case .empty = result else {
            Issue.record("Automatic text for passive activity")
            return
        }
        #expect(try ArchiveStore(root: home).recent().isEmpty)
    }
}

/// The first interval waits until the second result is durably observable.
private actor OutOfOrderSpeech: TranscriptionEngine {
    nonisolated let precision = Precision.text
    private(set) var sealed: Snapshot?
    private(set) var states: [[SpeechSpan]] = []

    func save(_ snapshot: Snapshot) {
        #expect(sealed == nil && states.isEmpty)
        sealed = snapshot
    }
    func save(_ spans: [SpeechSpan]) {
        #expect(sealed != nil)
        states.append(spans)
    }

    func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
        guard sealed != nil, !states.isEmpty else { throw Reason.invalidResponse }
        if pcm.startIndex == 0 {
            let deadline = ContinuousClock.now.advanced(by: .seconds(2))
            while states.count < 2 && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            return SpeechResult("Début.")
        }
        return SpeechResult("Fin.")
    }
}

extension PipelineTests {
    @Test func crashDuringTranscriptionRetriesOnlyTheUnfinishedInterval() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let take = Timeline(engine: .openAI)
        let ticket = try #require(take.reserve(point: Point(100, 40), offset: 1400))
        let marker = try #require(take.marker(for: ticket))
        #expect(take.publish(ticket, marker, finished: true))
        let service = pipeline(home)
        let engine = OutOfOrderSpeech()
        let completed = await service.stop(
            take, samples: recording, durationMs: 3000, engine: engine, keepAudio: false,
            sealed: { await engine.save($0) }, progress: { await engine.save($0) })
        guard case .archived(let saved) = completed else {
            Issue.record("Complete recording not saved")
            return
        }
        let states = await engine.states
        try #require(states.count == 3)
        #expect(
            states[0] == [
                SpeechSpan(0, 1400, failure: .audioInterrupted), SpeechSpan(1400, 3000, failure: .audioInterrupted),
            ])
        #expect(
            states[1] == [
                SpeechSpan(0, 1400, failure: .audioInterrupted), SpeechSpan(1400, 3000, text: "Fin."),
            ])
        #expect(states[2] == saved.session.speech)
        #expect(saved.session.transcript == "Début. Fin." && saved.session.status == .complete)

        // Recreate exactly the archive recoverable between the two replies.
        let restored = pipeline(home.appendingPathComponent("after-crash"))
        var interrupted = try #require(await engine.sealed)
        interrupted.session.finish(states[1])
        try restored.archive.save(interrupted, audio: RecordingFile.compressed(recording))
        let retry = TakeEngine()
        let result = try await restored.retry(
            take.session.id, engine: retry, keepAudio: false, decompress: { try RecordingFile.decode($0) })
        guard case .archived(let resumed) = result else {
            Issue.record("Missing archive after retry")
            return
        }
        #expect(await retry.calls == [1])
        #expect(resumed.session.speech.last == states[1].last)
        #expect(resumed.session.markers.map(\.id) == [ticket.marker])
        #expect(resumed.session.transcript == "Ce bouton-là, Fin.")
        #expect(resumed.session.status == .complete && resumed.session.audio == nil)
    }
}
