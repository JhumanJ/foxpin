import FoxpinCore
import FoxpinMac
import SwiftUI

struct DevToolsHint: View {
    let state: DevToolsState
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch state {
            case .offline, .settings:
                Hint(localizedText("Activez le débogage à distance, puis acceptez la connexion dans Chrome."))
                Text(verbatim: "chrome://inspect/#remote-debugging")
                    .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                Hint(
                    localizedText(
                        "Chrome donne accès au navigateur entier. Foxpin vérifie vos autorisations avant chaque inspection."
                    ))
            case .approval:
                Hint(
                    localizedText(
                        "Confirmez la demande dans Chrome. Une seule connexion suffit pour tous les sites autorisés."))
            case .connected:
                Hint(localizedText("Le diagnostic vérifie l’onglet actif de la première fenêtre Chrome."))
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DevToolsPanel: View {
    @ObservedObject var studio: Studio
    private var connected: Bool { studio.devTools == .connected }

    var body: some View {
        Card {
            HStack(spacing: 12) {
                Label("Chrome DevTools", systemImage: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 13, weight: .medium))
                if connected {
                    Readiness(localizedText("Connecté"), true)
                } else if studio.report.reason == .devToolsDisconnected && !studio.diagnosing {
                    Readiness(localizedText("DevTools déconnecté"), false)
                }
                Spacer(minLength: 0)
                if studio.diagnosing {
                    ProgressView().controlSize(.small)
                    if !connected {
                        Button(localizedText("Annuler")) { studio.disconnectChrome() }
                            .buttonStyle(ActionStyle(primary: false))
                    }
                } else {
                    if connected {
                        Button(localizedText("Déconnecter")) { studio.disconnectChrome() }
                            .buttonStyle(ActionStyle(primary: false))
                    }
                    Button(connected ? localizedText("Vérifier à nouveau") : localizedText("Connecter DevTools")) {
                        studio.diagnose(consent: true)
                    }.buttonStyle(ActionStyle()).disabled(studio.phase.busy)
                }
            }.padding(.horizontal, 16).padding(.top, 14)
            DevToolsHint(state: studio.devTools)
                .padding(.horizontal, 16).padding(.bottom, 14)
        }
    }
}
