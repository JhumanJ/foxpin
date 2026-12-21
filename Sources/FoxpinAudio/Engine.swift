import FluidAudio
import Foundation
import FoxpinCore
import Security

package enum APIKey {
    private static let service = Product.bundleID + ".transcription"
    private static var record: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: "OpenAI",
        ]
    }
    /// Displaying setup must not read the key. A match with no return-data flag only
    /// checks for the item. Obtain its contents on an explicit voice action.
    package static func exists(allowEnvironment: Bool = false) -> Bool {
        if allowEnvironment, ProcessInfo.processInfo.environment["OPENAI_API_KEY"]?.isEmpty == false { return true }
        return SecItemCopyMatching(record as CFDictionary, nil) == errSecSuccess
    }
    package static func read(allowEnvironment: Bool = false) -> String {
        if allowEnvironment, let key = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !key.isEmpty {
            return key
        }
        var query = record
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let bytes = item as? Data else {
            return ""
        }
        return String(decoding: bytes, as: UTF8.self)
    }
    package static func set(_ input: String) throws {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            let code = SecItemDelete(record as CFDictionary)
            guard code == errSecSuccess || code == errSecItemNotFound else { throw ArchiveError.invalid }
            return
        }
        guard value.count < 4096, value.utf8.allSatisfy({ (33...126).contains($0) }) else { throw Reason.rejectedKey }
        let attrs = [kSecValueData as String: Data(value.utf8)]
        var status = SecItemUpdate(record as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var query = record
            query[kSecValueData as String] = Data(value.utf8)
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(query as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ArchiveError.invalid }
    }
}

package struct Parakeet: TranscriptionEngine {
    package let precision = Precision.words
    package let dictation: DictationLanguage
    package init(automatic: Bool) { dictation = automatic ? .auto : .technical }
    package init(language: DictationLanguage) { dictation = language }
    package var languageHint: String? {
        get throws {
            guard dictation.supportedLocally else { throw Reason.localLanguage }
            guard let code = dictation.codes.first else { return nil }
            guard Language(rawValue: code) != nil else { throw Reason.localLanguage }
            return code
        }
    }
    // The Hugging Face repository and FluidAudio's local cache have different
    // names. download() resolves the cache from its parent, loadLocal() does not.
    private static let location: URL = {
        AppLogger.minimumLevel = .fault
        AppLogger.mirrorsToConsole = false
        return Product.home.appendingPathComponent("models", isDirectory: true)
            .appendingPathComponent(Repo.parakeetUltra.folderName, isDirectory: true)
    }()
    package static var installed: Bool { AsrModels.modelsExist(at: location, version: .ultra) }
    /// FluidAudio 0.17.7 reserves the second half of a repo's progress for
    /// Core ML compilation. That phase has no useful byte count.
    package enum SetupProgress: Sendable {
        case transfer(Double)
        case preparing
    }
    package static func download(progress: @escaping @Sendable (SetupProgress) -> Void) async throws {
        try ArchiveStore.ensurePrivate(Product.home)
        try ArchiveStore.ensurePrivate(location.deletingLastPathComponent())
        _ = try await AsrModels.download(
            to: location, version: .ultra,
            progressHandler: { update in
                switch update.phase {
                case .listing: progress(.transfer(0))
                case .downloading: progress(.transfer(min(1, max(0, update.fractionCompleted * 2))))
                case .compiling: progress(.preparing)
                @unknown default: break
                }
            })
        try Task.checkCancellation()
        progress(.preparing)
        guard installed else { throw Reason.localModel }
        // Confirm the same offline loader as the first take before announcing success.
        _ = try await Runtime.shared.engine(at: location)
    }
    package func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
        let language = try languageHint.flatMap(Language.init(rawValue:))
        guard Self.installed else { throw Reason.localModel }
        do {
            let provider = try await Runtime.shared.engine(at: Self.location)
            var state = TdtDecoderState.make(decoderLayers: await provider.decoderLayerCount)
            let output = try await provider.transcribe(Array(pcm), decoderState: &state, language: language)
            let words = output.tokenTimings.map { times in
                Self.words(times.map { ($0.token, $0.startTime, $0.endTime) })
            }
            return SpeechResult(output.text, words: words)
        } catch is CancellationError { throw CancellationError() } catch { throw Reason.localModel }
    }
    package static func words(_ input: [(String, Double, Double)]) -> [TimedWord] {
        var words = [TimedWord]()
        for (piece, start, end) in input {
            guard piece.trimmingCharacters(in: .whitespaces) != "<unk>", !piece.isEmpty, start >= 0, end >= start,
                end < 86_400
            else { continue }
            let a = Int((start * 1000).rounded())
            let b = Int((end * 1000).rounded())
            if piece.first?.isWhitespace == true || words.isEmpty {
                words.append(TimedWord(piece, a, b))
            } else if let last = words.popLast() {
                words.append(TimedWord(last.text + piece, last.startMs, b))
            }
        }
        return words
    }
    private actor Runtime {
        static let shared = Runtime()
        private var loaded: AsrManager?
        func engine(at url: URL) async throws -> AsrManager {
            if let loaded { return loaded }
            // loadLocal never downloads missing weights or silently changes provider.
            let models = try AsrModels.loadLocal(from: url, version: .ultra)
            let manager = AsrManager(config: .default)
            try await manager.loadModels(models)
            loaded = manager
            return manager
        }
    }
}

package enum Engines {
    package static func get(_ kind: Engine, language: DictationLanguage, glossary: String, environment: Bool = false)
        -> any TranscriptionEngine
    {
        switch kind {
        case .local: return Parakeet(language: language)
        case .openAI:
            return OpenAIEngine(
                key: APIKey.read(allowEnvironment: environment), language: language, glossary: glossary)
        case .none: return Disabled()
        }
    }
    private struct Disabled: TranscriptionEngine {
        let precision = Precision.text
        func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult { throw Reason.unavailable }
    }
}
