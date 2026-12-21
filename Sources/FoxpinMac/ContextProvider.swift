import AppKit
import FoxpinCore

package struct Observation: Sendable {
    package var marker: Marker
    package var images: ImagePair?
    package var highlight: Box?
    package var offeredOrigin: String?
}
package protocol ElementContextProvider: Sendable {
    func inspect(
        _ original: Marker, policy: Policy, at date: Date,
        partial: @escaping @Sendable (Observation) async -> Void
    ) async -> Observation
}

/// The same pending lookup belongs to mouse-down and to the final rectangle. Cancelling
/// a speculative point must not change which window owns the drag.
package struct WindowAnchor: Sendable {
    let lookup: Task<WindowTarget?, Never>
    package let date: Date
    package init(_ point: Point, stamp: UInt64) {
        let now = DispatchTime.now().uptimeNanoseconds
        let lag = stamp > 0 && stamp <= now ? Double(now - stamp) / 1e9 : 0
        date = Date().addingTimeInterval(-lag)
        lookup = Task.detached(priority: .userInitiated) { WindowTarget.find(point) }
    }
}

/// Deliberately keep any raw URL and window title out of Marker, History and diagnostic logs.
package struct ContextProvider: ElementContextProvider {
    private let browser: any BrowserContextProvider
    private let expectedPID: pid_t?
    private let anchor: WindowAnchor?
    package init(expectedPID: pid_t? = nil, anchor: WindowAnchor? = nil) {
        browser = ChromeProvider.shared
        self.expectedPID = expectedPID
        self.anchor = anchor
    }
    static func excluded(_ app: Application, _ policy: Policy) -> Bool {
        policy.excludedApps.contains(app.bundleID.lowercased()) || policy.excludedApps.contains(app.name.lowercased())
    }
    static func checkDomain(_ observation: AXObservation, _ policy: Policy) -> Reason? {
        guard observation.webArea else { return nil }
        if let url = observation.webURL {
            guard let origin = Privacy.origin(url), let host = URL(string: origin)?.host,
                !policy.excludes(host)
            else { return .excluded }
        } else if !policy.excludedDomains.isEmpty {
            return .unknownPrivacy
        }
        return nil
    }
    package func inspect(
        _ original: Marker, policy: Policy, at date: Date,
        partial: @escaping @Sendable (Observation) async -> Void
    ) async -> Observation {
        var marker = original
        func result(_ reason: Reason, mask: Bool = false) -> Observation {
            if mask {
                marker.redact(reason)
            } else if !marker.warnings.contains(reason) {
                marker.warnings.append(reason)
            }
            return Observation(marker: marker)
        }
        guard let point = marker.screenPointPt else { return result(.noWindow) }
        let selected: WindowTarget?
        if let anchor { selected = await anchor.lookup.value } else { selected = WindowTarget.find(point) }
        guard let window = selected else { return result(.noWindow) }
        if let expectedPID, expectedPID != window.pid { return result(.targetChanged) }
        if anchor != nil && !window.matches(point) { return result(.targetChanged) }
        guard !Self.excluded(window.app, policy) else { return result(.excluded, mask: true) }
        guard !Task.isCancelled else { return result(.cancelled) }
        marker.app = window.app
        async let candidate = Images.candidate(window, mode: policy.images)
        let own = window.pid == getpid()
        let assessment = own ? await SelfCapture.assessment(window, point: point, region: marker.regionPt) : nil
        if assessment?.sensitive == true { return result(.sensitive, mask: true) }
        let ax: AXObservation
        if own {
            ax = await LocalTarget.read(point, from: window, region: marker.kind == .region)
        } else {
            ax = Accessibility.read(point, from: window, region: marker.kind == .region)
        }
        if let reason = ax.reason {
            if [.sensitive, .privateWindow, .excluded].contains(reason) { return result(reason, mask: true) }
            if reason == .targetChanged { return result(.targetChanged) }
            marker.warnings.append(reason)
        }
        if let reason = Self.checkDomain(ax, policy), reason == .excluded { return result(reason, mask: true) }
        guard window.matches(point), !Task.isCancelled else { return result(.targetChanged) }
        var offer: String?
        var frame = marker.regionPt ?? ax.target?.rectPt
        var allowPixels = assessment?.allowPixels ?? true
        var identity: TabIdentity?
        if window.chrome {
            let request = BrowserTarget(
                pid: window.pid, bounds: window.bounds, axURL: ax.webURL, viewport: ax.viewport,
                point: point, region: marker.regionPt, ax: ax.target, scale: window.scale, date: date,
                nativeChromeUI: !ax.webArea)
            let outcome = await browser.inspect(request, policy: policy)
            if let reason = outcome.reason, outcome.suppressContent { return result(reason, mask: true) }
            identity = outcome.identity
            if !outcome.verifiedNormal && (policy.strict || (!policy.excludedDomains.isEmpty && ax.webURL == nil)) {
                marker.redact(.unknownPrivacy, preserveGeometry: true)
                if let reason = outcome.reason { marker.warnings.append(reason) }
                return Observation(marker: marker)
            }
            if let reason = outcome.reason {
                if !marker.warnings.contains(reason) { marker.warnings.append(reason) }
                if [.targetChanged, .ambiguousWindow, .timeout, .busy, .crossOrigin].contains(reason) {
                    allowPixels = false
                }
            }
            if ax.reason == .timeout { allowPixels = false }
            if !ax.webArea && ax.target == nil && marker.kind == .element { marker.warnings.append(.noWebArea) }
            offer = outcome.offeredOrigin
            marker.web = outcome.result?.web
            frame = outcome.result?.rectPt ?? frame
        } else if Self.checkDomain(ax, policy) != nil {
            return result(.excluded, mask: true)
        }
        marker.ax = Sanitizer.capturedAX(ax.target, web: marker.web)
        marker = Sanitizer.marker(marker)
        if marker.protected { return Observation(marker: marker) }
        guard !Task.isCancelled else { return result(.cancelled) }
        var output = Observation(marker: marker, highlight: frame, offeredOrigin: offer)
        if !window.matches(point) {
            output.highlight = nil
            output.marker.warnings.append(.targetChanged)
            return output
        }
        guard policy.images != .off && allowPixels else { return output }
        guard Permissions.screen else {
            output.marker.warnings.append(.noImagePermission)
            return output
        }
        await partial(output)
        do {
            let images = try await Images.capture(
                await candidate, window: window, mode: policy.images, point: point,
                region: marker.regionPt, element: frame, selfAssessment: assessment)
            try Task.checkCancellation()
            if let identity {
                if let reason = await browser.verify(identity, pid: window.pid) { throw reason }
            } else if window.chrome && ax.webArea {
                // In AX-only mode a page can still change while ScreenCaptureKit works.
                let current = Accessibility.read(point, from: window, region: marker.kind == .region)
                guard current.webArea, current.reason == nil, current.webURL == ax.webURL,
                    current.target == ax.target
                else { throw Reason.targetChanged }
            }
            guard window.matches(point) else { throw Reason.targetChanged }
            output.marker.assets = images.1
            output.images = images.0
        } catch {
            let reason = error as? Reason ?? .assetMissing
            if [.privateWindow, .sensitive, .excluded].contains(reason) { return result(reason, mask: true) }
            if reason == .targetChanged { output.highlight = nil }
            output.marker.warnings.append(reason)
        }
        return output
    }
    package static func validates(_ marker: Marker) -> Bool {
        guard let p = marker.screenPointPt, let app = marker.app, let w = WindowTarget.find(p) else { return false }
        return app.pid == w.pid && app.windowID == w.id && app.windowPt?.matches(w.bounds, tolerance: 1) == true
    }
}
