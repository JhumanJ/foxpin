import AVFoundation
import AppKit
import FoxpinCore
import FoxpinMac
import SwiftUI

struct GuideView: View {
    @ObservedObject var studio: Studio
    var body: some View {
        if studio.needsInstallation {
            Welcome(studio: studio)
        } else if let step = studio.contextStep {
            switch step {
            case .capture: CaptureSetup(studio: studio)
            case .chrome: ChromeSetup(studio: studio)
            }
        } else {
            VStack(spacing: 22) {
                if studio.access || studio.voiceOnlySetup {
                    if studio.voiceReady {
                        QuickStart(studio: studio)
                    } else if studio.micAccess == .authorized {
                        VoiceSetup(studio: studio)
                    } else {
                        MicrophoneSetup(studio: studio)
                    }
                } else {
                    PointingSetup(studio: studio)
                }
                if studio.preferences.contextStep == nil && studio.waitingFor == nil {
                    ContextShortcuts(studio: studio)
                }
            }
        }
    }
}

/// Keep skipped steps reachable without replaying setup or asking macOS for a permission.
private struct ContextShortcuts: View {
    @ObservedObject var studio: Studio
    var body: some View {
        let capture = !studio.screenAccess || studio.preferences.imageMode == .off
        let chrome = !studio.preferences.chromeSetupComplete
        if capture || chrome {
            HStack(spacing: 12) {
                if capture {
                    shortcut(
                        .capture, title: localizedText("Capture d’écran"), symbol: "rectangle.dashed",
                        label: localizedText("Configurer les captures d’écran"))
                }
                if chrome {
                    shortcut(
                        .chrome, title: "Google Chrome", symbol: "globe", label: localizedText("Configurer Chrome"))
                }
            }.frame(maxWidth: capture && chrome ? 514 : 251)
                .disabled(studio.phase.busy || studio.requestingMic || studio.diagnosing)
        }
    }

    private func shortcut(
        _ step: Preferences.ContextStep, title: String, symbol: String, label: String
    ) -> some View {
        Button {
            studio.revisitContext(step)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Color.rust)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(
                        step == .chrome && studio.preferences.chrome
                            ? localizedText("Vérifier la configuration") : localizedText("Configurer")
                    ).font(.system(size: 12)).foregroundStyle(Color.rust)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.muted)
            }.padding(.horizontal, 12).padding(.vertical, 11)
                .background(Color.sectionFill, in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.line))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label).help(label)
    }
}

private enum Step: Int, CaseIterable {
    case pointing = 1
    case capture, chrome, microphone, engine
    var name: String {
        switch self {
        case .pointing: localizedText("Pointage")
        case .capture: localizedText("Capture écran")
        case .chrome: localizedText("Chrome")
        case .microphone: localizedText("Micro")
        case .engine: localizedText("Transcription")
        }
    }
}

private struct SetupHeader: View {
    @ObservedObject var studio: Studio
    var step: Step
    var title: String
    var detail: String
    private func done(_ item: Step) -> Bool {
        switch item {
        case .pointing: studio.access
        case .capture: studio.screenAccess && studio.preferences.imageMode != .off
        case .chrome: studio.preferences.chrome && studio.report.dom == true
        case .microphone: studio.micAccess == .authorized
        case .engine: studio.voiceConfigured
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(Step.allCases, id: \.rawValue) { item in
                    if item != .pointing {
                        Capsule().fill(Color.line).frame(width: 16, height: 2)
                    }
                    HStack(spacing: 6) {
                        if done(item) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 17)).foregroundStyle(Color.success)
                        } else {
                            Text(item.rawValue < step.rawValue ? "–" : String(item.rawValue))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(item == step ? Color.actionText : Color.muted)
                                .frame(width: 19, height: 19)
                                .background(item == step ? Color.actionFill : Color.controlFill, in: Circle())
                        }
                        Text(item.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.82)
                            .foregroundStyle(item == step ? Color.primary : Color.muted)
                    }.accessibilityElement(children: .ignore)
                        .accessibilityLabel(item.name)
                        .accessibilityValue(
                            done(item)
                                ? localizedText("Autorisé")
                                : item == step ? localizedText("En cours") : localizedText("Non configuré"))
                }
            }.padding(.bottom, step == .chrome ? 12 : 25)
            if step == .capture || step == .chrome {
                Text(localizedText("Facultatif")).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.rust).padding(.bottom, 7)
            }
            Text(title).font(.system(size: 30, weight: .bold, design: .rounded)).multilineTextAlignment(.center)
            Text(detail).font(.system(size: 14.5)).foregroundStyle(Color.muted)
                .lineSpacing(4).padding(.top, 9).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity)
    }
}

