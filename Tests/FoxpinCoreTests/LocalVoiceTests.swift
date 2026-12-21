import AppKit
import Foundation
import FoxpinAudio
import FoxpinCore
import FoxpinMac
import Testing

/// Explicit optional smoke test. All ordinary tests remain offline and skip
/// model downloads. The French speech comes from macOS's built-in synthesizer.
struct LocalVoiceTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FOXPIN_TEST_LOCAL_VOICE"] == "1"))
    @MainActor func frenchLocalTake() async throws {
        let home = Product.home
        guard home.lastPathComponent.hasPrefix(".foxpin-voice."),
            ["/tmp", "/private/tmp"].contains(home.deletingLastPathComponent().resolvingSymlinksInPath().path),
            FileManager.default.fileExists(atPath: home.appendingPathComponent("4.aiff").path)
        else { throw ArchiveError.invalid }
        let current = Timeline(engine: .local)
        let fixture = try Acceptance.snapshot()
        var samples = [Float](repeating: 0, count: 8000)
        for marker in fixture.session.markers {
            let sound = try RecordingFile.load(home.appendingPathComponent("\(marker.number).aiff"))
            try #require(!sound.isEmpty)
            samples += sound
            let point = try #require(marker.screenPointPt)
            var ticket = try #require(current.reserve(point: point, offset: samples.count / 16))
            if let frame = marker.regionPt {
                ticket = try #require(current.region(ticket, box: frame, anchor: point))
            }
            var value = try #require(current.marker(for: ticket))
            value.app = marker.app
            value.ax = marker.ax
            value.web = marker.web
            value.assets = marker.assets
            try #require(current.publish(ticket, value, images: fixture.images[marker.number], finished: true))
            samples += [Float](repeating: 0, count: 4800)
        }
        let store = ArchiveStore(root: home)
        let pipeline = Finalizer(archive: store, compress: { try RecordingFile.compressed($0) })
        if !Parakeet.installed { try await Parakeet.download { _ in } }
        try #require(Parakeet.installed)
        let engine = Parakeet(automatic: false)
        async let warmup: Void = Parakeet.preload()
        let id = current.session.id
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let delivery = Delivery()
        try #require(delivery.begin(id))
        let start = Date()
        let result = await pipeline.stop(
            current, samples: samples, durationMs: samples.count / 16,
            engine: engine, keepAudio: true)
        await warmup
        guard case .archived(let saved) = result else { throw Reason.localModel }
        let aligned = Composer.align(saved.session)
        let words = saved.session.speech.flatMap { $0.words ?? [] }
        let duration = String(format: "%.2f", Double(samples.count) / 16000)
        let elapsed = String(format: "%.2f", Date().timeIntervalSince(start))
        print("Parakeet · \(duration) s audio · \(words.count) mots horodatés · \(elapsed) s traitement")
        print("Transcription locale · \(aligned.text)")
        #expect(saved.session.status == .complete)
        #expect(saved.session.transcript.localizedCaseInsensitiveContains("bouton"))
        #expect(saved.session.transcript.localizedCaseInsensitiveContains("style"))
        #expect(words.count > 10)
        #expect(aligned.placements.count == 4)
        #expect(aligned.placements.values.allSatisfy { $0 == .word || $0 == .pause })
        #expect(saved.session.markers.map(\.number) == [1, 2, 3, 4])
        #expect(saved.prompt.contains("PublishActions.vue:42:7"))
        #expect(delivery.finish(id, result: result) { Clipboard.write($0, to: board) } == true)
        let reader = try store.reader(id)
        #expect(try reader.prompt() == board.string(forType: .string))
        #expect(try reader.screenshot(2).width == 284)
        try Data(id.utf8).write(to: home.appendingPathComponent("session-id"))
    }

    /// Only after the packaged CLI has used the synthetic take. Never run on a user's cache.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FOXPIN_TEST_MODEL_REMOVAL"] == "1"))
    func removeLoadedParakeet() async throws {
        let home = Product.home.resolvingSymlinksInPath()
        guard home.lastPathComponent.hasPrefix(".foxpin-voice."),
            ["/tmp", "/private/tmp"].contains(home.deletingLastPathComponent().path),
            FileManager.default.fileExists(atPath: home.appendingPathComponent("words.json").path)
        else { throw ArchiveError.invalid }
        let id = try String(contentsOf: home.appendingPathComponent("session-id"), encoding: .utf8)
        let store = ArchiveStore(root: home)
        let prompt = try store.reader(id).prompt()
        try #require(Parakeet.installed)
        let samples = try RecordingFile.load(home.appendingPathComponent("1.aiff"))
        let engine = Parakeet(automatic: false)
        // This is a new process. Exercise an immediate stop with a cold runtime.
        async let warmup: Void = Parakeet.preload()
        let recognized = try await engine.recognize(samples[...])
        await warmup
        #expect(recognized.text.localizedCaseInsensitiveContains("bouton"))
        #expect(recognized.words?.isEmpty == false)
        try await Parakeet.removeModel()
        await Parakeet.preload()
        #expect(!Parakeet.hasFiles)
        await #expect(throws: Reason.localModel) { _ = try await engine.recognize(samples[...]) }
        #expect(try store.reader(id).prompt() == prompt)
        #expect(try store.reader(id).screenshot(2).width == 284)
    }
}
