import Darwin
import Foundation

/// Lives under the PCM file's lock. Only the manifest is authoritative. A
/// stale image from an interrupted update cannot be attached to a new target.
final class RecordingContext {
    let id: String
    let engine: Engine
    private let parent: SafeDirectory
    private var folder: SafeDirectory?
    private var saved: Session?
    private var pictures = [String: Data]()

    init(parent: SafeDirectory, session: Session) {
        self.parent = parent
        id = session.id
        engine = session.engine
    }

    private static func open(_ parent: SafeDirectory, _ id: String) throws -> SafeDirectory {
        let directory = try parent.directory(id)
        var info = stat()
        guard fstat(directory.descriptor, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o077 == 0 else {
            throw ArchiveError.invalid
        }
        return directory
    }

    private func destination() throws -> SafeDirectory {
        if let folder { return folder }
        guard mkdirat(parent.descriptor, id, 0o700) == 0 else { throw ArchiveError.conflict }
        let directory = try Self.open(parent, id)
        folder = directory
        return directory
    }

    private static func publish(_ bytes: Data, as name: String, in directory: SafeDirectory) throws {
        let dir = directory.descriptor
        let temp = ".writing-" + UUID().key
        let fd = openat(dir, temp, O_WRONLY | O_CLOEXEC | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw ArchiveError.invalid }
        defer { _ = unlinkat(dir, temp, 0) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try file.write(contentsOf: bytes)
        try file.synchronize()
        try file.close()
        guard renameat(dir, temp, dir, name) == 0 else { throw ArchiveError.invalid }
    }

    private static func key(_ marker: Marker) throws -> String {
        // Placement changes as speech arrives. The actual target, including
        // a speculative point becoming a region, must still match exactly.
        var target = marker
        target.placement = .standalone
        return try Coding.encoder.encode(target).digest
    }

    func update(_ snapshot: Snapshot) throws {
        guard snapshot.session.id == id, snapshot.session.engine == engine else { throw ArchiveError.invalid }
        let directory = try destination()
        var session = Sanitizer.session(snapshot.session)
        session.durationMs = max(
            session.durationMs, session.markers.map(\.offsetMs).max() ?? 0,
            session.actions.map { $0.endMs ?? $0.offsetMs }.max() ?? 0)
        var next = [String: Data]()
        for i in session.markers.indices {
            let marker = session.markers[i]
            guard marker.canHaveImage, marker.assets.crop == Assets.path(marker.number, full: false),
                let pair = snapshot.images[marker.number]
            else {
                session.markers[i].assets = Assets()
                continue
            }
            let includeWindow = marker.assets.window == Assets.path(marker.number, full: true) && pair.window != nil
            if !includeWindow { session.markers[i].assets.window = nil }
            let key = try Self.key(session.markers[i])
            next[key + ".png"] = pair.crop
            if includeWindow, let window = pair.window {
                next[key + "-window.png"] = window
            }
        }
        // Remove speculative, undone and redacted pixels before writing any
        // new ones. Unchanged Data shares storage with the in-memory snapshot.
        for key in pictures.keys where next[key] != pictures[key] {
            if unlinkat(directory.descriptor, key, 0) != 0 && errno != ENOENT { throw ArchiveError.invalid }
            pictures.removeValue(forKey: key)
        }
        var imageError: Error?
        for (key, data) in next where pictures[key] == nil {
            do {
                guard ArchiveReader.pngSize(data) != nil else { throw ArchiveError.invalid }
                try Self.publish(data, as: key, in: directory)
                pictures[key] = data
            } catch { imageError = error }
        }
        try publish(session, speech: session.speech)
        if let imageError { throw imageError }
    }

    func progress(_ speech: [SpeechSpan]) throws {
        guard let saved, engine != .none else { throw ArchiveError.invalid }
        try publish(saved, speech: speech)
    }

    private func publish(_ input: Session, speech: [SpeechSpan]) throws {
        var session = input
        session.durationMs = max(session.durationMs, speech.map(\.endMs).max() ?? 0)
        session.finish(speech)
        guard session != saved else { return }
        let data = try Coding.encoder.encode(session)
        guard data.count <= 48 * 1024 * 1024 else { throw ArchiveError.invalid }
        try Self.publish(data, as: "session.json", in: destination())
        saved = session
    }

    static func read(from parent: SafeDirectory, expected: Session) throws -> Snapshot {
        let directory: SafeDirectory
        do {
            directory = try open(parent, expected.id)
        } catch ArchiveError.missing { return Snapshot(expected) }
        var info = stat()
        if fstatat(directory.descriptor, "session.json", &info, AT_SYMLINK_NOFOLLOW) != 0, errno == ENOENT {
            return Snapshot(expected)
        }
        var session = try ArchiveReader.read(directory, expected: expected.id)
        guard session.engine == expected.engine, session.createdAt == expected.createdAt,
            session.dictationLanguage == expected.dictationLanguage,
            session.metadataLanguage == expected.metadataLanguage,
            session.audio == nil, session.promptSHA256 == nil,
            session.engine != .none || session.speech.isEmpty
        else { throw ArchiveError.invalid }
        // A draft may have been written by an older word aligner. Recompute
        // only its derived placements before comparing the entire manifest.
        var derived = session
        derived.finish(session.speech)
        for (i, marker) in zip(session.markers.indices, derived.markers) {
            session.markers[i].placement = marker.placement
        }
        guard session == derived,
            session.speech.allSatisfy({ $0.endMs - $0.startMs <= AudioPlan.maximumMs })
        else { throw ArchiveError.invalid }
        var images = [Int: ImagePair]()
        var remaining = 512 * 1024 * 1024
        func image(_ name: String) -> Data? {
            guard let data = try? directory.data(name, limit: min(remaining, 128 * 1024 * 1024)),
                ArchiveReader.pngSize(data) != nil
            else { return nil }
            remaining -= data.count
            return data
        }
        for i in session.markers.indices {
            let marker = session.markers[i]
            guard marker.canHaveImage, marker.assets.crop != nil else { continue }
            let key = try key(marker)
            guard let crop = image(key + ".png") else {
                session.markers[i].assets = Assets()
                session.markers[i].warnings.append(.assetMissing)
                continue
            }
            let window = marker.assets.window == nil ? nil : image(key + "-window.png")
            images[marker.number] = ImagePair(crop: crop, window: window)
        }
        return Snapshot(session, images: images)
    }

    static func remove(from parent: SafeDirectory, id: String) throws {
        let directory: SafeDirectory
        do { directory = try open(parent, id) } catch ArchiveError.missing { return }
        // Never follow a symlink or recursively erase a foreign directory.
        for name in try FileManager.default.contentsOfDirectory(atPath: directory.url.path) {
            guard name == "session.json" || name.hasPrefix(".writing-") || name.hasSuffix(".png") else { continue }
            if unlinkat(directory.descriptor, name, 0) != 0 && errno != ENOENT { throw ArchiveError.invalid }
        }
        guard unlinkat(parent.descriptor, id, AT_REMOVEDIR) == 0 else { throw ArchiveError.invalid }
    }
}
