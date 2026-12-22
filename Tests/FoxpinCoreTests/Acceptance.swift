import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import FoxpinCore

enum Acceptance {
    static let uuid = UUID(uuidString: "70c45c31-3ecd-49e1-9af0-b44e139783f8")!
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    static func sample(now: Date = Date(timeIntervalSince1970: 1_787_000_000)) -> Session {
        var s = Session(id: uuid, engine: .local, now: now)
        s.durationMs = 18_420
        let view = Viewport(width: 1280, height: 800, scrollX: 0, scrollY: 330, devicePixelRatio: 2, scale: 1)
        let chrome = Application("Google Chrome", "com.google.Chrome")
        var button = Marker(number: 1, offsetMs: 2140, point: Point(708, 268))
        button.app = chrome
        button.ax = AXTarget("AXButton", label: "Publier")
        let dom = DOMTarget(
            tag: "button", role: "button", label: "Publier", labelSource: "aria-label", leaf: "path",
            selector: #"[data-testid="publish"]"#, unique: true, rectCssPx: Box(680, 150, 112, 36))
        let owner = SourceLocation(file: "components/editor/PublishActions.vue", via: "type.__file")
        let base = SourceLocation(file: "components/ui/BaseButton.vue", via: "type.__file")
        button.web = WebObservation(
            origin: "http://localhost:3000", path: "/forms/:id/edit", viewport: view, dom: dom,
            css: ["borderRadius": "8px"],
            components: [
                Component(name: "FormEditor"),
                Component(name: "PublishActions", definition: owner, ownerCandidate: true),
                Component(name: "BaseButton", definition: base),
            ],
            usage: SourceLocation(file: owner.file, line: 42, column: 7, via: "verified-inspector-location"))
        var region = Marker(number: 2, offsetMs: 4820, point: Point(608, 344))
        region.kind = .region
        region.regionPt = Box(608, 344, 284, 72)
        region.app = chrome
        region.web = WebObservation(
            origin: "http://localhost:3000", path: "/forms/:id/edit", viewport: view,
            regionCssPx: Box(608, 244, 284, 72))
        button.web?.pageGroup = String(repeating: "a", count: 32)
        region.web?.pageGroup = button.web?.pageGroup
        region.assets.crop = Assets.path(2, full: false)
        region.assets.cropRectPt = region.regionPt
        region.assets.pointInCropPx = Point(0, 0)
        region.assets.targetInCropPx = Box(0, 0, 284, 72)
        var example = Marker(number: 3, offsetMs: 10310, point: Point(550, 830))
        example.web = WebObservation(
            origin: "https://example.org", path: "/pricing", viewport: view,
            dom: DOMTarget(tag: "button", label: "Start free", unique: false, rectCssPx: Box(490, 700, 124, 40)),
            css: ["borderRadius": "10px", "fontWeight": "600"])
        example.app = chrome
        var native = Marker(number: 4, offsetMs: 15760, point: Point(90, 29))
        native.app = Application("Finder", "com.apple.finder")
        native.ax = AXTarget("AXButton", label: "Partager")
        native.assets.crop = Assets.path(4, full: false)
        native.assets.cropRectPt = Box(0, 0, 180, 90)
        native.assets.pointInCropPx = Point(90, 29)
        native.assets.targetInCropPx = Box(71, 14, 38, 30)
        s.markers = [button, region, example, native]
        let words = [
            TimedWord("Ce", 900, 1100), TimedWord("bouton-là", 1300, 2030), TimedWord("je", 2320, 2480),
            TimedWord("veux", 2530, 2700), TimedWord("le", 2770, 2830), TimedWord("descendre", 3000, 3500),
            TimedWord("ici.", 3700, 4670),
        ]
        s.finish([
            SpeechSpan(500, 5300, text: "Ce bouton-là je veux le descendre ici.", words: words),
            SpeechSpan(
                5900, 10400, text: "Et pour le style, inspire-toi de ça.",
                words: [TimedWord("Et pour le style, inspire-toi de ça.", 6250, 10000)]),
            SpeechSpan(
                11900, 16700, text: "Au survol, j’aimerais le même genre de tooltip qu’ici.",
                words: [TimedWord("Au survol, j’aimerais le même genre de tooltip qu’ici.", 12130, 15600)]),
        ])
        return s
    }
    static func png(_ width: Int = 284, _ height: Int = 72) -> Data {
        let c = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(red: 1, green: 242 / 255, blue: 228 / 255, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: width, height: height))
        c.setFillColor(red: 1, green: 84 / 255, blue: 28 / 255, alpha: 1)
        c.fillEllipse(in: CGRect(x: 8, y: 8, width: height - 16, height: height - 16))
        let bytes = NSMutableData()
        let dst = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dst, c.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(dst))
        return bytes as Data
    }
}
@Test func acceptanceText() throws {
    let source = Acceptance.sample()
    let actual = Composer.render(source)
    let expected = try String(
        contentsOf: Acceptance.root.appendingPathComponent("Fixtures/expected.md"), encoding: .utf8)
    #expect(actual == String(expected.dropLast()))
    #expect(actual.hasPrefix("Ce bouton-là [#1]"))
    #expect(!actual.contains("Mes commentaires") && !actual.contains("Utilise le skill"))
    let sessionLines = actual.components(separatedBy: "\n").filter { $0.contains(source.id) }
    #expect(
        sessionLines == [
            "**Foxpin CLI · Contexte supplémentaire facultatif** · `foxpin inspect \(source.id) {numeroRepere}` · `--all` · `--components` `--dom` `--css` `--ax`",
            "`foxpin screenshot \(source.id) {numeroRepere}` · 📷 [#2], [#4]",
        ])
    var silent = source
    silent.finish([])
    #expect(Composer.render(silent).hasPrefix("## Repères\n- [#1]"))
    #expect(!Composer.emergency(silent).contains(source.id))
    #expect(!Composer.emergency(silent).hasPrefix("\n"))
    let cards = actual.components(separatedBy: "## Repères\n")[1].components(separatedBy: "\n\n")[0]
    print(
        "4 repères · \(cards.count) caractères, \(cards.utf8.count) octets. Total \(actual.count) caractères, \(actual.utf8.count) octets"
    )
    #expect(cards.count <= 4 * 300)
}

