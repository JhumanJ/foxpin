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
    private var inputs: MicrophoneInputObservation?
    private var recovery: Task<Void, Never>?
    private var running = false
    @MainActor package var interrupted: (() -> Void)?
    package init() {}
    package var level: Float { lock.withLock { peak } }
    package var currentOffset: Int { lock.withLock { samples.count / 16 } }
    package func offset(at event: UInt64) -> Int { lock.withLock { clock.offset(at: event) } }
    // Copy only the new samples. Returning a slice would force the next tap
    // to copy the entire recording while the disk write is in flight.
    static let batchSize = 16_000 * 4
    func pendingAudio(after index: Int) -> [Float] {
        lock.withLock { Array(samples.dropFirst(index).prefix(Self.batchSize)) }
    }

    #if DEBUG
        package func simulateInput(_ pcm: [Float]) {
            lock.withLock { samples.append(contentsOf: pcm) }
        }
    #endif

    @MainActor package func start(inputUID: String? = nil) throws {
        guard !running else { throw Reason.busy }
        lock.withLock {
            samples = []
            samples.reserveCapacity(16_000 * 90)
            clock = RecordingClock(start: DispatchTime.now().uptimeNanoseconds, microphone: true)
            peak = 0
        }
        try connect(inputUID)
        running = true
    }
    @MainActor private func connect(_ inputUID: String?) throws {
        let route = try InputDevices.current().resolve(inputUID)
        let session = AVAudioEngine()
        let input = session.inputNode
        // Configure this engine's input unit only, before negotiating its format.
        try route.configure(set: { try input.auAudioUnit.setDeviceID($0) }, read: { input.auAudioUnit.deviceID })
        let actual = input.outputFormat(forBus: 0)
        guard actual.channelCount > 0, actual.sampleRate > 0,
            let mono = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
            let converter = AVAudioConverter(from: actual, to: mono)
        else { throw Reason.audioInterrupted }
        converter.downmix = true
        let tag = UUID()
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
        // Subscribe before starting so unplugging during setup cannot strand a silent engine.
        engine = session
        lock.withLock { generation = tag }
        inputs = MicrophoneInputs.observeChanges { [weak self, weak session] in
            guard let self, let session, self.engine === session else { return }
            self.checkRoute(route, session: session)
        }
        listener = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: session, queue: nil
        ) { [weak self, weak session] _ in
            // Stop the tap immediately. Never tear down the engine on its notification thread.
            guard let self else { return }
            self.lock.withLock {
                if self.generation == tag { self.accepting = false }
            }
            Task { @MainActor in
                guard let session, self.engine === session else { return }
                self.checkRoute(route, session: session)
            }
        }
        session.prepare()
        do {
            try session.start()
        } catch {
            disconnect()
            if (try? InputDevices.current().resolve(inputUID)) == nil { throw MicrophoneInputError.unavailable }
            throw Reason.audioInterrupted
        }
        // A device can disappear between enumeration and start. Publish no samples
        // until the chosen route has been confirmed on the running engine.
        guard session.isRunning, route.matches(.current(), actualID: input.auAudioUnit.deviceID) else {
            disconnect()
            throw MicrophoneInputError.unavailable
        }
        lock.withLock { accepting = true }
    }
    @MainActor private func checkRoute(_ route: InputDevices.Route, session: AVAudioEngine) {
        if session.isRunning, route.matches(.current(), actualID: session.inputNode.auAudioUnit.deviceID) {
            lock.withLock { accepting = true }
            return
        }
        disconnect()
        recovery = Task { @MainActor [weak self] in
            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled, let self, self.running, self.engine == nil else { return }
                do {
                    try self.connect(route.selection)
                    return
                } catch { continue }
            }
            self?.interrupted?()
        }
    }
    @MainActor private func disconnect() {
        inputs = nil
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
        recovery?.cancel()
        recovery = nil
        disconnect()
        return lock.withLock {
            let pcm = samples
            samples = []
            peak = 0
            return pcm
        }
    }
}
