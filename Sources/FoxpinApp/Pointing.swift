import AppKit
import FoxpinCore
import FoxpinMac

/// One ephemeral witness for the current take. Neither cursor positions nor
/// samples are added to the timeline without a verified action.
struct NavigationWatch {
    struct Click: Sendable {
        let before: NavigationSample
        let index: Int
        let offset: Int
        let stamp: UInt64
        let point: Point
    }

    var task: Task<Void, Never>?
    var prior: NavigationSample?
    var click: Click?
    var lastPoint: Point?
    var pollAfter: UInt64 = 0

    mutating func invalidate() {
        // Keep the worker slot occupied until the cancelled operation returns.
        // Rapid input cannot start an unbounded queue of AX requests.
        task?.cancel()
        prior = nil
        click = nil
        lastPoint = nil
    }
}

extension Studio {
    // Called in the tap. Reserve now, schedule all observable changes after the callback returns.
    func receive(_ input: PointerListener.Input) {
        guard let timeline, phase.live else { return }
        switch input {
        case .begin(let point, let stamp):
            navigation.invalidate()
            guard let t = timeline.reserve(point: point, offset: offset(stamp)) else { return }
            let window = WindowAnchor(point, stamp: stamp)
            current = t
            anchor = point
            pinnedWindow = window
            dragStarted = false
            schedule(t, in: window)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.phase.live, self.timeline?.marker(for: t) != nil else { return }
                self.hud.count = timeline.session.markers.count
                guard self.hud.pointing, timeline.session.markers.last?.id == t.marker,
                    timeline.marker(for: t)?.app == nil
                else { return }
                self.transient?.cancel()
                self.hud.caption = "#\(t.number) · " + localizedText("Identification…")
                self.hud.lastMarker = self.hud.caption
                if !self.pointer.isDragging { self.overlay.pulse(point) }
            }
        case .drag(let rect):
            if let t = current, !dragStarted {
                dragStarted = true
                enrichments.removeValue(forKey: t)?.cancel()
                timeline.invalidateSpeculation(t)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.phase.live, self.pointer.isDragging else { return }
                self.overlay.region(rect)
            }
        case .end(let region):
            defer {
                current = nil
                anchor = nil
                pinnedWindow = nil
                dragStarted = false
            }
            guard let ticket = current, let point = anchor, let pinnedWindow else { return }
            if let region {
                enrichments.removeValue(forKey: ticket)?.cancel()
                if let t = timeline.region(ticket, box: region, anchor: point) {
                    schedule(t, in: pinnedWindow)
                    DispatchQueue.main.async { [weak self] in self?.overlay.hideRegion() }
                }
            }
        case .cancelGesture:
            if let t = current {
                enrichments.removeValue(forKey: t)?.cancel()
                if timeline.session.markers.last?.id == t.marker { timeline.undo() }
            }
            current = nil
            anchor = nil
            pinnedWindow = nil
            dragStarted = false
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.overlay.clear()
                if self.phase.live {
                    self.hud.count = timeline.session.markers.count
                    self.hud.lastMarker = timeline.session.markers.last.map { self.markerHint($0) }
                    self.hud.caption = self.readyHint
                }
            }
        case .suspended:
            navigation.invalidate()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.phase.live, self.timeline === timeline, !self.pointer.enabled else { return }
                self.transient?.cancel()
                self.pointingSuspended()
                self.announce?(self.hud.caption)
                self.statusChanged?()
            }
        case .scroll(let stamp):
            navigation.invalidate()
            timeline.action(Navigation(.scroll, offset(stamp)))
        case .click(let point, let stamp):
            let time = offset(stamp)
            let before = navigation.prior
            navigation.invalidate()
            guard let index = timeline.action(Navigation(.click, time)), let before,
                before.stamp < stamp, stamp - before.stamp <= 400_000_000
            else { return }
            navigation.click = .init(before: before, index: index, offset: time, stamp: stamp, point: point)
            // Return the ordinary click to the target application immediately.
            DispatchQueue.main.async { [weak self, weak timeline] in
                guard let self, let timeline, self.timeline === timeline, self.navigation.click?.index == index else {
                    return
                }
                self.sampleNavigation()
            }
        }
    }

    private func schedule(_ ticket: Inspection, in window: WindowAnchor) {
        guard let marker = timeline?.marker(for: ticket) else { return }
        let policy = activePolicy
        let publish: @Sendable (Observation, Bool) async -> Void = { [weak self] result, final in
            await self?.received(result, ticket: ticket, final: final)
        }
        #if DEBUG
            let provider = ContextProvider(expectedPID: pointer.fixturePID, anchor: window)
        #else
            let provider = ContextProvider(anchor: window)
        #endif
        enrichments[ticket] = Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return }
            let result = await provider.inspect(marker, policy: policy, at: window.date) {
                partial in
                if !Task.isCancelled { await publish(partial, false) }
            }
            if !Task.isCancelled { await publish(result, true) }
        }
    }
    private func received(_ result: Observation, ticket: Inspection, final: Bool) {
        if final { enrichments[ticket] = nil }
        let allowedImage = activePolicy.images == .off ? nil : result.images
        guard let timeline, timeline.publish(ticket, result.marker, images: allowedImage, finished: final),
            phase.live
        else { return }
        guard timeline.session.markers.last?.id == ticket.marker else { return }
        let m = result.marker
        if final { updateSiteOffer(result.offeredOrigin, marker: m) }
        guard hud.pointing, !pointer.isDragging else { return }
        let hint = markerHint(m, offeredOrigin: result.offeredOrigin)
        hud.lastMarker = hint
        hud.count = timeline.session.markers.count
        transient?.cancel()
        hud.caption = hint
        if final { announce?(hint) }
        transient = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2.4)) } catch { return }
            guard let self, self.phase.live else { return }
            self.hud.caption = self.readyHint
        }
        if let box = result.highlight, !m.protected, !m.warnings.contains(.targetChanged) {
            overlay.highlight(box, marker: m)
        }
    }
    private func markerHint(_ m: Marker, offeredOrigin: String? = nil) -> String {
        var hint = "#\(m.number) · \(m.shortLabel)"
        if let page = m.web, let title = page.componentTitle {
            let file =
                (page.components ?? []).isEmpty
                && (page.vueStyles != nil || page.template != nil || page.ancestorAnnotation != nil)
            hint += " · " + (file ? localizedText("Fichier") + " " : "") + title
        } else if let annotation = m.web?.sourceAnnotations?.first {
            hint += " · " + annotation.label
        } else if m.web != nil {
            hint += " · DOM"
        } else if let origin = offeredOrigin, pendingOrigin == origin {
            hint = "#\(m.number) · " + Reason.originDenied.message
        } else if m.ax != nil {
            hint +=
                m.warnings.contains(.devToolsDisconnected) || m.warnings.contains(.permissionDenied)
                ? " · " + localizedText("Chrome indisponible, AX utilisé") : " · AX"
        }
        return hint
    }
    func undo() {
        guard phase.live, let timeline else { return }
        if pointer.cancelGesture() { return }
        guard let marker = timeline.session.markers.last, let number = timeline.undo() else { return }
        for ticket in Array(enrichments.keys) where ticket.marker == marker.id {
            enrichments.removeValue(forKey: ticket)?.cancel()
        }
        overlay.clear()
        transient?.cancel()
        hud.count = timeline.session.markers.count
        hud.lastMarker = timeline.session.markers.last.map { markerHint($0) }
        hud.caption = localizedText("Repère #%lld annulé", number)
        announce?(hud.caption)
    }
    func observeApps() {
        guard let timeline, activePolicy.navigation else { return }
        let center = NSWorkspace.shared.notificationCenter
        let activated = NSWorkspace.didActivateApplicationNotification
        for event in [activated, NSWorkspace.didDeactivateApplicationNotification] {
            let observer = center.addObserver(forName: event, object: nil, queue: .main) {
                [weak self, weak timeline] notification in
                MainActor.assumeIsolated {
                    guard let self, let timeline, self.phase.live, self.timeline === timeline else { return }
                    self.navigation.invalidate()
                    guard event == activated,
                        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                        app.processIdentifier != getpid()
                    else { return }
                    #if DEBUG
                        if let fixture = self.pointer.fixturePID, fixture != app.processIdentifier { return }
                    #endif
                    self.overlay.clearHighlight()
                    let name = self.navigationExcluded(app) ? nil : Privacy.clean(app.localizedName, limit: 80)
                    timeline.action(Navigation(.switchApp, self.offset(self.now), app: name))
                }
            }
            appObservers.append(observer)
        }
    }

    private func navigationExcluded(_ app: NSRunningApplication) -> Bool {
        let excluded = activePolicy.excludedApps
        return app.processIdentifier == getpid() || excluded.contains((app.bundleIdentifier ?? "").lowercased())
            || excluded.contains((app.localizedName ?? "").lowercased())
    }

    /// Called by the 80 ms UI ticker, never by the event tap. Check only a
    /// stationary pointer, at most five times per second plus click verification.
    func sampleNavigation() {
        guard let timeline, phase.live, activePolicy.navigation, pointer.enabled, navigation.task == nil,
            current == nil, !pointer.selectingRegion, !pointer.isArmed, !pointer.trackingRecordingMenu
        else { return }
        let stamp = now
        let click = navigation.click
        guard let location = CGEvent(source: nil)?.location, !pointer.excludes(location)
        else {
            navigation.invalidate()
            return
        }
        let cursor = Point(location)
        if let click {
            guard stamp >= click.stamp, stamp - click.stamp <= 125_000_000,
                cursor.distance(to: click.point) <= 2
            else {
                navigation.invalidate()
                return
            }
        } else {
            let steady = navigation.lastPoint.map { $0.distance(to: cursor) <= 2 } ?? false
            navigation.lastPoint = cursor
            guard steady else {
                navigation.prior = nil
                return
            }
            guard stamp >= navigation.pollAfter else { return }
        }
        guard let app = NSWorkspace.shared.frontmostApplication, !navigationExcluded(app) else {
            navigation.invalidate()
            return
        }
        #if DEBUG
            if let fixture = pointer.fixturePID, fixture != app.processIdentifier {
                navigation.invalidate()
                return
            }
        #endif
        navigation.click = nil
        navigation.pollAfter = stamp + 200_000_000
        let policy = activePolicy
        let point = click?.point ?? cursor
        navigation.task = Task.detached(priority: .utility) { [weak self, weak timeline] in
            guard let timeline else { return }
            let sample = Task.isCancelled ? nil : await ContextProvider.navigationSample(point: point, policy: policy)
            await self?.receiveNavigation(sample, click: click, in: timeline)
        }
    }

    private func receiveNavigation(_ sample: NavigationSample?, click: NavigationWatch.Click?, in timeline: Timeline) {
        guard self.timeline === timeline, phase.live else { return }
        navigation.task = nil
        if Task.isCancelled {
            if navigation.click != nil { sampleNavigation() }
            return
        }
        guard let sample, sample.stamp >= started, sample.stamp <= now, pointer.enabled else {
            navigation.invalidate()
            return
        }
        let before = click?.before ?? navigation.prior
        navigation.prior = sample
        navigation.lastPoint = sample.point
        guard let before, sample.stamp > before.stamp else { return }
        if let click,
            let verified = before.click(
                verifiedBy: sample, at: click.point, stamp: click.stamp, offset: click.offset)
        {
            timeline.labelClick(verified, at: click.index)
        }
        for action in sample.transitions(from: before, offset: offset(sample.stamp)) {
            timeline.action(action)
        }
    }
}
