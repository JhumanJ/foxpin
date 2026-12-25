#if DEBUG
    import AppKit
    import FoxpinCore
    import FoxpinMac
    import SwiftUI

    extension ViewCheck {
        /// Send mouse events only to our non-key fixture panel. No event tap, microphone or system clipboard.
        static func checkPill(folder: URL) async throws {
            let root = Product.home.appendingPathComponent("pill-\(UUID().key)")
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let studio = Studio(settings: Preferences(), root: root, clipboard: board)
            studio.pointer.fixturePID = getpid()
            let hud = studio.hud
            let controller = PillController()
            defer {
                controller.hide(studio)
                studio.phase = .idle
                studio.close()
                try? FileManager.default.removeItem(at: root)
            }
            guard let primary = NSScreen.screens.first else { throw ArchiveError.unavailable }
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? primary
            let bounds = screen.frame
            let layout = PillPlacement(screenFrame: bounds, visibleFrame: screen.visibleFrame)
            let initial = layout.frame(size: PillPlacement.compact, position: nil)
            func excludes(_ frame: CGRect) -> Bool {
                studio.pointer.excludes(CGPoint(x: frame.midX, y: primary.frame.height - frame.midY))
            }

            studio.phase = .preparing
            hud.reset(voice: true)
            controller.show(studio)
            studio.phase = .recording
            hud.pointing = true
            hud.state = .live
            hud.count = 4
            hud.elapsed = 14
            hud.caption = studio.readyHint
            hud.lastMarker = "#4 · Publier · Vue"
            hud.levels = [0.1, 0.2, 0.65, 0.8, 0.3, 0.4, 0.2, 0.6, 0.8, 0.5, 0.1, 0.2]
            guard let window = controller.panel, let host = window.contentView,
                window.frame == initial, !window.canBecomeKey, !window.canBecomeMain,
                excludes(initial), studio.pointer.excludedFrames.count == 1
            else { throw ArchiveError.invalid }
            func renderBar(_ name: String) async throws {
                try await render(host, to: folder.appendingPathComponent(name + ".png"))
                guard host.bounds.size == hud.size else { throw ArchiveError.invalid }
            }
            func gesture(from start: CGPoint, by delta: CGPoint = .zero) throws {
                let origin = window.frame.origin
                func send(_ type: NSEvent.EventType, _ translation: CGPoint) throws {
                    let point = CGPoint(x: origin.x + start.x + translation.x, y: origin.y + start.y + translation.y)
                    guard
                        let event = NSEvent.mouseEvent(
                            with: type, location: window.convertPoint(fromScreen: point), modifierFlags: [],
                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                            context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
                    else { throw ArchiveError.invalid }
                    window.sendEvent(event)
                }
                try send(.leftMouseDown, .zero)
                if delta != .zero { try send(.leftMouseDragged, delta) }
                try send(.leftMouseUp, delta)
            }

            try await renderBar("pill")
            let count = CGPoint(x: 140, y: 19)
            try gesture(from: count)
            guard hud.expanded, let accessory = controller.accessory, let details = accessory.contentView,
                window.frame == initial, excludes(accessory.frame), studio.pointer.excludedFrames.count == 2
            else {
                print("Bandeau · compteur inaccessible", window.frame, host.hitTest(count) as Any)
                throw ArchiveError.invalid
            }
            try await render(details, to: folder.appendingPathComponent("pill-detail.png"))
            try gesture(from: count)
            guard !hud.expanded, !excludes(accessory.frame) else { throw ArchiveError.invalid }
            hud.chromePrompt = .offer
            guard window.frame == initial, !accessory.frame.intersects(initial), excludes(accessory.frame) else {
                throw ArchiveError.invalid
            }
            hud.chromePrompt = nil
            let grip = CGPoint(x: 22, y: 19)
            let delta = CGPoint(x: -64, y: 100)
            try gesture(from: grip, by: delta)
            let moved = window.frame
            guard moved == initial.offsetBy(dx: delta.x, dy: delta.y), !excludes(initial), excludes(moved),
                !hud.expanded, hud.count == 4, studio.phase.live
            else {
                print("Bandeau · déplacement incorrect", initial, moved)
                throw ArchiveError.invalid
            }
            studio.flush()
            guard try Preferences.load(root: root) == studio.preferences else { throw ArchiveError.invalid }
            controller.hide(studio)
            guard studio.pointer.excludedFrames.isEmpty else { throw ArchiveError.invalid }
            controller.show(studio)
            guard window.frame == moved else { throw ArchiveError.invalid }
            // Pull past the physical bottom in the middle of the Dock. Check after AppKit has
            // processed the drop too, in case the panel gets pushed back into the visible frame.
            let overDock = CGPoint(x: initial.minX, y: bounds.minY)
            try gesture(from: grip, by: CGPoint(x: overDock.x - moved.minX, y: overDock.y - moved.minY - grip.y))
            try await Task.sleep(for: .milliseconds(80))
            guard hud.mode == .compact, window.frame.origin == overDock, excludes(window.frame),
                window.level.rawValue > Int(CGWindowLevelForKey(.dockWindow))
            else {
                print("Bandeau · position sur le Dock incorrecte", overDock, window.frame)
                throw ArchiveError.invalid
            }
            let bottom = CGPoint(x: bounds.minX, y: bounds.minY)
            try gesture(from: grip, by: CGPoint(x: bottom.x - overDock.x, y: 0))
            guard hud.mode == .compact, window.frame.origin == bottom, excludes(window.frame) else {
                throw ArchiveError.invalid
            }
            controller.hide(studio)
            controller.show(studio)
            guard window.frame.origin == bottom else { throw ArchiveError.invalid }
            try gesture(from: grip, by: CGPoint(x: -grip.x, y: 50))
            guard hud.mode == .mini, window.frame.size == PillPlacement.mini, window.frame.minX == bounds.minX,
                excludes(window.frame), !excludes(moved), studio.preferences.pillMode == .compact
            else { throw ArchiveError.invalid }
            try await renderBar("pill-mini")
            let mini = window.frame
            let handle = CGPoint(x: 20, y: 46)
            try gesture(from: handle, by: CGPoint(x: 128, y: bottom.y - mini.minY))
            guard hud.mode == .mini, window.frame.minX == bounds.minX + 128, window.frame.minY == bounds.minY,
                !excludes(mini), excludes(window.frame)
            else { throw ArchiveError.invalid }
            try gesture(from: handle, by: CGPoint(x: bounds.maxX - window.frame.maxX, y: 0))
            guard hud.mode == .mini, window.frame.maxX == bounds.maxX else {
                throw ArchiveError.invalid
            }
            try gesture(from: handle)
            guard hud.mode == .compact, window.frame.maxX == bounds.maxX else { throw ArchiveError.invalid }
            controller.toggleVisibility()
            guard hud.mode == .hidden, studio.pointer.excludedFrames.isEmpty else { throw ArchiveError.invalid }
            controller.toggleVisibility()
            guard hud.mode == .compact, excludes(window.frame) else { throw ArchiveError.invalid }
            controller.recenter()
            guard window.frame == initial, excludes(initial) else { throw ArchiveError.invalid }

            hud.voice = false
            try await renderBar("pill-silent")
            hud.voice = true
            studio.pointingSuspended(trusted: false)
            guard window.frame == initial, excludes(accessory.frame) else { throw ArchiveError.invalid }
            try await render(details, to: folder.appendingPathComponent("warning.png"))
            hud.state = .working
            hud.title = "Transcription en cours"
            hud.caption = "4 repères · vous pouvez continuer à travailler"
            try await renderBar("processing")
            controller.hide(studio)

            for mode in [PillMode.mini, .hidden] {
                studio.preferences.pillMode = mode
                hud.reset(voice: true, mode: studio.preferences.pillMode)
                controller.show(studio)
                hud.pointing = true
                hud.state = .live
                if mode == .mini {
                    guard window.frame.maxX == bounds.maxX, window.frame.size == PillPlacement.mini else {
                        throw ArchiveError.invalid
                    }
                } else {
                    hud.chromePrompt = .offer
                    guard studio.pointer.excludedFrames.isEmpty else { throw ArchiveError.invalid }
                    hud.state = .failure
                    guard excludes(window.frame) else { throw ArchiveError.invalid }
                }
                controller.hide(studio)
            }
            if Permissions.accessibility {
                let timeline = Timeline(engine: .none)
                guard timeline.reserve(point: Point(100, 100), offset: 0) != nil else { throw ArchiveError.invalid }
                studio.timeline = timeline
                studio.mode = .silent
                studio.started = studio.now
                hud.reset(voice: false)
                hud.count = 1
                hud.lastMarker = "#1 · Publier"
                hud.pointing = true
                hud.state = .live
                controller.show(studio)
                func press(_ label: String) async throws {
                    try await Task.sleep(for: .milliseconds(130))
                    let controls = buttons(host)
                    guard controls[label]?.accessibilityPerformPress?() == true else {
                        print("Commande du bandeau inaccessible", label, controls.keys)
                        throw ArchiveError.invalid
                    }
                    try await Task.sleep(for: .milliseconds(100))
                }
                try await press("Annuler le dernier repère")
                guard hud.count == 0, hud.lastMarker == nil, timeline.session.markers.isEmpty else {
                    throw ArchiveError.invalid
                }
                try gesture(from: grip, by: CGPoint(x: bounds.minX - window.frame.minX - grip.x, y: 0))
                guard hud.mode == .mini else { throw ArchiveError.invalid }
                let initialChange = board.changeCount
                try await press("Terminer et copier")
                await studio.processing?.value
                guard studio.phase == .idle, board.changeCount == initialChange else { throw ArchiveError.invalid }
                print("Bandeau · annulation en compact et arrêt en mini vérifiés")
            }
            print("Bandeau · position, clic, glissement, détails, mini, masquage, réouverture et exclusions vérifiés")
        }
    }
#endif
