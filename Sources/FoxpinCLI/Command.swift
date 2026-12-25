import Foundation
import FoxpinCore

enum Command {
    static var help: [String: String] {
        [
            "show": "show UUID [--json]    " + localizedText("Export original à l’identique, ou archive structurée"),
            "timeline": "timeline UUID [--json]    "
                + localizedText("Temps exacts, placement, clics et navigation locale"),
            "inspect": "inspect UUID {numeroRepere}… [--components] [--dom] [--css] [--ax] [--json]    "
                + localizedText("inspect accepte plusieurs numéros (ex. 2 5) ou --all pour tous."),
            "screenshot": "screenshot UUID {numeroRepere} [--full [--original]] [--json]    📷 "
                + localizedText("Chemin d’un seul PNG local"),
            "doctor": "doctor [--json]    " + localizedText("État de cette installation, sans requête réseau"),
            "skill": "skill install|status|uninstall --agent codex|claude [--json]",
            "install-cli": "install-cli [--bin /path/to/bin]    " + localizedText("Lien dans ~/.local/bin par défaut"),
            "models": "models [--json]    " + localizedText("Moteurs disponibles et état local"),
            "transcribe":
                "transcribe /path/to/audio.m4a [--local] [--auto] [--json]    "
                + localizedText("Envoi explicite à OpenAI sauf --local"),
        ]
    }
    static func usage(_ cmd: String?) -> String {
        let help = Self.help
        let exampleID = "70c45c31-3ecd-49e1-9af0-b44e139783f8"
        let numberHelp =
            localizedText(
                "Remplacez UUID par l’identifiant de la prise et {numeroRepere} par le numéro entier positif du repère."
            )
            + "\n"
            + localizedText("Pour #2, saisissez 2. Sans numéro, Foxpin indique les repères disponibles sur stderr.")
        let photoHelp = localizedText(
            "📷 indique un recadrage sans annotation. Si la fenêtre a été conservée, --full encadre la cible ou entoure le clic quand sa position est connue. --full --original renvoie la fenêtre sans annotation."
        )
        if let cmd, let line = help[cmd] {
            var text = "foxpin \(line)"
            switch cmd {
            case "inspect":
                text +=
                    "\n\n"
                    + localizedText(
                        "Combinez les filtres. Avec --json, plusieurs numéros ou --all renvoient un tableau.")
                text +=
                    "\n  --components    " + localizedText("Définition, usage observé, sources et styles Vue éventuels")
                text += "\n  --dom           " + localizedText("Contexte local, sélecteur, ligne, colonne et géométrie")
                text += "\n  --css           " + localizedText("Styles calculés, disposition et indices de troncature")
                text += "\n  --ax            " + localizedText("Accessibilité macOS")
                text +=
                    "\n  --locate        "
                    + localizedText(
                        "Un seul repère, sans filtre. Cherche les lignes possibles dans le projet courant avec Python 3."
                    )
                text += "\n\n  foxpin inspect \(exampleID) 2 4 --components --dom --json\n"
                text += "  foxpin inspect \(exampleID) --all --css --ax\n"
                text += localizedText(
                    "Croisez la route, les identifiants des parents et le contexte avec le dépôt. Un identifiant unique dans le DOM peut correspondre à plusieurs appels."
                )
                text +=
                    "\n"
                    + localizedText(
                        "Storybook et les annotations de source sont des indices. Le skill vérifie les candidats Nuxt et Storybook dans le dépôt ouvert."
                    )
            case "screenshot":
                text +=
                    "\n\n\(photoHelp)\n" + localizedText("Sans --json, seule la ligne du chemin est écrite sur stdout.")
            case "timeline":
                text +=
                    "\n\n"
                    + localizedText(
                        "Comprend le parcours observé pendant la prise. Un clic sans cible vérifiée reste anonyme.")
            default: break
            }
            if cmd == "inspect" || cmd == "screenshot" {
                text += "\n\n\(numberHelp)\n  foxpin \(cmd) \(exampleID) 2"
            }
            return text
        }
        return "Foxpin \(Product.version)\n"
            + help.keys.sorted().compactMap { help[$0].map { "  foxpin \($0)" } }.joined(separator: "\n")
            + "\n  foxpin --version\n\n\(numberHelp)"
            + "\n  foxpin inspect \(exampleID) 2\n  foxpin timeline \(exampleID)"
            + "\n  foxpin screenshot \(exampleID) 2\n\(photoHelp)"
            + "\n\n"
            + localizedText(
                "Codes  0 succès · 2 arguments · 3 session absente · 4 repère absent · 5 indisponible · 6 accès ou données invalides · 7 conflit"
            )
    }
    static func json<T: Encodable>(_ object: T) throws -> String {
        String(decoding: try Coding.encoder.encode(object), as: UTF8.self) + "\n"
    }
    // Check expiry before serving any asset, even when the app is closed.
    // Standalone archives without a settings file have no configured retention policy.
    private static func consult(_ id: String) throws -> ArchiveReader {
        let reader = try ArchiveReader(id: id)
        if let days = preferences?.retention, reader.session.expiresAt(after: days) <= Date() {
            throw ArchiveError.missing
        }
        return reader
    }

