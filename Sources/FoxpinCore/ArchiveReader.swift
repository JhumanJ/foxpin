import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

package enum ArchiveError: Int32, Error, LocalizedError {
    case usage = 2
    case missing = 3
    case marker = 4
    case unavailable = 5
    case invalid = 6
    case conflict = 7
    package var errorDescription: String? {
        switch self {
        case .usage: localizedText("Arguments invalides. Utilisez foxpin --help.")
        case .missing: localizedText("Session absente ou expirée. Le texte déjà collé reste utilisable.")
        case .marker: localizedText("Ce numéro de repère est absent de la session.")
        case .unavailable: localizedText("Ressource indisponible pour cette session.")
        case .invalid: localizedText("Archive invalide ou accès refusé.")
        case .conflict: localizedText("Installation existante ou modifiée. Aucun fichier remplacé.")
        }
    }
}

/// A read is anchored to one directory descriptor. Names are chosen here, never by the manifest.
/// O_NONBLOCK + fstat also reject a named pipe without waiting for a writer.
final class SafeDirectory {
    let descriptor: Int32
    let url: URL

    init(_ url: URL, missing: ArchiveError = .missing) throws {
        self.url = url.standardizedFileURL
        let fd = open(self.url.path, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw errno == ENOENT ? missing : .invalid }
        descriptor = fd
    }
    private init(parent: SafeDirectory, name: String, missing: ArchiveError) throws {
        url = parent.url.appendingPathComponent(name, isDirectory: true)
        let fd = openat(parent.descriptor, name, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw errno == ENOENT ? missing : .invalid }
        descriptor = fd
    }
    deinit { close(descriptor) }
    func directory(_ name: String, missing: ArchiveError = .missing) throws -> SafeDirectory {
        guard !name.contains("/"), name != ".", name != "..", !name.isEmpty else { throw ArchiveError.invalid }
        return try SafeDirectory(parent: self, name: name, missing: missing)
    }
    func data(_ name: String, limit: Int = 16_777_216, missing: ArchiveError = .invalid) throws -> Data {
        guard !name.contains("/"), name != ".", name != "..", !name.isEmpty else { throw ArchiveError.invalid }
        let fd = openat(descriptor, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw errno == ENOENT ? missing : .invalid }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var attrs = stat()
        guard fstat(fd, &attrs) == 0, (attrs.st_mode & S_IFMT) == S_IFREG, attrs.st_nlink == 1,
            attrs.st_size >= 0, attrs.st_size <= limit,
            let data = try? handle.read(upToCount: Int(attrs.st_size) + 1), data.count == attrs.st_size
        else { throw ArchiveError.invalid }
        return data
    }

