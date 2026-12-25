import CoreGraphics
import Testing

@testable import FoxpinCore
@testable import FoxpinMac

struct PillPlacementTests {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let visible = CGRect(x: 0, y: 88, width: 1512, height: 861)
    private var layout: PillPlacement { PillPlacement(screenFrame: screen, visibleFrame: visible) }

    @Test func compactStartsCenteredEightPointsAboveTheDock() {
        let bar = layout.frame(size: PillPlacement.compact, position: nil)
        #expect(bar == CGRect(x: 632, y: 96, width: 248, height: 38))
        let mini = layout.frame(size: PillPlacement.mini, position: nil)
        #expect(mini.maxX == 1504 && abs(mini.midY - visible.midY) <= 0.5)
        let other = CGRect(x: -1920, y: -400, width: 1920, height: 1100)
        let sideDock = other.divided(atDistance: 86, from: .minXEdge).remainder
        let placement = PillPlacement(screenFrame: other, visibleFrame: sideDock)
        let second = placement.frame(size: PillPlacement.compact, position: nil)
        #expect(second.midX == sideDock.midX && second.minY == sideDock.minY + 8)
        let left = placement.frame(size: PillPlacement.compact, position: .zero)
        #expect(left.origin == other.origin)
    }

    @Test func dragBothFormatsOverTheDockWithoutSnappingOrChangingShape() {
        for size in [PillPlacement.compact, PillPlacement.mini] {
            for x in [screen.minX, 378, screen.maxX - size.width] {
                for y in [screen.minY, 20, 85, screen.maxY - size.height] {
                    let proposed = CGRect(origin: CGPoint(x: x, y: y), size: size)
                    let drop = layout.drop(proposed, cursor: CGPoint(x: x + 17, y: y + 16))
                    #expect(drop.mode == (size == PillPlacement.mini ? .mini : .compact))
                    #expect(layout.constrained(proposed) == proposed)
                    #expect(layout.frame(size: size, position: drop.position) == proposed)
                    let hiddenDock = PillPlacement(screenFrame: screen, visibleFrame: screen)
                    #expect(hiddenDock.frame(size: size, position: drop.position) == proposed)
                }
            }
        }
        let outside = CGRect(x: -12, y: -9, width: 248, height: 38)
        #expect(layout.drop(outside, cursor: CGPoint(x: 10, y: 10)).mode == .compact)
        #expect(layout.constrained(outside).origin == .zero)
    }

    @Test func onlyPushingTheCursorToTheSideEntersMiniAndKeepsStopAccessible() {
        for x in [screen.minX, screen.maxX - 0.5] {
            for y in [screen.minY, 415, screen.maxY - 1] {
                let proposed = CGRect(origin: CGPoint(x: x - 22, y: y - 19), size: PillPlacement.compact)
                let drop = layout.drop(proposed, cursor: CGPoint(x: x, y: y))
                #expect(drop.mode == .mini)
                for size in [PillPlacement.mini, PillPlacement.compact] {
                    let frame = layout.frame(size: size, position: drop.position)
                    #expect(screen.contains(frame))
                    #expect(x == 0 ? frame.minX == 0 : frame.maxX == screen.maxX)
                }
            }
        }
    }

    @Test func savedPositionAdaptsToChangesInDisplayAndRestoresLegacyPlacements() {
        let moved = CGRect(origin: CGPoint(x: 348, y: 243), size: PillPlacement.compact)
        let drop = layout.drop(moved, cursor: CGPoint(x: 370, y: 262))
        let other = CGRect(x: -1280, y: 240, width: 1280, height: 690)
        let changed = PillPlacement(screenFrame: other, visibleFrame: other.insetBy(dx: 20, dy: 80))
        let restored = changed.frame(size: moved.size, position: drop.position)
        #expect(other.contains(restored))
        let next = changed.drop(restored, cursor: CGPoint(x: restored.midX, y: restored.midY))
        #expect(abs(next.position.y - drop.position.y) < 0.001)
        #expect(changed.frame(size: moved.size, position: CGPoint(x: -42, y: 32)).maxY == other.maxY)
        let oldCompact = layout.positionFromVisibleFrame(CGPoint(x: 0.5, y: 0), mode: .compact)
        #expect(layout.frame(size: moved.size, position: oldCompact) == layout.frame(size: moved.size, position: nil))
        let oldMini = layout.positionFromVisibleFrame(CGPoint(x: 0, y: 1), mode: .mini)
        let mini = layout.frame(size: PillPlacement.mini, position: oldMini)
        #expect(mini.minX == 8 && mini.maxY == visible.maxY - 8)
    }

    @Test func secondaryControlsFlipWithoutCoveringTheBar() {
        for x in [0.0, 0.5, 1.0] {
            for y in [0.0, 1.0] {
                let bar = layout.frame(size: PillPlacement.compact, position: CGPoint(x: x, y: y))
                for size in [CGSize(width: 180, height: 38), CGSize(width: 428, height: 118)] {
                    let extra = layout.accessory(size: size, beside: bar)
                    #expect(screen.contains(extra))
                    #expect(!extra.intersects(bar))
                    if size.height == bar.height { #expect(extra.minY == bar.minY) }
                }
            }
        }
    }
}
