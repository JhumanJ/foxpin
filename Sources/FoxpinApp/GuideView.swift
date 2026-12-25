import AVFoundation
import AppKit
import FoxpinCore
import FoxpinMac
import SwiftUI

struct VoiceView: View {
    @ObservedObject var studio: Studio
    var body: some View {
        LabelTitle(localizedText("Enregistrement"))
        Card {
            MicrophonePicker(studio: studio)
        }
        VoiceEngineEditor(studio: studio)
        LanguageSettings(studio: studio)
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
    static let apiKeysURL = URL(string: "https://platform.openai.com/api-keys")!
    var body: some View {
        HStack {
            if !guided {
                LabelTitle(localizedText("Moteur de transcription"))
                Spacer()
            }
            ChoiceBar(
                studio.preferences.dictationLanguage.supportedLocally
                    ? localizedText("Parakeet · Recommandé") : localizedText("Parakeet sur ce Mac"),
                "OpenAI",
                second: Binding(
                    get: { studio.preferences.engine == .openAI },
                    set: { studio.preferences.engine = $0 ? .openAI : .local }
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
                    Label(
                        studio.hasKey ? localizedText("Clé enregistrée") : localizedText("Sans clé"),
                        systemImage: studio.hasKey ? "key.fill" : "key"
                    ).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.muted)
                }
                Rule()
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SecureField(
                            studio.hasKey ? localizedText("Remplacer la clé OpenAI") : localizedText("Clé API OpenAI"),
                            text: Binding(
                                get: { key },
                                set: { value in
                                    studio.clearConnectionTest()
                                    key = value
                                })
                        )
                        .textFieldStyle(SoftFieldStyle()).onSubmit { save() }
                        Button(localizedText("Enregistrer")) { save() }
                            .disabled(!canSave).buttonStyle(ActionStyle())
                    }
                    HStack {
                        Link(destination: Self.apiKeysURL) {
                            HStack(spacing: 4) {
                                Text(localizedText("Créer une clé OpenAI"))
                                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                                    .accessibilityHidden(true)
                            }
                        }
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.rust)
                        .help(Self.apiKeysURL.absoluteString)
                        Spacer(minLength: 4)
                        Hint(localizedText("Enregistrement dans le Trousseau de ce Mac."))
                        if studio.hasKey {
                            Button(localizedText("Supprimer la clé"), role: .destructive) { remove = true }.controlSize(
                                .small)
                        }
                    }
                    Divider().padding(.vertical, 2)
                    connectionControl
                }.padding(16)
            }.confirmationDialog(localizedText("Supprimer la clé du Trousseau ?"), isPresented: $remove) {
                Button(localizedText("Supprimer"), role: .destructive) {
                    if studio.storeKey("") { key = "" }
                }
            }.onDisappear { studio.clearConnectionTest() }
            if !guided {
                Card {
                    TextSetting(
                        label: localizedText("Glossaire facultatif"),
                        hint: localizedText(
                            "Séparez les termes par une virgule. 60 termes maximum, 80 caractères par terme."),
                        placeholder: "Vue, Nuxt, OpnForm, RayDocs", value: $studio.preferences.glossary)
                }
            }
        } else if guided && !studio.preferences.dictationLanguage.supportedLocally {
            Card {
                Row("cpu", "Parakeet Ultra", DictationLanguage.limitation) {
                    Button(localizedText("Langues")) { studio.screen = .voice }
                        .buttonStyle(ActionStyle(primary: false))
                }
            }
        } else {
            ParakeetCard(studio: studio)
        }
    }
    private var canSave: Bool {
        studio.connectionTest != .testing && !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    private func save() {
        if canSave, studio.storeKey(key) { key = "" }
    }
    @ViewBuilder private var connectionControl: some View {
        HStack(spacing: 14) {
            Button {
                studio.testConnection(draft: key)
            } label: {
                if studio.connectionTest == .testing {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(localizedText("Test en cours…"))
                    }
                } else {
                    Text(localizedText("Tester la connexion"))
                }
            }
            .buttonStyle(ActionStyle(primary: false)).fixedSize()
            .disabled(!studio.canTestConnection(draft: key))
            VStack(alignment: .leading, spacing: 3) {
                Hint(
                    localizedText(
                        "Le test envoie une seconde de silence à OpenAI, sans utiliser le micro. Des frais API peuvent s’appliquer."
                    ))
                if !key.isEmpty && studio.connectionTest != .success {
                    Hint(localizedText("Le test utilise la clé saisie sans l’enregistrer."))
                }
            }
        }
        switch studio.connectionTest {
        case .success:
            Readiness(
                key.isEmpty
                    ? localizedText("Connexion réussie")
                    : localizedText("OpenAI a accepté le test. Enregistrez cette clé pour l’utiliser."), true)
        case .failure(let reason):
            OpenAIErrorView(reason: reason)
        case .idle, .testing: EmptyView()
        }
    }
}

private struct ParakeetCard: View {
    @ObservedObject var studio: Studio
    @State private var confirmRemoval = false

