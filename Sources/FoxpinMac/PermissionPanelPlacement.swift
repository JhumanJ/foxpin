import AppKit
import FoxpinCore

package enum PermissionPanelPlacement {
    package struct Position {
        package let frame: CGRect
        /// The guide sits to the left of the Settings pane.
        package let pointsRight: Bool
    }

    @MainActor package static func locate(size: CGSize) -> Position? {
        let pids = Set(
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences")
                .filter { !$0.isTerminated && !$0.isHidden }.map(\.processIdentifier))
        let screens = NSScreen.screens
        guard !pids.isEmpty, let primary = screens.first,
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return nil }
        return locate(
            size: size, windows: windows, settingsPIDs: pids, primaryHeight: primary.frame.height,
            visibleFrames: screens.map(\.visibleFrame))
    }

    /// WindowServer reports front to back. Use geometry only, never window titles or pixels.
    static func locate(
        size: CGSize, windows: [[String: Any]], settingsPIDs: Set<pid_t>, primaryHeight: CGFloat,
        visibleFrames: [CGRect]
    ) -> Position? {
        guard primaryHeight.isFinite, primaryHeight > 0 else { return nil }
        for window in windows {
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid > 0, settingsPIDs.contains(pid),
                window[kCGWindowLayer as String] as? Int == 0,
                window[kCGWindowIsOnscreen as String] as? Bool != false,
                (window[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let rect = CGRect(dictionaryRepresentation: bounds), !rect.isEmpty, Box(rect).valid,
                rect.width >= 500, rect.height >= 320
            else { continue }
            // All displays share the primary screen's top edge as the CG coordinate origin.
            let settings = Box(rect).appKit(primaryHeight: primaryHeight)
            if let result = position(size: size, settings: settings, visibleFrames: visibleFrames) { return result }
        }
        return nil
    }

    /// Coordinates here are in AppKit points. Use the display holding most of the window.
    static func position(size: CGSize, settings: CGRect, visibleFrames: [CGRect]) -> Position? {
        func area(on screen: CGRect) -> CGFloat {
            let overlap = settings.intersection(screen)
            return overlap.isEmpty ? 0 : overlap.width * overlap.height
        }
        let screens = visibleFrames.filter { !$0.isEmpty && Box($0).valid }
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
            !settings.isEmpty, Box(settings).valid,
            let screen = screens.max(by: { area(on: $0) < area(on: $1) }),
            area(on: screen) > 0
        else { return nil }
        var width = min(size.width, screen.width)
        var height = min(size.height, screen.height)
        let visible = settings.intersection(screen)
        let left = visible.minX - screen.minX
        let right = screen.maxX - visible.maxX
        let above = screen.maxY - visible.maxY
        let below = visible.minY - screen.minY
        let gap: CGFloat = 12
        func guide(x: CGFloat, y: CGFloat, pointsRight: Bool) -> Position {
            let frame = CGRect(
                x: min(max(x, screen.minX), screen.maxX - width),
                y: min(max(y, screen.minY), screen.maxY - height),
                width: width, height: height)
            return Position(frame: frame, pointsRight: pointsRight)
        }
        var centeredY: CGFloat { visible.midY - height / 2 }
        if max(left, right) >= width {
            let onLeft = left > right
            return guide(
                x: onLeft ? visible.minX - gap - width : visible.maxX + gap, y: centeredY, pointsRight: onLeft)
        }
        // On a narrow display prefer empty space above or below the window.
        if max(above, below) >= height {
            return guide(
                x: visible.minX - width / 2, y: above > below ? visible.maxY + gap : visible.minY - gap - height,
                pointsRight: true)
        }
        // Estimate the visible sidebar from the actual window edge, even when it is offscreen.
        // Keep the guide readable and give wrapped text more room when narrowing it.
        let sidebar = max(0, min(visible.maxX, settings.minX + 198) - visible.minX)
        let limit = max(190, left + sidebar)
        if width > limit {
            width = limit
            height = min(screen.height, height + 70)
        }
        if left + sidebar < width, right >= width {
            return guide(x: visible.maxX + gap, y: centeredY, pointsRight: false)
        }
        return guide(x: screen.minX, y: centeredY, pointsRight: true)
    }
}
