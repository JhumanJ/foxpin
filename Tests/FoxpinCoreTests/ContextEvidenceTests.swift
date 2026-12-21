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

    private func ingest(_ web: WebObservation, reason: Reason? = nil) throws -> WebObservation {
        var policy = Policy()
        policy.chrome = true
        let req = try WebRequest(
            url: web.address, policy: policy, surface: surface, point: point,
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
