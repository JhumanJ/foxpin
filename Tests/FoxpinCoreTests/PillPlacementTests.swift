import CoreGraphics
import Testing

@testable import FoxpinCore
@testable import FoxpinMac

struct PillPlacementTests {
    private let visible = CGRect(x: 0, y: 88, width: 1512, height: 861)

    @Test func compactStartsCenteredEightPointsAboveTheDock() {
        let layout = PillPlacement(visibleFrame: visible)
        let bar = layout.frame(size: PillPlacement.compact, position: nil)
        #expect(bar == CGRect(x: 632, y: 96, width: 248, height: 38))
        #expect(layout.drop(bar).mode == .compact)
        let sideDock = CGRect(x: -1860, y: -400, width: 1700, height: 1100)
        let second = PillPlacement(visibleFrame: sideDock).frame(size: PillPlacement.compact, position: nil)
        #expect(second.midX == sideDock.midX && second.minY == sideDock.minY + 8)
    }

    @Test func droppingAndExpandingAtBothEdgesKeepsTheWholePillAccessible() {
        let layout = PillPlacement(visibleFrame: visible)
        for x in [-250.0, 1700.0] {
            for y in [-1000.0, 415.0, 2000.0] {
                let drop = layout.drop(CGRect(origin: CGPoint(x: x, y: y), size: PillPlacement.compact))
                #expect(drop.mode == .mini)
                #expect(drop.position.x == (x < 0 ? 0 : 1))
                for size in [PillPlacement.mini, PillPlacement.compact] {
                    let frame = layout.frame(size: size, position: drop.position)
                    #expect(visible.insetBy(dx: 8, dy: 8).contains(frame))
                    #expect(x < 0 ? frame.minX == 8 : frame.maxX == 1504)
                }
            }
        }
        let mini = layout.frame(size: PillPlacement.mini, position: nil)
        #expect(mini.maxX == 1504 && abs(mini.midY - visible.midY) <= 0.5)
        let left = layout.drop(mini.offsetBy(dx: -950, dy: 0))
        #expect(left.mode == .mini && left.position.x == 0)
    }

    @Test func savedPositionAdaptsToChangesInDisplayAndDock() {
        let layout = PillPlacement(visibleFrame: visible)
        let moved = CGRect(origin: CGPoint(x: 348, y: 243), size: PillPlacement.compact)
        let drop = layout.drop(moved)
        #expect(drop.mode == .compact)
        #expect(layout.frame(size: moved.size, position: drop.position) == moved)
        let other = CGRect(x: -1280, y: 240, width: 1280, height: 690)
        let changed = PillPlacement(visibleFrame: other)
        let restored = changed.frame(size: moved.size, position: drop.position)
        #expect(other.contains(restored))
        #expect(abs(changed.drop(restored).position.y - drop.position.y) < 0.001)
        #expect(changed.frame(size: moved.size, position: CGPoint(x: -42, y: 32)).maxY == other.maxY - 8)
        let pinned = layout.drop(moved.offsetBy(dx: 0, dy: -500))
        #expect(pinned.mode == .compact && pinned.position.y == 0)
        #expect(changed.frame(size: moved.size, position: pinned.position).minY == other.minY + 8)
    }

    @Test func secondaryControlsFlipWithoutCoveringTheBar() {
        let layout = PillPlacement(visibleFrame: visible)
        for x in [0.0, 0.5, 1.0] {
            for y in [0.0, 1.0] {
                let bar = layout.frame(size: PillPlacement.compact, position: CGPoint(x: x, y: y))
                for size in [CGSize(width: 180, height: 38), CGSize(width: 428, height: 118)] {
                    let extra = layout.accessory(size: size, beside: bar)
                    #expect(visible.insetBy(dx: 8, dy: 8).contains(extra))
                    #expect(!extra.intersects(bar))
                    if size.height == bar.height { #expect(extra.minY == bar.minY) }
                }
            }
        }
    }
}
