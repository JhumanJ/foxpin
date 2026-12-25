#if DEBUG
    import AppKit
    import FoxpinCore
    import FoxpinMac
    import SwiftUI

    /// Hit-test only synthetic panels of this debug process. No event injection or archive writes.
    @MainActor enum SelfAnnotationCheck {
        private final class DemoPanel: NSPanel {
            override var canBecomeKey: Bool { false }
            override var canBecomeMain: Bool { false }
        }

        /// A tracking menu consumes events. Never open one over another app or activate this process.
        @MainActor private final class MenuProbe {
            let menu = NSMenu(title: "Foxpin")
            let item = NSMenuItem(title: "Publier", action: nil, keyEquivalent: "")
            let frame: CGRect
            let point: Point
            private var task: Task<Void, Never>?
            private var result: Marker?
            private var foreground: Bool {
                NSApp.isActive && NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
            }

            init(below panel: NSPanel, primaryHeight: CGFloat) {
                frame = CGRect(x: panel.frame.midX - 80, y: panel.frame.minY - 32, width: 160, height: 24)
                point = Point(frame.midX, primaryHeight - frame.midY)
                menu.autoenablesItems = false
                menu.minimumWidth = frame.width
                menu.addItem(item)
            }

            private func inspect() async -> Marker {
                var policy = Policy()
                policy.images = .off
                let marker = Marker(number: 1, offsetMs: 0, point: point)
                return await ContextProvider(expectedPID: getpid()).inspect(marker, policy: policy, at: Date()) { _ in }
                    .marker
            }

            private func track() {
                let hit = Timer(timeInterval: 0.07, repeats: false) { [self] _ in
                    MainActor.assumeIsolated {
                        task = Task {
                            let marker = await inspect()
                            guard !Task.isCancelled else { return }
                            result = marker
                            menu.cancelTrackingWithoutAnimation()
                        }
                    }
                }
                let timeout = Timer(timeInterval: 0.65, repeats: false) { [self] _ in
                    MainActor.assumeIsolated { menu.cancelTrackingWithoutAnimation() }
                }
                for timer in [hit, timeout] {
                    RunLoop.main.add(timer, forMode: .common)
                    RunLoop.main.add(timer, forMode: .eventTracking)
                }
                defer {
                    hit.invalidate()
                    timeout.invalidate()
                    task?.cancel()
                }
                let x = NSApp.userInterfaceLayoutDirection == .rightToLeft ? frame.maxX : frame.minX
                _ = menu.popUp(positioning: item, at: NSPoint(x: x, y: frame.maxY), in: nil)
            }

            func run() async throws {
                if foreground {
                    // Enter menu tracking from the run loop, outside the main dispatch queue,
                    // so the asynchronous hit test can return to the main actor during tracking.
                    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                        let start = Timer(timeInterval: 0.01, repeats: false) { [self] _ in
                            MainActor.assumeIsolated {
                                if foreground { track() }
                                done.resume()
                            }
                        }
                        RunLoop.main.add(start, forMode: .default)
                    }
                    print("Menu Foxpin · suivi AppKit")
                } else {
                    // Render the inert item's accessibility contract without a modal menu loop.
                    let host = DemoPanel(
                        contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
                        defer: false)
                    host.isReleasedWhenClosed = false
                    host.ignoresMouseEvents = true
                    host.hidesOnDeactivate = false
                    host.level = .floating
                    host.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
                    defer { host.close() }
                    let row = NSView(frame: CGRect(origin: .zero, size: frame.size))
                    row.setAccessibilityElement(true)
                    row.setAccessibilityRole(.menuItem)
                    row.setAccessibilityLabel(item.title)
                    let title = NSTextField(labelWithString: item.title)
                    title.setAccessibilityElement(false)
                    title.frame = row.bounds.insetBy(dx: 10, dy: 3)
                    row.addSubview(title)
                    host.contentView?.addSubview(row)
                    host.orderFrontRegardless()
                    host.displayIfNeeded()
                    try await Task.sleep(for: .milliseconds(100))
                    result = await inspect()
                    guard !host.isKeyWindow, !host.isMainWindow, result?.app?.windowID == UInt32(host.windowNumber)
                    else { throw Reason.targetChanged }
                    print("Menu Foxpin · élément simulé sans prise de focus")
                }
                guard let result else { throw Reason.timeout }
                print("Publier ·", result.ax?.role ?? "—", "·", result.warnings.map(\.rawValue))
                guard result.app?.pid == getpid(), result.ax?.role == "AXMenuItem", result.ax?.label == item.title,
                    result.ax?.rectPt?.contains(point, slack: 2) == true
                else { throw Reason.noElement }
            }
        }

        static func run() async throws {
            guard ProcessInfo.processInfo.environment["FOXPIN_HOME"]?.isEmpty == false else {
                throw Reason.unavailable
            }
            let session = CGSessionCopyCurrentDictionary() as? [String: Any]
            guard session?["CGSSessionScreenIsLocked"] as? Bool != true,
                CGDisplayIsActive(CGMainDisplayID()) != 0, CGDisplayIsAsleep(CGMainDisplayID()) == 0,
                let display = NSScreen.screens.first, display.visibleFrame.width >= 480,
                display.visibleFrame.height >= PermissionGuideModel.size.height + 40
            else {
                print("Auto-annotation · session verrouillée, en veille ou sans écran adapté")
                throw Reason.unavailable
            }
            if !Permissions.accessibility { print("AX système indisponible · contrôle local uniquement") }
            let capture = Permissions.screen
            if !capture { print("Capture non autorisée · vérification des PNG ignorée") }
            let visible = display.visibleFrame
            let checkMenu = ProcessInfo.processInfo.environment["FOXPIN_TEST_MENU"] == "1"
            let frame = CGRect(x: visible.maxX - 466, y: visible.minY + (checkMenu ? 80 : 20), width: 452, height: 100)
            let panel = DemoPanel(
                contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
            panel.animationBehavior = .none
            panel.title = "Foxpin"
            let content = NSView(frame: CGRect(origin: .zero, size: frame.size))
            let publish = NSButton(title: "Publier", target: nil, action: nil)
            publish.bezelStyle = .rounded
            publish.frame = CGRect(x: 24, y: 30, width: 184, height: 40)
            content.addSubview(publish)
            let preview = NSHostingView(
                rootView: Button(action: {}) { Text(verbatim: "Aperçu") }.buttonStyle(.borderedProminent))
            preview.sizingOptions = []
            preview.frame = CGRect(x: 244, y: 30, width: 184, height: 40)
            content.addSubview(preview)
            panel.contentView = content
            defer { panel.close() }

            func show(_ window: NSPanel) async throws {
                window.orderFrontRegardless()
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                try await Task.sleep(for: .milliseconds(100))
                guard window.isVisible, !window.isKeyWindow, !window.isMainWindow else { throw Reason.unavailable }
            }
            func box(_ rect: CGRect) -> Box {
                Box(rect.minX, display.frame.height - rect.maxY, rect.width, rect.height)
            }
            func bounds(_ view: NSView) -> Box {
                box(panel.convertToScreen(view.convert(view.bounds, to: nil)))
            }
            func inspect(_ point: Point, region: Box? = nil, full: Bool = false) async -> Observation {
                var marker = Marker(number: 1, offsetMs: 0, point: point)
                if let region {
                    marker.kind = .region
                    marker.regionPt = region
                }
                var policy = Policy()
                policy.images = capture ? (full ? .window : .crop) : .off
                return await ContextProvider(expectedPID: getpid()).inspect(marker, policy: policy, at: Date()) { _ in }
            }
            func verify(_ window: NSWindow, _ area: Box, button label: String? = nil, full: Bool = false) async throws {
                let region = label == nil ? area : nil
                let result = await inspect(area.center, region: region, full: full)
                let marker = result.marker
                let name = label ?? "Zone"
                print(name, "·", marker.ax?.role ?? "—", "·", marker.warnings.map(\.rawValue))
                guard marker.app?.pid == getpid(), Composer.card(marker).contains(" · Foxpin · "),
                    marker.app?.windowID == UInt32(window.windowNumber),
                    marker.screenPointPt == area.center, marker.regionPt == region, !marker.protected
                else { throw Reason.targetChanged }
                if let label {
                    guard marker.ax?.role == "AXButton", marker.ax?.label == label,
                        marker.ax?.rectPt?.contains(area.center, slack: 2) == true
                    else { throw Reason.noElement }
                } else {
                    guard marker.kind == .region, result.highlight == area else { throw Reason.uncertainGeometry }
                }
                if capture {
                    guard let images = result.images, (images.window != nil) == full,
                        images.crop.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
                        let bitmap = NSBitmapImageRep(data: images.crop), bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0,
                        let crop = marker.assets.cropRectPt, crop.contains(area.center),
                        region == nil || crop.matches(area, tolerance: 1)
                    else { throw Reason.assetMissing }
                    print("PNG en mémoire ·", bitmap.pixelsWide, "×", bitmap.pixelsHigh)
                    if let original = images.window {
                        guard let raw = NSBitmapImageRep(data: original),
                            let marked = WindowAnnotation.render(original, for: marker), marked != original,
                            let annotated = NSBitmapImageRep(data: marked),
                            annotated.pixelsWide == raw.pixelsWide, annotated.pixelsHigh == raw.pixelsHigh
                        else { throw Reason.assetMissing }
                        print("Fenêtre annotée en mémoire ·", raw.pixelsWide, "×", raw.pixelsHigh)
                    }
                }
            }

            try await show(panel)
            let target = bounds(publish)
            try await verify(panel, target, button: "Publier", full: true)
            try await verify(panel, bounds(preview), button: "Aperçu")
            try await verify(panel, box(panel.frame.insetBy(dx: 16, dy: 16)), full: true)
            if checkMenu { try await MenuProbe(below: panel, primaryHeight: display.frame.height).run() }

            let cover = panel.frame.insetBy(dx: 0, dy: 7)
            let overlay = FloatingPanel(frame: cover, interactive: false)
            defer { overlay.close() }
            overlay.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.15)
            try await show(overlay)
            let hud = HUDState()
            hud.state = .live
            hud.voice = false
            hud.pointing = true
            let size = PillPlacement.compact
            let center = target.center
            let pillFrame = CGRect(
                x: center.x - size.width / 2, y: display.frame.height - center.y - size.height / 2,
                width: size.width, height: size.height)
            let pill = FloatingPanel(frame: pillFrame, interactive: true)
            defer { pill.close() }
            pill.contentView = NSHostingView(rootView: Pill(hud: hud, stop: {}, undo: {}, action: { _ in }))
            try await show(pill)
            let blocked = await inspect(target.center)
            guard blocked.marker.warnings.contains(.noWindow), blocked.marker.app == nil,
                blocked.marker.ax == nil, blocked.images == nil
            else { throw Reason.targetChanged }
            try await verify(panel, bounds(preview), button: "Aperçu")
            pill.orderOut(nil)
            try await Task.sleep(for: .milliseconds(100))
            try await verify(panel, target, button: "Publier")
            overlay.orderOut(nil)
            try await Task.sleep(for: .milliseconds(100))
            print("Pastille interactive bloquante · cible préservée sous le calque de pointage")

            let secure = NSSecureTextField(frame: CGRect(x: 40, y: 34, width: 372, height: 32))
            let other = NSView(frame: content.frame)
            other.addSubview(secure)
            panel.contentView = other
            try await show(panel)
            let field = bounds(secure)
            for region in [nil, Optional(field)] {
                let hidden = await inspect(field.center, region: region)
                guard hidden.marker.warnings.contains(.sensitive), hidden.marker.app == nil,
                    hidden.marker.ax == nil, hidden.marker.assets == Assets(), hidden.images == nil
                else { throw Reason.sensitive }
            }
            panel.orderOut(nil)
            try await Task.sleep(for: .milliseconds(100))
            print("Champ protégé · aucun contenu ni pixel, en point et en zone")

            let model = PermissionGuideModel(.accessibility, bundle: Bundle.main.bundleURL) { _ in }
            let guide = PermissionPanel(model: model)
            defer { guide.close() }
            guide.setFrameOrigin(CGPoint(x: visible.maxX - guide.frame.width - 14, y: visible.minY + 20))
            try await show(guide)
            // Footer button: 14 pt bottom padding, 21 pt high.
            let later = CGRect(x: guide.frame.midX - 20, y: guide.frame.minY + 14, width: 40, height: 21)
            try await verify(guide, box(later), button: localizedText("Plus tard"))
            try await verify(guide, box(guide.frame.insetBy(dx: 30, dy: 62)))
            guide.orderOut(nil)
            print("Auto-annotation · boutons AppKit et SwiftUI, guide et deux zones vérifiés")
            if ProcessInfo.processInfo.environment["FOXPIN_TEST_WORKSPACE"] == "1" {
                let preferences = Preferences()
                let model = Studio(settings: preferences)
                model.fixedPreviewPermissions = true
                model.access = false
                model.screenAccess = false
                model.micAccess = .notDetermined
                let screen = WorkspaceWindow.make(studio: model)
                defer { screen.close() }
                screen.level = .floating
                screen.animationBehavior = .none
                screen.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
                screen.isMovable = false
                screen.center()
                screen.orderFrontRegardless()
                guard let host = screen.contentView else { throw Reason.noWindow }
                for (page, label) in [
                    (Screen.setup, localizedText("Continuer sans installer")),
                    (.chrome, localizedText("Connecter DevTools")),
                    (.history, localizedText("Réglages")),
                    (.setup, localizedText("Continuer sans le pointage")),
                ] {
                    model.preferences.chrome = true
                    if page == .history { model.useCurrentCopy = true }
                    model.screen = page
                    try await Task.sleep(for: .milliseconds(210))
                    host.layoutSubtreeIfNeeded()
                    let controls = ViewCheck.buttons(host)
                    guard let button = controls[label], let frame = button.accessibilityFrame?(), !frame.isEmpty else {
                        print(
                            "Bouton manquant dans la fenêtre de test", page.rawValue, label,
                            controls.keys.sorted().prefix(12))
                        throw Reason.noElement
                    }
                    try await verify(screen, box(frame), button: label)
                }
                print("Fenêtre Foxpin · installation, Chrome, historique et guide vérifiés")
            }
        }
    }
#endif
