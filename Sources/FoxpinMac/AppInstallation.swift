import Darwin
import Foundation
import FoxpinCore
import Security

/// All writes are confined to the user's Applications folder. Stage beside
/// the destination so even a copy from a mounted image can be published atomically.
package struct AppInstallation: Sendable {
    package enum Failure: Error, LocalizedError, Equatable {
        case invalidBundle, conflict, unavailable, copyFailed
        case needsConfirmation(Data)
        package var errorDescription: String? {
            switch self {
            case .invalidBundle: localizedText("Cette copie de Foxpin est incomplète ou sa signature est invalide.")
            case .conflict:
                localizedText("Un autre élément porte déjà ce nom dans Applications. Rien n’a été remplacé.")
            case .unavailable:
                localizedText(
                    "Foxpin ne peut pas écrire dans vos Applications. Vous pouvez continuer depuis ce dossier.")
            case .copyFailed: localizedText("Impossible de copier Foxpin. Vérifiez l’espace disponible et réessayez.")
            case .needsConfirmation: localizedText("Une autre version de Foxpin est déjà installée.")
            }
        }
    }

    package let source: URL
    package let destination: URL
    private let applications: URL
    private let sharedApplications: URL
    package init(
        source: URL = Bundle.main.bundleURL, home: URL = FileManager.default.homeDirectoryForCurrentUser,
        sharedApplications: URL = URL(fileURLWithPath: "/Applications", isDirectory: true)
    ) {
        self.sharedApplications = sharedApplications
        self.source = source.standardizedFileURL
        applications = home.appendingPathComponent("Applications", isDirectory: true)
        destination = applications.appendingPathComponent("Foxpin.app", isDirectory: true)
    }

    package var displayPath: String {
        (source.path as NSString).abbreviatingWithTildeInPath
    }

    package var isReadOnlyVolume: Bool {
        (try? source.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true
    }

    // URL resource values may follow the final link for directory URLs.
    private static func isDirectory(_ url: URL) -> Bool {
        var entry = stat()
        return lstat(url.path, &entry) == 0 && entry.st_mode & S_IFMT == S_IFDIR
    }
    package var inApplications: Bool {
        let path = source.resolvingSymlinksInPath().path
        let paths = [applications, sharedApplications]
        return paths.contains { Self.isDirectory($0) && path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }
    }

    /// Check the sealed bundle and its nested CLI, even for a locally signed build.
    /// The code directory hash identifies the exact reviewed version on re-entry.
    static func signature(of app: URL) throws -> Data {
        guard app.pathExtension == "app",
            isDirectory(app),
            let info = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
            let plist = try? PropertyListSerialization.propertyList(from: info, format: nil) as? [String: Any],
            plist["CFBundleIdentifier"] as? String == Product.bundleID,
            plist["CFBundleExecutable"] as? String == "Foxpin",
            FileManager.default.isExecutableFile(atPath: app.appendingPathComponent("Contents/Helpers/foxpin").path)
        else { throw Failure.invalidBundle }
        var code: SecStaticCode?
        var attributes: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSCheckNestedCode | kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
            SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess,
            SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &attributes)
                == errSecSuccess,
            let hash = (attributes as? [String: Any])?[kSecCodeInfoUnique as String] as? Data, !hash.isEmpty
        else { throw Failure.invalidBundle }
        return hash
    }

    /// Reopening the disk image after a Finder drag should launch that same
    /// signed build. The built-in installer still writes only to ~/Applications.
    package func identicalInstallation() -> URL? {
        guard !inApplications, Self.isDirectory(source.deletingLastPathComponent()) else { return nil }
        let candidates = [sharedApplications.appendingPathComponent("Foxpin.app", isDirectory: true), destination]
            .filter { Self.isDirectory($0.deletingLastPathComponent()) && Self.isDirectory($0) }
        guard !candidates.isEmpty, let original = try? Self.signature(of: source) else { return nil }
        return candidates.first { (try? Self.signature(of: $0)) == original }
    }

    package func install(replacing approved: Data? = nil) throws -> URL {
        try install(replacing: approved) { previous in
            try FileManager.default.trashItem(at: previous, resultingItemURL: nil)
        }
    }

    func install(replacing approved: Data?, retire: (URL) throws -> Void) throws -> URL {
        let fm = FileManager.default
        let identity = try Self.signature(of: source)
        if inApplications { return source }
        do {
            try fm.createDirectory(at: applications, withIntermediateDirectories: false)
        } catch {
            guard (try? applications.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            else { throw Failure.unavailable }
        }
        guard Self.isDirectory(applications),
            fm.isWritableFile(atPath: applications.path)
        else { throw Failure.unavailable }
        if fm.fileExists(atPath: destination.path) {
            guard let current = try? Self.signature(of: destination) else { throw Failure.conflict }
            if current == identity { return destination }
            guard approved == current else { throw Failure.needsConfirmation(current) }
        } else if approved != nil {
            throw Failure.conflict
        }
        let stage = applications.appendingPathComponent(".Foxpin-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(
                at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } catch { throw Failure.unavailable }
        var keepPrevious = false
        defer { if !keepPrevious { try? fm.removeItem(at: stage) } }
        let copy = stage.appendingPathComponent("Foxpin.app", isDirectory: true)
        do { try fm.copyItem(at: source, to: copy) } catch { throw Failure.copyFailed }
        guard try Self.signature(of: copy) == identity else { throw Failure.invalidBundle }

        if let approved {
            guard (try? Self.signature(of: destination)) == approved,
                renamex_np(copy.path, destination.path, UInt32(RENAME_SWAP)) == 0
            else { throw Failure.conflict }
            // Never remove a displaced item through temporary-directory cleanup.
            keepPrevious = true
            do {
                guard (try? Self.signature(of: copy)) == approved else { throw Failure.conflict }
                try retire(copy)
                keepPrevious = false
            } catch {
                if renamex_np(copy.path, destination.path, UInt32(RENAME_SWAP)) == 0 { keepPrevious = false }
                throw Failure.conflict
            }
        } else {
            guard renamex_np(copy.path, destination.path, UInt32(RENAME_EXCL)) == 0
            else { throw errno == EEXIST ? Failure.conflict : Failure.copyFailed }
        }
        return destination
    }
}
