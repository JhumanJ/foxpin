import Foundation
import Testing

@testable import FoxpinCore

struct AudioRetentionTests {
    private let day: TimeInterval = 86_400
    private let audio = Data("synthetic recording".utf8)

    @Test(arguments: [1, 3, 7])
    func onlyAudioExpiresAtTheChosenDeadline(days: Int) throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        var take = try Acceptance.snapshot()
        take.session.actions = [Navigation(.scroll, 300)]
        take.images[2]?.window = Acceptance.png(640, 480)
        let published = take.session.createdAt.addingTimeInterval(60)
        let saved = try store.save(take, audio: audio, audioRetention: days, now: published)
        let expiry = published.addingTimeInterval(Double(days) * day)
        let id = saved.session.id
        let directory = home.appendingPathComponent("sessions/\(id)")
        let recording = directory.appendingPathComponent("audio.m4a")
        let manifest = directory.appendingPathComponent("session.json")
        #expect(saved.session.audioExpiresAt == expiry)
        let initial = try Data(contentsOf: manifest)
        #expect(try store.prune(days: 14, now: expiry.addingTimeInterval(-1)) == 0)
        #expect(try Data(contentsOf: manifest) == initial)
        let before = try store.reader(id)
        #expect(try before.audioData(now: expiry.addingTimeInterval(-1)) == audio)
        #expect(throws: ArchiveError.unavailable) { try before.audioData(now: expiry) }
        let modes = before.captureModes()
        #expect(modes == [try before.marker(2).id: .window, try before.marker(4).id: .crop])
        let timeline = try Coding.encoder.encode(TimelineEntry.entries(saved.session))
        let detail = try Coding.encoder.encode(Detail(before.marker(2), sections: []))
        let files = ["prompt.md", "transcript.txt", "captures/2.png", "captures/2-window.png", "captures/4.png"]
        func payload() throws -> [Data] {
            try files.map { try Data(contentsOf: directory.appendingPathComponent($0)) }
        }
        let original = try payload()
        #expect(try store.prune(days: 14, now: expiry) == 0)
        #expect(!FileManager.default.fileExists(atPath: recording.path))
        let after = try store.reader(id)
        var expected = saved.session
        expected.audio = nil
        expected.audioExpiresAt = nil
        #expect(try store.recent() == [expected])
        #expect(after.session == expected)
        #expect(throws: ArchiveError.unavailable) { try after.audioData() }
        #expect(try payload() == original)
        #expect(try after.prompt() == saved.prompt)
        for operation in ["inspect", "timeline", "screenshot"] {
            #expect(saved.prompt.contains("foxpin \(operation) \(id)"))
        }
        #expect(try Coding.encoder.encode(TimelineEntry.entries(after.session)) == timeline)
        #expect(try Coding.encoder.encode(Detail(after.marker(2), sections: [])) == detail)
        #expect(after.captureModes() == modes)
        #expect(try after.screenshot(2, full: true).width == 640)
        #expect(try after.screenshot(4).height == 90)
        let permissions =
            try FileManager.default.attributesOfItem(atPath: manifest.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o600)
        #expect(try store.prune(days: 14, now: expiry) == 0)
        #expect(try store.prune(days: 14, now: published.addingTimeInterval(15 * day)) == 1)
        #expect(try store.recent().isEmpty)
    }

    @Test func oldRecordingWithoutDeadlineStaysUntilItsSessionExpires() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        let take = try Acceptance.snapshot()
        let now = take.session.createdAt
        let saved = try store.save(take, audio: audio, now: now)
        var legacy = saved.session
        legacy.appVersion = "1.0.3"
        legacy.audioExpiresAt = nil
        let file = home.appendingPathComponent("sessions/\(legacy.id)/session.json")
        let original = try Coding.encoder.encode(legacy)
        try original.write(to: file)
        #expect(try store.prune(days: 14, now: now.addingTimeInterval(10 * day)) == 0)
        #expect(try Data(contentsOf: file) == original)
        let reader = try store.reader(legacy.id)
        #expect(try reader.audioData() == audio)
        #expect(try reader.prompt() == saved.prompt)
        #expect(try store.prune(days: 14, now: now.addingTimeInterval(15 * day)) == 1)
    }

    @Test func invalidDeadlinesCannotTriggerCleanupOfRecoveryFiles() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        let take = try Acceptance.snapshot()
        let now = take.session.createdAt
        let saved = try store.save(take, audio: audio, audioRetention: 7, now: now)
        let folder = home.appendingPathComponent("sessions/\(saved.session.id)")
        let file = folder.appendingPathComponent("session.json")
        for status in [Session.Status.complete, .failed, .partial] {
            var bad = saved.session
            bad.status = status
            if status == .complete { bad.audio = nil }
            try Coding.encoder.encode(bad).write(to: file)
            #expect(throws: ArchiveError.invalid) { try store.reader(saved.session.id) }
            #expect(try store.prune(days: 14, now: now.addingTimeInterval(8 * day)) == 0)
            #expect(try Data(contentsOf: folder.appendingPathComponent("audio.m4a")) == audio)
        }
        try Coding.encoder.encode(saved.session).write(to: file)
        // A shorter history limit still removes the entire session first.
        #expect(try store.prune(days: 1, now: now.addingTimeInterval(2 * day)) == 1)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func interruptedExpiryRecoversWithoutRecomposingThePrompt() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        let take = try Acceptance.snapshot()
        let now = take.session.createdAt
        #expect(throws: ArchiveError.invalid) { try store.save(take, audio: audio, audioRetention: 0, now: now) }
        let saved = try store.save(take, audio: audio, now: now)
        let directory = home.appendingPathComponent("sessions/\(saved.session.id)")
        let manifest = directory.appendingPathComponent("session.json")
        let original = Data("Original, byte for byte.\n\n".utf8)
        try original.write(to: directory.appendingPathComponent("prompt.md"))
        var fields = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [String: Any])
        fields["promptSHA256"] = original.digest
        fields["futureField"] = "untouched"
        try JSONSerialization.data(withJSONObject: fields).write(to: manifest)
        // Simulate process exit between unlinking audio and replacing the manifest.
        try FileManager.default.removeItem(at: directory.appendingPathComponent("audio.m4a"))
        #expect(try store.prune(days: 7, now: now.addingTimeInterval(day)) == 0)
        let reader = try store.reader(saved.session.id)
        #expect(reader.session.audio == nil && reader.session.audioExpiresAt == nil)
        #expect(try Data(reader.prompt().utf8) == original)
        let updated = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [String: Any])
        #expect(updated["futureField"] as? String == "untouched")
    }

    @Test func noRetryWhenCleanupHasNotYetRun() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        let saved = try store.save(Acceptance.snapshot(), audio: audio, now: Date().addingTimeInterval(-2 * day))
        let service = Finalizer(archive: store, compress: { _ in Data() })
        await #expect(throws: ArchiveError.unavailable) {
            try await service.retry(
                saved.session.id, engine: Recovery(), keepAudio: true,
                decompress: { _ in
                    Issue.record("Expired audio opened")
                    return []
                })
        }
        #expect(try store.reader(saved.session.id).prompt() == saved.prompt)
    }

    @Test func inaccessibleRecordingDoesNotBlockAnotherExpiry() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        let older = try Acceptance.snapshot()
        let now = older.session.createdAt
        let saved = try store.save(older, audio: audio, now: now)
        var newer = Session(engine: .local, now: now.addingTimeInterval(30))
        newer.durationMs = 100
        newer.finish([SpeechSpan(0, 100, text: "Alternative.")])
        try store.save(Snapshot(newer), audio: audio, now: now)
        let file = home.appendingPathComponent("sessions/\(newer.id)/audio.m4a")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        #expect(throws: ArchiveError.invalid) { try store.prune(now: now.addingTimeInterval(day)) }
        #expect(try store.reader(saved.session.id).session.audio == nil)
        #expect(try store.reader(newer.id).prompt().contains("Alternative."))
    }

    private struct Recovery: TranscriptionEngine {
        let precision = Precision.text
        func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
            #expect(pcm.count == 16_000)
            return SpeechResult("Suite.")
        }
    }

    @Test(arguments: [Session.Status.partial, .failed])
    func recoveryAudioIsRetainedUntilRetrySucceeds(status: Session.Status) async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        let data = audio
        let service = Finalizer(archive: store, compress: { _ in data })
        let start = Date().addingTimeInterval(-2 * day)
        var session = Session(engine: .local, now: start)
        session.durationMs = 2000
        session.markers = [Marker(number: 3, offsetMs: 1200, point: Point(100, 100))]
        let initial = status == .partial ? [SpeechSpan(0, 1000, text: "Début.")] : []
        session.finish(initial + [SpeechSpan(1000, 2000, failure: .network)])
        let samples = [Float](repeating: 0.1, count: 32_000)
        let snapshot = Snapshot(session, images: [3: ImagePair(crop: Acceptance.png())])
        let archived = await service.persist(snapshot, samples: samples, keepAudio: false, replacing: false)
        guard case .archived(let saved) = archived else {
            Issue.record("Missing recovery archive")
            return
        }
        #expect(saved.session.status == status)
        #expect(saved.session.audioExpiresAt == nil)
        let id = session.id
        #expect(try store.prune(days: 14, now: start.addingTimeInterval(1.5 * day)) == 0)
        #expect(try store.reader(id).audioData() == audio)
        let windowStart = Date().addingTimeInterval(3 * day - 1)
        let retried = try await service.retry(
            id, engine: Recovery(), keepAudio: true, audioRetention: 3, dictation: .fr, metadata: .en,
            decompress: { _ in samples })
        guard case .archived(let recovered) = retried else {
            Issue.record("Missing completed archive")
            return
        }
        let updated = recovered.session
        let expiry = try #require(updated.audioExpiresAt)
        #expect(expiry >= windowStart && expiry <= Date().addingTimeInterval(3 * day))
        #expect(updated.id == id && updated.createdAt == saved.session.createdAt)
        #expect(updated.status == .complete && updated.dictationLanguage == .fr && updated.metadataLanguage == .en)
        #expect(updated.transcript == (status == .partial ? "Début. Suite." : "Suite."))
        #expect(try store.recent() == [updated])
        #expect(try store.reader(id).audioData() == audio)
        #expect(try store.prune(days: 14, now: expiry) == 0)
        let final = try store.reader(id)
        #expect(final.session.audio == nil && final.session.audioExpiresAt == nil)
        #expect(try final.prompt() == recovered.prompt)
        #expect(try final.screenshot(3).width == 284)
        #expect(try final.marker(3).id == session.markers.first?.id)
        await #expect(throws: ArchiveError.unavailable) {
            try await service.retry(id, engine: Recovery(), keepAudio: true, decompress: { _ in samples })
        }
    }
}
