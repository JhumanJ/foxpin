import Foundation

package enum Precision: Sendable { case words, segments, text }
package struct SpeechResult: Sendable {
    package let text: String
    package var words: [TimedWord]?
    package init(_ text: String, words: [TimedWord]? = nil) {
        self.text = text
        self.words = words
    }
}
package protocol TranscriptionEngine: Sendable {
    var precision: Precision { get }
    func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult
}

package struct AudioPlan {
    package static let rate = 16_000
    package static let maximumMs = 600_000
    private static let frame = 320
    private static let minimumActiveFrames = 8

    // A very quiet isolated click in a long pause must not create an upload.
    // Keep ambiguous endings with the preceding phrase, including soft sounds
    // below the main threshold that last long enough to be part of a word.
    private static func isolatedNoise(_ samples: ArraySlice<Float>, threshold: Float) -> Bool {
        guard samples.count >= 35, let peak = samples.max(), peak < min(0.004, threshold * 1.5),
            let first = samples.firstIndex(where: { $0 > threshold }),
            let last = samples.lastIndex(where: { $0 > threshold }), last - first < 2,
            first - samples.startIndex >= 15
        else { return false }
        var quietRun = 0
        var softRun = 0
        for rms in samples {
            quietRun = rms > 0.001 ? quietRun + 1 : 0
            softRun = rms > 0.0015 ? softRun + 1 : 0
            if quietRun >= 6 || softRun >= 3 { return false }
        }
        return true
    }
    package static func spans(samples: [Float], anchors: [Int], maximumMs: Int = AudioPlan.maximumMs) -> [Range<Int>] {
        guard !samples.isEmpty else { return [] }
        let rms: [Float] = stride(from: 0, to: samples.count, by: frame).map { start in
            let end = min(start + frame, samples.count)
            var sum: Float = 0
            for i in start..<end { sum += samples[i] * samples[i] }
            return sqrt(sum / Float(end - start))
        }
        let floor = rms.sorted()[rms.count / 10]
        let threshold = min(0.010, max(0.0025, floor * 3.98))
        let voiced = rms.map { $0 > threshold }
        var active = [0]
        active.reserveCapacity(voiced.count + 1)
        for flag in voiced { active.append(active[active.count - 1] + (flag ? 1 : 0)) }
        func enough(_ start: Int, _ stop: Int) -> Bool {
            active[stop] - active[start] >= minimumActiveFrames
        }
        guard let first = voiced.firstIndex(of: true), let last = voiced.lastIndex(of: true),
            enough(0, voiced.count)
        else { return [] }
        var start = max(0, first - 15)
        var end = min(rms.count, last + 16)
        let maxFrames = max(50, min(maximumMs / 20, 36_000))
        // A cut needs a real valley of at least 100 ms. A quiet syllable is not a pause.
        func quiet(_ index: Int) -> Bool {
            index >= 2 && index + 2 < rms.count && !voiced[(index - 2)...(index + 2)].contains(true)
        }
        var boundaries: [Int] = []
        var previousAnchor: Int?
        for ms in anchors.sorted() {
            if let previousAnchor, ms - previousAnchor < 850 { continue }
            let target = ms / 20
            let minFrame = max(target - 30, (boundaries.last ?? start) + 35)
            let maxFrame = min(target + 30, end - 35)
            guard minFrame <= maxFrame else { continue }
            let candidates = (minFrame...maxFrame).filter(quiet)
            guard let cut = candidates.min(by: { abs($0 - target) < abs($1 - target) }),
                enough(boundaries.last ?? start, cut)
            else { continue }
            guard enough(cut, end) else {
                if isolatedNoise(rms[cut..<end], threshold: threshold) {
                    end = cut
                    break
                }
                // Do not turn a short word or an uncertain sound into an
                // independent request. Leave the PCM in the adjacent interval.
                continue
            }
            boundaries.append(cut)
            previousAnchor = ms
        }
        var pieces: [Range<Int>] = []
        func append(until stop: Int) {
            guard stop > start else { return }
            if voiced[start..<stop].contains(true) {
                pieces.append((start * frame)..<min(stop * frame, samples.count))
            }
            start = stop
        }
        for b in boundaries + [end] {
            while b - start > maxFrames {
                let top = start + maxFrames
                let region = (start + maxFrames * 4 / 5)...top
                let cut = region.last(where: quiet) ?? region.reversed().min(by: { rms[$0] < rms[$1] }) ?? top
                append(until: cut)
            }
            append(until: b)
        }
        return pieces
    }
}

extension Reason {
    fileprivate var blocksRemainingSpeech: Bool {
        switch self {
        case .missingKey, .keychainRead, .rejectedKey, .openAIPermission, .openAIQuota, .openAICredits,
            .openAISpendingLimit, .openAIModel, .cancelled, .localModel:
            true
        default: false
        }
    }
}

