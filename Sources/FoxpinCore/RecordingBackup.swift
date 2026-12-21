import Darwin
import Foundation

/// A temporary take journal, used only from the recording's serial I/O queue.
/// The exclusive lock lasts until discard or deinit. A crash releases the lock
/// without removing the audio, so the next launch can recover the complete prefix.
package final class RecordingBackup {
    private struct Header: Codable {
        let format: String
        let id: UUID
        let createdAt: Date
        let engine: Engine
        let dictation: DictationLanguage?
        let metadata: AppLanguage?
    }

    private static let format = "foxpin-f32le-16000-mono-v1"
    private static let headerBytes = 512
    private static let maxRecoveryBytes = 512 * 1024 * 1024
    private let folder: SafeDirectory
    private let name: String
    private let file: FileHandle
    private let context: RecordingContext
    private var offset = UInt64(headerBytes)

    private static func directory(_ root: URL) throws -> SafeDirectory {
        let folder = try SafeDirectory(root).directory("recovery")
        var info = stat()
        guard fstat(folder.descriptor, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o077 == 0 else {
            throw ArchiveError.invalid
        }
        return folder
    }

    package init(root: URL, session: Session) throws {
        guard let id = UUID.canonical(session.id) else { throw ArchiveError.invalid }
        let header = Header(
            format: Self.format, id: id, createdAt: session.createdAt, engine: session.engine,
            dictation: session.dictationLanguage, metadata: session.metadataLanguage)
        var data = try Coding.encoder.encode(header)
        guard data.count <= Self.headerBytes else { throw ArchiveError.invalid }
        data.append(Data(repeating: 0x20, count: Self.headerBytes - data.count))

        try ArchiveStore.ensurePrivate(root)
        let parent = try SafeDirectory(root)
        if mkdirat(parent.descriptor, "recovery", 0o700) != 0 && errno != EEXIST { throw ArchiveError.invalid }
        folder = try Self.directory(root)
        var url = folder.url
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try? url.setResourceValues(attributes)

        // A pre-existing context must never be attached to a new journal,
        // or later removed by its discard operation.
        var existing = stat()
        guard fstatat(folder.descriptor, id.key, &existing, AT_SYMLINK_NOFOLLOW) != 0, errno == ENOENT else {
            throw ArchiveError.conflict
        }
        context = RecordingContext(parent: folder, session: session)
        name = id.key + ".pcm"
        let flags = O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK
        let fd = openat(folder.descriptor, name, flags, 0o600)
        guard fd >= 0 else { throw errno == EEXIST ? ArchiveError.conflict : .invalid }
        file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try file.write(contentsOf: data)
            try file.synchronize()
        } catch {
            try? Self.remove(folder, name, fd)
            throw error
        }
    }

    package func append(_ samples: ArraySlice<Float>) throws {
        guard !samples.isEmpty else { return }
        guard context.engine != .none else { throw ArchiveError.invalid }
        // A short write may leave a recoverable tail. Retry from the last
        // synchronized offset, never duplicate the partially written samples.
        try file.seek(toOffset: offset)
        try samples.withUnsafeBytes { try file.write(contentsOf: $0) }
        try file.synchronize()
        offset += UInt64(samples.count * MemoryLayout<Float>.stride)
    }

    package func update(_ snapshot: Snapshot) throws { try context.update(snapshot) }
    package func progress(_ speech: [SpeechSpan]) throws { try context.progress(speech) }

    package func discard() throws {
        try RecordingContext.remove(from: folder, id: context.id)
        try Self.remove(folder, name, file.fileDescriptor)
        try file.close()
    }

    static func requireRetired(in root: URL, id: String) throws {
        let folder: SafeDirectory
        do { folder = try directory(root) } catch ArchiveError.missing { return }
        var info = stat()
        guard fstatat(folder.descriptor, id + ".pcm", &info, AT_SYMLINK_NOFOLLOW) != 0, errno == ENOENT else {
            throw ArchiveError.conflict
        }
    }

    private static func remove(_ folder: SafeDirectory, _ name: String, _ fd: Int32) throws {
        var opened = stat()
        var named = stat()
        guard fstat(fd, &opened) == 0,
            fstatat(folder.descriptor, name, &named, AT_SYMLINK_NOFOLLOW) == 0,
            opened.st_dev == named.st_dev, opened.st_ino == named.st_ino,
            unlinkat(folder.descriptor, name, 0) == 0
        else { throw ArchiveError.invalid }
    }

    /// Never calls a speech engine or writes to the clipboard. Failed imports
    /// stay on disk. A bad draft must not prevent the others from being saved.
    package static func recover(
        in archive: ArchiveStore, keepAudio: Bool = true, audioRetention: Int = 1, compress: ([Float]) throws -> Data
    ) throws -> [Saved] {
        let folder: SafeDirectory
        do { folder = try directory(archive.root) } catch ArchiveError.missing { return [] }
        var restored: [Saved] = []
        var failure: Error?
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.url.path) {
            guard name.hasSuffix(".pcm"), let id = UUID.canonical(String(name.dropLast(4))), name == id.key + ".pcm"
            else { continue }
            do {
                if let saved = try restore(
                    id, folder: folder, archive: archive, keepAudio: keepAudio,
                    audioRetention: audioRetention, compress: compress)
                {
                    restored.append(saved)
                }
            } catch { failure = error }
        }
        if let failure { throw failure }
        return restored.sorted { $0.session.createdAt > $1.session.createdAt }
    }

    private static func restore(
        _ id: UUID, folder: SafeDirectory, archive: ArchiveStore, keepAudio: Bool,
        audioRetention: Int, compress: ([Float]) throws -> Data
    ) throws -> Saved? {
        let name = id.key + ".pcm"
        let fd = openat(folder.descriptor, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else {
            if errno == ELOOP || errno == ENOENT { return nil }
            throw ArchiveError.invalid
        }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK { return nil }
            throw ArchiveError.invalid
        }
        // A writer may have appended its final samples or unlinked the draft
        // between open and lock acquisition. Never import a stale length.
        guard fstat(fd, &info) == 0, info.st_nlink == 1, info.st_uid == getuid(),
            info.st_mode & 0o077 == 0, info.st_size >= headerBytes
        else { return nil }
        guard let data = try file.read(upToCount: headerBytes), data.count == headerBytes,
            let header = try? Coding.decoder.decode(Header.self, from: data),
            header.format == format, header.id == id
        else { return nil }

        func retire() throws {
            try RecordingContext.remove(from: folder, id: id.key)
            try remove(folder, name, fd)
        }

        // If Foxpin quit between atomic publication and discard, the published
        // archive wins, including the user's choice not to retain audio on success.
        do {
            let existing = try archive.reader(id.key)
            _ = try existing.prompt()
            if existing.session.status != .complete, info.st_size > headerBytes { _ = try existing.audioData() }
            try retire()
            return nil
        } catch ArchiveError.missing {}

        let bytes = Int(info.st_size) - headerBytes
        guard bytes <= maxRecoveryBytes else { throw Reason.tooLarge }
        // Only a trailing incomplete Float can be discarded after a torn write.
        let count = bytes / MemoryLayout<Float>.stride
        guard header.engine != .none || count == 0 else { throw ArchiveError.invalid }
        var session = Session(id: id, engine: header.engine, now: header.createdAt)
        session.dictationLanguage = header.dictation
        session.metadataLanguage = header.metadata
        var snapshot: Snapshot
        do {
            snapshot = try RecordingContext.read(from: folder, expected: session)
        } catch {
            guard count > 0 else { throw error }
            // Damage to a manifest must never strand independent microphone samples.
            snapshot = Snapshot(session)
        }
        guard count > 0 || snapshot.session.hasContent else {
            try retire()
            return nil
        }
        let audioDuration = (count + 15) / 16
        snapshot.session.durationMs = max(snapshot.session.durationMs, audioDuration)
        // Progress starts only after the input has stopped. Pending speech
        // intervals already carry their own retryable interruption reason.
        if header.engine != .none, snapshot.session.speech.last.map({ $0.endMs > audioDuration }) ?? true,
            !snapshot.session.warnings.contains(.audioInterrupted)
        {
            snapshot.session.warnings.append(.audioInterrupted)
        }
        snapshot.session.finish(snapshot.session.speech)
        let audio: Data?
        if count > 0, keepAudio || snapshot.session.status != .complete {
            let encoded = try compress(readSamples(fd, count: count))
            guard !encoded.isEmpty, encoded.count <= maxRecoveryBytes else { throw ArchiveError.invalid }
            audio = encoded
        } else {
            audio = nil
        }
        let saved = try archive.save(snapshot, audio: audio, audioRetention: audioRetention)
        try retire()
        return saved
    }

    private static func readSamples(_ fd: Int32, count: Int) throws -> [Float] {
        var samples = [Float](repeating: 0, count: count)
        try samples.withUnsafeMutableBytes { raw in
            var read = 0
            while read < raw.count {
                let n = Darwin.read(fd, raw.baseAddress! + read, raw.count - read)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw ArchiveError.invalid }
                read += n
            }
        }
        return samples
    }
}
