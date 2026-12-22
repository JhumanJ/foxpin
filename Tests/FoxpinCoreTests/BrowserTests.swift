import AppKit
import Foundation
import ImageIO
import Testing

@testable import FoxpinCore
@testable import FoxpinMac

private let nonce = UUID(uuidString: "77777777-7777-4777-8777-777777777777")!
private let surface = Box(-1400, -800, 1150, 960)
private let target = Point(-1190, -580)
private let url = "http://localhost:3000/forms/1824/edit?token=secret-test"
private let window = Box(-1400, -930, 1150, 1090)
private var policy: Policy {
    var policy = Policy()
    policy.chrome = true
    return policy
}
private func request() throws -> WebRequest {
    try WebRequest(url: url, policy: policy, surface: surface, point: target, region: nil, since: Date(), nonce: nonce)
}
private func observed(_ build: String = "dev") throws -> Data {
    let output = Acceptance.root.appendingPathComponent("build/observed-\(build).json")
    if FileManager.default.fileExists(atPath: output.path) { return try Data(contentsOf: output) }
    return try Data(contentsOf: Acceptance.root.appendingPathComponent("Fixtures/responses/\(build).json"))
}

private func fixtureScale(_ name: String = "dev") -> Double {
    struct Frame: Decodable { let web: WebObservation }
    return (try? Coding.decoder.decode(Frame.self, from: observed(name)))?.web.viewport.devicePixelRatio ?? 2
}

