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

    @Test func vueLibraryButtonKeepsItsOwnIdentityAndTheEnclosingApplicationSource() throws {
        var web = try observation("dev", point: Point(210, 220))
        web.template = nil
        web.usage = nil
        web.leafComponent = nil
        let screen = "client/workbench/orders/OrderDetails.vue"
        web.components = [
            .init(name: "Provider", via: "parent"),
            .init(name: "OrderDetails", definition: .init(file: screen, via: "type.__file"), via: "vnode.ctx"),
            .init(
                name: "OrderSummary", definition: .init(file: "components/OrderSummary.vue", via: "type.__file"),
                via: "parent"),
            .init(name: "ActionButton", via: "parent"),
            .init(name: "LinkSlot", via: "parent"),
            .init(name: "LinkBase", ownerCandidate: true, via: "vnode.ctx"),
            .init(name: "Primitive", via: "vueNode"),
        ]
        var marker = Marker(number: 1, offsetMs: 200, point: Point(210, 220))
        marker.web = Sanitizer.web(web)
        let card = Composer.card(marker, compact: true)
        #expect(card.contains("Vue · OrderDetails > OrderSummary > ActionButton > Primitive"))
        #expect(card.contains("`\(screen)` (parent possible)"))
        #expect(!card.contains("LinkSlot") && !card.contains("Provider"))
        #expect(!card.contains("usage observé") && !card.contains("définition"))
        let detail = Detail(marker, sections: [.components])
        #expect(detail.components?.map(\.name) == web.components?.map(\.name))
        #expect(detail.components?.last?.definition == nil && detail.usage == nil)
        #expect(detail.components?[1].definition?.file == screen)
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

    @Test func reactAnonymousParentsNeverBecomeSelectionsOrUsage() throws {
        var web = try observation("react18-dev")
        let parent = Component(name: "TreeRowContent", ownerCandidate: true, via: "react-fiber")
        web.reactAncestor = parent
        #expect(Sanitizer.web(web)?.reactAncestor == nil)
        web.components = nil
        web.template = nil
        web.leafComponent = nil
        var marker = Marker(number: 1, offsetMs: 120, point: Point(100, 100))
        marker.web = web
        let detail = Detail(marker, sections: [.components])
        #expect(detail.reactAncestor == parent && detail.components == nil && detail.usage == nil)
        #expect(detail.missing.isEmpty)
        #expect(detail.human(marker, sections: [.components]).contains("TreeRowContent · parent possible"))
        #expect(Composer.card(marker, compact: true).contains("TreeRowContent (parent possible)"))
        #expect(Detail(marker, sections: [.dom]).reactAncestor == nil)
        let temp = try makeTemp()
        defer { try? FileManager.default.removeItem(at: temp) }
        var session = Session(engine: .none)
        session.durationMs = 400
        session.markers = [marker]
        session.finish([])
        let store = ArchiveStore(root: temp)
        try store.save(Snapshot(session))
        let saved = try store.reader(session.id).marker(1)
        #expect(saved.web?.reactAncestor == parent && saved.web?.components == nil && saved.web?.usage == nil)
        marker.kind = .region
        #expect(Sanitizer.marker(marker).web?.reactAncestor == nil)
        marker.kind = .element
        marker.warnings = [.crossOrigin]
        #expect(Sanitizer.marker(marker).web?.reactAncestor == nil)
        marker.warnings = [.sensitive]
        #expect(Sanitizer.marker(marker).web == nil)
        web.reactAncestor?.via = "react-sentry"
        #expect(Sanitizer.web(web)?.reactAncestor == nil)
        web.reactAncestor = parent
        web.framework = .vue
        #expect(Sanitizer.web(web)?.reactAncestor == nil)
    }

    @Test func reactDisplayNamesStayBoundToTheVerifiedRenderer() throws {
        var web = try observation("react18-dev")
        let parent = Component(name: "TreeRowContent", ownerCandidate: true, via: "react-fiber")
        let styled = Component(name: "Styled(button)", via: "react-fiber")
        web.components = [parent, styled]
        #expect(Sanitizer.web(web)?.components?.last == styled)
        web.components = [parent, .init(name: "Styled(button)", via: "react-sentry")]
        #expect(Sanitizer.web(web)?.components == nil && Sanitizer.web(web)?.usage == nil)
        for invalid in ["Styled(button) text", "Styled(secret/path)", "Styled()", "Other(button)"] {
            web.components = [parent, .init(name: invalid, via: "react-devtools")]
            #expect(Sanitizer.web(web)?.components == nil)
        }
        web.components = [parent]
        #expect(Sanitizer.web(web)?.components == nil)
        web.components = Array(repeating: parent, count: 8) + [styled]
        #expect(Sanitizer.web(web)?.components == nil)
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

    @Test func reactDevToolsKeepsVerifiedFiberAndJSX() throws {
        var web = try observation("react18-dev")
        let last = try #require(web.components?.indices.last)
        web.components?[last].via = "react-devtools"
        web.leafComponent?.via = "react-devtools"
        var marker = Marker(number: 1, offsetMs: 120, point: Point(100, 100))
        marker.web = web
        let detail = Detail(marker, sections: [.components])
        #expect(detail.components?.last?.via == "react-devtools")
        #expect(detail.leafComponent?.via == "react-devtools")
        #expect(detail.usage?.display == "components/PublishToolbar.tsx:8:5")
        #expect(detail.template?.display == "components/PublishButton.tsx:4:10")
        #expect(detail.human(marker, sections: [.components]).contains("React DevTools"))
        #expect(Composer.card(marker).contains("React DevTools"))
        web.framework = .vue
        #expect(Sanitizer.web(web)?.components == nil)
        #expect(Sanitizer.web(web)?.usage == nil)
    }

    @Test func nuxtLabelsOnlyTheObservedVueSource() throws {
        var web = try observation("dev", point: Point(210, 220))
        web.framework = .vue
        let page = SourceLocation(file: "app/pages/Editor.vue", via: "type.__file")
        web.components?[0].definition = page
        web.nuxt = NuxtEvidence(kind: .page, via: .devtools, source: page)
        var marker = Marker(number: 1, offsetMs: 120, point: Point(210, 220))
        marker.web = web
        let detail = Detail(marker, sections: [.components])
        #expect(detail.framework == .vue && detail.nuxt?.via == .devtools)
        #expect(detail.usage?.display == "components/PublishActions.vue:9:5")
        #expect(detail.human(marker, sections: [.components]).contains("Page Nuxt DevTools"))
        #expect(Detail(marker, sections: [.dom]).nuxt == nil)
        let card = Composer.card(marker)
        #expect(card.contains("Page Nuxt DevTools"))
        #expect(card.components(separatedBy: page.file).count == 2)
        let json = try #require(JSONSerialization.jsonObject(with: Coding.encoder.encode(detail)) as? [String: Any])
        #expect((json["nuxt"] as? [String: Any])?["via"] as? String == "nuxt-devtools")
        var session = Session(engine: .none)
        session.durationMs = 180
        session.markers = [marker]
        session.finish([])
        let temp = try makeTemp()
        defer { try? FileManager.default.removeItem(at: temp) }
        let store = ArchiveStore(root: temp)
        let saved = try store.save(Snapshot(session))
        let reader = try store.reader(session.id)
        #expect(try reader.marker(1).web?.nuxt == web.nuxt)
        #expect(try reader.prompt() == saved.prompt)
        marker.warnings = [.crossOrigin]
        #expect(Sanitizer.marker(marker).web?.nuxt == nil)
        marker.warnings = [.sensitive]
        #expect(Sanitizer.marker(marker).web == nil)

        let owner = try #require(web.components?.dropLast().last?.definition)
        marker.warnings = []
        marker.web?.nuxt = NuxtEvidence(kind: .component, via: .vue, source: owner)
        let ownerCard = Composer.card(marker)
        #expect(ownerCard.contains("Composant Nuxt"))
        #expect(ownerCard.components(separatedBy: owner.file).count == 2)

        web.nuxt = NuxtEvidence(kind: .layout, via: .vue, source: page)
        #expect(Sanitizer.web(web)?.nuxt == nil)
        let other = SourceLocation(file: "app/pages/Other.vue", via: "type.__file")
        web.nuxt = NuxtEvidence(kind: .page, via: .devtools, source: other)
        #expect(Sanitizer.web(web)?.nuxt == nil)
        let secret = SourceLocation(file: "app/pages/api-key.vue", via: "type.__file")
        web.components?[0].definition = secret
        web.nuxt = NuxtEvidence(kind: .page, via: .vue, source: secret)
        #expect(Sanitizer.web(web)?.nuxt == nil)
    }

    @Test func nuxtTemplateIsNeitherACallSiteNorADevToolsComponent() throws {
        var web = try tableObservation()
        web.framework = .vue
        let template = SourceLocation(file: "app/layouts/Default.vue", line: 29, column: 7, via: "data-v-inspector")
        web.template = template
        web.nuxt = NuxtEvidence(kind: .layout, via: .template, source: template)
        let observed = try #require(Sanitizer.web(web))
        #expect(observed.nuxt?.source.display == "app/layouts/Default.vue:29:7")
        #expect(observed.usage == nil && observed.components == nil)
        var marker = Marker(number: 1, offsetMs: 120, point: Point(212, 325))
        marker.web = observed
        let card = Composer.card(marker)
        #expect(card.contains("Layout Nuxt") && !card.contains("DevTools"))
        #expect(card.components(separatedBy: template.file).count == 2)
        web.nuxt = NuxtEvidence(kind: .layout, via: .devtools, source: template)
        #expect(Sanitizer.web(web)?.nuxt == nil)
        web.nuxt = observed.nuxt
        web.framework = .react
        #expect(Sanitizer.web(web)?.nuxt == nil)
        web.framework = .vue
        web.template = nil
        web.vueStyles = [VueStyle(file: template.file, relation: .element)]
        #expect(Sanitizer.web(web)?.nuxt == nil)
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
        #expect(react.sourceName(for: .react) == "React Fiber")
        let runtime = try report(#""vue":"unseen","react":"runtime""#)
        #expect(runtime.guidance.title == "React détecté")
        let both = try report(#""vue":"nearby","react":"center""#)
        #expect(both.detected == [.react, .vue])
        #expect(both.guidance.title.contains("React et Vue"))
        let devtools = try report(#""vue":"unseen","react":"nearbyDevtools""#)
        #expect(devtools.sourceName(for: .react) == "React DevTools")
        #expect(devtools.guidance.detail.contains("ailleurs"))
        let mixed = try report(#""vue":"nearbyDevtools","react":"devtools","nuxt":"nearbyDevtools""#)
        #expect(mixed.detected == [.react, .vue, .nuxt])
        #expect(mixed.sourceName(for: .nuxt) == "Nuxt DevTools")
        #expect(mixed.evidenceLabel(for: .vue)?.contains("ailleurs") == true)
        #expect(mixed.evidenceLabel(for: .nuxt)?.contains("ailleurs") == true)
        #expect(mixed.evidenceLabel(for: .react)?.contains("centre") == true)
        let fallback = try report(#""vue":"nearbyTemplate","nuxt":"nearbyTemplate""#)
        #expect(fallback.evidenceLabel(for: .vue)?.contains("Partiel") == true)
        #expect(mixed.evidenceLabel(for: .vue)?.contains("Composant confirmé") == true)
        let panel = try report(#""vue":"template","nuxt":"inspector""#)
        #expect(panel.sourceName(for: .nuxt) == "Nuxt DevTools")
        #expect(panel.evidenceLabel(for: .nuxt)?.contains("Partiel") == true)
        #expect(throws: Reason.invalidResponse) { try report(#""vue":"inspector""#) }
        #expect(throws: Reason.invalidResponse) { try report(#""vue":"styles","nuxt":"nearbyInspector""#) }
        #expect(fallback.detected == [.vue, .nuxt])
        #expect(fallback.sourceName(for: .nuxt) == "Nuxt")
        #expect(fallback.evidenceLabel(for: .nuxt)?.contains("Template ailleurs") == true)
        let trace = try report(#""vue":"nearbyTracer""#)
        #expect(trace.guidance.title.contains("Vue Tracer") && trace.guidance.detail.contains("ailleurs"))
        #expect(throws: Reason.invalidResponse) { try report(#""vue":"styles","nuxt":"template""#) }
        #expect(throws: Reason.invalidResponse) { try report(#""vue":"template","nuxt":"devtools""#) }
        #expect(throws: Reason.invalidResponse) { try report(#""vue":"center","nuxt":"styles""#) }
        #expect(throws: Reason.invalidResponse) { try report(#""vue":"unseen","react":"untrusted""#) }
        #expect(throws: Reason.invalidResponse) { try report(#""vue":"unseen","react":"styles""#) }
    }
}
