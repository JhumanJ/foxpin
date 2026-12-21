import Foundation

package enum Finalized: Sendable {
    case empty, duplicate
    case archived(Saved)
    case unsaved(Snapshot, [Float], replacing: Bool)
}

/// Archive and speech work stay off the UI thread. Session.seal() owns the one bounded wait.
package struct Finalizer: Sendable {
    package let archive: ArchiveStore
    package var compress: @Sendable ([Float]) throws -> Data
    package init(archive: ArchiveStore, compress: @escaping @Sendable ([Float]) throws -> Data) {
        self.archive = archive
        self.compress = compress
    }

    private static func recoverySpans(_ count: Int, failure: Reason) -> [SpeechSpan] {
        let end = (count + 15) / 16
        return stride(from: 0, to: end, by: AudioPlan.maximumMs).map {
            SpeechSpan($0, min(end, $0 + AudioPlan.maximumMs), failure: failure)
        }
    }
    @MainActor package func stop(
        _ timeline: Timeline, samples: [Float], durationMs: Int,
        engine: (any TranscriptionEngine)?, keepAudio: Bool, audioRetention: Int = 1,
        interrupted: Bool = false, budgetMs: Int = 1500,
        sealed: (@Sendable (Snapshot) async -> Void)? = nil,
        progress: (@Sendable ([SpeechSpan]) async -> Void)? = nil
    ) async -> Finalized {
        let duration = max(
            durationMs, (samples.count + 15) / 16, timeline.session.actions.last?.endMs ?? 0,
            timeline.session.actions.last?.offsetMs ?? 0)
        guard var snapshot = await timeline.seal(durationMs: duration, budgetMs: budgetMs) else { return .duplicate }
        if interrupted { snapshot.session.warnings.append(.audioInterrupted) }
        // Persist the final context before the first speech interval can be published.
        await sealed?(snapshot)
        var spans = [SpeechSpan]()
        if !samples.isEmpty {
            if let engine {
                spans = await Transcriber.run(
                    samples: samples, anchors: snapshot.session.markers.map(\.offsetMs),
                    engine: engine, progress: progress)
            }
            if spans.isEmpty {
                // A quiet signal is still a recording. Do not send it to a provider without
                // a manual retry. Bound those retry intervals just like normal speech.
                spans = Self.recoverySpans(samples.count, failure: engine == nil ? .unavailable : .noSpeech)
                await progress?(spans)
            }
        }
        snapshot.session.finish(spans)
        guard snapshot.session.hasContent || snapshot.session.status != .complete else { return .empty }
        return await persist(
            snapshot, samples: samples, keepAudio: keepAudio, audioRetention: audioRetention, replacing: false)
    }
    package func retry(
        _ id: String, engine: any TranscriptionEngine, keepAudio: Bool,
        audioRetention: Int = 1, dictation: DictationLanguage? = nil, metadata: AppLanguage? = nil,
        decompress: @Sendable (Data) throws -> [Float]
    ) async throws -> Finalized {
        let reader = try archive.reader(id)
        guard reader.session.engine != .none else { throw ArchiveError.unavailable }
        let samples = try decompress(reader.audioData())
        var snapshot = try reader.snapshot()
        if let dictation { snapshot.session.dictationLanguage = dictation }
        if let metadata { snapshot.session.metadataLanguage = metadata }
        var old = snapshot.session.speech
        if old.isEmpty, snapshot.session.warnings.contains(.audioInterrupted) {
            // A recovered recording has never been transcribed. Keep every sample
            // and let this explicit retry preserve any successful intervals.
            old = Self.recoverySpans(samples.count, failure: .audioInterrupted)
        }
        let spans = await Transcriber.run(
            samples: samples, anchors: snapshot.session.markers.map(\.offsetMs),
            engine: engine, retry: old.contains(where: { $0.failure != nil }) ? old : nil)
        guard !spans.isEmpty else { throw Reason.noSpeech }
        // A voluntary new transcription must never erase a complete take on failure.
        if !old.contains(where: { $0.failure != nil }), let failure = spans.compactMap(\.failure).first {
            throw failure
        }
        snapshot.session.finish(spans)
        return await persist(
            snapshot, samples: samples, keepAudio: keepAudio, audioRetention: audioRetention, replacing: true)
    }
    package func persist(
        _ snapshot: Snapshot, samples: [Float], keepAudio: Bool, audioRetention: Int = 1, replacing: Bool
    ) async -> Finalized {
        do {
            let retain = keepAudio || snapshot.session.status != .complete
            let audio = retain && !samples.isEmpty ? try compress(samples) : nil
            let result = try archive.save(snapshot, audio: audio, audioRetention: audioRetention, replacing: replacing)
            return .archived(result)
        } catch { return .unsaved(snapshot, samples, replacing: replacing) }
    }
}

/// A take has one automatic delivery opportunity. Manual recopy always uses the archive.
@MainActor package final class Delivery {
    private var current: String?
    package init() {}
    @discardableResult
    package func begin(_ id: String) -> Bool {
        guard current == nil else { return false }
        current = id
        return true
    }
    package func cancel() { current = nil }
    package func finish(_ id: String, result: Finalized, copy: (String) -> Bool) -> Bool? {
        guard id == current else { return nil }
        current = nil
        let text: String
        switch result {
        case .archived(let saved) where saved.session.id == id && saved.session.canCopyAutomatically:
            text = saved.prompt
        case .unsaved(let snapshot, let samples, _) where snapshot.session.id == id:
            guard snapshot.session.hasContent || !samples.isEmpty else { return nil }
            text = Composer.emergency(snapshot.session)
        default: return nil
        }
        return text.isEmpty ? nil : copy(text)
    }
}
