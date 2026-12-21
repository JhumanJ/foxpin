import AppKit
import ApplicationServices
import CryptoKit
import FoxpinCore

/// One ephemeral AX witness. The caller retains only the last idle sample
/// during an opted-in session. AX references never enter a Navigation value.
package struct NavigationSample: Sendable {
    package let point: Point
    package let stamp: UInt64
    private let started: UInt64
    private let window: WindowTarget
    private let page: Page?
    private let hit: Hit

    /// A page URL can include a private query. Compare its digest in memory
    /// and keep only the normalized origin and masked path for the timeline.
    private struct Page: Equatable, Sendable {
        let window: String
        let tab: String
        let fingerprint: SHA256.Digest
        let address: String

        init?(_ identity: TabIdentity, policy: Policy) {
            guard policy.navigation, policy.chrome, identity.mode == "normal",
                !identity.tab.isEmpty, !identity.window.isEmpty,
                let origin = Privacy.origin(identity.url), policy.origins.contains(origin), policy.permits(origin),
                let url = URLComponents(string: identity.url)
            else { return nil }
            window = identity.window
            tab = identity.tab
            fingerprint = SHA256.hash(data: Data(identity.url.utf8))
            address = origin + Sanitizer.observedPath(url.percentEncodedPath)
        }
    }

    /// AXUIElement is an immutable reference. After the capture pass the
    /// only operation performed on it is Core Foundation identity comparison.
    struct Identity: @unchecked Sendable, Equatable {
        let node: AXUIElement
        init(_ value: AXUIElement) { node = value }
        static func == (lhs: Self, rhs: Self) -> Bool { CFEqual(lhs.node, rhs.node) }
    }
    struct Element: Equatable, Sendable {
        let id: Identity
        let role: String
        let frame: Box
        let label: String?
    }
    struct Hit: Sendable {
        let window: Identity
        var document: Identity?
        var control: Element?
        var modal: Element?
    }

    static let clickable: Set<String> = [
        "AXButton", "AXMenuItem", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXTab",
    ]
    private static let otherBrowsers: Set<String> = [
        "org.chromium.chromium", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly", "com.google.chrome",
        "com.apple.safari", "com.apple.safaritechnologypreview", "org.mozilla.firefox", "com.microsoft.edgemac",
        "company.thebrowser.browser", "com.brave.browser", "com.operasoftware.opera", "com.vivaldi.vivaldi",
    ]
    static func eligible(_ window: WindowTarget, policy: Policy) -> Bool {
        guard policy.navigation, window.pid > 0, window.pid != getpid(), window.id > 0, !window.app.bundleID.isEmpty,
            !ContextProvider.excluded(window.app, policy)
        else { return false }
        if window.chrome {
            // Local development may be allowed for explicit markers. Ordinary
            // clicks require an additional, explicit exact-origin grant.
            return policy.chrome && policy.origins.contains(where: policy.permits)
        }
        let bundle = window.app.bundleID.lowercased()
        return !otherBrowsers.contains(where: { bundle == $0 || bundle.hasPrefix($0 + ".") })
    }

    /// No browser script or screenshot is involved. Both URL comparisons
    /// include query and fragment, even when the displayed path masks them.
    static func sample(
        _ point: Point, from window: WindowTarget, policy: Policy, started: UInt64,
        events: (any BrowserTransport)?, read: (String?) -> Hit?, matches: () -> Bool, now: () -> UInt64,
        cancelled: () -> Bool = { false }
    ) -> Self? {
        guard !cancelled(), point.valid, window.bounds.contains(point), eligible(window, policy: policy) else {
            return nil
        }
        let page: Page?
        let hit: Hit
        if window.chrome {
            guard let events, let before = try? events.match(window.bounds),
                before.bounds.matches(window.bounds, tolerance: 4), let verified = Page(before, policy: policy),
                !cancelled(), let captured = read(before.url), captured.document != nil, !cancelled(),
                let after = try? events.current(before.window), before == after
            else { return nil }
            hit = captured
            page = verified
        } else {
            guard let captured = read(nil), captured.document == nil else { return nil }
            hit = captured
            page = nil
        }
        guard !cancelled(), matches() else { return nil }
        let finished = now()
        guard finished >= started, finished - started <= 150_000_000 else { return nil }
        return Self(point: point, stamp: finished, started: started, window: window, page: page, hit: hit)
    }

    private func sameWindow(_ other: Self) -> Bool {
        window.pid == other.window.pid && window.id == other.window.id
            && window.app.bundleID == other.window.app.bundleID
            && window.bounds == other.window.bounds && hit.window == other.hit.window
            && page?.window == other.page?.window && page?.tab == other.page?.tab
    }

    package func click(verifiedBy other: Self, at location: Point, stamp down: UInt64, offset: Int) -> Navigation? {
        guard stamp < down, down - stamp <= 400_000_000,
            other.started >= down, other.started - down <= 125_000_000, other.stamp - down <= 375_000_000,
            location.valid, point.distance(to: location) <= 2, other.point.distance(to: location) <= 2,
            sameWindow(other), page == other.page, hit.document == other.hit.document,
            hit.modal == other.hit.modal, let control = hit.control, control == other.hit.control,
            Self.clickable.contains(control.role), control.frame.contains(location), control.frame.contains(point),
            control.frame.contains(other.point), offset >= 0
        else { return nil }
        return Navigation(
            .click, offset, app: window.app.name, role: control.role,
            label: Sanitizer.localLabel(control.label, limit: 80), page: page?.address)
    }

    /// These are observations at the time of the second sample. Neither a
    /// change of page nor a newly observed dialog is attributed to a click.
    package func transitions(from other: Self, offset: Int) -> [Navigation] {
        guard other.stamp < started, stamp - other.stamp <= 1_000_000_000, offset >= 0,
            sameWindow(other)
        else { return [] }
        var result: [Navigation] = []
        if let page, let previous = other.page, page.address != previous.address {
            result.append(Navigation(.page, offset, app: window.app.name, page: page.address))
        }
        if let dialog = hit.modal, other.hit.modal == nil, hit.document == other.hit.document, page == other.page,
            point.distance(to: other.point) <= 2, dialog.frame.contains(other.point),
            ["AXSheet", "AXDialog"].contains(dialog.role), dialog.frame.contains(point)
        {
            result.append(
                Navigation(
                    .modal, offset, app: window.app.name, role: dialog.role,
                    label: Sanitizer.localLabel(dialog.label, limit: 80), page: page?.address))
        }
        return result
    }
}

