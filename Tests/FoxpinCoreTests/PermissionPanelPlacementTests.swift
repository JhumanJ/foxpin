import AppKit
import Testing

@testable import FoxpinMac

struct PermissionPanelPlacementTests {
    private let size = CGSize(width: 300, height: 160)
    private let desktop = CGRect(x: 0, y: 60, width: 1440, height: 810)
    private let settingsPID: pid_t = 52

    private func window(
        _ rect: CGRect, pid: pid_t = 52, layer: Int = 0, visible: Bool = true, alpha: Double = 1
    ) -> [String: Any] {
        [
            kCGWindowOwnerPID as String: pid,
            kCGWindowLayer as String: layer,
            kCGWindowIsOnscreen as String: visible,
            kCGWindowAlpha as String: alpha,
            kCGWindowBounds as String: rect.dictionaryRepresentation,
        ]
    }

    @Test func onlyFrontmostPlausibleSettingsWindowIsUsed() throws {
        let rect = CGRect(x: 40, y: 80, width: 720, height: 620)
        let ignored: [[String: Any]] = [
            [:], window(rect, pid: 7), window(rect, layer: 1), window(rect, visible: false),
            window(rect, alpha: 0), window(CGRect(x: 0, y: 0, width: 400, height: 350)),
            window(CGRect(x: 0, y: 0, width: 900, height: 40)), window(rect.offsetBy(dx: 2000, dy: 0)),
        ]
        func locate(_ entries: [[String: Any]]) -> PermissionPanelPlacement.Position? {
            PermissionPanelPlacement.locate(
                size: size, windows: entries, settingsPIDs: [settingsPID], primaryHeight: 900,
                visibleFrames: [desktop])
        }
        #expect(locate(ignored) == nil)
        let position = try #require(locate(ignored + [window(rect), window(rect.offsetBy(dx: 600, dy: 0))]))
        #expect(!position.pointsRight)
        #expect(position.frame.minX > rect.maxX)
        #expect(position.frame.midY == 900 - rect.midY)
        #expect(desktop.contains(position.frame))
    }

