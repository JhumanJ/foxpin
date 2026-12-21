import Darwin
import FluidAudio
import Foundation
import FoxpinCore

/// The app and its CLI share this cache. Never remove the models parent or
/// FluidAudio's system-wide cache. Only the local folder name is authoritative.
struct ParakeetCache: Sendable {
    let root: URL
    var parent: URL { root.appendingPathComponent("models", isDirectory: true) }
    var directory: URL { parent.appendingPathComponent(Repo.parakeetUltra.folderName, isDirectory: true) }
    private var pending: URL { directory.appendingPathComponent(".foxpin-incomplete") }

    private func checkedDirectory(_ url: URL) throws -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            if errno == ENOENT { return false }
            throw ArchiveError.invalid
        }
        guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid() else { throw ArchiveError.invalid }
        return true
    }

    var state: Parakeet.ModelState {
        guard (try? checkedDirectory(root) && checkedDirectory(parent) && checkedDirectory(directory)) == true
        else { return .missing }
        guard !FileManager.default.fileExists(atPath: pending.path), complete else { return .partial }
        return .installed
    }

    // modelsExist alone also accepts half-written .mlmodelc directories.
    var complete: Bool {
        guard AsrModels.modelsExist(at: directory, version: .ultra) else { return false }
        let fm = FileManager.default
        for name in ModelNames.ASR.requiredModelsV3() {
            let bundle = directory.appendingPathComponent(name)
            guard (try? checkedDirectory(bundle)) == true,
                fm.fileExists(atPath: bundle.appendingPathComponent("coremldata.bin").path),
                let contents = fm.enumerator(atPath: bundle.path)
            else { return false }
            for case let file as String in contents where file.hasSuffix(".partial") { return false }
        }
        return true
    }

    func prepare() throws {
        try ArchiveStore.ensurePrivate(root)
        try ArchiveStore.ensurePrivate(parent)
    }

    /// The lock is also held by a CLI transcription. Never wait for another
    /// process while the user is trying to manage files.
    func withLock<T>(exclusive: Bool, _ work: () async throws -> T) async throws -> T {
        guard try checkedDirectory(root), try checkedDirectory(parent) else { throw Reason.localModel }
        let fd = open(parent.path, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw ArchiveError.invalid }
        defer { close(fd) }
        guard flock(fd, (exclusive ? LOCK_EX : LOCK_SH) | LOCK_NB) == 0 else { throw Reason.busy }
        return try await work()
    }

    func beginTransfer() throws {
        try ArchiveStore.ensurePrivate(directory)
        try ArchiveStore.writePrivate(Data(), to: pending)
    }

    func didValidate() throws {
        try FileManager.default.removeItem(at: pending)
    }

    func discardEmptyTransfer() {
        let fm = FileManager.default
        if (try? fm.contentsOfDirectory(atPath: directory.path)) == [pending.lastPathComponent] {
            try? fm.removeItem(at: pending)
            _ = rmdir(directory.path)
        }
    }

    func remove(unload: () async -> Void = {}) async throws {
        guard try checkedDirectory(root), try checkedDirectory(parent) else { return }
        try await withLock(exclusive: true) {
            guard try checkedDirectory(directory) else { return }
            await unload()
            guard try checkedDirectory(directory) else { return }
            try FileManager.default.removeItem(at: directory)
            guard try !checkedDirectory(directory) else { throw ArchiveError.invalid }
        }
    }
}
