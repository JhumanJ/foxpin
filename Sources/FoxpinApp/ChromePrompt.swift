import FoxpinCore
import FoxpinMac
import SwiftUI

/// Settings and the recording bar share a single, explicitly approved connection.
@MainActor struct ChromeConnection {
    var running = { Diagnostics.chromePID != nil }
    var diagnose: (Policy, Bool, String?) async -> ChromeReport = { policy, consent, origin in
        await ChromeProvider.shared.diagnose(policy: policy, consent: consent, expectedOrigin: origin)
    }
    var connect:
        (
            pid_t, @escaping @MainActor @Sendable (DevToolsState) -> Void,
            @escaping @MainActor @Sendable () -> Void
        ) async throws -> Void = { pid, progress, onClose in
            try await ChromeProvider.shared.devTools.connect(pid: pid, progress: progress, onClose: onClose)
        }
    var disconnect = { ChromeProvider.shared.devTools.disconnect() }
}

enum ChromePrompt: Equatable {
    case offer
    case waiting(DevToolsState)
    case failed(String)

    var pending: Bool {
        if case .waiting = self { return true }
        return false
    }

    var message: String {
        switch self {
        case .offer: localizedText("Connecter Chrome pour identifier les composants ?")
        case .waiting(.settings): localizedText("Activez le débogage à distance dans Chrome.")
        case .waiting(.approval): localizedText("Confirmez la connexion dans Chrome.")
        case .waiting: localizedText("Connexion à Chrome…")
        case .failed(let reason): reason
        }
    }
}

struct ChromePromptView: View {
    static let height: CGFloat = 56
    static let compactSize = CGSize(width: 212, height: 38)
    let prompt: ChromePrompt
    let connect: () -> Void
    let dismiss: () -> Void
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 6 : 10) {
            if prompt.pending {
                ProgressView().controlSize(.small).frame(width: 22)
            } else if !compact {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.rust).frame(width: 22)
            }
            Text(compact ? localizedText("Chrome") : prompt.message).font(.system(size: 12.5, weight: .medium))
                .lineLimit(2).minimumScaleFactor(0.85).frame(maxWidth: .infinity, alignment: .leading)
                .help(prompt.message).accessibilityLabel(prompt.message)
            if !prompt.pending {
                Button(action: connect) {
                    Text(prompt == .offer ? localizedText("Connecter") : localizedText("Réessayer"))
                        .font(.system(size: 12, weight: .semibold)).fixedSize()
                        .padding(.horizontal, 12).frame(height: 30)
                        .background(Color.rust, in: Capsule()).foregroundStyle(Color.paper)
                        .contentShape(Capsule())
                }.help(
                    localizedText(
                        "Chrome donne accès au navigateur entier. Foxpin vérifie vos autorisations avant chaque inspection."
                    ))
            }
            let close = prompt.pending ? localizedText("Annuler") : localizedText("Plus tard")
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    .frame(width: 24, height: 30).contentShape(Rectangle())
            }.accessibilityLabel(close).help(close)
        }
        .buttonStyle(.plain).foregroundStyle(Color.ink)
        .padding(.leading, 17).padding(.trailing, 10)
        .frame(width: compact ? Self.compactSize.width : 428, height: compact ? Self.compactSize.height : Self.height)
        .background(Color.paper, in: RoundedRectangle(cornerRadius: 18, style: .circular))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .circular).strokeBorder(Color.ink.opacity(0.16)))
    }
}
