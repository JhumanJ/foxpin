import Foundation
import FoxpinCore

enum Screen: String, CaseIterable, Identifiable {
    case setup = "Accueil"
    case history = "Historique"
    case permissions = "Accès"
    case voice = "Voix"
    case gestures = "Pointage"
    case chrome = "Chrome"
    case privacy = "Confidentialité"
    case agents = "Agents"
    var isSettings: Bool { self != .setup && self != .history }
    var id: String { rawValue }
    var title: String {
        switch self {
        case .setup: localizedText("Accueil")
        case .history: localizedText("Historique")
        case .permissions: localizedText("Accès")
        case .voice: localizedText("Voix")
        case .gestures: localizedText("Pointage")
        case .chrome: localizedText("Chrome")
        case .privacy: localizedText("Confidentialité")
        case .agents: localizedText("Agents")
        }
    }
    var icon: String {
        switch self {
        case .setup: "sparkles"
        case .history: "clock.arrow.circlepath"
        case .permissions: "lock.open"
        case .voice: "waveform"
        case .gestures: "cursorarrow.rays"
        case .chrome: "globe"
        case .privacy: "lock.shield"
        case .agents: "terminal"
        }
    }
}
