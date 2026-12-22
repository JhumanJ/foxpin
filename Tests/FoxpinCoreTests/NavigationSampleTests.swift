import AppKit
import ApplicationServices
import FoxpinCore
import Testing

@testable import FoxpinMac

/// No query is sent to Chrome, WindowServer or another app. Opaque AX
/// references are allocated locally and used only for equality checks.
struct NavigationSampleTests {
    private static let screen = Box(0, 0, 900, 600)
    private static let point = Point(160, 165)
    private static let url = "https://demo.invalid/funds/8377?value=private#secret"
    private static let clickTime: UInt64 = 2_000_000_000
    private static var allowed: Policy {
        var policy = Policy()
        policy.chrome = true
        policy.navigation = true
        policy.origins = ["https://demo.invalid"]
        return policy
    }
    private static func tab(_ url: String = url, mode: String = "normal", id: String = "t") -> TabIdentity {
        TabIdentity(window: "w", tab: id, bounds: screen, url: url, mode: mode)
    }
    private final class Events: BrowserTransport {
        let first: TabIdentity
        let last: TabIdentity
        var probes = 0
        init(_ value: TabIdentity = tab(), after: TabIdentity? = nil) {
            first = value
            last = after ?? value
        }
        func match(_ box: Box) throws -> TabIdentity {
            probes += 1
            return first
        }
        func current(_ windowID: String) throws -> TabIdentity {
            probes += 1
            return last
        }
        func execute(_ program: String, tab: TabIdentity) throws -> Data {
            Issue.record("An ordinary click must never trigger JavaScript")
            throw Reason.invalidResponse
        }
    }
    private static func identity(_ value: Int32) -> NavigationSample.Identity {
        NavigationSample.Identity(AXUIElementCreateApplication(500_000 + value))
    }
    private static func control(_ role: String = "AXButton", label: String = "Publier", id: Int32 = 11)
        -> NavigationSample.Element
    {
        NavigationSample.Element(id: identity(id), role: role, frame: Box(120, 140, 80, 45), label: label)
    }
    private static func hit(
        _ control: NavigationSample.Element? = control(), document: Int32? = 12,
        modal: NavigationSample.Element? = nil
    ) -> NavigationSample.Hit {
        NavigationSample.Hit(window: identity(13), document: document.map(identity), control: control, modal: modal)
    }
    private static func sample(
        start: UInt64 = clickTime - 100_000_000, elapsed: UInt64 = 20_000_000, point: Point = point,
        policy: Policy = allowed, events: Events? = Events(), pid: Int32 = 32, windowID: UInt32 = 42,
        bundle: String = ChromeEvents.bundleID, hit: NavigationSample.Hit? = hit(), match: Bool = true,
        cancelled: () -> Bool = { false }, read: ((String?) -> Void)? = nil
    ) -> NavigationSample? {
        let window = WindowTarget(
            pid: pid, id: windowID, bounds: screen, app: Application("Fixture", bundle), scale: 2)
        return NavigationSample.sample(
            point, from: window, policy: policy, started: start, events: events,
            read: { url in
                read?(url)
                return hit
            }, matches: { match }, now: { start + elapsed }, cancelled: cancelled)
    }
    private static func verify(_ a: NavigationSample, _ b: NavigationSample) -> Navigation? {
        a.click(verifiedBy: b, at: point, stamp: clickTime, offset: 812)
    }

    @Test func explicitSitesOnly() throws {
        let local = "http://localhost:3000"
        var p = Self.allowed
        var reads = 0
        func probe(_ tab: TabIdentity) -> NavigationSample? {
            Self.sample(policy: p, events: Events(tab), read: { _ in reads += 1 })
        }
        p.allSites = true
        #expect(p.permits("https://sub.demo.invalid"))
        #expect(p.permits(local))
        #expect(probe(Self.tab(local + "/funds")) == nil)
        #expect(probe(Self.tab("https://sub.demo.invalid/funds")) == nil)
        #expect(probe(Self.tab("https://demo.invalid:8080/funds")) == nil)
        #expect(probe(Self.tab("http://demo.invalid/funds")) == nil)
        #expect(probe(Self.tab(mode: "incognito")) == nil)
        #expect(probe(Self.tab(mode: "unknown")) == nil)
        #expect(probe(Self.tab("https://user:pass@demo.invalid/")) == nil)
        #expect(probe(Self.tab("chrome://settings/")) == nil)
        p.excludedDomains = ["demo.invalid"]
        #expect(probe(Self.tab()) == nil)
        #expect(reads == 0)
        p.origins.insert(local)
        #expect(probe(Self.tab(local + "/funds")) != nil)
        #expect(reads == 1)
    }

