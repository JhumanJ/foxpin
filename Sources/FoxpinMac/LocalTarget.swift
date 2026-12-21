import AppKit
import FoxpinCore

/// Resolve an explicit click on our own window using AppKit's local tree.
/// Never send a synchronous AX request to this process on its main thread.
enum LocalTarget {
    @MainActor private static func hit(
        _ point: Point, from window: WindowTarget
    ) -> AXObservation? {
        guard let app = NSApp, let host = app.window(withWindowNumber: Int(window.id)), host.isVisible else {
            return nil
        }
        let height = CGDisplayBounds(CGMainDisplayID()).height
        let hit = CGPoint(x: point.x, y: height - point.y)
        guard window.bounds.appKit(primaryHeight: height).insetBy(dx: -2, dy: -2).contains(hit),
            host.frame.contains(hit)
        else { return AXObservation(reason: .targetChanged) }
        var node = host.accessibilityHitTest(hit) as AnyObject?
        var control: (AnyObject, String, Box)?
        var text: (AnyObject, String, Box)?
        var completed = false
        for _ in 0..<32 {
            guard let item = node else { break }
            if item === host {
                completed = true
                break
            }
            guard let role = item.accessibilityRole?()?.rawValue else { break }
            let sub = item.accessibilitySubrole?()?.rawValue
            if Accessibility.navigationProtected(role: role, subrole: sub, sensitive: false) {
                return AXObservation(reason: .sensitive)
            }
            if let other = item.accessibilityWindow?() as? NSWindow, other !== host {
                return AXObservation(reason: .targetChanged)
            }
            if let frame = item.accessibilityFrame?(), !frame.isEmpty, frame.contains(hit) {
                let box = Box(frame).appKit(primaryHeight: height)
                if Accessibility.controls.contains(role) || role == "AXMenuBarItem" {
                    if control == nil { control = (item, role, Box(box)) }
                } else if role == "AXStaticText" && text == nil {
                    text = (item, role, Box(box))
                }
            }
            let next = item.accessibilityParent?() as AnyObject?
            if next === item { break }
            node = next
        }
        guard let (item, role, frame) = control ?? text,
            completed || (item.accessibilityWindow?() as? NSWindow) === host
        else { return nil }
        // Never query AXValue or a window title, including on the history screen.
        let label = Sanitizer.localLabel(item.accessibilityLabel?() ?? item.accessibilityTitle?(), limit: 120)
        let identifier = Privacy.identifier(Sanitizer.localLabel(item.accessibilityIdentifier?(), limit: 80))
        return AXObservation(target: AXTarget(role, label: label, identifier: identifier, rectPt: frame))
    }

    static func read(_ point: Point, from window: WindowTarget, region: Bool) async -> AXObservation {
        guard window.pid == getpid() else { return AXObservation(reason: .targetChanged) }
        if region { return AXObservation() }
        if let local = await hit(point, from: window) { return local }
        // Menu windows and some SwiftUI controls only publish their AX hierarchy
        // through the process API. Do that work on a bounded, non-main task.
        let observed = await Task.detached(priority: .userInitiated) {
            Accessibility.read(point, from: window, region: false)
        }.value
        if let target = observed.target {
            guard let rect = target.rectPt, rect.contains(point, slack: 2),
                window.bounds.cg.insetBy(dx: -3, dy: -3).contains(rect.cg)
            else { return AXObservation(reason: .noElement) }
            var clean = observed
            clean.target?.label = Sanitizer.localLabel(target.label, limit: 120)
            clean.target?.identifier = Privacy.identifier(Sanitizer.localLabel(target.identifier, limit: 80))
            return clean
        }
        return observed
    }
}
