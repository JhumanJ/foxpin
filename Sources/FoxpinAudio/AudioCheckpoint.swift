import Foundation
import FoxpinCore

/// One writer per microphone take. Never perform file I/O on the tap or the UI thread.
package actor AudioCheckpoint {
    private let root: URL
    private let session: Session
    private var writer: RecordingBackup?
    private var written = 0
    private var stopped = false

    package init(root: URL, session: Session) {
        self.root = root
        self.session = session
    }

    private func journal() throws -> RecordingBackup {
        if let writer { return writer }
        let backup = try RecordingBackup(root: root, session: session)
        writer = backup
        return backup
    }

    private func append(_ samples: ArraySlice<Float>) throws {
        guard !samples.isEmpty else { return }
        try journal().append(samples)
        written += samples.count
    }

    package func update(from mic: Microphone) throws {
        guard !stopped, !Task.isCancelled else { return }
        // Catch up after a slow disk without locking the audio tap for a large copy.
        while !Task.isCancelled {
            let pending = mic.pendingAudio(after: written)
            try append(pending[...])
            if pending.count < Microphone.batchSize { break }
        }
    }

    /// The last tap and timer may race. Use the final buffer as the source of truth.
    package func flush(_ samples: [Float]) throws {
        stopped = true
        try append(samples.dropFirst(written))
    }

    package func update(_ snapshot: Snapshot) throws {
        guard !stopped, !Task.isCancelled else { return }
        if writer == nil && session.engine == .none && snapshot.session.markers.isEmpty { return }
        try journal().update(snapshot)
    }

    package func seal(_ snapshot: Snapshot) throws {
        guard writer != nil || !snapshot.session.markers.isEmpty || session.engine != .none else { return }
        try journal().update(snapshot)
    }

    package func progress(_ speech: [SpeechSpan]) throws {
        try journal().progress(speech)
    }

    package func archived() throws {
        stopped = true
        try writer?.discard()
        writer = nil
    }
}