    @Test func leftAndRightSpacesIncludeTheirExactWidth() throws {
        for x: CGFloat in [220, 300] {
            let settings = CGRect(x: x, y: 160, width: 720, height: 570)
            let screen = CGRect(x: 0, y: 0, width: 1240, height: 900)
            let result = try #require(
                PermissionPanelPlacement.position(size: size, settings: settings, visibleFrames: [screen]))
            #expect(screen.contains(result.frame))
            #expect(result.frame.size == size)
            #expect(result.frame.midY == settings.midY)
            if x == 220 {
                #expect(!result.pointsRight && result.frame.minX == settings.maxX)
            } else {
                #expect(result.pointsRight && result.frame.maxX == settings.minX)
            }
        }
    }

    @Test func projectsUsingPrimaryHeightEvenOnAnUpperOrLowerScreen() throws {
        for screen in [
            CGRect(x: -1600, y: 950, width: 1600, height: 900),
            CGRect(x: 0, y: -1080, width: 1920, height: 1040),
        ] {
            let cgRect = CGRect(x: screen.maxX - 750, y: 900 - screen.maxY + 110, width: 700, height: 540)
            let result = try #require(
                PermissionPanelPlacement.locate(
                    size: size, windows: [window(cgRect)], settingsPIDs: [settingsPID], primaryHeight: 900,
                    visibleFrames: [desktop, screen]))
            #expect(screen.contains(result.frame))
            #expect(result.pointsRight && result.frame.maxX < cgRect.minX)
            #expect(result.frame.midY == screen.maxY - 110 - cgRect.height / 2)
        }
    }

    @Test func straddlingWindowUsesLargestVisibleIntersection() throws {
        let left = CGRect(x: -1200, y: -80, width: 1200, height: 900)
        let settings = CGRect(x: -520, y: 20, width: 820, height: 620)
        let result = try #require(
            PermissionPanelPlacement.position(size: size, settings: settings, visibleFrames: [desktop, left]))
        #expect(left.contains(result.frame) && result.pointsRight)
        #expect(result.frame.maxX < settings.minX)
    }

    @Test func narrowScreenUsesVerticalClearanceBeforeCoveringTheSidebar() throws {
        let screen = CGRect(x: 52, y: 64, width: 940, height: 820)
        for y: CGFloat in [80, 338] {
            let settings = CGRect(x: 160, y: y, width: 740, height: 500)
            let result = try #require(
                PermissionPanelPlacement.position(size: size, settings: settings, visibleFrames: [screen]))
            #expect(screen.contains(result.frame) && result.frame.size == size)
            #expect(result.frame.maxY < settings.minY || result.frame.minY > settings.maxY)
        }
        let tall = CGRect(x: 160, y: 70, width: 740, height: 800)
        let result = try #require(
            PermissionPanelPlacement.position(size: size, settings: tall, visibleFrames: [screen]))
        #expect(result.pointsRight && result.frame.minX == screen.minX)
        #expect(result.frame.maxX <= tall.minX + 200)
    }

    @Test func fullScreenAndSmallMarginsKeepTheGuideOverTheSidebar() throws {
        let guide = CGSize(width: 276, height: 362)
        for margin: CGFloat in [0, 40, 100] {
            let settings = CGRect(
                x: desktop.minX + margin, y: desktop.minY, width: desktop.width - margin, height: desktop.height)
            let result = try #require(
                PermissionPanelPlacement.position(size: guide, settings: settings, visibleFrames: [desktop]))
            #expect(result.pointsRight && result.frame.minX == desktop.minX)
            #expect(result.frame.maxX <= settings.minX + 198)
            #expect(result.frame.width == min(guide.width, margin + 198))
            #expect(result.frame.height == (margin < 78 ? 432 : 362))
            #expect(result.frame.midY == settings.midY)
        }
    }

    @Test func partiallyHiddenSidebarPreservesReadabilityAndUsesFreeRightSpaceWhenPossible() throws {
        let screen = CGRect(x: -940, y: 70, width: 940, height: 390)
        let guide = CGSize(width: 276, height: 362)
        let cropped = CGRect(x: screen.minX - 120, y: screen.minY, width: 1060, height: 390)
        let result = try #require(
            PermissionPanelPlacement.position(size: guide, settings: cropped, visibleFrames: [screen]))
        #expect(result.frame.width == 190 && result.frame.height == screen.height)
        #expect(screen.contains(result.frame) && result.frame.maxX < cropped.midX)
        let offset = cropped.offsetBy(dx: -210, dy: 0)
        let beside = try #require(
            PermissionPanelPlacement.position(size: guide, settings: offset, visibleFrames: [screen]))
        #expect(!beside.pointsRight && beside.frame.minX >= offset.maxX)
        #expect(screen.contains(beside.frame) && beside.frame.width == 190)
    }

    @Test func noMissingScreenFallbackAndNoPanelOutsideTheVisibleFrame() throws {
        let settings = CGRect(x: 90, y: 810, width: 720, height: 500)
        #expect(PermissionPanelPlacement.position(size: size, settings: settings, visibleFrames: []) == nil)
        #expect(PermissionPanelPlacement.position(size: .zero, settings: settings, visibleFrames: [desktop]) == nil)
        let result = try #require(
            PermissionPanelPlacement.position(size: size, settings: settings, visibleFrames: [desktop]))
        #expect(result.frame.maxY == desktop.maxY && desktop.contains(result.frame))
        let oversized = try #require(
            PermissionPanelPlacement.position(
                size: CGSize(width: 2000, height: 1500), settings: settings, visibleFrames: [desktop]))
        #expect(desktop.contains(oversized.frame))
        #expect(oversized.frame.height == desktop.height && oversized.frame.maxX <= settings.minX + 198)
    }
}
