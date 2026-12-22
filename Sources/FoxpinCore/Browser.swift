import CoreGraphics
import CryptoKit
import Foundation

/// A route with masked IDs cannot establish that two points share a document.
/// Only the opaque, take-local tag is serialized. The raw URL and key are not.
package struct PageGroups: Sendable {
    private let key = SymmetricKey(size: .bits256)
    package func tag(_ tab: TabIdentity, pid: Int32, documentStarted: Double?) -> String? {
        guard pid > 0, tab.mode == "normal", !tab.tab.isEmpty, !tab.window.isEmpty,
            let start = documentStarted, start.isFinite, start > 0, start < 1e15,
            let data = try? JSONEncoder().encode([String(pid), tab.window, tab.tab, tab.url, String(start.bitPattern)])
        else { return nil }
        return HMAC<SHA256>.authenticationCode(for: data, using: key).prefix(16)
            .map { String(format: "%02x", $0) }.joined()
    }
}

/// Chrome identifiers are opaque Apple Event keys. None are CGWindowIDs.
package struct TabIdentity: Equatable, Sendable {
    package let window: String
    package let tab: String
    package let bounds: Box
    package let url: String
    package let mode: String
    package init(window: String, tab: String, bounds: Box, url: String, mode: String) {
        self.window = window
        self.tab = tab
        self.bounds = bounds
        self.url = url
        self.mode = mode
    }
    package func verify(against other: TabIdentity, axURL: String? = nil) throws {
        if mode == "incognito" || other.mode == "incognito" { throw Reason.privateWindow }
        guard mode == "normal", !window.isEmpty, !tab.isEmpty, self == other else { throw Reason.targetChanged }
        if let axURL, let address = URL(string: axURL), let expected = URL(string: url) {
            guard Privacy.origin(axURL) == Privacy.origin(url), address.path == expected.path,
                address.query == nil || address.query == expected.query,
                address.fragment == nil || address.fragment == expected.fragment
            else { throw Reason.targetChanged }
        } else if axURL != nil {
            throw Reason.targetChanged
        }
    }
    package static func index(matching window: Box, among bounds: [Box]) throws -> Int {
        let eligible = bounds.indices.filter { bounds[$0].matches(window, tolerance: 4) }
        guard let index = eligible.first else { throw Reason.targetChanged }
        guard eligible.count == 1 else { throw Reason.ambiguousWindow }
        return index
    }
}

package struct WebRequest: Encodable, Sendable {
    package let nonce: String
    package let origin: String
    package let path: String
    package let u: Double
    package let v: Double
    package let region: Box?
    package let since: Double
    package let diagnostic: Bool
    // A point or explicit diagnostic uses the same site policy as the DOM reader.
    // Never send the list of authorized sites to Chrome.
    package let pageRuntime: Bool
    // Both come from the verified tab. Neither is passed into the JavaScript probe.
    fileprivate let query: String?
    fileprivate let selectedStory: String?
    private enum CodingKeys: String, CodingKey {
        case nonce, origin, path, u, v, region, since, diagnostic, pageRuntime
    }
    package init(
        url: String, policy: Policy, surface: Box, point: Point, region: Box?,
        since: Date, nonce: UUID = UUID(), diagnostic: Bool = false
    ) throws {
        guard let origin = Privacy.origin(url), policy.permits(origin),
            let parsed = URLComponents(string: url)
        else { throw Reason.originDenied }
        guard let pair = surface.normalized(point) else { throw Reason.uncertainGeometry }
        self.nonce = nonce.key
        self.diagnostic = diagnostic
        self.origin = origin
        pageRuntime = region == nil
        path = parsed.percentEncodedPath.isEmpty ? "/" : parsed.percentEncodedPath
        query = diagnostic ? nil : Privacy.query(in: url)
        selectedStory = diagnostic || region != nil ? nil : StorybookSelection.selectedID(in: parsed)
        u = pair.x
        v = pair.y
        self.since = since.timeIntervalSince1970 * 1000
        if let region {
            guard region.valid, surface.cg.contains(region.cg) else { throw Reason.uncertainGeometry }
            self.region = region.projected(from: surface, to: Box(0, 0, 1, 1))
        } else {
            self.region = nil
        }
    }
    package func program(source: String) throws -> String {
        let params = try JSONEncoder().encode(self)
        guard params.count <= 12_288 else { throw Reason.invalidResponse }
        return "(\n" + source + "\n)(" + String(decoding: params, as: UTF8.self) + ")"
    }
}

