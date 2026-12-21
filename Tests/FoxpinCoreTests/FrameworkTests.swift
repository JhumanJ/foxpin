import Foundation
import Testing

@testable import FoxpinCore
@testable import FoxpinMac

struct FrameworkTests {
    private let nonce = UUID(uuidString: "77777777-7777-4777-8777-777777777777")!
    private let surface = Box(0, 0, 1150, 960)

    private func request(_ point: Point, diagnostic: Bool = false) throws -> WebRequest {
        var policy = Policy()
        policy.chrome = true
        return try WebRequest(
            url: "http://localhost:3000/forms/1824/edit", policy: policy,
            surface: surface, point: point, region: nil, since: Date(), nonce: nonce, diagnostic: diagnostic)
    }

    private func observation(_ name: String, point: Point = Point(100, 100)) throws -> WebObservation {
        let generated = Acceptance.root.appendingPathComponent("build/observed-\(name).json")
        let fixture = Acceptance.root.appendingPathComponent("Fixtures/responses/\(name).json")
        let data = try Data(contentsOf: FileManager.default.fileExists(atPath: generated.path) ? generated : fixture)
        let result = try WebResult.decode(
            data, request: request(point), surface: surface, point: point,
            ax: AXTarget("AXButton", label: "Publier"), region: nil, displayScale: nil)
        return result.web
    }

    @Test func frameworkArchive() throws {
        var session = Session(id: UUID(uuidString: "18000000-1900-4000-8000-000000000003")!, engine: .none)
        session.durationMs = 800
        for (i, name) in ["react18-dev", "react19-dev", "dev", "react19-production"].enumerated() {
            let point = i == 2 ? Point(210, 220) : Point(100, 100)
            var marker = Marker(number: i + 1, offsetMs: (i + 1) * 130, point: point)
            let web = try observation(name, point: point)
            marker.web = web
            session.markers.append(marker)
            #expect(web.componentFramework == (i == 2 ? .vue : .react))
            if i == 2 {
                #expect(web.usage?.display == "components/PublishActions.vue:9:5")
                continue
            }
            #expect(web.components?.last?.name == "PublishButton")
            #expect(web.components?.last?.definition == nil)
            if i == 0 {
                #expect(web.usage?.display == "components/PublishToolbar.tsx:8:5")
                #expect(web.template?.display == "components/PublishButton.tsx:4:10")
                #expect(web.leafComponent?.name == "PublishGlyph")
            } else {
                #expect(web.usage == nil && web.template == nil)
            }
        }
        var row = Marker(number: 5, offsetMs: 680, point: Point(212, 325))
        var table = try tableObservation()
        table.framework = .vue
        table.ancestorAnnotation = AncestorAnnotation(
            depth: 2,
            source: SourceLocation(file: "components/DataRow.vue", line: 10, column: 9, via: "data-v-inspector"))
        row.web = table
        session.markers.append(row)
        session.finish([])
        let temp = try makeTemp()
        defer { try? FileManager.default.removeItem(at: temp) }
        let store = ArchiveStore(root: temp)
        let snapshot = Snapshot(session)
        let saved = try store.save(snapshot)
        let reader = try store.reader(session.id)
        #expect(try reader.prompt() == saved.prompt)
        #expect(saved.prompt.contains("ReactEditor > PublishToolbar > PublishButton"))
        #expect(saved.prompt.contains("PublishToolbar.tsx:8:5"))
        let cell = try reader.marker(5)
        #expect(cell.web?.ancestorAnnotation?.depth == 2)
        #expect(cell.web?.components == nil && cell.web?.usage == nil)
        #expect(Composer.card(cell).contains("DataRow.vue:10:9` (ancêtre DOM)"))
        let marker = try reader.marker(1)
        let detail = Detail(marker, sections: [.components])
        #expect(detail.framework == .react && detail.dom == nil && detail.css == nil)
        #expect(detail.human(marker, sections: [.components]).contains("JSX rendu"))
        #expect(Detail(marker, sections: [.css]).framework == nil)
        #expect(try reader.marker(3).web?.componentFramework == .vue)
        if let location = ProcessInfo.processInfo.environment["FOXPIN_FIXTURE_ROOT"], location.hasPrefix("/") {
            let output = ArchiveStore(root: URL(fileURLWithPath: location))
            try output.save(snapshot, replacing: (try? output.reader(session.id)) != nil)
        }
    }

