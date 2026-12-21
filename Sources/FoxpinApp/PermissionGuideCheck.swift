#if DEBUG
    import AppKit
    import FoxpinCore
    import FoxpinMac

    extension ViewCheck {
        /// Exercise the view, actual drag writer and transitions without launching Settings.
        static func checkPermissionGuide(folder: URL) async throws {
            let studio = Studio(settings: Preferences())
            studio.fixedPreviewPermissions = true
            studio.useCurrentCopy = true
            studio.access = false
            studio.screenAccess = false
            studio.screen = .setup
            let guide = studio.permissionGuide
            var opened: Screen?
            studio.openScreen = { opened = $0 }
            func request(_ access: SystemAccess) {
                studio.waitingFor = access
                studio.preferences.resumeAccess = access.rawValue
                guide.present(access, in: studio)
            }
            request(.microphone)
            guard guide.panel == nil else { throw ArchiveError.invalid }
            request(.automation)
            guard guide.panel == nil else { throw ArchiveError.invalid }
            request(.accessibility)
            guard let panel = guide.panel, let content = panel.contentView, let state = guide.model,
                panel.styleMask.contains(.nonactivatingPanel), panel.isFloatingPanel,
                !panel.canBecomeKey, !panel.canBecomeMain, !panel.hidesOnDeactivate
            else { throw ArchiveError.invalid }
            panel.setFrameOrigin(NSPoint(x: -30000, y: -30000))
            panel.appearance = NSAppearance(named: .aqua)
            panel.alphaValue = 0
            panel.order(.below, relativeTo: 0)
            defer { panel.orderOut(nil) }
            try await render(content, to: folder.appendingPathComponent("drag-ax.png"))
            func icon(_ parent: NSView) -> PermissionDragIcon? {
                if let source = parent as? PermissionDragIcon { return source }
                for child in parent.subviews { if let source = icon(child) { return source } }
                return nil
            }
            guard let source = icon(content), source.bounds.width >= 80, source.bounds.height >= 80 else {
                print("Guide · icône de glissement absente")
                throw ArchiveError.invalid
            }
            // NSView.hitTest receives a point in the superview's coordinate system.
            let center = source.convert(NSPoint(x: source.bounds.midX, y: source.bounds.midY), to: content.superview)
            guard content.hitTest(center) === source else {
                print("Guide · l’icône ne reçoit pas le geste")
                throw ArchiveError.invalid
            }
            guard let item = source.makeDraggingItem(), let writer = item.item as? NSURL,
                writer.path == Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL.path,
                !studio.access, state.page == .instructions, opened == nil
            else {
                print("Guide · contenu du glissement indisponible")
                throw ArchiveError.invalid
            }
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            guard board.writeObjects([writer]),
                board.pasteboardItems?.count == 1, let types = board.pasteboardItems?.first?.types,
                types.contains(.fileURL), !types.contains(.png), !types.contains(.tiff)
            else { throw ArchiveError.invalid }
            state.pointsRight = true
            panel.setContentSize(NSSize(width: 198, height: 432))
            panel.appearance = NSAppearance(named: .darkAqua)
            try await render(content, to: folder.appendingPathComponent("drag-compact.png"))
            guard !panel.isKeyWindow, icon(content)?.makeDraggingItem() != nil else { throw ArchiveError.invalid }
            state.action(.later)
            guard guide.model == nil, guide.panel == nil, studio.voiceOnlySetup, opened == .setup,
                studio.waitingFor == nil, studio.preferences.resumeAccess == nil, !studio.access
            else { throw ArchiveError.invalid }
            opened = nil
            studio.screen = .permissions
            request(.capture)
            guard let window = guide.panel, let capture = window.contentView, let model = guide.model
            else { throw ArchiveError.invalid }
            window.appearance = NSAppearance(named: .aqua)
            window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.order(.below, relativeTo: 0)
            model.pointsRight = true
            try await render(capture, to: folder.appendingPathComponent("drag-capture.png"))
            model.page = .repair
            try await render(capture, to: folder.appendingPathComponent("drag-repair.png"))
            window.setContentSize(NSSize(width: 190, height: 432))
            try await render(capture, to: folder.appendingPathComponent("drag-repair-compact.png"))
            window.setContentSize(PermissionGuideModel.size)
            guard icon(capture)?.makeDraggingItem() != nil, studio.step(for: .capture) != .granted,
                opened == nil, !window.isKeyWindow, studio.preferences.resumeAccess == SystemAccess.capture.rawValue
            else { throw ArchiveError.invalid }
            model.page = .alternative
            try await render(capture, to: folder.appendingPathComponent("drag-manual.png"))
            guard !studio.screenAccess, model.page == .alternative, opened == nil else { throw ArchiveError.invalid }
            studio.screenAccess = true
            studio.finishAccessStep()
            guard model.page == .confirmed, studio.preferences.resumeAccess == nil, opened == nil else {
                print("Guide · validation de l’accès absente")
                throw ArchiveError.invalid
            }
            try await render(capture, to: folder.appendingPathComponent("drag-success.png"))
            model.action(.resume)
            guard opened == .permissions, guide.panel == nil, !window.isVisible else { throw ArchiveError.invalid }
            print("Guide · fenêtre non activante, glissement du bundle, repli, validation et retour vérifiés")
        }
    }
#endif
