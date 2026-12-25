import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import FoxpinCore
@testable import FoxpinMac

struct WindowAnnotationTests {
    private let window = Box(-840, -320, 400, 200)
    private let button = Box(-570, -290, 60, 28)
    private var marker: Marker {
        var result = Marker(number: 1, offsetMs: 2140, point: button.center)
        result.app = Application("Example", "dev.example", windowPt: window)
        return result
    }

    private func decode(_ data: Data) throws -> CGImage {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> [UInt8] {
        let piece = try #require(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        let context = try #require(
            CGContext(
                data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(piece, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let memory = try #require(context.data)
        return Array(UnsafeBufferPointer(start: memory.assumingMemoryBound(to: UInt8.self), count: 4))
    }

    @Test func elementAndReverseRegionAtRetinaScale() throws {
        let source = try decode(Acceptance.png(800, 400))
        for region in [nil, button] {
            var m = marker
            if let region {
                m.kind = .region
                m.regionPt = region
                m.screenPointPt = Point(region.cg.maxX, region.cg.maxY)
            }
            let (_, assets) = try Images.encode(
                source, mode: .window, window: window, point: #require(m.screenPointPt),
                region: region, element: region == nil ? button : nil)
            m.assets = assets
            // A web target can be more precise than its enclosing accessibility element.
            m.ax = AXTarget("AXGroup", rectPt: Box(-600, -300, 120, 45))
            let outline = try #require(WindowAnnotation(m, width: 800, height: 400))
            #expect(outline.target == .frame(CGRect(x: 540, y: 60, width: 120, height: 56)))
        }
    }

    @Test func useOnlyReliableBoundsOrTheActualClick() throws {
        var m = marker
        m.ax = AXTarget("AXButton", rectPt: button)
        #expect(
            WindowAnnotation(m, width: 400, height: 200)?.target == .frame(CGRect(x: 270, y: 30, width: 60, height: 28))
        )
        for rect in [nil, window, Box(-750, -245, 40, 20)] {
            m.ax?.rectPt = rect
            let outline = try #require(WindowAnnotation(m, width: 400, height: 200))
            #expect(outline.target == .click(CGPoint(x: 300, y: 44)))
            let marked = try decode(#require(WindowAnnotation.render(Acceptance.png(400, 200), for: m)))
            #expect(try pixel(marked, 310, 44)[1] < 120)
            #expect(try pixel(marked, 300, 44)[1] > 220)
        }
        #expect(WindowAnnotation(m, width: 400, height: 350) == nil)
        m.warnings = [.targetChanged]
        #expect(WindowAnnotation(m, width: 400, height: 200) == nil)
        m.warnings = [.unknownPrivacy]
        #expect(WindowAnnotation(m, width: 400, height: 200) == nil)
        m.warnings = []
        m.app?.windowPt = nil
        #expect(WindowAnnotation(m, width: 400, height: 200) == nil)
    }

    @Test func selectionAtTheWindowEdgeKeepsTheEntireOutlineVisible() throws {
        var m = marker
        m.kind = .region
        m.regionPt = Box(-520, -320, 80, 48)
        m.screenPointPt = m.regionPt?.center
        let png = Acceptance.png(400, 200)
        let marked = try decode(#require(WindowAnnotation.render(png, for: m)))
        #expect(try pixel(marked, 360, 3)[1] < 120)
        #expect(try pixel(marked, 397, 20)[1] < 120)
        #expect(try pixel(marked, 360, 24)[1] > 220)
        m.regionPt = Box(-520, -320, 100, 48)
        #expect(WindowAnnotation.render(png, for: m) == nil)
    }

    @Test func fullPreviewIsPrivateDisposableAndDoesNotAffectTheTake() throws {
        let root = try makeTemp()
        let files = FileManager.default
        defer { try? files.removeItem(at: root) }
        let store = ArchiveStore(root: root)
        var take = try Acceptance.snapshot()
        var m = marker
        m.kind = .region
        m.regionPt = button
        let (images, assets) = try Images.encode(
            decode(Acceptance.png(800, 400)), mode: .window, window: window, point: button.center,
            region: button, element: nil)
        m.assets = assets
        take.session.markers[0] = m
        take.images[1] = images
        let saved = try store.save(take)
        let reader = try store.reader(saved.session.id)
        let original = try reader.screenshot(1, full: true, original: true)
        let captures = URL(fileURLWithPath: original.path).deletingLastPathComponent()
        let preview = captures.appendingPathComponent("1-window-marked.png")
        let manifest = captures.deletingLastPathComponent().appendingPathComponent("session.json")
        let before = try Data(contentsOf: manifest)
        #expect(try reader.screenshot(1).width == 120)
        #expect(!files.fileExists(atPath: preview.path))
        let full = try reader.screenshot(1, full: true)
        #expect(full.path == preview.path && full.width == 800 && full.height == 400 && full.full)
        let bytes = try Data(contentsOf: preview)
        let marked = try decode(bytes)
        #expect(marked.width == 800 && marked.height == 400)
        // The frame surrounds the top-right region. Its interior and mirror position are untouched.
        #expect(try pixel(marked, 600, 54)[1] < 120)
        #expect(try pixel(marked, 534, 88)[1] < 120)
        #expect(try pixel(marked, 600, 88)[1] > 220)
        #expect(try pixel(marked, 600, 346)[1] > 220)
        let attributes = try files.attributesOfItem(atPath: preview.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        try files.removeItem(at: preview)
        let crop = try reader.screenshot(1)
        try files.createSymbolicLink(atPath: preview.path, withDestinationPath: crop.path)
        #expect(try reader.screenshot(1, full: true).path == preview.path)
        #expect(try Data(contentsOf: preview) == bytes)
        #expect(try reader.cropData(1) == images.crop)
        #expect(try Data(contentsOf: URL(fileURLWithPath: original.path)) == images.window)
        #expect(try reader.snapshot().images[1]?.window == images.window)
        #expect(try reader.prompt() == saved.prompt)
        #expect(try Data(contentsOf: manifest) == before)
        try store.delete(saved.session.id)
        #expect(!files.fileExists(atPath: preview.path))
    }
}
