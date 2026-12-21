import Foundation

/// A consumed down owns the whole stream, even after Escape, Stop or a modifier release.
package struct GestureGate {
    package enum Effect: Equatable {
        case pass, swallow
        case begin(Point)
        case dragging(Box)
        case end(Box?)
        case cancelled
        package var consumed: Bool { self != .pass }
    }
    package private(set) var down: Point?
    package private(set) var dragging = false
    package private(set) var armedRegion = false
    package private(set) var draining = false
    private var forced = false
    private var current: Point?
    package init() {}
    package var ownsStream: Bool { down != nil || draining }
    package var selectingRegion: Bool { armedRegion || forced || dragging }
    package mutating func armRegion() { if !ownsStream { armedRegion = true } }
    package mutating func start(
        at point: Point, modifiers: ShortcutModifiers, pointing: ShortcutModifiers, heldRecord: ShortcutModifiers = []
    ) -> Effect {
        guard !draining, down == nil else { return .swallow }
        // A held recording shortcut may add its exact modifiers to the pointing gesture.
        // Never subtract a required modifier or ignore an unrelated one.
        guard !pointing.isEmpty, armedRegion || modifiers == pointing || modifiers == pointing.union(heldRecord)
        else { return .pass }
        forced = armedRegion
        armedRegion = false
        down = point
        current = point
        dragging = false
        return .begin(point)
    }
    package mutating func move(to point: Point) -> Effect {
        guard let down else { return draining ? .swallow : .pass }
        current = point
        if down.distance(to: point) > 6 { dragging = true }
        return dragging ? .dragging(Box(from: down, to: point)) : .swallow
    }
    package mutating func release(at point: Point) -> Effect {
        if draining {
            draining = false
            return .swallow
        }
        guard let down else { return .pass }
        _ = move(to: point)
        defer {
            self.down = nil
            current = nil
            dragging = false
            forced = false
        }
        if forced && !dragging { return .cancelled }
        return .end(dragging ? Box(from: down, to: point) : nil)
    }
    package mutating func stop() -> Effect {
        armedRegion = false
        guard let current else { return .pass }
        // A stop commits even a short, unfinished region as a point.
        forced = false
        let effect = release(at: current)
        draining = true
        return effect
    }
    package mutating func cancel() -> Effect {
        guard down != nil || armedRegion else { return .pass }
        draining = draining || down != nil
        down = nil
        current = nil
        dragging = false
        forced = false
        armedRegion = false
        return .cancelled
    }
}

/// Host times and CG event timestamps use mach_absolute_time (nanoseconds after conversion).
/// Re-anchor each buffer to the number of samples already stored, including device changes.
package struct RecordingClock: Sendable {
    package var start: UInt64
    package var hasMicrophone: Bool
    private var anchor: (nanos: UInt64, samples: Int)?
    package init(start: UInt64, microphone: Bool) {
        self.start = start
        hasMicrophone = microphone
    }
    package mutating func record(bufferStart: UInt64, previousSamples: Int) { anchor = (bufferStart, previousSamples) }
    package func offset(at event: UInt64) -> Int {
        let elapsed = max(0, Double(event) - Double(start))
        guard hasMicrophone else { return Int(elapsed / 1e6) }
        guard let anchor else { return 0 }
        let fromBuffer = (Double(event) - Double(anchor.nanos)) / 1e6
        return max(0, Int((Double(anchor.samples) / 16 + min(fromBuffer, 150)).rounded()))
    }
}

package struct RecordKey {
    private var pressed: UInt64?
    package private(set) var holding = false
    package init() {}
    package enum Effect { case start, stop, ignore }
    package mutating func press(_ time: UInt64, recording: Bool) -> Effect {
        guard pressed == nil else { return .ignore }
        pressed = time
        holding = !recording
        return recording ? .stop : .start
    }
    package mutating func release(_ time: UInt64) -> Effect {
        defer {
            pressed = nil
            holding = false
        }
        guard let pressed, holding, time >= pressed, time - pressed >= 420_000_000 else { return .ignore }
        return .stop
    }
}
