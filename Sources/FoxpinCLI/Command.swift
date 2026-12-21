import Foundation
import FoxpinCore

enum Command {
    static var help: [String: String] {
        [
            "show": "show UUID [--json]    " + localizedText("Export original à l’identique, ou archive structurée"),
            "timeline": "timeline UUID [--json]    "
                + localizedText("Temps exacts, placement, clics et navigation locale"),
            "inspect": "inspect UUID {numeroRepere} [--components] [--dom] [--css] [--ax] [--json]    "
                + localizedText("Un repère et son temps"),
            "screenshot": "screenshot UUID {numeroRepere} [--full] [--json]    📷 "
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
            "📷 signale un recadrage enregistré. Ajoutez --full uniquement si la fenêtre a été conservée pour ce repère."
        )
        if let cmd, let line = help[cmd] {
            var text = "foxpin \(line)"
            switch cmd {
            case "inspect":
                text +=
                    "\n\n"
                    + localizedText("Combinez les filtres pour ce geste. Le temps et le placement restent visibles.")
                text +=
                    "\n  --components    " + localizedText("Définition, usage observé, sources et styles Vue éventuels")
                text += "\n  --dom           " + localizedText("Contexte local, sélecteur, ligne, colonne et géométrie")
                text += "\n  --css           " + localizedText("Styles calculés, disposition et indices de troncature")
                text += "\n  --ax            " + localizedText("Accessibilité macOS")
                text += "\n\n  foxpin inspect \(exampleID) 2 --components --dom --json\n"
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
            let reader = try ArchiveReader(id: id)
            if cmd == "show" { return structured ? try json(reader.session) : try reader.prompt() }
            let events =
                structured
                ? AppLanguage.$output.withValue(.fr) { TimelineEntry.entries(reader.session) }
                : TimelineEntry.entries(reader.session, human: true)
            return structured ? try json(events) : events.map(\.line).joined(separator: "\n") + "\n"
        }
        let screenshot = cmd == "screenshot"
        let full = a.contains("--full")
        guard a.count >= 2, let n = Int(a[1]), n > 0, String(n) == a[1] else {
            // Keep the original argument error if the session cannot be read safely.
            guard let reader = try? ArchiveReader(id: id) else { throw ArchiveError.usage }
            throw MarkerSelectionError(.usage, reader, screenshot: screenshot, full: full)
        }
        let flags = Array(a.dropFirst(2))
        let sections = Set(flags.compactMap { $0.hasPrefix("--") ? Section(rawValue: String($0.dropFirst(2))) : nil })
        guard screenshot ? (flags.isEmpty || flags == ["--full"]) : (cmd == "inspect" && flags.count == sections.count)
        else { throw ArchiveError.usage }
        let reader = try ArchiveReader(id: id)
        do {
            if screenshot {
                let result = try reader.screenshot(n, full: full)
                return structured ? try json(result) : result.path + "\n"
            }
            let marker = try reader.marker(n)
            let detail = Detail(marker, sections: sections)
            return structured ? try json(detail) : detail.human(marker, sections: sections) + "\n"
        } catch ArchiveError.marker {
            throw MarkerSelectionError(.marker, reader, screenshot: screenshot, full: full)
        }
    }
}

/// Build hints from the validated manifest and file metadata without opening images or audio.
struct MarkerSelectionError: Error {
    let issue: ArchiveError
    let message: String

    init(_ issue: ArchiveError, _ reader: ArchiveReader, screenshot: Bool, full: Bool) {
        self.issue = issue
        let session = reader.session
        let reason =
            issue == .usage
            ? localizedText("Numéro de repère manquant ou invalide. Saisissez un entier positif.")
            : issue.localizedDescription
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