@Test func longCaptureListsKeepRealNumbersAndPreserveIndividualImages() throws {
    let home = try makeTemp()
    defer { try? FileManager.default.removeItem(at: home) }
    let store = ArchiveStore(root: home)
    var session = Session(engine: .none)
    session.durationMs = 360_000
    let chrome = Application("Google Chrome", "com.google.Chrome")
    let png = Acceptance.png()
    var images = [Int: ImagePair]()
    for n in 1...31 {
        var marker = Marker(number: n, offsetMs: n * 10_000, point: Point(90, 29))
        marker.app = chrome
        marker.ax = AXTarget("AXButton", label: "Google Chrome")
        session.markers.append(marker)
        images[n] = ImagePair(crop: png, window: [4, 8, 19, 26, 29].contains(n) ? png : nil)
    }
    let saved = try store.save(Snapshot(session, images: images))
    let lines = saved.prompt.components(separatedBy: "\n")
    let cards = lines.filter { $0.hasPrefix("- [#") }
    #expect(cards == (1...31).map { "- [#\($0)] · Chrome · AXButton « Google Chrome »" })
    #expect(saved.prompt.filter { $0 == "📷" }.count == 1)
    #expect(lines.last?.hasSuffix("📷 [#1–#31] · `--full` pour [#4], [#8], …, [#29]") == true)
    let reader = try store.reader(session.id)
    #expect(try reader.marker(19).app == chrome)
    #expect(try reader.screenshot(19).number == 19)
    #expect(try reader.screenshot(19, full: true).number == 19)
    var sparse = saved.session
    sparse.markers.removeAll { ![4, 11, 18, 19, 23].contains($0.number) }
    #expect(Composer.render(sparse).hasSuffix("📷 [#4], [#11], …, [#23] · `--full` pour [#4], [#19]"))
}

