import Foundation
import Testing

@testable import FoxpinCore

struct PreferencesTests {
    @Test func microphoneSelectionIsLocalAndOptionalAcrossUpgrades() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        var settings = try Preferences.load(root: home)
        #expect(settings.microphoneUID == nil)
        settings.engine = .openAI
        settings.hasSeenGuide = true
        try settings.save(root: home)
        let file = home.appendingPathComponent("preferences.json")
        // A Mac running an earlier release has no override.
        #expect(!String(decoding: try Data(contentsOf: file), as: UTF8.self).contains("microphoneUID"))
        var restored = try Preferences.load(root: home)
        #expect(restored == settings)
        restored.microphoneUID = "AudioDevice:USB:input"
        try restored.save(root: home)
        var pinned = try Preferences.load(root: home)
        #expect(pinned.microphoneUID == "AudioDevice:USB:input")
        pinned.microphoneUID = nil
        try pinned.save(root: home)
        #expect(try Preferences.load(root: home) == settings)
    }

    @Test func optionalGuideStepsPersistWithoutEnablingAnything() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        var settings = Preferences()
        settings.beginGuide()
        #expect(settings.contextStep == .capture)
        settings.resumeAccess = "ScreenCapture"
        settings.resumeInGuide = true
        try settings.save(root: home)
        var resumed = try Preferences.load(root: home)
        resumed.beginGuide()
        #expect(resumed == settings)
        #expect(resumed.contextStep == .capture)
        // Only a deliberate choice or confirmed grant in Studio can finish this step.
        settings.advanceGuide()
        #expect(settings.contextStep == .chrome)
        settings.resumeAccess = nil
        settings.resumeInGuide = nil
        try settings.save(root: home)
        var next = try Preferences.load(root: home)
        next.beginGuide()
        #expect(next.contextStep == .chrome)
        next.advanceGuide()
        try next.save(root: home)
        var finished = try Preferences.load(root: home)
        finished.beginGuide()
        var earlier = Preferences()
        earlier.hasSeenGuide = true
        #expect(finished == earlier)
        earlier.beginGuide()
        #expect(earlier == finished)
        #expect(!finished.chrome && finished.origins.isEmpty && finished.contextStep == nil)
    }

    @Test func guideRespectsExplicitImageAndChromeSettings() {
        var settings = Preferences()
        settings.imageMode = .off
        settings.localSites = false
        settings.beginGuide()
        #expect(settings.contextStep == .chrome)
        settings.advanceGuide()
        #expect(settings.contextStep == nil && settings.imageMode == .off && !settings.localSites)
    }

    @Test func enabledChromeStillGetsSetupOnce() throws {
        var original = Preferences()
        original.chrome = true
        original.localSites = false
        original.origins = ["https://example.org"]
        var current = original
        current.beginGuide()
        #expect(current.contextStep == .capture)
        current.advanceGuide()
        #expect(current.contextStep == .chrome)
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        try current.save(root: home)
        var resumed = try Preferences.load(root: home)
        resumed.beginGuide()
        #expect(resumed == current)
        resumed.advanceGuide()
        resumed.beginGuide()
        original.hasSeenGuide = true
        #expect(resumed == original)
    }

    @Test func resumingOnePermissionDoesNotRestartCompletedGuide() {
        for request in ["ScreenCapture", "Automation"] {
            var old = Preferences()
            old.hasSeenGuide = true
            old.chrome = true
            old.imageMode = .off
            old.resumeAccess = request
            old.resumeInGuide = true
            var resumed = old
            resumed.beginGuide()
            #expect(resumed.contextStep == nil && resumed == old)
        }
    }

    @Test func firstRunAfterRenameOnlyReadsFormerSettings() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let source = home.appendingPathComponent("Ancienne version")
        let root = home.appendingPathComponent("Foxpin")
        var earlier = Preferences()
        earlier.engine = .local
        earlier.undoKey = "B"
        earlier.retention = 90
        earlier.requireControl = true
        earlier.excludedDomains = "prive.example"
        earlier.strict = true
        earlier.hasSeenGuide = true
        earlier.resumeAccess = "ScreenCapture"
        try earlier.save(root: source)
        let oldBytes = try Data(contentsOf: source.appendingPathComponent("preferences.json"))
        let old = try ArchiveStore(root: source).save(Acceptance.snapshot())
        let restored = try Preferences.load(root: root, previous: source)
        earlier.hasSeenGuide = false
        earlier.resumeAccess = nil
        #expect(restored == earlier)
        #expect(Preferences.previousHome(for: root) == nil)
        #expect(!FileManager.default.fileExists(atPath: root.path))
        var local = restored
        local.retention = 1
        try local.save(root: root)
        #expect(try Preferences.load(root: root, previous: source) == local)
        #expect(try ArchiveStore(root: root).prune(days: 1) == 0)
        #expect(try Data(contentsOf: source.appendingPathComponent("preferences.json")) == oldBytes)
        let folder = source.appendingPathComponent("sessions/\(old.session.id)")
        #expect(try LegacyReview.open(folder).text == old.prompt)
        #expect(try ArchiveReader(root: source, id: old.session.id).screenshot(2).width == 284)
    }

    @Test func invalidConfigurationCannotSilentlyResetRetention() throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(try Preferences.load(root: root) == Preferences())
        let file = root.appendingPathComponent("preferences.json")
        for data in [Data("{".utf8), Data(repeating: 32, count: 65537)] {
            try data.write(to: file)
            #expect(throws: ArchiveError.invalid) { try Preferences.load(root: root) }
            #expect(try Data(contentsOf: file) == data)
        }
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(
            at: file, withDestinationURL: root.appendingPathComponent("unrelated"))
        #expect(throws: ArchiveError.invalid) { try Preferences.load(root: root) }
    }
}