    func publish(_ bytes: Data, as name: String) throws {
        guard !name.contains("/"), name != ".", name != "..", !name.isEmpty else { throw ArchiveError.invalid }
        let temp = ".writing-" + UUID().key
        let fd = openat(descriptor, temp, O_WRONLY | O_CLOEXEC | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw ArchiveError.invalid }
        defer { _ = unlinkat(descriptor, temp, 0) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try file.write(contentsOf: bytes)
        try file.synchronize()
        try file.close()
        guard renameat(descriptor, temp, descriptor, name) == 0 else { throw ArchiveError.invalid }
    }
}

package struct ArchivedImage: Codable, Sendable {
    package let path: String
    package let width: Int
    package let height: Int
    package let number: Int
    package let full: Bool
}

package final class ArchiveReader {
    private let folder: SafeDirectory
    package let session: Session

    package init(root: URL = Product.home, id: String) throws {
        guard let key = UUID.canonical(id)?.key else { throw ArchiveError.usage }
        let dir = try SafeDirectory(root).directory("sessions").directory(key)
        folder = dir
        session = try Self.read(dir, expected: key)
    }
    static func read(_ dir: SafeDirectory, expected: String) throws -> Session {
        let data = try dir.data("session.json", limit: 48 * 1024 * 1024)
        guard let decoded = try? Coding.decoder.decode(Session.self, from: data),
            decoded.sessionID == expected, decoded.schemaVersion == Product.schema,
            (decoded.appVersion ?? "1.0.0").range(of: #"^\d{1,5}\.\d{1,5}\.\d{1,5}$"#, options: .regularExpression)
                != nil,
            (0...604_800_000).contains(decoded.durationMs),
            decoded.audio == nil || decoded.audio == "audio.m4a",
            decoded.audioExpiresAt == nil || (decoded.audio != nil && decoded.status == .complete),
            decoded.markers.count <= 100_000, decoded.actions.count <= 1_000_000,
            Set(decoded.markers.map(\.number)).count == decoded.markers.count,
            Set(decoded.markers.map(\.id)).count == decoded.markers.count
        else { throw ArchiveError.invalid }
        var prior: (Int, Int) = (-1, -1)
        for marker in decoded.markers {
            let assets = marker.assets
            guard marker.number > 0, marker.sequence == marker.number,
                (0...decoded.durationMs).contains(marker.offsetMs), (marker.offsetMs, marker.sequence) > prior,
                assets.crop == nil || assets.crop == Assets.path(marker.number, full: false),
                assets.window == nil || (assets.crop != nil && assets.window == Assets.path(marker.number, full: true)),
                assets.cropRectPt?.valid != false, assets.targetInCropPx?.valid != false,
                assets.pointInCropPx?.valid != false, marker.screenPointPt?.valid != false,
                marker.regionPt?.valid != false, marker.kind != .element || marker.regionPt == nil,
                marker.kind != .region || marker.regionPt != nil || marker.protected
            else { throw ArchiveError.invalid }
            prior = (marker.offsetMs, marker.sequence)
        }
        var lastEnd = 0
        for span in decoded.speech {
            guard span.startMs >= lastEnd, span.endMs >= span.startMs, span.endMs <= decoded.durationMs,
                (span.words ?? []).allSatisfy({
                    $0.startMs >= span.startMs && $0.startMs <= $0.endMs && $0.endMs <= span.endMs
                })
            else { throw ArchiveError.invalid }
            lastEnd = span.endMs
        }
        guard
            decoded.actions.allSatisfy({
                (0...decoded.durationMs).contains($0.offsetMs) && ($0.endMs ?? $0.offsetMs) >= $0.offsetMs
                    && ($0.endMs ?? $0.offsetMs) <= decoded.durationMs
            })
        else { throw ArchiveError.invalid }
        let safe = Sanitizer.session(decoded)
        // Do not allow metadata to smuggle a second prompt into a saved archive.
        guard safe == decoded else { throw ArchiveError.invalid }
        return safe
    }
    package func marker(_ n: Int) throws -> Marker {
        guard n > 0 else { throw ArchiveError.usage }
        guard let m = session.markers.first(where: { $0.number == n }) else { throw ArchiveError.marker }
        return m
    }
    package func prompt() throws -> String {
        let raw = try folder.data("prompt.md", missing: .unavailable)
        guard let text = String(data: raw, encoding: .utf8), !text.isEmpty,
            raw.digest == session.promptSHA256
        else { throw ArchiveError.invalid }
        return text
    }
    package func audioData(now: Date = Date()) throws -> Data {
        guard session.audio != nil, session.audioExpiresAt.map({ now < $0 }) ?? true else {
            throw ArchiveError.unavailable
        }
        return try folder.data("audio.m4a", limit: 536_870_912, missing: .unavailable)
    }
    private static let imageLimit = 128 * 1024 * 1024

    private static func present(_ relative: String, in directory: SafeDirectory) -> Bool {
        let name = String(relative.dropFirst("captures/".count))
        var info = stat()
        return fstatat(directory.descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0
            && info.st_mode & S_IFMT == S_IFREG && info.st_nlink == 1
            && info.st_size > 0 && info.st_size <= imageLimit
    }

    /// Only for the selected history entry. Inspect file metadata without opening images.
    package func captureModes() -> [UUID: ImageMode] {
        guard let directory = try? folder.directory("captures") else { return [:] }
        var result: [UUID: ImageMode] = [:]
        for marker in session.markers where marker.canHaveImage {
            guard let crop = marker.assets.crop, Self.present(crop, in: directory) else { continue }
            let window = marker.assets.window.map { Self.present($0, in: directory) } ?? false
            result[marker.id] = window ? .window : .crop
        }
        return result
    }

    /// A hint may check a bounded number of declared files, never their contents.
    /// The actual screenshot command still validates the opened descriptor and PNG.
    package func firstAvailableCapture(full: Bool) -> Marker? {
        guard let directory = try? folder.directory("captures") else { return nil }
        var remaining = 64
        for marker in session.markers where marker.canHaveImage {
            guard let relative = full ? marker.assets.window : marker.assets.crop,
                relative == Assets.path(marker.number, full: full)
            else { continue }
            if Self.present(relative, in: directory) { return marker }
            remaining -= 1
            if remaining == 0 { break }
        }
        return nil
    }

    private func image(_ number: Int, full: Bool, annotate: Bool = false) throws -> (ArchivedImage, Data) {
        let marker = try marker(number)
        guard marker.canHaveImage, let relative = full ? marker.assets.window : marker.assets.crop,
            relative == Assets.path(number, full: full)
        else { throw ArchiveError.unavailable }
        let directory = try folder.directory("captures", missing: .unavailable)
        let name = String(relative.dropFirst("captures/".count))
        let data = try directory.data(name, limit: Self.imageLimit, missing: .unavailable)
        guard let (w, h) = Self.pngSize(data) else { throw ArchiveError.invalid }
        func canonicalPath(_ path: String) throws -> String {
            guard let pointer = realpath(path, nil) else { throw ArchiveError.invalid }
            defer { free(pointer) }
            return String(cString: pointer)
        }
        let actual = try canonicalPath(directory.url.appendingPathComponent(name).path)
        let root = try canonicalPath(folder.url.path)
        guard actual == root + "/" + relative else { throw ArchiveError.invalid }
        let original = ArchivedImage(path: actual, width: w, height: h, number: number, full: full)
        // The derivative follows the same retention and deletion rules as this take. Never read it
        // as a source, even on repeat requests or when restoring a recording.
        guard full, annotate, let marked = WindowAnnotation.render(data, for: marker) else { return (original, data) }
        let preview = "\(number)-window-marked.png"
        // Read-only archives can still serve the original.
        do { try directory.publish(marked, as: preview) } catch { return (original, data) }
        let path = try canonicalPath(directory.url.appendingPathComponent(preview).path)
        guard path == root + "/captures/" + preview else { throw ArchiveError.invalid }
        return (ArchivedImage(path: path, width: w, height: h, number: number, full: true), marked)
    }
    static func pngSize(_ data: Data) -> (Int, Int)? {
        guard !data.isEmpty, data.count <= 128 * 1024 * 1024,
            let src = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetType(src) as String? == UTType.png.identifier,
            CGImageSourceGetCount(src) == 1,
            let properties = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
            let w = properties[kCGImagePropertyPixelWidth] as? Int,
            let h = properties[kCGImagePropertyPixelHeight] as? Int,
            w > 0, h > 0, w <= 65_536, h <= 65_536, w * h < 200_000_000,
            CGImageSourceGetStatus(src) == .statusComplete
        else { return nil }
        return (w, h)
    }
    package func cropData(_ number: Int) throws -> Data { try image(number, full: false).1 }
    package func screenshot(_ number: Int, full: Bool = false, original: Bool = false) throws -> ArchivedImage {
        try image(number, full: full, annotate: full && !original).0
    }
    package func snapshot() throws -> Snapshot {
        var images = [Int: ImagePair]()
        var restored = session
        for i in session.markers.indices {
            let m = session.markers[i]
            guard m.assets.crop != nil else { continue }
            do {
                let crop = try image(m.number, full: false).1
                images[m.number] = ImagePair(crop: crop)
                if m.assets.window != nil {
                    images[m.number]?.window = try image(m.number, full: true).1
                }
            } catch ArchiveError.unavailable {
                // Missing optional pixels should not strand a recoverable voice recording.
                // Unsafe paths, invalid files and permission errors still fail closed.
                if images[m.number] == nil {
                    restored.markers[i].assets = Assets()
                } else {
                    restored.markers[i].assets.window = nil
                }
                restored.markers[i].warnings.append(.assetMissing)
            }
        }
        return Snapshot(restored, images: images)
    }
}

/// Explicit preview of one archive, including v0.4.0. No image paths are followed.
package struct LegacyReview: Sendable {
    package let date: Date
    package let duration: Double
    package let text: String
    package static func open(_ url: URL) throws -> LegacyReview {
        struct Record: Decodable {
            let createdAt: Date
            let duration: Double
            let engine: String
            let blocks: [Ignored]
            let events: [Ignored]
        }
        struct Ignored: Decodable {}
        let folder = try SafeDirectory(url)
        let json = try folder.data("session.json", limit: 48 * 1024 * 1024)
        struct Version: Decodable { let schemaVersion: Int? }
        if try Coding.decoder.decode(Version.self, from: json).schemaVersion != nil {
            let session = try ArchiveReader.read(folder, expected: folder.url.lastPathComponent)
            let raw = try folder.data("prompt.md")
            guard raw.digest == session.promptSHA256, let text = String(data: raw, encoding: .utf8), !text.isEmpty
            else { throw ArchiveError.invalid }
            return LegacyReview(date: session.createdAt, duration: Double(session.durationMs) / 1000, text: text)
        }
        let record = try Coding.decoder.decode(Record.self, from: json)
        guard let text = String(data: try folder.data("prompt.md"), encoding: .utf8), record.duration >= 0 else {
            throw ArchiveError.invalid
        }
        return LegacyReview(date: record.createdAt, duration: record.duration, text: text)
    }
}
