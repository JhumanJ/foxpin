import Foundation
import Testing
import os

@testable import FoxpinAudio
@testable import FoxpinCore

/// Only synthetic files under a fresh temporary root. No network or Core ML compilation.
struct ParakeetCacheTests {
    private func write(_ file: URL) throws {
        try ArchiveStore.ensurePrivate(file.deletingLastPathComponent())
        try Data([42]).write(to: file)
    }

    private func completeLayout(_ cache: ParakeetCache) throws {
        for name in ["Preprocessor", "Encoder", "Decoder", "JointDecisionv3"] {
            try write(cache.directory.appendingPathComponent("\(name).mlmodelc/coremldata.bin"))
        }
        try write(cache.directory.appendingPathComponent("parakeet_vocab.json"))
    }

    @Test func preloadAndImmediateStopShareOneModelUntilRemoval() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let cache = ParakeetCache(root: home)
        let loads = OSAllocatedUnfairLock(initialState: 0)
        let runtime = Parakeet.Runtime(cache: cache) { directory in
            #expect(directory == cache.directory)
            loads.withLock { $0 += 1 }
            return .init()
        }

        await runtime.preload()
        #expect(!FileManager.default.fileExists(atPath: cache.parent.path))
        try cache.prepare()
        try cache.beginTransfer()
        try completeLayout(cache)
        await runtime.preload()
        #expect(loads.withLock { $0 } == 0)
        try cache.didValidate()

        async let warmup: Void = runtime.preload()
        async let stop = runtime.withInstalled { ObjectIdentifier($0) }
        let (_, active) = try await (warmup, stop)
        let reused = try await runtime.withInstalled { ObjectIdentifier($0) }
        #expect(active == reused)
        #expect(loads.withLock { $0 } == 1)

        try await cache.remove { await runtime.unload() }
        await runtime.preload()
        await #expect(throws: Reason.localModel) { try await runtime.withInstalled { _ in } }
        #expect(cache.state == .missing)
        #expect(loads.withLock { $0 } == 1)
        try completeLayout(cache)
        await runtime.preload()
        #expect(loads.withLock { $0 } == 2)
    }

    @Test func failedPreloadDoesNotHideAnErrorAtStop() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let cache = ParakeetCache(root: home)
        try completeLayout(cache)
        let loads = OSAllocatedUnfairLock(initialState: 0)
        let runtime = Parakeet.Runtime(cache: cache) { _ in
            loads.withLock { $0 += 1 }
            throw Reason.localModel
        }
        await runtime.preload()
        #expect(loads.withLock { $0 } == 1)
        await #expect(throws: Reason.localModel) { try await runtime.withInstalled { _ in } }
        #expect(loads.withLock { $0 } == 2)
    }

    @Test func removingPartialFilesPreservesArchivesAndOtherModels() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let cache = ParakeetCache(root: home)
        #expect(cache.directory.path == home.appendingPathComponent("models/parakeet-ultra").path)
        #expect(cache.state == .missing)
        try await cache.remove {}

        let store = ArchiveStore(root: home)
        let saved = try store.save(Acceptance.snapshot(), audio: Data([17]))
        let sibling = home.appendingPathComponent("models/parakeet-ultra-coreml/keep")
        try write(sibling)
        let partial = cache.directory.appendingPathComponent("Encoder.mlmodelc/weights/weight.bin.partial")
        try write(partial)
        try write(partial.appendingPathExtension("etag"))
        #expect(cache.state == .partial)
        try await cache.remove {}
        #expect(cache.state == .missing)
        #expect(!FileManager.default.fileExists(atPath: cache.directory.path))
        try await cache.remove {}
        #expect(try Data(contentsOf: sibling) == Data([42]))
        let reader = try store.reader(saved.session.id)
        #expect(try reader.prompt() == saved.prompt)
        #expect(try reader.audioData() == Data([17]))
    }

    @Test func aPartialWeightOrMissingCoreMLFileIsNotAnInstallation() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let cache = ParakeetCache(root: home)
        try completeLayout(cache)
        #expect(cache.state == .installed)
        let partial = cache.directory.appendingPathComponent("Encoder.mlmodelc/weights/weight.bin.partial")
        try write(partial)
        #expect(cache.state == .partial)
        try FileManager.default.removeItem(at: partial)
        #expect(cache.state == .installed)
        try FileManager.default.removeItem(
            at: cache.directory.appendingPathComponent("Decoder.mlmodelc/coremldata.bin"))
        #expect(cache.state == .partial)
    }

    @Test func cancelledTransfersNeverExposeAnUnverifiedModel() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let cache = ParakeetCache(root: home)
        try cache.prepare()
        try cache.beginTransfer()
        cache.discardEmptyTransfer()
        #expect(cache.state == .missing)

        try cache.beginTransfer()
        try completeLayout(cache)
        cache.discardEmptyTransfer()
        let reopened = ParakeetCache(root: home)
        #expect(reopened.complete)
        #expect(reopened.state == .partial)
        try reopened.beginTransfer()
        try reopened.didValidate()
        #expect(cache.state == .installed)
    }

    private actor ReleaseProbe {
        private(set) var count = 0
        func unload() { count += 1 }
    }

    @Test(arguments: [true, false])
    func deletionRefusesABusyModelAndReleasesItBeforeRemovingFiles(exclusive: Bool) async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let cache = ParakeetCache(root: home)
        let other = ParakeetCache(root: home)
        let probe = ReleaseProbe()
        try completeLayout(cache)
        try await cache.withLock(exclusive: exclusive) {
            await #expect(throws: Reason.busy) {
                try await other.remove { await probe.unload() }
            }
            #expect(await probe.count == 0)
            #expect(other.state == .installed)
        }
        try await other.remove {
            #expect(cache.state == .installed)
            await probe.unload()
        }
        #expect(await probe.count == 1)
        #expect(cache.state == .missing)
        try completeLayout(cache)
        #expect(cache.state == .installed)
    }

    @Test(arguments: ["home", "models", "model"])
    func refusesSymlinkAtEveryCacheBoundary(boundary: String) async throws {
        let temporary = try makeTemp()
        defer { try? FileManager.default.removeItem(at: temporary) }
        let home = temporary.appendingPathComponent("home")
        let cache = ParakeetCache(root: home)
        try completeLayout(cache)
        let link =
            boundary == "home" ? home : boundary == "models" ? home.appendingPathComponent("models") : cache.directory
        let real = temporary.appendingPathComponent("elsewhere")
        let manager = FileManager.default
        try manager.moveItem(at: link, to: real)
        try manager.createSymbolicLink(at: link, withDestinationURL: real)
        #expect(cache.state == .missing)
        await #expect(throws: ArchiveError.invalid) { try await cache.remove() }
        #expect(try manager.destinationOfSymbolicLink(atPath: link.path) == real.path)
        #expect(try Data(contentsOf: cache.directory.appendingPathComponent("parakeet_vocab.json")) == Data([42]))
    }

    @Test func nestedSymlinkDoesNotDeleteItsTarget() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let cache = ParakeetCache(root: home)
        let outside = home.appendingPathComponent("unrelated/keep")
        try write(outside)
        try completeLayout(cache)
        try FileManager.default.createSymbolicLink(
            at: cache.directory.appendingPathComponent("Encoder.mlmodelc/weights"),
            withDestinationURL: outside.deletingLastPathComponent())
        try await cache.remove {}
        #expect(cache.state == .missing)
        #expect(try Data(contentsOf: outside) == Data([42]))
    }
}
