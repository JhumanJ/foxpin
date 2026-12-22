import Foundation
import Testing

@testable import FoxpinCore

struct ContextEvidenceTests {
    private let surface = Box(0, 0, 900, 600)
    private let point = Point(220, 320)

    private func sample() -> WebObservation {
        let dom = DOMTarget(
            tag: "span",
            tableCell: TableCell(row: 1, column: 5, header: "Identifiant", rowLabel: "Global", rowPath: [2, 1, 2, 1]),
            selector: "span", unique: false, rectCssPx: Box(200, 300, 120, 24),
            context: [.init(kind: "section", text: "Fonds"), .init(kind: "table", text: "Supports")],
            identifiers: ["data-testid": "support-id", "aria-describedby": "help"],
            nodePath: [2, 1, 2, 1, 5, 1],
            evidence: TextEvidence(
                clientWidth: 120, scrollWidth: 156, overflowX: "hidden", textOverflow: "ellipsis",
                whiteSpace: "nowrap", lineClamp: "2", tooltip: "role=tooltip", depth: 1))
        return WebObservation(
            origin: "http://localhost:3000", path: "/funds/supports",
            viewport: Viewport(width: 900, height: 600, scrollX: 0, scrollY: 0, devicePixelRatio: 2, scale: 1),
            dom: dom, framework: .vue, components: [.init(name: "SupportCell")], slot: "identifier")
    }

    private func ingest(_ web: WebObservation, reason: Reason? = nil, query: String = "") throws -> WebObservation {
        var policy = Policy()
        policy.chrome = true
        let req = try WebRequest(
            url: web.origin + web.path + query, policy: policy, surface: surface, point: point,
            region: nil, since: Date())
        struct Reply: Encodable {
            let version = 1
            let nonce: String
            let web: WebObservation
            let reason: Reason?
        }
        let data = try JSONEncoder().encode(Reply(nonce: req.nonce, web: web, reason: reason))
        return try WebResult.decode(
            data, request: req, surface: surface, point: point, ax: nil, region: nil, displayScale: 2
        ).web
    }

    @Test func queryChangesStayWithEachMarkerAcrossArchiveAndExport() throws {
        var web = sample()
        web.query = "page=99"  // An untrusted page cannot replace the verified tab's query.
        #expect(try ingest(web).query == nil)
        let common = "tab=active&q=deux+mots&token=fixture&tag=one&tag=two&flag&empty=&dossier="
        let queries = [common + "42", common + "43"]
        var session = Session(engine: .none)
        session.durationMs = 1000
        for (index, query) in queries.enumerated() {
            var marker = Marker(number: index + 1, offsetMs: index * 250, point: point)
            marker.web = try ingest(web, query: "?" + query + "#hidden")
            marker.web?.pageGroup = String(repeating: "a", count: 32)
            session.markers.append(marker)
        }
        session.finish([])
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ArchiveStore(root: root)
        let saved = try store.save(Snapshot(session))
        let reader = try store.reader(session.id)
        let prompt = try reader.prompt()
        #expect(prompt == saved.prompt && !prompt.contains("même page") && !prompt.contains("même cible"))
        for (index, query) in queries.enumerated() {
            let marker = try reader.marker(index + 1)
            let address = web.origin + web.path + "?" + query
            #expect(marker.web?.address == address)
            #expect(prompt.contains("[#\(index + 1)] · localhost:3000/funds/supports?" + query))
            let detail = Detail(marker, sections: [.dom])
            #expect(detail.path == web.path && detail.query == query)
            #expect(detail.human(marker, sections: [.dom]).contains(address))
            #expect(Detail(marker, sections: [.css]).query == nil)
        }
        let manifest = String(decoding: try Coding.encoder.encode(reader.session), as: UTF8.self)
        for rejected in ["#hidden", "page=99"] {
            #expect(!manifest.contains(rejected) && !prompt.contains(rejected))
        }
    }

