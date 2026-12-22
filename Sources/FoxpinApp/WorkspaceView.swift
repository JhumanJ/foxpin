import AppKit
import FoxpinCore
import SwiftUI

extension EnvironmentValues {
    var selectionSlide: Animation? { accessibilityReduceMotion ? nil : .smooth(duration: 0.2) }
}

struct WorkspaceView: View {
    @ObservedObject var studio: Studio
    @State private var lastSettings = Screen.permissions
    @State private var tips = false
    @Namespace private var tabPositions
    @Namespace private var settingsPositions
    @Environment(\.selectionSlide) private var selectionSlide

    private enum MainTab { case home, history, settings }
    private var selectedTab: MainTab {
        switch studio.screen {
        case .setup: .home
        case .history: .history
        default: .settings
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            notices
            if studio.screen.isSettings && studio.screen != .permissions && studio.installationError != nil {
                InstallationIssue(studio: studio).padding(.bottom, 12)
            }
            if studio.screen == .history {
                HistoryView(studio: studio)
            } else {
                if studio.screen.isSettings { settingsTabs }
                GeometryReader { area in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 15) {
                            switch studio.screen {
                            case .setup: GuideView(studio: studio)
                            case .permissions: AccessSettings(studio: studio)
                            case .voice: VoiceView(studio: studio)
                            case .gestures: GesturesView(studio: studio)
                            case .chrome: ChromeView(studio: studio)
                            case .privacy: PrivacyView(studio: studio)
                            case .agents: AgentsView(studio: studio)
                            case .history: EmptyView()
                            }
                        }
                        .frame(maxWidth: studio.screen == .setup ? 640 : 712, alignment: .leading)
                        .padding(.horizontal, 32)
                        .padding(.top, studio.screen == .setup ? 10 : 4)
                        .padding(.bottom, 32)
                        .frame(
                            maxWidth: .infinity, minHeight: area.size.height,
                            alignment: studio.screen == .setup ? .center : .top)
                    }.id(studio.screen)
                }
            }
        }
        .environment(\.locale, AppLanguage.current.locale)
        .background(Color.surface)
        .tint(Color.rust)
        .frame(minWidth: 900, minHeight: 610)
        .ignoresSafeArea()
        .onChange(of: studio.screen) { _, tab in
            if tab.isSettings { lastSettings = tab }
        }
        .task(id: studio.waitingFor) {
            if let item = studio.waitingFor { await studio.monitorAccess(item) }
        }
        .disabled(studio.installing)
        .alert(
            localizedText("Où voulez-vous utiliser Foxpin ?"),
            isPresented: Binding(
                get: { studio.locationChoice != nil },
                set: { if !$0 { studio.locationChoice = nil } }),
            presenting: studio.locationChoice
        ) { item in
            Button(localizedText("Installer Foxpin")) { studio.installOrRestart() }.disabled(!studio.canRestart)
            Button(localizedText("Autoriser cette copie")) {
                studio.useCurrentCopy = true
                if item == .automation && studio.report.automation != .denied {
                    studio.diagnose(consent: true)
                } else {
                    studio.ask(item)
                }
            }
            Button(localizedText("Annuler"), role: .cancel) {}
        } message: { _ in
            Text(
                localizedText(
                    "Si vous déplacez cette copie après avoir autorisé l’accès, macOS peut vous le redemander. Installez Foxpin dans vos Applications pour garder le même emplacement."
                )
            )
        }
        .alert(
            localizedText("Remplacer la copie installée ?"),
            isPresented: Binding(
                get: { studio.pendingReplacement != nil },
                set: { if !$0 { studio.pendingReplacement = nil } }),
            presenting: studio.pendingReplacement
        ) { signature in
            Button(localizedText("Remplacer"), role: .destructive) { studio.installOrRestart(approved: signature) }
            Button(localizedText("Annuler"), role: .cancel) {}
        } message: { _ in
            Text(
                localizedText(
                    "La copie précédente de Foxpin sera placée dans la corbeille. Vos prises et réglages seront conservés. macOS peut redemander les accès."
                )
            )
        }
    }

    private var header: some View {
        ZStack {
            HStack(spacing: 8) {
                Image(nsImage: Brand.symbol).resizable().scaledToFit().frame(width: 31, height: 31)
                    .accessibilityHidden(true)
                Text("Foxpin").font(.system(size: 20, weight: .bold, design: .rounded))
                    .help("Foxpin \(Product.version)")
                Spacer()
                Button {
                    tips.toggle()
                } label: {
                    Image(systemName: "keyboard").font(.system(size: 17, weight: .medium))
                        .frame(width: 38, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.muted)
                .help(localizedText("Raccourcis clavier"))
                .accessibilityLabel(localizedText("Raccourcis clavier"))
                .keyboardShortcut("/", modifiers: .command)
                .popover(isPresented: $tips, arrowEdge: .bottom) {
                    ShortcutGuide(studio: studio)
                }
            }
            HStack(spacing: 3) {
                Tab(localizedText("Accueil"), "house", active: selectedTab == .home) {
                    studio.screen = .setup
                }
                .keyboardShortcut("1", modifiers: .command)
                .matchedGeometryEffect(id: MainTab.home, in: tabPositions)
                Tab(localizedText("Historique"), "clock.arrow.circlepath", active: selectedTab == .history) {
                    studio.screen = .history
                    studio.refreshHistory(focus: studio.failureID)
                }
                .keyboardShortcut("2", modifiers: .command)
                .matchedGeometryEffect(id: MainTab.history, in: tabPositions)
                Tab(localizedText("Réglages"), "gearshape", active: selectedTab == .settings) {
                    if !studio.screen.isSettings { studio.screen = lastSettings }
                }
                .keyboardShortcut("3", modifiers: .command)
                .matchedGeometryEffect(id: MainTab.settings, in: tabPositions)
            }
            .background {
                // One shared highlight stays behind every label, even when skipping the middle tab.
                Capsule().fill(Color.elevated)
                    .shadow(color: .black.opacity(0.09), radius: 2, y: 1)
                    .matchedGeometryEffect(id: selectedTab, in: tabPositions, isSource: false)
                    .allowsHitTesting(false)
            }
            .animation(selectionSlide, value: selectedTab)
            .padding(4).background(Color.controlFill, in: Capsule())
        }
        .padding(.top, 27).padding(.bottom, 22).padding(.horizontal, 27)
    }

    private var settingsTabs: some View {
        HStack(spacing: 6) {
            ForEach(Screen.allCases.filter(\.isSettings)) { screen in
                Tab(screen.title, screen.icon, active: studio.screen == screen, secondary: true) {
                    studio.screen = screen
                }
                .matchedGeometryEffect(id: screen, in: settingsPositions)
            }
        }
        .background {
            Capsule().fill(Color.mandarine.opacity(0.11))
                .matchedGeometryEffect(id: studio.screen, in: settingsPositions, isSource: false)
                .allowsHitTesting(false)
        }
        .animation(selectionSlide, value: studio.screen)
        .padding(.bottom, 19)
    }
}

