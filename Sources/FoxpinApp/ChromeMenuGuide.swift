import FoxpinCore
import FoxpinMac
import SwiftUI

/// This reflects a real diagnostic on an authorized site, independently of
/// which components the page exposes. Opening this view never probes Chrome.
struct ChromeJavaScriptStatus: View {
    let report: ChromeReport
    let checking: Bool

    var body: some View {
        HStack(spacing: 10) {
            Label(localizedText("JavaScript via Apple Events"), systemImage: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 13, weight: .medium))
            Spacer(minLength: 0)
            if checking {
                Text(localizedText("Vérification en cours…")).font(.callout).foregroundStyle(Color.muted)
            } else {
                if let time = report.javaScriptCheckedAt {
                    Text(time, style: .time).font(.caption).foregroundStyle(Color.muted)
                }
                Readiness(report.javaScriptLabel, report.javaScript)
            }
        }
        .accessibilityElement(children: .combine)
        .padding(.horizontal, 16).padding(.vertical, 13)
    }
}

struct ChromeGuideDisclosure: View {
    var body: some View {
        DisclosureGroup(localizedText("Afficher le guide JavaScript")) {
            ChromeMenuGuide().padding(.top, 8)
        }
        .font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A local illustration. The Chrome menu language can differ from Foxpin's.
struct ChromeMenuGuide: View {
    @State private var selection: AppLanguage?
    private var language: AppLanguage { selection ?? AppLanguage.current }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(localizedText("Dans Chrome, utilisez la barre des menus du Mac et cochez l’option en bleu."))
                    .font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Menu {
                    Picker(
                        localizedText("Langue des menus de Chrome"),
                        selection: Binding(get: { language }, set: { selection = $0 })
                    ) {
                        ForEach(AppLanguage.allCases, id: \.self) { item in
                            Text(verbatim: item.name).tag(item)
                        }
                    }.pickerStyle(.inline)
                } label: {
                    Label(language.name, systemImage: "globe")
                }.fixedSize().controlSize(.small)
                    .accessibilityLabel(localizedText("Langue des menus de Chrome"))
                    .accessibilityValue(language.name)
                    .help(localizedText("Langue des menus de Chrome"))
            }
            ChromeMenuExample(language: language)
            Hint(
                localizedText(
                    "Cette option permet aux apps autorisées à piloter Chrome d’exécuter du JavaScript. Décochez-la au même endroit pour la désactiver."
                ))
        }
    }
}

private struct ChromeMenuExample: View {
    let language: AppLanguage
    @Environment(\.colorScheme) private var scheme
    private var blue: Color { Color(red: 0.06, green: 0.37, blue: 0.83) }

    // Keep instructions in the app language, even when showing another browser language.
    static func path(_ language: AppLanguage) -> (view: String, developer: String, command: String) {
        AppLanguage.$output.withValue(language) {
            (
                localizedText("Présentation"), localizedText("Options pour les développeurs"),
                localizedText("Autoriser JavaScript dans les événements AppleScript")
            )
        }
    }

    var body: some View {
        let path = Self.path(language)
        let labels = AppLanguage.$output.withValue(language) {
            (
                file: localizedText("Fichier"), edit: language == .ko ? "수정" : localizedText("Édition"),
                history: language == .ko ? "방문 기록" : localizedText("Historique"),
                zoomIn: localizedText("Zoom avant"), zoomOut: localizedText("Zoom arrière"),
                cast: localizedText("Caster…"), source: localizedText("Code source"),
                tools: localizedText("Outils pour les développeurs"), inspect: localizedText("Examiner les éléments"),
                console: localizedText("Console JavaScript")
            )
        }
        VStack(spacing: 0) {
            HStack(spacing: 15) {
                Image(systemName: "apple.logo")
                Text("Chrome").fontWeight(.bold)
                Text(verbatim: labels.file)
                Text(verbatim: labels.edit)
                HStack(spacing: 5) {
                    badge(1)
                    Text(verbatim: path.view).fontWeight(.semibold)
                }.padding(.horizontal, 7).frame(height: 24)
                    .background(Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                Text(verbatim: labels.history)
                Spacer(minLength: 0)
                Image(systemName: "wifi")
                Image(systemName: "magnifyingglass")
            }
            .padding(.horizontal, 14).frame(height: 30)
            .background(Color.sectionFill.opacity(0.8))
            HStack(alignment: .top, spacing: 2) {
                VStack(spacing: 0) {
                    Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(height: 13)
                    item(labels.zoomIn, shortcut: "⌘+")
                    item(labels.zoomOut, shortcut: "⌘−")
                    separator
                    item(labels.cast)
                    separator
                    HStack(spacing: 6) {
                        badge(2)
                        Text(verbatim: path.developer).fontWeight(.medium)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }.padding(.horizontal, 6).frame(height: 25)
                        .foregroundStyle(.white).background(blue, in: RoundedRectangle(cornerRadius: 6))
                }.padding(5).frame(minWidth: 188, maxWidth: 236)
                    .background(menuSurface)
                VStack(spacing: 0) {
                    item(labels.source, shortcut: "⌥⌘U")
                    item(labels.tools, shortcut: "⌥⌘I")
                    item(labels.inspect)
                    item(labels.console, shortcut: "⌥⌘J")
                    separator
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                        Text(verbatim: path.command).fontWeight(.semibold)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        badge(3)
                    }.foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 5)
                        .background(blue, in: RoundedRectangle(cornerRadius: 6))
                }.padding(5).frame(maxWidth: 341).background(menuSurface)
            }.padding(.horizontal, 14).padding(.bottom, 13)
        }
        .font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.86)
        .background(
            LinearGradient(
                colors: [Color.apricot.opacity(0.48), Color.mandarine.opacity(0.19), Color.apricot.opacity(0.36)],
                startPoint: .bottomLeading, endPoint: .topTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.line))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            localizedText(
                "Dans la barre des menus en haut du Mac, ouvrez %@, puis %@ et cochez %@.",
                path.view, path.developer, path.command))
    }

    private var menuSurface: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.sectionFill)
            .shadow(color: .black.opacity(scheme == .dark ? 0.32 : 0.14), radius: 5, y: 3)
    }

    private func badge(_ index: Int) -> some View {
        Text(verbatim: String(index)).font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(Color.actionText).frame(width: 17, height: 17)
            .background(Color.actionFill, in: Circle()).overlay(Circle().strokeBorder(.white.opacity(0.7)))
    }

    private var separator: some View {
        Divider().padding(.horizontal, 7).padding(.vertical, 3)
    }

    private func item(_ label: String, shortcut: String = "") -> some View {
        HStack(spacing: 6) {
            Text(verbatim: label)
            Spacer(minLength: 0)
            Text(verbatim: shortcut).font(.system(size: 11)).foregroundStyle(Color.muted)
        }.frame(height: 20).padding(.leading, 25).padding(.trailing, 7)
    }
}