    @Test func fullQuerySurvivesLongValuesAndRepeatedParametersWithoutEnteringTheProbe() throws {
        let repeated = (1...80).map { "custom[]=item\($0)" }.joined(separator: "&")
        let long = String(repeating: "abc012", count: 3000)
        let query = "filter[client]=a%26b&%74ab=hello%20world&api_key=xyz&data=\(long)&\(repeated)&=1&&x=a=b?c"
        let url = sample().address + "?" + query + "#fragment"
        let web = try ingest(sample(), query: "?" + query + "#fragment")
        #expect(web.query == query)
        #expect(Sanitizer.web(web) == web)
        #expect(try ingest(sample(), query: "#fragment?ignored=1").query == nil)
        #expect(try ingest(sample(), query: "?value=%0A%23%FF&empty=&flag").query == "value=%0A%23%FF&empty=&flag")
        let action = Navigation(.page, 100, page: url)
        #expect(Navigation.sanitized(action).page == web.address)
        #expect(Navigation.sanitized(Navigation.sanitized(action)).page == web.address)
        var policy = Policy()
        policy.chrome = true
        let request = try WebRequest(
            url: url, policy: policy, surface: surface, point: point, region: nil, since: Date())
        let script = try request.program(source: "fixture")
        #expect(!script.contains("api_key") && !script.contains("custom") && !script.contains("query"))
    }

    @Test func storySelectionIsVerifiedIndependentlyOfTheFullQuery() throws {
        let query = "?path=%2Fstory%2Ftableaux--actions&args=private:fixture-value#secret"
        var web = sample()
        web.path = "/"
        let selection = StorybookSelection(id: "tableaux--actions", context: .iframe)
        web.storybook = selection
        #expect(try ingest(web, query: query).storybook == nil)
        web.dom?.scope = ["iframe #storybook-preview-iframe"]
        let hit = try ingest(web, query: query)
        #expect(hit.storybook == selection)
        #expect(try ingest(web, reason: .crossOrigin, query: query).storybook == nil)
        for invalid in [
            "", "?path=/story/autre--story", query.replacingOccurrences(of: "&args", with: "&id=x&args"),
            "?path=/story/tableaux--actions&path=/story/tableaux--actions", "?path=/docs/tableaux--actions",
        ] {
            #expect(try ingest(web, query: invalid).storybook == nil)
        }
        var policy = Policy()
        policy.chrome = true
        let request = try WebRequest(
            url: web.address + query, policy: policy, surface: surface, point: point,
            region: nil, since: Date())
        let payload = try request.program(source: "fixture")
        #expect(!payload.contains(selection.id) && !payload.contains("fixture-value"))
        web.dom?.scope = []
        web.storybook = .init(id: selection.id, context: .manager)
        #expect(try ingest(web, query: query).storybook?.context == .manager)
        web.path = "/demo/iframe.html"
        web.storybook = .init(id: selection.id, context: .preview)
        let preview = "?id=tableaux--actions&viewMode=story&args=fixture-value"
        #expect(try ingest(web, query: preview).storybook?.context == .preview)
        #expect(try ingest(web, query: preview + "&viewMode=docs").storybook == nil)
        #expect(try ingest(web, query: "?id=tableaux--actions").storybook == nil)
        for id in [
            "tableaux--secret", "a--b/c", "login--12345678", "tableaux--actions?args=1", "a--sk-aaaa",
            "tableaux--abc123def", "a--" + String(repeating: "x", count: 32),
        ] {
            web.storybook = .init(id: id, context: .preview)
            #expect(Sanitizer.web(web)?.storybook == nil)
        }
    }