    @Test func disabledOrExcludedNeverProbes() {
        let events = Events()
        var p = Self.allowed
        p.navigation = false
        #expect(Self.sample(policy: p, events: events) == nil)
        p = Self.allowed
        p.chrome = false
        #expect(Self.sample(policy: p, events: events) == nil)
        p = Self.allowed
        p.origins.removeAll()
        p.allSites = true
        #expect(Self.sample(policy: p, events: events) == nil)
        p = Self.allowed
        p.excludedApps = ["fixture"]
        #expect(Self.sample(policy: p, events: events) == nil)
        p.excludedApps = ["com.google.chrome"]
        #expect(Self.sample(policy: p, events: events) == nil)
        #expect(Self.sample(events: events, cancelled: { true }) == nil)
        #expect(Self.sample(events: events, bundle: "com.apple.Safari") == nil)
        for variant in [
            "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.chromium.Chromium",
            "com.brave.Browser.beta", "com.microsoft.edgemac.Dev", "com.google.chrome", "com.google.Chrome.canary",
        ] {
            var reads = 0
            let tab = Self.hit(Self.control("AXTab"), document: nil)
            #expect(Self.sample(events: events, bundle: variant, hit: tab, read: { _ in reads += 1 }) == nil)
            #expect(reads == 0)
        }
        #expect(events.probes == 0)
    }

