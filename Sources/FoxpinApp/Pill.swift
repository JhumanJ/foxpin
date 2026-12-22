import AppKit
import FoxpinCore
import SwiftUI

@MainActor final class HUDState: ObservableObject {
    enum State { case preparing, live, working, done, failure }
    enum Action {
        case none, voice, permissions, pointingAccess, retryPointing, recover, copy
        var title: String {
            switch self {
            case .none: ""
            case .voice: localizedText("Réglages")
            case .permissions: localizedText("Accès")
            case .pointingAccess: localizedText("Ouvrir Accessibilité")
            case .retryPointing: localizedText("Réessayer")
            case .recover: localizedText("Revoir")
            case .copy: localizedText("Recopier")
            }
        }
    }
    @Published var state = State.preparing
    @Published var action = Action.none
    @Published var siteOffer: SiteOffer?
    @Published var chromePrompt: ChromePrompt? {
        didSet {
            if (oldValue == nil) != (chromePrompt == nil) { resize?() }
        }
    }
    var resize: (() -> Void)?
    @Published var title = ""
    @Published var caption = ""
    @Published var voice = true
    @Published var recordShortcut = ShortcutAction.record.defaultBinding.label
    @Published var undoShortcut = ShortcutAction.undo.defaultBinding.label
    @Published var count = 0
    @Published var elapsed = 0
    @Published var pointing = false
    @Published var levels: [Double] = .init(repeating: 0, count: 12)
    var time: String { String(format: "%02d:%02d", elapsed / 60, elapsed % 60) }
    func reset(voice: Bool) {
        chromePrompt = nil
        self.voice = voice
        count = 0
        elapsed = 0
        levels = .init(repeating: 0, count: 12)
        state = .preparing
        action = .none
        pointing = false
    }
    func addLevel(_ level: Double) { levels = Array(levels.dropFirst()) + [level] }
}

struct Pill: View {
    @ObservedObject var hud: HUDState
    let stop: () -> Void
    let undo: () -> Void
    let action: (HUDState.Action) -> Void
    var siteMenu: (SiteOffer) -> Void = { _ in }
    var connectChrome: () -> Void = {}
    var dismissChrome: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    private var warn: Bool { hud.state == .failure || (hud.state == .live && !hud.pointing) }
    private var icon: String {
        switch hud.state {
        case .live: hud.voice ? "mic.fill" : "cursorarrow.rays"
        case .done: "checkmark"
        case .failure: "exclamationmark.triangle.fill"
        case .working, .preparing: "ellipsis"
        }
    }
    var body: some View {
        VStack(spacing: 6) {
            if let prompt = hud.chromePrompt {
                ChromePromptView(prompt: prompt, connect: connectChrome, dismiss: dismissChrome)
            }
            controls
        }.padding(12)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            if hud.state == .working || hud.state == .preparing {
                ProgressView().controlSize(.small).colorScheme(.dark).frame(width: 28)
            } else if hud.state == .live && hud.voice {
                HStack(spacing: 2) {
                    ForEach(0..<hud.levels.count, id: \.self) { i in
                        Capsule().fill(Color.apricot).frame(
                            width: 2, height: 4 + 24 * (reduceMotion ? hud.levels.last ?? 0 : hud.levels[i]))
                    }
                }.accessibilityLabel(localizedText("Microphone")).accessibilityValue(
                    "\(Int((hud.levels.last ?? 0)*100)) %")
            } else {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(warn ? Color.paper : Color.apricot).frame(width: 30, height: 30)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    if hud.state == .live {
                        Circle().fill(Color.mandarine).frame(width: 7, height: 7)
                        Text(hud.time).monospacedDigit().fontWeight(.semibold)
                        Text("·").foregroundStyle(.secondary)
                        Text(markerCountText(hud.count)).foregroundStyle(Color.paper.opacity(0.92))
                    } else {
                        Text(hud.title).fontWeight(.semibold).lineLimit(1)
                    }
                }.font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.82)
                Text(hud.caption).font(.system(size: 11.5)).foregroundStyle(
                    warn ? Color.apricot : Color.paper.opacity(0.86)
                )
                .lineLimit(hud.state == .live && !hud.pointing ? 2 : 1).truncationMode(.tail).help(hud.caption)
            }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            if hud.state == .live {
                if !hud.pointing && hud.action != .none {
                    Button {
                        action(hud.action)
                    } label: {
                        HStack(spacing: 4) {
                            if hud.action == .pointingAccess {
                                Text(localizedText("Accessibilité"))
                                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold))
                            } else {
                                Text(hud.action.title)
                            }
                        }
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.apricot)
                        .lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.center)
                        .padding(.horizontal, 10).frame(minHeight: 32)
                        .background(Color.apricot.opacity(0.13), in: Capsule())
                    }.accessibilityLabel(hud.action.title).help(hud.action.title)
                } else if let offer = hud.siteOffer {
                    Button {
                        siteMenu(offer)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "globe")
                            Text(localizedText("Autoriser"))
                        }
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.apricot)
                        .padding(.horizontal, 9).frame(height: 28)
                        .background(Color.apricot.opacity(0.13), in: Capsule())
                    }
                    .fixedSize().help(localizedText("Autoriser le site dans le menu"))
                    .accessibilityLabel(localizedText("Accès au site"))
                    .accessibilityValue(Text(verbatim: offer.origin))
                }
                Button(action: undo) {
                    Image(systemName: "arrow.uturn.backward").frame(width: 24, height: 28).contentShape(Rectangle())
                }.disabled(hud.count == 0).opacity(hud.count == 0 ? 0.35 : 1)
                    .help(localizedText("Annuler le dernier repère") + " · " + hud.undoShortcut).accessibilityLabel(
                        localizedText("Annuler le dernier repère"))
                Button(action: stop) {
                    Image(systemName: "stop.fill").font(.system(size: 13)).foregroundStyle(Color.paper)
                        .frame(width: 30, height: 30).background(Color.mandarine, in: Circle())
                }.help(localizedText("Terminer et copier") + " · " + hud.recordShortcut).accessibilityLabel(
                    localizedText("Terminer et copier"))
            } else if hud.action != .none {
                Button(hud.action.title) { action(hud.action) }.fontWeight(.semibold).foregroundStyle(Color.apricot)
            }
        }
        .buttonStyle(.plain).foregroundStyle(Color.paper)
        .padding(.leading, 19).padding(.trailing, 14)
        .frame(width: 428, height: 62)
        .background(
            LinearGradient(
                colors: [
                    Color.ink, Color(nsColor: Brand.ink.blended(withFraction: 0.25, of: Brand.rust) ?? Brand.ink),
                ],
                startPoint: .leading, endPoint: .trailing), in: Capsule()
        )
        .overlay(
            RoundedRectangle(cornerRadius: 31, style: .circular).strokeBorder(Color.apricot.opacity(0.34), lineWidth: 1)
        )
        .compositingGroup()
        .shadow(color: .black.opacity(0.23), radius: 9, y: 4)
    }
}

