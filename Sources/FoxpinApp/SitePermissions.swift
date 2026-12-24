import AppKit
import FoxpinCore
import FoxpinMac
import SwiftUI

extension Studio {
    func updateSiteOffer(_ origin: String?, marker: Marker) {
        guard phase.live, timeline?.session.markers.last?.id == marker.id else { return }
        guard let origin, marker.warnings.contains(.originDenied), !marker.protected,
            !marker.warnings.contains(.targetChanged), canOfferSite(origin)
        else {
            if marker.web != nil || marker.warnings.contains(.originDenied) { pendingOrigin = nil }
            return
        }
        if pendingOrigin != origin { pendingOrigin = origin }
    }

    func canOfferSite(_ origin: String) -> Bool {
        guard !installing, !phase.busy || phase.live, !deferredOrigins.contains(origin),
            Privacy.origin(origin) == origin, let host = URL(string: origin)?.host
        else { return false }
        func eligible(_ policy: Policy) -> Bool {
            policy.chrome && !policy.excludedApps.contains("com.google.chrome")
                && !policy.excludedApps.contains("google chrome") && !policy.excludes(host)
                && !policy.permits(origin)
        }
        return eligible(preferences.policy(once: once)) && (!phase.live || eligible(activePolicy))
    }
}

/// Both menus bind actions to the exact offer that was displayed. A changed
/// origin or a new take invalidates even a menu still being tracked by AppKit.
@MainActor final class SiteOffer: NSObject {
    let origin: String
    private weak var studio: Studio?
    private weak var popup: NSMenu?

    init(origin: String, studio: Studio) {
        self.origin = origin
        self.studio = studio
    }

    private var current: Studio? {
        guard let studio, studio.hud.siteOffer === self, studio.canOfferSite(origin) else { return nil }
        return studio
    }

