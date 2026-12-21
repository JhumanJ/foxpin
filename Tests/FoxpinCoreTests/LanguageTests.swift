import Foundation
import FoxpinAudio
import Testing

@testable import FoxpinCore

struct LanguageTests {
    @Test func newAndMigratedPreferences() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let fresh = try Preferences.load(root: home)
        #expect(fresh.engine == .local && fresh.dictationLanguage.supportedLocally)
        #expect(
            fresh.interfaceLanguage == nil && fresh.metadataLanguage == .en && fresh.dictationLanguage == .technical)
        #expect(fresh.navigation)
        #expect(fresh.retention == 7 && fresh.keepAudio && fresh.audioRetention == 1)
        #expect(AppLanguage.resolve(["sv", "zh-Hans-CN"]) == .zh)
        #expect(AppLanguage.resolve(["pt-PT"]) == .pt)
        #expect(AppLanguage.resolve(["fr-CA"]) == .fr)
        let url = home.appendingPathComponent("preferences.json")
        for automatic in [false, true] {
            var legacy = try #require(
                JSONSerialization.jsonObject(with: Coding.encoder.encode(fresh)) as? [String: Any])
            for key in ["dictationLanguage", "metadataLanguage", "audioRetention"] { legacy.removeValue(forKey: key) }
            legacy["autoLanguage"] = automatic
            legacy["engine"] = Engine.openAI.rawValue
            legacy["keepAudio"] = automatic
            legacy["navigation"] = automatic
            legacy["retention"] = 14
            let bytes = try JSONSerialization.data(withJSONObject: legacy)
            try bytes.write(to: url)
            var migrated = try Preferences.load(root: home)
            #expect(migrated.engine == .openAI)
            #expect(migrated.navigation == automatic)
            #expect(migrated.retention == 14 && migrated.keepAudio == automatic && migrated.audioRetention == 1)
            #expect(migrated.metadataLanguage == .fr && migrated.dictationLanguage == (automatic ? .auto : .technical))
            #expect(try Data(contentsOf: url) == bytes)
            migrated.interfaceLanguage = .it
            migrated.dictationLanguage = .de
            migrated.metadataLanguage = .ja
            migrated.audioRetention = 3
            try migrated.save(root: home)
            #expect(try Preferences.load(root: home) == migrated)
            migrated.audioRetention = 8
            try Coding.encoder.encode(migrated).write(to: url)
            #expect(throws: ArchiveError.invalid) { try Preferences.load(root: home) }
        }
    }

    @Test func savedVoiceEngineSurvivesReopeningAndLanguageChanges() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        var settings = try Preferences.load(root: home)
        for engine in [Engine.openAI, .local] {
            settings.engine = engine
            for language in [DictationLanguage.ja, .ko, .zh, .fr, .auto] {
                settings.dictationLanguage = language
                try settings.save(root: home)
                let saved = try Preferences.load(root: home)
                #expect(saved.engine == engine && saved.dictationLanguage == language)
            }
        }
    }

    @Test func tenOutputLanguagesKeepObservedDataAndCommands() throws {
        var exports = Set<String>()
        var titles = Set<Substring>()
        var filters = Set<Substring>()
        for language in AppLanguage.allCases {
            _ = try #require(language.resources)
            var s = try Funds.sample().session
            s.metadataLanguage = language
            s.markers[1].assets.crop = Assets.path(2, full: false)
            s.warnings.append(.audioInterrupted)
            let export = AppLanguage.$output.withValue(.it) { Composer.render(s) }
            exports.insert(export)
            let lines = export.split(separator: "\n")
            titles.insert(try #require(lines.first { $0.hasPrefix("**Foxpin CLI · ") && $0.hasSuffix("**") }))
            let filter = try #require(lines.first { $0.contains("`--components`") })
            filters.insert(filter)
            for flag in ["--dom", "--css", "--ax"] { #expect(filter.contains("`\(flag)`")) }
            #expect(export.contains("\n`foxpin inspect \(s.id) {numeroRepere}`\n"))
            #expect(
                export.contains(language.localized("Remplace {numeroRepere} par le numéro souhaité (ex. 2 pour #2).")))
            #expect(
                export.contains(language.localized("inspect accepte plusieurs numéros (ex. 2 5) ou --all pour tous.")))
            #expect(export.contains("## " + language.localized("Repères")))
            #expect(export.contains(language.localized("Prise interrompue. La fin de la dictée peut manquer.")))
            let detail = AppLanguage.$output.withValue(language) { localizedText("même cible que #%lld", 2) }
            let largeNumber = AppLanguage.$output.withValue(language) { localizedText("même cible que #%lld", 12345) }
            #expect(largeNumber.contains("#12345"))
            #expect(detail.contains("#2") && export.contains(detail))
            for token in [
                "Dans ce tableau [#1]", "BIC", "Identifiant", "text-neutral-900", "DataTable.vue",
                "`foxpin timeline \(s.id)`", "`foxpin screenshot \(s.id) {numeroRepere}` · 📷 [#2]",
            ] {
                #expect(export.contains(token))
            }
            #expect(!export.contains("00:") && !export.contains("%lld") && !export.contains("%@"))
        }
        #expect(exports.count == 10)
        #expect(titles.count == 10)
        #expect(filters.count == 10)
    }

    @Test func localizedPluralForms() {
        for (locale, count, days, markers) in [
            (AppLanguage.fr, 1, "1 jour", "1 repère"), (.en, 2, "2 days", "2 markers"), (.ru, 2, "2 дня", "2 метки"),
            (.ru, 7, "7 дней", "7 меток"), (.ja, 1, "1日", "マーカー 1 個"),
        ] {
            AppLanguage.$output.withValue(locale) {
                #expect(daysText(count) == days)
                #expect(markerCountText(count) == markers)
            }
        }
    }

    @Test func allProviderHintsAndMissingLocalScripts() async throws {
        for mode in DictationLanguage.allCases {
            let engine = OpenAIEngine(
                key: "fake", language: mode,
                transport: { request in
                    let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
                    #expect(body.components(separatedBy: "languages[]").count == mode.codes.count + 1)
                    for code in mode.codes { #expect(body.contains("\r\n\(code)\r\n")) }
                    return HTTPReply(200, Data(#"{"text":"Keep This."}"#.utf8))
                })
            let response = try await engine.recognize([0.03][...])
            #expect(response.text == "Keep This.")
            let local = Parakeet(language: mode)
            if [.ja, .ko, .zh].contains(mode) {
                #expect(throws: Reason.localLanguage) { try local.languageHint }
                await #expect(throws: Reason.localLanguage) { try await local.recognize([0.03][...]) }
            } else {
                #expect(try local.languageHint == mode.codes.first)
            }
        }
    }

    @Test @MainActor func threeIndependentLanguagesOnFirstTakeAndRetry() async throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        var p = Preferences()
        p.interfaceLanguage = .de
        p.dictationLanguage = .es
        p.metadataLanguage = .en
        try p.save(root: home)
        let config = try Preferences.load(root: home)
        let finalizer = Finalizer(archive: ArchiveStore(root: home), compress: { _ in Data([1]) })
        let t = Timeline(engine: .openAI, dictation: config.dictationLanguage, metadata: config.metadataLanguage)
        _ = t.reserve(point: Point(122, 202), offset: 440)
        let samples = [Float](repeating: 0.03, count: 24000)
        let engine = OpenAIEngine(
            key: "fake", language: config.dictationLanguage,
            transport: { request in
                #expect(String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("\r\nes\r\n"))
                return HTTPReply(200, Data(#"{"text":"Mueve este botón."}"#.utf8))
            })
        try await AppLanguage.$output.withValue(config.interfaceLanguage) {
            #expect(AppLanguage.current == .de)
            let result = await finalizer.stop(
                t, samples: samples, durationMs: 1500, engine: engine, keepAudio: true, budgetMs: 1)
            guard case .archived(let saved) = result else {
                Issue.record("No archive")
                return
            }
            #expect(saved.prompt.contains("Mueve este botón.") && saved.prompt.contains("## Markers"))
            #expect(saved.session.dictationLanguage == .es && saved.session.metadataLanguage == .en)
            let retry = try await finalizer.retry(
                saved.session.id, engine: engine, keepAudio: false, dictation: .es, metadata: .fr,
                decompress: { _ in samples })
            guard case .archived(let updated) = retry else {
                Issue.record("Retry did not save")
                return
            }
            #expect(updated.prompt.contains("Mueve este botón.") && updated.prompt.contains("## Repères"))
            #expect(updated.session.metadataLanguage == .fr && updated.session.audio == nil)
            #expect(AppLanguage.current == .de)
        }
    }
}
