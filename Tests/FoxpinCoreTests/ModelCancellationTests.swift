import Foundation
import FoxpinAudio
import FoxpinCore
import Testing

/// Run only via scripts/test-model-cancellation.py with a private, loopback-only registry.
struct ModelCancellationTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FOXPIN_TEST_MODEL_PORT"] != nil))
    func cancelAndResumeParakeet() async throws {
        let home = Product.home.resolvingSymlinksInPath()
        let env = ProcessInfo.processInfo.environment
        guard let port = UInt16(env["FOXPIN_TEST_MODEL_PORT"] ?? ""), port > 0,
            env["REGISTRY_URL"] == "http://127.0.0.1:\(port)",
            ["HF_TOKEN", "HUGGING_FACE_HUB_TOKEN", "HUGGINGFACEHUB_API_TOKEN"].allSatisfy({ env[$0] == nil }),
            home.lastPathComponent.hasPrefix(".foxpin-model."),
            ["/tmp", "/private/tmp"].contains(home.deletingLastPathComponent().path),
            try FileManager.default.contentsOfDirectory(atPath: home.path).isEmpty
        else { throw ArchiveError.invalid }
        let models = home.appendingPathComponent("models")
        try ArchiveStore.ensurePrivate(models)
        let other = models.appendingPathComponent("another-model")
        try Data([42]).write(to: other)

        let listing = Task { try await Parakeet.download { _ in } }
        let signal = home.appendingPathComponent("listing")
        for _ in 0..<250 {
            if FileManager.default.fileExists(atPath: signal.path) { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        listing.cancel()
        await #expect(throws: CancellationError.self) { try await listing.value }
        try #require(!Parakeet.hasFiles)

        for _ in 0..<2 {
            let (events, sink) = AsyncStream<Double>.makeStream(bufferingPolicy: .bufferingNewest(1))
            let task = Task {
                defer { sink.finish() }
                try await Parakeet.download { update in
                    if case .transfer(let fraction) = update, fraction > 0 { sink.yield(fraction) }
                }
            }
            // FluidAudio reports byte progress only after writing it to the partial file.
            var iterator = events.makeAsyncIterator()
            let fraction = await iterator.next()
            task.cancel()
            do {
                try await task.value
                Issue.record("Le transfert s’est terminé malgré l’annulation")
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            }
            try #require(fraction != nil)
            try #require(Parakeet.hasFiles)
            #expect(!Parakeet.installed)
        }
        try await Parakeet.removeModel()
        #expect(!Parakeet.hasFiles)
        #expect(!Parakeet.installed)
        #expect(try Data(contentsOf: other) == Data([42]))
        #expect(try FileManager.default.contentsOfDirectory(atPath: models.path) == [other.lastPathComponent])
    }
}
