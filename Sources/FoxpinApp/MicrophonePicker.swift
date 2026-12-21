import FoxpinAudio
import FoxpinCore
import SwiftUI

/// Following macOS is distinct from pinning the device that's currently the default.
struct MicrophonePicker: View {
    @ObservedObject var studio: Studio
    var guided = false
    @State private var detected: MicrophoneInputs?
    @State private var observation: MicrophoneInputObservation?

    private var inputs: MicrophoneInputs? {
        #if DEBUG
            if studio.fixedPreviewPermissions { return studio.previewMicrophones }
        #endif
        return detected
    }

    private func name(_ device: MicrophoneInput) -> String {
        let matches = inputs?.devices.filter { $0.name == device.name } ?? []
        guard matches.count > 1, let index = matches.firstIndex(of: device) else { return device.name }
        return "\(device.name) (\(index + 1))"
    }

    var defaultLabel: String {
        if let inputs, let current = inputs.devices.first(where: { $0.id == inputs.defaultUID }) {
            return localizedText("Par défaut du Mac · %@", name(current))
        }
        return localizedText("Par défaut du Mac")
    }

    var warning: String? {
        guard let inputs else { return nil }
        if let uid = studio.preferences.microphoneUID {
            return inputs.devices.contains { $0.id == uid }
                ? nil : localizedText("Rebranchez le micro choisi ou sélectionnez une autre entrée.")
        }
        return inputs.defaultUID == nil ? localizedText("Aucun microphone détecté") : nil
    }

    var selection: Binding<String?> {
        Binding(
            get: { studio.preferences.microphoneUID },
            set: { uid in
                guard !studio.phase.busy, !studio.requestingMic else { return }
                if let uid, inputs?.devices.contains(where: { $0.id == uid }) != true { return }
                studio.preferences.microphoneUID = uid
            })
    }

    var body: some View {
        VStack(spacing: 9) {
            if guided {
                picker
            } else {
                HStack(spacing: 13) {
                    Image(systemName: "mic").font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.muted).frame(width: 24).accessibilityHidden(true)
                    Text(localizedText("Microphone")).font(.system(size: 13.5, weight: .semibold))
                    Spacer(minLength: 0)
                    picker
                    if warning == nil || studio.step(for: .microphone) != .granted {
                        AccessButton(studio: studio, item: .microphone).fixedSize()
                    }
                }
            }
            if let warning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12)).foregroundStyle(Color.rust)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, guided ? 0 : 16).padding(.vertical, guided ? 0 : 14)
        .onAppear {
            #if DEBUG
                if studio.fixedPreviewPermissions { return }
            #endif
            observation = MicrophoneInputs.observeChanges { detected = .current() }
            detected = .current()
        }
        .onDisappear { observation = nil }
    }

    private var picker: some View {
        Picker(localizedText("Microphone"), selection: selection) {
            Text(verbatim: defaultLabel).tag(String?.none)
            if let uid = selection.wrappedValue, warning != nil || inputs == nil {
                Text(Reason.microphoneUnavailable.message).tag(Optional(uid)).disabled(true)
            }
            if let inputs, !inputs.devices.isEmpty {
                Divider()
                ForEach(inputs.devices) { device in
                    Text(verbatim: name(device)).tag(Optional(device.id))
                }
            }
        }
        .pickerStyle(.menu).labelsHidden()
        .frame(maxWidth: 320)
        .disabled(studio.phase.busy || studio.requestingMic || inputs == nil)
    }
}
