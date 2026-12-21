import AppKit

/// Only explicitly registered recording UI is special. Looking through the
/// pill would turn one of its commands into a marker on an unrelated window.
package final class RecordingSurface: Sendable {
    enum Behavior { case overlay, pill }
    private final class Registry: @unchecked Sendable {
        let lock = NSLock()
        var entries: [CGWindowID: (UUID, Behavior)] = [:]
    }
    private static let registry = Registry()
    private let id: CGWindowID
    private let token = UUID()

    package init?(windowNumber: Int, interactive: Bool) {
        guard let id = CGWindowID(exactly: windowNumber), id != kCGNullWindowID else { return nil }
        self.id = id
        Self.registry.lock.withLock {
            Self.registry.entries[id] = (token, interactive ? .pill : .overlay)
        }
    }

    deinit {
        // WindowServer can still include the panel for a few frames after orderOut.
        // Keep only its number until that transition has completed. Never remove
        // a newer registration for a reused window number.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(350)) { [id, token] in
            Self.registry.lock.withLock {
                if Self.registry.entries[id]?.0 == token { Self.registry.entries[id] = nil }
            }
        }
    }

    static func behavior(of id: CGWindowID) -> Behavior? {
        registry.lock.withLock { registry.entries[id]?.1 }
    }
}
