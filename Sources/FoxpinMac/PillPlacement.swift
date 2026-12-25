import CoreGraphics
import FoxpinCore

/// Only the initial position avoids the Dock. Dragging uses the entire display in AppKit points.
package struct PillPlacement {
    package static let compact = CGSize(width: 248, height: 38)
    package static let mini = CGSize(width: 40, height: 80)
    private let bounds: CGRect
    private let initialBounds: CGRect

    package init(screenFrame: CGRect, visibleFrame: CGRect) {
        bounds = screenFrame
        initialBounds = visibleFrame.insetBy(dx: 8, dy: 8)
    }

    package func frame(size: CGSize, position: CGPoint?) -> CGRect {
        if let position { return frame(size: size, at: position, in: bounds) }
        let start = size == Self.mini ? CGPoint(x: 1, y: 0.5) : CGPoint(x: 0.5, y: 0)
        return frame(size: size, at: start, in: initialBounds)
    }

    /// Foxpin 1.2.0 saved positions relative to the inset visible frame.
    package func positionFromVisibleFrame(_ old: CGPoint, mode: PillMode) -> CGPoint {
        position(of: frame(size: mode == .mini ? Self.mini : Self.compact, at: old, in: initialBounds))
    }

    private func frame(size: CGSize, at p: CGPoint, in area: CGRect) -> CGRect {
        return CGRect(
            x: area.minX + (min(1, max(0, p.x)) * max(0, area.width - size.width)).rounded(),
            y: area.minY + (min(1, max(0, p.y)) * max(0, area.height - size.height)).rounded(),
            width: size.width, height: size.height)
    }

    package func constrained(_ frame: CGRect) -> CGRect {
        CGRect(
            x: max(bounds.minX, min(frame.minX, bounds.maxX - frame.width)),
            y: max(bounds.minY, min(frame.minY, bounds.maxY - frame.height)),
            width: frame.width, height: frame.height)
    }

    /// Fractions of the available travel keep manually placed controls stable across Dock changes.
    private func position(of frame: CGRect) -> CGPoint {
        let placed = constrained(frame)
        return CGPoint(
            x: (placed.minX - bounds.minX) / max(1, bounds.width - placed.width),
            y: (placed.minY - bounds.minY) / max(1, bounds.height - placed.height))
    }

    /// Let the bar touch a side without changing shape. Only the cursor at the edge requests Mini.
    package func drop(_ proposed: CGRect, cursor: CGPoint) -> (mode: PillMode, position: CGPoint) {
        if proposed.size == Self.mini { return (.mini, position(of: proposed)) }
        guard cursor.x <= bounds.minX + 1 || cursor.x >= bounds.maxX - 1 else {
            return (.compact, position(of: proposed))
        }
        let mini = CGRect(
            x: cursor.x < bounds.midX ? bounds.minX : bounds.maxX - Self.mini.width,
            y: proposed.midY - Self.mini.height / 2, width: Self.mini.width, height: Self.mini.height)
        return (.mini, position(of: mini))
    }

    /// Secondary content never moves the stop button or expands the bar's hit area.
    package func accessory(size: CGSize, beside bar: CGRect) -> CGRect {
        let gap: CGFloat = 6
        if size.height <= bar.height, bar.size != Self.mini {
            for x in [bar.minX - size.width - gap, bar.maxX + gap] {
                let frame = CGRect(x: x, y: bar.minY, width: size.width, height: size.height)
                if bounds.contains(frame) { return frame }
            }
        }
        let fitsAbove = bar.maxY + gap + size.height <= bounds.maxY
        return constrained(
            CGRect(
                x: bar.midX - size.width / 2, y: fitsAbove ? bar.maxY + gap : bar.minY - gap - size.height,
                width: size.width, height: size.height))
    }
}