/// A non-interactive example of the system row. Clicking it takes the same
/// permission route as the primary button, never fakes a grant.
private struct SystemRowExample: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "gearshape.fill")
                Text(localizedText("Réglages Système"))
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                Text(localizedText("Accessibilité"))
            }.font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.muted).padding(.leading, 7)
            Card {
                HStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 48, height: 48)
                    Text("Foxpin").font(.system(size: 16, weight: .semibold))
                    Spacer()
                    Text(localizedText("À activer")).font(.system(size: 13, weight: .medium)).foregroundStyle(
                        Color.rust)
                    Image(systemName: "arrow.right").fontWeight(.semibold).foregroundStyle(Color.rust)
                    Capsule().fill(Color.muted.opacity(0.35)).frame(width: 39, height: 23)
                        .overlay(alignment: .leading) {
                            Circle().fill(.white).shadow(color: .black.opacity(0.13), radius: 2, y: 1)
                                .frame(width: 19, height: 19).padding(.leading, 2)
                        }
                }.padding(.leading, 13).padding(.trailing, 22).padding(.vertical, 11)
            }
        }.frame(maxWidth: 430)
    }
}

private struct PointingSetup: View {
    @ObservedObject var studio: Studio
    private var waiting: Bool { studio.waitingFor == .accessibility }
    private var settings: Bool { studio.step(for: .accessibility) == .settings }
    var body: some View {
        VStack(spacing: 0) {
            SetupHeader(
                studio: studio, step: .pointing,
                title: waiting
                    ? localizedText("Réglages Système › Accessibilité") : localizedText("Activez le pointage"),
                detail: waiting
                    ? SystemAccess.accessibility.instruction
                    : localizedText(
                        "Pendant une prise, %@ + clic crée un repère sans activer le bouton visé.\nPour cela, macOS a besoin de votre autorisation.",
                        studio.preferences.modifiers)
            )
            // Once the draggable guide is open, keep its icon distinct from this illustration.
            if !waiting {
                Button {
                    studio.ask(.accessibility)
                } label: {
                    SystemRowExample()
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
                .help(localizedText("Ouvrir les réglages d’accessibilité de macOS"))
                .padding(.top, 27)
            }
            Button {
                studio.ask(.accessibility)
            } label: {
                HStack(spacing: 9) {
                    Text(settings ? localizedText("Ouvrir Accessibilité") : localizedText("Autoriser le pointage"))
                    Image(systemName: settings ? "arrow.up.right" : "arrow.right")
                        .font(.system(size: 13, weight: .semibold))
                }
            }.buttonStyle(ActionStyle(large: true))
                .disabled(studio.phase.busy || studio.requestingMic)
                .padding(.top, 26)
            if waiting {
                HStack(spacing: 7) {
                    Image(systemName: "clock")
                    Text(localizedText("La suite s’affichera dès que macOS confirmera l’accès."))
                }.font(.system(size: 12.5)).foregroundStyle(Color.muted).padding(.top, 13)
                AccessTrouble(studio: studio, item: .accessibility)
                    .frame(maxWidth: 414).padding(.top, 22)
            }
            Button(
                studio.voiceReady ? localizedText("Dicter sans pointer") : localizedText("Continuer sans le pointage")
            ) {
                studio.finishAccessStep()
                studio.voiceOnlySetup = true
            }.buttonStyle(.plain).foregroundStyle(Color.rust).padding(.top, 22)
        }.frame(maxWidth: .infinity)
    }
}

private struct CaptureSetup: View {
    @ObservedObject var studio: Studio
    private var waiting: Bool { studio.waitingFor == .capture }