@Test func identicalImageCoverageUsesOneRange() {
    var session = Acceptance.sample()
    #expect(!Composer.render(session).contains("--locate"))
    session.markers[0].web?.usage = nil
    for i in session.markers.indices {
        let n = session.markers[i].number
        session.markers[i].assets.crop = Assets.path(n, full: false)
        session.markers[i].assets.window = Assets.path(n, full: true)
    }
    let export = Composer.render(session)
    #expect(export.contains("`--locate`") && !Composer.render(session, localHelp: false).contains("--locate"))
    #expect(export.hasSuffix("📷 [#1–#4] · `--full`"))
    #expect(export.components(separatedBy: "Foxpin CLI").last?.split(separator: "\n").count == 2)
    session.markers.remove(at: 1)
    #expect(Composer.render(session).hasSuffix("📷 [#1], [#3], [#4] · `--full`"))
}

@Test func generatedMarkerReferencesAreClosedAtThePasteCursor() throws {
    var session = Acceptance.sample()
    session.markers.remove(at: 2)
    let tail = #"(?<!\S)#[\p{L}\p{M}\p{N}_-]*\z"#
    #expect("📷 #2, #4".range(of: tail, options: .regularExpression) != nil)
    var repeated = try Funds.sample().session
    repeated.actions = []
    for language in AppLanguage.allCases {
        session.metadataLanguage = language
        repeated.metadataLanguage = language
        session.markers[2].assets.window = nil
        let crops = Composer.render(session)
        #expect(crops.hasSuffix("📷 [#2], [#4]"))
        session.markers[2].assets.window = Assets.path(4, full: true)
        let full = Composer.render(session)
        #expect(full.contains("`--full`") && full.contains("[#4]"))
        for text in [
            full, Composer.render(repeated), Composer.render(repeated, localHelp: false),
            Composer.emergency(repeated),
        ] {
            #expect(text.range(of: tail, options: .regularExpression) == nil)
            #expect(text.last?.isWhitespace == false)
        }
    }
    var dictation = Session(engine: .local)
    dictation.finish([SpeechSpan(0, 1000, text: "Voir la PR #42")])
    #expect(Composer.render(dictation) == "Voir la PR #42")
}

@Test(arguments: [false, true], [false, true])
func localHelpUsesRecordedAssetsAndActions(captures: Bool, navigation: Bool) throws {
    let home = try makeTemp()
    defer { try? FileManager.default.removeItem(at: home) }
    let store = ArchiveStore(root: home)
    var take = try Acceptance.snapshot()
    if captures {
        take.images[4]?.window = Acceptance.png(640, 480)
    } else {
        // The input markers still reference crops. Only saved images may be advertised.
        take.images.removeAll()
    }
    if navigation { take.session.actions = [Navigation(.click, 2310)] }
    let saved = try store.save(take)
    let id = saved.session.id
    let body = Composer.render(saved.session, localHelp: false)
    #expect(body.hasPrefix("Ce bouton-là [#1]"))
    #expect(!body.contains(id) && !body.contains("Foxpin CLI") && !body.contains("{numeroRepere}"))
    #expect(!body.contains("📷"))
    var footer =
        "**Foxpin CLI · Contexte supplémentaire facultatif** · `foxpin inspect \(id) {numeroRepere}` · `--all` · `--components` `--dom` `--css` `--ax`"
    if captures { footer += "\n`foxpin screenshot \(id) {numeroRepere}` · 📷 [#2], [#4] · `--full` pour [#4]" }
    if navigation { footer += (captures ? " · " : "\n") + "`foxpin timeline \(id)`" }
    #expect(saved.prompt == body + "\n\n" + footer)
    #expect(try store.reader(id).prompt().utf8.elementsEqual(saved.prompt.utf8))
}