    var body: some View {
        Card {
            Row(
                "cpu", "Parakeet Ultra",
                localizedText(
                    "Dictée hors ligne sur ce Mac (environ 630 Mo à télécharger). Foxpin place les repères entre les mots au plus près de chaque clic."
                )
            ) {
                switch studio.modelActivity {
                case .transfer, .preparing:
                    Button(localizedText("Annuler")) { studio.cancelModelDownload() }
                        .buttonStyle(ActionStyle(primary: false))
                case .cancelling: activity(localizedText("Annulation…"))
                case .removing: activity(localizedText("Suppression…"))
                case .idle:
                    if studio.hasModel {
                        Readiness(localizedText("Installé"), true)
                    } else {
                        Button(downloadTitle) { studio.downloadModel() }
                            .buttonStyle(ActionStyle()).disabled(!studio.canManageModel)
                    }
                }
            }
            switch studio.modelActivity {
            case .transfer(let fraction) where fraction > 0:
                ProgressView(value: fraction) {
                    HStack {
                        Text(localizedText("Téléchargement de Parakeet"))
                        Spacer()
                        Text(fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                    }
                }.padding(.horizontal, 16).padding(.bottom, 14)
            case .transfer:
                status(localizedText("Connexion au serveur…"))
            case .preparing:
                status(localizedText("Préparation du modèle sur ce Mac…"))
            case .idle where studio.modelState != .missing:
                Rule()
                HStack(spacing: 12) {
                    if studio.modelCheckFailed {
                        Button(localizedText("Afficher les modèles dans le Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting([
                                studio.archive.root.appendingPathComponent("models")
                            ])
                        }.buttonStyle(.plain).foregroundStyle(Color.rust)
                    } else if studio.modelState == .partial {
                        Hint(localizedText("Téléchargement partiel"))
                    }
                    Spacer()
                    Button(role: .destructive) {
                        confirmRemoval = true
                    } label: {
                        Label(localizedText("Supprimer le modèle"), systemImage: "trash")
                    }
                    .buttonStyle(.borderless).foregroundStyle(.red)
                    .disabled(!studio.canManageModel)
                    .confirmationDialog(
                        localizedText("Supprimer Parakeet de ce Mac ?"), isPresented: $confirmRemoval,
                        titleVisibility: .visible
                    ) {
                        Button(localizedText("Supprimer"), role: .destructive) { studio.removeModel() }
                        Button(localizedText("Annuler"), role: .cancel) {}
                    } message: {
                        Text(
                            localizedText(
                                "Seuls les fichiers de Parakeet seront supprimés. Vos prises et vos réglages sont conservés."
                            ))
                    }
                }
                .font(.system(size: 12, weight: .medium)).padding(.leading, 53).padding(.trailing, 16)
                .padding(.vertical, 12)
            default: EmptyView()
            }
        }
    }

    private var downloadTitle: String {
        if studio.modelCheckFailed { return localizedText("Réessayer") }
        return studio.modelState == .partial ? localizedText("Reprendre") : localizedText("Télécharger")
    }

    private func activity(_ label: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(label).font(.callout).foregroundStyle(Color.muted)
        }
    }

    private func status(_ label: String) -> some View {
        activity(label).padding(.leading, 53).padding(.bottom, 14)
    }
}

struct GesturesView: View {
    @ObservedObject var studio: Studio
    var body: some View {
        Card {
            Row(
                "hand.point.up.left", localizedText("Accessibilité"),
                studio.access
                    ? localizedText("Accès autorisé. Le menu Foxpin indique si le pointage est actif.")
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
            PillSettings(studio: studio)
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

struct PillSettings: View {
    @ObservedObject var studio: Studio

    var body: some View {
        let title = localizedText("Affichage pendant la prise")
        Row(
            "rectangle.bottomthird.inset.filled", title,
            studio.preferences.pillMode == .hidden
                ? localizedText("Le chrono et les commandes restent dans la barre des menus.")
                : localizedText(
                    "Placez le bandeau où vous voulez. Pour le réduire, glissez le pointeur jusqu’au bord gauche ou droit."
                )
        ) {
            HStack(spacing: 10) {
                if studio.preferences.pillPositions != nil {
                    Button {
                        studio.preferences.pillPositions = nil
                    } label: {
                        Image(systemName: "arrow.counterclockwise").frame(width: 24, height: 28)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(Color.muted)
                        .help(localizedText("Réinitialiser les positions du bandeau"))
                        .accessibilityLabel(localizedText("Réinitialiser les positions du bandeau"))
                }
                Picker(title, selection: $studio.preferences.pillMode) {
                    Text(localizedText("Compact")).tag(PillMode.compact)
                    Text(localizedText("Mini")).tag(PillMode.mini)
                    Text(localizedText("Masqué")).tag(PillMode.hidden)
                }.pickerStyle(.segmented).labelsHidden()
            }
        }.disabled(!studio.settingsAvailable)
    }
}
