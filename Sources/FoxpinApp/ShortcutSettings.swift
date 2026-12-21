import AppKit
import FoxpinCore
import SwiftUI

struct PointingModifiers: View {
    @ObservedObject var studio: Studio

    var body: some View {
        let selection = studio.preferences.pointingModifiers
        HStack(spacing: 4) {
            key(.control, localizedText("Contrôle"), selection)
            key(.option, localizedText("Option"), selection)
            key(.shift, localizedText("Majuscule"), selection)
            key(.command, localizedText("Commande"), selection)
        }
        .disabled(!studio.settingsAvailable)
    }

    private func key(_ flag: ShortcutModifiers, _ title: String, _ selection: ShortcutModifiers) -> some View {
        let selected = selection.contains(flag)
        return Button {
            studio.preferences.pointingModifiers = selection.symmetricDifference(flag)
        } label: {
            Text(flag.label).font(.system(size: 16, weight: .medium))
                .frame(width: 35, height: 30)
                .foregroundStyle(selected ? Color.actionText : Color.primary)
                .background(selected ? Color.actionFill : Color.controlFill, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .allowsHitTesting(selection != flag)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(title)
    }
}

struct ShortcutSettings: View {
    @ObservedObject var studio: Studio

    private var customized: Bool {
        studio.preferences.pointingModifiers != .option
            || ShortcutAction.allCases.contains { studio.preferences.shortcut($0) != $0.defaultBinding }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                LabelTitle(localizedText("Raccourcis globaux"))
                Spacer()
                Button {
                    studio.restoreShortcuts()
                } label: {
                    Label(localizedText("Rétablir les raccourcis par défaut"), systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
                .foregroundStyle(customized ? Color.rust : Color.muted)
                .disabled(!customized)
            }
            Hint(
                localizedText("Cliquez sur un raccourci et tapez les nouvelles touches. Échap quitte la modification."))
            Card {
                shortcut(.record)
                Rule()
                shortcut(.region)
                Rule()
                shortcut(.undo)
                Rule()
                shortcut(.history)
                Rule()
                shortcut(.escape)
            }
            if !studio.conflicts.isEmpty {
                Readiness(
                    localizedText("Raccourcis indisponibles · %@", studio.conflicts.joined(separator: ", ")), false)
            }
        }
        .disabled(studio.phase.busy || !studio.settingsAvailable)
        .onDisappear { studio.stopShortcutCapture() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            studio.stopShortcutCapture()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            studio.stopShortcutCapture()
        }
    }

    private func shortcut(_ action: ShortcutAction) -> some View {
        let value = studio.preferences.shortcut(action)
        let active = studio.capturingShortcut == action
        let issue = studio.shortcutIssue
        return VStack(alignment: .leading, spacing: 0) {
            Row(
                action.symbol, action.title,
                action == .record ? localizedText("Maintenez le raccourci pour une note rapide.") : "",
                verticalPadding: 8
            ) {
                HStack(spacing: 10) {
                    if active {
                        Button {
                            studio.stopShortcutCapture()
                        } label: {
                            HStack(spacing: 8) {
                                Text(localizedText("Appuyez sur les touches…"))
                                Image(systemName: "xmark.circle.fill")
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.rust).padding(.horizontal, 10).frame(height: 30)
                            .background(Color.mandarine.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.rust))
                        }
                        .buttonStyle(.plain).accessibilityLabel(localizedText("Annuler"))
                    } else {
                        if value != action.defaultBinding {
                            let reset = localizedText("Rétablir %@", action.defaultBinding.label)
                            Button {
                                studio.applyShortcut(action.defaultBinding, to: action)
                            } label: {
                                Image(systemName: "arrow.counterclockwise").foregroundStyle(Color.muted)
                                    .frame(width: 26, height: 28).contentShape(Rectangle())
                            }.buttonStyle(.plain).help(reset).accessibilityLabel(reset)
                        }
                        Button {
                            studio.beginShortcutCapture(action)
                        } label: {
                            HStack(spacing: 8) {
                                Text(value.label).font(.system(size: 14, weight: .semibold, design: .rounded))
                                Image(systemName: "pencil").font(.system(size: 12)).foregroundStyle(Color.muted)
                            }
                            .padding(.horizontal, 10).frame(minWidth: 88, minHeight: 30)
                            .background(Color.controlFill, in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(localizedText("Modifier le raccourci · %@", action.title))
                        .accessibilityValue(value.label)
                        .help(localizedText("Modifier le raccourci · %@", action.title))
                    }
                }
            }
            if let issue, issue.action == action {
                Readiness(issue.message, false).padding(.leading, 53).padding(.bottom, 12)
            }
        }
    }
}
