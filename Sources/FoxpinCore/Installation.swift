import Darwin
import Foundation

package enum Resources {
    package static var executable: URL {
        (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
    }
    package static var directory: URL {
        let contents = executable.deletingLastPathComponent().deletingLastPathComponent()
        if contents.lastPathComponent == "Contents" { return contents.appendingPathComponent("Resources") }
        #if DEBUG
            return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Resources")
        #else
            return contents.appendingPathComponent("Resources")
        #endif
    }
    package static var skill: URL {
        var root = directory
        #if DEBUG
            if directory.deletingLastPathComponent().lastPathComponent != "Contents" {
                root = directory.deletingLastPathComponent()
            }
        #endif
        return root.appendingPathComponent("Skills/\(Product.skill)/SKILL.md")
    }
    package static var cli: URL {
        directory.deletingLastPathComponent().appendingPathComponent("Helpers/foxpin")
    }
    package static func installCLI(binary: URL = cli, bin: URL? = nil) throws -> URL {
        let target = binary.resolvingSymlinksInPath()
        guard FileManager.default.isExecutableFile(atPath: target.path) else { throw ArchiveError.unavailable }
        let dir = bin ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let link = dir.appendingPathComponent("foxpin")
        if let existing = try? FileManager.default.destinationOfSymbolicLink(atPath: link.path), existing == target.path
        {
            return link
        }
        guard symlink(target.path, link.path) == 0 else { throw errno == EEXIST ? ArchiveError.conflict : .invalid }
        return link
    }
}

package enum Agent: String, CaseIterable, Codable, Sendable {
    case codex, claude
    package var base: String { self == .codex ? ".agents" : ".claude" }
}
package struct SkillInstaller {
    package enum State: String, Codable {
        case absent, installed, outdated, modified, unmanaged
        package var label: String {
            switch self {
            case .absent: localizedText("absent")
            case .installed: localizedText("installé")
            case .outdated: localizedText("à mettre à jour")
            case .modified: localizedText("modifié")
            case .unmanaged: localizedText("non géré")
            }
        }
    }
    package var home: URL
    package var source: URL
    package init(home: URL? = nil, source: URL = Resources.skill) {
        if let home {
            self.home = home
        } else if let custom = ProcessInfo.processInfo.environment["FOXPIN_SKILL_HOME"], custom.hasPrefix("/") {
            self.home = URL(fileURLWithPath: custom)
        } else {
            self.home = FileManager.default.homeDirectoryForCurrentUser
        }
        self.source = source
    }
    private let file = "SKILL.md"
    private let receipt = ".foxpin-managed"
    package func folder(_ agent: Agent) -> URL { home.appendingPathComponent("\(agent.base)/skills/\(Product.skill)") }
    private func expected() throws -> Data {
        guard let data = try? Data(contentsOf: source), data.count < 65536,
            String(decoding: data, as: UTF8.self).hasPrefix("---\nname: \(Product.skill)\n")
        else { throw ArchiveError.unavailable }
        return data
    }
    package func status(_ agent: Agent) -> State {
        let url = folder(agent)
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return errno == ENOENT ? .absent : .unmanaged }
        guard let dir = try? SafeDirectory(url), let receipt = try? dir.data(receipt, limit: 128),
            let recorded = String(data: receipt, encoding: .utf8), recorded.hasPrefix("foxpin/1 ")
        else { return .unmanaged }
        guard let current = try? dir.data(file, limit: 65536), recorded == "foxpin/1 \(current.digest)" else {
            return .modified
        }
        return current == (try? expected()) ? .installed : .outdated
    }
    @discardableResult
    package func install(_ agent: Agent) throws -> State {
        let status = status(agent)
        guard status != .installed else { return .installed }
        guard status == .absent || status == .outdated else { throw ArchiveError.conflict }
        let bytes = try expected()
        let dir = folder(agent)
        try FileManager.default.createDirectory(at: dir.deletingLastPathComponent(), withIntermediateDirectories: true)
        if status == .absent {
            guard mkdir(dir.path, 0o700) == 0 else { throw ArchiveError.conflict }
        }
        let fileURL = dir.appendingPathComponent(file)
        let receiptURL = dir.appendingPathComponent(receipt)
        let oldBytes = try? SafeDirectory(dir).data(file, limit: 65536)
        do {
            try ArchiveStore.writePrivate(bytes, to: fileURL)
            try ArchiveStore.writePrivate(Data("foxpin/1 \(bytes.digest)".utf8), to: receiptURL)
        } catch {
            if let oldBytes {
                try? ArchiveStore.writePrivate(oldBytes, to: fileURL)
            } else {
                _ = unlink(fileURL.path)
                _ = rmdir(dir.path)
            }
            throw ArchiveError.invalid
        }
        return .installed
    }
    @discardableResult
    package func uninstall(_ agent: Agent) throws -> State {
        switch status(agent) {
        case .absent: return .absent
        case .modified, .unmanaged: throw ArchiveError.conflict
        case .installed, .outdated: break
        }
        let dir = folder(agent)
        guard unlink(dir.appendingPathComponent(file).path) == 0, unlink(dir.appendingPathComponent(receipt).path) == 0
        else { throw ArchiveError.invalid }
        _ = rmdir(dir.path)  // Fails harmlessly if other files remain.
        return .absent
    }
}
