import AVFoundation
import Foundation
import FoxpinCore

/// Only the audio tap mutates PCM while running. The UI reads a tiny locked sample clock and level.
package final class Microphone: @unchecked Sendable {
    private let lock = NSLock()
    private var samples = [Float]()
    private var peak: Float = 0
    private var clock = RecordingClock(start: 0, microphone: true)
    private var accepting = false
    private var generation = UUID()
    private var engine: AVAudioEngine?
    private var listener: NSObjectProtocol?
    private var running = false
    @MainActor package var interrupted: (() -> Void)?
    package init() {}
    package var level: Float { lock.withLock { peak } }
    package var currentOffset: Int { lock.withLock { samples.count / 16 } }
    package func offset(at event: UInt64) -> Int { lock.withLock { clock.offset(at: event) } }
    @MainActor package func start() throws {
        guard !running else { throw Reason.busy }
        lock.withLock {
            samples = []
            samples.reserveCapacity(16_000 * 90)
            clock = RecordingClock(start: DispatchTime.now().uptimeNanoseconds, microphone: true)
            peak = 0
        }
        try connect()
        running = true
    }
    @MainActor private func connect() throws {
        let session = AVAudioEngine()
        let input = session.inputNode
        let actual = input.outputFormat(forBus: 0)
        guard actual.channelCount > 0, actual.sampleRate > 0,
            let mono = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
            let converter = AVAudioConverter(from: actual, to: mono)
        else { throw Reason.audioInterrupted }
        converter.downmix = true
        let tag = UUID()
        lock.withLock {
            accepting = true
            generation = tag
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: actual) { [weak self] buffer, time in
            let estimate = ceil(Double(buffer.frameLength) * 16000 / actual.sampleRate) + 128
            guard let self, let result = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: AVAudioFrameCount(estimate))
            else { return }
            var consumed = false
            var error: NSError?
            let status = converter.convert(to: result, error: &error) { _, flag in
                if consumed {
                    flag.pointee = .noDataNow
                    return nil
                }
                consumed = true
                flag.pointee = .haveData
                return buffer
            }
            guard status != .error, error == nil, result.frameLength > 0, let data = result.floatChannelData?[0] else {
                return
            }
            let n = Int(result.frameLength)
            let stamp =
                time.isHostTimeValid
                ? UInt64(AVAudioTime.seconds(forHostTime: time.hostTime) * 1e9)
                : DispatchTime.now().uptimeNanoseconds &- UInt64(n) * 62_500
            let raw = UnsafeBufferPointer(start: data, count: n)
            var sum: Float = 0
            for value in raw { sum += value * value }
            let db = 20 * log10(max(0.00001, sqrt(sum / Float(n))))
            let energy = min(1, max(0, (db + 56) / 42))
            self.lock.withLock {
                guard self.accepting && self.generation == tag else { return }
                self.clock.record(bufferStart: stamp, previousSamples: self.samples.count)
                self.samples.append(contentsOf: raw)
                self.peak = max(energy, self.peak * 0.83)
            }
        }
        session.prepare()
        do { try session.start() } catch {
            input.removeTap(onBus: 0)
            lock.withLock { accepting = false }
            throw Reason.audioInterrupted
        }
        engine = session
        listener = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: session, queue: .main
        ) { [weak self, weak session] _ in
            Task { @MainActor in
                guard let self, let session, self.running, self.engine === session, !session.isRunning else { return }
                self.disconnect()
                for _ in 0..<3 {
                    try? await Task.sleep(for: .milliseconds(220))
                    guard self.running, self.generation == tag || self.engine == nil else { return }
                    do {
                        try self.connect()
                        return
                    } catch { continue }
                }
                self.interrupted?()
            }
        }
    }
    @MainActor private func disconnect() {
        if let listener {
            NotificationCenter.default.removeObserver(listener)
            self.listener = nil
        }
        lock.withLock { accepting = false }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }
    @MainActor package func stop() -> [Float] {
        running = false
        disconnect()
        return lock.withLock {
            let pcm = samples
            samples = []
            peak = 0
            return pcm
        }
    }
}
