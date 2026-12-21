import AppKit
import FoxpinCore
import FoxpinMac
import SwiftUI

/// The accessory is a drag source. It must leave the Settings list active on the very first click.
@MainActor final class PermissionPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(model: PermissionGuideModel) {
        super.init(
            contentRect: NSRect(origin: .zero, size: PermissionGuideModel.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Foxpin · " + model.item.title
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let host = PermissionHost(rootView: PermissionGuideView(model: model))
        host.sizingOptions = []
        contentView = host
    }
}

private final class PermissionHost: NSHostingView<PermissionGuideView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class PermissionGuideModel: ObservableObject {
    enum Page { case instructions, repair, alternative, confirmed }
    enum Action { case later, reveal, restart, resume }
    static let size = CGSize(width: 276, height: 362)
    let item: SystemAccess
    let bundle: URL
    let action: (Action) -> Void
    @Published var page = Page.instructions
    @Published var pointsRight = false
    init(_ item: SystemAccess, bundle: URL, action: @escaping (Action) -> Void) {
        self.item = item
        self.bundle = bundle
        self.action = action
    }
}

/// One short-lived guide per deliberate request. No background window or permission watcher at launch.
@MainActor final class PermissionGuide {
    private(set) var panel: PermissionPanel?
    private(set) var model: PermissionGuideModel?
    private var tracking: Task<Void, Never>?

    func dismiss() {
        tracking?.cancel()
        tracking = nil
        panel?.orderOut(nil)
        panel = nil
        model = nil
    }

    func present(_ item: SystemAccess, in studio: Studio) {
        dismiss()
        guard item == .accessibility || item == .capture, studio.waitingFor == item else { return }
        let state = PermissionGuideModel(item, bundle: studio.installation.source) { [weak self, weak studio] action in
            guard let self, let studio else { return }
            switch action {
            case .later:
                guard studio.waitingFor == item else { return }
                if item == .accessibility && studio.screen == .setup { studio.voiceOnlySetup = true }
                if item == .capture && studio.preferences.resumeInGuide == true {
                    studio.advanceContext(.capture)
                } else {
                    studio.finishAccessStep()
                }
                studio.openScreen?(studio.screen)
            case .reveal:
                dismiss()
                NSWorkspace.shared.activateFileViewerSelecting([studio.installation.source])
            case .restart:
                guard item == .capture, studio.waitingFor == item, studio.canRestart else { return }
                studio.refreshPermissions()
                guard studio.step(for: item) != .granted else { return }
                studio.preferences.resumeAccess = item.rawValue
                dismiss()
                studio.installOrRestart(restart: true)
            case .resume:
                dismiss()
                studio.openScreen?(studio.screen)
            }
        }
        let window = PermissionPanel(model: state)
        self.model = state
        panel = window
        #if DEBUG
            // Render checks exercise this panel off screen with injected permission states.
            if studio.fixedPreviewPermissions { return }
        #endif
        tracking = Task { [weak self, weak studio, weak window] in
            // Wait for the pane to open, then follow Settings across displays. The
            // frontmost PID and window frames suffice even without either permission.
            var firstMiss: Int?
            for tick in 0..<480 {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard let self, let studio, let window, self.panel === window else { return }
                guard studio.waitingFor == item, !studio.installing else {
                    dismiss()
                    return
                }
                let foreground = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                if foreground == "com.apple.systempreferences",
                    let position = PermissionPanelPlacement.locate(size: PermissionGuideModel.size)
                {
                    firstMiss = nil
                    if state.pointsRight != position.pointsRight { state.pointsRight = position.pointsRight }
                    if window.frame != position.frame { window.setFrame(position.frame, display: true) }
                    if !window.isVisible { window.orderFrontRegardless() }
                } else {
                    if window.isVisible { window.orderOut(nil) }
                    // Allow a short system authentication sheet, but do not follow the user
                    // back to unrelated panels after leaving Settings.
                    if firstMiss == nil { firstMiss = tick }
                    if (foreground == Bundle.main.bundleIdentifier && tick >= 8)
                        || tick - (firstMiss ?? tick) >= 24
                    {
                        dismiss()
                        return
                    }
                }
                if tick % 4 == 0 { studio.refreshPermissions() }
                if Task.isCancelled { return }
            }
            self?.dismiss()
        }
    }

