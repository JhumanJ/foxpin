import AppKit
import FoxpinCore
import FoxpinMac
import SwiftUI

private final class PillHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension NSScreen {
    fileprivate var pillPlacement: PillPlacement {
        PillPlacement(screenFrame: frame, visibleFrame: visibleFrame)
    }

    fileprivate var pillDisplayID: String? {
        guard let id = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
            let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}

@MainActor final class PillController: NSObject {
    private(set) var panel: FloatingPanel?
    private(set) var accessory: FloatingPanel?
    private weak var studio: Studio?
    private var screen: NSScreen?
    private var position: CGPoint?
    private var lastVisible = PillMode.compact
    private var dragFrame: CGRect?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(screensChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    private func keys(_ mode: PillMode) -> (screen: String, legacy: String)? {
        guard let id = screen?.pillDisplayID else { return nil }
        let key = id + "." + mode.rawValue
        return (key + ".screen", key)
    }

    private func savedPosition(_ mode: PillMode) -> CGPoint? {
        guard let keys = keys(mode), let positions = studio?.preferences.pillPositions else { return nil }
        if let position = positions[keys.screen] { return position }
        guard let old = positions[keys.legacy] else { return nil }
        return screen?.pillPlacement.positionFromVisibleFrame(old, mode: mode)
    }

    private func savePosition(_ position: CGPoint?, for mode: PillMode) {
        guard let keys = keys(mode), let studio, studio.settingsAvailable else { return }
        var positions = studio.preferences.pillPositions ?? [:]
        positions[keys.legacy] = nil
        positions[keys.screen] = position
        studio.preferences.pillPositions = positions.isEmpty ? nil : positions
    }

    private func selectScreen() {
        screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        position = savedPosition(lastVisible)
    }

    @objc private func screensChanged() {
        guard let studio else { return }
        dragFrame = nil
        if let id = screen?.pillDisplayID, let current = NSScreen.screens.first(where: { $0.pillDisplayID == id }) {
            screen = current
        } else {
            selectScreen()
        }
        layout()
        studio.statusChanged?()
    }

    func show(_ studio: Studio) {
        let hud = studio.hud
        if self.studio == nil || studio.phase == .preparing {
            self.studio = studio
            lastVisible = hud.mode == .mini ? .mini : .compact
            selectScreen()
            hud.recordShortcut = studio.preferences.shortcut(.record).label
            hud.undoShortcut = studio.preferences.shortcut(.undo).label
            hud.resize = { [weak self] in self?.layout() }
        }
        layout()
    }

    func hide(_ studio: Studio) {
        studio.hud.resize = nil
        self.studio = nil
        screen = nil
        dragFrame = nil
        removePanels(studio)
    }

    private func removePanels(_ studio: Studio) {
        panel?.orderOut(nil)
        accessory?.orderOut(nil)
        studio.pointer.excludedFrames = []
    }

    private func makePanel<Content: View>(_ view: Content, frame: CGRect) -> FloatingPanel {
        let panel = FloatingPanel(frame: frame, interactive: true)
        let host = PillHost(rootView: view)
        host.sizingOptions = []
        panel.contentView = host
        panel.hasShadow = true
        #if DEBUG
            // NSWindow discards mouse events until ordered in. Keep the synthetic
            // test window completely transparent, including its shadow.
            if studio?.pointer.fixturePID != nil { panel.alphaValue = 0 }
        #endif
        return panel
    }

    private func place(_ panel: FloatingPanel?, at frame: CGRect) {
        guard let panel else { return }
        if panel.frame != frame {
            let resized = panel.frame.size != frame.size
            panel.setFrame(frame, display: true)
            if resized { panel.invalidateShadow() }
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func layout() {
        guard let studio else { return }
        let hud = studio.hud
        guard let screen, let size = hud.size else {
            removePanels(studio)
            return
        }
        let placement = screen.pillPlacement
        let frame: CGRect
        if let dragFrame, hud.state == .live {
            frame = placement.constrained(dragFrame)
        } else {
            dragFrame = nil
            frame = placement.frame(size: size, position: position)
        }
        if panel == nil {
            panel = makePanel(
                Pill(
                    hud: hud, stop: { [weak studio] in studio?.stop() }, undo: { [weak studio] in studio?.undo() },
                    action: { [weak studio] in studio?.hudAction($0) },
                    reveal: { [weak self] in self?.reveal() },
                    move: { [weak self] in self?.move(to: $0, cursor: $1, end: $2) }), frame: frame)
        }
        place(panel, at: frame)
        var frames = [frame]
        if let size = hud.accessorySize {
            let extra = placement.accessory(size: size, beside: frame)
            if accessory == nil {
                accessory = makePanel(
                    PillAccessory(
                        hud: hud, action: { [weak studio] in studio?.hudAction($0) },
                        siteMenu: { [weak self] offer in
                            if let frame = self?.accessory?.frame { offer.show(above: frame) }
                        },
                        connectChrome: { [weak studio] in studio?.connectChromeForTake() },
                        dismissChrome: { [weak studio] in studio?.dismissChromePrompt() }), frame: extra)
            }
            place(accessory, at: extra)
            frames.append(extra)
        } else {
            accessory?.orderOut(nil)
        }
        // The input tap uses global Quartz coordinates, including on secondary displays.
        let primary = NSScreen.screens.first?.frame.height ?? 0
        studio.pointer.excludedFrames = frames.map {
            CGRect(x: $0.minX, y: primary - $0.maxY, width: $0.width, height: $0.height)
        }
    }

    private func move(to origin: CGPoint, cursor: CGPoint, end: Bool) {
        guard let studio, studio.phase.live, let size = studio.hud.size else { return }
        screen = NSScreen.screens.first { $0.frame.contains(cursor) } ?? screen
        let proposed = CGRect(origin: origin, size: size)
        guard end, let screen else {
            dragFrame = proposed
            layout()
            return
        }
        let drop = screen.pillPlacement.drop(proposed, cursor: cursor)
        savePosition(drop.position, for: drop.mode)
        display(drop.mode, at: drop.position)
    }

    private func reveal() {
        guard let studio, studio.phase.live else { return }
        if studio.hud.mode == .mini {
            display(.compact, at: position ?? CGPoint(x: 1, y: 0.5))
        } else {
            studio.hud.expanded.toggle()
        }
    }

    private func display(_ mode: PillMode, at anchor: CGPoint?) {
        guard let studio, studio.phase.live else { return }
        dragFrame = nil
        position = anchor
        if mode != .hidden { lastVisible = mode }
        if studio.hud.mode != mode {
            studio.hud.expanded = false
            studio.hud.mode = mode
            studio.statusChanged?()
        } else {
            layout()
        }
    }

    func toggleVisibility() {
        guard let studio else { return }
        display(studio.hud.mode == .hidden ? lastVisible : .hidden, at: position)
    }

    func recenter() {
        guard let studio, studio.phase.live else { return }
        savePosition(nil, for: .compact)
        display(.compact, at: nil)
    }

    func announce(_ value: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        let element: AnyObject = panel.flatMap { $0.isVisible ? $0.contentView : nil } ?? NSApplication.shared
        NSAccessibility.post(
            element: element, notification: .announcementRequested,
            userInfo: [.announcement: value, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