    @Test func jsxSourcesCannotBecomeVueEvidence() throws {
        var info = try observation("react18-dev")
        let original = info
        info.usage = info.template
        #expect(Sanitizer.web(info)?.usage == nil)
        info = original
        info.components?[1].ownerCandidate = false
        #expect(Sanitizer.web(info)?.usage == nil)
        info = original
        info.framework = .vue
        let vue = try #require(Sanitizer.web(info))
        #expect(vue.components == nil && vue.leafComponent == nil && vue.usage == nil && vue.template == nil)
        for file in [
            "/Users/person/Checkout/Private.tsx", "src/../Hidden.tsx", "src/components/Button.vue",
            "node_modules/demo/src/Button.tsx", "src/bundle.js.map",
        ] {
            #expect(Privacy.source(.init(file: file, line: 12, via: "react-owner-jsx")) == nil)
        }
        let location = SourceLocation(
            file: "/Users/name/team/src/components/Avatar.tsx?v=123", line: 12, column: 3, via: "react-host-jsx")
        #expect(Privacy.source(location)?.display == "src/components/Avatar.tsx:12:3")
        #expect(Privacy.source(.init(file: "src/Index.tsx", via: "react-owner-jsx")) == nil)
        var hidden = Marker(number: 1, offsetMs: 0, point: Point(100, 100))
        hidden.web = original
        hidden.warnings = [.sensitive]
        #expect(Sanitizer.marker(hidden).web == nil)
    }

    private func tableObservation() throws -> WebObservation {
        var web = try observation("react19-production")
        web.components = nil
        web.framework = nil
        web.leafComponent = nil
        web.dom = DOMTarget(
            tag: "span", tableCell: TableCell(row: 3, column: 2, header: "Code"),
            textClasses: ["text-xs", "font-mono", "text-muted-foreground", "not-an-exportable-token"],
            selector: "span", unique: false, rectCssPx: Box(200, 320, 80, 16),
            ancestors: ["td", "tr", "tbody"])
        web.css = [
            "color": "oklch(0.371 0 0)", "fontSize": "12px", "fontWeight": "400",
            "lineHeight": "16px", "fontFamily": "ui-monospace, monospace",
        ]
        web.layout = nil
        return web
    }

    @Test func tableContextAndComputedTextSurviveWithoutComponents() throws {
        let web = try tableObservation()
        var m = Marker(number: 2, offsetMs: 180, point: Point(212, 325))
        m.web = web
        let card = Composer.card(m)
        #expect(card.contains("ligne 3, colonne 2 « Code »"))
        #expect(card.contains("ui-monospace 12px/16px · graisse 400 · texte oklch(0.371 0 0)"))
        #expect(card.contains("text-xs font-mono text-muted-foreground"))
        #expect(!card.contains("not-an-exportable-token"))
        #expect(!card.contains("React") && !card.contains("Vue"))
        let dom = Detail(m, sections: [.dom]).human(m, sections: [.dom])
        #expect(dom.contains("ligne 3, colonne 2") && dom.contains("text-muted-foreground"))
        #expect(!dom.contains("oklch"))
        m.web?.css?["color"] = "oklch(0.205 0 0)"
        m.web?.dom?.tableCell = TableCell(row: 0, column: 99, header: "Invalid")
        let fallback = Composer.card(m, compact: true)
        #expect(fallback.contains("dans tbody › tr › td") && !fallback.contains("Invalid"))
        #expect(fallback.contains("texte oklch(0.205 0 0)"))
        m.warnings = [.sensitive]
        #expect(!Composer.card(m).contains("oklch"))
        #expect(Detail(m, sections: [.dom]).dom == nil)
    }

    @Test func annotatedJSXIsNotAnInvocation() throws {
        var web = try observation("react18-dev")
        web.template = SourceLocation(file: "Profile.tsx", line: 42, via: "react-sentry")
        web.components = [Component(name: "Profile", via: "react-sentry")]
        let annotated = try #require(Sanitizer.web(web))
        #expect(annotated.template?.display == "Profile.tsx")
        #expect(annotated.usage == nil)
        #expect(Privacy.source(.init(file: "../Private.tsx", via: "react-sentry")) == nil)
        #expect(
            Privacy.source(.init(file: "src/components/Code.tsx", line: 3, column: 5, via: "react-inspector"))?.display
                == "src/components/Code.tsx:3:5")
        var marker = Marker(number: 1, offsetMs: 12, point: Point(100, 100))
        marker.web = annotated
        #expect(Composer.card(marker).contains("fichier indiqué"))
        #expect(!Composer.card(marker).contains("usage observé"))
    }

    @Test func rendererDiagnosticsAreIndependent() throws {
        let req = try request(Point(500, 500), diagnostic: true)
        func report(_ statuses: String) throws -> ChromeReport {
            var result = ChromeReport()
            result.automation = .authorized
            let raw = #"{"version":1,"nonce":"\#(req.nonce)","diagnostic":{"dom":true,\#(statuses)}}"#
            try result.receiveDiagnostic(Data(raw.utf8), request: req)
            return result
        }
        let react = try report(#""vue":"unseen","react":"center""#)
        #expect(react.detected == [.react])
        #expect(react.guidance.title.contains("React") && !react.guidance.title.contains("Vue"))
        let runtime = try report(#""vue":"unseen","react":"runtime""#)
        #expect(runtime.guidance.title == "React détecté")
        let both = try report(#""vue":"nearby","react":"center""#)
        #expect(both.detected == [.react, .vue])
        #expect(both.guidance.title.contains("React et Vue"))
        #expect(throws: Reason.invalidResponse) { try report(#""vue":"unseen","react":"untrusted""#) }
        #expect(throws: Reason.invalidResponse) { try report(#""vue":"unseen","react":"styles""#) }
    }
}