extension Session {
    /// A permanent refusal on one parallel request matters more than, for example,
    /// an earlier segment returning no speech. Preserve every individual span.
    package var speechFailure: Reason? {
        let failures = speech.compactMap(\.failure)
        return failures.first { $0.blocksRemainingSpeech && $0 != .cancelled } ?? failures.first
    }
}

package enum Transcriber {
    /// Retry spans are the actual prior audio intervals, never recomputed from today's settings.
    package static func run(
        samples: [Float], anchors: [Int], engine: any TranscriptionEngine,
        retry previous: [SpeechSpan]? = nil,
        progress: (@Sendable ([SpeechSpan]) async -> Void)? = nil
    ) async -> [SpeechSpan] {
        let intervals: [Range<Int>]
        if let previous {
            intervals = previous.filter { $0.failure != nil }.compactMap { span in
                let start = span.startMs * 16
                let end = min(samples.count, span.endMs * 16)
                return start >= 0 && end > start ? start..<end : nil
            }
        } else {
            intervals = AudioPlan.spans(samples: samples, anchors: engine.precision == .text ? anchors : [])
        }
        let concurrency = engine.precision == .text ? 3 : 1
        // Each checkpoint is a complete, ordered retry plan. Recognizers can
        // finish in any order, so missing work must have a slot before they start.
        var output =
            previous?.sorted { $0.startMs < $1.startMs }
            ?? intervals.map {
                SpeechSpan($0.lowerBound / 16, ($0.upperBound + 15) / 16, failure: .audioInterrupted)
            }
        if !intervals.isEmpty { await progress?(output) }
        await withTaskGroup(of: SpeechSpan.self) { group in
            var next = 0
            func enqueue(_ interval: Range<Int>) {
                group.addTask {
                    let start = interval.lowerBound / 16
                    let end = (interval.upperBound + 15) / 16
                    do {
                        try Task.checkCancellation()
                        let result = try await engine.recognize(samples[interval])
                        try Task.checkCancellation()
                        let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { throw Reason.noSpeech }
                        guard text.utf8.count < 2_000_000 else { throw Reason.invalidResponse }
                        let words = result.words?.compactMap { w -> TimedWord? in
                            guard w.startMs >= 0, w.endMs >= w.startMs, w.startMs <= end - start else { return nil }
                            return TimedWord(w.text, start + w.startMs, min(end, start + min(w.endMs, end - start)))
                        }
                        return SpeechSpan(start, end, text: text, words: words)
                    } catch {
                        let reason = error is CancellationError ? Reason.cancelled : (error as? Reason ?? .unavailable)
                        return SpeechSpan(start, end, failure: reason)
                    }
                }
            }
            while next < min(intervals.count, concurrency) {
                enqueue(intervals[next])
                next += 1
            }
            func merge(_ span: SpeechSpan) {
                if let i = output.firstIndex(where: { $0.startMs == span.startMs }) {
                    output[i] = span
                } else {
                    output.append(span)
                }
            }
            while let span = await group.next() {
                merge(span)
                // Once the provider refuses the whole take, retain unsubmitted intervals
                // for a manual retry and let only the already running requests finish.
                if let reason = span.failure, reason.blocksRemainingSpeech {
                    for interval in intervals.dropFirst(next) {
                        merge(SpeechSpan(interval.lowerBound / 16, (interval.upperBound + 15) / 16, failure: reason))
                    }
                    next = intervals.count
                }
                await progress?(output)
                if next < intervals.count {
                    enqueue(intervals[next])
                    next += 1
                }
            }
        }
        return output
    }
}

package enum PCM {
    /// 16 kHz, one channel, signed 16-bit. No user filename or metadata enters the WAV.
    package static func wav(_ samples: ArraySlice<Float>) throws -> Data {
        guard !samples.isEmpty, samples.count <= (24_000_000 - 44) / 2 else { throw Reason.tooLarge }
        let size = UInt32(samples.count * 2)
        var data = Data(capacity: Int(size) + 44)
        func number<T: FixedWidthInteger>(_ n: T) {
            withUnsafeBytes(of: n.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(Data("RIFF".utf8))
        number(size + 36)
        data.append(Data("WAVEfmt ".utf8))
        number(UInt32(16))
        number(UInt16(1))
        number(UInt16(1))
        number(UInt32(16000))
        number(UInt32(32000))
        number(UInt16(2))
        number(UInt16(16))
        data.append(Data("data".utf8))
        number(size)
        var pcm = [Int16]()
        pcm.reserveCapacity(samples.count)
        for sample in samples {
            let value = sample.isFinite ? min(1, max(-1, sample)) : 0
            pcm.append(Int16((value * 32767).rounded()).littleEndian)
        }
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