private struct Tab: View {
    var name: String
    var icon: String
    var active: Bool
    var secondary: Bool
    var select: () -> Void
    @State private var hovering = false

    init(_ name: String, _ icon: String, active: Bool, secondary: Bool = false, select: @escaping () -> Void) {
        self.name = name
        self.icon = icon
        self.active = active
        self.secondary = secondary
        self.select = select
    }

    var body: some View {
        Button(action: select) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(active ? Color.rust : Color.muted)
                    .accessibilityHidden(true)
                Text(name).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(active ? (secondary ? Color.rust : Color.primary) : Color.muted)
            .padding(.horizontal, secondary ? 12 : 17)
            .frame(height: 32)
            .background {
                if !active && hovering {
                    Capsule().fill(.primary.opacity(0.045))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct ActionStyle: ButtonStyle {
    var primary = true
    var large = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 14 : 12.5, weight: .semibold))
            .foregroundStyle(primary ? Color.actionText : Color.primary)
            .padding(.horizontal, large ? 21 : 14)
            .frame(height: large ? 42 : 31)
            .background(primary ? Color.actionFill : Color.controlFill, in: Capsule())
            .overlay(Capsule().fill(.black.opacity(configuration.isPressed ? 0.14 : 0)))
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Capsule())
    }
}

private struct ShortcutGuide: View {
    @ObservedObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(localizedText("Raccourcis")).font(.headline)
            entry(localizedText("Commencer ou terminer"), studio.preferences.shortcut(.record).label)
            entry(localizedText("Pointer ou glisser"), localizedText("%@ + clic", studio.preferences.modifiers))
            entry(localizedText("Tracer une zone"), studio.preferences.shortcut(.region).label)
            entry(localizedText("Retirer le dernier repère"), studio.preferences.shortcut(.undo).label)
            entry(localizedText("Terminer et copier"), studio.preferences.shortcut(.escape).label)
            entry(localizedText("Historique"), studio.preferences.shortcut(.history).label)
            Hint(localizedText("⌃ Contrôle     ⌥ Option     ⇧ Maj     ⌘ Commande"))
            if !studio.conflicts.isEmpty {
                Readiness(localizedText("Indisponibles · %@", studio.conflicts.joined(separator: ", ")), false)
            }
            Divider()
            Button(localizedText("Modifier les raccourcis")) {
                dismiss()
                studio.screen = .gestures
            }.buttonStyle(.plain).foregroundStyle(Color.rust)
        }.frame(width: 312).padding(20)
    }
    private func entry(_ action: String, _ key: String) -> some View {
        HStack {
            Text(action)
            Spacer()
            KeyBadge(key).fixedSize()
        }
    }
}