struct WebTests {
    @Test func frameworkPageReaderFollowsSiteAccessAndNeverRunsForRegions() throws {
        var access = policy
        access.allSites = true
        access.origins = ["https://dev.example.org:3443", "https://other.example.org"]
        func probe(_ address: String, diagnostic: Bool = false, region: Box? = nil) throws -> WebRequest {
            try WebRequest(
                url: address, policy: access, surface: surface, point: target, region: region,
                since: Date(), nonce: nonce, diagnostic: diagnostic)
        }
        for site in [
            "http://localhost:3000", "http://127.0.0.1:6100", "http://[::1]:6100", "https://dev.example.org:3443",
            "https://public.example.org", "https://studio.example:8454", "https://dev.example.org:3444",
        ] {
            let point = try probe(site + "/iframe.html?id=gallery--form&viewMode=story&args=private")
            #expect(point.pageRuntime)
            let script = try point.program(source: "fixture")
            #expect(script.contains(#""pageRuntime":true"#))
            #expect(
                !script.contains("gallery--form") && !script.contains("private") && !script.contains("other.example"))
            #expect(try probe(site, diagnostic: true).pageRuntime)
            #expect(try !probe(site, region: Box(-1200, -600, 20, 40)).pageRuntime)
        }
        access.allSites = false
        #expect(try probe("https://dev.example.org:3443").pageRuntime)
        #expect(try probe("http://localhost:6100", diagnostic: true).pageRuntime)
        for site in ["https://public.example.org", "https://localhost.example.org", "https://dev.example.org:3444"] {
            #expect(throws: Reason.originDenied) { try probe(site) }
            #expect(throws: Reason.originDenied) { try probe(site, diagnostic: true) }
        }
        access.allSites = true
        access.chrome = false
        #expect(throws: Reason.originDenied) { try probe("https://public.example.org") }
        access.chrome = true
        access.excludedDomains = ["localhost", "example.org"]
        #expect(throws: Reason.originDenied) { try probe("http://localhost:3000") }
        #expect(throws: Reason.originDenied) { try probe("https://dev.example.org:3443") }
        access.allSites = false
        access.localSites = false
        #expect(throws: Reason.originDenied) { try probe("http://127.0.0.1:6100") }
    }

    @Test func swiftDecodesRealWebKitAndChecksEvidence() throws {
        for build in ["dev", "production"] {
            let r = try WebResult.decode(
                observed(build), request: request(), surface: surface, point: target,
                ax: AXTarget("AXButton", label: "Publier"), region: nil, displayScale: fixtureScale(build))
            #expect(r.rectPt?.contains(target) == true)
            #expect(r.web.dom?.selector == #"[data-testid="publish"]"#)
            #expect(r.web.css?["fontWeight"] == "600")
            if build == "dev" {
                #expect(r.web.components?.map(\.name) == ["FormEditor", "PublishActions", "BaseButton"])
                #expect(r.web.usage?.display == "components/PublishActions.vue:9:5")
                var copy = r.web
                copy.usage?.file = "components/BaseButton.vue"
                #expect(Sanitizer.web(copy)?.usage == nil)
                #expect(
                    Privacy.source(
                        .init(
                            file: "C:/vol:one/project/components/ui/Foo.vue?bar", line: 3, column: 4, via: "type.__file"
                        ))?.display == "components/ui/Foo.vue")
            } else {
                #expect(r.warning == nil && r.web.usage == nil)
                #expect(r.web.components?.map(\.name) == ["FormEditor", "PublishActions", "BaseButton"])
                #expect(r.web.components?.last?.via == "vnode.el")
                #expect(r.web.components?.allSatisfy { $0.definition == nil } == true)
            }
        }
        let program = try request().program(source: "(r => JSON.stringify(r))")
        #expect(!program.contains("secret-test"))
    }
    @Test func slottedGlyphAndButtonHaveDistinctEvidence() throws {
        let point = Point(-1064, -576)
        let req = try WebRequest(
            url: url, policy: policy, surface: surface, point: point,
            region: nil, since: Date(), nonce: nonce)
        for build in ["dev-nested", "production-nested"] {
            let result = try WebResult.decode(
                observed(build), request: req, surface: surface, point: point,
                ax: AXTarget("AXButton", label: "Publier"), region: nil, displayScale: fixtureScale(build))
            #expect(result.web.dom?.selector == #"[data-testid="preview"]"#)
            var marker = Marker(number: 7, offsetMs: 200, point: point)
            marker.web = result.web
            let detail = Detail(marker, sections: [.components])
            let visible = detail.human(marker, sections: [.components])
            #expect(detail.dom == nil && detail.css == nil)
            if build == "dev-nested" {
                #expect(detail.usage?.display == "components/PublishActions.vue:10:5")
                #expect(detail.components?.map(\.name) == ["FormEditor", "PublishActions", "BaseButton"])
                #expect(detail.leafComponent?.name == "CheckGlyph")
                #expect(visible.contains("components/CheckGlyph.vue"))
                #expect(!visible.contains("CheckGlyph.vue:"))
                #expect(Composer.card(marker).contains("icône path · CheckGlyph"))
            } else {
                #expect(result.warning == nil && detail.usage == nil)
                #expect(!visible.contains(".vue"))
                #expect(detail.components?.last?.name == "BaseButton")
                #expect(detail.leafComponent?.name == "CheckGlyph" && detail.leafComponent?.definition == nil)
                #expect(Composer.card(marker).contains("CheckGlyph"))
            }
        }
    }

    @Test func vueDevToolsIdentifiesAComponentButCannotProveItsCallSite() throws {
        var reply = try #require(JSONSerialization.jsonObject(with: observed("production")) as? [String: Any])
        var web = try #require(reply["web"] as? [String: Any])
        web["framework"] = "vue"
        web["components"] = [["name": "BaseButton", "via": "vueDevTools"]]
        web["template"] = ["file": "components/BaseButton.vue", "line": 7, "via": "data-v-inspector"] as [String: Any]
        web["usage"] = ["file": "components/PublishActions.vue", "line": 9, "via": "vueDevTools"] as [String: Any]
        reply["web"] = web
        let result = try WebResult.decode(
            JSONSerialization.data(withJSONObject: reply), request: request(), surface: surface, point: target,
            ax: nil, region: nil, displayScale: fixtureScale("production"))
        var marker = Marker(number: 7, offsetMs: 200, point: target)
        marker.web = result.web
        let detail = Detail(marker, sections: [.components])
        let text = detail.human(marker, sections: [.components])
        #expect(detail.framework == .vue && detail.template?.display == "components/BaseButton.vue:7")
        #expect(detail.usage == nil && !text.contains("PublishActions.vue"))
        #expect(text.contains("BaseButton") && text.contains("Vue DevTools"))
        #expect(Composer.card(marker).contains("Vue DevTools"))
        let json = try #require(JSONSerialization.jsonObject(with: Coding.encoder.encode(detail)) as? [String: Any])
        let components = try #require(json["components"] as? [[String: Any]])
        #expect(components.last?["via"] as? String == "vueDevTools")
        marker.web?.framework = .react
        #expect(Detail(marker, sections: [.components]).components == nil)
    }

    @Test func scopedStylesRemainEvidenceWithoutClaimingAnOwner() throws {
        let capture = try #require(JSONSerialization.jsonObject(with: observed("production")) as? [String: Any])
        let req = try request()
        func decode(_ styles: [[String: String]], reason: Reason? = nil) throws -> WebResult {
            var reply = capture
            var web = try #require(reply["web"] as? [String: Any])
            for key in ["components", "leafComponent", "usage", "template", "css", "layout"] { web[key] = nil }
            web["vueStyles"] = styles
            reply["web"] = web
            reply["reason"] = reason?.rawValue
            return try WebResult.decode(
                JSONSerialization.data(withJSONObject: reply), request: req, surface: surface, point: target,
                ax: nil, region: nil, displayScale: fixtureScale("production"))
        }
        let action = "app/components/controls/ActionButton.vue"
        let styles = [
            ["file": "/Users/fixture/Checkout/\(action)?vue&type=style&scoped=aabbcc01", "relation": "element"],
            ["file": action, "relation": "ancestor"],
            ["file": "app/components/CheckGlyph.vue", "relation": "leaf"],
            ["file": "app/pages/Editor.vue", "relation": "ancestor"],
        ]
        let result = try decode(styles)
        let expected = [
            VueStyle(file: action, relation: .element),
            VueStyle(file: "app/components/CheckGlyph.vue", relation: .leaf),
            VueStyle(file: "app/pages/Editor.vue", relation: .ancestor),
        ]
        #expect(result.warning == nil && result.web.vueStyles == expected)
        var marker = Marker(number: 7, offsetMs: 200, point: target)
        marker.web = result.web
        for section in [Section.components, .css] {
            let detail = Detail(marker, sections: [section])
            let text = detail.human(marker, sections: [section])
            #expect(detail.missing.isEmpty && detail.vueStyles == expected)
            #expect(detail.components == nil && detail.leafComponent == nil && detail.dom == nil)
            #expect(detail.usage == nil && detail.template == nil)
            for item in expected {
                #expect(text.contains("\(item.file) · \(item.label) (Vite)"))
            }
            let output = String(decoding: try JSONEncoder().encode(detail), as: UTF8.self)
            for forbidden in ["Checkout", "Users", "scoped=", "definition", "line", ".vue:"] {
                #expect(!output.contains(forbidden))
            }
        }
        #expect(Detail(marker, sections: [.dom]).vueStyles == nil)
        let card = Composer.card(marker)
        #expect(card.contains("ActionButton.vue` (style Vue de la cible)"))
        #expect(card.contains("CheckGlyph.vue` (style Vue du sous-élément)"))
        #expect(!card.contains("Editor.vue") && !card.contains("définition") && !card.contains("usage observé"))
        let compact = Composer.card(marker, compact: true)
        #expect(compact.contains(action) && !compact.contains("CheckGlyph.vue"))

        marker.kind = .region
        #expect(Sanitizer.marker(marker).web?.vueStyles == nil)
        marker.kind = .element
        marker.warnings = [.sensitive]
        #expect(Detail(marker, sections: [.components]).vueStyles == nil && !Composer.card(marker).contains(action))
        var noTarget = result.web
        noTarget.dom = nil
        #expect(Sanitizer.web(noTarget)?.vueStyles == nil)
        let isolated = try decode(styles, reason: .crossOrigin)
        #expect(isolated.warning == .crossOrigin && isolated.web.vueStyles == nil)
        let rejected = try decode([
            ["file": "/Users/fixture/Private.vue", "relation": "element"],
            ["file": "components/../Private.vue", "relation": "leaf"],
            ["file": "app/components/App.css", "relation": "ancestor"],
            ["file": "app/views/Editor.vue:12:8", "relation": "ancestor"],
        ])
        #expect(rejected.web.vueStyles == nil && rejected.warning == .noMetadata)
        #expect(throws: Reason.invalidResponse) { try decode(styles + [styles[0]]) }
        #expect(throws: Reason.invalidResponse) { try decode([["file": action, "relation": "nearby"]]) }
    }

    @Test func rejectsUntrusted() throws {
        let data = try observed()
        let req = try request()
        func decode(_ d: Data) throws -> WebResult {
            try WebResult.decode(
                d, request: req, surface: surface, point: target, ax: nil, region: nil, displayScale: fixtureScale())
        }
        #expect(throws: Reason.invalidResponse) { try decode(Data(repeating: 32, count: 32769)) }
        #expect(throws: Reason.invalidResponse) { try decode(Data(String(repeating: "[", count: 12).utf8)) }
        let body = String(decoding: data, as: UTF8.self)
        for pair in [
            (nonce.key, "other"), ("Publier", String(repeating: "z", count: 123)),
            ("http://localhost:3000", "https://example.com"),
        ] {
            #expect(throws: Reason.invalidResponse) {
                try decode(Data(body.replacingOccurrences(of: pair.0, with: pair.1).utf8))
            }
        }
        #expect(throws: Reason.targetChanged) {
            try WebResult.decode(
                data, request: req, surface: surface, point: target, ax: AXTarget("AXButton", label: "Supprimer"),
                region: nil, displayScale: fixtureScale())
        }
        #expect(throws: Reason.uncertainGeometry) {
            try WebResult.decode(
                data, request: req, surface: surface, point: Point(-800, -400), ax: nil, region: nil,
                displayScale: fixtureScale())
        }
    }
    @Test func sourceSuffixes() {
        for suffix in [
            "app/components/ui/Button.vue", "src/views/Editor.vue",
            "resources/js/components/Input.vue", "app/pages/forms/[id].vue",
        ] {
            let path = "/Users/fixture/Checkout/" + suffix + "?vue&type=script"
            let location = SourceLocation(file: path, line: 12, column: 7, via: "data-v-inspector")
            let normalized = Privacy.source(location)
            #expect(normalized?.file == suffix)
            #expect(Privacy.source(normalized) == normalized)
        }
        #expect(
            Privacy.source(.init(file: "/Users/app/components/Foo.vue", via: "type.__file"))?.file
                == "components/Foo.vue")
        #expect(Privacy.source(.init(file: "/Users/jane/Documents/Private.vue", via: "type.__file")) == nil)
    }

    @Test func domains() {
        var p = policy
        #expect(Privacy.origin("https://Example.ORG:443/x?t=secret") == "https://example.org")
        #expect(Privacy.origin("chrome://settings") == nil && Privacy.origin("file:///etc/") == nil)
        #expect(Privacy.origin("https://person@example.org") == nil)
        #expect(p.permits("http://localhost:8181"))
        #expect(p.permits("https://127.0.0.1:8080"))
        #expect(p.permits("http://[::1]:4444"))
        #expect(!p.permits("http://localhost.remote.net:4444"))
        p.origins = ["https://foo.example.org"]
        #expect(!p.permits("http://foo.example.org") && !p.permits("https://foo.example.org:3000"))
        #expect(p.permits("https://foo.example.org"))
        p.excludedDomains = ["example.org"]
        #expect(!p.permits("https://foo.example.org"))
        p.chrome = false
        #expect(!p.permits("http://localhost:8181"))
    }
    @Test func pixels() throws {
        for scale in [1.0, 2.0] {
            for zoom in [0.8, 1, 1.25, 1.5] {
                let box = Box(-1600, -1040, 1200, 820)
                let point = Point(-1070, -700)
                let viewport = Viewport(
                    width: box.width / zoom, height: box.height / zoom, scrollX: 8, scrollY: 3100,
                    devicePixelRatio: scale * zoom, scale: 1)
                let button = Box(500 / zoom, 320 / zoom, 120 / zoom, 40 / zoom)
                let result = try Geometry.validate(
                    viewport, surface: box, at: point, css: button, ax: nil, displayScale: scale)
                #expect(result?.matches(Box(-1100, -720, 120, 40), tolerance: 0.01) == true)
                let region = Box(-1070, -700, 280, 160)
                let crop = Geometry.crop(
                    point: point, region: region, element: nil, window: box,
                    pixels: Box(0, 0, 1200 * scale, 820 * scale))
                #expect(crop?.px.width == 280 * scale && crop?.px.height == 160 * scale)
                #expect(throws: Reason.uncertainGeometry) {
                    try Geometry.validate(
                        viewport, surface: box, at: point, css: button, ax: nil, displayScale: scale * 2)
                }
                var pinch = viewport
                pinch.scale = 1.4
                #expect(throws: Reason.uncertainGeometry) {
                    try Geometry.validate(pinch, surface: box, at: point, css: button, ax: nil)
                }
            }
        }
        #expect(surface.normalized(Point(-250, -800)) == nil)
        #expect(surface.appKit(primaryHeight: 1000).minY == 840)
        let document = Box(-1400, -1800, 1150, 24000)
        #expect(Geometry.viewport(webArea: document, clips: [surface], window: window, point: target) == surface)
        #expect(Geometry.viewport(webArea: document, clips: [], window: window, point: target) == nil)
        #expect(throws: Reason.ambiguousWindow) { try TabIdentity.index(matching: window, among: [window, window]) }
    }

    @Test func images() throws {
        let source = try #require(CGImageSourceCreateWithData(Acceptance.png(800, 600) as CFData, nil))
        let cg = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let frame = Box(-100, 0, 400, 300)
        let region = Box(-80, 10, 110, 70)
        let result = try Images.encode(
            cg, mode: .crop, window: frame, point: Point(-80, 10), region: region, element: nil)
        #expect(result.0.window == nil)
        #expect(result.1.targetInCropPx == Box(0, 0, 220, 140))
        let full = try Images.encode(cg, mode: .window, window: frame, point: Point(-90, 5), region: nil, element: nil)
        #expect(full.0.window != nil)
        #expect(full.1.pointInCropPx == Point(20, 10))
        #expect(throws: Reason.assetMissing) {
            try Images.encode(cg, mode: .off, window: frame, point: target, region: nil, element: nil)
        }
    }
}