extension ContextProvider {
    // Keep occasional AX reads out of the tap and off the main actor.
    private static let navigationQueue = EventQueue()

    // Task.isCancelled is not inherited by GCD callbacks.
    private final class NavigationCancellation: @unchecked Sendable {
        private let lock = NSLock()
        private var stopped = false
        func cancel() { lock.withLock { stopped = true } }
        func cancelled() -> Bool { lock.withLock { stopped } }
    }

    package static func navigationSample(point: Point, policy: Policy) async -> NavigationSample? {
        guard policy.navigation, point.valid, !Task.isCancelled else { return nil }
        let started = DispatchTime.now().uptimeNanoseconds
        let cancellation = NavigationCancellation()
        return await withTaskCancellationHandler {
            await navigationQueue.perform(fallback: Optional<NavigationSample>.none, budget: 150_000_000) {
                deadline -> NavigationSample? in
                guard !cancellation.cancelled(), AXIsProcessTrusted(), let window = WindowTarget.find(point),
                    NavigationSample.eligible(window, policy: policy),
                    NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid
                else { return nil }
                var events: ChromeEvents?
                if window.chrome {
                    guard !cancellation.cancelled(), ChromeEvents.permission(pid: window.pid, request: false) == 0,
                        let transport = try? ChromeEvents(pid: window.pid, deadline: deadline)
                    else { return nil }
                    events = transport
                }
                return NavigationSample.sample(
                    point, from: window, policy: policy, started: started, events: events,
                    read: { url in
                        Accessibility.navigationHit(
                            point, from: window, expectedURL: url, deadline: deadline, cancelled: cancellation.cancelled
                        )
                    },
                    matches: {
                        NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid
                            && window.matches(point)
                    },
                    now: { DispatchTime.now().uptimeNanoseconds }, cancelled: cancellation.cancelled)
            }
        } onCancel: {
            cancellation.cancel()
        }
    }
}
