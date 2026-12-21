import AppKit
import FoxpinCore

/// Inspect only our own AppKit views. No text, accessibility value or interprocess
/// AX call is needed, including for fields embedded in a SwiftUI hosting view.
@MainActor
enum SelfCapture {
    struct Assessment: Sendable, Equatable {
        let sensitive: Bool
        let allowPixels: Bool
        var masks: [Box] = []

        static let unavailable = Self(sensitive: false, allowPixels: false)
        static let protected = Self(sensitive: true, allowPixels: false)
    }

    static func assessment(_ window: WindowTarget, point: Point, region: Box?) -> Assessment {
        guard window.pid == getpid(), window.id > 0, let app = NSApp,
            let local = app.windows.first(where: { $0.windowNumber == Int(window.id) }),
            local.isVisible, !local.isMiniaturized, let top = NSScreen.screens.first?.frame.maxY,
            Box(local.frame.minX, top - local.frame.maxY, local.frame.width, local.frame.height)
                .matches(window.bounds, tolerance: 1)
        else { return .unavailable }
        return assessContent(of: local, bounds: window.bounds, point: point, region: region)
    }

    static func assessContent(of window: NSWindow, bounds: Box, point: Point, region: Box?) -> Assessment {
        guard let content = window.contentView, bounds.contains(point), region?.valid != false else {
            return .unavailable
        }
        // Include title bar accessories as well as the content. Walk every
        // NSHostingView's backing subviews, including the active field editor.
        var pending = [content.superview ?? content]
        var masks: [Box] = []
        var stable = true
        var visited = 0
        while let view = pending.popLast() {
            visited += 1
            guard visited <= 4096, view.window === window else { return .unavailable }
            if view.isHidden { continue }
            pending.append(contentsOf: view.subviews)
            let editor = view as? NSTextView
            guard
                view is NSSecureTextField || (view as? NSTextField)?.isEditable == true
                    || editor?.isEditable == true || editor?.isFieldEditor == true
            else { continue }
            // Model frames may already be at their destination during an animation.
            // In that case the screen pixels cannot be safely located.
            if window.inLiveResize { stable = false }
            var ancestor: NSView? = view
            while let current = ancestor, stable {
                if let layer = current.layer, let visible = layer.presentation() {
                    stable =
                        visible.frame == layer.frame && visible.bounds == layer.bounds
                        && CATransform3DEqualToTransform(layer.transform, visible.transform)
                }
                ancestor = current.superview
            }
            let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
            guard Box(rect).valid else { return .unavailable }
            // AppKit global coordinates increase upwards. Use the actual window
            // frame as the reference so this also works on secondary displays.
            let field = CGRect(
                x: bounds.x + rect.minX - window.frame.minX, y: bounds.y + window.frame.maxY - rect.maxY,
                width: rect.width, height: rect.height)
            let hit = field.insetBy(dx: -1, dy: -1)
            if hit.contains(point.cg) || region.map({ hit.intersects($0.cg) }) == true {
                return .protected
            }
            // Cover antialiasing, a focus ring and fractional window origins.
            let padded = field.insetBy(dx: -8, dy: -8).intersection(bounds.cg)
            if !padded.isEmpty { masks.append(Box(padded)) }
        }
        return Assessment(sensitive: false, allowPixels: stable, masks: masks)
    }
}
