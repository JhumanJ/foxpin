import Darwin
import Foundation
import FoxpinAudio
import FoxpinCore
import Testing

struct RecordingBackupTests {
    private func draft(_ root: URL, _ session: Session) -> URL {
        root.appendingPathComponent("recovery/\(session.id).pcm")
    }

    /// Simulate process exit without calling discard.
    private func leaveDraft(_ root: URL, _ session: Session, _ samples: [Float]) throws {
        let writer = try RecordingBackup(root: root, session: session)
        try writer.append(samples[...])
    }

    @Test func sevenMinutesSurviveAnUncleanExitAndStayRetryable() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        var take = Session(engine: .openAI, now: Date(timeIntervalSince1970: 1_798_000_000))
        take.dictationLanguage = .technical
        take.metadataLanguage = .en
        take.transcript = "foreign-text"
        take.actions = [.init(.switchApp, 20, app: "private-name")]
        let url = draft(home, take)
        let chunk = [Float](repeating: 0.125, count: 60 * 16_000)
        do {
            let writer = try RecordingBackup(root: home, session: take)
            for _ in 0..<7 { try writer.append(chunk[...]) }
            let fm = FileManager.default
            let folder = try fm.attributesOfItem(atPath: url.deletingLastPathComponent().path)
            let file = try fm.attributesOfItem(atPath: url.path)
            #expect(folder[.posixPermissions] as? Int == 0o700)
            #expect(file[.posixPermissions] as? Int == 0o600)
            let input = try FileHandle(forReadingFrom: url)
            defer { try? input.close() }
            let header = String(decoding: try input.read(upToCount: 512) ?? Data(), as: UTF8.self)
            #expect(!header.contains("foreign-text") && !header.contains("private-name"))
            #expect(try RecordingBackup.recover(in: store) { _ in throw Reason.unavailable }.isEmpty)
            #expect(try store.recent().isEmpty)
            // Ensure the journal is still live during the recovery check.
            try writer.append([])
        }
        let restored = try RecordingBackup.recover(in: store) { pcm in
            #expect(pcm.count == 7 * chunk.count)
            #expect(pcm.first == 0.125 && pcm.last == 0.125)
            return try RecordingFile.compressed(pcm)
        }
        #expect(restored.count == 1)
        let entry = try store.reader(take.id)
        let session = entry.session
        #expect(session.durationMs == 420_000 && session.createdAt == take.createdAt)
        let recovered = try #require(session.recoveredAt)
        #expect(session.expiresAt(after: 1) == recovered.addingTimeInterval(86_400))
        #expect(try store.prune(now: recovered.addingTimeInterval(86_399)) == 0)
        #expect(session.engine == .openAI && session.status == .failed)
        #expect(session.dictationLanguage == .technical && session.metadataLanguage == .en)
        #expect(session.transcript.isEmpty && session.actions.isEmpty && session.markers.isEmpty)
        #expect(session.warnings == [.audioInterrupted])
        #expect(session.audioExpiresAt == nil && session.audio == "audio.m4a")
        #expect(try entry.prompt() == restored.first?.prompt)
        let decoded = try RecordingFile.decode(entry.audioData())
        #expect(decoded.count == 7 * chunk.count)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try RecordingBackup.recover(in: store) { _ in throw Reason.unavailable }.isEmpty)
    }

    @Test func partialFrameAndFailedRecoveryPreserveTheEntirePrefix() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        let take = Session(engine: .local)
        let url = draft(home, take)
        let samples: [Float] = [0.02, 0.1, 0.125, -0.75]
        try leaveDraft(home, take, samples)
        let tail = try FileHandle(forWritingTo: url)
        try tail.seekToEnd()
        try tail.write(contentsOf: [UInt8(1), 2, 3])
        try tail.close()
        let bytes = try Data(contentsOf: url)
        let other = Session(engine: .openAI)
        try leaveDraft(home, other, [0.2])
        #expect(throws: Reason.unavailable) {
            try RecordingBackup.recover(in: store) { pcm in
                if pcm == samples { throw Reason.unavailable }
                return Data([0xA1])
            }
        }
        #expect(try Data(contentsOf: url) == bytes)
        #expect(try store.recent().map(\.id) == [other.id])
        let recovered = try RecordingBackup.recover(in: store) { pcm in
            #expect(pcm == samples)
            return Data([0xB2])
        }
        #expect(recovered.count == 1 && recovered.first?.session.engine == .local)
        #expect(try store.reader(take.id).audioData() == Data([0xB2]))
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func publicationWinsAndExplicitDiscardPreventsResurrection() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        var published = Session(engine: .local)
        #expect(try RecordingBackup.recover(in: store) { _ in throw Reason.unavailable }.isEmpty)
        try leaveDraft(home, published, [0.1])
        published.durationMs = 100
        published.finish([SpeechSpan(0, 100, text: "Déjà publié")])
        let saved = try store.save(Snapshot(published))
        #expect(throws: ArchiveError.conflict) { try store.delete(published.id) }
        let discarded = Session(engine: .openAI)
        let writer = try RecordingBackup(root: home, session: discarded)
        try writer.append([0.2])
        #expect(throws: ArchiveError.conflict) { try RecordingBackup(root: home, session: discarded) }
        try writer.discard()
        try leaveDraft(home, Session(engine: .local), [])
        #expect(try RecordingBackup.recover(in: store) { _ in throw Reason.unavailable }.isEmpty)
        #expect(try store.reader(published.id).prompt() == saved.prompt)
        #expect(try store.reader(published.id).session.audio == nil)
        #expect(try store.recent().count == 1)
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent("recovery").path).isEmpty)
    }

    @Test func ignoreForeignUnsafeAndMismatchedFiles() throws {
        let fm = FileManager.default
        let home = try makeTemp()
        defer { try? fm.removeItem(at: home) }
        let folder = home.appendingPathComponent("recovery")
        let foreignDirectory = home.appendingPathComponent("elsewhere")
        try ArchiveStore.ensurePrivate(foreignDirectory)
        try fm.createSymbolicLink(at: folder, withDestinationURL: foreignDirectory)
        #expect(throws: ArchiveError.invalid) { try RecordingBackup(root: home, session: Session(engine: .local)) }
        #expect(try fm.contentsOfDirectory(atPath: foreignDirectory.path).isEmpty)
        try fm.removeItem(at: folder)
        let store = ArchiveStore(root: home)
        let original = Session(engine: .local)
        try leaveDraft(home, original, [0.75])
        let originalPath = draft(home, original)
        try fm.linkItem(at: originalPath, to: home.appendingPathComponent("hardlink"))
        try fm.createSymbolicLink(at: draft(home, .init(engine: .local)), withDestinationURL: originalPath)
        try fm.copyItem(at: originalPath, to: draft(home, .init(engine: .openAI)))
        try ArchiveStore.writePrivate(Data(repeating: 0, count: 1_000), to: draft(home, .init(engine: .local)))
        #expect(try RecordingBackup.recover(in: store) { _ in throw Reason.unavailable }.isEmpty)
        #expect(try fm.contentsOfDirectory(atPath: folder.path).count == 4)
        #expect(try store.recent().isEmpty)
    }
}

