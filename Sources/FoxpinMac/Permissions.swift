import AVFoundation
import AppKit
import ApplicationServices

package enum Permissions {
    package static var microphone: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }
    package static var accessibility: Bool { AXIsProcessTrusted() }
    package static var screen: Bool { CGPreflightScreenCaptureAccess() }
    @MainActor package static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
    @MainActor package static func requestScreen() { _ = CGRequestScreenCaptureAccess() }
    package static func requestMic() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }
}

/// A preflight is always read-only. Only a deliberate user action may proceed
/// from .request to a native prompt. AX and Capture don't expose a denial state.
package enum SystemAccess: String, Sendable, CaseIterable {
    case accessibility = "Accessibility"
    case microphone = "Microphone"
    case capture = "ScreenCapture"
    case automation = "Automation"

    package enum Next: Equatable { case granted, request, settings, restricted, chrome }
    package func next(allowed: Bool, asked: Bool, mic: AVAuthorizationStatus, automation: AutomationState) -> Next {
        switch self {
        case .accessibility, .capture:
            if allowed { return .granted }
            return asked ? .settings : .request
        case .microphone:
            switch mic {
            case .authorized: return .granted
            case .notDetermined: return asked ? .settings : .request
            case .denied: return .settings
            default: return .restricted
            }
        case .automation:
            if automation == .denied { return .settings }
            return automation == .authorized ? .granted : .chrome
        }
    }

    package var settingsURL: URL {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(rawValue)")!
    }
}
