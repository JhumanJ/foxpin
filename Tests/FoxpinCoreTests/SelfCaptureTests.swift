import AppKit
import FoxpinCore
import ImageIO
import SwiftUI
import Testing

@testable import FoxpinMac

@MainActor
struct SelfCaptureTests {
    private let bounds = Box(-840, -320, 400, 280)

    // No ordering, focus changes, screen capture or AX permission requests.
    private func fixture() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: CGRect(x: -10_000, y: -10_000, width: bounds.width, height: bounds.height),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    @Test func exactWindowRequiredForPixels() {
        let target = WindowTarget(
            pid: getpid(), id: UInt32.max, bounds: bounds, app: Application("Fixture", "test.fixture"), scale: 2)
        #expect(SelfCapture.assessment(target, point: bounds.center, region: nil) == .unavailable)
    }

    @Test func nativeFieldsRegionsAndLayoutChanges() throws {
        let window = fixture()
        defer { window.close() }
        let container = NSView(frame: NSRect(x: 20, y: 30, width: 350, height: 220))
        window.contentView?.addSubview(container)
        let field = NSSecureTextField(frame: CGRect(x: 30, y: 150, width: 140, height: 28))
        field.isEditable = false
        container.addSubview(field)
        let label = NSTextField(labelWithString: "Label")
        label.frame = CGRect(x: 40, y: 30, width: 50, height: 20)
        container.addSubview(label)
        let otherPoint = Point(bounds.x + 80, bounds.y + 210)
        func check(_ point: Point, region: Box? = nil) -> SelfCapture.Assessment {
            SelfCapture.assessContent(of: window, bounds: bounds, point: point, region: region)
        }
        let first = check(otherPoint)
        #expect(first.allowPixels && !first.sensitive)
        #expect(first.masks.count == 1)
        let direct = Point(bounds.x + 75, bounds.y + 80)
        #expect(first.masks.first?.contains(direct) == true)
        #expect(check(direct) == .protected)
        #expect(check(otherPoint, region: Box(bounds.x + 185, bounds.y + 95, 120, 120)) == .protected)
        field.setFrameOrigin(NSPoint(x: 30, y: 80))
        #expect(check(otherPoint) != first)
        #expect(!check(direct).sensitive)
        field.isHidden = true
        #expect(check(otherPoint).masks.isEmpty)
        let editor = NSTextView(frame: NSRect(x: 30, y: 150, width: 140, height: 28))
        editor.isEditable = true
        container.addSubview(editor)
        #expect(check(direct) == .protected)
    }

    @Test func swiftUIFieldsInNestedHostingView() throws {
        let window = fixture()
        defer { window.close() }
        let wrapper = NSView(frame: CGRect(x: 20, y: 25, width: 340, height: 220))
        let host = NSHostingView(
            rootView: VStack(spacing: 20) {
                TextField("Search", text: .constant("")).textFieldStyle(.plain)
                TextField("Note", text: .constant(""), axis: .vertical).lineLimit(1...4)
                SecureField("Key", text: .constant(""))
            })
        host.frame = wrapper.bounds
        wrapper.addSubview(host)
        window.contentView?.addSubview(wrapper)
        window.contentView?.layoutSubtreeIfNeeded()
        let blank = Point(bounds.x + 2, bounds.y + 2)
        let assessment = SelfCapture.assessContent(of: window, bounds: bounds, point: blank, region: nil)
        #expect(assessment.allowPixels && !assessment.sensitive)
        #expect(assessment.masks.count >= 3)
        for field in assessment.masks {
            let direct = SelfCapture.assessContent(of: window, bounds: bounds, point: field.center, region: nil)
            #expect(direct == .protected)
        }
    }

    @Test func masksBeforeFullAndCropEncodingAtRetinaScale() throws {
        let surface = try #require(
            CGContext(
                data: nil, width: 800, height: 560, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        surface.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        surface.fill(CGRect(x: 0, y: 0, width: 800, height: 560))
        let original = try #require(surface.makeImage())
        #expect(try Images.redacted(original, window: bounds, masks: []) === original)
        let field = Box(bounds.x + 115.25, bounds.y + 32.5, 120, 26)
        let image = try Images.redacted(original, window: bounds, masks: [field])
        let (pair, assets) = try Images.encode(
            image, mode: .window, window: bounds, point: Point(bounds.x + 200, bounds.y + 108),
            region: nil, element: nil)
        let full = try #require(pair.window)
        let crop = try #require(assets.cropRectPt)
        for (png, frame) in [(pair.crop, crop), (full, bounds)] {
            let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
            let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            func pixel(_ point: Point) throws -> [UInt8] {
                let area = CGRect(
                    x: ((point.x - frame.x) * 2).rounded(.down),
                    y: ((point.y - frame.y) * 2).rounded(.down), width: 1, height: 1)
                let piece = try #require(decoded.cropping(to: area))
                let single = try #require(
                    CGContext(
                        data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                single.draw(piece, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                let memory = try #require(single.data)
                return Array(UnsafeBufferPointer(start: memory.assumingMemoryBound(to: UInt8.self), count: 4))
            }
            let hidden = try pixel(field.center)
            #expect(hidden[3] == 255 && hidden.prefix(3).allSatisfy { $0 < 100 })
            #expect(try pixel(Point(bounds.x + 180, bounds.y + 130)).allSatisfy { $0 == 255 })
        }
    }
}
