import Foundation

/// Localized text is always evaluated at its point of use. An export can be
/// assembled off the main thread while another language is visible in the UI.
package enum AppLanguage: String, CaseIterable, Codable, Sendable {
    case fr, en, es, de
    case zh = "zh-Hans"
    case ja
    case pt = "pt-BR"
    case it, ko, ru

    package var locale: Locale { Locale(identifier: rawValue) }
    package var name: String {
        switch self {
        case .fr: "Français"
        case .en: "English"
        case .es: "Español"
        case .de: "Deutsch"
        case .zh: "简体中文"
        case .ja: "日本語"
        case .pt: "Português (Brasil)"
        case .it: "Italiano"
        case .ko: "한국어"
        case .ru: "Русский"
        }
    }

    package static func resolve(_ identifiers: [String]) -> Self {
        for identifier in identifiers {
            if let code = Locale(identifier: identifier).language.languageCode?.identifier,
                let language = allCases.first(where: { $0.rawValue.split(separator: "-").first == Substring(code) })
            {
                return language
            }
        }
        return .en
    }

    package static var system: Self { resolve(Locale.preferredLanguages) }
    @TaskLocal package static var output: AppLanguage?
    private static let lock = NSLock()
    private static var interface: Self = {
        guard let value = ProcessInfo.processInfo.environment["FOXPIN_LANGUAGE"] else { return .fr }
        return Self(rawValue: value) ?? .fr
    }()
    package static var current: Self { output ?? lock.withLock { interface } }
    package static func configure(_ language: Self?) {
        let override = ProcessInfo.processInfo.environment["FOXPIN_LANGUAGE"].flatMap(Self.init(rawValue:))
        let choice = language ?? override ?? system
        lock.withLock { interface = choice }
    }

    private static let bundles: [Self: Bundle] = {
        // The helper may be launched via a symlink outside Foxpin.app.
        var roots = [Bundle.main.resourceURL].compactMap { $0 }
        if let executable = Bundle.main.executableURL?.resolvingSymlinksInPath(),
            executable.deletingLastPathComponent().lastPathComponent == "Helpers"
        {
            roots.insert(
                executable.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources"),
                at: 0)
        }
        #if DEBUG
            roots.append(
                URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                    .deletingLastPathComponent().appendingPathComponent("build/Localizations"))
        #endif
        var result: [Self: Bundle] = [:]
        for language in allCases {
            for root in roots {
                let folder = root.appendingPathComponent(language.rawValue + ".lproj")
                if let bundle = Bundle(url: folder),
                    bundle.url(forResource: "Localizable", withExtension: "strings") != nil
                {
                    result[language] = bundle
                    break
                }
            }
        }
        return result
    }()

    package var resources: Bundle? { Self.bundles[self] }
    package func localized(_ key: String) -> String {
        resources?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
}

package func localizedText(_ key: String, _ arguments: CVarArg...) -> String {
    let language = AppLanguage.current
    let format = language.localized(key)
    return arguments.isEmpty ? format : String(format: format, arguments: arguments)
}

package func markerCountText(_ count: Int) -> String {
    let language = AppLanguage.current
    if let bundle = language.resources {
        return String(localized: "\(count) repères", bundle: bundle, locale: language.locale)
    }
    return "\(count) repère" + (count > 1 ? "s" : "")
}
package func daysText(_ count: Int) -> String {
    let language = AppLanguage.current
    if let bundle = language.resources {
        return String(localized: "\(count) jours", bundle: bundle, locale: language.locale)
    }
    return "\(count) jour" + (count > 1 ? "s" : "")
}

package enum DictationLanguage: String, Codable, CaseIterable, Sendable {
    case technical, auto, fr, en, es, de, zh, ja, pt, it, ko, ru
    package var codes: [String] {
        switch self {
        case .technical: ["fr", "en"]
        case .auto: []
        default: [rawValue]
        }
    }
    package var name: String {
        switch self {
        case .technical: localizedText("Français + anglais technique")
        case .auto: localizedText("Automatique")
        default: AppLanguage.resolve(codes).name
        }
    }
    package var supportedLocally: Bool { ![.zh, .ja, .ko].contains(self) }
    package static var limitation: String {
        localizedText("Parakeet ne prend pas en charge cette langue. Choisissez une autre langue ou changez de moteur.")
    }
}
