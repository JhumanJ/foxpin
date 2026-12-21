import Foundation
import FoxpinAudio
import FoxpinCore

extension Command {
    static func audio(_ cmd: String, args: [String], structured: Bool) async throws -> String {
        if cmd == "models" {
            guard args.isEmpty else { throw ArchiveError.usage }
            let installed = Parakeet.installed
            if structured {
                return try json([
                    "openAI": Engine.openAI.rawValue, "local": Engine.local.rawValue, "installed": String(installed),
                ])
            }
            return
                "OpenAI · \(Engine.openAI.rawValue)\nParakeet Ultra · \(installed ? localizedText("installé") : localizedText("à télécharger dans l’app"))\n"
        }
        guard let file = args.first, file.hasPrefix("/") else { throw ArchiveError.usage }
        let flags = Set(args.dropFirst())
        guard flags.count == args.count - 1, flags.isSubset(of: ["--local", "--auto"]) else { throw ArchiveError.usage }
        let samples = try RecordingFile.load(URL(fileURLWithPath: file))
        let language: DictationLanguage =
            flags.contains("--auto") ? .auto : try Preferences.load(root: Product.home).dictationLanguage
        if flags.contains("--local") && !language.supportedLocally { throw Reason.localLanguage }
        let provider = Engines.get(
            flags.contains("--local") ? .local : .openAI, language: language, glossary: "",
            environment: true)
        let spans = await Transcriber.run(samples: samples, anchors: [], engine: provider)
        if let failure = spans.compactMap(\.failure).first { throw failure }
        return structured ? try json(spans) : spans.map(\.text).joined(separator: " ") + "\n"
    }
}
