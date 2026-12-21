import AVFoundation
import AppKit
import FoxpinCore
import FoxpinMac
import SwiftUI

struct VoiceView: View {
    @ObservedObject var studio: Studio
    var body: some View {
        VoiceEngineEditor(studio: studio)
        LanguageSettings(studio: studio)
        LabelTitle(localizedText("Enregistrement"))
        Card {
            Row("mic", localizedText("Microphone"), localizedText("Foxpin utilise l’entrée audio par défaut du Mac.")) {
                AccessButton(studio: studio, item: .microphone)
            }
        }
        HStack(spacing: 16) {
            Hint(localizedText("Vous pouvez relancer une transcription interrompue depuis l’historique."))
            Spacer()
            if studio.voiceReady {
                Button(localizedText("Retour à l’accueil")) { studio.screen = .setup }.buttonStyle(
                    ActionStyle(primary: false))
            }
        }
    }

}

struct VoiceEngineEditor: View {
    @ObservedObject var studio: Studio
    var guided = false
    @State private var key = ""
    @State private var remove = false
    var body: some View {
        HStack {
            if !guided {
                LabelTitle(localizedText("Moteur de transcription"))
                Spacer()
            }
            ChoiceBar(
                "OpenAI", localizedText("Parakeet sur ce Mac"),
                second: Binding(
                    get: { studio.preferences.engine == .local },
                    set: { studio.preferences.engine = $0 ? .local : .openAI }
                )
            ).disabled(studio.phase.busy)
        }
        if studio.preferences.engine == .openAI {
            Card {
                Row(
                    "waveform", "OpenAI · gpt-transcribe",
                    localizedText(
                        "À l’arrêt, l’audio et vos indications de langue et de vocabulaire sont envoyés à OpenAI. Les captures et les cibles restent sur le Mac."
                    )
                ) {
                    Readiness(
                        studio.hasKey ? localizedText("Clé disponible") : localizedText("Sans clé"),
                        studio.hasKey ? true : nil)
                }
                Rule()
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SecureField(
                            studio.hasKey ? localizedText("Remplacer la clé OpenAI") : localizedText("Clé API OpenAI"),
                            text: $key
                        )
                        .textFieldStyle(SoftFieldStyle()).onSubmit { save() }
                        Button(localizedText("Enregistrer")) { save() }.disabled(
                            key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                        .buttonStyle(ActionStyle())
                    }
                    HStack {
                        Hint(localizedText("Clé stockée dans le Trousseau de ce Mac."))
                        Spacer()
                        if studio.hasKey {
                            Button(localizedText("Supprimer la clé"), role: .destructive) { remove = true }.controlSize(
                                .small)
                        }
                    }
                }.padding(16)
            }.confirmationDialog(localizedText("Supprimer la clé du Trousseau ?"), isPresented: $remove) {
                Button(localizedText("Supprimer"), role: .destructive) {
                    studio.storeKey("")
                    key = ""
                }
            }
            if !guided {
                Card {
                    TextSetting(
                        label: localizedText("Glossaire facultatif"),
                        hint: localizedText(
                            "Séparez les termes par une virgule. 60 termes maximum, 80 caractères par terme."),
                        placeholder: "Vue, Nuxt, OpnForm, RayDocs", value: $studio.preferences.glossary)
                }
            }
        } else {
            Card {
                Row(
                    "cpu", "Parakeet Ultra",
                    localizedText(
                        "L’audio reste sur ce Mac. Un téléchargement d’environ 630 Mo permet de dicter hors ligne avec les temps par mot."
                    )
                ) {
                    if studio.hasModel {
                        Readiness(localizedText("Installé"), true)
                    } else {
                        Button(
                            studio.downloading
                                ? localizedText("En cours…")
                                : studio.modelCheckFailed ? localizedText("Réessayer") : localizedText("Télécharger")
                        ) { studio.downloadModel() }.disabled(
                            studio.downloading
                        ).buttonStyle(ActionStyle())
                    }
                }
                if studio.modelCheckFailed {
                    Button(localizedText("Afficher les modèles dans le Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([
                            studio.archive.root.appendingPathComponent("models")
                        ])
                    }.buttonStyle(.plain).foregroundStyle(Color.rust).padding(.leading, 52).padding(.bottom, 14)
                }
                if studio.downloading {
                    if studio.compilingModel {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(localizedText("Préparation du modèle sur ce Mac…")).foregroundStyle(Color.muted)
                        }.padding(16)
                    } else {
                        ProgressView(value: studio.downloadProgress) {
                            HStack {
                                Text(localizedText("Téléchargement de Parakeet"))
                                Spacer()
                                Text(studio.downloadProgress, format: .percent.precision(.fractionLength(0)))
                                    .monospacedDigit()
                            }
                        }.padding(16)
                    }
                }
            }
        }
    }
    private func save() {
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        studio.storeKey(key)
        key = ""
    }
}

struct GesturesView: View {
    @ObservedObject var studio: Studio
    var body: some View {
        Card {
            Row(
                "hand.point.up.left", localizedText("Accessibilité"),
                studio.access
                    ? localizedText("Accès autorisé. La pastille confirme le pointage à chaque prise.")
                    : localizedText("Tant que le pointage est suspendu, vos clics restent actifs.")
            ) {
                AccessButton(studio: studio, item: .accessibility)
            }
            Rule()
            Row(
                "cursorarrow", localizedText("Geste de pointage"),
                localizedText(
                    "Choisissez les touches à maintenir pour cliquer ou glisser pendant une prise.")
            ) {
                PointingModifiers(studio: studio)
            }
            Rule()
            Row(
                "arrow.triangle.branch", localizedText("Enregistrer la navigation sur ce Mac"),
                localizedText(
                    "Uniquement pendant une prise. Clics, défilements et changements d’app restent dans la chronologie locale. Sur les sites autorisés, Foxpin peut aussi relever la page et les dialogues."
                )
            ) {
                Toggle(localizedText("Navigation"), isOn: $studio.preferences.navigation).toggleStyle(.switch)
                    .labelsHidden()
            }
        }.disabled(studio.phase.busy)
        ShortcutSettings(studio: studio)
    }
}
