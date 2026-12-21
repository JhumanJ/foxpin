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
    private let helper = "sources.py"
    private let receipt = ".foxpin-managed"
    package func folder(_ agent: Agent) -> URL { home.appendingPathComponent("\(agent.base)/skills/\(Product.skill)") }

    private struct Files: Equatable {
        let guide: Data
        let tool: Data?
        var record: Data {
            if let tool { return Data("foxpin/2 \(guide.digest) \(tool.digest)".utf8) }
            return Data("foxpin/1 \(guide.digest)".utf8)
        }
    }

    private func expected() throws -> Files {
        guard let directory = try? SafeDirectory(source.deletingLastPathComponent()),
            let guide = try? directory.data(source.lastPathComponent, limit: 65536),
            String(decoding: guide, as: UTF8.self).hasPrefix("---\nname: \(Product.skill)\n"),
            let tool = try? directory.data(helper, limit: 65536), !tool.isEmpty
        else { throw ArchiveError.unavailable }
        return Files(guide: guide, tool: tool)
    }
    package var available: Bool { (try? expected()) != nil }

    private func inspect(_ agent: Agent) -> (State, Files?) {
        let url = folder(agent)
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return (errno == ENOENT ? .absent : .unmanaged, nil) }
        guard let dir = try? SafeDirectory(url), let record = try? dir.data(receipt, limit: 160),
            record.starts(with: "foxpin/1 ".utf8) || record.starts(with: "foxpin/2 ".utf8)
        else { return (.unmanaged, nil) }
        guard let current = try? dir.data(file, limit: 65536) else { return (.modified, nil) }
        let tool: Data?
        do {
            tool = try dir.data(helper, limit: 65536, missing: .missing)
        } catch ArchiveError.missing {
            tool = nil
        } catch { return (.modified, nil) }
        // A v1 receipt owns only the guide. Never overwrite an unrelated script on migration.
        let files = Files(guide: current, tool: tool)
        guard record == files.record else { return (.modified, nil) }
        return (files == (try? expected()) ? .installed : .outdated, files)
    }
    package func status(_ agent: Agent) -> State { inspect(agent).0 }

    @discardableResult
    package func install(_ agent: Agent) throws -> State {
        let (status, previous) = inspect(agent)
        guard status != .installed else { return .installed }
        guard status == .absent || status == .outdated else { throw ArchiveError.conflict }
        let files = try expected()
        guard let tool = files.tool else { throw ArchiveError.unavailable }
        let dir = folder(agent)
        try FileManager.default.createDirectory(at: dir.deletingLastPathComponent(), withIntermediateDirectories: true)
        if status == .absent {
            guard mkdir(dir.path, 0o700) == 0 else { throw ArchiveError.conflict }
        }
        let fileURL = dir.appendingPathComponent(file)
        let toolURL = dir.appendingPathComponent(helper)
        let receiptURL = dir.appendingPathComponent(receipt)
        var added = false
        do {
            if previous?.tool == nil {
                try tool.write(to: toolURL, options: .withoutOverwriting)
                added = true
                guard chmod(toolURL.path, 0o600) == 0 else { throw ArchiveError.invalid }
            } else {
                try ArchiveStore.writePrivate(tool, to: toolURL)
            }
            try ArchiveStore.writePrivate(files.guide, to: fileURL)
            try ArchiveStore.writePrivate(files.record, to: receiptURL)
        } catch {
            if added { _ = unlink(toolURL.path) }
            if let previous {
                if let prior = previous.tool { try? ArchiveStore.writePrivate(prior, to: toolURL) }
                try? ArchiveStore.writePrivate(previous.guide, to: fileURL)
                try? ArchiveStore.writePrivate(previous.record, to: receiptURL)
            } else {
                _ = unlink(fileURL.path)
                _ = unlink(receiptURL.path)
                _ = rmdir(dir.path)
            }
            throw ArchiveError.invalid
        }
        return .installed
    }
    @discardableResult
    package func uninstall(_ agent: Agent) throws -> State {
        let (state, files) = inspect(agent)
        switch state {
        case .absent: return .absent
        case .modified, .unmanaged: throw ArchiveError.conflict
        case .installed, .outdated: break
        }
        let dir = folder(agent)
        if files?.tool != nil, unlink(dir.appendingPathComponent(helper).path) != 0 { throw ArchiveError.invalid }
        guard unlink(dir.appendingPathComponent(file).path) == 0, unlink(dir.appendingPathComponent(receipt).path) == 0
        else { throw ArchiveError.invalid }
        _ = rmdir(dir.path)  // Fails harmlessly if other files remain.
        return .absent
    }
}