    /// Called only after Studio has checked the actual permission, never on a drop or a click.
    func finish(_ granted: SystemAccess?) {
        guard let granted, let model, model.item == granted, panel?.isVisible == true else {
            dismiss()
            return
        }
        tracking?.cancel()
        model.page = .confirmed
        tracking = Task { [weak self] in
            for _ in 0..<24 {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                if NSWorkspace.shared.frontmostApplication?.bundleIdentifier != "com.apple.systempreferences" { break }
            }
            self?.dismiss()
        }
    }
}

private struct DragSource: NSViewRepresentable {
    let bundle: URL
    let reveal: () -> Void
    func makeNSView(context: Context) -> PermissionDragIcon {
        let icon = PermissionDragIcon(bundleURL: bundle)
        icon.onAccessibleAction = reveal
        return icon
    }
    func updateNSView(_ view: PermissionDragIcon, context: Context) { view.onAccessibleAction = reveal }
}

private struct DirectionArrow: View {
    let right: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduceMotion)) { tick in
            let wave = reduceMotion ? 0 : 3.5 * sin(tick.date.timeIntervalSinceReferenceDate * 3.6)
            Image(systemName: right ? "arrow.right" : "arrow.left")
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.rust).offset(x: right ? wave : -wave)
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct PermissionGuideView: View {
    @ObservedObject var model: PermissionGuideModel
    private var capture: Bool { model.item == .capture }
    private var fixing: Bool { model.page == .repair }
    private var title: String { capture ? localizedText("Capture d’écran") : localizedText("Accessibilité") }

    var body: some View {
        GeometryReader { area in
            let compact = area.size.width < 250
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: model.item.symbol).foregroundStyle(Color.rust)
                    Text(title).font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 4)
                    if model.page != .confirmed {
                        Button {
                            model.action(.later)
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                                .frame(width: 22, height: 22).background(Color.controlFill, in: Circle())
                        }.buttonStyle(.plain).foregroundStyle(Color.muted).accessibilityLabel(
                            localizedText("Fermer le guide")
                        )
                        .help(localizedText("Plus tard"))
                    }
                }
                Spacer(minLength: 4)
                switch model.page {
                case .confirmed:
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 56))
                        .foregroundStyle(Color.success).accessibilityHidden(true)
                    heading(capture ? localizedText("Capture autorisée") : localizedText("Pointage autorisé"))
                    detail(
                        capture
                            ? localizedText("Foxpin peut maintenant joindre une image à vos repères.")
                            : localizedText("Pendant une prise, vous pouvez maintenant pointer un élément."))
                    Spacer(minLength: 12)
                    Button(localizedText("Revenir à Foxpin")) { model.action(.resume) }.buttonStyle(ActionStyle())
                case .alternative:
                    heading(localizedText("Ajouter Foxpin avec +"))
                    detail(
                        localizedText(
                            "Cliquez sur + sous la liste. Appuyez sur ⇧⌘G, puis indiquez l’emplacement de Foxpin."))
                    Text(verbatim: (model.bundle.path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 11, design: .monospaced)).lineLimit(3).truncationMode(.middle)
                        .padding(.vertical, 9)
                    Button(localizedText("Voir dans le Finder")) { model.action(.reveal) }.buttonStyle(
                        ActionStyle(primary: false))
                    if capture {
                        detail(localizedText("Si macOS le demande, choisissez « Quitter et rouvrir »."))
                        link(localizedText("Rouvrir Foxpin")) { model.action(.restart) }
                    }
                    Spacer(minLength: 6)
                    link(localizedText("Retour au guide")) { model.page = .instructions }
                case .instructions, .repair:
                    ZStack {
                        DragSource(bundle: model.bundle, reveal: { model.action(.reveal) })
                            .frame(width: 90, height: 90)
                            .help(localizedText("Faites glisser Foxpin dans la liste des autorisations"))
                        DirectionArrow(right: model.pointsRight).frame(width: 32, height: 36)
                            .offset(x: (compact ? 65 : 75) * (model.pointsRight ? 1 : -1))
                    }
                    heading(fixing ? localizedText("Remplacez l’ancienne entrée") : localizedText("Activez Foxpin"))
                    detail(
                        fixing
                            ? localizedText(
                                "Sélectionnez uniquement Foxpin, cliquez sur − puis glissez ce renard dans la liste. Activez son interrupteur."
                            )
                            : localizedText(
                                "Si Foxpin manque, glissez le renard dans la liste puis activez l’interrupteur.")
                    )
                    Spacer(minLength: 5)
                    link(
                        fixing ? localizedText("Retour au guide") : localizedText("Déjà activé mais ça ne marche pas ?")
                    ) {
                        model.page = fixing ? .instructions : .repair
                    }
                    link(localizedText("Ajouter avec le bouton +")) { model.page = .alternative }
                }
                if model.page != .confirmed {
                    Divider().padding(.vertical, 8)
                    Button(localizedText("Plus tard")) { model.action(.later) }
                        .buttonStyle(.plain).foregroundStyle(Color.muted)
                        .font(.system(size: 12, weight: .medium)).frame(height: 21)
                } else {
                    Spacer(minLength: 12)
                }
            }
            .padding(.horizontal, compact ? 12 : 17).padding(.vertical, 14)
            .frame(width: area.size.width, height: area.size.height)
            .multilineTextAlignment(.center)
            .background(Color.sectionFill, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(Color.line))
        }
    }

    private func heading(_ value: String) -> some View {
        Text(value).font(.system(size: 18, weight: .bold, design: .rounded))
            .fixedSize(horizontal: false, vertical: true).padding(.top, 5)
    }
    private func detail(_ value: String) -> some View {
        Text(value).foregroundStyle(Color.muted).font(.system(size: 13))
            .lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 7)
    }
    private func link(_ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(value).font(.system(size: 12, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 6).frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(Color.rust).accessibilityLabel(value)
    }
}
