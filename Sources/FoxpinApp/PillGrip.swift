import AppKit
import SwiftUI

/// A local mouse sequence on the meter, timer and count. Buttons keep their own
/// AppKit tracking. Screen coordinates avoid feedback when the panel itself moves.
struct PillGrip: NSViewRepresentable {
    var press: () -> Void
    var move: (CGPoint, CGPoint, Bool) -> Void

    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {
        view.press = press
        view.move = move
    }

    final class Handle: NSView {
        var press: (() -> Void)?
        var move: ((CGPoint, CGPoint, Bool) -> Void)?
        private var start: CGPoint?
        private var dragging = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

        override func mouseDown(with event: NSEvent) {
            start = event.locationInWindow
            dragging = false
        }
        override func mouseDragged(with event: NSEvent) { track(event, end: false) }
        override func mouseUp(with event: NSEvent) {
            defer { start = nil }
            guard start != nil else { return }
            track(event, end: true)
            if !dragging { press?() }
        }

        private func track(_ event: NSEvent, end: Bool) {
            guard let start, let window else { return }
            let point = event.locationInWindow
            guard dragging || hypot(point.x - start.x, point.y - start.y) >= 4 else { return }
            dragging = true
            let cursor = window.convertPoint(toScreen: point)
            move?(CGPoint(x: cursor.x - start.x, y: cursor.y - start.y), cursor, end)
        }
    }
}