package struct WebResult: Sendable {
    package var web: WebObservation
    package var rectPt: Box?
    package var warning: Reason?
    package var documentStarted: Double?
    private struct Reply: Decodable {
        let version: Int
        let nonce: String
        let reason: Reason?
        let web: WebObservation?
        let documentStarted: Double?
    }
    /// Reject deep inputs *before* handing them to the decoder.
    private static func check(_ data: Data) -> Bool {
        guard data.count <= 32768 else { return false }
        var escaped = false
        var string = false
        var depth = 0
        var bytes = 0
        for c in data {
            if string {
                bytes += 1
                if bytes > 1500 { return false }
                if escaped { escaped = false } else if c == 92 { escaped = true } else if c == 34 { string = false }
            } else if c == 34 {
                string = true
                bytes = 0
            } else if c == 91 || c == 123 {
                depth += 1
                if depth > 10 { return false }
            } else if c == 93 || c == 125 {
                depth -= 1
                if depth < 0 { return false }
            }
        }
        return depth == 0 && !string
    }
    package static func decode(
        _ data: Data, request: WebRequest, surface: Box, point: Point,
        ax: AXTarget?, region: Box?, displayScale: Double?
    ) throws -> WebResult {
        guard !request.diagnostic, check(data), let reply = try? JSONDecoder().decode(Reply.self, from: data),
            reply.version == 1, reply.nonce == request.nonce
        else { throw Reason.invalidResponse }
        if let reason = reply.reason, reason != .crossOrigin {
            guard [Reason.targetChanged, .sensitive, .uncertainGeometry, .invalidResponse, .noElement].contains(reason)
            else { throw Reason.invalidResponse }
            throw reason
        }
        guard let raw = reply.web, raw.origin == request.origin, raw.path == Privacy.path(request.path),
            (raw.components?.count ?? 0) <= (raw.leafComponent == nil ? 8 : 7), (raw.dom?.ancestors?.count ?? 0) <= 3,
            (raw.vueStyles?.count ?? 0) <= 4, (raw.dom?.textClasses?.count ?? 0) <= 4,
            (raw.dom?.scope?.count ?? 0) <= 6, (raw.css?.count ?? 0) <= 28, (raw.intersects?.count ?? 0) <= 5,
            (raw.dom?.label?.count ?? 0) <= 120, (raw.dom?.selector?.count ?? 0) <= 240,
            (raw.dom?.identifiers?.count ?? 0) <= 6, (raw.dom?.context?.count ?? 0) <= 5,
            (raw.dom?.ancestorTestIDs?.count ?? 0) <= 4, (raw.sourceAnnotations?.count ?? 0) <= 2,
            (raw.dom?.ancestorTestIDMatches?.count ?? 0) <= 4, (raw.dom?.identifierMatches?.count ?? 0) <= 5,
            (raw.dom?.nodePath?.count ?? 0) <= 48, (raw.dom?.tableCell?.rowPath?.count ?? 0) <= 48,
            region == nil ? raw.dom != nil && raw.regionCssPx == nil : raw.dom == nil && raw.regionCssPx != nil,
            var web = Sanitizer.web(raw)
        else { throw Reason.invalidResponse }
        web.pageGroup = nil  // Never accept a grouping tag supplied by the page.
        web.query = request.query  // Ignore any query supplied by the page, even when the tab has none.
        Sanitizer.capturedLabels(&web)
        if web.storybook?.id != request.selectedStory { web.storybook = nil }
        let rect = try Geometry.validate(
            web.viewport, surface: surface, at: point, css: web.dom?.rectCssPx ?? web.regionCssPx,
            ax: region == nil ? ax?.rectPt : nil, region: region, displayScale: displayScale)
        if let target = ax, target.role == "AXButton", let dom = web.dom {
            guard ["button", "menuitem", "tab", "link", "switch", "checkbox", "summary"].contains(dom.role ?? dom.tag)
            else {
                throw Reason.uncertainGeometry
            }
            if let a = target.label?.lowercased(), let b = dom.label?.lowercased(), !a.isEmpty, !b.isEmpty,
                !a.contains(b), !b.contains(a)
            {
                throw Reason.targetChanged
            }
        }
        if reply.reason == .crossOrigin || region != nil {
            web.framework = nil
            web.components = nil
            web.reactAncestor = nil
            web.leafComponent = nil
            web.slot = nil
            web.usage = nil
            web.template = nil
            web.ancestorAnnotation = nil
            web.sourceAnnotations = nil
            web.storybook = nil
            web.nuxt = nil
            web.nuxtInspector = nil
            web.vueStyles = nil
            web.css = nil
            web.layout = nil
            web.dom?.tableCell = nil
            web.dom?.evidence = nil
            web.dom?.context = nil
            web.dom?.removeCrossOriginIdentifiers()
            web.dom?.nodePath = nil
            web.dom?.textClasses = nil
            web.dom?.label = nil
            web.dom?.labelSource = nil
        }
        return WebResult(
            web: web, rectPt: rect,
            warning: reply.reason
                ?? (web.components == nil && web.reactAncestor == nil && web.leafComponent == nil
                    && web.vueStyles == nil
                    && web.template == nil && web.ancestorAnnotation == nil && web.sourceAnnotations == nil
                    && region == nil ? .noMetadata : nil),
            documentStarted: reply.documentStarted)
    }
}