private actor RemainingSpeech: TranscriptionEngine {
    nonisolated let precision = Precision.text
    private(set) var lengths: [Int] = []
    func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
        lengths.append(pcm.count)
        return SpeechResult("la suite.")
    }
}

extension RecordingBackupTests {
    private func context(_ home: URL, _ session: Session) -> URL {
        home.appendingPathComponent("recovery/\(session.id)")
    }

    private func captured(_ number: Int, at ms: Int) -> Marker {
        var marker = Marker(number: number, offsetMs: ms, point: Point(15, 20))
        marker.assets.crop = Assets.path(number, full: false)
        marker.assets.window = Assets.path(number, full: true)
        return marker
    }

    @Test func existingContextAndIncompletePublicationCannotDestroyTheJournal() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        var take = Session(engine: .local)
        let foreign = context(home, take)
        try ArchiveStore.ensurePrivate(foreign)
        #expect(throws: ArchiveError.conflict) { try RecordingBackup(root: home, session: take) }
        try FileManager.default.removeItem(at: foreign)
        try leaveDraft(home, take, [0.1, 0.2])
        take.durationMs = 1
        take.finish([SpeechSpan(0, 1, failure: .network)])
        try store.save(Snapshot(take))
        #expect(throws: ArchiveError.unavailable) {
            try RecordingBackup.recover(in: store) { _ in throw Reason.unavailable }
        }
        #expect(FileManager.default.fileExists(atPath: draft(home, take).path))
    }

    @Test func missingWindowRetiresTheOldImageButKeepsTheReplacementCrop() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        var take = Session(engine: .none)
        take.markers = [captured(1, at: 100)]
        let crop = Acceptance.png(72, 72)
        do {
            let writer = try RecordingBackup(root: home, session: take)
            try writer.update(Snapshot(take, images: [1: ImagePair(crop: Acceptance.png(), window: Acceptance.png())]))
            try writer.update(Snapshot(take, images: [1: ImagePair(crop: crop)]))
            let files = try FileManager.default.contentsOfDirectory(atPath: context(home, take).path)
            #expect(files.filter { $0.hasSuffix(".png") }.count == 1)
        }
        _ = try RecordingBackup.recover(in: store) { _ in throw Reason.unavailable }
        let entry = try store.reader(take.id)
        #expect(try entry.cropData(1) == crop)
        #expect(try entry.marker(1).assets.window == nil)
    }

    @Test func partialSpeechAndImagesResumeWithoutResubmittingCompletedSpeech() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        var take = Session(engine: .openAI)
        take.dictationLanguage = .fr
        take.metadataLanguage = .en
        take.markers = [captured(3, at: 1_100), captured(1, at: 400)]
        take.actions = [.init(.scroll, 1_500)]
        take.actions[0].endMs = 2_500
        let image = ImagePair(crop: Acceptance.png(), window: Acceptance.png(640, 480))
        let first = SpeechSpan(0, 1_000, text: "Garde", words: [TimedWord("Garde", 0, 800)])
        let pending = SpeechSpan(1_000, 2_000, failure: .audioInterrupted)
        let dir = context(home, take)
        do {
            let writer = try RecordingBackup(root: home, session: take)
            try writer.append([Float](repeating: 0.1, count: 32_000)[...])
            try writer.update(Snapshot(take, images: [1: image]))
            try writer.progress([SpeechSpan(0, 1_000, failure: .audioInterrupted), pending])
            try writer.progress([first, pending])
            let bytes = try Data(contentsOf: dir.appendingPathComponent("session.json"))
            let onDisk = try Coding.decoder.decode(Session.self, from: bytes)
            #expect(onDisk.transcript == "Garde" && onDisk.speech == [first, pending])
        }
        let restored = try RecordingBackup.recover(in: store, keepAudio: false, compress: RecordingFile.compressed)
        let entry = try #require(restored.first)
        #expect(entry.session.status == .partial && entry.session.audio != nil)
        #expect(entry.session.durationMs == 2_500 && entry.session.actions == take.actions)
        #expect(entry.session.markers.map(\.number) == [1, 3])
        #expect(entry.session.speech == [first, pending])
        #expect(entry.prompt.contains("Garde") && entry.prompt.contains("📷 [#1]"))
        let reader = try store.reader(take.id)
        #expect(try reader.cropData(1) == image.crop)
        #expect(try reader.snapshot().images[1]?.window == image.window)
        #expect(!FileManager.default.fileExists(atPath: dir.path))
        let engine = RemainingSpeech()
        let finalizer = Finalizer(archive: store, compress: { try RecordingFile.compressed($0) })
        let retried = try await finalizer.retry(
            take.id, engine: engine, keepAudio: false, decompress: { try RecordingFile.decode($0) })
        guard case .archived(let done) = retried else {
            Issue.record("The missing interval was not retried")
            return
        }
        #expect(await engine.lengths == [16_000])
        #expect(done.session.status == .complete && done.session.audio == nil)
        #expect(done.session.transcript == "Garde la suite.")
        #expect(try store.reader(take.id).cropData(1) == image.crop)
        try store.delete(take.id)
        #expect(try RecordingBackup.recover(in: store) { _ in throw Reason.unavailable }.isEmpty)
    }

    @Test func silentMarkersUndoProtectionAndChangedTarget() throws {
        let fm = FileManager.default
        let home = try makeTemp()
        defer { try? fm.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        var take = Session(engine: .none)
        let dir = context(home, take)
        let bytes = ImagePair(crop: Acceptance.png(), window: Acceptance.png(480, 320))
        let replaced = ImagePair(crop: Acceptance.png(88, 88))
        func imageIDs() throws -> Set<UInt64> {
            let files = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            return try Set(
                files.filter { $0.pathExtension == "png" }.map {
                    let info = try fm.attributesOfItem(atPath: $0.path)
                    return try #require(info[.systemFileNumber] as? UInt64)
                })
        }
        do {
            let writer = try RecordingBackup(root: home, session: take)
            take.markers = [captured(1, at: 200)]
            try writer.update(Snapshot(take, images: [1: bytes]))
            let files = try imageIDs()
            #expect(files.count == 2)
            take.actions = [.init(.click, 100)]
            try writer.update(Snapshot(take, images: [1: bytes]))
            #expect(try imageIDs() == files)
            take.markers[0].kind = .region
            take.markers[0].regionPt = Box(15, 20, 88, 88)
            take.markers[0].assets.window = nil
            try writer.update(Snapshot(take, images: [1: replaced]))
            #expect(try imageIDs().count == 1)
            take.markers.append(captured(2, at: 560))
            try writer.update(Snapshot(take, images: [1: replaced, 2: bytes]))
            #expect(try imageIDs().count == 3)
            take.markers.removeLast()
            try writer.update(Snapshot(take, images: [1: replaced, 2: bytes]))
            #expect(try imageIDs().count == 1)
            var protected = captured(4, at: 700)
            protected.ax = AXTarget("AXSecureTextField", label: "never-saved")
            take.markers.append(protected)
            try writer.update(Snapshot(take, images: [1: replaced, 4: bytes]))
            #expect(try imageIDs().count == 1)
            let json = try Data(contentsOf: dir.appendingPathComponent("session.json"))
            #expect(!String(decoding: json, as: UTF8.self).contains("never-saved"))
        }
        let restored = try RecordingBackup.recover(in: store) { _ in throw Reason.unavailable }
        let entry = try #require(restored.first)
        #expect(entry.session.audio == nil && entry.session.status == .complete)
        #expect(entry.session.durationMs == 700 && entry.session.markers.map(\.number) == [1, 4])
        #expect(entry.session.markers.last?.protected == true)
        let reader = try store.reader(take.id)
        #expect(try reader.cropData(1) == replaced.crop)
        #expect(try reader.snapshot().images.count == 1)
        #expect(throws: ArchiveError.unavailable) { try reader.screenshot(1, full: true) }
        #expect(!fm.fileExists(atPath: dir.path))
    }

    @Test(arguments: [false, true])
    func recoveryRecomputesOldPlacementsButStillValidatesTheTranscript(corruptText: Bool) throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        var take = Session(engine: .local)
        take.markers = [captured(1, at: 450)]
        let image = ImagePair(crop: Acceptance.png(), window: Acceptance.png(640, 480))
        let span = SpeechSpan(
            0, 1000, text: "Déplace ça.", words: [TimedWord("Déplace", 50, 400), TimedWord(" ça", 500, 930)])
        do {
            let writer = try RecordingBackup(root: home, session: take)
            try writer.append([Float](repeating: 0.1, count: 16_000)[...])
            try writer.update(Snapshot(take, images: [1: image]))
            try writer.progress([span])
        }
        let json = context(home, take).appendingPathComponent("session.json")
        var old = try Coding.decoder.decode(Session.self, from: Data(contentsOf: json))
        old.markers[0].placement = .segment
        if corruptText { old.transcript = "Texte différent." }
        try ArchiveStore.writePrivate(Coding.encoder.encode(old), to: json)

        let restored = try RecordingBackup.recover(in: store, keepAudio: false) { _ in Data([0xC0]) }
        let entry = try #require(restored.first)
        let reader = try store.reader(take.id)
        if corruptText {
            #expect(entry.session.status == .failed && entry.session.transcript.isEmpty)
            #expect(entry.session.markers.isEmpty && entry.session.speech.isEmpty)
            #expect(try reader.audioData() == Data([0xC0]))
        } else {
            #expect(entry.session.status == .complete && entry.session.speech == [span])
            #expect(entry.session.transcript == span.text)
            let marker = try reader.marker(1)
            #expect(marker.placement == .word && marker.offsetMs == 450)
            #expect(try reader.prompt().hasPrefix("Déplace [#1] ça.\n"))
            #expect(try reader.cropData(1) == image.crop)
            #expect(try reader.snapshot().images[1]?.window == image.window)
        }
    }

    @Test func aCorruptContextCannotDiscardTheAudio() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        var take = Session(engine: .local)
        take.markers = [captured(2, at: 454)]
        do {
            let writer = try RecordingBackup(root: home, session: take)
            try writer.append([0.25, 0.125])
            try writer.update(Snapshot(take, images: [2: ImagePair(crop: Acceptance.png())]))
        }
        let json = context(home, take).appendingPathComponent("session.json")
        take.durationMs = 500
        take.markers.append(take.markers[0])
        try ArchiveStore.writePrivate(Coding.encoder.encode(take), to: json)
        let restored = try RecordingBackup.recover(in: store) { audio in
            #expect(audio == [0.25, 0.125])
            return Data([0xC0])
        }
        #expect(restored.first?.session.markers.isEmpty == true)
        #expect(try store.reader(take.id).audioData() == Data([0xC0]))
        #expect(!FileManager.default.fileExists(atPath: json.path))
    }

    @Test func navigationAloneDoesNotCreateAnArchiveAndSuccessRespectsRetention() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        var silent = Session(engine: .none)
        silent.actions = [.init(.click, 350)]
        let spoken = Session(engine: .local)
        do {
            let writer = try RecordingBackup(root: home, session: silent)
            try writer.update(Snapshot(silent))
            let second = try RecordingBackup(root: home, session: spoken)
            try second.append([Float](repeating: 0.2, count: 16_000)[...])
            try second.update(Snapshot(spoken))
            try second.progress([SpeechSpan(0, 1_000, text: "Dictée terminée.")])
        }
        let restored = try RecordingBackup.recover(in: store, keepAudio: false) { _ in throw Reason.unavailable }
        #expect(restored.map(\.session.id) == [spoken.id])
        #expect(restored.first?.session.audio == nil && restored.first?.session.status == .complete)
        #expect(try store.reader(spoken.id).prompt() == "Dictée terminée.")
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent("recovery").path).isEmpty)
    }
}
