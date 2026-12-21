import AppKit
import FoxpinCore

protocol BrowserContextProvider: Sendable {
    func inspect(_ target: BrowserTarget, policy: Policy) async -> BrowserOutcome
    func verify(_ identity: TabIdentity, pid: pid_t) async -> Reason?
}
protocol BrowserTransport {
    func match(_ box: Box) throws -> TabIdentity
    func current(_ windowID: String) throws -> TabIdentity
    func execute(_ program: String, tab: TabIdentity) throws -> Data
}
extension ChromeEvents: BrowserTransport {}

struct BrowserTarget: Sendable {
    var pid: pid_t
    var bounds: Box
    var axURL: String?
    var viewport: Box?
    var point: Point
    var region: Box?
    var ax: AXTarget?
    var scale: Double?
    var date: Date
    var nativeChromeUI = false
}
struct BrowserOutcome: Sendable {
    var result: WebResult?
    var reason: Reason?
    var offeredOrigin: String?
    // Never serialized. This includes the raw URL, needed only to reject a race with capture.
    var identity: TabIdentity?
    var verifiedNormal: Bool { identity != nil }
    var suppressContent: Bool {
        guard let reason else { return false }
        return [Reason.privateWindow, .excluded, .sensitive].contains(reason)
    }
}

package struct ChromeReport: Sendable {
    package var running = false
    package var automation = AutomationState.untested
    package var javaScript: Bool?
    package var javaScriptCheckedAt: Date?
    package var allowed: Bool?
    package var dom: Bool?
    package enum Detection: String, Decodable, Sendable {
        case center, nearby, devtools, nearbyDevtools, styles, nearbyStyles, runtime, template, unseen, loading
        case nearbyTemplate, tracer, nearbyTracer, inspector, nearbyInspector
        package var confirmsComponent: Bool {
            [.center, .nearby, .devtools, .nearbyDevtools].contains(self)
        }
    }
    package var vue: Detection?
    package var vueStyle: VueStyle.Relation?
    package var react: Detection?
    package var nuxt: Detection?
    package var sourceAnnotation: Detection?
    package var origin: String?
    package var reason: Reason?
    package init(reason: Reason? = nil) { self.reason = reason }

    // Only a small, versioned status reply is valid for this request.
    mutating func receiveDiagnostic(_ data: Data, request: WebRequest) throws {
        struct Reply: Decodable {
            struct Status: Decodable {
                let dom: Bool
                let vue: Detection
                let vueStyle: VueStyle.Relation?
                let react: Detection?
                let nuxt: Detection?
                let sourceAnnotation: Detection?
            }
            let version: Int
            let nonce: String
            let diagnostic: Status?
            let reason: Reason?
        }
        guard request.diagnostic, data.count <= 512,
            let reply = try? JSONDecoder().decode(Reply.self, from: data),
            reply.version == 1, reply.nonce == request.nonce
        else { throw Reason.invalidResponse }
        if let reason = reply.reason {
            guard reply.diagnostic == nil,
                [.targetChanged, .sensitive, .uncertainGeometry, .noElement, .crossOrigin, .invalidResponse]
                    .contains(reason)
            else { throw Reason.invalidResponse }
            // A correctly identified refusal (e.g. a protected field) still
            // proves the script ran. It says nothing about the page's DOM.
            javaScript = true
            throw reason
        }
        guard let status = reply.diagnostic, status.dom,
            status.vueStyle == nil || [.styles, .nearbyStyles].contains(status.vue),
            ![Detection.inspector, .nearbyInspector].contains(status.vue)
        else { throw Reason.invalidResponse }
        if let react = status.react {
            switch react {
            case .center, .nearby, .devtools, .nearbyDevtools, .runtime, .template, .nearbyTemplate, .unseen: break
            default: throw Reason.invalidResponse
            }
        }
        if let nuxt = status.nuxt {
            // Nuxt is additional provenance on a Vue component or source.
            // Neither a runtime hint nor a style can establish that link.
            let component = status.vue.confirmsComponent
            switch nuxt {
            case .center, .nearby, .devtools, .nearbyDevtools:
                guard component else { throw Reason.invalidResponse }
            case .template, .nearbyTemplate, .inspector, .nearbyInspector:
                guard component || [.template, .nearbyTemplate, .tracer, .nearbyTracer].contains(status.vue) else {
                    throw Reason.invalidResponse
                }
            default: throw Reason.invalidResponse
            }
        }
        if let annotation = status.sourceAnnotation, ![Detection.template, .nearbyTemplate].contains(annotation) {
            throw Reason.invalidResponse
        }
        javaScript = true
        dom = true
        vue = status.vue
        vueStyle = status.vueStyle
        react = status.react
        nuxt = status.nuxt
        sourceAnnotation = status.sourceAnnotation
    }
}

