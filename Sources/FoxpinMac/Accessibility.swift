import AppKit
import ApplicationServices
import FoxpinCore

struct WindowTarget: Sendable {
    let pid: pid_t
    let id: CGWindowID
    let bounds: Box
    let app: Application
    let scale: Double?
    var chrome: Bool { app.bundleID == ChromeEvents.bundleID }

    static func find(_ point: Point) -> WindowTarget? {
        let own = getpid()
        let windows =
            CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        var screen: CGDirectDisplayID = 0
        var count: UInt32 = 0
        CGGetDisplaysWithPoint(point.cg, 1, &screen, &count)
        let display = count > 0 ? screen : nil
        let candidates = windows.lazy.compactMap { entry -> WindowTarget? in
            guard let pid = entry[kCGWindowOwnerPID as String] as? Int32, pid > 0,
                let id = entry[kCGWindowNumber as String] as? UInt32,
                let level = entry[kCGWindowLayer as String] as? Int, pid == own || (0...101).contains(level),
                let dict = entry[kCGWindowBounds as String] as? NSDictionary,
                let rect = CGRect(dictionaryRepresentation: dict), rect.contains(point.cg),
                rect.width > 2, rect.height > 2, (entry[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                let owner = NSRunningApplication(processIdentifier: pid)
            else { return nil }
            let bundle = owner.bundleIdentifier ?? ""
            if ["com.apple.WindowManager", "com.apple.WindowServer"].contains(bundle) { return nil }
            // “Foxpin Développement” resembles a CLI invocation to the text filter.
            // Use a constant only for our own process, never for a lookalike window.
            let name =
                pid == own && bundle == Product.bundleID
                ? "Foxpin" : Privacy.clean(owner.localizedName, limit: 80) ?? "Application"
            let bounds = Box(rect)
            var scale: Double?
            if let display, let mode = CGDisplayCopyDisplayMode(display), mode.width > 0 {
                scale = Double(mode.pixelWidth) / Double(mode.width)
            }
            return WindowTarget(
                pid: pid, id: id, bounds: bounds,
                app: Application(
                    name, bundle, pid: pid, windowID: id, windowPt: bounds, displayID: display),
                scale: scale)
        }
        return resolve(candidates, display: display.map(CGDisplayBounds)) { Accessibility.owner(at: point) }
    }

    /// The Dock can report a display-sized window above every app even where the
    /// Dock is transparent. Require agreement with the first underlying window.
    /// Never look through a different app or infer the owner from keyboard focus.
    static func resolve(
        _ candidates: some Sequence<WindowTarget>, display: CGRect?, hit: () -> pid_t?
    ) -> WindowTarget? {
        var expected: pid_t?
        for window in candidates {
            if window.pid == getpid() {
                switch RecordingSurface.behavior(of: window.id) {
                case .pill: return nil
                case .overlay: continue
                case nil: break
                }
            }
            if window.app.bundleID == "com.apple.dock", let display, window.bounds.cg.contains(display) {
                guard let owner = expected ?? hit(), owner > 0 else { return nil }
                expected = owner
                if owner != window.pid { continue }
            }
            if let expected, window.pid != expected { return nil }
            return window
        }
        return nil
    }
    func matches(_ point: Point) -> Bool {
        guard let current = Self.find(point) else { return false }
        return current.id == id && current.pid == pid && current.bounds.matches(bounds, tolerance: 1)
    }
}

struct AXObservation: Sendable {
    var target: AXTarget?
    var webArea = false
    var webURL: String?
    var viewport: Box?
    var reason: Reason?
}

enum Accessibility {
    // The timeout of a system-wide AX object applies to this process. Set it
    // once, on first use. Per-element timeouts below remain independent.
    private static let boundedHitTest = AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.05)

    static func owner(at point: Point) -> pid_t? {
        guard AXIsProcessTrusted(), boundedHitTest == .success else { return nil }
        var element: AXUIElement?
        guard
            AXUIElementCopyElementAtPosition(
                AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &element
            ) == .success, let element
        else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid > 0 else { return nil }
        return pid
    }

    static let controls: Set<String> = [
        "AXButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXLink", "AXSwitch",
        "AXMenuItem", "AXMenuButton", "AXDisclosureTriangle", "AXToolbarButton", "AXTab", "AXSlider", "AXStepper",
        "AXCell",
    ]
    static let fields: Set<String> = ["AXSecureTextField", "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    private static let containers: Set<String> = [
        "AXWindow", "AXWebArea", "AXScrollArea", "AXApplication", "AXDocument",
    ]
    private static func get<T>(_ el: AXUIElement, _ key: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, key as CFString, &value) == .success else { return nil }
        return value as? T
    }
    /// Ask for a small fixed set together. Reading every property in a separate
    /// cross-process call quickly exhausts the hit-test budget on a deep web page.
    private struct Layer {
        let role: String
        let subrole: String?
        let sensitive: Bool
        let parent: AXUIElement?
        init?(_ node: AXUIElement) {
            let keys = [kAXRoleAttribute, kAXSubroleAttribute, "AXProtectedContent", "AXEditable", kAXParentAttribute]
            var values: CFArray?
            if AXUIElementCopyMultipleAttributeValues(node, keys as CFArray, [], &values) == .success,
                let values = values as? [AnyObject], values.count == keys.count, let name = values[0] as? String
            {
                role = name
                subrole = values[1] as? String
                sensitive = (values[2] as? Bool) == true || (values[3] as? Bool) == true
                // Unsupported attributes are represented by an AXValue containing an error.
                parent = CFGetTypeID(values[4]) == AXUIElementGetTypeID() ? (values[4] as! AXUIElement) : nil
            } else {
                guard let name: String = Accessibility.get(node, kAXRoleAttribute) else { return nil }
                role = name
                subrole = Accessibility.get(node, kAXSubroleAttribute)
                sensitive =
                    (Accessibility.get(node, "AXProtectedContent") as Bool?) == true
                    || (Accessibility.get(node, "AXEditable") as Bool?) == true
                parent = Accessibility.get(node, kAXParentAttribute)
            }
        }
    }
    private static func rect(_ el: AXUIElement) -> Box? {
        guard let p: AXValue = get(el, kAXPositionAttribute), let s: AXValue = get(el, kAXSizeAttribute),
            AXValueGetType(p) == .cgPoint, AXValueGetType(s) == .cgSize
        else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p, .cgPoint, &position), AXValueGetValue(s, .cgSize, &size) else { return nil }
        let b = Box(CGRect(origin: position, size: size))
        return b.valid ? b : nil
    }
    private static func safeLabel(_ node: AXUIElement, role: String) -> String? {
        guard !fields.contains(role), !containers.contains(role) else { return nil }
        for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute] {
            if let value = Privacy.clean(get(node, key)) { return value }
        }
        return nil
    }
    private static func looksPrivate(_ window: AXUIElement) -> Bool {
        guard let title: String = get(window, kAXTitleAttribute) else { return false }
        return privateTitle(title)
    }
    static func privateTitle(_ title: String) -> Bool {
        let tail = title.suffix(180).lowercased()
        return [
            "incognito", "navigation privée", "private browsing", "private window", "inkognito",
            "incógnito", "无痕", "シークレット", "시크릿", "инкогнито", "anônima",
        ].contains {
            tail.contains($0)
        }
    }
    static func read(_ point: Point, from window: WindowTarget, region: Bool)
        -> AXObservation
    {
        guard AXIsProcessTrusted() else { return AXObservation(reason: .permissionDenied) }
        let application = AXUIElementCreateApplication(window.pid)
        let deadline = DispatchTime.now().uptimeNanoseconds + 240_000_000
        let timeout: Float = 0.065
        AXUIElementSetMessagingTimeout(application, timeout)
        var raw: AXUIElement?
        guard AXUIElementCopyElementAtPosition(application, Float(point.x), Float(point.y), &raw) == .success, let raw
        else {
            return AXObservation(reason: .noElement)
        }
        var pid: pid_t = 0
        guard AXUIElementGetPid(raw, &pid) == .success, pid == window.pid else {
            return AXObservation(reason: .targetChanged)
        }
        AXUIElementSetMessagingTimeout(raw, timeout)
        if let axWindow: AXUIElement = get(raw, kAXWindowAttribute) {
            AXUIElementSetMessagingTimeout(axWindow, timeout)
            if let frame = rect(axWindow),
                !frame.matches(window.bounds, tolerance: 6) && (window.chrome || !frame.contains(point, slack: 2))
            {
                return AXObservation(reason: .targetChanged)
            }
            if window.chrome && looksPrivate(axWindow) { return AXObservation(reason: .privateWindow) }
        }
        var result = AXObservation()
        var chain: [(AXUIElement, String, String?)] = []
        var node: AXUIElement? = raw
        var clips: [Box] = []
        var webFrame: Box?
        for _ in 0..<34 {
            guard let el = node, DispatchTime.now().uptimeNanoseconds < deadline else { break }
            AXUIElementSetMessagingTimeout(el, timeout)
            guard let layer = Layer(el) else { break }
            let role = layer.role
            let sub = layer.subrole
            if fields.contains(role) || sub?.contains("Secure") == true || layer.sensitive {
                return AXObservation(reason: .sensitive)
            }
            if role == "AXWindow" || role == "AXApplication" { break }
            if role == "AXWebArea" {
                result.webArea = true
                webFrame = rect(el)
                if let address: URL = get(el, kAXURLAttribute) {
                    result.webURL = address.absoluteString
                } else if let address: String = get(el, kAXURLAttribute) {
                    result.webURL = address
                }
                clips = []
            } else if webFrame != nil
                && ["AXScrollArea", "AXGroup", "AXSplitGroup", "AXPane", "AXTabGroup"].contains(role),
                let frame = rect(el), frame.contains(point)
            {
                clips.append(frame)
            }
            if chain.count < 9 && !result.webArea { chain.append((el, role, sub)) }
            if let parent = layer.parent, CFEqual(parent, el) { break }
            node = layer.parent
        }
        if let webFrame {
            result.viewport = Geometry.viewport(webArea: webFrame, clips: clips, window: window.bounds, point: point)
        }
        if DispatchTime.now().uptimeNanoseconds >= deadline {
            result.reason = .timeout
            result.viewport = nil
            return result
        }
        guard !region, !chain.isEmpty else { return result }
        let idx = chain.firstIndex { controls.contains($0.1) } ?? 0
        let (el, role, sub) = chain[idx]
        guard !containers.contains(role) else { return result }
        let ancestors = chain.dropFirst(idx + 1).filter { !containers.contains($0.1) }.prefix(3).map { $0.1 }
        let frame = rect(el).flatMap { $0.contains(point, slack: 2) ? $0 : nil }
        let enabled: Bool? = get(el, kAXEnabledAttribute)
        let selected: Bool? = get(el, kAXSelectedAttribute)
        let label = safeLabel(el, role: role) ?? (idx > 0 ? safeLabel(raw, role: chain[0].1) : nil)
        result.target = AXTarget(
            role, label: label, subrole: Privacy.identifier(sub),
            identifier: Privacy.identifier(Privacy.clean(get(el, kAXIdentifierAttribute), limit: 80)),
            disabled: enabled.map { !$0 }, selected: selected, rectPt: frame, ancestors: ancestors)
        return result
    }
}