    static let preferences: Preferences? = {
        let root = Product.home
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent("preferences.json").path) else {
            return nil
        }
        return try? Preferences.load(root: root)
    }()

    static func run(_ args: [String]) async throws -> String {
        guard let cmd = args.first else { return usage(nil) + "\n" }
        if args == ["--version"] { return Product.version + "\n" }
        if args == ["--help"] || args == ["-h"] { return usage(nil) + "\n" }
        guard help[cmd] != nil else { throw ArchiveError.usage }
        if args.count == 2 && ["-h", "--help"].contains(args[1]) { return usage(cmd) + "\n" }
        var a = Array(args.dropFirst())
        let structured = a.contains("--json")
        if let ix = a.firstIndex(of: "--json") { a.remove(at: ix) }
        let installer = SkillInstaller()
        switch cmd {
        case "doctor":
            guard a.isEmpty else { throw ArchiveError.usage }
            let root = Product.home
            var dir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: root.path, isDirectory: &dir)
            let rootStatus =
                !exists
                ? (structured ? "non initialisée" : localizedText("non initialisée"))
                : (dir.boolValue && FileManager.default.isReadableFile(atPath: root.path)
                    ? (structured ? "accessible" : localizedText("accessible"))
                    : (structured ? "accès refusé" : localizedText("accès refusé")))
            var result = [
                "version": Product.version, "schema": String(Product.schema), "root": root.path,
                "rootStatus": rootStatus,
                "executable": Resources.executable.path,
                "permissions": structured ? "non testées · voir l’app" : localizedText("non testées · voir l’app"),
                "skillResource": installer.available
                    ? "ok" : (structured ? "absente" : localizedText("absente")),
            ]
            for agent in Agent.allCases {
                let state = installer.status(agent)
                result[agent.rawValue] = structured ? state.rawValue : state.label
            }
            if structured { return try json(result) }
            return result.keys.sorted().map { "\($0) · \(result[$0]!)" }.joined(separator: "\n") + "\n"
        case "install-cli":
            guard a.isEmpty || (a.count == 2 && a[0] == "--bin" && a[1].hasPrefix("/")) else {
                throw ArchiveError.usage
            }
            let dest = try Resources.installCLI(
                binary: Resources.executable, bin: a.isEmpty ? nil : URL(fileURLWithPath: a[1]))
            return structured ? try json(["path": dest.path]) : dest.path + "\n"
        case "skill":
            guard a.count == 3, a[1] == "--agent", let agent = Agent(rawValue: a[2]) else { throw ArchiveError.usage }
            let state: SkillInstaller.State
            switch a[0] {
            case "install": state = try installer.install(agent)
            case "uninstall": state = try installer.uninstall(agent)
            case "status": state = installer.status(agent)
            default: throw ArchiveError.usage
            }
            if structured {
                return try json([
                    "agent": agent.rawValue, "state": state.rawValue, "path": installer.folder(agent).path,
                ])
            }
            return "\(agent.rawValue) · \(state.label) · \(installer.folder(agent).path)\n"
                + (a[0] == "status" ? "" : localizedText("Rechargez l’agent si nécessaire.") + "\n")
        case "models", "transcribe":
            return try await audio(cmd, args: a, structured: structured)
        default: break
        }
        guard let id = a.first, UUID.canonical(id) != nil else { throw ArchiveError.usage }
        if cmd == "show" || cmd == "timeline" {
            guard a.count == 1 else { throw ArchiveError.usage }
            let reader = try consult(id)
            if cmd == "show" {
                guard structured else { return try reader.prompt() }
                var session = reader.session
                session.recoveredAt = nil  // Internal cleanup metadata isn't part of the CLI schema.
                return try json(session)
            }
            let events =
                structured
                ? AppLanguage.$output.withValue(.fr) { TimelineEntry.entries(reader.session) }
                : TimelineEntry.entries(reader.session, human: true)
            return structured ? try json(events) : events.map(\.line).joined(separator: "\n") + "\n"
        }
        if cmd == "inspect" { return try inspect(id, args: a.dropFirst(), structured: structured) }
        guard cmd == "screenshot" else { throw ArchiveError.usage }
        let full = a.contains("--full")
        guard a.count >= 2, let n = markerNumber(a[1]) else {
            // Keep the original argument error if the session cannot be read safely.
            guard let reader = try? consult(id) else { throw ArchiveError.usage }
            throw MarkerSelectionError(.usage, reader, screenshot: true, full: full)
        }
        let original = a.contains("--original")
        guard !original || full, a.count == 2 + (full ? 1 : 0) + (original ? 1 : 0) else { throw ArchiveError.usage }
        let reader = try consult(id)
        do {
            let result = try reader.screenshot(n, full: full, original: original)
            return structured ? try json(result) : result.path + "\n"
        } catch ArchiveError.marker {
            throw MarkerSelectionError(.marker, reader, screenshot: true, full: full)
        }
    }

    private static func markerNumber(_ value: String) -> Int? {
        guard let n = Int(value), n > 0, String(n) == value else { return nil }
        return n
    }

    private static func inspect(_ id: String, args: ArraySlice<String>, structured: Bool) throws -> String {
        let flags = args.filter { $0.hasPrefix("--") }
        let all = flags.contains("--all")
        let locate = flags.contains("--locate")
        let sections = Set(flags.compactMap { Section(rawValue: String($0.dropFirst(2))) })
        guard locate ? flags.count == 1 : flags.count == sections.count + (all ? 1 : 0) else {
            throw ArchiveError.usage
        }
        let selectors = args.filter { !$0.hasPrefix("--") }
        guard (!all || selectors.isEmpty) && (!locate || selectors.count == 1) else { throw ArchiveError.usage }
        let numbers = selectors.compactMap(markerNumber)
        guard all || (!numbers.isEmpty && numbers.count == selectors.count) else {
            guard let reader = try? consult(id) else { throw ArchiveError.usage }
            throw MarkerSelectionError(.usage, reader)
        }

        // Validate every requested number before producing any output. An explicit
        // batch stays an array even when duplicates collapse to a single result.
        let reader = try consult(id)
        let markers = reader.session.markers
        let indices: [Int]
        if all {
            indices = Array(markers.indices)
        } else if numbers.count == 1, let number = numbers.first {
            guard let index = markers.firstIndex(where: { $0.number == number }) else {
                throw MarkerSelectionError(.marker, reader)
            }
            if locate { return try SourceLookup.run(markers[index], structured: structured) }
            indices = [index]
        } else {
            let lookup = Dictionary(uniqueKeysWithValues: markers.indices.lazy.map { (markers[$0].number, $0) })
            var seen = Set<Int>()
            indices = try numbers.compactMap { number in
                guard seen.insert(number).inserted else { return nil }
                guard let index = lookup[number] else {
                    throw MarkerSelectionError(.marker, reader, missing: number)
                }
                return index
            }
        }
        if structured {
            let details = indices.map { Detail(markers[$0], sections: sections) }
            if numbers.count == 1, let detail = details.first { return try json(detail) }
            return try json(details)
        }
        if indices.isEmpty { return localizedText("Cette prise ne contient aucun repère.") + "\n" }
        return indices.map {
            Detail(markers[$0], sections: sections).human(markers[$0], sections: sections)
        }.joined(separator: "\n\n") + "\n"
    }
}

