import AppKit
import Foundation
import FoxpinAudio
import FoxpinCore
import Testing

@testable import FoxpinMac

@Test func privateBrowserTitles() {
    for label in [
        "Incognito", "Navigation privée", "Private window", "Inkognito", "Incógnito", "无痕", "シークレット", "시크릿",
        "Инкогнито", "Anônima",
    ] {
        #expect(Accessibility.privateTitle("Chrome · " + label))
    }
    #expect(!Accessibility.privateTitle("Google Chrome"))
}

struct NativeTests {
    @Test func foxpinWindowBlocksTheApplicationBehindIt() throws {
        func surface(_ number: UInt32, _ pid: pid_t) -> WindowTarget {
            WindowTarget(
                pid: pid, id: number, bounds: Box(0, 0, 180, 90),
                app: Application(pid == getpid() ? "Foxpin" : "Demo", "example.app"), scale: 2)
        }
        let behind = surface(101, getpid() + 1)
        let guide = surface(102, getpid())
        let overlay = surface(103, getpid())
        let bar = surface(104, getpid())
        func resolve(_ stack: [WindowTarget]) -> CGWindowID? {
            WindowTarget.resolve(stack, display: nil) { nil }?.id
        }
        let pulse = try #require(RecordingSurface(windowNumber: 103, interactive: false))
        let pill = try #require(RecordingSurface(windowNumber: 104, interactive: true))
        withExtendedLifetime((pulse, pill)) {
            #expect(resolve([guide, behind]) == guide.id)
            #expect(resolve([overlay, guide, behind]) == guide.id)
            #expect(resolve([overlay, behind]) == behind.id)
            #expect(resolve([bar, guide, behind]) == nil)
            #expect(resolve([overlay, bar, behind]) == nil)
            #expect(resolve([surface(103, behind.pid), guide]) == overlay.id)
        }
    }

    @Test func dockOverlayRequiresAgreementWithTheNearestWindow() {
        let display = CGRect(x: -1512, y: -200, width: 1512, height: 982)
        let dock = WindowTarget(
            pid: 7, id: 33, bounds: Box(display), app: Application("Dock", "com.apple.dock"), scale: 2)
        let panel = WindowTarget(
            pid: 21, id: 44, bounds: Box(-401, 200, 320, 340), app: Application("Panel", "test.panel"), scale: 2)
        let other = WindowTarget(
            pid: 22, id: 45, bounds: Box(display), app: Application("Other", "test.other"), scale: 2)
        let stack = [dock, panel, other]
        #expect(WindowTarget.resolve(stack, display: display) { 21 }?.id == panel.id)
        #expect(WindowTarget.resolve(stack, display: display) { 7 }?.id == dock.id)
        #expect(WindowTarget.resolve(stack, display: display) { 22 } == nil)
        #expect(WindowTarget.resolve(stack, display: display) { nil } == nil)
        #expect(WindowTarget.resolve([dock], display: display) { 21 } == nil)
        // The extra system-wide hit test is reserved for a display-sized Dock surface.
        let bar = WindowTarget(
            pid: 7, id: 34, bounds: Box(-1200, 705, 990, 77), app: dock.app, scale: 2)
        #expect(WindowTarget.resolve([bar, other], display: display) { nil }?.id == bar.id)
        #expect(WindowTarget.resolve([other, panel], display: display) { nil }?.id == other.id)
    }

    @Test func audioRoundtrip() throws {
        let samples = (0..<24500).map { Float(sin(Double($0) * 0.061) * 0.55) }
        let data = try RecordingFile.compressed(samples)
        let reread = try RecordingFile.decode(data)
        #expect(reread.count == samples.count)
        #expect(zip(samples, reread).allSatisfy { abs($0 - $1) < 0.0001 })
        let words = Parakeet.words([
            (" J", 0, 0.2), ("’ai", 0.2, 0.4), (" <unk>", 0.4, 0.5), (" Vue", 0.5, 0.7), (".", 0.7, 0.8),
        ])
        #expect(words.map(\.text) == [" J’ai", " Vue."])
        #expect(words.map(\.endMs) == [400, 800])
    }
    @Test @MainActor func onlyPlainClipboard() {
        let test = NSPasteboard.withUniqueName()
        defer { test.releaseGlobally() }
        test.setString("Texte précédent", forType: .string)
        let initial = test.changeCount
        #expect(!Clipboard.write("", to: test))
        #expect(test.changeCount == initial && test.string(forType: .string) == "Texte précédent")
        let bytes = Composer.render(Acceptance.sample())
        #expect(Clipboard.write(bytes, to: test))
        #expect(test.string(forType: .string) == bytes)
        #expect(test.pasteboardItems?.count == 1)
        #expect(test.pasteboardItems?.first?.types == [.string])
    }
}
