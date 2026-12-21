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

    @Test func privacyAndUncertainEvidence() throws {
        var unsafe = sample()
        unsafe.dom?.label = "Valeur privée"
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
