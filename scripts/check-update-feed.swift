import Foundation
import Sparkle

/// Information-only Sparkle discovery. No installation, app launch or user interaction.
@main @MainActor
final class Probe: NSObject, SPUUpdaterDelegate {
    private var item: SUAppcastItem?
    private var finished = false
    private var failure: Error?

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("Foxpin update probe: \(message)\n".utf8))
        exit(1)
    }

    static func main() {
        do { try check() } catch { fail(String(describing: error)) }
    }

    private static func check() throws {
        let host = Bundle.main
        guard CommandLine.arguments.count == 4, host.bundleIdentifier == "net.nahum.foxpin",
            let domain = host.infoDictionary?["SUDefaultsDomain"] as? String,
            domain.hasPrefix("net.nahum.foxpin.probe."),
            host.infoDictionary?["SUEnableAutomaticChecks"] as? Bool == false,
            host.infoDictionary?["SUAllowsAutomaticUpdates"] as? Bool == false,
            host.infoDictionary?["SURequireSignedFeed"] as? Bool == true,
            host.infoDictionary?["SURequireFeedBundleIdentifier"] as? Bool == true,
            let version = host.infoDictionary?["CFBundleShortVersionString"] as? String
        else { fail("Expected the isolated Foxpin release probe.") }
        let build = CommandLine.arguments[1]
        let notes = try String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let probe = Probe()
        let driver = SPUStandardUserDriver(hostBundle: host, delegate: nil)
        let updater = SPUUpdater(hostBundle: host, applicationBundle: host, userDriver: driver, delegate: probe)
        try updater.start()
        guard !updater.automaticallyChecksForUpdates, !updater.automaticallyDownloadsUpdates else {
            fail("Automatic updates must be disabled.")
        }

        // Change only the probe suite. Disable the timer before the first run loop turn.
        for enabled in [true, false] {
            updater.automaticallyChecksForUpdates = enabled
            let saved = UserDefaults.standard.persistentDomain(forName: domain)
            guard updater.automaticallyChecksForUpdates == enabled,
                saved?["SUEnableAutomaticChecks"] as? Bool == enabled,
                updater.updateCheckInterval == 86400, !updater.automaticallyDownloadsUpdates
            else { fail("Sparkle did not persist the daily update preference in the isolated suite.") }
        }

        updater.checkForUpdateInformation()
        let deadline = Date().addingTimeInterval(60)
        while !probe.finished && Date() < deadline {
            RunLoop.main.run(mode: .default, before: deadline)
        }
        guard probe.finished else { fail("Sparkle timed out.") }
        if let error = probe.failure { fail(String(describing: error)) }
        guard let item = probe.item else { fail("Sparkle did not find an update.") }
        guard item.signingValidationStatus == .succeeded else { fail("Invalid or missing appcast signature.") }
        guard item.versionString == build, item.displayVersionString == version,
            item.fileURL?.absoluteString
                == "https://github.com/JhumanJ/foxpin/releases/download/v\(version)/Foxpin.dmg",
            item.contentLength > 0, !notes.isEmpty, item.itemDescription == notes,
            item.itemDescriptionFormat == "plain-text"
        else { fail("Unexpected version, URL, size or release notes.") }
        print("Sparkle persisted daily checks on/off in the isolated suite.")
        print("Sparkle verified the signed Foxpin \(version) feed, build \(build), DMG URL and release notes.")
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        let source = CommandLine.arguments[3]
        return source.isEmpty ? updater.hostBundle.infoDictionary?["SUFeedURL"] as? String : source
    }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard updateCheck == .updateInformation else { throw CocoaError(.userCancelled) }
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        self.item = item
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        failure = error
        finished = true
    }
}
