import AVFoundation
import Foundation
import FoxpinCore

package enum RecordingFile {
    private static let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private static func temporary<T>(_ body: (URL) throws -> T) throws -> T {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("foxpin-\(UUID().key)")
        try ArchiveStore.ensurePrivate(folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try body(folder.appendingPathComponent("audio.m4a"))
    }
    package static func compressed(_ samples: [Float]) throws -> Data {
        guard !samples.isEmpty else { throw Reason.noSpeech }
        return try temporary { url in
            try autoreleasepool {
                let file = try AVAudioFile(
                    forWriting: url,
                    settings: [
                        AVFormatIDKey: kAudioFormatAppleLossless, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
                        AVEncoderBitDepthHintKey: 16,
                    ], commonFormat: .pcmFormatFloat32, interleaved: false)
                guard let block = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 32768),
                    let dst = block.floatChannelData?[0]
                else { throw Reason.invalidResponse }
                try samples.withUnsafeBufferPointer { pcm in
                    for start in stride(from: 0, to: pcm.count, by: 32768) {
                        let count = min(pcm.count - start, 32768)
                        dst.update(from: pcm.baseAddress!.advanced(by: start), count: count)
                        block.frameLength = AVAudioFrameCount(count)
                        try file.write(from: block)
                    }
                }
            }
            return try Data(contentsOf: url)
        }
    }
    package static func decode(_ data: Data) throws -> [Float] {
        try temporary {
            try ArchiveStore.writePrivate(data, to: $0)
            return try load($0)
        }
    }
    package static func load(_ file: URL) throws -> [Float] {
        let source = try AVAudioFile(forReading: file)
        guard let mixer = AVAudioConverter(from: source.processingFormat, to: format) else {
            throw ArchiveError.invalid
        }
        mixer.downmix = true
        var result: [Float] = []
        var readFailure: Error?
        while true {
            guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_768) else {
                throw ArchiveError.invalid
            }
            var error: NSError?
            let status = mixer.convert(to: output, error: &error) { count, state in
                guard source.framePosition < source.length,
                    let buffer = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: min(count, 32768))
                else {
                    state.pointee = .endOfStream
                    return nil
                }
                do { try source.read(into: buffer) } catch {
                    readFailure = error
                    state.pointee = .endOfStream
                    return nil
                }
                state.pointee = buffer.frameLength == 0 ? .endOfStream : .haveData
                return buffer.frameLength == 0 ? nil : buffer
            }
            guard error == nil, readFailure == nil, status != .error else { throw ArchiveError.invalid }
            if let pointer = output.floatChannelData?[0], output.frameLength > 0 {
                result.append(contentsOf: UnsafeBufferPointer(start: pointer, count: Int(output.frameLength)))
            }
            if status == .endOfStream || output.frameLength == 0 { break }
        }
        return result
    }
}