extension Accessibility {
    /// A passive navigation sample has narrower rules than an explicit
    /// marker. Do not retain a partial chain or read labels on the way up.
    static func navigationHit(
        _ point: Point, from window: WindowTarget, expectedURL: String?, deadline: UInt64,
        cancelled: () -> Bool
    ) -> NavigationSample.Hit? {
        guard window.chrome == (expectedURL != nil), AXIsProcessTrusted() else { return nil }
        let limit = min(deadline, DispatchTime.now().uptimeNanoseconds + 75_000_000)
        let application = AXUIElementCreateApplication(window.pid)
        let timeout: Float = 0.02
        AXUIElementSetMessagingTimeout(application, timeout)
        var raw: AXUIElement?
        guard !cancelled(), DispatchTime.now().uptimeNanoseconds < limit,
            AXUIElementCopyElementAtPosition(application, Float(point.x), Float(point.y), &raw) == .success, let raw
        else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(raw, &pid) == .success, pid == window.pid else { return nil }

        typealias Anchor = (node: AXUIElement, role: String)
        var control: Anchor?
        var modal: Anchor?
        var document: NavigationSample.Identity?
        var node = raw
        for depth in 0..<32 {
            guard !cancelled(), DispatchTime.now().uptimeNanoseconds < limit else { return nil }
            AXUIElementSetMessagingTimeout(node, timeout)
            guard let layer = Layer(node),
                !navigationProtected(role: layer.role, subrole: layer.subrole, sensitive: layer.sensitive)
            else { return nil }
            let role = layer.role
            if role == "AXWebArea" {
                // Refuse nested frames, unrecognized browsers, and Chrome UI.
                guard document == nil, let expectedURL, let frame = rect(node), frame.contains(point) else {
                    return nil
                }
                let url =
                    (get(node, kAXURLAttribute) as URL?)?.absoluteString ?? (get(node, kAXURLAttribute) as String?)
                guard url == expectedURL else { return nil }
                document = NavigationSample.Identity(node)
            }
            if document == nil && depth < 8 && control == nil && NavigationSample.clickable.contains(role) {
                control = (node, role)
            }
            if modal == nil && document == nil {
                if role == "AXSheet" {
                    modal = (node, "AXSheet")
                } else if role == "AXDialog"
                    || ["AXDialog", "AXApplicationDialog", "AXApplicationAlertDialog", "AXSystemDialog"].contains(
                        layer.subrole ?? "")
                {
                    guard let isModal: Bool = get(node, kAXModalAttribute) else { return nil }
                    if isModal { modal = (node, "AXDialog") }
                }
            }
            if role == "AXWindow" {
                guard window.chrome == (document != nil), let bounds = rect(node),
                    bounds.matches(window.bounds, tolerance: 4), !looksPrivate(node)
                else { return nil }
                func evidence(_ item: Anchor, isDialog: Bool) -> NavigationSample.Element? {
                    guard !cancelled(), DispatchTime.now().uptimeNanoseconds < limit, let frame = rect(item.node),
                        frame.contains(point), !frame.cg.intersection(bounds.cg).isEmpty
                    else { return nil }
                    // Window and document titles, values, help, editable
                    // controls and labels of arbitrary child text are off limits.
                    let label: String?
                    if CFEqual(item.node, node) {
                        label = nil
                    } else {
                        let title: String? = get(item.node, kAXTitleAttribute)
                        let hint = title ?? (isDialog ? nil : (get(item.node, kAXDescriptionAttribute) as String?))
                        label = navigationLabel(hint)
                    }
                    return NavigationSample.Element(
                        id: NavigationSample.Identity(item.node), role: item.role, frame: frame, label: label)
                }
                let dialog = modal.flatMap { evidence($0, isDialog: true) }
                if modal != nil && dialog == nil { return nil }
                let target = control.flatMap { evidence($0, isDialog: false) }
                guard !cancelled(), DispatchTime.now().uptimeNanoseconds < limit else { return nil }
                return NavigationSample.Hit(
                    window: NavigationSample.Identity(node), document: document, control: target, modal: dialog)
            }
            guard role != "AXApplication", let parent = layer.parent, !CFEqual(node, parent) else { return nil }
            node = parent
        }
        return nil
    }

    static func navigationProtected(role: String, subrole: String?, sensitive: Bool) -> Bool {
        sensitive || fields.contains(role) || role.contains("Secure") || role.contains("Editable")
            || subrole?.contains("Secure") == true || subrole?.contains("TextField") == true
            || ["AXPasswordField", "AXWebTextArea", "AXSearchField"].contains(role)
    }

    static func navigationLabel(_ text: String?) -> String? {
        guard let clean = Sanitizer.localLabel(text, limit: 60),
            !clean.contains(where: { "/\\?@#&=".contains($0) }),
            clean.range(of: #"\d{4}|\b[a-z]+\.[a-z]{2,5}\b"#, options: [.regularExpression, .caseInsensitive]) == nil
        else { return nil }
        return clean
    }
}