    var body: some View {
        VStack(spacing: 20) {
            SetupHeader(
                studio: studio, step: .capture,
                title: SystemAccess.capture.title,
                detail: waiting ? SystemAccess.capture.instruction : localizedText("Ajoutez une image à vos repères")
            )
            if !waiting {
                // A synthetic crop, never a screen read before permission.
                ZStack {
                    RoundedRectangle(cornerRadius: 16).fill(Color.sectionFill)
                        .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
                    HStack(spacing: 25) {
                        VStack(alignment: .leading, spacing: 9) {
                            Capsule().fill(Color.muted.opacity(0.2)).frame(width: 102, height: 8)
                            Capsule().fill(Color.muted.opacity(0.13)).frame(width: 70, height: 7)
                        }
                        Text(localizedText("Enregistrer")).font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 18).frame(height: 32).background(Color.controlFill, in: Capsule())
                            .padding(11).overlay {
                                RoundedRectangle(cornerRadius: 12).stroke(
                                    Color.mandarine, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                            }
                            .overlay(alignment: .topTrailing) {
                                Text("#1").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.actionText)
                                    .padding(.horizontal, 7).frame(height: 22).background(
                                        Color.actionFill, in: Capsule()
                                    )
                                    .offset(x: 9, y: -11)
                            }
                    }.padding(.horizontal, 28).padding(.vertical, 28)
                }.fixedSize().accessibilityHidden(true).padding(.vertical, 5)
            }
            if !studio.access { PointingReminder() }
            if studio.preferences.imageMode == .off {
                Hint(localizedText("Les captures sont désactivées dans Confidentialité."))
                Button(Screen.privacy.title) { studio.screen = .privacy }.buttonStyle(ActionStyle(large: true))
                Button(localizedText("Retour à l’accueil")) { studio.advanceContext(.capture) }
                    .buttonStyle(.plain).foregroundStyle(Color.rust)
            } else if studio.screenAccess {
                Readiness(localizedText("Capture d’écran autorisée"), true)
                Button(localizedText("Continuer")) { studio.advanceContext(.capture) }
                    .buttonStyle(ActionStyle(large: true))
            } else {
                Button(waiting ? localizedText("Ouvrir les réglages") : localizedText("Autoriser les captures")) {
                    studio.ask(.capture)
                }.buttonStyle(ActionStyle(large: true)).disabled(studio.phase.busy || studio.requestingMic)
                Button(localizedText("Plus tard")) { studio.advanceContext(.capture) }
                    .buttonStyle(.plain).foregroundStyle(Color.rust)
            }
            if waiting {
                Hint(localizedText("L’accès est vérifié automatiquement à votre retour."))
                AccessTrouble(studio: studio, item: .capture).frame(maxWidth: 430)
                InstallationIssue(studio: studio)
            } else {
                Label(
                    localizedText("Les captures restent sur ce Mac. Foxpin ne diffuse pas votre écran."),
                    systemImage: "lock"
                ).foregroundStyle(Color.muted).font(.callout)
            }
        }.frame(maxWidth: .infinity)
    }
}

private struct PointingReminder: View {
    var body: some View {
        Hint(localizedText("Pour utiliser ces options pendant une prise, activez aussi le pointage."))
    }
}

private struct ChromeSetup: View {
    @ObservedObject var studio: Studio
    // Keep consent staged until the user explicitly starts the Chrome test.
    @State private var includeAll: Bool
    @State private var includeLocal: Bool

    init(studio: Studio) {
        self.studio = studio
        _includeAll = State(initialValue: studio.preferences.allSites)
        _includeLocal = State(initialValue: studio.preferences.localSites)
    }

