import AppKit
import FoxpinCore
import FoxpinMac

final class FloatingPanel: NSPanel {
    private var recordingSurface: RecordingSurface?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    init(frame: CGRect, interactive: Bool) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        isMovable = false
        hidesOnDeactivate = false
        level = .statusBar
        hasShadow = false
        ignoresMouseEvents = !interactive
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        recordingSurface = RecordingSurface(windowNumber: windowNumber, interactive: interactive)
        sharingType = .none
        animationBehavior = .none
    }
}

@MainActor final class Overlay {
    private var focus: FloatingPanel?
    private var selection: FloatingPanel?
    private var expiry: Task<Void, Never>?
    private var regionExpiry: Task<Void, Never>?
    private var primaryHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? CGDisplayBounds(CGMainDisplayID()).height
    }
    private var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func show(_ rect: CGRect, _ style: MarkView.Style, existing: FloatingPanel?) -> FloatingPanel {
        let window = existing ?? FloatingPanel(frame: rect, interactive: false)
        let drawing = (window.contentView as? MarkView) ?? MarkView(frame: CGRect(origin: .zero, size: rect.size))
        drawing.style = style
        window.contentView = drawing
        window.alphaValue = 1
        window.setFrame(rect, display: true)
        window.orderFrontRegardless()
        drawing.needsDisplay = true
        return window
    }
    func clearHighlight() {
        expiry?.cancel()
        expiry = nil
        focus?.orderOut(nil)
        focus = nil
    }
    func pulse(_ point: Point) {
        clearHighlight()
        let box = Box(point.x - 20, point.y - 20, 40, 40)
        focus = show(box.appKit(primaryHeight: primaryHeight), .pulse, existing: nil)
        if !reduce {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.28
                focus?.animator().alphaValue = 0.18
            }
        }
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(310)) } catch { return }
            self?.clearHighlight()
        }
    }
    func highlight(_ rect: Box, marker: Marker) {
        guard rect.valid, rect.width < 15000, rect.height < 15000 else { return }
        clearHighlight()
        focus = show(rect.appKit(primaryHeight: primaryHeight).insetBy(dx: -5, dy: -5), .outline, existing: nil)
        expiry = Task { [weak self] in
            for _ in 0..<5 {
                do { try await Task.sleep(for: .milliseconds(110)) } catch { return }
                let valid = await Task.detached { ContextProvider.validates(marker) }.value
                guard !Task.isCancelled else { return }
                if !valid { break }
            }
            self?.clearHighlight()
        }
    }
    func armed() {
        clearHighlight()
        let cursor = NSEvent.mouseLocation
        let box = CGRect(x: cursor.x - 16, y: cursor.y - 16, width: 32, height: 32)
        selection = show(box, .crosshair, existing: selection)
        regionExpiry?.cancel()
        regionExpiry = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            self?.hideRegion()
        }
    }
    func region(_ box: Box) {
        if focus != nil { clearHighlight() }
        regionExpiry?.cancel()
        let base = box.appKit(primaryHeight: primaryHeight)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?.visibleFrame
        let labelBelow = base.minY - 32 >= (screen?.minY ?? 0)
        let left = min(base.minX, max((screen?.minX ?? base.minX), (screen?.maxX ?? base.maxX) - 155))
        let frame = CGRect(
            x: left - 6, y: base.minY - (labelBelow ? 34 : 6), width: max(160, base.maxX - left + 12),
            height: base.height + 40)
        let local = base.offsetBy(dx: -frame.minX, dy: -frame.minY)
        selection = show(frame, .region(local, labelBelow), existing: selection)
    }
    func hideRegion() {
        regionExpiry?.cancel()
        regionExpiry = nil
        selection?.orderOut(nil)
        selection = nil
    }
    func clear() {
        clearHighlight()
        hideRegion()
    }
}

private final class MarkView: NSView {
    enum Style {
        case pulse, outline, crosshair
        case region(CGRect, Bool)
    }
    var style = Style.outline
    private let tint = Brand.accent
    override func draw(_ dirtyRect: NSRect) {
        func stroke(_ path: NSBezierPath) {
            Brand.ink.withAlphaComponent(0.8).setStroke()
            path.lineWidth = 4
            path.stroke()
            tint.setStroke()
            path.lineWidth = 2
            path.stroke()
        }
        switch style {
        case .pulse:
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 4, dy: 4))
            tint.withAlphaComponent(0.28).setFill()
            ring.fill()
            stroke(ring)
            Brand.paper.setFill()
            NSBezierPath(ovalIn: bounds.insetBy(dx: 16, dy: 16)).fill()
        case .outline:
            let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 3, dy: 3), xRadius: 7, yRadius: 7)
            stroke(shape)
        case .crosshair:
            let path = NSBezierPath()
            path.move(to: CGPoint(x: 2, y: 16))
            path.line(to: CGPoint(x: 30, y: 16))
            path.move(to: CGPoint(x: 16, y: 2))
            path.line(to: CGPoint(x: 16, y: 30))
            stroke(path)
        case .region(let r, let below):
            tint.withAlphaComponent(0.13).setFill()
            let shape = NSBezierPath(rect: r)
            shape.fill()
            stroke(shape)
            for x in [r.minX, r.maxX] {
                for y in [r.minY, r.maxY] {
                    let corner = NSBezierPath()
                    corner.move(to: CGPoint(x: x - 5, y: y))
                    corner.line(to: CGPoint(x: x + 5, y: y))
                    corner.move(to: CGPoint(x: x, y: y - 5))
                    corner.line(to: CGPoint(x: x, y: y + 5))
                    stroke(corner)
                }
            }
            let text = "\(Int(r.width.rounded())) × \(Int(r.height.rounded())) pt" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold), .foregroundColor: Brand.paper,
            ]
            let size = text.size(withAttributes: attrs)
            let label = CGRect(x: 6, y: below ? 3 : r.maxY + 7, width: size.width + 20, height: 24)
            Brand.ink.withAlphaComponent(0.96).setFill()
            NSBezierPath(roundedRect: label, xRadius: 7, yRadius: 7).fill()
            text.draw(at: CGPoint(x: label.minX + 10, y: label.midY - size.height / 2), withAttributes: attrs)
        }
    }
}
