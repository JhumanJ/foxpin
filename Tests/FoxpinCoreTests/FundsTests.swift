import Foundation
import Testing

@testable import FoxpinCore

enum Funds {
    static func sample(webKit: Bool = false) throws -> Snapshot {
        let id = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
        var s = Session(id: id, engine: .local, now: Date(timeIntervalSince1970: 1_786_000_000))
        var policy = Policy()
        policy.chrome = true
        let surface = Box(0, 0, 1100, 800)
        let url = "http://localhost:3000/funds/supports"
        let tab = TabIdentity(window: "3", tab: "7", bounds: surface, url: url, mode: "normal")
        let fixture = try Data(contentsOf: Acceptance.root.appendingPathComponent("Fixtures/funds.json"))
        let frozen = try #require(JSONSerialization.jsonObject(with: fixture) as? [[String: Any]])
        s.durationMs = 10_000
        for (i, offset) in [1225, 3350, 6733, 9530].enumerated() {
            let data =
                try webKit
                ? Data(contentsOf: Acceptance.root.appendingPathComponent("build/observed-funds-\(i+1).json"))
                : JSONSerialization.data(withJSONObject: frozen[i == 3 ? 1 : i])
            let info = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let raw = try #require(info["web"])
            let rawWeb = try JSONDecoder().decode(
                WebObservation.self, from: JSONSerialization.data(withJSONObject: raw))
            let rect = try #require(rawWeb.dom?.rectCssPx)
            let point = Point(rect.x + 5, rect.y + 5)
            let request = try WebRequest(
                url: url, policy: policy, surface: surface, point: point, region: nil, since: Date(),
                nonce: UUID(uuidString: "77777777-7777-4777-8777-777777777777")!)
            // This WebKit fixture runs at 100% zoom on both standard and Retina displays.
            let displayScale = try #require(rawWeb.viewport.devicePixelRatio)
            var result = try WebResult.decode(
                data, request: request, surface: surface, point: point, ax: nil, region: nil, displayScale: displayScale
            )
            result.web.pageGroup = policy.pages.tag(tab, pid: 5, documentStarted: result.documentStarted)
            var marker = Marker(number: i + 1, offsetMs: offset, point: point)
            marker.web = result.web
            s.markers.append(marker)
        }
        let phrases = [
            "Dans ce tableau", "je veux que l’identifiant", "ait la même couleur que le BIC", "sans changer sa police.",
        ]
        let words = [
            TimedWord(phrases[0], 100, 1140), TimedWord(phrases[1], 1320, 3210),
            TimedWord(phrases[2], 3400, 6560), TimedWord(phrases[3], 6940, 9180),
        ]
        // These are simulated observations, independent from the four intentional markers.
        let chrome = "Google Chrome"
        var scroll = Navigation(.scroll, 450)
        scroll.endMs = 820
        s.actions = [
            Navigation(.switchApp, 40, app: chrome),
            scroll, Navigation(.click, 1410),
            Navigation(.click, 3980, app: chrome, role: "AXButton", label: "Détail du support", page: url),
            Navigation(.modal, 4130, app: chrome, role: "AXDialog", label: "Fiche de test", page: url),
            Navigation(.page, 9710, app: chrome, page: "http://localhost:3000/demo/overview"),
        ]
        s.finish([SpeechSpan(0, 9750, text: phrases.joined(separator: " "), words: words)])
        return Snapshot(
            s,
            images: [
                2: ImagePair(crop: Acceptance.png()),
                3: ImagePair(crop: Acceptance.png(), window: Acceptance.png(740, 480)),
            ])
    }
}

struct FundsTests {
    @Test func writeFundsExample() throws {
        let input = try Funds.sample()
        let temporary = try makeTemp()
        defer { try? FileManager.default.removeItem(at: temporary) }
        let destination =
            ProcessInfo.processInfo.environment["FOXPIN_FIXTURE_ROOT"].flatMap { path in
                path.hasPrefix("/") ? URL(fileURLWithPath: path) : nil
            } ?? temporary
        let store = ArchiveStore(root: destination)
        let saved = try store.save(input, replacing: (try? store.reader(input.session.id)) != nil)
        let text = saved.prompt
        #expect(text.hasPrefix("Dans ce tableau [#1]"))
        #expect(text.contains("même cible que #2"))
        #expect(text.contains("Parcours utilisateur, clics et navigation pendant la prise"))
        for hidden in [
            "Navigation observée", "Google Chrome", "AXDialog", "Détail du support", "Fiche de test", "demo/overview",
        ] {
            #expect(!text.contains(hidden))
        }
        #expect(text.contains("même ligne que #2, colonne 6 « BIC » à droite"))
        #expect(text.contains("même typo que #2 · couleur différente rgb(115, 115, 115)"))
        #expect(text.contains("text-neutral-900") && text.contains("p` (ambigu)") && text.contains("span` (ambigu)"))
        #expect(text.components(separatedBy: "/funds/supports").count == 2)
        #expect(text.components(separatedBy: "DataTable.vue").count == 2)
        #expect(!text.contains("00:") && !text.contains("usage observé"))
        let cards = text.components(separatedBy: "## Repères\n")[1].components(separatedBy: "\n\n")[0]
        #expect(cards.count <= 1200)
        #expect(cards.filter { $0 == "📷" }.count == 2)
        #expect(text.contains("`--full` pour #3"))
        #expect(try store.reader(input.session.id).prompt() == text)
        let expected = try String(
            contentsOf: Acceptance.root.appendingPathComponent("Fixtures/funds.expected.md"), encoding: .utf8)
        #expect(text + "\n" == expected)
    }