/// Do not grow an unbounded queue of blocking Apple events behind an unresponsive browser.
final class EventQueue: @unchecked Sendable {
    private let queue = DispatchQueue(label: "net.nahum.foxpin.chrome", qos: .userInitiated)
    private let permits = DispatchSemaphore(value: 3)
    // Unlike an Apple Event, permission preflight doesn't take a timeout. Resume the
    // caller at the budget, but keep the permit until the system call actually returns.
    private final class Pending<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T, Never>?
        init(_ value: CheckedContinuation<T, Never>) { continuation = value }
        func resolve(_ result: T) {
            let item = lock.withLock {
                defer { continuation = nil }
                return continuation
            }
            item?.resume(returning: result)
        }
    }
    private func reserve() -> Bool { permits.wait(timeout: .now()) == .success }
    func perform<T: Sendable>(
        fallback: T, timeout: T? = nil, budget: UInt64 = 480_000_000,
        work: @escaping @Sendable (UInt64) -> T
    ) async -> T {
        let deadline = DispatchTime.now().uptimeNanoseconds + budget
        guard !Task.isCancelled, reserve() else { return fallback }
        return await withCheckedContinuation { continuation in
            let pending = Pending(continuation)
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: DispatchTime(uptimeNanoseconds: deadline)) {
                pending.resolve(timeout ?? fallback)
            }
            queue.async { [permits] in
                defer { permits.signal() }
                guard DispatchTime.now().uptimeNanoseconds < deadline else {
                    pending.resolve(timeout ?? fallback)
                    return
                }
                let result = work(deadline)
                pending.resolve(DispatchTime.now().uptimeNanoseconds >= deadline ? (timeout ?? fallback) : result)
            }
        }
    }
}