    var body: some View {
        VStack(spacing: 10) {
            SetupHeader(
                studio: studio, step: .chrome,
                title: studio.report.javaScript == false && !studio.diagnosing
                    ? localizedText("Activez JavaScript dans Chrome") : localizedText("Enrichir les repères Chrome"),
                detail: localizedText("Identifiez les éléments, styles et composants des sites autorisés.")
            )
            if !studio.access { PointingReminder() }
            if studio.preferences.chrome, studio.report.hasResult, studio.report.javaScript != false {
                ChromeView(studio: studio, guided: true)
                if studio.report.dom == true && !studio.diagnosing {
                    Button(localizedText("Continuer")) { studio.advanceContext(.chrome) }
                        .buttonStyle(ActionStyle(large: true))
                } else {
                    later
                }
            } else {
                Card {
                    ChromeJavaScriptStatus(report: studio.report, checking: studio.diagnosing)
                    if !studio.preferences.chrome || !studio.report.hasResult {
                        Rule()
                        ChromeSiteOptions(allSites: $includeAll, localSites: $includeLocal)
                            .disabled(studio.phase.busy || studio.diagnosing)
                    }
                }
                if studio.report.javaScript == false && !studio.diagnosing { ChromeMenuGuide() }
                Hint(
                    localizedText(
                        "Le test vise l’onglet actif de la première fenêtre Chrome, même sur un autre bureau."))
                HStack(spacing: 20) {
                    Button {
                        if !studio.preferences.chrome || !studio.report.hasResult {
                            studio.preferences.allSites = includeAll
                            studio.preferences.localSites = includeLocal
                            studio.preferences.chrome = true
                        }
                        studio.diagnose(consent: true)
                    } label: {
                        if studio.diagnosing {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text(localizedText("Lancer le diagnostic"))
                            }
                        } else {
                            Text(
                                !studio.preferences.chrome
                                    ? localizedText("Activer et tester Chrome")
                                    : studio.report.hasResult
                                        ? localizedText("Vérifier à nouveau") : localizedText("Lancer le diagnostic"))
                        }
                    }.buttonStyle(ActionStyle(large: true)).disabled(studio.phase.busy || studio.diagnosing)
                    later
                }
                if studio.report.javaScript != false && !studio.diagnosing { ChromeGuideDisclosure() }
            }
        }.frame(maxWidth: .infinity)
    }

    private var later: some View {
        Button(localizedText("Plus tard")) { studio.advanceContext(.chrome) }
            .buttonStyle(.plain).foregroundStyle(Color.rust)
    }
}

private struct MicrophoneSetup: View {
    @ObservedObject var studio: Studio
    private var next: SystemAccess.Next { studio.step(for: .microphone) }
    var body: some View {
        VStack(spacing: 0) {
            SetupHeader(
                studio: studio, step: .microphone,
                title: studio.access ? localizedText("Ajoutez votre voix") : localizedText("Autorisez le micro"),
                detail: studio.access
                    ? localizedText(
                        "Le pointage est autorisé. Dictez vos commentaires pendant la prise\nou commencez dès maintenant sans micro."
                    )
                    : localizedText(
                        "Le micro enregistre votre voix uniquement pendant une prise.\nVous pourrez ajouter le pointage plus tard."
                    )
            )
            Image(systemName: "mic.fill").font(.system(size: 39, weight: .medium))
                .foregroundStyle(Color.rust).frame(width: 94, height: 94)
                .background(Color.mandarine.opacity(0.1), in: Circle()).padding(.vertical, 18)
                .accessibilityHidden(true)
            MicrophonePicker(studio: studio, guided: true).padding(.bottom, 20)
            if studio.requestingMic {
                ProgressView(localizedText("Autorisez le microphone dans la fenêtre macOS.")).controlSize(.small)
            } else if next == .restricted {
                Readiness(localizedText("Le micro est bloqué par les restrictions de ce Mac."), false)
            } else {
                Button(
                    next == .settings
                        ? localizedText("Ouvrir les réglages du micro") : localizedText("Autoriser le micro")
                ) {
                    studio.ask(.microphone)
                }
                .buttonStyle(ActionStyle(primary: !studio.access || next == .request, large: true))
                .disabled(studio.phase.busy)
                if next == .settings {
                    Hint(localizedText("Activez Foxpin dans Microphone, puis revenez ici."))
                        .padding(.top, 13)
                    if studio.waitingFor == .microphone {
                        AccessTrouble(studio: studio, item: .microphone).frame(maxWidth: 320).padding(.top, 14)
                    }
                }
            }
            SetupAlternative(studio: studio, primary: next != .request).padding(.top, 20)
        }.frame(maxWidth: .infinity)
    }
}