    func addChoices(to menu: NSMenu) {
        guard let studio = current else { return }
        // Never elide the port or the end of a long host when asking for consent.
        var rest = origin[...]
        while !rest.isEmpty {
            let line = rest.prefix(60)
            let item = menu.addItem(withTitle: String(line), action: nil, keyEquivalent: "")
            item.isEnabled = false
            rest = rest.dropFirst(line.count)
        }
        func choice(_ name: String, _ symbol: String, _ selector: Selector) {
            let item = menu.addItem(withTitle: name, action: selector, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.target = self
            item.representedObject = self
        }
        choice(localizedText("Autoriser pour la prise"), "clock", #selector(allowOnce))
        choice(localizedText("Toujours autoriser ce site"), "checkmark.circle", #selector(allowAlways))
        if studio.phase.live { choice(localizedText("Plus tard"), "xmark", #selector(deferSite)) }
    }

    func show(above frame: CGRect) {
        guard let studio = current, studio.phase.live else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        addChoices(to: menu)
        popup = menu
        studio.navigation.invalidate()
        studio.pointer.trackingRecordingMenu = true
        defer { studio.pointer.trackingRecordingMenu = false }
        // The panel remains non-activating. The input tap, microphone and backup
        // continue while AppKit tracks the menu in the common run-loop modes.
        let origin = NSPoint(x: frame.midX - menu.size.width / 2, y: frame.maxY + menu.size.height)
        menu.popUp(positioning: nil, at: origin, in: nil)
    }
    func close() { popup?.cancelTrackingWithoutAnimation() }

    @objc func allowOnce() { current?.authorize(origin, always: false) }
    @objc func allowAlways() { current?.authorize(origin, always: true) }
    @objc func deferSite() {
        guard let studio = current, studio.phase.live else { return }
        studio.deferredOrigins.insert(origin)
        studio.pendingOrigin = nil
        studio.hud.caption = studio.readyHint
    }
}

/// Owned by Studio for the entire launch. Rendering settings only observes the images.
@MainActor final class SiteIcons: ObservableObject {
    typealias Fetch = @MainActor (SiteIcon) async throws -> Data
    @Published private(set) var images: [String: NSImage] = [:]
    private let fetch: Fetch?
    private var started = false
    private var permanent = Set<String>()
    private var allowed = Set<String>()
    private var pending = Set<String>()
    private var attempted = Set<String>()
    private var requests: [String: Task<Void, Never>] = [:]
    var isIdle: Bool { pending.isEmpty && requests.isEmpty }

    init(fetch: Fetch? = nil) {
        self.fetch = fetch
    }

    func start(studio: Studio) {
        guard !started, studio.settingsAvailable else { return }
        // Check and preview paths normally bypass Studio.launch. They may exercise this
        // model with an injected fetch, but must never start the real transport.
        if fetch == nil {
            #if DEBUG
                guard !studio.fixedPreviewPermissions, studio.pointer.fixturePID == nil else { return }
            #endif
            let environment = ProcessInfo.processInfo.environment
            guard environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1", environment["XCTestConfigurationFilePath"] == nil,
                !CommandLine.arguments.dropFirst().contains(where: {
                    $0.hasPrefix("--check-") || $0.hasPrefix("--test-") || $0.hasSuffix("-check")
                        || $0 == "--native-target"
                })
            else { return }
        }
        started = true
        synchronize(studio: studio)
    }

    private func permits(_ origin: String, policy: Policy) -> Bool {
        !policy.excludedApps.contains("com.google.chrome") && !policy.excludedApps.contains("google chrome")
            && policy.permits(origin)
    }

    func synchronize(studio: Studio) {
        guard started else { return }
        let current = Set(studio.preferences.origins)
        for origin in permanent.subtracting(current) {
            SiteIcon(origin: origin, root: studio.archive.root)?.remove()
        }
        permanent = current

        // The general permission for development sites never generates a request by itself.
        let policy = studio.preferences.policy(once: studio.once)
        let next = current.union(studio.once).filter { permits($0, policy: policy) }
        for origin in allowed.subtracting(next) {
            requests[origin]?.cancel()
            pending.remove(origin)
            images[origin] = nil
        }
        pending.formUnion(next.subtracting(allowed))
        allowed = next
        schedule(studio: studio)
    }

    private func schedule(studio: Studio) {
        // Keep cancelled jobs in the limit until they actually return.
        while started, requests.count < 3, let origin = pending.first(where: { requests[$0] == nil }) {
            pending.remove(origin)
            guard let icon = SiteIcon(origin: origin, root: studio.archive.root) else { continue }
            requests[origin] = Task(priority: .utility) { [weak self, weak studio] in
                guard let self, let studio else { return }
                await load(icon, origin: origin, studio: studio)
                requests[origin] = nil
                schedule(studio: studio)
            }
        }
    }

    private func load(_ icon: SiteIcon, origin: String, studio: Studio) async {
        func authorized() -> Bool {
            started && !Task.isCancelled && allowed.contains(origin)
                && (studio.preferences.origins.contains(origin) || studio.once.contains(origin))
                && permits(origin, policy: studio.preferences.policy(once: studio.once))
        }
        guard authorized() else { return }
        let persistent = studio.preferences.origins.contains(origin)
        if persistent {
            let cached = await Task.detached(priority: .utility) { icon.cached() }.value
            guard authorized() else { return }
            if let cached, let image = NSImage(data: cached) {
                images[origin] = image
                return
            }
        }

        // Keep only a digest for the per-launch attempt limit after a grant is withdrawn.
        guard attempted.insert(Data(origin.utf8).digest).inserted else { return }
        let data: Data
        do {
            if let fetch {
                data = try await fetch(icon)
            } else {
                data = try await icon.download()
            }
        } catch { return }
        guard authorized(), let image = NSImage(data: data) else { return }
        if persistent && studio.preferences.origins.contains(origin) { try? icon.save(data) }
        images[origin] = image
    }

    func revoke(_ origin: String, studio: Studio) {
        studio.once.remove(origin)
        studio.preferences.origins.removeAll { $0 == origin }
        studio.activePolicy.origins.remove(origin)
        if studio.report.origin == origin { studio.report = ChromeReport() }
    }

    func stop() {
        started = false
        for request in requests.values { request.cancel() }
        pending.removeAll()
        permanent.removeAll()
        allowed.removeAll()
        images.removeAll()
    }
}

struct SitePermissions: View {
    @ObservedObject var studio: Studio
    @ObservedObject var icons: SiteIcons
    var body: some View {
        LabelTitle(localizedText("Autorisations de sites"))
        Card {
            let origins = Set(studio.preferences.origins).union(studio.once).sorted()
            ForEach(origins, id: \.self) { origin in
                if origin != origins.first { Rule() }
                HStack(spacing: 13) {
                    avatar(origin).frame(width: 26, height: 26).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: origin).font(.system(size: 13.5, weight: .semibold))
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        Text(
                            studio.preferences.origins.contains(origin)
                                ? localizedText("Permanent") : localizedText("Cette prise")
                        )
                        .font(.system(size: 12)).foregroundStyle(Color.muted)
                    }
                    Spacer(minLength: 8)
                    Button(localizedText("Retirer")) { icons.revoke(origin, studio: studio) }
                }.padding(.horizontal, 16).padding(.vertical, 14)
            }
        }
    }

    @ViewBuilder private func avatar(_ origin: String) -> some View {
        if let image = icons.images[origin] {
            Image(nsImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 5))
        } else {
            let host = URL(string: origin)?.host ?? ""
            let letter = (host.hasPrefix("www.") ? host.dropFirst(4) : host[...]).prefix(1).uppercased()
            let palette: [Color] = [.rust, .indigo, .teal, .blue, .purple]
            let color = palette[origin.utf8.reduce(0) { ($0 * 31 + Int($1)) % palette.count }]
            ZStack {
                RoundedRectangle(cornerRadius: 7).fill(color.opacity(0.13))
                Text(verbatim: letter.isEmpty ? "?" : letter)
                    .font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(color)
            }
        }
    }
}
