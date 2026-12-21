import AppKit
import FoxpinCore

/// The icon is a preview only. System Settings receives one local application URL.
@MainActor package final class PermissionDragIcon: NSView, NSDraggingSource {
    package var onAccessibleAction: (() -> Void)?
    private let application: URL?
    private let icon: NSImage?
    private var hoverArea: NSTrackingArea?
    private var hovering = false { didSet { needsDisplay = true } }
    private var armed = false
    private static let size = NSSize(width: 88, height: 88)

    package init(bundleURL: URL) {
        application = Self.validatedURL(bundleURL)
        icon = application.map { NSWorkspace.shared.icon(forFile: $0.path) }
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        focusRingType = .exterior
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(localizedText("Afficher Foxpin dans le Finder"))
        setAccessibilityHelp(
            localizedText("Vous pouvez aussi faire glisser Foxpin vers la liste des autorisations de macOS."))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private static func validatedURL(_ source: URL) -> URL? {
        guard source.isFileURL, (source.host ?? "").isEmpty, source.query == nil, source.fragment == nil else {
            return nil
        }
        let url = source.resolvingSymlinksInPath().standardizedFileURL
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        let info = contents.appendingPathComponent("Info.plist")
        let executable = contents.appendingPathComponent("MacOS/Foxpin")
        let fm = FileManager.default
        guard url.pathExtension.lowercased() == "app", fm.isReadableFile(atPath: url.path),
            (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
            info.resolvingSymlinksInPath().path == info.path,
            executable.resolvingSymlinksInPath().path == executable.path,
            (try? info.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
            (try? executable.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
            fm.isReadableFile(atPath: executable.path), fm.isExecutableFile(atPath: executable.path),
            let data = try? Data(contentsOf: info),
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            plist["CFBundlePackageType"] as? String == "APPL",
            plist["CFBundleIdentifier"] as? String == Product.bundleID,
            plist["CFBundleExecutable"] as? String == "Foxpin"
        else { return nil }
        return url
    }

    package override var intrinsicContentSize: NSSize { Self.size }
    private var iconFrame: NSRect {
        let side = min(bounds.width, bounds.height) * (hovering ? 1 : 0.95)
        return NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
    }
    package override func draw(_ dirtyRect: NSRect) {
        icon?.draw(in: iconFrame, from: .zero, operation: .sourceOver, fraction: 1)
    }
    package override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        hoverArea = area
        addTrackingArea(area)
    }
    package override func mouseEntered(with event: NSEvent) { hovering = true }
    package override func mouseExited(with event: NSEvent) { hovering = false }
    package override func resetCursorRects() {
        super.resetCursorRects()
        if application != nil { addCursorRect(bounds, cursor: .openHand) }
    }

    package override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    package override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { true }
    package override var mouseDownCanMoveWindow: Bool { false }
    package override var needsPanelToBecomeKey: Bool { false }

    package override func mouseDown(with event: NSEvent) {
        NSApp.preventWindowOrdering()
        armed = true
    }
    package override func mouseUp(with event: NSEvent) { armed = false }
    package override func mouseDragged(with event: NSEvent) {
        guard armed else { return }
        armed = false
        guard let item = makeDraggingItem() else { return }
        beginDraggingSession(with: [item], event: event, source: self)
    }

    package func makeDraggingItem() -> NSDraggingItem? {
        // A mounted source can disappear or be replaced while Settings is open.
        guard let application, let icon, Self.validatedURL(application) == application else { return nil }
        let item = NSDraggingItem(pasteboardWriter: application as NSURL)
        item.setDraggingFrame(iconFrame, contents: icon)
        return item
    }
    package func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    {
        context == .outsideApplication ? .copy : []
    }
    package func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    package override var acceptsFirstResponder: Bool { true }
    package override var focusRingMaskBounds: NSRect { bounds }
    package override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 19, yRadius: 19).fill()
    }
    package override func accessibilityPerformPress() -> Bool {
        guard let onAccessibleAction else { return false }
        onAccessibleAction()
        return true
    }
    package override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
            [" ", "\r", "\u{3}"].contains(event.charactersIgnoringModifiers ?? "")
        {
            if !event.isARepeat { _ = accessibilityPerformPress() }
            return
        }
        super.keyDown(with: event)
    }
}
