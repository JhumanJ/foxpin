import FoxpinCore
import SwiftUI

/// Never display provider response bodies. Both the probe and history use the same local advice.
struct OpenAIErrorView: View {
    let reason: Reason
    var openVoiceSettings: (() -> Void)?

    private var advice: String? {
        switch reason {
        case .missingKey, .rejectedKey:
            localizedText("Vérifiez que la clé est complète, active et associée au bon projet.")
        case .keychainRead:
            localizedText("Déverrouillez le Trousseau et autorisez Foxpin à lire la clé.")
        case .openAIPermission:
            localizedText("Vérifiez que la clé et le projet autorisent la transcription audio.")
        case .openAICredits, .openAIQuota:
            localizedText("Vérifiez le solde et la facturation de l’API. Un abonnement ChatGPT ne couvre pas l’API.")
        case .openAISpendingLimit:
            localizedText("Vérifiez les limites de dépenses de la clé, du projet ou de l’organisation.")
        case .openAIModel:
            localizedText("Vérifiez que le projet a accès au modèle gpt-transcribe.")
        case .rateLimit:
            localizedText("Attendez un instant avant de réessayer.")
        case .network:
            localizedText("Vérifiez votre connexion Internet, puis réessayez.")
        case .timeout:
            localizedText("OpenAI n’a pas répondu à temps. Réessayez dans un instant.")
        case .server:
            localizedText("Le service OpenAI rencontre un problème. Réessayez plus tard.")
        case .transcriptionRefused:
            localizedText("Vérifiez les droits du projet et les paramètres de transcription.")
        case .invalidResponse, .emptyResponse:
            localizedText("OpenAI n’a pas renvoyé de résultat exploitable. Réessayez.")
        default: nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Readiness(reason.message, false)
            if let advice { Hint(advice) }
            switch reason {
            case .openAICredits, .openAIQuota:
                link(localizedText("Facturation de l’API"), "https://platform.openai.com/settings/organization/billing")
            case .openAISpendingLimit:
                link(localizedText("Limites de l’API"), "https://platform.openai.com/settings/organization/limits")
            case .missingKey, .keychainRead, .rejectedKey, .openAIPermission, .openAIModel, .transcriptionRefused:
                if let openVoiceSettings {
                    Button(
                        [localizedText("Réglages"), Screen.voice.title].joined(separator: " › "),
                        action: openVoiceSettings
                    )
                    .buttonStyle(.link).font(.callout)
                }
            default: EmptyView()
            }
        }.fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }

    private func link(_ title: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "arrow.up.right").font(.caption2).accessibilityHidden(true)
            }
        }.font(.callout).foregroundStyle(Color.rust).help(url)
    }
}