    @Test func liveWebKitOutput() throws {
        guard ProcessInfo.processInfo.environment["FOXPIN_TEST_WEBKIT"] == "1" else { return }
        let input = try Funds.sample(webKit: true)
        let result = Composer.render(input.session)
        #expect(result.contains("même cible que #2") && result.contains("même ligne que #2"))
        #expect(result.contains("couleur différente") && !result.contains("00:06.733"))
    }

    @Test func insufficientProofMustKeepIndependentCards() throws {
        let take = try Funds.sample().session
        for alteration in 0...6 {
            var s = take
            for i in [2, 3] {
                switch alteration {
                case 0: s.markers[i].web?.pageGroup = nil
                case 1: s.markers[i].web?.pageGroup = String(repeating: "9", count: 32)
                case 2: s.markers[i].web?.dom?.nodePath = nil
                case 3: s.markers[i].web?.dom?.tableCell?.rowLabel = nil
                case 4: s.markers[i].web?.dom?.context = [DOMContext(kind: "section", text: "Autre")]
                case 5:
                    s.markers[i].web?.dom?.nodePath?[1] = 8
                    s.markers[i].web?.dom?.tableCell?.rowPath?[1] = 8
                default: s.markers[i].web?.path = "/autre"
                }
            }
            let text = Composer.render(s)
            #expect(!text.contains("même cible que #2") && !text.contains("même ligne que #2"))
        }
        var sparse = take
        sparse.markers.remove(at: 1)
        sparse.finish([SpeechSpan(0, 9750, text: "À corriger.")])
        let text = Composer.render(sparse)
        #expect(text.hasPrefix("À corriger. [#1] [#3] [#4]"))
        #expect(!text.contains("[#2]") && !text.contains("00:") && !text.contains("screenshot") && !text.contains("📷"))
        #expect(text.components(separatedBy: "Placement approximatif").count == 2)
    }

    @Test func navigationAloneAndVoiceWithoutMarkers() throws {
        var s = try Funds.sample().session
        s.markers = []
        s.finish([])
        #expect(!s.hasContent && !s.canCopyAutomatically)
        #expect(Composer.render(s).isEmpty)
        s.finish([SpeechSpan(200, 800, text: "Garde cet ordre.")])
        let text = Composer.render(s)
        #expect(
            text == """
                Garde cet ordre.

                **Foxpin CLI · Contexte supplémentaire facultatif**
                `foxpin timeline \(s.id)` · Parcours utilisateur, clics et navigation pendant la prise
                """)
        #expect(Composer.render(s, localHelp: false) == "Garde cet ordre.")
        #expect(Composer.emergency(s) == "Garde cet ordre.")
        let events = TimelineEntry.entries(s)
        #expect(events.compactMap(\.action) == s.actions)
        s.actions = []
        #expect(Composer.render(s) == "Garde cet ordre.")
        let click = Navigation(
            .click, 55, app: "Chrome", role: "AXButton", label: "1234567",
            page: "https://example.org/items/90210?code=sensitive#section")
        let safe = Navigation.sanitized(click)
        #expect(safe.label == nil && safe.page == "https://example.org/items/:id")
        var bank = click
        bank.page = "https://example.org/funds/BNPAFRPP?x=hidden"
        #expect(Navigation.sanitized(bank).page == "https://example.org/funds/:id")
        #expect(Sanitizer.observedPath("/funds/supports") == "/funds/supports")
        var field = click
        field.role = "AXTextField"
        #expect(Navigation.sanitized(field) == Navigation(.click, 55))
    }

    @Test func repeatedComponentAndClippingHints() {
        var s = Acceptance.sample()
        var second = Marker(number: 7, offsetMs: 4100, point: Point(600, 265))
        var first = s.markers[0]
        first.web?.framework = .vue
        first.web?.slot = "actions"
        first.web?.dom?.context = [DOMContext(kind: "card", text: "Archives")]
        first.web?.dom?.nodePath = [1, 2, 3]
        second.web = first.web
        second.web?.dom?.context = [DOMContext(kind: "card", text: "Brouillons")]
        second.web?.dom?.nodePath = [1, 4, 3]
        second.web?.dom?.evidence = TextEvidence(
            clientWidth: 45, scrollWidth: 67, overflowX: "hidden", textOverflow: "ellipsis", lineClamp: "2",
            tooltip: "aria-describedby", depth: 1)
        s.markers = [first, second]
        let text = Composer.render(s)
        #expect(text.contains("Archives") && text.contains("Brouillons") && !text.contains("même cible"))
        #expect(text.contains("slot `actions`") && text.contains("BaseButton.vue` (définition)"))
        #expect(text.contains("PublishActions.vue:42:7` (usage observé)"))
        #expect(text.contains("débordement mesuré x 67>45") && text.contains("CSS line-clamp 2"))
        #expect(text.contains("indice d’infobulle") && !text.contains("infobulle liée"))
        second.web?.dom?.evidence?.scrollWidth = 45
        second.web?.dom?.evidence?.tooltip = nil
        let card = Composer.card(second)
        #expect(!card.contains("débordement mesuré") && !card.contains("infobulle") && card.contains("CSS ellipsis"))
    }
}
