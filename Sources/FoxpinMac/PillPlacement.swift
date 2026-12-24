import CoreGraphics
import FoxpinCore

/// AppKit points, relative to the usable part of one display (excluding the Dock and menu bar).
package struct PillPlacement {
    package static let compact = CGSize(width: 248, height: 38)
    package static let mini = CGSize(width: 40, height: 80)
    package static let gap: CGFloat = 8
    private let bounds: CGRect

    package init(visibleFrame: CGRect) {
        bounds = visibleFrame.insetBy(dx: Self.gap, dy: Self.gap)
    }

    /// Store the fraction of travel, not the screen origin or a pixel offset.
    /// This keeps an edge attached when the resolution or Dock changes.
    package func frame(size: CGSize, position: CGPoint?) -> CGRect {
        let mini = size == Self.mini
        let p = position ?? (mini ? CGPoint(x: 1, y: 0.5) : CGPoint(x: 0.5, y: 0))
        let x = mini ? (p.x < 0.5 ? 0.0 : 1.0) : min(1, max(0, p.x))
        return CGRect(
            x: bounds.minX + (x * max(0, bounds.width - size.width)).rounded(),
            y: bounds.minY + (min(1, max(0, p.y)) * max(0, bounds.height - size.height)).rounded(),
            width: size.width, height: size.height)
    }

    package func constrained(_ frame: CGRect) -> CGRect {
        CGRect(
            x: max(bounds.minX, min(frame.minX, bounds.maxX - frame.width)),
            y: max(bounds.minY, min(frame.minY, bounds.maxY - frame.height)),
            width: frame.width, height: frame.height)
    }

    /// Change shape only on release. The pointer can cross displays during a drag.
    package func drop(_ proposed: CGRect) -> (mode: PillMode, position: CGPoint) {
        let mini = proposed.size == Self.mini || proposed.minX <= bounds.minX || proposed.maxX >= bounds.maxX
        var frame = proposed
        if mini {
            frame = CGRect(
                x: proposed.midX < bounds.midX ? bounds.minX : bounds.maxX - Self.mini.width,
                y: proposed.midY - Self.mini.height / 2, width: Self.mini.width, height: Self.mini.height)
        }
        let placed = constrained(frame)
        let position = CGPoint(
            x: (placed.minX - bounds.minX) / max(1, bounds.width - placed.width),
            y: (placed.minY - bounds.minY) / max(1, bounds.height - placed.height))
        return (mini ? .mini : .compact, position)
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