private final class FakeBrowser: BrowserTransport {
    var before = TabIdentity(window: "3", tab: "71", bounds: window, url: url, mode: "normal")
    var after: TabIdentity?
    var calls = 0
    var matches = 0
    var blocked: Reason?
    func match(_ box: Box) throws -> TabIdentity {
        matches += 1
        return before
    }
    func current(_ windowID: String) throws -> TabIdentity { calls > 0 ? (after ?? before) : before }
    func execute(_ program: String, tab: TabIdentity) throws -> Data {
        calls += 1
        if let blocked { throw blocked }
        let regex = try NSRegularExpression(pattern: #"[a-f0-9]{8}-[a-f0-9-]{27}"#)
        let match = try #require(regex.firstMatch(in: program, range: NSRange(program.startIndex..., in: program)))
        let id = (program as NSString).substring(with: match.range)
        return Data(String(decoding: try observed(), as: UTF8.self).replacingOccurrences(of: nonce.key, with: id).utf8)
    }
}

struct TransportTests {
    @Test func diagnosticRequiresAMatchingStatusReply() throws {
        let diagnostic = try WebRequest(
            url: url, policy: policy, surface: surface, point: target, region: nil, since: Date(), nonce: nonce,
            diagnostic: true)
        func reply(_ fields: String, version: Int = 1, id: String = nonce.key) -> Data {
            Data(#"{"version":\#(version),"nonce":"\#(id)",\#(fields)}"#.utf8)
        }
        let status = #""diagnostic":{"dom":true,"vue":"styles"}"#
        let valid = reply(status)
        var report = ChromeReport()
        report.automation = .authorized
        for invalid in [
            reply(status, version: 2), reply(status, id: UUID().key),
            reply(#""diagnostic":{"dom":false,"vue":"styles"}"#),
            reply(#""diagnostic":{"dom":true,"vue":"unknown"}"#),
            reply(#""diagnostic":{"dom":true,"vue":"styles","vueStyle":"unknown"}"#),
            reply(#""diagnostic":{"dom":true,"vue":"center","vueStyle":"ancestor"}"#),
            reply(#""diagnostic":{"dom":true,"vue":"unseen","react":"tracer"}"#),
            reply(#""diagnostic":{"dom":true,"vue":"unseen","nuxt":"nearbyDevtools"}"#),
            reply(#""diagnostic":{"dom":true,"vue":"unseen","sourceAnnotation":"devtools"}"#),
            reply(#""reason":"permissionDenied""#), reply(status + #","reason":"sensitive""#),
            reply(#""web":{}"#), valid + Data(repeating: 32, count: 513 - valid.count),
        ] {
            #expect(throws: Reason.invalidResponse) { try report.receiveDiagnostic(invalid, request: diagnostic) }
            #expect(report.javaScript == nil)
        }
        #expect(throws: Reason.sensitive) {
            try report.receiveDiagnostic(reply(#""reason":"sensitive""#), request: diagnostic)
        }
        #expect(report.javaScript == true && report.dom == nil)
        report = ChromeReport()
        report.automation = .authorized
        #expect(throws: Reason.invalidResponse) { try report.receiveDiagnostic(valid, request: request()) }
        #expect(throws: Reason.invalidResponse) {
            try WebResult.decode(
                observed(), request: diagnostic, surface: surface, point: target, ax: nil, region: nil,
                displayScale: fixtureScale())
        }
        #expect(report.dom == nil && report.vue == nil)
        try report.receiveDiagnostic(valid, request: diagnostic)
        #expect(report.dom == true && report.vue == .styles)
        #expect(report.javaScript == true && report.javaScriptLabel == "Activé")
        #expect(report.guidance.title == "Vue · composant non confirmé" && report.guidance.detail.contains(".vue"))
        #expect(report.evidenceLabel(for: .vue) == "Partiel · Styles au centre")
        try report.receiveDiagnostic(
            reply(#""diagnostic":{"dom":true,"vue":"styles","vueStyle":"ancestor"}"#), request: diagnostic)
        #expect(report.evidenceLabel(for: .vue) == "Partiel · Au centre, style Vue d’un parent")
        #expect(report.vue?.confirmsComponent == false && report.javaScript == true)
        try report.receiveDiagnostic(
            reply(#""diagnostic":{"dom":true,"vue":"nearbyStyles","vueStyle":"element"}"#), request: diagnostic)
        #expect(report.evidenceLabel(for: .vue) == "Partiel · Ailleurs dans la fenêtre, style Vue de la cible")
        try report.receiveDiagnostic(reply(#""diagnostic":{"dom":true,"vue":"devtools"}"#), request: diagnostic)
        #expect(report.vueStyle == nil)
        #expect(report.vue == .devtools && report.detected == [.vue])
        #expect(report.guidance.title.contains("Vue DevTools") && report.guidance.detail.contains("au centre"))
        try report.receiveDiagnostic(
            reply(#""diagnostic":{"dom":true,"vue":"nearbyDevtools"}"#), request: diagnostic)
        #expect(report.vue == .nearbyDevtools && report.detected == [.vue])
        #expect(report.guidance.title.contains("Vue DevTools") && report.guidance.detail.contains("ailleurs"))
        try report.receiveDiagnostic(
            reply(#""diagnostic":{"dom":true,"vue":"unseen","sourceAnnotation":"nearbyTemplate"}"#),
            request: diagnostic)
        #expect(report.detected.isEmpty && report.annotationLabel == "Partiel · Source ailleurs dans la fenêtre")
        #expect(report.guidance.title == report.annotationLabel)
        try report.receiveDiagnostic(valid, request: diagnostic)
        #expect(report.annotationLabel == nil)
    }

    @Test func chromeChecks() {
        let input = BrowserTarget(
            pid: 3, bounds: window, axURL: url, viewport: surface, point: target, region: nil, ax: nil,
            scale: fixtureScale(), date: Date())
        func run(_ f: FakeBrowser, _ p: Policy = policy) -> BrowserOutcome {
            ChromeProvider.resolve(input, policy: p, events: f, source: "(function(x){return x})")
        }
        let f = FakeBrowser()
        #expect(run(f).result?.web.dom?.label == "Publier")
        for (tab, address) in [("72", url), ("71", url + "a")] {
            let changed = FakeBrowser()
            changed.after = TabIdentity(window: "3", tab: tab, bounds: window, url: address, mode: "normal")
            #expect(run(changed).reason == .targetChanged)
            #expect(changed.calls == 1)
        }
        let incognito = FakeBrowser()
        incognito.before = TabIdentity(window: "3", tab: "71", bounds: window, url: url, mode: "incognito")
        #expect(run(incognito).suppressContent && incognito.calls == 0)
        var denied = policy
        denied.localSites = false
        let disallowed = FakeBrowser()
        #expect(run(disallowed, denied).reason == .originDenied && disallowed.calls == 0)
        denied.allSites = true
        #expect(run(disallowed, denied).result?.web.dom?.label == "Publier" && disallowed.calls == 1)
        #expect(run(incognito, denied).suppressContent && incognito.calls == 0)
        denied.excludedDomains = ["localhost"]
        let excluded = FakeBrowser()
        #expect(run(excluded, denied).suppressContent && excluded.calls == 0)
        let disabled = FakeBrowser()
        disabled.blocked = .jsDisabled
        #expect(run(disabled).reason == .jsDisabled)
    }
    @Test func neverMergeTwoMaskedDocuments() throws {
        let p = policy
        let browser = FakeBrowser()
        let tab = browser.before
        let first = try #require(p.pages.tag(tab, pid: 3, documentStarted: 11))
        #expect(p.pages.tag(tab, pid: 3, documentStarted: 11) == first)
        #expect(p.pages.tag(tab, pid: 3, documentStarted: nil) == nil)
        #expect(p.pages.tag(tab, pid: 3, documentStarted: 12) != first)
        #expect(p.pages.tag(tab, pid: 4, documentStarted: 11) != first)
        #expect(policy.pages.tag(tab, pid: 3, documentStarted: 11) != first)
        var s = Acceptance.sample()
        s.markers[0].web?.pageGroup = first
        for (nextTab, address) in [
            ("72", url), ("71", url.replacingOccurrences(of: "1824", with: "9628")), ("71", url + "next"),
        ] {
            let other = TabIdentity(window: tab.window, tab: nextTab, bounds: tab.bounds, url: address, mode: "normal")
            let second = try #require(p.pages.tag(other, pid: 3, documentStarted: 11))
            #expect(second != first)
            s.markers[1].web?.pageGroup = second
            #expect(!Composer.render(s).contains("même page"))
        }
        s.markers[1].web?.pageGroup = first
        #expect(Composer.render(s).contains("même page"))
        #expect(!String(decoding: try Coding.encoder.encode(s), as: UTF8.self).contains("secret-test"))
        s.markers[0].web?.pageGroup = nil
        s.markers[1].web?.pageGroup = nil
        #expect(!Composer.render(s).contains("même page"))
    }

    @Test func noBrowserRequestForNativeChromeControls() {
        let first = BrowserTarget(
            pid: 3, bounds: window, axURL: nil, viewport: nil, point: target, region: nil,
            ax: AXTarget("AXButton", label: "Précédent"), scale: 2, date: Date(), nativeChromeUI: true)
        let f = FakeBrowser()
        let outcome = ChromeProvider.resolve(first, policy: policy, events: f, source: "")
        #expect(outcome.result == nil && outcome.identity == nil)
        #expect(f.matches == 0 && f.calls == 0)
    }
    @Test func stalledEventQueueIsBounded() async {
        let q = EventQueue()
        let gate = DispatchSemaphore(value: 0)
        defer { gate.signal() }
        let start = ContinuousClock.now
        let response = await q.perform(fallback: 0, timeout: 1, budget: 40_000_000) { _ in
            _ = gate.wait(timeout: .now() + 2)
            return 2
        }
        #expect(response == 1)
        #expect(start.duration(to: .now) < .milliseconds(500))
        // The first worker is still blocked. Additional expired items keep their slots.
        for _ in 0..<2 {
            let value = await q.perform(fallback: 0, timeout: 1, budget: 10_000_000) { _ in 2 }
            #expect(value == 1)
        }
        let overflow = await q.perform(fallback: 0, timeout: 1, budget: 40_000_000) { _ in 2 }
        #expect(overflow == 0)
    }
    @Test func diagnosticIgnoresChromeToolbarWindows() throws {
        // Reproduced on macOS with Chrome full screen. CG lists three bars
        // ahead of the actual browser window. They are not Chrome windows.
        let bars = [Box(0, 33, 1512, 41), Box(0, 74, 1512, 47), Box(0, 33, 1512, 124)]
        let front = Box(0, 121, 1512, 861)
        let other = Box(-1500, 0, 1450, 950)
        #expect(try ChromeEvents.diagnosticWindow(ordered: [front], surfaces: bars + [front]) == front)
        #expect(try ChromeEvents.diagnosticWindow(ordered: [front, other], surfaces: [other, front]) == front)
        #expect(try ChromeEvents.diagnosticWindow(ordered: [front, front], surfaces: [front]) == front)
        #expect(throws: Reason.noWindow) {
            try ChromeEvents.diagnosticWindow(ordered: [front, other], surfaces: bars + [other])
        }
        #expect(throws: Reason.noWindow) {
            try ChromeEvents.diagnosticWindow(ordered: [], surfaces: bars)
        }
        #expect(throws: Reason.ambiguousWindow) {
            try TabIdentity.index(matching: front, among: [front, front])
        }
    }

    @Test func diagnosisExplainsBlockedStages() {
        let empty = ChromeReport()
        #expect(!empty.hasResult)
        var report = ChromeReport(reason: .noWindow)
        report.automation = .authorized
        #expect(report.hasResult)
        #expect(report.guidance.title.contains("fenêtre"))
        #expect(report.allowed == nil && report.javaScript == nil && report.dom == nil && report.vue == nil)
        report.reason = .originDenied
        report.allowed = false
        #expect(report.guidance.title.contains("site"))
        #expect(report.javaScriptLabel == "Non testé")
        report.allowed = true
        report.reason = .timeout
        #expect(report.javaScriptLabel == "Non vérifié")
        report.javaScript = false
        report.reason = .jsDisabled
        #expect(report.javaScriptLabel == "Désactivé")
        #expect(report.guidance.title.contains("JavaScript"))
        report.javaScript = true
        report.reason = nil
        report.dom = true
        report.vue = .unseen
        #expect(report.guidance.title == "Chrome est prêt")
        #expect(report.guidance.detail.contains("points testés"))
        report.vue = .nearby
        #expect(report.guidance.detail.contains("ailleurs"))
        report.vue = .runtime
        #expect(report.guidance.title == "Vue détecté")
        report.vue = .loading
        #expect(report.guidance.title.contains("charge"))
        report.vue = .center
        #expect(report.guidance.title.contains("Vue"))
        report.reason = .privateWindow
        #expect(report.guidance.detail.contains("privées"))
    }
    @Test func descriptors() throws {
        let obj = try ChromeEvents.object("cwin", "ID  ", NSAppleEventDescriptor(string: "10"))
        #expect(obj.descriptorType == ChromeEvents.code("obj "))
        let rectangle: [Int16] = [-10, -100, 290, 300]
        let bytes = rectangle.withUnsafeBytes { Data($0) }
        let desc = try #require(NSAppleEventDescriptor(descriptorType: ChromeEvents.code("qdrt"), data: bytes))
        #expect(try ChromeEvents.bounds(desc) == Box(-100, -10, 400, 300))
    }
}

extension TransportTests {
    @Test func allSitesDefaultsOnOnlyWithChromeAndRespectsExclusionsAcrossReloads() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let otherPort = "https://studio.example:8454"
        var settings = try Preferences.load(root: home)
        #expect(settings.allSites && !settings.chrome)
        #expect(!settings.policy(once: []).permits(otherPort))
        settings.chrome = true
        #expect(settings.policy(once: []).permits(otherPort))
        let point = try WebRequest(
            url: otherPort, policy: settings.policy(once: []), surface: surface, point: target, region: nil,
            since: Date())
        #expect(point.pageRuntime)
        settings.localSites = false
        settings.origins = ["https://studio.example:8452"]
        settings.excludedDomains = "private.example"
        try settings.save(root: home)
        var loaded = try Preferences.load(root: home)
        // An installation predating this switch has no allowAllSites key.
        #expect(loaded.allSites && loaded.policy(once: []).permits(otherPort))
        loaded.allSites = false
        try loaded.save(root: home)
        loaded = try Preferences.load(root: home)
        #expect(!loaded.allSites && !loaded.policy(once: []).permits(otherPort))
        #expect(loaded.policy(once: []).permits("https://studio.example:8452"))
        loaded.allSites = true
        try loaded.save(root: home)
        loaded = try Preferences.load(root: home)
        let policy = loaded.policy(once: [])
        #expect(policy.permits(otherPort) && policy.permits("http://localhost:8500"))
        #expect(policy.origins == Set(settings.origins))
        for denied in [
            "https://private.example", "https://a.private.example:8454", "file:///test",
            "chrome://settings", "https://user:pass@studio.example", "https://invalid.example:0",
            "https://studio.example/?secret=1", "about:blank",
        ] {
            #expect(!policy.permits(denied))
        }
        loaded.excludedApps = "com.google.Chrome"
        #expect(!loaded.policy(once: []).permits(otherPort))
        loaded.excludedApps = ""
        loaded.chrome = false
        #expect(!loaded.policy(once: []).permits(otherPort))
        loaded.chrome = true
        loaded.allSites = false
        try loaded.save(root: home)
        let restored = try Preferences.load(root: home).policy(once: [])
        #expect(!restored.permits(otherPort) && !restored.permits("http://localhost:8500"))
        #expect(restored.permits("https://studio.example:8452"))
    }
}