/// Build hints from the validated manifest and file metadata without opening images or audio.
struct MarkerSelectionError: Error {
    let issue: ArchiveError
    let message: String

    init(
        _ issue: ArchiveError, _ reader: ArchiveReader, screenshot: Bool = false, full: Bool = false,
        missing: Int? = nil
    ) {
        self.issue = issue
        let session = reader.session
        let reason =
            issue == .usage
            ? localizedText("Numéro de repère manquant ou invalide. Saisissez un entier positif.")
            : issue.localizedDescription + (missing.map { " [#\($0)]" } ?? "")
        guard let first = session.markers.first else {
            message = reason + "\n" + localizedText("Cette prise ne contient aucun repère.")
            return
        }
        let window = screenshot && full ? reader.firstAvailableCapture(full: true) : nil
        let crop = screenshot && window == nil ? reader.firstAvailableCapture(full: false) : nil
        let chosen = window ?? crop ?? first
        var rows = Array(session.markers.prefix(12))
        if !rows.contains(where: { $0.number == chosen.number }) {
            rows[rows.count - 1] = chosen
        }
        var lines = [reason, localizedText("Repères disponibles")]
        for marker in rows {
            lines.append("  #\(marker.number) · \(Self.hint(marker))")
        }
        let omitted = session.markers.count - rows.count
        if omitted > 0 {
            lines.append(
                "  "
                    + (omitted == 1
                        ? localizedText("… et un autre repère") : localizedText("… et %lld autres repères", omitted)))
        }
        if screenshot && window == nil {
            if crop == nil {
                lines.append(localizedText("Aucune capture disponible. Consultez le détail du repère."))
            } else if full {
                lines.append(localizedText("Aucune fenêtre complète disponible. Utilisez le recadrage."))
            }
        }
        let command = window == nil && crop == nil ? "inspect" : "screenshot"
        let suffix = window == nil ? "" : " --full"
        lines.append(localizedText("Exemple"))
        lines.append("  foxpin \(command) \(session.id) \(chosen.number)\(suffix)")
        message = lines.joined(separator: "\n")
    }

    private static func hint(_ marker: Marker) -> String {
        if marker.protected { return localizedText("Cible protégée") }
        if marker.warnings.contains(.unknownPrivacy) { return localizedText("Confidentialité non vérifiée") }
        if marker.app?.bundleID == "com.apple.dock" && marker.ax == nil && marker.warnings.contains(.noElement) {
            return localizedText("Cible non confirmée")
        }
        let label = Privacy.clean(marker.shortLabel) ?? localizedText("Élément")
        let context = Privacy.clean(marker.web?.components?.last?.name ?? marker.app?.name)
        var hint = String(label.prefix(52))
        if let context, context != label { hint += " · " + context.prefix(36) }
        return hint
    }
}
