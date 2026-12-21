#if DEBUG
    import AppKit
    import FoxpinCore
    import FoxpinMac

    /// Integration check against a throwaway copy of this debug executable. The child
    /// publishes its own coordinates over a pipe. Never aim at another application.
    @MainActor enum NativeCheck {
        private static var panel: NSPanel?
        private final class CounterButton: NSButton {
            var count = 0
            override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
            @objc func countClicks() {
                count += 1
                title = "Clics \(count)"
            }
        }
        private struct Locations: Codable {
            let button: Point
            let client: Point
            let field: Point
            let window: Int
        }

        static func showTarget() {
            guard ProcessInfo.processInfo.environment["FOXPIN_NATIVE_CHECK"] == "1",
                let display = NSScreen.screens.first
            else { exit(2) }
            let visible = display.visibleFrame
            let frame = CGRect(x: visible.maxX - 402, y: visible.minY + 30, width: 378, height: 146)
            let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
            let window = NSPanel(
                contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            // The test can start while another app occupies a full-screen Space.
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
            window.level = .floating
            window.hidesOnDeactivate = false
            window.title = "Foxpin"
            window.contentView = view
            window.backgroundColor = .windowBackgroundColor
            let title = NSTextField(labelWithString: "Foxpin · Contrôle local du pointage")
            title.font = .systemFont(ofSize: 16, weight: .medium)
            title.frame = CGRect(x: 20, y: 94, width: 335, height: 26)
            view.addSubview(title)
            let button = CounterButton(title: "Publier", target: nil, action: #selector(CounterButton.countClicks))
            button.target = button
            button.bezelStyle = .rounded
            button.setAccessibilityIdentifier("publish-fixture")
            button.frame = CGRect(x: 16, y: 26, width: 122, height: 38)
            view.addSubview(button)
            let field = NSSecureTextField(frame: CGRect(x: 155, y: 30, width: 198, height: 26))
            field.placeholderString = "Champ protégé"
            view.addSubview(field)
            panel = window
            // A PID-directed event skips WindowServer hit-testing and arrives with a (-1,-1)
            // window-local location. Restore it from the global point only for our tagged test events.
            _ = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { event in
                guard let cg = event.cgEvent, cg.getIntegerValueField(.eventSourceUserData) == 0x4658_504e,
                    event.window === window
                else { return event }
                let local = window.convertPoint(
                    fromScreen: NSPoint(x: cg.location.x, y: display.frame.height - cg.location.y))
                return NSEvent.mouseEvent(
                    with: event.type, location: local, modifierFlags: event.modifierFlags,
                    timestamp: event.timestamp, windowNumber: window.windowNumber, context: nil,
                    eventNumber: event.eventNumber, clickCount: event.clickCount, pressure: 1)
            }
            window.orderFrontRegardless()
            window.displayIfNeeded()
            func point(_ node: NSView) -> Point {
                let frame = window.convertToScreen(node.convert(node.bounds, to: nil))
                return Point(frame.midX, display.frame.height - frame.midY)
            }
            let info = Locations(
                button: point(button), client: Point(button.frame.midX, button.frame.midY), field: point(field),
                window: window.windowNumber)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
                guard let data = try? JSONEncoder().encode(info) else { exit(2) }
                FileHandle.standardOutput.write(data)
                try? FileHandle.standardOutput.close()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 16) { exit(0) }
        }

        static func run() async {
            guard ProcessInfo.processInfo.environment["FOXPIN_NATIVE_CHECK"] == "1",
                let binary = Bundle.main.executableURL
            else { exit(2) }
            let session = CGSessionCopyCurrentDictionary() as? [String: Any]
            guard session?["CGSSessionScreenIsLocked"] as? Bool != true,
                CGDisplayIsActive(CGMainDisplayID()) != 0, CGDisplayIsAsleep(CGMainDisplayID()) == 0
            else {
                print("Écran en veille ou session verrouillée · contrôle natif indisponible")
                exit(77)
            }
            guard Permissions.accessibility else {
                print("Accessibilité indisponible · contrôle natif ignoré")
                exit(77)
            }
            do {
                if !CommandLine.arguments.contains("--web-surface-check") { try await exercise(binary) }
                let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                try await WebSurfaceCheck.run(page: root.appendingPathComponent("Fixtures/Web/dist/dev.html"))
                exit(0)
            } catch {
                print("Contrôle natif interrompu · \((error as? Reason)?.rawValue ?? "indisponible")")
                exit(1)
            }
        }

        private static func exercise(_ binary: URL) async throws {
            let child = Process()
            let pipe = Pipe()
            child.executableURL = binary
            child.arguments = ["--native-target"]
            child.standardOutput = pipe
            try child.run()
            defer { if child.isRunning { child.terminate() } }
            let bytes = await Task.detached { pipe.fileHandleForReading.readDataToEndOfFile() }.value
            let point = try JSONDecoder().decode(Locations.self, from: bytes)
            let provider = ContextProvider(expectedPID: child.processIdentifier)
            let anchor = WindowAnchor(point.button, stamp: DispatchTime.now().uptimeNanoseconds)
            let pinned = ContextProvider(expectedPID: child.processIdentifier, anchor: anchor)
            var policy = Policy()
            policy.images = Permissions.screen ? .crop : .off
            let timeline = Timeline(engine: .none)
            guard let t = timeline.reserve(point: point.button, offset: 31), let original = timeline.marker(for: t)
            else {
                throw Reason.noElement
            }
            let start = DispatchTime.now()
            let hit = await pinned.inspect(original, policy: policy, at: anchor.date) { _ in }
            let latency = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e6
            let role = hit.marker.ax?.role == "AXButton" && hit.marker.ax?.label == "Publier"
            print(
                "AXButton · \(role ? "Publier" : "échec") · \(String(format:"%.1f",latency)) ms · \(hit.marker.warnings.map(\.rawValue))"
            )
            guard role, hit.marker.app?.windowID == UInt32(point.window),
                hit.marker.ax?.rectPt?.contains(point.button) == true
            else { throw Reason.noElement }
            guard timeline.publish(t, hit.marker, images: hit.images, finished: true) else {
                throw Reason.targetChanged
            }
            let second = Marker(number: 2, offsetMs: 420, point: point.field)
            let sensitive = await provider.inspect(second, policy: policy, at: Date()) { _ in }
            guard sensitive.marker.protected, sensitive.marker.ax == nil, sensitive.marker.app == nil,
                sensitive.images == nil
            else { throw Reason.sensitive }
            print("Champ protégé · aucun libellé ni pixel")
            guard let snapshot = await timeline.seal(durationMs: 500) else { throw Reason.timeout }
            let store = ArchiveStore()
            let saved = try store.save(snapshot)
            let reader = try store.reader(saved.session.id)
            guard try reader.marker(1).ax?.label == "Publier" else { throw Reason.noElement }
            if policy.images == .crop {
                let image = try reader.screenshot(1)
                guard hit.images?.window == nil else { throw Reason.assetMissing }
                print("ScreenCaptureKit · recadrage \(image.width)×\(image.height) · aucune fenêtre conservée")
            } else {
                print("Capture non autorisée · contrôle des pixels ignoré")
            }
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            guard Clipboard.write(saved.prompt, to: board), try board.string(forType: .string) == reader.prompt() else {
                throw Reason.unavailable
            }
            print("Recopie à l’identique · presse-papier de test privé")
            try await gestures(in: child, at: point, provider: provider)
            child.terminate()
            for _ in 0..<40 {
                if !child.isRunning { break }
                try await Task.sleep(for: .milliseconds(25))
            }
            var region = original
            region.kind = .region
            region.regionPt = Box(point.button.x, point.button.y, 40, 30)
            let closed = await pinned.inspect(region, policy: policy, at: anchor.date) { _ in }
            guard closed.marker.warnings.contains(.targetChanged), closed.images == nil, closed.marker.ax == nil,
                closed.marker.app == nil
            else { throw Reason.targetChanged }
            print("Fenêtre fermée avant le relâchement · repère conservé, autre fenêtre ignorée")
        }

        private static func gestures(in child: Process, at position: Locations, provider: ContextProvider) async throws
        {
            let listener = PointerListener()
            listener.fixturePID = child.processIdentifier
            var downs = 0
            var ups = 0
            var clicks = 0
            var areas = 0
            let overlay = Overlay()
            var submitted: UInt64?
            var sent: UInt64 = 0
            listener.receive = { input in
                switch input {
                case .begin(let point, _):
                    downs += 1
                    if downs == 1 {
                        DispatchQueue.main.async {
                            overlay.pulse(point)
                            submitted = DispatchTime.now().uptimeNanoseconds - sent
                        }
                    }
                case .end(let box):
                    ups += 1
                    if box != nil { areas += 1 }
                case .click: clicks += 1
                default: break
                }
            }
            guard listener.start(pointing: .option, navigation: true) else { throw Reason.permissionDenied }
            defer {
                listener.stop(cancel: true)
                overlay.clear()
            }
            func send(_ type: CGEventType, _ flags: CGEventFlags, dx: CGFloat = 0, dy: CGFloat = 0) async throws {
                let location = CGPoint(x: position.button.x + dx, y: position.button.y + dy)
                let kind: NSEvent.EventType =
                    type == .leftMouseDown ? .leftMouseDown : type == .leftMouseUp ? .leftMouseUp : .leftMouseDragged
                guard child.isRunning,
                    let nse = NSEvent.mouseEvent(
                        with: kind, location: CGPoint(x: position.client.x + dx, y: position.client.y - dy),
                        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: position.window, context: nil, eventNumber: 1, clickCount: 1, pressure: 1),
                    let e = nse.cgEvent
                else { throw Reason.unavailable }
                e.location = location
                e.flags = flags
                e.setIntegerValueField(.eventSourceUserData, value: 0x4658_504e)
                e.setIntegerValueField(.mouseEventClickState, value: 1)
                e.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(position.window))
                e.setIntegerValueField(
                    .mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(position.window))
                // Target this child only. Never post at the system, HID or session level.
                if sent == 0 { sent = DispatchTime.now().uptimeNanoseconds }
                e.postToPid(child.processIdentifier)
                try await Task.sleep(for: .milliseconds(45))
            }
            func label() async -> String? {
                var options = Policy()
                options.images = .off
                let hit = Marker(number: 1, offsetMs: 0, point: position.button)
                return await provider.inspect(hit, policy: options, at: Date()) { _ in }.marker.ax?.label
            }
            try await send(.leftMouseDown, .maskAlternate)
            try await send(.leftMouseUp, [])
            listener.holdingRecord = true
            try await send(.leftMouseDown, [.maskControl, .maskAlternate])
            try await send(.leftMouseDragged, [], dx: -36)
            try await send(.leftMouseUp, [], dx: -36)
            listener.holdingRecord = false
            let untriggered = await label() == "Publier"
            print("Interception · \(downs) débuts, \(ups) fins, \(areas) zone · inactif \(untriggered)")
            guard downs == 2, ups == 2, areas == 1, clicks == 0, untriggered else { throw Reason.targetChanged }
            try await send(.leftMouseDown, [])
            try await send(.leftMouseUp, [])
            let resultingLabel = await label()
            let triggered = resultingLabel == "Clics 1"

            print("Clic ordinaire · \(clicks) transmis · une activation \(triggered)")
            guard clicks == 1, downs == 2, triggered else { throw Reason.invalidResponse }
            if let submitted {
                print("Pointage à la commande d’affichage · \(String(format:"%.2f",Double(submitted)/1e6)) ms")
            } else {
                throw Reason.timeout
            }
            try await send(.leftMouseDown, .maskAlternate)
            try await send(.leftMouseDragged, [], dx: 12)
            guard listener.cancelGesture() else { throw Reason.invalidResponse }
            try await send(.leftMouseUp, [])
            try await send(.leftMouseDown, .maskAlternate)
            listener.stop()
            try await send(.leftMouseUp, [])
            let once = await label() == "Clics 1"
            guard once, downs == 4, ups == 3, areas == 1 else { throw Reason.targetChanged }
            print("Annulation et arrêt en plein geste · aucun clic supplémentaire")
            listener.stop()
            // Drive the production coordinator, including its real enrichments, Stop,
            // archive reader, history and delivery. Keep all effects inside this fixture.
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            guard Clipboard.write("Repère de contrôle", to: board) else { throw Reason.unavailable }
            let initial = board.changeCount
            let root = Product.home.appendingPathComponent("Prises de contrôle")
            var setup = Preferences()
            setup.imageMode = Permissions.screen ? .crop : .off
            let studio = Studio(settings: setup, root: root, clipboard: board)
            studio.pointer.fixturePID = child.processIdentifier
            studio.pointer.receive = { [weak studio] event in studio?.receive(event) }
            defer { studio.close() }
            studio.start(.silent)
            guard studio.phase.live, studio.hud.pointing else { throw Reason.permissionDenied }
            try await send(.leftMouseDown, .maskAlternate)
            try await send(.leftMouseUp, [])
            studio.key(.escape, true)
            guard studio.phase == .idle, board.changeCount == initial, try studio.archive.recent().isEmpty
            else { throw Reason.invalidResponse }
            studio.start(.silent)
            studio.stop()
            await studio.processing?.value
            guard studio.phase == .idle, board.changeCount == initial else { throw Reason.invalidResponse }
            print("Prises annulée et vide · génération du presse-papier inchangée")
            studio.start(.silent)
            guard studio.phase.live, studio.hud.pointing else { throw Reason.permissionDenied }
            for _ in 0..<2 {
                try await send(.leftMouseDown, .maskAlternate)
                try await send(.leftMouseUp, [])
            }
            studio.key(.undo, true)
            try await send(.leftMouseDown, .maskAlternate)
            try await send(.leftMouseDragged, [], dx: -42, dy: -22)
            // Closing the stream here must finalize the rectangle and consume the up.
            studio.stop()
            studio.stop()
            try await send(.leftMouseUp, [], dx: -42, dy: -22)
            await studio.processing?.value
            guard studio.phase == .copied, board.changeCount == initial + 1,
                let saved = try studio.archive.recent().first, saved.markers.map(\.number) == [1, 3],
                saved.markers.first?.ax?.label == "Clics 1", saved.markers.last?.kind == .region,
                saved.markers.last?.regionPt?.width == 42, saved.markers.last?.regionPt?.height == 22,
                await label() == "Clics 1"
            else { throw Reason.invalidResponse }
            let reader = try studio.archive.reader(saved.id)
            let prompt = try reader.prompt()
            guard board.string(forType: .string) == prompt, prompt.contains("[#1]"),
                prompt.contains("[#3]"), !prompt.contains("[#2]")
            else { throw Reason.invalidResponse }
            if setup.imageMode == .crop { _ = try reader.screenshot(3) }
            studio.recopy(saved.id)
            guard board.changeCount == initial + 2, board.string(forType: .string) == prompt else {
                throw Reason.invalidResponse
            }
            print("Prise sans micro · #1 AX, #2 annulé, #3 zone · double Stop, copie unique et recopie exacte")
        }
    }
#endif
