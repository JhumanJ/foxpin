import AppKit
import FoxpinCore

/// The event source is attached only to the main run loop. No AX, file access, screen work
/// or networking runs in this callback. The consumer must only reserve IDs and schedule work.
@MainActor package final class PointerListener {
    package enum Input {
        case begin(Point, UInt64)
        case drag(Box)
        case end(Box?)
        case cancelGesture, suspended
        case click(Point, UInt64)
        case scroll(UInt64)
    }
    package var receive: ((Input) -> Void)?
    package var holdingRecord = false
    package var recordModifiers: ShortcutModifiers = [.control, .option]
    package var excludedFrames: [CGRect] = []
    package var statusFrame: CGRect?
    package func excludes(_ point: CGPoint) -> Bool {
        statusFrame?.contains(point) == true || excludedFrames.contains { $0.contains(point) }
    }

    package var trackingRecordingMenu = false
    private var gate = GestureGate()
    private var pointing: ShortcutModifiers = .option
    private var navigation = false
    private var active = false
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var lastScroll: UInt64 = 0

    #if DEBUG
        /// The native test instruments only its own throwaway fixture process.
        package var fixturePID: pid_t?
    #endif
    package init() {}
    package var enabled: Bool {
        guard active, let port, CFMachPortIsValid(port) else { return false }
        return CGEvent.tapIsEnabled(tap: port)
    }
    package var isDragging: Bool { gate.dragging }
    package var isArmed: Bool { gate.armedRegion }
    package var selectingRegion: Bool { gate.selectingRegion }
    package func start(pointing: ShortcutModifiers, navigation: Bool) -> Bool {
        // A disabled or revoked tap can miss the final up. Do not stay stuck in
        // drain mode on the next take if the physical button has already been released.
        if gate.draining && !CGEventSource.buttonState(.combinedSessionState, button: .left) {
            _ = gate.release(at: Point(0, 0))
        }
        guard !gate.ownsStream, AXIsProcessTrusted() else { return false }
        detach()
        guard !pointing.isEmpty else { return false }
        self.pointing = pointing
        self.navigation = navigation
        lastScroll = 0
        var types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .leftMouseDragged]
        if navigation { types.append(.scrollWheel) }
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let object = Unmanaged<PointerListener>.fromOpaque(userInfo).takeUnretainedValue()
            let handled = MainActor.assumeIsolated { object.handle(type, event) }
            return handled ? nil : Unmanaged.passUnretained(event)
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        func createPort() -> CFMachPort? {
            #if DEBUG
                if let fixturePID {
                    return CGEvent.tapCreateForPid(
                        pid: fixturePID, place: .headInsertEventTap, options: .defaultTap,
                        eventsOfInterest: mask, callback: callback, userInfo: context)
                }
            #endif
            return CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: mask, callback: callback, userInfo: context)
        }
        guard let tap = createPort() else { return false }
        port = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        guard let source else {
            detach()
            return false
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        active = true
        guard enabled else {
            detach()
            return false
        }
        return true
    }
    package func arm() { if enabled { gate.armRegion() } }
    @discardableResult
    package func cancelGesture() -> Bool {
        guard gate.cancel() == .cancelled else { return false }
        receive?(.cancelGesture)
        return true
    }
    package func stop() {
        active = false
        let event = gate.stop()
        forward(event, time: 0)
        if !gate.ownsStream { detach() }
    }
    package func check() {
        if active && !enabled { suspend() }
    }
    private func suspend() {
        let wasRecording = active
        active = false
        // A tap failure is not an explicit user undo. Keep any already reserved hit.
        forward(gate.stop(), time: 0)
        if gate.draining, let port, CFMachPortIsValid(port) {
            CGEvent.tapEnable(tap: port, enable: true)
        } else {
            detach()
        }
        if wasRecording { receive?(.suspended) }
    }
    private func detach() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        source = nil
        port = nil
        active = false
    }
    private func forward(_ result: GestureGate.Effect, time: UInt64) {
        switch result {
        case .begin(let point): receive?(.begin(point, time))
        case .dragging(let box): receive?(.drag(box))
        case .end(let box): receive?(.end(box))
        case .cancelled: receive?(.cancelGesture)
        case .pass, .swallow: break
        }
    }
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            suspend()
            return false
        }
        let point = Point(event.location)
        let result: GestureGate.Effect
        switch type {
        case .leftMouseDown:
            guard active else { return false }
            if trackingRecordingMenu || excludes(event.location) { return false }
            let flags = event.flags
            var modifiers: ShortcutModifiers = []
            if flags.contains(.maskAlternate) { modifiers.insert(.option) }
            if flags.contains(.maskControl) { modifiers.insert(.control) }
            if flags.contains(.maskShift) { modifiers.insert(.shift) }
            if flags.contains(.maskCommand) { modifiers.insert(.command) }
            result = gate.start(
                at: point, modifiers: modifiers, pointing: pointing,
                heldRecord: holdingRecord ? recordModifiers : [])
            if result == .pass && navigation { receive?(.click(point, event.timestamp)) }
        case .leftMouseDragged: result = gate.move(to: point)
        case .leftMouseUp:
            result = gate.release(at: point)
            if !active { DispatchQueue.main.async { [weak self] in if self?.active == false { self?.detach() } } }
        case .scrollWheel:
            if active && navigation && !trackingRecordingMenu && !excludes(event.location)
                && event.timestamp > lastScroll + 90_000_000
            {
                lastScroll = event.timestamp
                receive?(.scroll(event.timestamp))
            }
            return false
        default: return false
        }
        forward(result, time: event.timestamp)
        return result.consumed
    }
}
