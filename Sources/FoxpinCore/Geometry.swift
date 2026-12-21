import CoreGraphics
import Foundation

/// Unless otherwise named, positions are logical CG points, y increasing downwards.
package struct Point: Codable, Equatable, Sendable {
    package var x: Double
    package var y: Double
    package init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
    package init(_ p: CGPoint) { self.init(p.x, p.y) }
    package var cg: CGPoint { CGPoint(x: x, y: y) }
    package var valid: Bool { abs(x) < 10_000_000 && abs(y) < 10_000_000 }
    package func distance(to other: Point) -> Double { hypot(x - other.x, y - other.y) }
}

package struct Box: Codable, Equatable, Sendable {
    package var x: Double
    package var y: Double
    package var width: Double
    package var height: Double
    package init(_ x: Double, _ y: Double, _ width: Double, _ height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
    package init(_ r: CGRect) { self.init(r.minX, r.minY, r.width, r.height) }
    package init(from a: Point, to b: Point) {
        self.init(min(a.x, b.x), min(a.y, b.y), max(1, abs(a.x - b.x)), max(1, abs(a.y - b.y)))
    }
    package var cg: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    package var center: Point { Point(x + width / 2, y + height / 2) }
    package var valid: Bool {
        Point(x, y).valid && width > 0 && height > 0 && width < 10_000_000 && height < 10_000_000
    }
    package func contains(_ point: Point, slack: Double = 0) -> Bool {
        valid && cg.insetBy(dx: -slack, dy: -slack).contains(point.cg)
    }
    package func matches(_ other: Box, tolerance: Double = 3) -> Bool {
        valid && other.valid && abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
    package func normalized(_ p: Point) -> Point? {
        guard contains(p) else { return nil }
        return Point((p.x - x) / width, (p.y - y) / height)
    }
    package func projected(from base: Box, to target: Box) -> Box {
        let sx = target.width / base.width
        let sy = target.height / base.height
        return Box(target.x + (x - base.x) * sx, target.y + (y - base.y) * sy, width * sx, height * sy)
    }
    package func appKit(primaryHeight: Double) -> CGRect {
        CGRect(x: x, y: primaryHeight - y - height, width: width, height: height)
    }
}

package enum Geometry {
    package static func viewport(webArea: Box, clips: [Box], window: Box, point: Point) -> Box? {
        guard webArea.valid, window.contains(point), webArea.contains(point) else { return nil }
        var visible = webArea.cg.intersection(window.cg)
        for clip in clips where clip.valid {
            guard clip.contains(point, slack: 1) else { return nil }
            visible = visible.intersection(clip.cg)
        }
        // A scrolled document's size is never a substitute for its visible frame.
        guard visible.width >= 60, visible.height >= 48, visible.contains(point.cg),
            visible.minY > window.y || webArea.matches(window, tolerance: 1)
                || clips.contains(where: { $0.height < window.height && $0.contains(point) })
        else { return nil }
        return Box(visible)
    }

    package static func validate(
        _ viewport: Viewport, surface: Box, at point: Point, css: Box?,
        ax: Box?, region: Box? = nil, displayScale: Double? = nil
    ) throws -> Box? {
        let view = Box(0, 0, viewport.width, viewport.height)
        guard surface.valid, view.valid, let uv = surface.normalized(point),
            abs((viewport.scale ?? 1) - 1) < 0.01,
            abs(viewport.scrollX) < 1e8, abs(viewport.scrollY) < 1e8,
            (0.18...6).contains(view.width / surface.width),
            abs(view.height - surface.height * view.width / surface.width) <= max(3, view.height * 0.012)
        else { throw Reason.uncertainGeometry }
        if let ratio = viewport.devicePixelRatio, let displayScale,
            abs(view.width * ratio / displayScale - surface.width) > max(4, surface.width * 0.025)
        {
            throw Reason.uncertainGeometry
        }
        guard let css, css.valid else { throw Reason.uncertainGeometry }
        let projected = css.projected(from: view, to: surface)
        if let region {
            guard surface.cg.insetBy(dx: -1, dy: -1).contains(region.cg), projected.matches(region, tolerance: 2)
            else { throw Reason.uncertainGeometry }
        } else {
            guard css.contains(Point(uv.x * view.width, uv.y * view.height), slack: 1),
                projected.contains(point, slack: 1)
            else { throw Reason.uncertainGeometry }
            if let ax {
                let overlap = ax.cg.intersection(projected.cg)
                let smaller = min(ax.width * ax.height, projected.width * projected.height)
                guard ax.contains(point, slack: 2), overlap.width * overlap.height >= smaller * 0.68
                else { throw Reason.uncertainGeometry }
            }
        }
        return projected
    }

    package static func crop(point: Point, region: Box?, element: Box?, window: Box, pixels: Box) -> (pt: Box, px: Box)?
    {
        guard window.contains(point), pixels.valid else { return nil }
        let requested: CGRect
        if let region {
            guard region.valid, window.cg.contains(region.cg) else { return nil }
            requested = region.cg
        } else if let element, element.contains(point, slack: 2),
            element.width * element.height < window.width * window.height * 0.8
        {
            requested = element.cg.insetBy(dx: -36, dy: -32)
        } else {
            requested = CGRect(x: point.x - 130, y: point.y - 85, width: 260, height: 170)
        }
        let frame = Box(requested.intersection(window.cg))
        let px = frame.projected(from: window, to: pixels).cg.integral.intersection(pixels.cg)
        guard !px.isEmpty else { return nil }
        return (Box(px).projected(from: pixels, to: window), Box(px))
    }
}
