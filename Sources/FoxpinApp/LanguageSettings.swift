import FoxpinCore
import SwiftUI

struct LanguageSettings: View {
    @ObservedObject var studio: Studio

    var body: some View {
        LabelTitle(localizedText("Langues"))
        Card {
            Row("globe", localizedText("Interface")) {
                Picker(localizedText("Interface"), selection: $studio.preferences.interfaceLanguage) {
                    Text(localizedText("Selon macOS")).tag(AppLanguage?.none)
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(verbatim: language.name).tag(Optional(language))
                    }
                }
            }
            Rule()
            Row("waveform", localizedText("Dictée"), localizedText("La dictée reste dans sa langue d’origine.")) {
                Picker(localizedText("Dictée"), selection: $studio.preferences.dictationLanguage) {
                    ForEach(DictationLanguage.allCases, id: \.self) { language in
                        Text(verbatim: language.name).tag(language)
                    }
                }
            }
            if studio.preferences.engine == .local {
                let language = studio.preferences.dictationLanguage
                if !language.supportedLocally {
                    Label(DictationLanguage.limitation, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.rust).padding(.horizontal).padding(.bottom)
                } else {
                    Hint(
                        localizedText(
                            "Parakeet détecte la langue. Le choix sert de filtre d’écriture, sans imposer une langue.")
                    )
                    .padding(.horizontal).padding(.bottom)
                }
            }
            Rule()
            Row(
                "text.bubble", localizedText("Métadonnées pour les agents"),
                localizedText("Libellés et consignes des prochains exports.")
            ) {
                Picker(localizedText("Métadonnées pour les agents"), selection: $studio.preferences.metadataLanguage) {
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(verbatim: language.name).tag(language)
                    }
                }
            }
        }
        .labelsHidden()
        .disabled(studio.phase.busy)
    }
}
