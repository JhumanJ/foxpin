import AppKit
import FoxpinCore
import FoxpinMac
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
    @Published var state = State.preparing { didSet { if oldValue != state { resize?() } } }
    @Published var mode = PillMode.compact { didSet { if oldValue != mode { resize?() } } }
    @Published var expanded = false { didSet { if oldValue != expanded { resize?() } } }
    @Published var action = Action.none
    @Published var siteOffer: SiteOffer? { didSet { resize?() } }
    @Published var chromePrompt: ChromePrompt? { didSet { resize?() } }
    var resize: (() -> Void)?
    @Published var title = ""
    @Published var caption = ""
    @Published var lastMarker: String?
    @Published var backupWarning: String? { didSet { resize?() } }
    @Published var voice = true
    @Published var recordShortcut = ShortcutAction.record.defaultBinding.label
    @Published var undoShortcut = ShortcutAction.undo.defaultBinding.label
    @Published var count = 0
    @Published var elapsed = 0
    @Published var pointing = false { didSet { if oldValue != pointing { resize?() } } }
    @Published var levels: [Double] = .init(repeating: 0, count: 12)
    var time: String { String(format: "%02d:%02d", elapsed / 60, elapsed % 60) }
    var size: CGSize? {
        if state == .failure { return CGSize(width: 428, height: 62) }
        switch mode {
        case .compact: return PillPlacement.compact
        case .mini: return PillPlacement.mini
        case .hidden: return nil
        }
    }

    func reset(voice: Bool, mode: PillMode = .compact) {
        chromePrompt = nil
        self.mode = mode
        expanded = false
        lastMarker = nil
        backupWarning = nil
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
    var reveal: () -> Void = {}
    var move: (CGPoint, CGPoint, Bool) -> Void = { _, _, _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let size = hud.size {
            Group {
                if hud.state == .failure {
                    failure
                } else if hud.state != .live {
                    progress
                } else if hud.mode == .mini {
                    VStack(spacing: 0) {
                        handle(mini: true)
                        stopButton
                    }.padding(.bottom, 6)
                } else {
                    HStack(spacing: 4) {
                        handle(mini: false)
                        Button(action: undo) {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 28, height: 32).contentShape(Rectangle())
                        }
                        .disabled(hud.count == 0).opacity(hud.count == 0 ? 0.35 : 1)
                        .help(localizedText("Annuler le dernier repère") + " · " + hud.undoShortcut)
                        .accessibilityLabel(localizedText("Annuler le dernier repère"))
                        stopButton
                    }.padding(.trailing, 5)
                }
            }
            .buttonStyle(.plain).foregroundStyle(Color.paper)
            .frame(width: size.width, height: size.height)
            .background(
                LinearGradient(
                    colors: [
                        Color.ink, Color(nsColor: Brand.ink.blended(withFraction: 0.25, of: Brand.rust) ?? Brand.ink),
                    ],
                    startPoint: .leading, endPoint: .trailing), in: Capsule()
            )
            .overlay(
                RoundedRectangle(cornerRadius: min(size.width, size.height) / 2, style: .circular)
                    .strokeBorder(Color.apricot.opacity(0.38), lineWidth: 1).allowsHitTesting(false))
        }
    }

    private func handle(mini: Bool) -> some View {
        let label = mini ? localizedText("Déplier le bandeau") : localizedText("Détail du repère")
        return Group {
            if mini {
                VStack(spacing: 2) {
                    meter(mini: true)
                    Text(String(hud.count)).monospacedDigit().font(.system(size: 13, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 7) {
                    HStack(spacing: 1) {
                        ForEach(0..<2, id: \.self) { _ in
                            Image(systemName: "ellipsis").fixedSize().rotationEffect(.degrees(90))
                                .frame(width: 4, height: 15)
                        }
                    }.font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.apricot.opacity(0.75))
                    meter(mini: false)
                    HStack(spacing: 5) {
                        Circle().fill(Color.mandarine).frame(width: 6, height: 6)
                        Text(hud.time).monospacedDigit().fontWeight(.semibold)
                    }.fixedSize()
                    ViewThatFits(in: .horizontal) {
                        Text(markerCountText(hud.count)).font(.system(size: 12.5)).fixedSize()
                        Label(String(hud.count), systemImage: "mappin").monospacedDigit().minimumScaleFactor(0.75)
                    }.frame(maxWidth: .infinity)
                }
                .font(.system(size: 13)).lineLimit(1)
                .padding(.leading, 13).frame(maxHeight: .infinity)
            }
        }
        .contentShape(Rectangle())
        .overlay(PillGrip(press: reveal, move: move))
        .help(label + " · " + (hud.lastMarker ?? hud.caption))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(accessibleStatus)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { reveal() }
    }

    private var accessibleStatus: String {
        var value = hud.time + " · " + markerCountText(hud.count) + " · " + hud.caption
        if hud.voice {
            value += " · " + localizedText("Microphone") + " \(Int((hud.levels.last ?? 0) * 100)) %"
        }
        return value
    }

    private func meter(mini: Bool) -> some View {
        let levels = hud.levels.suffix(mini ? 5 : 7)
        return Group {
            if !hud.pointing {
                Image(systemName: "exclamationmark.triangle.fill")
            } else if hud.voice {
                HStack(spacing: 2) {
                    ForEach(levels.indices, id: \.self) { i in
                        let level = reduceMotion ? levels.last ?? 0 : levels[i]
                        Capsule().frame(width: 2, height: 3 + (mini ? 13 : 17) * min(1, max(0, level)))
                    }
                }
            } else {
                Image(systemName: "cursorarrow.rays")
            }
        }
        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.apricot)
        .frame(width: mini ? 20 : 26, height: 20)
    }

    private var stopButton: some View {
        Button(action: stop) {
            Image(systemName: "stop.fill").font(.system(size: 11))
                .frame(width: 28, height: 28).background(Color.mandarine, in: Circle())
                .contentShape(Circle())
        }
        .help(localizedText("Terminer et copier") + " · " + hud.recordShortcut)
        .accessibilityLabel(localizedText("Terminer et copier"))
    }

    private var progress: some View {
        HStack(spacing: 9) {
            if hud.state == .done {
                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.apricot)
            } else {
                ProgressView().controlSize(.small).colorScheme(.dark)
            }
            if hud.mode != .mini {
                Text(hud.title).font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.82)
            }
        }.padding(.horizontal, 10)
            .help(hud.title + " · " + hud.caption)
            .accessibilityElement(children: .ignore).accessibilityLabel(hud.title).accessibilityValue(hud.caption)
    }

    private var failure: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 16))
            VStack(alignment: .leading, spacing: 3) {
                Text(hud.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).help(hud.title)
                Text(hud.caption).font(.system(size: 11.5)).foregroundStyle(Color.apricot).lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if hud.action != .none {
                Button(hud.action.title) { action(hud.action) }.fontWeight(.semibold).foregroundStyle(Color.apricot)
            }
        }.padding(.horizontal, 19)
    }
}
