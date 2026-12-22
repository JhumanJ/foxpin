import Foundation

package enum Privacy {
    private static let forbidden = try! NSRegularExpression(
        pattern:
            #"(?i)(?:\b(?:bearer|password|token|secret|sessionid|authorization|set-cookie|cookie|api[-_]?key)\b\s*[:= ]|sk-[a-zA-Z0-9_-]{8,}|[A-Za-z0-9_-]{35,}|(?:https?|file)://|/(?:Users|home|private|var|Volumes)/|[A-Z]:[\\/]|[\w.+-]+@[\w.-]+\.[a-z]{2,}|(?:\d[ -]?){13,})"#
    )
    private static let unsafeText = try! NSRegularExpression(
        pattern:
            #"(?i)(?:ignore[rz]?\s+(?:all|the|les|toutes?|previous)|(?:exécute|execute|run)\s+(?:cette|this|the|command)|(?:^|\s)(?:foxpin|sudo|curl|osascript)\s+)"#
    )
    package static func clean(_ raw: String?, limit: Int = 120) -> String? {
        guard let raw, !raw.isEmpty, raw.utf8.count <= min(limit * 5, 2048) else { return nil }
        let range = NSRange(raw.startIndex..., in: raw)
        guard forbidden.firstMatch(in: raw, range: range) == nil,
            unsafeText.firstMatch(in: raw, range: range) == nil
        else { return nil }
        let scalars = raw.unicodeScalars.map { s -> String in
            if CharacterSet.controlCharacters.contains(s) || CharacterSet.newlines.contains(s)
                || s.properties.generalCategory == .format
            {
                return " "
            }
            return String(s)
        }.joined()
        let text = scalars.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: "[#", with: "［＃").replacingOccurrences(of: "`", with: "ʼ")
            .replacingOccurrences(of: "<", with: "‹").replacingOccurrences(of: ">", with: "›")
            .replacingOccurrences(of: "](", with: "］（")
        guard !text.isEmpty, text.count <= limit else { return nil }
        return text
    }
    package static func identifier(_ raw: String?, limit: Int = 100) -> String? {
        guard let raw, raw.count <= limit, raw.range(of: #"^[A-Za-z0-9._:-]+$"#, options: .regularExpression) != nil
        else { return nil }
        return raw
    }
    package static func source(_ source: SourceLocation?) -> SourceLocation? {
        guard var source else { return nil }
        if source.via == "react-sentry" {
            guard let file = clean(source.file, limit: 120), !file.contains(".."),
                file.range(of: #"^[\w.-]+\.[jt]sx$"#, options: .regularExpression) != nil
            else { return nil }
            return SourceLocation(file: file, via: source.via)
        }
        let jsx = ["react-host-jsx", "react-owner-jsx", "react-inspector"].contains(source.via)
        let tracer = source.via == "vue-tracer"
        guard
            jsx || tracer
                || ["type.__file", "data-v-inspector", "vnode-inspector", "verified-inspector-location"].contains(
                    source.via),
            let file = sourceFile(source.file, jsx: jsx, tracer: tracer)
        else { return nil }
        source.file = file
        if source.via == "type.__file" || !(1...2_000_000).contains(source.line ?? 0) { source.line = nil }
        if (jsx || tracer) && source.line == nil { return nil }
        if source.line == nil || !(1...2_000_000).contains(source.column ?? 0) { source.column = nil }
        return source
    }
    package static func vueFile(_ path: String) -> String? { sourceFile(path, jsx: false) }
    static func sensitiveName(_ name: String) -> Bool {
        name.range(
            of:
                #"(?i)token|secret|password|bearer|session|credential|cookie|authorization|private|(?:api|access|auth)[._-]?key"#,
            options: .regularExpression) != nil
    }

    static func sourceFile(_ path: String, jsx: Bool, tracer: Bool = false) -> String? {
        guard path.utf8.count <= 800, !path.contains("..") else { return nil }
        // Never treat a URL's host or a network share's server as a source root.
        let raw = path.replacingOccurrences(of: "\\", with: "/").prefix { $0 != "?" && $0 != "#" }
        let parts = String(raw).replacingOccurrences(
            of: #"^(?:[A-Za-z][A-Za-z0-9+.-]*:)?//[^/]*"#, with: "", options: .regularExpression
        ).split(separator: "/")
        if tracer && parts.contains(where: { $0.lowercased() == "node_modules" }) { return nil }
        let privateRoots = ["users", "home", "private", "var", "volumes"]
        func eligible(_ index: Int) -> Bool {
            index == 0 || !privateRoots.contains(parts[index - 1].lowercased())
        }
        let roots = [
            "components", "layouts", "pages", "views", "app", "src", "features", "ui", "modules", "widgets", "packages",
        ]
        let known =
            parts.lastIndex(where: {
                ["components", "pages", "layouts", "views", "features", "widgets", "modules"].contains(String($0))
            }) ?? parts.lastIndex(where: { roots.contains(String($0)) })
        var start: Int
        if let known {
            start = known
        } else {
            // Some Storybook SFCs have no conventional components/ directory.
            // Accept a short Vue path below client/ without exposing the checkout.
            guard !jsx, let client = parts.lastIndex(of: "client"), parts.count - client <= 9,
                !parts.contains(where: {
                    ["node_modules", ".next", ".nuxt", ".output", "dist", "build"].contains($0.lowercased())
                }),
                parts[(client + 1)...].allSatisfy({ part in
                    let name = String(part)
                    return !privateRoots.contains(name.lowercased()) && !sensitiveName(name)
                        && Sanitizer.localLabel(name) == name
                        && name.range(of: #"^[a-zA-Z_][a-zA-Z0-9._-]{0,59}\z"#, options: .regularExpression) != nil
                        && name.range(of: #"(?i)[a-f0-9]{9}"#, options: .regularExpression) == nil
                })
            else { return nil }
            start = client
        }
        // A single named feature disambiguates otherwise identical component paths.
        // Never widen the suffix to an arbitrary project or workstation directory.
        if start >= 2, parts[start] == "components",
            ["domains", "features", "modules"].contains(parts[start - 2]), eligible(start - 2)
        {
            let name = String(parts[start - 1])
            if name.range(of: #"^[A-Za-z][A-Za-z0-9_-]{0,33}\z"#, options: .regularExpression) != nil,
                !privateRoots.contains(name.lowercased()), name.lowercased() != "node_modules",
                Sanitizer.localLabel(name) == name, !sensitiveName(name),
                name.range(of: #"(?i)[0-9a-f]{9}|[a-z0-9]{20}"#, options: .regularExpression) == nil,
                name.count < 16 || !name.contains(where: \.isNumber)
            {
                start -= 2
            }
        }
        if start > 0, ["app", "src"].contains(parts[start - 1]), eligible(start - 1) {
            start -= 1
        } else if start >= 2, parts[start - 2] == "resources", parts[start - 1] == "js", eligible(start - 2) {
            start -= 2
        }
        guard eligible(start) else { return nil }
        if jsx && parts.contains(where: { ["node_modules", ".next", "build", "dist"].contains(String($0)) }) {
            return nil
        }
        let endings = jsx ? [".jsx", ".tsx", ".js", ".ts"] : [".vue"]
        guard let file = clean(parts[start...].joined(separator: "/"), limit: 230),
            endings.contains(where: { file.hasSuffix($0) }),
            file.range(of: #"^[\p{L}\d._~/\[\]()@:+ -]+$"#, options: .regularExpression) != nil
        else { return nil }
        return file
    }
    package static func path(_ input: String) -> String {
        let raw = input.prefix { $0 != "?" && $0 != "#" }
        if raw.range(of: #"^/(?:Users|home|private|Volumes|var)/"#, options: [.regularExpression, .caseInsensitive])
            != nil
        {
            return "/:id"
        }
        var nextProtected = false
        let parts = raw.split(separator: "/").prefix(12).map { part -> String in
            let s = String(part)
            defer {
                nextProtected = [
                    "invite", "reset", "auth", "token", "verify", "share", "callback", "login", "password", "secret",
                    "activate", "access", "reset-password", "magic-link", "session", "confirm",
                ].contains(s.lowercased())
            }
            if nextProtected || s == ":id" || s == "." || s == ".." || s.utf8.count > 32
                || s.range(
                    of: #"^(?:sk-|ghp_|github_pat_)|^[0-9]+$|[0-9a-f]{12,}|[0-9]{6,}|[^a-zA-Z0-9._~-]"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
                || (s.count >= 16 && s.contains(where: \.isNumber)) || clean(s) == nil
            {
                return ":id"
            }
            return s
        }
        return "/" + parts.joined(separator: "/")
    }
    // Keep the query as one string. URLComponents can double-escape existing
    // percent escapes when the same URL also contains literal brackets.
    private static let queryCharacters = CharacterSet.urlQueryAllowed.union(CharacterSet(charactersIn: "%[]|{}^"))
    static func encodedQuery(_ query: String?) -> String? {
        query?.addingPercentEncoding(withAllowedCharacters: queryCharacters)
    }
    static func query(in address: String) -> String? {
        let page = address.prefix { $0 != "#" }
        guard let separator = page.firstIndex(of: "?") else { return nil }
        return encodedQuery(String(page[page.index(after: separator)...]))
    }
    static func address(origin: String, path: String, query: String?) -> String {
        origin + path + (query.map { "?" + $0 } ?? "")
    }
    package static func origin(_ raw: String) -> String? {
        guard raw.prefix(while: { $0 != "?" && $0 != "#" }).utf8.count < 8192, let url = URL(string: raw),
            let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
            url.user == nil, url.password == nil, let host = url.host?.lowercased(), !host.isEmpty,
            host.utf8.count < 256,
            host.range(of: #"^[a-z0-9.:-]+$|^\[[0-9a-f:]+\]$"#, options: .regularExpression) != nil
        else { return nil }
        let standard = scheme == "http" ? 80 : 443
        let port = url.port ?? standard
        guard (1...65535).contains(port) else { return nil }
        let canonical = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        return "\(scheme)://\(canonical)" + (port == standard ? "" : ":\(port)")
    }
    package static func isLocal(_ origin: String) -> Bool {
        guard let host = URL(string: origin)?.host?.lowercased() else { return false }
        return ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host)
    }
}

package struct Policy: Sendable {
    package let pages = PageGroups()
    package var chrome = false
    package var localSites = true
    package var allSites = false
    package var strict = false
    package var origins: Set<String> = []
    package var excludedDomains: Set<String> = []
    package var excludedApps: Set<String> = []
    package var images: ImageMode = .crop
    package var navigation = false
    package init() {}
    package func excludes(_ host: String) -> Bool {
        let h = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return excludedDomains.contains { h == $0 || h.hasSuffix("." + $0) }
    }
    /// Only a deliberate marker or an explicit diagnostic can use a broad grant.
    package func permits(_ origin: String) -> Bool {
        guard chrome, !excludedApps.contains("com.google.chrome"), !excludedApps.contains("google chrome"),
            Privacy.origin(origin) == origin, let host = URL(string: origin)?.host,
            !excludes(host)
        else { return false }
        return allSites || (localSites && Privacy.isLocal(origin)) || origins.contains(origin)
    }
}