    @Test func storyAndAnnotationsRemainLocalToTheSelectedMarker() throws {
        var web = sample()
        web.framework = nil
        web.components = nil
        web.slot = nil
        let tsd = SourceAnnotation(
            depth: 0,
            source: .init(file: "src/components/Action.tsx", line: 42, column: 7, via: "data-tsd-source"))
        let insp = SourceAnnotation(
            depth: 2,
            source: .init(file: "domains/demo/components/Table.vue", line: 34, column: 11, via: "data-insp-path"))
        web.sourceAnnotations = [tsd, insp]
        web.storybook = .init(id: "tableaux--actions", context: .manager)
        var marker = Marker(number: 7, offsetMs: 480, point: point)
        marker.web = try ingest(web, query: "?path=/story/tableaux--actions&args=fixture-value")
        let detail = Detail(marker, sections: [.components])
        #expect(detail.sourceAnnotations == [tsd, insp])
        #expect(detail.framework == nil && detail.usage == nil && detail.components == nil)
        #expect(detail.storybook == web.storybook && detail.missing.isEmpty)
        #expect(Detail(marker, sections: [.dom]).storybook == web.storybook)
        #expect(Detail(marker, sections: [.css]).storybook == nil)
        #expect(Detail(marker, sections: [.ax]).sourceAnnotations == nil)
        let text = Composer.card(marker)
        #expect(text.contains("Interface Storybook · sélection tableaux--actions"))
        #expect(text.contains("Action.tsx:42:7") && text.contains("Annotation du parent DOM +2"))
        #expect(!text.contains("React") && text.contains("?path=/story/tableaux--actions&args=fixture-value"))
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(at: root) }
        var session = Session(engine: .none)
        session.markers = [marker]
        session.durationMs = 900
        session.finish([])
        let store = ArchiveStore(root: root)
        try store.save(Snapshot(session))
        let saved = try store.reader(session.id)
        #expect(try saved.marker(7).web == marker.web)
        #expect(try saved.prompt().contains("?path=/story/tableaux--actions&args=fixture-value"))
        let id = String(repeating: "0", count: 32)
        marker.web?.pageGroup = id
        var next = Marker(number: 9, offsetMs: 590, point: point)
        next.web = marker.web
        next.web?.storybook = .init(id: "tableaux--other", context: .manager)
        session.markers = [marker, next]
        let output = Composer.render(session)
        #expect(output.contains("tableaux--other") && !output.contains("même cible"))
        marker.warnings = [.crossOrigin]
        #expect(Sanitizer.marker(marker).web?.sourceAnnotations == nil)
        #expect(Sanitizer.marker(marker).web?.storybook == nil)
        marker.warnings = [.sensitive]
        #expect(Sanitizer.marker(marker).web == nil)
    }

    @Test func annotationRevalidationRejectsUntrustedOrAmbiguousLocations() throws {
        var web = sample()
        func check(
            _ file: String, depth: Int = 0, line: Int = 1, col: Int = 1,
            via: String = "data-tsd-source"
        ) throws -> [SourceAnnotation]? {
            web.sourceAnnotations = [.init(depth: depth, source: .init(file: file, line: line, column: col, via: via))]
            return try ingest(web).sourceAnnotations
        }
        for path in [
            "src/Key.vue", "src/Token.tsx", "/Users/name/src/Nav.tsx", "src/../Nav.tsx",
            "src/Nav.tsx?cookie", "src/ghp_x.tsx", "src/node_modules/Name.tsx", "src/.env/Name.tsx",
            "https://example.com/src/App.tsx", "src/App.tsx:21", "src/123456.tsx", "src/Name.swift",
        ] {
            #expect(try check(path) == nil)
        }
        #expect(try check("src/Name.tsx", depth: 4) == nil)
        #expect(try check("src/Name.tsx", line: 0) == nil)
        #expect(try check("src/Name.tsx", col: 2_000_001) == nil)
        #expect(try check("src/Name.tsx", via: "type.__file") == nil)
        let good = try #require(try check("src/Name.tsx")?.first)
        web.sourceAnnotations = [good, good]
        #expect(try ingest(web).sourceAnnotations == nil)
        web.sourceAnnotations = [good]
        #expect(try ingest(web, reason: .crossOrigin).sourceAnnotations == nil)
        web.sourceAnnotations = [good, good, good]
        #expect(throws: Reason.invalidResponse) { try ingest(web) }
    }

    @Test func contextSurvivesFiltersAndSerialization() throws {
        let web = try ingest(sample())
        #expect(web == sample())
        var marker = Marker(number: 7, offsetMs: 6733, point: point)
        marker.placement = .segment
        marker.web = web
        #expect(marker.shortLabel == "Identifiant")
        let decoded = try JSONDecoder().decode(Marker.self, from: JSONEncoder().encode(marker))
        #expect(Sanitizer.marker(decoded) == marker)
        let all = Detail(marker, sections: []).human(marker, sections: [])
        #expect(all.hasPrefix("[#7] 00:06.733 · Placement approximatif"))
        let css = Detail(marker, sections: [.css])
        #expect(css.evidence == web.dom?.evidence && css.dom == nil && css.slot == nil && css.missing.isEmpty)
        let cssText = css.human(marker, sections: [.css])
        #expect(cssText.contains("scrollWidth=156") && cssText.contains("role=tooltip"))
        #expect(!cssText.contains("support-id"))
        let dom = Detail(marker, sections: [.dom])
        #expect(dom.dom == web.dom && dom.evidence == nil && dom.slot == nil)
        let domText = dom.human(marker, sections: [.dom])
        for token in ["Fonds", "Global", "Supports", "support-id", "aria-describedby=help", "Identifiant"] {
            #expect(domText.contains(token))
        }
        let components = Detail(marker, sections: [.components])
        #expect(components.dom == nil && components.evidence == nil && components.slot == "identifier")
    }

    private func testButton(_ id: String) -> WebObservation {
        var web = sample()
        web.dom = DOMTarget(
            tag: "button", selector: "[data-testid=\"\(id)\"]", unique: true,
            rectCssPx: Box(200, 300, 120, 24), identifiers: ["data-testid": id])
        return web
    }

    @Test func descriptiveTestIDSurvivesOnlyAsTestEvidence() throws {
        for id in [
            "funds-workspace-open-support-button",  // 35 bytes
            "funds-workspace-create-support-button",
            "transactions-workspace-manage-financial-transactions-overseas-payment-log-button",  // 80 bytes
        ] {
            var input = testButton(id)
            input.dom?.label = id
            input.dom?.identifiers?["id"] = id
            input.dom?.identifiers?["data-qa"] = id
            input.dom?.identifiers?["aria-label"] = id
            let web = try ingest(input)
            #expect(Privacy.clean(id) == nil)
            #expect(web.dom == testButton(id).dom)
            var marker = Marker(number: 1, offsetMs: 200, point: point)
            marker.web = web
            let decoded = try JSONDecoder().decode(Marker.self, from: JSONEncoder().encode(marker))
            #expect(Sanitizer.marker(decoded).web == web)
            #expect(Composer.card(decoded).contains("[data-testid=\"\(id)\"]"))
            #expect(Detail(decoded, sections: [.dom]).human(decoded, sections: [.dom]).contains(id))
            input.dom?.unique = false
            let ambiguous = try ingest(input)
            #expect(ambiguous.dom?.unique == false && ambiguous.dom?.selector == web.dom?.selector)
        }
    }

    @Test func oldPunctuatedTestIDsRemainReadableButAreNotCollected() throws {
        let original = testButton("calendar.month.navigation.workweek.button")
        #expect(Sanitizer.web(original) == original)
        let current = try ingest(original)
        #expect(current.dom?.identifiers == nil && current.dom?.selector == nil && current.dom?.unique == false)
    }

    @Test func descriptiveSelectorRequiresExactAttributeAndSafeWords() throws {
        let unsafe =
            [
                "funds-workspace-create-support-button\n", "funds-workspace-create-support-Button",
                "funds-workspace-create-support2-button", "funds-workspace-create-support-container",
                "funds-workspace-create--support-button", "funds-workspace-create-sûpport-button",
                "funds-workspace-create-x-support-button", "funds-workspace-create-abcdefabc-button",
                "workspace-funds-current-transaction-filter", "workspace-funds-current-transaction-toggle",
                "transactions-workspace-manage-financial-transactions-overseas-payment-list-button",
                "account-workspace-ab-xy-open-documents-customer-funds-plan-button",
                "funds-workspace-create-abcdefghijklmnop-button",
            ]
            + [
                "tokenized", "mysecret", "password", "bearer", "sessionid", "credential", "cookie", "authorization",
                "apikey", "private", "accesskey", "authkey", "api", "key", "auth", "sk", "ghp", "otp", "jwt", "radix",
                "headlessui", "reka",
            ].map { "funds-workspace-create-\($0)-support-button" }
        for id in unsafe {
            let dom = try ingest(testButton(id)).dom
            #expect(dom?.identifiers == nil && dom?.selector == nil && dom?.unique == false)
        }
        let id = "funds-workspace-create-support-button"
        for selector in [
            "[data-qa=\"\(id)\"]", "div [data-testid=\"\(id)\"]", "[data-testid=\"\(id)\"] button",
            "[data-testid=\"funds-workspace-open-support-button\"]",
        ] {
            var input = testButton(id)
            input.dom?.selector = selector
            let dom = try ingest(input).dom
            #expect(dom?.selector == nil && dom?.unique == false)
        }
        var unverified = testButton(id)
        unverified.dom?.identifiers = nil
        #expect(try ingest(unverified).dom?.selector == nil)
    }

    @Test func ancestorIDsAreBoundedAndIsolated() throws {
        let id = "funds-workspace-create-support-button"
        var input = testButton(id)
        let parents = ["a", "support-workspace-table-containers", "workspace-shell-main", "funds-workspace-page"]
        input.dom?.ancestorTestIDs = parents
        let web = try ingest(input)
        #expect(web.dom?.ancestorTestIDs == parents)
        var marker = Marker(number: 1, offsetMs: 200, point: point)
        marker.web = web
        #expect(Sanitizer.marker(marker).web == web)
        let detail = Detail(marker, sections: [.dom])
        let text = detail.human(marker, sections: [.dom])
        #expect(text.contains("DOM · [data-testid=\"a\"] › [data-testid=\"support-workspace-table-containers\"]"))
        #expect(Detail(marker, sections: [.css]).dom == nil)
        marker.warnings = [.crossOrigin]
        for dom in [try ingest(input, reason: .crossOrigin).dom, Sanitizer.marker(marker).web?.dom] {
            #expect(dom?.ancestorTestIDs == nil && dom?.identifiers == nil)
            #expect(dom?.selector == nil && dom?.unique == false)
        }
        for invalid in [
            [], ["parent", ""], ["parent", id], ["support-123456"], ["radix-foo"], ["bad id"],
            ["settings-token-details"], ["api-key-AbCdXyZ"], ["API_KEY-AbCdXyZ"], ["auth.key-xyz"],
        ] {
            input.dom?.ancestorTestIDs = invalid
            #expect(try ingest(input).dom?.ancestorTestIDs == nil)
        }
        input.dom?.ancestorTestIDs = parents + ["extra"]
        #expect(throws: Reason.invalidResponse) { try ingest(input) }
        #expect(Sanitizer.web(input)?.dom?.ancestorTestIDs == nil)
    }

    @Test func repeatedIDsKeepTheirRootAndRowInTheArchive() throws {
        let parent = "workspace-update-product-preferences-panel"
        var input = testButton("grid-row")
        input.dom?.tag = "tr"
        input.dom?.tableRow = 3
        input.dom?.identifierMatches = ["data-testid": 5]
        input.dom?.ancestorTestIDs = [parent, "grid"]
        input.dom?.ancestorTestIDMatches = [1, 2]
        input.dom?.context = [.init(kind: "table", text: "Articles")]
        let web = try ingest(input)
        #expect(web.dom?.unique == false)
        var first = Marker(number: 1, offsetMs: 200, point: point)
        first.web = web
        first.web?.pageGroup = String(repeating: "a", count: 32)
        first.web?.dom?.nodePath = [1, 3, 1, 3]
        var second = Marker(number: 3, offsetMs: 300, point: point)
        second.web = first.web
        second.web?.dom?.tableRow = 4
        second.web?.dom?.nodePath = [1, 3, 1, 4]
        let card = Composer.card(first, compact: true)
        for value in [parent, "unique", "grid", "Articles", "ligne 3", "×5", "×2", "ambigu"] {
            #expect(card.contains(value))
        }
        var session = Session(engine: .none)
        session.markers = [first, second]
        session.durationMs = 500
        session.finish([])
        let temp = try makeTemp()
        defer { try? FileManager.default.removeItem(at: temp) }
        let store = ArchiveStore(root: temp)
        let saved = try store.save(Snapshot(session))
        let reader = try store.reader(session.id)
        #expect(try reader.prompt() == saved.prompt)
        #expect(saved.prompt.contains("ligne 4") && !saved.prompt.contains("même cible"))
        let marker = try reader.marker(3)
        #expect(marker.web?.dom == second.web?.dom)
        let detail = Detail(marker, sections: [.dom])
        #expect(detail.human(marker, sections: [.dom]).contains("data-testid=grid-row (×5)"))
        #expect(Detail(marker, sections: [.components]).dom == nil)
        let isolated = try ingest(input, reason: .crossOrigin)
        #expect(isolated.dom?.tableRow == nil && isolated.dom?.identifierMatches == nil)
        #expect(isolated.dom?.ancestorTestIDMatches == nil)
    }

    @Test func untrustedCountsAreNotCopiedToNewObservations() throws {
        var input = testButton("edit")
        input.dom?.tableRow = 2
        input.dom?.ancestorTestIDs = ["grid", "row"]
        input.dom?.identifierMatches = ["other": 1, "id": 1, "data-testid": 0]
        input.dom?.ancestorTestIDMatches = [1]
        let first = try ingest(input)
        #expect(first.dom?.tableRow == nil && first.dom?.identifierMatches == nil)
        #expect(first.dom?.ancestorTestIDMatches == nil)
        input.dom?.ancestorTestIDMatches = [1, 8193]
        input.dom?.identifierMatches = ["data-testid": 8193]
        let second = try ingest(input)
        #expect(second.dom?.ancestorTestIDMatches == nil && second.dom?.identifierMatches == nil)
        input.dom?.ancestorTestIDMatches = [1, 1, 1, 1, 1]
        #expect(throws: Reason.invalidResponse) { try ingest(input) }
        var restricted = sample()
        restricted.dom?.identifierMatches = ["data-testid": 3]
        restricted.dom?.ancestorTestIDs = ["grid"]
        restricted.dom?.ancestorTestIDMatches = [1]
        let clean = try ingest(restricted)
        #expect(clean.dom?.identifierMatches == nil && clean.dom?.ancestorTestIDMatches == nil)
    }

    @Test func passiveNuxtNeverCreatesAnUnverifiedUsage() throws {
        var input = testButton("tab-blue")
        input.components = nil
        input.slot = nil
        let pos = SourceLocation(
            file: "domains/demo/components/Toolbar.vue", line: 14, column: 6, via: "data-v-inspector")
        input.template = pos
        input.nuxtInspector = NuxtInspection(via: .overlay, source: pos)
        let current = try ingest(input)
        var marker = Marker(number: 1, offsetMs: 200, point: point)
        marker.web = current
        let components = Detail(marker, sections: [.components])
        #expect(components.nuxtInspector == input.nuxtInspector && components.usage == nil)
        #expect(components.components == nil && Detail(marker, sections: [.dom]).nuxtInspector == nil)
        let card = Composer.card(marker)
        #expect(card.contains("Survol Nuxt") && card.components(separatedBy: pos.display).count == 2)
        #expect(try ingest(input, reason: .crossOrigin).nuxtInspector == nil)
        input.dom?.scope = ["iframe même origine"]
        #expect(try ingest(input).nuxtInspector == nil)
        input.dom?.scope = nil
        input.template?.line = 22
        #expect(try ingest(input).nuxtInspector == nil)
        input.template = nil
        input.vueStyles = [.init(file: pos.file, relation: .element)]
        #expect(try ingest(input).nuxtInspector == nil)
        input.components = [.init(name: "Tab")]
        input.usage = pos
        #expect(try ingest(input).nuxtInspector == nil)
    }

    @Test func vueTracerUsageRequiresVerifiedOwner() throws {
        var input = sample()
        let owner = SourceLocation(file: "components/Toolbar.vue", via: "type.__file")
        input.components = [
            .init(name: "Toolbar", definition: owner, ownerCandidate: true),
            .init(name: "Button", definition: .init(file: "components/Button.vue", via: "type.__file")),
        ]
        let usage = SourceLocation(file: owner.file, line: 14, column: 6, via: "vue-tracer")
        input.usage = usage
        #expect(try ingest(input).usage == usage)
        input.usage?.line = nil
        #expect(try ingest(input).usage == nil)
        input.usage = usage
        input.components?[0].ownerCandidate = false
        #expect(try ingest(input).usage == nil)
        input.components?[0].ownerCandidate = true
        input.components?[1].definition = owner
        #expect(try ingest(input).usage == nil)
        input.components?[1].definition = .init(file: "components/Button.vue", line: 9, via: "vue-tracer")
        let traced = try ingest(input)
        #expect(traced.usage == nil && traced.components?.last?.definition == nil)
    }

    @Test func proximityIsSeparateFromTheSelectedTarget() throws {
        var web = sample()
        web.dom = DOMTarget(
            tag: "div", role: "div", selector: "div", unique: false, rectCssPx: Box(200, 300, 560, 51),
            context: [
                .init(kind: "nearby", text: "Solde dû"), .init(kind: "section", text: "Résumé"),
            ])
        var marker = Marker(number: 1, offsetMs: 0, point: point)
        marker.web = try ingest(web)
        let detail = Detail(marker, sections: [.dom])
        #expect(detail.dom?.label == nil && detail.dom?.tag == "div")
        #expect(detail.human(marker, sections: [.dom]).contains("près de · Solde dû"))
        var cards = MarkerCards(compact: true)
        let card = cards.render(marker)
        #expect(card.contains("`div` (ambigu) · près de « Solde dû » · section « Résumé »"))
        #expect(!card.contains("div · `div`"))
        for value in ["IBAN", "Solde 123", "1 200,00 €", "token", "alice@example.test"] {
            web.dom?.context = [.init(kind: "nearby", text: value)]
            #expect(try ingest(web).dom?.context == nil)
        }
        web.dom?.context = [.init(kind: "nearby", text: "Solde dû")]
        web.dom?.label = "Titre"
        #expect(try ingest(web).dom?.context == nil)
        web.dom = DOMTarget(
            tag: "span", label: "Question", selector: "h1 > span", unique: true,
            rectCssPx: Box(200, 300, 560, 51), ancestors: ["h1", "header", "main"])
        marker.web = try ingest(web)
        let title = cards.render(marker)
        #expect(title.contains("`h1 > span` (unique) « Question »") && !title.contains("dans main"))
        for selector in ["h2 > span", "h1 > div", "h1 > span > span", "h1 > span<script>"] {
            web.dom?.selector = selector
            #expect(try ingest(web).dom?.selector?.contains(">") != true)
        }
    }

    @Test func privacyAndUncertainEvidence() throws {
        var unsafe = sample()
        unsafe.dom?.label = "Valeur privée"
        unsafe.dom?.ancestorTestIDs = ["customer-jane-doe"]
        unsafe.dom?.selector = #"span[aria-label="Valeur privée"]"#
        unsafe.dom?.context = [
            .init(kind: "table", text: "FR76 3000 4000 0100 0000 0000 123"),
            .init(kind: "label", text: "alice@example.test"),
            .init(kind: "neighbour", text: "FR0000121234"),
            .init(kind: "value", text: "Autre valeur"),
        ]
        unsafe.dom?.tableCell?.rowLabel = "BNPAFRPP"
        unsafe.dom?.identifiers = [
            "id": "radix-auto", "data-testid": "account-222222", "href": "Autre valeur",
            "aria-label": "Valeur privée", "aria-describedby": "hidden bad",
        ]
        unsafe.dom?.evidence = TextEvidence(
            clientWidth: -2, scrollWidth: 1_000_001, textOverflow: "Valeur privée", lineClamp: "0", tooltip: "texte")
        unsafe.slot = "nom invalide"
        let clean = try ingest(unsafe)
        #expect(clean.dom?.ancestorTestIDs == nil)
        #expect(clean.dom?.context == nil && clean.dom?.tableCell?.rowLabel == nil && clean.dom?.identifiers == nil)
        #expect(clean.dom?.evidence == nil && clean.dom?.label == nil && clean.dom?.selector == nil)
        #expect(clean.slot == nil)
        let ax = Sanitizer.capturedAX(AXTarget("AXStaticText", label: "Valeur privée"), web: clean)
        #expect(ax?.label == nil)

        var scoped = sample()
        scoped.dom?.scope = ["shadow custom-dialog"]
        let nested = try ingest(scoped)
        #expect(nested.dom?.nodePath == nil && nested.dom?.tableCell?.rowPath == nil)
        scoped.dom?.scope = []
        scoped.dom?.tableCell?.rowPath = [2, 1, 3]
        #expect(try ingest(scoped).dom?.tableCell?.rowPath == nil)
        scoped.dom?.nodePath = [2, 8193, 5]
        #expect(try ingest(scoped).dom?.nodePath == nil)
        scoped.dom?.nodePath = Array(repeating: 1, count: 49)
        #expect(throws: Reason.invalidResponse) { try ingest(scoped) }
        scoped.dom?.nodePath = nil
        scoped.dom?.context = Array(repeating: DOMContext(kind: "card", text: "Code"), count: 6)
        #expect(throws: Reason.invalidResponse) { try ingest(scoped) }
        let isolated = try ingest(sample(), reason: .crossOrigin)
        #expect(isolated.dom?.tableCell == nil && isolated.dom?.nodePath == nil && isolated.dom?.context == nil)
        #expect(isolated.dom?.identifiers == nil && isolated.dom?.evidence == nil && isolated.slot == nil)
        var stylesOnly = sample()
        stylesOnly.components = nil
        stylesOnly.vueStyles = [.init(file: "components/Table.vue", relation: .ancestor)]
        #expect(try ingest(stylesOnly).slot == nil)
    }
}