@MainActor final class PillController {
    private var panel: FloatingPanel?
    private func layout(_ studio: Studio, at origin: NSPoint) {
        let height: CGFloat = studio.hud.chromePrompt == nil ? 86 : 86 + ChromePromptView.height + 6
        let frame = NSRect(origin: origin, size: NSSize(width: 452, height: height))
        panel?.setFrame(frame, display: true)
        let primary = NSScreen.screens.first?.frame.height ?? 0
        studio.pointer.excludedFrame = NSRect(
            x: frame.minX, y: primary - frame.maxY, width: frame.width, height: frame.height)
    }

    func show(_ studio: Studio) {
        studio.hud.recordShortcut = studio.preferences.shortcut(.record).label
        studio.hud.undoShortcut = studio.preferences.shortcut(.undo).label
        if panel == nil {
            let frame = CGRect(x: 0, y: 0, width: 452, height: 86)
            let host = NSHostingView(
                rootView: Pill(
                    hud: studio.hud, stop: { [weak studio] in studio?.stop() },
                    undo: { [weak studio] in studio?.undo() }, action: { [weak studio] a in studio?.hudAction(a) },
                    siteMenu: { [weak self] offer in
                        guard let frame = self?.panel?.frame else { return }
                        offer.show(above: frame)
                    },
                    connectChrome: { [weak studio] in studio?.connectChromeForTake() },
                    dismissChrome: { [weak studio] in studio?.dismissChromePrompt() }))
            let p = FloatingPanel(frame: frame, interactive: true)
            p.contentView = host
            panel = p
            // Keep the stop button stationary when the invitation appears or disappears.
            studio.hud.resize = { [weak self, weak studio] in
                guard let self, let studio, let panel = self.panel, panel.isVisible else { return }
                self.layout(studio, at: panel.frame.origin)
            }
        }
        let visible =
            (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame
            ?? .zero
        layout(studio, at: NSPoint(x: visible.midX - 226, y: visible.minY + 16))
        panel?.orderFrontRegardless()
    }
    func announce(_ value: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled, let view = panel?.contentView else { return }
        NSAccessibility.post(
            element: view, notification: .announcementRequested,
            userInfo: [.announcement: value, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    func hide(_ studio: Studio) {
        panel?.orderOut(nil)
        studio.pointer.excludedFrame = nil
    }
}