private struct VoiceSetup: View {
    @ObservedObject var studio: Studio
    var body: some View {
        VStack(spacing: 16) {
            SetupHeader(
                studio: studio, step: .engine, title: localizedText("Transcrivez votre voix"),
                detail: localizedText("Choisissez comment transformer votre dictée en texte.")
            )
            .padding(.bottom, 9)
            VoiceEngineEditor(studio: studio, guided: true)
            SetupAlternative(studio: studio).padding(.top, 4)
        }.frame(maxWidth: .infinity)
    }
}

private struct SetupAlternative: View {
    @ObservedObject var studio: Studio
    var primary = false
    var body: some View {
        if studio.access {
            Button(localizedText("Annoter sans micro")) {
                studio.finishAccessStep()
                studio.startFromWindow(.silent)
            }
            .buttonStyle(ActionStyle(primary: primary, large: true)).disabled(studio.phase.busy || studio.requestingMic)
        } else {
            Button(localizedText("Revenir au pointage")) {
                studio.finishAccessStep()
                studio.voiceOnlySetup = false
            }.buttonStyle(.plain).foregroundStyle(Color.rust)
        }
    }
}

private struct Welcome: View {
    @ObservedObject var studio: Studio
    var body: some View {
        VStack(spacing: 0) {
            VoiceMark()
            Text(localizedText("Bienvenue dans Foxpin"))
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .padding(.top, 13)
            Text(
                localizedText(
                    "Dictez une modification et montrez où l’appliquer.\nFoxpin prépare un message à coller dans votre agent."
                )
            )
            .font(.system(size: 15)).foregroundStyle(Color.muted)
            .multilineTextAlignment(.center).lineSpacing(4).padding(.top, 11)
            Workflow(preferences: studio.preferences).padding(.vertical, 32)
            Button {
                studio.installOrRestart()
            } label: {
                HStack(spacing: 9) {
                    if studio.installing { ProgressView().controlSize(.small) }
                    Text(studio.installing ? localizedText("Installation…") : localizedText("Installer Foxpin"))
                    if !studio.installing { Image(systemName: "arrow.right").fontWeight(.semibold) }
                }.frame(minWidth: 149)
            }
            .buttonStyle(ActionStyle(large: true))
            .disabled(!studio.canRestart)
            Text(localizedText("Dans vos Applications personnelles, sans mot de passe administrateur."))
                .foregroundStyle(Color.muted).font(.system(size: 12))
                .padding(.top, 12)
            InstallationIssue(studio: studio)
            Button(localizedText("Continuer sans installer")) {
                studio.installationError = nil
                studio.useCurrentCopy = true
            }
            .buttonStyle(.plain).foregroundStyle(Color.rust)
            .help(localizedText("Si vous déplacez cette copie, macOS peut vous redemander les accès."))
            .padding(.top, 21)
        }.frame(maxWidth: .infinity)
    }
}

