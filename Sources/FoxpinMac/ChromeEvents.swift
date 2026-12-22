import AppKit
import Carbon
import FoxpinCore

/// Codes come from the installed Chrome scripting dictionary. Use a PID-targeted event,
/// never a launch-capable bundle URL, shell command, or AppleScript interpolating page text.
struct ChromeEvents {
    typealias Descriptor = NSAppleEventDescriptor
    static let bundleID = "com.google.Chrome"
    private let target: Descriptor
    private let deadline: UInt64

    init(pid: pid_t, deadline: UInt64) throws {
        guard pid > 0, let app = NSRunningApplication(processIdentifier: pid),
            !app.isTerminated, app.bundleIdentifier == Self.bundleID
        else { throw Reason.targetChanged }
        self.target = Descriptor(processIdentifier: pid)
        self.deadline = deadline
    }
    #if DEBUG
        // The integration fixture can target this process only.
        init(loopbackDeadline: UInt64) {
            target = Descriptor(processIdentifier: getpid())
            deadline = loopbackDeadline
        }
    #endif
    static func permission(pid: pid_t, request: Bool) -> OSStatus {
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == bundleID else {
            return OSStatus(procNotFound)
        }
        let target = Descriptor(processIdentifier: pid)
        return AEDeterminePermissionToAutomateTarget(
            target.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), request)
    }
    static func code(_ string: String) -> OSType {
        precondition(string.utf8.count == 4)
        return string.utf8.reduce(OSType(0)) { ($0 << 8) | OSType($1) }
    }
    static func object(_ kind: String, _ form: String, _ selector: Descriptor, in container: Descriptor? = nil) throws
        -> Descriptor
    {
        let rec = Descriptor.record()
        rec.setDescriptor(Descriptor(typeCode: code(kind)), forKeyword: code("want"))
        rec.setDescriptor(Descriptor(enumCode: code(form)), forKeyword: code("form"))
        rec.setDescriptor(selector, forKeyword: code("seld"))
        rec.setDescriptor(container ?? .null(), forKeyword: code("from"))
        guard let obj = rec.coerce(toDescriptorType: code("obj ")) else { throw Reason.unavailable }
        return obj
    }
    private func property(_ name: String, _ container: Descriptor) throws -> Descriptor {
        try Self.object("prop", "prop", Descriptor(typeCode: Self.code(name)), in: container)
    }
    private func send(_ object: Descriptor, javascript: String? = nil) throws -> Descriptor {
        let code = Self.code
        let now = DispatchTime.now().uptimeNanoseconds
        guard deadline > now + 15_000_000 else { throw Reason.timeout }
        let event = Descriptor(
            eventClass: code(javascript == nil ? "core" : "CrSu"),
            eventID: code(javascript == nil ? "getd" : "ExJa"), targetDescriptor: target,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(object, forKeyword: code("----"))
        if let javascript { event.setParam(Descriptor(string: javascript), forKeyword: code("JvSc")) }
        let seconds = min(javascript == nil ? 0.13 : 0.24, Double(deadline - now) / 1e9)
        let reply: Descriptor
        do {
            reply = try event.sendEvent(options: [.waitForReply, .neverInteract, .dontRecord], timeout: seconds)
        } catch { throw Self.failure(Int32(clamping: (error as NSError).code)) }
        return try Self.decodeReply(reply, javascript: javascript != nil)
    }

    static func decodeReply(_ reply: Descriptor, javascript: Bool) throws -> Descriptor {
        if let status = reply.paramDescriptor(forKeyword: code("errn"))?.int32Value, status != 0 {
            // Chromium's error_applescript.h assigns 12 to kJavaScriptUnsupported.
            // Only a reply to ExJa can confirm this setting, never a transport error.
            if javascript && status == 12 { throw Reason.jsDisabled }
            throw failure(status)
        }
        guard let result = reply.paramDescriptor(forKeyword: code("----")) else {
            throw javascript ? Reason.invalidResponse : .targetChanged
        }
        return result
    }
    private static func failure(_ status: Int32) -> Reason {
        switch status {
        case -1743, -1744: .permissionDenied
        case -1712: .timeout
        case -1728, -600, -609: .targetChanged
        default: .unavailable
        }
    }
    static func bounds(_ value: Descriptor) throws -> Box {
        if value.descriptorType == code("qdrt"), value.data.count == 8 {
            let coordinates = value.data.withUnsafeBytes { bytes in
                (0..<4).map { Double(bytes.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self)) }
            }
            return Box(coordinates[1], coordinates[0], coordinates[3] - coordinates[1], coordinates[2] - coordinates[0])
        }
        guard value.numberOfItems == 4 else { throw Reason.uncertainGeometry }
        let coordinates = (1...4).compactMap { value.atIndex($0)?.int32Value }.map(Double.init)
        guard coordinates.count == 4 else { throw Reason.uncertainGeometry }
        return Box(coordinates[0], coordinates[1], coordinates[2] - coordinates[0], coordinates[3] - coordinates[1])
    }
    private func window(_ id: String) throws -> Descriptor {
        try Self.object("cwin", "ID  ", Descriptor(string: id))
    }
    private func text(_ key: String, _ of: Descriptor) throws -> String {
        guard let s = try send(property(key, of)).stringValue, !s.isEmpty,
            key == "URL " || s.utf8.count < 8192
        else {
            throw Reason.targetChanged
        }
        return s
    }
    private func windowFrames() throws -> [Box] {
        var all = Self.code("all ")
        guard let ordinal = Descriptor(descriptorType: Self.code("abso"), bytes: &all, length: 4) else {
            throw Reason.unavailable
        }
        let windows = try Self.object("cwin", "indx", ordinal)
        let list = try send(property("pbnd", windows))
        guard list.numberOfItems > 0 else { throw Reason.noWindow }
        guard list.numberOfItems <= 80 else { throw Reason.ambiguousWindow }
        return try (1...list.numberOfItems).map { i -> Box in
            guard let item = list.atIndex(i) else { throw Reason.ambiguousWindow }
            return try Self.bounds(item)
        }
    }

    private func windowID(at index: Int) throws -> String {
        let found = try Self.object("cwin", "indx", Descriptor(int32: Int32(index + 1)))
        return try text("ID  ", found)
    }

    func match(_ box: Box) throws -> TabIdentity {
        let index = try TabIdentity.index(matching: box, among: windowFrames())
        let identity = try current(windowID(at: index))
        guard identity.bounds.matches(box, tolerance: 4) else { throw Reason.targetChanged }
        return identity
    }

    // One Chrome window can own several layer-zero surfaces (tab strip, toolbar,
    // pop-up and content). Chrome decides which window is first. CG only confirms
    // that this frame exists, including on another Space. Never try another tab.
    static func diagnosticWindow(ordered: [Box], surfaces: [Box]) throws -> Box {
        guard let front = ordered.first, front.valid,
            surfaces.contains(where: { $0.matches(front, tolerance: 4) })
        else { throw Reason.noWindow }
        return front
    }
    func frontmost(surfaces: [Box]) throws -> TabIdentity {
        let frame = try Self.diagnosticWindow(ordered: windowFrames(), surfaces: surfaces)
        let identity = try current(windowID(at: 0))
        guard identity.bounds.matches(frame, tolerance: 4),
            try windowID(at: 0) == identity.window
        else { throw Reason.targetChanged }
        return identity
    }
    func verifyFrontmost(_ tab: TabIdentity) throws {
        guard try windowID(at: 0) == tab.window else { throw Reason.targetChanged }
        try tab.verify(against: current(tab.window))
    }
    func current(_ windowID: String) throws -> TabIdentity {
        let win = try window(windowID)
        let mode = try text("mode", win)
        guard mode == "normal" else { throw mode == "incognito" ? Reason.privateWindow : .unknownPrivacy }
        let frame = try Self.bounds(send(property("pbnd", win)))
        let active = try property("acTa", win)
        let tabID = try text("ID  ", active)
        let address = try text("URL ", active)
        guard try text("ID  ", active) == tabID else { throw Reason.targetChanged }
        return TabIdentity(window: windowID, tab: tabID, bounds: frame, url: address, mode: mode)
    }
    func execute(_ program: String, tab: TabIdentity) throws -> Data {
        let object = try Self.object("CrTb", "ID  ", Descriptor(string: tab.tab), in: window(tab.window))
        let response = try send(object, javascript: program)
        guard response.data.count <= 131_072, let string = response.stringValue, string.utf8.count <= 32768
        else { throw Reason.invalidResponse }
        return Data(string.utf8)
    }
}
