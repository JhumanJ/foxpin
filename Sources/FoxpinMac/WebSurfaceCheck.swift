#if DEBUG
    import AppKit
    import FoxpinCore
    import WebKit

    /// An optional native integration fixture for a Mac with AX. Unlike the DOM-only tests,
    /// obtain the viewport through the actual accessibility API, with an arbitrary native inset.
    @MainActor package enum WebSurfaceCheck {
        package static func run(page: URL) async throws {
            guard Permissions.accessibility, let display = NSScreen.screens.first else { throw Reason.permissionDenied }
            let base = display.visibleFrame
            let box = CGRect(
                x: max(base.minX + 30, base.maxX - 750), y: base.minY + 24, width: min(720, base.width - 60),
                height: min(505, base.height - 48))
            let panel = NSPanel(
                contentRect: box, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
            panel.level = .floating
            panel.title = "Foxpin"
            let view = NSView(frame: CGRect(origin: .zero, size: box.size))
            let caption = NSTextField(labelWithString: "Foxpin · Vérification WebKit sur une page synthétique")
            caption.frame = CGRect(x: 18, y: box.height - 46, width: box.width - 36, height: 19)
            view.addSubview(caption)
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let web = WKWebView(
                frame: CGRect(x: 0, y: 0, width: box.width, height: box.height - 71), configuration: config)
            view.addSubview(web)
            panel.contentView = view
            defer { panel.orderOut(nil) }
            let html = try String(contentsOf: page, encoding: .utf8)
            let url = "http://localhost:3000/forms/1824/edit"
            web.loadHTMLString(html, baseURL: URL(string: url))
            for _ in 0..<120 {
                if !web.isLoading, (try? await web.evaluateJavaScript("window.finished === true")) as? Bool == true {
                    break
                }
                try await Task.sleep(for: .milliseconds(25))
            }
            let script = try String(
                contentsOf: Resources.directory.appendingPathComponent("Inspect.js"), encoding: .utf8)
            panel.orderFrontRegardless()
            panel.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            for zoom in [1.0, 0.8, 1.25, 1.5] {
                web.pageZoom = zoom
                try await Task.sleep(for: .milliseconds(75))
                try await check(web, display: display, panel: panel, box: box, url: url, script: script, zoom: zoom)
            }
        }

        private static func check(
            _ web: WKWebView, display: NSScreen, panel: NSPanel, box: CGRect,
            url: String, script: String, zoom: Double
        ) async throws {
            // WebKit can automatically focus and reveal the password fixture when shown.
            // Set up a known scroll position before the observation starts.
            _ = try await web.evaluateJavaScript(
                "document.querySelector('[data-testid=publish]').scrollIntoView({block:'center'})")
            try await Task.sleep(for: .milliseconds(100))
            let global = Box(box).appKit(primaryHeight: display.frame.height)
            let window = WindowTarget(
                pid: getpid(), id: UInt32(panel.windowNumber), bounds: Box(global),
                app: Application("Foxpin", Product.bundleID), scale: display.backingScaleFactor)
            // The known point is obtained only by the test. The production extractor and
            // validator receive neither the true CSS rectangle nor the expected component.
            let locate = """
                (()=>{ const r=document.querySelector('[data-testid="publish"] path').getBoundingClientRect();
                  return [r.left+r.width/2,r.top+r.height/2,innerWidth,innerHeight] })()
                """
            guard let css = try await web.evaluateJavaScript(locate) as? [Double], css.count == 4 else {
                throw Reason.noElement
            }
            let actual = Box(
                Box(panel.convertToScreen(web.convert(web.bounds, to: nil))).appKit(primaryHeight: display.frame.height)
            )
            let point = Point(actual.x + css[0] * actual.width / css[2], actual.y + css[1] * actual.height / css[3])
            let first = await Task.detached { Accessibility.read(point, from: window, region: false) }.value
            if !first.webArea { try await Task.sleep(for: .milliseconds(180)) }
            let hit =
                first.webArea
                ? first : await Task.detached { Accessibility.read(point, from: window, region: false) }.value
            print(
                "WebKit · \(Int(zoom*100)) % · \(hit.target?.role ?? "aucun") · surface \(hit.webArea) · \(hit.reason?.rawValue ?? "OK")"
            )
            guard let surface = hit.viewport, surface.matches(actual, tolerance: 2) else { throw Reason.noWebArea }
            var policy = Policy()
            policy.chrome = true
            let request = try WebRequest(
                url: url, policy: policy, surface: surface, point: point, region: nil, since: Date())
            guard let response = try await web.evaluateJavaScript(request.program(source: script)) as? String else {
                throw Reason.invalidResponse
            }
            let hitResult: WebResult
            do {
                hitResult = try WebResult.decode(
                    Data(response.utf8), request: request, surface: surface, point: point,
                    ax: hit.target, region: nil, displayScale: window.scale)
            } catch Reason.uncertainGeometry where zoom != 1 && hit.target?.label == "Publier" {
                print("Géométrie incertaine · AX Publier conservé")
                return
            }
            let dom = hitResult.web.dom
            guard dom?.label == "Publier", dom?.leaf == "path", dom?.unique == true,
                hitResult.web.usage?.display == "components/PublishActions.vue:9:5",
                hitResult.web.components?.last?.name == "BaseButton",
                (try await web.evaluateJavaScript("document.getElementById('count').textContent") as? String) == "0"
            else { throw Reason.targetChanged }
            print(
                "Point global → AXWebArea → path → bouton Publier → PublishActions.vue:9:5 → BaseButton · 0 activation")
        }
    }
#endif