package final class ChromeProvider: BrowserContextProvider, @unchecked Sendable {
    package static let shared = ChromeProvider()
    private let queue = EventQueue()
    private static let script = try? String(
        contentsOf: Resources.directory.appendingPathComponent("Inspect.js"), encoding: .utf8)
    private init() {}
    func inspect(_ target: BrowserTarget, policy: Policy) async -> BrowserOutcome {
        guard policy.chrome, !target.nativeChromeUI else { return BrowserOutcome() }
        return await queue.perform(fallback: BrowserOutcome(reason: .busy), timeout: BrowserOutcome(reason: .timeout)) {
            deadline in
            do {
                guard ChromeEvents.permission(pid: target.pid, request: false) == 0 else {
                    throw Reason.permissionDenied
                }
                let events = try ChromeEvents(pid: target.pid, deadline: deadline)
                return Self.resolve(target, policy: policy, events: events, source: Self.script)
            } catch { return BrowserOutcome(reason: error as? Reason ?? .unavailable) }
        }
    }

    func verify(_ identity: TabIdentity, pid: pid_t) async -> Reason? {
        await queue.perform(fallback: Optional(Reason.busy), timeout: Optional(Reason.timeout), budget: 240_000_000) {
            deadline in
            do {
                let events = try ChromeEvents(pid: pid, deadline: deadline)
                try identity.verify(against: events.current(identity.window))
                return nil
            } catch { return error as? Reason ?? .targetChanged }
        }
    }

    static func resolve(_ t: BrowserTarget, policy: Policy, events: any BrowserTransport, source: String?)
        -> BrowserOutcome
    {
        var outcome = BrowserOutcome()
        do {
            guard policy.chrome, !t.nativeChromeUI else { return outcome }
            let before = try events.match(t.bounds)
            try before.verify(against: before, axURL: t.axURL)
            outcome.identity = before
            guard let origin = Privacy.origin(before.url), let host = URL(string: origin)?.host,
                !policy.excludes(host)
            else { throw Reason.excluded }
            guard policy.permits(origin) else {
                outcome.offeredOrigin = origin
                throw Reason.originDenied
            }
            guard let surface = t.viewport else { throw Reason.uncertainGeometry }
            guard let source else { throw Reason.unavailable }
            let request = try WebRequest(
                url: before.url, policy: policy, surface: surface, point: t.point, region: t.region, since: t.date)
            let program = try request.program(source: source)
            try before.verify(against: events.current(before.window), axURL: t.axURL)
            let data = try events.execute(program, tab: before)
            try before.verify(against: events.current(before.window), axURL: t.axURL)
            var response = try WebResult.decode(
                data, request: request, surface: surface, point: t.point, ax: t.ax, region: t.region,
                displayScale: t.scale)
            response.web.pageGroup = policy.pages.tag(before, pid: t.pid, documentStarted: response.documentStarted)
            outcome.result = response
            outcome.reason = response.warning
        } catch {
            outcome.reason = error as? Reason ?? .invalidResponse
            if outcome.reason == .targetChanged || outcome.reason == .privateWindow
                || outcome.reason == .ambiguousWindow
            {
                outcome.identity = nil
            }
        }
        return outcome
    }

    /// The diagnostic is user-initiated. A neutral origin can be offered before any page script runs.
    package func diagnose(policy: Policy, consent: Bool, expectedOrigin: String? = nil) async -> ChromeReport {
        await queue.perform(
            fallback: ChromeReport(reason: .busy), timeout: ChromeReport(reason: .timeout),
            budget: consent ? 60_000_000_000 : 2_000_000_000
        ) { deadline in
            var report = ChromeReport()
            guard let pid = Diagnostics.chromePID else {
                report.automation = .notRunning
                return report
            }
            report.running = true
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "Google Chrome"
            guard policy.chrome, !ContextProvider.excluded(Application(name, ChromeEvents.bundleID), policy)
            else {
                report.reason = .excluded
                return report
            }
            report.automation = Diagnostics.automation(request: consent)
            guard report.automation == .authorized else { return report }
            guard DispatchTime.now().uptimeNanoseconds < deadline else {
                report.reason = .timeout
                return report
            }
            do {
                let windows =
                    CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
                    as? [[String: Any]] ?? []
                let surfaces = windows.compactMap { win -> Box? in
                    guard (win[kCGWindowOwnerPID as String] as? Int32) == pid,
                        (win[kCGWindowLayer as String] as? Int) == 0,
                        (win[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                        let info = win[kCGWindowBounds as String] as? NSDictionary,
                        let bounds = CGRect(dictionaryRepresentation: info)
                    else { return nil }
                    return Box(bounds)
                }
                guard !surfaces.isEmpty else { throw Reason.noWindow }
                let events = try ChromeEvents(
                    pid: pid, deadline: min(deadline, DispatchTime.now().uptimeNanoseconds + 1_500_000_000))
                let before = try events.frontmost(surfaces: surfaces)
                guard let origin = Privacy.origin(before.url), let host = URL(string: origin)?.host,
                    !policy.excludes(host)
                else { throw Reason.excluded }
                if let expectedOrigin, origin != expectedOrigin { throw Reason.targetChanged }
                report.origin = origin
                report.allowed = policy.permits(origin)
                guard report.allowed == true else { throw Reason.originDenied }
                guard let source = Self.script else { throw Reason.unavailable }
                let request = try WebRequest(
                    url: before.url, policy: policy, surface: Box(0, 0, 1, 1),
                    point: Point(0.5, 0.5), region: nil, since: Date(), diagnostic: true)
                let program = try request.program(source: source)
                try events.verifyFrontmost(before)
                let result = try events.execute(program, tab: before)
                try events.verifyFrontmost(before)
                try report.receiveDiagnostic(result, request: request)
            } catch {
                report.reason = error as? Reason ?? .unavailable
                if report.reason == .jsDisabled { report.javaScript = false }
                if report.reason == .targetChanged || report.reason == .privateWindow {
                    report.origin = nil
                    report.allowed = nil
                }
            }
            if report.javaScript != nil { report.javaScriptCheckedAt = Date() }
            return report
        }
    }
}