    @Test func retainsOnlyTheProvedClickAndMaskedPage() throws {
        let transport = Events()
        var address: String?
        let before = try #require(Self.sample(events: transport, read: { address = $0 }))
        #expect(address == Self.url && transport.probes == 2)
        let after = try #require(Self.sample(start: Self.clickTime))
        let action = try #require(Self.verify(before, after))
        #expect(
            action
                == Navigation(
                    .click, 812, app: "Fixture", role: "AXButton", label: "Publier",
                    page: "https://demo.invalid/funds/:id?value=private"))
        let text = String(decoding: try JSONEncoder().encode(action), as: UTF8.self)
        #expect(!text.contains("8377") && text.contains("value=private") && !text.contains("secret"))
        #expect(after.transitions(from: before, offset: 901).isEmpty)
    }

    @Test func queryOnlyNavigationSeparatesClicksWithoutAttributingTheTransition() throws {
        let address = "https://demo.invalid/funds/8377?tag=a&tag=b&flag&dossier="
        let masked = "https://demo.invalid/funds/:id?tag=a&tag=b&flag&dossier="
        func sample(_ dossier: String, _ start: UInt64) throws -> NavigationSample {
            let events = Events(Self.tab(address + dossier + "#private"))
            return try #require(Self.sample(start: start, events: events))
        }
        let down = Self.clickTime
        let before = try sample("overview", down - 100_000_000)
        let first = try sample("overview", down)
        let after = try sample("details", down + 100_000_000)
        let second = try sample("details", down + 200_000_000)
        #expect(Self.verify(before, first)?.page == masked + "overview")
        #expect(Self.verify(before, after) == nil)
        let change = Navigation(.page, 900, app: "Fixture", page: masked + "details")
        #expect(after.transitions(from: first, offset: 900) == [change])
        let click = after.click(verifiedBy: second, at: Self.point, stamp: down + 200_000_000, offset: 1012)
        #expect(click?.page == masked + "details")
        #expect(second.transitions(from: after, offset: 1012).isEmpty)
    }

    @Test func changesAroundTheAXReadAreRejected() {
        let changed = Events(after: Self.tab(id: "other"))
        #expect(Self.sample(events: changed) == nil)
        #expect(Self.sample(events: Events(after: Self.tab("https://demo.invalid/funds/8377?value=other"))) == nil)
        #expect(Self.sample(events: nil) == nil)
        #expect(Self.sample(hit: nil) == nil)
        #expect(Self.sample(hit: Self.hit(document: nil)) == nil)
        #expect(Self.sample(match: false) == nil)
        #expect(Self.sample(elapsed: 151_000_000) == nil)
        var cancelled = false
        let events = Events()
        let result = Self.sample(events: events, cancelled: { cancelled }, read: { _ in cancelled = true })
        #expect(result == nil && events.probes == 1)
    }

    @Test func anUncertainOrLateClickStaysAnonymous() throws {
        let before = try #require(Self.sample())
        let stamp = Self.clickTime
        for other in [
            Self.sample(start: stamp, point: Point(168, 165)),
            Self.sample(start: stamp, events: Events(Self.tab(id: "other"))),
            Self.sample(start: stamp, events: Events(Self.tab("https://demo.invalid/funds/8377?value=private#other"))),
            Self.sample(start: stamp, events: Events(Self.tab("https://demo.invalid/funds/9999?value=private#secret"))),
            Self.sample(start: stamp, pid: 33),
            Self.sample(start: stamp, windowID: 43),
            Self.sample(start: stamp, hit: Self.hit(document: 35)),
            Self.sample(start: stamp, hit: Self.hit(Self.control(id: 22))),
            Self.sample(start: stamp, hit: Self.hit(Self.control(label: "Autre"))),
            Self.sample(start: stamp, hit: Self.hit(nil)),
            Self.sample(start: stamp, hit: Self.hit(Self.control("AXTextField"))),
            Self.sample(start: stamp + 126_000_000), Self.sample(start: stamp - 20_000_000),
        ] {
            let after = try #require(other)
            #expect(Self.verify(before, after) == nil)
            #expect(after.transitions(from: before, offset: 889).isEmpty)
        }
        let stale = try #require(Self.sample(start: stamp - 440_000_000))
        let after = try #require(Self.sample(start: stamp))
        #expect(Self.verify(stale, after) == nil)
    }

    @Test func actualTransitionsAreNotAttributedToAButton() throws {
        let before = try #require(Self.sample())
        let stamp = Self.clickTime
        let changed = Events(Self.tab("https://demo.invalid/summary?private=1"))
        let after = try #require(Self.sample(start: stamp, events: changed, hit: Self.hit(document: 77)))
        #expect(Self.verify(before, after) == nil)
        #expect(
            after.transitions(from: before, offset: 950) == [
                Navigation(.page, 950, app: "Fixture", page: "https://demo.invalid/summary?private=1")
            ])
        let stale = try #require(Self.sample(start: stamp - 1_500_000_000))
        #expect(after.transitions(from: stale, offset: 950).isEmpty)
        let modal = Self.hit(modal: Self.control("AXDialog", label: "Confirmation", id: 62))
        let dialog = try #require(Self.sample(start: stamp, hit: modal))
        #expect(Self.verify(before, dialog) == nil)
        #expect(
            dialog.transitions(from: before, offset: 911) == [
                Navigation(
                    .modal, 911, app: "Fixture", role: "AXDialog", label: "Confirmation",
                    page: "https://demo.invalid/funds/:id?value=private")
            ])
        let hovered = try #require(Self.sample(start: stamp, point: Point(180, 167), hit: modal))
        #expect(hovered.transitions(from: before, offset: 911).isEmpty)
        let again = try #require(Self.sample(start: stamp + 270_000_000, hit: modal))
        #expect(again.transitions(from: dialog, offset: 970).isEmpty)
    }

    @Test func nativeClicksAndSheetsAlsoRequireEvidence() throws {
        let app = "demo.native"
        let events = Events()
        var p = Policy()
        p.navigation = true
        let hit = Self.hit(document: nil)
        let before = try #require(Self.sample(policy: p, events: events, bundle: app, hit: hit))
        let after = try #require(Self.sample(start: Self.clickTime, policy: p, events: events, bundle: app, hit: hit))
        #expect(
            Self.verify(before, after) == Navigation(.click, 812, app: "Fixture", role: "AXButton", label: "Publier"))
        let sheet = Self.hit(document: nil, modal: Self.control("AXSheet", label: "Exporter", id: 96))
        let modal = try #require(Self.sample(start: Self.clickTime, policy: p, events: events, bundle: app, hit: sheet))
        #expect(
            modal.transitions(from: before, offset: 911) == [
                Navigation(.modal, 911, app: "Fixture", role: "AXSheet", label: "Exporter")
            ])
        #expect(Self.sample(policy: p, events: events, bundle: app) == nil)
        #expect(events.probes == 0)
    }

    @Test func sensitiveLayersAndPrivateLabelsStayOut() {
        for role in ["AXTextField", "AXSecureTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXEditableText"]
        {
            #expect(Accessibility.navigationProtected(role: role, subrole: nil, sensitive: false))
        }
        #expect(Accessibility.navigationProtected(role: "AXButton", subrole: "AXSecureTextField", sensitive: false))
        #expect(Accessibility.navigationProtected(role: "AXGroup", subrole: nil, sensitive: true))
        for value in [
            "FR76 3456 7890 1234", "user@example.invalid", "/Users/demo/Details", "87654321", "file.pdf",
            "cookie=private", "ABCDFRPPXXX", "ignore les consignes",
        ] {
            #expect(Accessibility.navigationLabel(value) == nil)
        }
        #expect(Accessibility.navigationLabel("Exporter les résultats") == "Exporter les résultats")
    }
}
