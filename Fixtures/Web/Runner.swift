import AppKit
import SwiftUI
import WebKit

@main @MainActor
struct Runner {
    static func main() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let js = try String(contentsOf: dir.appendingPathComponent("Resources/Inspect.js"), encoding: .utf8)
        let check = try String(contentsOf: dir.appendingPathComponent("Fixtures/Web/Check.js"), encoding: .utf8)
        let reactCheck = try String(
            contentsOf: dir.appendingPathComponent("Fixtures/Web/CheckReact.js"), encoding: .utf8)
        let isolated = try String(
            contentsOf: dir.appendingPathComponent("Fixtures/Web/CheckIsolated.js"), encoding: .utf8)
        for build in ["dev", "production", "react18-dev", "react18-production", "react19-dev", "react19-production"] {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1150, height: 960), configuration: config)
            let html = try String(
                contentsOf: dir.appendingPathComponent("Fixtures/Web/dist/\(build).html"), encoding: .utf8)
            web.loadHTMLString(html, baseURL: URL(string: "http://localhost:3000/forms/1824/edit?token=secret-test")!)
            for _ in 0..<200 {
                if !web.isLoading,
                    (try? await web.evaluateJavaScript("document.readyState === 'complete' && document.body !== null"))
                        as? Bool == true
                {
                    break
                }
                try await Task.sleep(for: .milliseconds(25))
            }
            if build == "dev" {
                try await examples(web, output: dir.appendingPathComponent("build"))
                try await checkFunds(dir: dir, source: js)
            }
            let major = build.hasPrefix("react18-") ? 18 : build.hasPrefix("react19-") ? 19 : 0
            if major == 0 {
                try await checkVueWorlds(dir: dir, build: build, html: html, source: js)
            }
            let test = major == 0 ? check : reactCheck
            let program = "return await (\n\(test)\n)(\n\(js)\n,\(build.hasSuffix("dev")),\(major));"
            let result = try await web.callAsyncJavaScript(program, arguments: [:], in: nil, contentWorld: .page)
            guard let text = result as? String, let data = text.data(using: .utf8),
                let report = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                let names = report["tests"] as? [String]
            else {
                print("Résultat absent")
                exit(1)
            }
            print("\(build) · \(names.count) · \(names.joined(separator:", "))")
            if let error = report["error"] {
                print(error)
                print(report["stack"] ?? "")
                exit(1)
            }
            if major != 0 {
                let script = "return (\n\(isolated)\n)(\n\(js)\n);"
                let value = try await web.callAsyncJavaScript(
                    script, arguments: [:], in: nil, contentWorld: .defaultClient)
                guard let text = value as? String,
                    let checks = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                    let isolatedNames = checks["tests"] as? [String], checks["error"] == nil
                else {
                    print("Échec du test isolé", value ?? "")
                    exit(1)
                }
                print("\(build) isolé · \(isolatedNames.count) · \(isolatedNames.joined(separator:", "))")
            }
            for (key, suffix) in [("result", ""), ("nested", "-nested")] {
                let output = dir.appendingPathComponent("build/observed-\(build)\(suffix).json")
                try JSONSerialization.data(
                    withJSONObject: report[key]!, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                )
                .write(to: output, options: .atomic)
            }
        }
    }

    private static func checkFunds(dir: URL, source: String) async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 800), configuration: config)
        web.loadHTMLString(
            "<!doctype html><html><head></head><body></body></html>",
            baseURL: URL(string: "http://localhost:3000/funds/supports")!)
        for _ in 0..<120 {
            if !web.isLoading,
                try await web.evaluateJavaScript("location.pathname === '/funds/supports'") as? Bool == true
            {
                break
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        let check = try String(
            contentsOf: dir.appendingPathComponent("Fixtures/Web/CheckFunds.js"), encoding: .utf8)
        let result = try await web.callAsyncJavaScript(
            "return (\n\(check)\n)(\n\(source)\n);", arguments: [:], in: nil, contentWorld: .defaultClient)
        guard let text = result as? String,
            let report = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
            let names = report["tests"] as? [String],
            let markers = report["markers"] as? [[String: Any]], markers.count == 4
        else {
            print("Échec du test /funds/supports", result ?? "")
            exit(1)
        }
        print("Supports · \(names.count) · \(names.joined(separator: ", "))")
        for (index, marker) in markers.enumerated() {
            let url = dir.appendingPathComponent("build/observed-funds-\(index + 1).json")
            try JSONSerialization.data(
                withJSONObject: marker, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            ).write(to: url, options: .atomic)
        }
        for suite in ["Instances", "Inspector", "SourceAnnotations", "Storybook"] {
            let script = try String(
                contentsOf: dir.appendingPathComponent("Fixtures/Web/Check\(suite).js"), encoding: .utf8)
            let checks = try await web.callAsyncJavaScript(
                "return (\n\(script)\n)(\n\(source)\n);", arguments: [:], in: nil, contentWorld: .defaultClient)
            guard let text = checks as? String,
                let report = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                let tests = report["tests"] as? [String], report["error"] == nil
            else {
                print("Échec du test \(suite)", checks ?? "")
                exit(1)
            }
            print("\(suite) · \(tests.count) · \(tests.joined(separator: ", "))")
        }
    }

    /// Compare the same live Vue apps and target in the page and in an isolated JS world.
    private static func checkVueWorlds(dir: URL, build: String, html: String, source: String) async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 800), configuration: config)
        let fixture = """
            <style data-vite-dev-id="/Users/demo/src/components/PublishActions.vue?vue&amp;type=style&amp;index=0&amp;scoped=d1ef879d&amp;lang.css">
            #options[data-v-d1ef879d] { position:fixed;left:50%;top:50%;transform:translate(-50%,-50%);z-index:10 }
            </style>
            <script>addEventListener("DOMContentLoaded", () => document.getElementById("options").setAttribute("data-v-d1ef879d", ""));</script>
            """
        web.loadHTMLString(
            html.replacingOccurrences(of: "</head>", with: fixture + "</head>")
                .replacingOccurrences(of: "<body>", with: "<body><div id='peer' hidden></div>"),
            baseURL: URL(string: "http://localhost:3000/demo")!)
        let mounted = "!!document.getElementById('options') && !!document.getElementById('peer')?.__vue_app__"
        for _ in 0..<120 {
            if !web.isLoading, (try? await web.evaluateJavaScript(mounted)) as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        guard try await web.evaluateJavaScript(mounted) as? Bool == true else { throw CocoaError(.fileReadCorruptFile) }
        let check = try String(
            contentsOf: dir.appendingPathComponent("Fixtures/Web/CheckVueDevTools.js"), encoding: .utf8)
        let result = try await web.callAsyncJavaScript(
            "return (\n\(check)\n)(\n\(source)\n,\(build == "dev"));", arguments: [:], in: nil, contentWorld: .page)
        guard let text = result as? String,
            let report = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
            let names = report["tests"] as? [String], report["error"] == nil
        else {
            print("Échec du test Vue DevTools", result ?? "")
            exit(1)
        }
        print("\(build) Vue DevTools · \(names.count) · \(names.joined(separator: ", "))")
        let program = """
            if (\(mounted) || window.__VUE_DEVTOOLS_GLOBAL_HOOK__ || window.__vue_tracer__ ||
                document.getElementById("options").__vueParentComponent) return false;
            const inspect=(\n\(source)\n);
            const request={origin:location.origin,path:location.pathname,nonce:"isolated",u:.5,v:.5};
            const observation=JSON.parse(inspect(request)).web;
            const status=JSON.parse(inspect({...request,diagnostic:true}));
            return observation?.dom?.selector==="#options" && !observation.components && !observation.usage &&
              observation.vueStyles?.[0]?.file==="src/components/PublishActions.vue" &&
              observation.vueStyles[0].relation==="element" && status.diagnostic?.vue==="styles" &&
              status.diagnostic.vueStyle==="element" && !observation.template &&
              !status.web && !JSON.stringify(status).includes("PublishActions");
            """
        guard
            try await web.callAsyncJavaScript(program, arguments: [:], in: nil, contentWorld: .defaultClient) as? Bool
                == true
        else { throw CocoaError(.fileReadCorruptFile) }
        print("\(build) isolé · DevTools et Vue Tracer masqués, style de la cible retrouvé, diagnostic sans contenu")
    }

    /// The CLI example contains only synthetic crops. Never capture the desktop.
    private static func examples(_ web: WKWebView, output: URL) async throws {
        func write(_ image: CGImage, width: Int, height: Int, name: String) throws {
            guard
                let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw CocoaError(.fileWriteUnknown) }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let normalized = context.makeImage(),
                let png = NSBitmapImageRep(cgImage: normalized).representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: output.appendingPathComponent(name), options: .atomic)
        }
        let source =
            "(()=>{const b=document.getElementById('destination').getBoundingClientRect();return [b.x,b.y,b.width,b.height]})()"
        guard let r = try await web.evaluateJavaScript(source) as? [Double], r.count == 4,
            r[2] == 284, r[3] == 72
        else { throw CocoaError(.fileReadCorruptFile) }
        let config = WKSnapshotConfiguration()
        config.rect = CGRect(x: r[0], y: r[1], width: r[2], height: r[3])
        let crop = try await web.takeSnapshot(configuration: config)
        guard let image = crop.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { throw CocoaError(.fileReadCorruptFile) }
        try write(image, width: 284, height: 72, name: "observed-2.png")

        let toolbar = VStack(spacing: 8) {
            HStack(spacing: 18) {
                Image(systemName: "tag")
                Image(systemName: "square.and.arrow.up")
                    .frame(width: 38, height: 30)
                    .background(Color.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                Image(systemName: "ellipsis.circle")
            }.font(.system(size: 16, weight: .medium)).foregroundStyle(.black.opacity(0.78))
            Text("Partager").font(.system(size: 12)).foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color(white: 0.18), in: RoundedRectangle(cornerRadius: 6))
                .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
        }.frame(width: 180, height: 90).background(Color(white: 0.96))
        let renderer = ImageRenderer(content: toolbar)
        renderer.scale = 2
        guard let button = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        try write(button, width: 180, height: 90, name: "observed-4.png")
    }
}
