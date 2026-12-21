import AppKit
import FoxpinCore
import FoxpinMac
import SwiftUI

extension SystemAccess {
    var title: String {
        switch self {
        case .accessibility: localizedText("Accessibilité")
        case .microphone: localizedText("Microphone")
        case .capture: localizedText("Enregistrement de l’écran")
        case .automation: localizedText("Automatisation")
        }
    }
    var symbol: String {
        switch self {
        case .accessibility: "accessibility"
        case .microphone: "mic"
        case .capture: "rectangle.dashed"
        case .automation: "globe"
        }
    }
    var purpose: String {
        switch self {
        case .accessibility: localizedText("Pointer un élément sans activer le clic pendant la prise.")
        case .microphone: localizedText("Enregistrer votre voix uniquement pendant la dictée.")
        case .capture: localizedText("Joindre une image locale de la cible ou de la zone.")
        case .automation: localizedText("Identifier le DOM et les composants React ou Vue sur les sites autorisés.")
        }
    }
    var instruction: String {
        switch self {
        case .accessibility, .capture:
            localizedText("Activez Foxpin. Si l’app manque, faites glisser le renard du guide dans la liste.")
        case .microphone:
            localizedText("Activez Foxpin dans Microphone, puis revenez ici pour enregistrer une prise.")
        case .automation:
            localizedText("Dans Automatisation, dépliez Foxpin, activez Google Chrome, puis relancez le diagnostic.")
        }
    }
}

struct AccessSettings: View {
    @ObservedObject var studio: Studio
    var body: some View {
        if !studio.installation.inApplications {
            Card {
                Row(
                    "arrow.down.app", localizedText("Installer Foxpin"),
                    localizedText(
                        "Gardez une copie stable dans vos Applications personnelles avant de valider les accès.")
                ) {
                    Button(studio.installing ? localizedText("Installation…") : localizedText("Installer")) {
                        studio.installOrRestart()
                    }
                    .buttonStyle(ActionStyle()).disabled(!studio.canRestart)
                }
                if studio.needsInstallation {
                    Button(localizedText("Continuer avec cette copie")) { studio.useCurrentCopy = true }
                        .buttonStyle(.plain).foregroundStyle(Color.rust).padding(.leading, 54).padding(.bottom, 14)
                }
            }
        }
        InstallationIssue(studio: studio)
        AccessList(studio: studio)
        HStack(spacing: 12) {
            Hint(localizedText("Foxpin %@ · Les accès se gèrent dans Confidentialité et sécurité.", Product.version))
            Spacer()
            Button(localizedText("Vérifier les accès")) { studio.refreshPermissions() }
                .buttonStyle(ActionStyle(primary: false))
        }
        if studio.updatesAvailable {
            UpdateSettings(studio: studio)
        }
    }
}

struct UpdateSettings: View {
    @ObservedObject var studio: Studio

    var body: some View {
        HStack(spacing: 12) {
            LabelTitle(localizedText("Mises à jour"))
            Spacer()
            Button(localizedText("Rechercher des mises à jour…")) { studio.checkForUpdates() }
                .buttonStyle(ActionStyle(primary: false))
                .disabled(!studio.canCheckForUpdates)
        }
        Card {
            let title = localizedText("Vérification quotidienne des mises à jour")
            Row(
                "arrow.triangle.2.circlepath", title,
                localizedText(
                    "Foxpin vous demande confirmation avant l’installation et n’interrompt jamais une prise ou une transcription."
                )
            ) {
                Toggle(title, isOn: $studio.automaticallyChecksForUpdates)
                    .labelsHidden().toggleStyle(.switch)
            }
        }
    }
}

struct AccessList: View {
    @ObservedObject var studio: Studio
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabelTitle(localizedText("Pointage et dictée"))
            Card {
                permission(.accessibility, primary: !studio.access)
                Rule()
                permission(.microphone, primary: studio.access && studio.step(for: .microphone) == .request)

            }
            LabelTitle(localizedText("Facultatif"))
            Card {
                permission(.capture, primary: false)
                Rule()
                Row("globe", localizedText("Automatisation de Chrome"), chromeDetail) {
                    if studio.preferences.chrome && studio.report.automation == .authorized {
                        Readiness(localizedText("Autorisée"), true)
                    }
                    Button(studio.preferences.chrome ? localizedText("Diagnostic") : localizedText("Configurer")) {
                        studio.screen = .chrome
                    }.buttonStyle(ActionStyle(primary: false))
                }
            }
        }
    }

    private var chromeDetail: String {
        if !studio.preferences.chrome { return SystemAccess.automation.purpose }
        if studio.report.automation == .denied {
            return localizedText("Accès refusé. Ouvrez le diagnostic pour le rétablir.")
        }
        if studio.report.dom == true { return localizedText("Élément DOM identifié lors du dernier diagnostic.") }
        return localizedText("Vérifiez les droits, JavaScript et le site dans le diagnostic.")
    }

    private func detail(_ item: SystemAccess) -> String {
        if item == .accessibility {
            return
                localizedText(
                    "Quand le pointage est actif, %@ + clic crée un repère à la place du clic habituel.",
                    studio.preferences.modifiers)
        }
        if item == .capture && studio.preferences.imageMode == .off {
            return localizedText("Les captures sont désactivées dans Confidentialité.")
        }
        return item.purpose
    }

    @ViewBuilder private func permission(_ item: SystemAccess, primary: Bool) -> some View {
        Row(
            item.symbol, item.title,
            detail(item)
        ) {
            if item == .capture && studio.preferences.imageMode == .off {
                Button(localizedText("Choisir le mode")) { studio.screen = .privacy }.buttonStyle(
                    ActionStyle(primary: false))
            } else {
                AccessButton(studio: studio, item: item, primary: primary)
            }
        }
        if studio.waitingFor == item && studio.step(for: item) != .granted && !studio.requestingMic {
            AccessHelp(studio: studio, item: item)
        }
    }
}