/// A quiet waveform around the approved icon, drawn at the window's native resolution.
private struct VoiceMark: View {
    var body: some View {
        ZStack {
            RadialGradient(
                colors: [Color.mandarine.opacity(0.13), .clear], center: .center,
                startRadius: 28, endRadius: 165
            )
            .frame(width: 350, height: 330)
            Canvas { context, size in
                let bars: [CGFloat] = [9, 15, 23, 12, 31, 48, 23, 43, 74, 51, 24, 35, 18, 11, 24, 14, 8, 5]
                for side: CGFloat in [-1, 1] {
                    for (i, h) in bars.enumerated() {
                        let j = side < 0 && i < 13 ? (i + 2) % 13 : i
                        let height = side < 0 ? bars[j] : h
                        let x = size.width / 2 + side * (70 + CGFloat(i) * 8)
                        let bar = CGRect(x: x - 1.8, y: (size.height - height) / 2, width: 3.6, height: height)
                        context.fill(
                            Path(roundedRect: bar, cornerRadius: 2),
                            with: .color(Color.mandarine.opacity(0.45 - Double(i) * 0.02)))
                    }
                }
            }.frame(width: 430, height: 110)
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high)
                .frame(width: 134, height: 134)
                .shadow(color: Color.mandarine.opacity(0.15), radius: 11, y: 7)
        }.frame(height: 139).allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct Workflow: View {
    let preferences: Preferences
    var body: some View {
        HStack(spacing: 17) {
            hint(localizedText("Parler"), preferences.shortcut(.record).label)
            arrow
            hint(localizedText("Pointer"), localizedText("%@ + clic", preferences.modifiers))
            arrow
            hint(localizedText("Coller"), "⌘V")
        }
    }
    private var arrow: some View {
        Image(systemName: "arrow.right").font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.muted.opacity(0.62)).accessibilityHidden(true)
    }
    private func hint(_ title: String, _ key: String) -> some View {
        HStack(spacing: 8) {
            Text(key).font(.system(size: 13, weight: .semibold, design: .rounded))
                .padding(.horizontal, 9).frame(height: 28)
                .background(Color.sectionFill, in: RoundedRectangle(cornerRadius: 8))
                .shadow(color: .black.opacity(0.09), radius: 1, y: 1)
            Text(title).font(.system(size: 13, weight: .medium))
        }.accessibilityElement(children: .combine)
    }
}

private struct QuickStart: View {
    @ObservedObject var studio: Studio
    var body: some View {
        VStack(spacing: 0) {
            VoiceMark()
            Text(studio.access ? localizedText("Prêt pour une prise") : localizedText("Prêt pour la dictée")).font(
                .system(size: 30, weight: .bold, design: .rounded)
            ).padding(.top, 12)
            Text(
                studio.access
                    ? localizedText(
                        "Attendez que la pastille indique le geste de pointage. Terminez avec %@.",
                        studio.preferences.shortcut(.record).label)
                    : localizedText(
                        "Parlez, puis appuyez sur %@ pour copier votre texte.",
                        studio.preferences.shortcut(.record).label)
            )
            .font(.system(size: 14)).foregroundStyle(Color.muted).padding(.top, 10)
            if studio.access {
                Workflow(preferences: studio.preferences).padding(.vertical, 31)
            } else {
                Spacer().frame(height: 32)
            }
            HStack(spacing: 12) {
                Button {
                    studio.startFromWindow(.voice)
                } label: {
                    Label(
                        studio.access ? localizedText("Démarrer une prise") : localizedText("Dicter sans pointer"),
                        systemImage: "mic.fill")
                }.buttonStyle(ActionStyle(large: true))
                if studio.access {
                    Button(localizedText("Annoter sans micro")) { studio.startFromWindow(.silent) }
                        .buttonStyle(ActionStyle(primary: false, large: true))
                } else {
                    Button(localizedText("Configurer le pointage")) { studio.voiceOnlySetup = false }
                        .buttonStyle(ActionStyle(primary: false, large: true))
                }
            }.disabled(studio.phase.busy)
            HStack(spacing: 8) {
                Image(systemName: studio.preferences.engine == .local ? "cpu" : "waveform")
                Text(
                    studio.preferences.engine == .local
                        ? localizedText("Parakeet sur ce Mac") : localizedText("Transcription OpenAI"))
                Text("·")
                Button(localizedText("Gérer les accès")) { studio.screen = .permissions }.buttonStyle(.plain)
                    .foregroundStyle(Color.rust)
            }.font(.system(size: 12)).foregroundStyle(Color.muted).padding(.top, 22)
            if !studio.conflicts.isEmpty {
                Readiness(
                    localizedText("Raccourcis indisponibles · %@", studio.conflicts.joined(separator: ", ")), false
                )
                .padding(.top, 14)
            }
        }.frame(maxWidth: .infinity)
    }
}

struct InstallationIssue: View {
    @ObservedObject var studio: Studio
    var body: some View {
        if let message = studio.installationError {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.rust)
                Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                Button(localizedText("Afficher dans le Finder")) {
                    let target = studio.installation.destination
                    NSWorkspace.shared.activateFileViewerSelecting([
                        FileManager.default.fileExists(atPath: target.path) ? target : studio.installation.source
                    ])
                }
            }.padding(.top, 12)
        }
    }
}
