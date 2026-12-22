import AVFoundation
import AppKit
import Foundation
import FoxpinCore
import Testing

@testable import FoxpinMac

struct InstallationTests {
    private let fm = FileManager.default
    private func withHome(_ body: (URL) throws -> Void) throws {
        let home = fm.temporaryDirectory.appendingPathComponent("Foxpin test \(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: home, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: home) }
        try body(home)
    }

    /// Build a small, isolated app with the same bundle layout and a real ad-hoc
    /// signature. No production app, TCC grant or user installation is needed.
    private func fakeBundle(_ home: URL, version: String) throws -> URL {
        let bundle = home.appendingPathComponent("Sources \(version)/Foxpin.app")
        let contents = bundle.appendingPathComponent("Contents")
        for path in ["MacOS/Foxpin", "Helpers/foxpin"] {
            let item = contents.appendingPathComponent(path)
            try fm.createDirectory(at: item.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: item)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: item.path)
        }
        let info = [
            "CFBundleIdentifier": Product.bundleID, "CFBundleName": "Foxpin", "CFBundleExecutable": "Foxpin",
            "CFBundleVersion": version, "CFBundlePackageType": "APPL",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        for path in [contents.appendingPathComponent("Helpers/foxpin"), bundle] {
            let signer = Process()
            signer.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            signer.arguments = ["--force", "--sign", "-", "--timestamp=none", path.path]
            signer.standardError = FileHandle.nullDevice
            try signer.run()
            signer.waitUntilExit()
            try #require(signer.terminationStatus == 0)
        }
        return bundle
    }

    @Test func installAndRepeat() throws {
        try withHome { home in
            let source = try fakeBundle(home, version: "1")
            let installer = AppInstallation(source: source, home: home)
            #expect(!installer.inApplications)
            #expect(installer.identicalInstallation() == nil)
            #expect(!fm.fileExists(atPath: installer.destination.deletingLastPathComponent().path))
            let result = try installer.install()
            #expect(installer.identicalInstallation() == result)
            #expect(result.path == home.appendingPathComponent("Applications/Foxpin.app").path)
            #expect(try installer.install() == result)
            #expect(try AppInstallation.signature(of: source) == AppInstallation.signature(of: result))
            #expect(fm.isExecutableFile(atPath: result.appendingPathComponent("Contents/Helpers/foxpin").path))
            let installed = AppInstallation(source: result, home: home)
            #expect(installed.inApplications)
            #expect(installed.identicalInstallation() == nil)
            #expect(try installed.install() == result)
            #expect(try fm.contentsOfDirectory(atPath: result.deletingLastPathComponent().path) == ["Foxpin.app"])
            #expect(
                AppInstallation(source: URL(fileURLWithPath: "/Applications/Foxpin.app"), home: home).inApplications)
            #expect(
                !AppInstallation(source: home.appendingPathComponent("Applications test/Foxpin.app"), home: home)
                    .inApplications)
        }
    }

    @Test func reopeningDiskImageFindsOnlyTheExactBuildDraggedIntoApplications() throws {
        try withHome { home in
            let source = try fakeBundle(home, version: "2")
            let shared = home.appendingPathComponent("Shared Applications", isDirectory: true)
            let dragged = shared.appendingPathComponent("Foxpin.app", isDirectory: true)
            let plan = AppInstallation(source: source, home: home, sharedApplications: shared)
            try fm.createDirectory(at: shared, withIntermediateDirectories: false)
            try fm.copyItem(at: try fakeBundle(home, version: "1"), to: dragged)
            #expect(plan.identicalInstallation() == nil)
            try fm.removeItem(at: dragged)
            try fm.copyItem(at: source, to: dragged)
            #expect(plan.identicalInstallation() == dragged)
            #expect(!fm.fileExists(atPath: plan.destination.path))
            let installed = AppInstallation(source: dragged, home: home, sharedApplications: shared)
            #expect(installed.inApplications && installed.identicalInstallation() == nil)
            try Data("changed".utf8).write(to: dragged.appendingPathComponent("Contents/Helpers/foxpin"))
            #expect(plan.identicalInstallation() == nil)
            try fm.removeItem(at: dragged)
            try fm.createSymbolicLink(at: dragged, withDestinationURL: source)
            #expect(plan.identicalInstallation() == nil)
        }
    }

    @Test func identicalInstallationRejectsLinksAndDamagedCopies() throws {
        try withHome { home in
            let source = try fakeBundle(home, version: "1")
            let installer = AppInstallation(source: source, home: home)
            let destination = try installer.install()
            let folder = destination.deletingLastPathComponent()
            let link = home.appendingPathComponent("Alias.app")
            try fm.createSymbolicLink(at: link, withDestinationURL: source)
            #expect(AppInstallation(source: link, home: home).identicalInstallation() == nil)
            let parentLink = home.appendingPathComponent("Alias")
            try fm.createSymbolicLink(at: parentLink, withDestinationURL: source.deletingLastPathComponent())
            let indirect = AppInstallation(source: parentLink.appendingPathComponent("Foxpin.app"), home: home)
            #expect(indirect.identicalInstallation() == nil)

            try fm.removeItem(at: destination)
            try fm.createSymbolicLink(at: destination, withDestinationURL: source)
            #expect(installer.identicalInstallation() == nil)
            try fm.removeItem(at: destination)
            try fm.removeItem(at: folder)
            try fm.createSymbolicLink(at: folder, withDestinationURL: source.deletingLastPathComponent())
            #expect(installer.identicalInstallation() == nil)
            try fm.removeItem(at: folder)

            _ = try installer.install()
            let helper = "Contents/Helpers/foxpin"
            try Data("modified".utf8).write(to: destination.appendingPathComponent(helper))
            #expect(installer.identicalInstallation() == nil)
            try Data("modified".utf8).write(to: source.appendingPathComponent(helper))
            #expect(installer.identicalInstallation() == nil)
        }
    }

    @Test func preserveConflictAndRejectBrokenBundle() throws {
        try withHome { home in
            let source = try fakeBundle(home, version: "1")
            let installer = AppInstallation(source: source, home: home)
            let folder = installer.destination.deletingLastPathComponent()
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
            let other = installer.destination.appendingPathComponent("personal.txt")
            try fm.createDirectory(at: installer.destination, withIntermediateDirectories: false)
            try Data("data".utf8).write(to: other)
            #expect(throws: AppInstallation.Failure.conflict) { try installer.install() }
            #expect(try Data(contentsOf: other) == Data("data".utf8))
            try fm.removeItem(at: installer.destination)
            try fm.createSymbolicLink(at: installer.destination, withDestinationURL: source)
            #expect(throws: AppInstallation.Failure.conflict) { try installer.install() }
            try fm.removeItem(at: installer.destination)
            try fm.removeItem(at: folder)
            try fm.createSymbolicLink(at: folder, withDestinationURL: home)
            #expect(throws: AppInstallation.Failure.unavailable) { try installer.install() }
            try fm.removeItem(at: folder)
            try Data("modified".utf8).write(to: source.appendingPathComponent("Contents/Helpers/foxpin"))
            #expect(throws: AppInstallation.Failure.invalidBundle) { try installer.install() }
            #expect(!fm.fileExists(atPath: installer.destination.path))
        }
    }

    @Test func replaceOnlyWithConsentAndRollback() throws {
        try withHome { home in
            let first = try fakeBundle(home, version: "1")
            let other = try fakeBundle(home, version: "2")
            let result = try AppInstallation(source: first, home: home).install()
            let update = AppInstallation(source: other, home: home)
            let previous = try AppInstallation.signature(of: result)
            let candidate = try AppInstallation.signature(of: other)
            #expect(previous != candidate)
            #expect(update.identicalInstallation() == nil)
            #expect(throws: AppInstallation.Failure.needsConfirmation(previous)) { try update.install() }
            #expect(throws: AppInstallation.Failure.needsConfirmation(previous)) {
                try update.install(replacing: candidate)
            }
            #expect(throws: AppInstallation.Failure.conflict) {
                try update.install(replacing: previous) { _ in throw AppInstallation.Failure.unavailable }
            }
            #expect(try AppInstallation.signature(of: result) == previous)
            let retired = home.appendingPathComponent("Retired.app")
            let new = try update.install(replacing: previous) { url in try fm.moveItem(at: url, to: retired) }
            #expect(try AppInstallation.signature(of: retired) == previous)
            #expect(try AppInstallation.signature(of: new) == candidate)
            #expect(update.identicalInstallation() == new)
            #expect(AppInstallation(source: first, home: home).identicalInstallation() == nil)
            #expect(try fm.contentsOfDirectory(atPath: result.deletingLastPathComponent().path) == ["Foxpin.app"])
        }
    }

    @Test @MainActor func settingsRoutes() throws {
        for item in SystemAccess.allCases {
            let handler = try #require(NSWorkspace.shared.urlForApplication(toOpen: item.settingsURL))
            #expect(Bundle(url: handler)?.bundleIdentifier == "com.apple.systempreferences")
            #expect(item.settingsURL.query == "Privacy_" + item.rawValue)
        }
    }

    @Test func permissionActionsAfterRefusal() throws {
        for item in [SystemAccess.accessibility, .capture] {
            #expect(item.next(allowed: false, asked: false, mic: .authorized, automation: .authorized) == .request)
            #expect(item.next(allowed: false, asked: true, mic: .authorized, automation: .authorized) == .settings)
            #expect(item.next(allowed: true, asked: true, mic: .denied, automation: .denied) == .granted)
        }
        let mic = SystemAccess.microphone
        #expect(mic.next(allowed: true, asked: false, mic: .denied, automation: .authorized) == .settings)
        #expect(mic.next(allowed: true, asked: false, mic: .notDetermined, automation: .denied) == .request)
        #expect(mic.next(allowed: true, asked: false, mic: .restricted, automation: .untested) == .restricted)
        #expect(mic.next(allowed: false, asked: false, mic: .authorized, automation: .denied) == .granted)
        let chrome = SystemAccess.automation
        #expect(chrome.next(allowed: false, asked: false, mic: .restricted, automation: .denied) == .settings)
        #expect(chrome.next(allowed: true, asked: false, mic: .authorized, automation: .untested) == .chrome)
        #expect(chrome.next(allowed: false, asked: false, mic: .denied, automation: .authorized) == .granted)
        #expect(Set(SystemAccess.allCases.map(\.settingsURL)).count == 4)
    }
}