struct AccessButton: View {
    @ObservedObject var studio: Studio
    var item: SystemAccess
    var primary = false
    var body: some View {
        let step = studio.step(for: item)
        switch step {
        case .granted:
            Readiness(
                item == .accessibility || item == .automation ? localizedText("Autorisée") : localizedText("Autorisé"),
                true)
        case .restricted:
            Readiness(localizedText("Restreint par macOS"), false)
        case .chrome:
            Button(localizedText("Configurer")) { studio.screen = .chrome }.buttonStyle(ActionStyle(primary: false))
        case .settings, .request:
            if item == .microphone && studio.requestingMic {
                ProgressView().controlSize(.small)
            } else {
                let title = step == .settings ? localizedText("Ouvrir les réglages") : localizedText("Autoriser")
                Button(title) { studio.ask(item) }
                    .buttonStyle(ActionStyle(primary: primary))
                    .accessibilityLabel(localizedText("%@ · %@", title, item.title))
                    .disabled(studio.phase.busy || studio.requestingMic)
                    .help(step == .settings ? item.instruction : item.purpose)
            }
        }
    }
}

/// Normal setup never asks for a restart. Manual recovery is a separate, explicit action.
struct AccessHelp: View {
    @ObservedObject var studio: Studio
    var item: SystemAccess
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.instruction).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            if item == .automation {
                Button(localizedText("Vérifier dans Chrome")) { studio.diagnose(consent: true) }
                    .disabled(studio.diagnosing).buttonStyle(ActionStyle(primary: false))
            } else {
                Hint(localizedText("L’accès est vérifié automatiquement à votre retour."))
                AccessTrouble(studio: studio, item: item)
            }
            if studio.screen != .setup {
                Button(localizedText("Plus tard")) { studio.finishAccessStep() }.buttonStyle(.plain).foregroundStyle(
                    Color.muted)
            }
        }
        .font(.system(size: 12.5)).padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.mandarine.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
        .padding(.leading, 52).padding(.trailing, 16).padding(.bottom, 13)
    }
}

struct AccessTrouble: View {
    @ObservedObject var studio: Studio
    var item: SystemAccess
    private enum Topic { case stuck, manual, restart }
    @State private var topic: Topic?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if item == .accessibility || item == .capture {
                entry(localizedText("Déjà activé mais ça ne marche pas ?"), .stuck)
                if topic == .stuck {
                    VStack(alignment: .leading, spacing: 6) {
                        Hint(localizedText("1. Sélectionnez uniquement Foxpin dans la liste et cliquez sur −."))
                        Hint(localizedText("2. Faites glisser le renard du guide dans la liste."))
                        Hint(localizedText("3. Activez l’interrupteur à côté de Foxpin."))
                    }.padding(.leading, 19)
                }
                entry(localizedText("Ajouter Foxpin avec le bouton +"), .manual)
                if topic == .manual {
                    VStack(alignment: .leading, spacing: 8) {
                        Hint(
                            localizedText(
                                "Cliquez sur + sous la liste, puis appuyez sur ⇧⌘G. Collez ce chemin et validez avec Entrée."
                            )
                        )
                        Text(verbatim: studio.installation.displayPath)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        Hint(localizedText("Cliquez sur Ouvrir, puis activez Foxpin."))
                        Button(localizedText("Afficher Foxpin dans le Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting([studio.installation.source])
                        }.buttonStyle(ActionStyle(primary: false))
                    }.padding(.leading, 19)
                }
            }
            if item == .capture || item == .microphone {
                entry(
                    item == .capture
                        ? localizedText("macOS demande de rouvrir Foxpin")
                        : localizedText("L’interrupteur est déjà activé"),
                    .restart)
                if topic == .restart {
                    VStack(alignment: .leading, spacing: 8) {
                        Hint(
                            localizedText(
                                "Si macOS le demande, choisissez « Quitter et rouvrir ». Si la fenêtre a disparu, vous pouvez rouvrir Foxpin ici. Vos prises et vos réglages sont conservés."
                            )
                        )
                        Button(localizedText("Fermer et rouvrir Foxpin")) {
                            studio.refreshPermissions()
                            if studio.step(for: item) != .granted {
                                studio.preferences.resumeAccess = item.rawValue
                                studio.installOrRestart(restart: true)
                            }
                        }
                        .disabled(!studio.canRestart).buttonStyle(ActionStyle(primary: false))
                    }.padding(.leading, 19)
                }
            }
        }
        .font(.system(size: 13))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func entry(_ title: String, _ option: Topic) -> some View {
        Button {
            if option != .manual { studio.refreshPermissions() }
            topic = topic == option ? nil : option
        } label: {
            HStack(spacing: 8) {
                Image(systemName: topic == option ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold)).frame(width: 11)
                Text(title)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(Color.muted)
            .accessibilityLabel(title)
            .accessibilityValue(topic == option ? localizedText("Déplié") : localizedText("Replié"))
    }
}
