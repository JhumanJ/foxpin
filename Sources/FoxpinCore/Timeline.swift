import Foundation

package struct Inspection: Hashable, Sendable {
    package let session: String
    package let marker: UUID
    package let generation: Int
    package let number: Int
}

package struct ImagePair: Sendable {
    package var crop: Data
    package var window: Data?
    package init(crop: Data, window: Data? = nil) {
        self.crop = crop
        self.window = window
    }
}
package struct Snapshot: Sendable {
    package var session: Session
    package var images: [Int: ImagePair]
    package init(_ session: Session, images: [Int: ImagePair] = [:]) {
        self.session = session
        self.images = images
    }
}

/// One instance per take. Publishers hold tickets, never indices in an array of screenshots.
/// Delivery runs on the main actor. Producers do all AX, AE, image and file work off that actor.
@MainActor
package final class Timeline {
    package enum Phase: Equatable { case recording, finalizing, sealed }
    package private(set) var phase: Phase = .recording
    package private(set) var session: Session
    /// Notify the writer without copying or encoding the timeline in the input callback.
    package var changed: (() -> Void)?
    package var checkpoint: Snapshot {
        var safe = session
        // Never journal speculative observations while the target's privacy
        // checks are still in flight. Its number and timing can already survive.
        if !pending.isEmpty {
            let unchecked = Set(pending.map(\.marker))
            for i in safe.markers.indices where unchecked.contains(safe.markers[i].id) {
                let marker = safe.markers[i]
                safe.markers[i] = Marker(number: marker.number, offsetMs: marker.offsetMs, point: nil, id: marker.id)
                safe.markers[i].warnings = [.unknownPrivacy]
            }
        }
        return Snapshot(safe, images: pictures)
    }
    private var next = 1
    private var pending = Set<Inspection>()
    private var pictures = [Int: ImagePair]()
    private var completion: CheckedContinuation<Snapshot?, Never>?
    private var timeout: Task<Void, Never>?
    private let navigation: Bool
    private var frozen = false

    package init(
        engine: Engine, navigation: Bool = false, id: UUID = UUID(), now: Date = Date(),
        dictation: DictationLanguage? = nil, metadata: AppLanguage? = nil
    ) {
        self.session = Session(id: id, engine: engine, now: now)
        session.dictationLanguage = engine == .none ? nil : dictation
        session.metadataLanguage = metadata
        self.navigation = navigation
    }
    package func reserve(point: Point, offset: Int) -> Inspection? {
        guard phase == .recording else { return nil }
        let marker = Marker(number: next, offsetMs: max(0, offset), point: point)
        next += 1
        session.markers.append(marker)
        changed?()
        return ticket(marker, 0)
    }
    private func ticket(_ m: Marker, _ gen: Int) -> Inspection {
        let value = Inspection(session: session.id, marker: m.id, generation: gen, number: m.number)
        pending.insert(value)
        return value
    }
    package func marker(for t: Inspection) -> Marker? {
        guard t.session == session.id else { return nil }
        return session.markers.last(where: { $0.id == t.marker && $0.number == t.number })
    }
    package func invalidateSpeculation(_ t: Inspection) {
        guard phase == .recording, let m = marker(for: t) else { return }
        pending.remove(t)
        pictures.removeValue(forKey: m.number)
        if let index = session.markers.lastIndex(where: { $0.id == m.id }) {
            session.markers[index] = Marker(number: m.number, offsetMs: m.offsetMs, point: m.screenPointPt, id: m.id)
            changed?()
        }
    }
    package func region(_ t: Inspection, box: Box, anchor: Point) -> Inspection? {
        guard phase == .recording, box.valid, let i = session.markers.lastIndex(where: { $0.id == t.marker }),
            t.session == session.id, session.markers[i].kind == .element
        else { return nil }
        invalidateSpeculation(t)
        session.markers[i].kind = .region
        session.markers[i].screenPointPt = anchor
        session.markers[i].regionPt = box
        changed?()
        return ticket(session.markers[i], t.generation + 1)
    }
    @discardableResult
    package func publish(_ t: Inspection, _ result: Marker, images: ImagePair? = nil, finished: Bool) -> Bool {
        guard !frozen, pending.contains(t), t.session == session.id,
            result.id == t.marker, result.number == t.number,
            let i = session.markers.lastIndex(where: { $0.id == t.marker }),
            session.markers[i].kind == result.kind, session.markers[i].offsetMs == result.offsetMs
        else { return false }
        var marker = Sanitizer.marker(result)
        if finished, let images, marker.canHaveImage {
            pictures[t.number] = images
            marker.assets.crop = Assets.path(t.number, full: false)
            marker.assets.window = images.window == nil ? nil : Assets.path(t.number, full: true)
        } else {
            marker.assets = Assets()
        }
        session.markers[i] = marker
        changed?()
        if finished {
            pending.remove(t)
            sealIfReady()
        }
        return true
    }
    @discardableResult
    package func undo() -> Int? {
        guard phase == .recording, let last = session.markers.popLast() else { return nil }
        pending = pending.filter { $0.marker != last.id }
        pictures.removeValue(forKey: last.number)
        changed?()
        return last.number
    }
    /// Keep a click anonymous until a second observation confirms its original target.
    /// Append-only indices distinguish two mouse downs even at the same audio offset.
    @discardableResult
    package func labelClick(_ action: Navigation, at index: Int) -> Bool {
        guard phase == .recording, navigation, session.actions.indices.contains(index),
            action.kind == .click, action.endMs == nil,
            session.actions[index] == Navigation(.click, action.offsetMs)
        else { return false }
        let safe = Navigation.sanitized(action)
        guard safe.app != nil || safe.role != nil else { return false }
        session.actions[index] = safe
        changed?()
        return true
    }
    @discardableResult
    package func action(_ action: Navigation) -> Int? {
        guard phase == .recording, navigation, action.offsetMs >= 0,
            (action.endMs ?? action.offsetMs) >= action.offsetMs
        else { return nil }
        let safe = Navigation.sanitized(action)
        if safe.kind == .page && safe.page == nil { return nil }
        if safe.kind == .modal && !["AXDialog", "AXSheet"].contains(safe.role ?? "") { return nil }
        session.actions.append(safe)
        changed?()
        return session.actions.count - 1
    }

    /// An AX observation can arrive after a later input. Coalesce only after sorting,
    /// so a delayed page or dialog observation can still separate two scrolls.
    private func finishActions() {
        guard !session.actions.isEmpty else { return }
        session.actions.sort { $0.offsetMs < $1.offsetMs }
        var ordered = [Navigation]()
        for action in session.actions {
            let end = action.endMs ?? action.offsetMs
            session.durationMs = max(session.durationMs, end)
            if action.kind == .scroll, let last = ordered.last, last.kind == .scroll,
                last.app == action.app, last.page == action.page,
                action.offsetMs - (last.endMs ?? last.offsetMs) < 550
            {
                ordered[ordered.count - 1].endMs = max(end, last.endMs ?? last.offsetMs)
            } else {
                ordered.append(action)
            }
        }
        session.actions = ordered
    }
    package func seal(durationMs: Int, budgetMs: Int = 1500) async -> Snapshot? {
        guard phase == .recording else { return nil }
        phase = .finalizing
        session.durationMs = max(durationMs, session.markers.map(\.offsetMs).max() ?? 0)
        finishActions()
        return await withCheckedContinuation { continuation in
            completion = continuation
            if !pending.isEmpty {
                // A task group would wait for uncooperative system calls even after cancellation.
                timeout = Task { [weak self] in
                    do { try await Task.sleep(for: .milliseconds(max(0, budgetMs))) } catch { return }
                    self?.sealIfReady(expired: true)
                }
            }
            sealIfReady()
        }
    }
    private func sealIfReady(expired: Bool = false) {
        guard phase == .finalizing, let completion, expired || pending.isEmpty else { return }
        frozen = true
        phase = .sealed
        timeout?.cancel()
        timeout = nil
        let unknown = Set(pending.map(\.marker))
        for i in session.markers.indices where unknown.contains(session.markers[i].id) {
            session.markers[i].warnings.append(.timeout)
        }
        session.markers.sort { ($0.offsetMs, $0.sequence) < ($1.offsetMs, $1.sequence) }
        pending.removeAll()
        self.completion = nil
        completion.resume(returning: Snapshot(session, images: pictures))
    }
}
