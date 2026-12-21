import CryptoKit
import Darwin
import Foundation

extension Data {
    package var digest: String { SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined() }
}
package struct Saved: Sendable {
    package let session: Session
    package let prompt: String
}

package struct ArchiveStore: Sendable {
    package let root: URL
    private var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }
    package init(root: URL = Product.home) { self.root = root.standardizedFileURL }

    package static func ensurePrivate(_ dir: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let folder = try SafeDirectory(dir, missing: .invalid)
        var st = stat()
        guard fstat(folder.descriptor, &st) == 0, st.st_uid == getuid() else { throw ArchiveError.invalid }
    }
    package static func writePrivate(_ data: Data, to file: URL) throws {
        try data.write(to: file, options: [.atomic])
        guard chmod(file.path, 0o600) == 0 else { throw ArchiveError.invalid }
    }

    /// Build and validate a hidden directory on the same volume before an atomic publish.
    /// On retry RENAME_SWAP leaves the old take intact until the new one can actually be read.
    @discardableResult
    package func save(
        _ input: Snapshot, audio: Data? = nil, audioRetention: Int = 1, now: Date = Date(), replacing: Bool = false
    ) throws -> Saved {
        var session = Sanitizer.session(input.session)
        guard let id = UUID.canonical(session.id)?.key, id == session.id else { throw ArchiveError.invalid }
        try Self.ensurePrivate(root)
        try Self.ensurePrivate(sessions)
        let staging = sessions.appendingPathComponent(".writing-\(UUID().key)", isDirectory: true)
        let target = sessions.appendingPathComponent(id, isDirectory: true)
        try Self.ensurePrivate(staging)
        defer { try? FileManager.default.removeItem(at: staging) }
        let images = staging.appendingPathComponent("captures")
        for i in session.markers.indices {
            let marker = session.markers[i]
            guard marker.canHaveImage, let bytes = input.images[marker.number],
                ArchiveReader.pngSize(bytes.crop) != nil
            else {
                if marker.canHaveImage && (marker.assets.crop != nil || input.images[marker.number] != nil) {
                    session.markers[i].warnings.append(.assetMissing)
                }
                session.markers[i].assets = Assets()
                continue
            }
            try Self.ensurePrivate(images)
            let path = Assets.path(marker.number, full: false)
            try Self.writePrivate(bytes.crop, to: staging.appendingPathComponent(path))
            session.markers[i].assets.crop = path
            session.markers[i].assets.window = nil
            if let window = bytes.window {
                guard ArchiveReader.pngSize(window) != nil else {
                    session.markers[i].warnings.append(.assetMissing)
                    continue
                }
                let full = Assets.path(marker.number, full: true)
                try Self.writePrivate(window, to: staging.appendingPathComponent(full))
                session.markers[i].assets.window = full
            }
        }
        session.audio = audio == nil ? nil : "audio.m4a"
        session.audioExpiresAt = nil
        if session.status == .complete, audio != nil {
            guard [1, 3, 7].contains(audioRetention) else { throw ArchiveError.invalid }
            session.audioExpiresAt = now.addingTimeInterval(Double(audioRetention) * 86_400)
        }
        if let audio { try Self.writePrivate(audio, to: staging.appendingPathComponent("audio.m4a")) }
        let prompt = Composer.render(session)
        guard !prompt.isEmpty else { throw ArchiveError.unavailable }
        let bytes = Data(prompt.utf8)
        session.promptSHA256 = bytes.digest
        try Self.writePrivate(bytes, to: staging.appendingPathComponent("prompt.md"))
        try Self.writePrivate(Data(session.transcript.utf8), to: staging.appendingPathComponent("transcript.txt"))
        try Self.writePrivate(Coding.encoder.encode(session), to: staging.appendingPathComponent("session.json"))
        let staged = try SafeDirectory(staging)
        let checked = try ArchiveReader.read(staged, expected: id)
        guard try staged.data("prompt.md").digest == checked.promptSHA256 else { throw ArchiveError.invalid }
        if replacing {
            _ = try ArchiveReader(root: root, id: id)
        }
        let flag = replacing ? RENAME_SWAP : RENAME_EXCL
        guard renamex_np(staging.path, target.path, UInt32(flag)) == 0 else {
            throw errno == EEXIST ? ArchiveError.conflict : .invalid
        }
        return Saved(session: checked, prompt: prompt)
    }
    package func reader(_ id: String) throws -> ArchiveReader { try ArchiveReader(root: root, id: id) }
    /// The published UUID directories themselves are the index. No duplicate cache of private text.
    package func recent() throws -> [Session] {
        do { _ = try SafeDirectory(root).directory("sessions") } catch ArchiveError.missing { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: sessions.path).compactMap { name in
            guard UUID.canonical(name)?.key == name else { return nil }
            return try? reader(name).session
        }.sorted { $0.createdAt > $1.createdAt }
    }
    package func delete(_ id: String) throws {
        let session = try reader(id).session
        // A crash between publication and journal removal must never resurrect
        // a deleted take. Let recovery reconcile the two copies first.
        try RecordingBackup.requireRetired(in: root, id: session.id)
        try FileManager.default.removeItem(at: sessions.appendingPathComponent(session.id))
    }
    // Never recompose the Markdown or move the PNGs to retire a recording.
    // Pin the original directory even if a concurrent retry publishes a new
    // version with RENAME_SWAP. A crash after unlink is repaired on next prune.
    private func expireAudio(_ item: Session, now: Date) throws {
        let folder = try SafeDirectory(root).directory("sessions").directory(item.id)
        let fd = folder.descriptor
        var live = try ArchiveReader.read(folder, expected: item.id)
        guard live.status == .complete, live.audio == "audio.m4a",
            let expiry = live.audioExpiresAt, expiry <= now
        else { return }
        let manifest = try folder.data("session.json", limit: 48 * 1024 * 1024)
        guard var json = try JSONSerialization.jsonObject(with: manifest) as? [String: Any] else {
            throw ArchiveError.invalid
        }
        json.removeValue(forKey: "audio")
        json.removeValue(forKey: "audioExpiresAt")
        let updated = try JSONSerialization.data(
            withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        live.audio = nil
        live.audioExpiresAt = nil
        guard try Coding.decoder.decode(Session.self, from: updated) == live else { throw ArchiveError.invalid }
        let temp = ".expire-" + UUID().key
        let output = openat(fd, temp, O_WRONLY | O_CLOEXEC | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard output >= 0 else { throw ArchiveError.invalid }
        defer { _ = unlinkat(fd, temp, 0) }
        let file = FileHandle(fileDescriptor: output, closeOnDealloc: true)
        try file.write(contentsOf: updated)
        try file.synchronize()
        try file.close()
        guard unlinkat(fd, "audio.m4a", 0) == 0 || errno == ENOENT,
            renameat(fd, temp, fd, "session.json") == 0
        else { throw ArchiveError.invalid }
    }
    @discardableResult
    package func prune(days: Int = 7, now: Date = Date(), excluding: Set<String> = []) throws -> Int {
        let items = try recent()
        let threshold = now.addingTimeInterval(-Double(max(1, days)) * 86_400)
        var n = 0
        var failed = false
        for item in items where !excluding.contains(item.id) {
            do {
                if item.createdAt < threshold {
                    try delete(item.id)
                    n += 1
                } else if item.status == .complete, item.audio != nil, let expiry = item.audioExpiresAt, expiry <= now {
                    try expireAudio(item, now: now)
                }
            } catch ArchiveError.missing {
                continue
            } catch CocoaError.fileNoSuchFile {
                continue
            } catch {
                // A locked take must not extend the lifetime of unrelated audio.
                failed = true
            }
        }
        if failed { throw ArchiveError.invalid }
        if let dir = try? SafeDirectory(root).directory("sessions") {
            for entry in try FileManager.default.contentsOfDirectory(atPath: dir.url.path)
            where entry.hasPrefix(".writing-") && UUID.canonical(String(entry.dropFirst(9))) != nil {
                guard let orphan = try? dir.directory(entry),
                    let date = try? orphan.url.resourceValues(forKeys: [.contentModificationDateKey])
                        .contentModificationDate,
                    now.timeIntervalSince(date) > 86400
                else { continue }
                try? FileManager.default.removeItem(at: orphan.url)
            }
        }
        return n
    }
}
