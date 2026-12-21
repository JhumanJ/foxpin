import AVFoundation
import AppKit
import ApplicationServices
import FoxpinCore

package enum AutomationState: String, Sendable {
    case notRunning, untested, authorized, consentRequired, denied, unavailable
    package var label: String {
        switch self {
        case .notRunning: localizedText("Chrome fermé")
        case .untested: localizedText("Non testé")
        case .authorized: localizedText("Autorisée")
        case .consentRequired: localizedText("Autorisation à demander")
        case .denied: localizedText("Accès refusé")
        case .unavailable: localizedText("Indisponible")
        }
    }
}

package enum Diagnostics {
    package static var chromePID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: ChromeEvents.bundleID).first(where: {
            !$0.isTerminated
        })?.processIdentifier
    }
    package static func automation(request: Bool = false) -> AutomationState {
        guard let pid = chromePID else { return .notRunning }
        switch ChromeEvents.permission(pid: pid, request: request) {
        case 0: return .authorized
        case -1744: return .consentRequired
        case -1743: return .denied
        default: return .unavailable
        }
    }
    package static func report() -> String {
        let mic: String
        switch Permissions.microphone {
        case .notDetermined: mic = localizedText("non demandé")
        case .authorized: mic = localizedText("autorisé")
        default: mic = localizedText("indisponible")
        }
        let js = Resources.directory.appendingPathComponent("Inspect.js")
        return [
            localizedText("Foxpin %@ · schéma %lld", Product.version, Product.schema),
            localizedText("Micro") + " · \(mic)",
            localizedText("Accessibilité")
                + " · \(Permissions.accessibility ? localizedText("accordée") : localizedText("non accordée"))",
            localizedText("Capture écran")
                + " · \(Permissions.screen ? localizedText("accordée") : localizedText("non accordée"))",
            localizedText("Automatisation") + " · \(automation().label)",
            localizedText("Extracteur")
                + " · \(FileManager.default.isReadableFile(atPath:js.path) ? localizedText("inclus") : localizedText("absent"))",
            "Skill · \(FileManager.default.isReadableFile(atPath:Resources.skill.path) ? localizedText("inclus") : localizedText("absent"))",
        ].joined(separator: "\n")
    }
}
