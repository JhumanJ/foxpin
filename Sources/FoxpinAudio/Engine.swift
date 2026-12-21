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
    package static func load(allowEnvironment: Bool = false) throws(Reason) -> String {
        if allowEnvironment, let key = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !key.isEmpty {
            return key
        }
        var query = record
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        return try decode(status: status, bytes: item as? Data)
    }
    static func decode(status: OSStatus, bytes: Data?) throws(Reason) -> String {
        guard status != errSecItemNotFound else { throw .missingKey }
        guard status == errSecSuccess, let bytes, let key = String(data: bytes, encoding: .utf8), !key.isEmpty else {
            throw .keychainRead
        }
        return key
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
    package enum ModelState: Sendable { case missing, partial, installed }
    private static let cache: ParakeetCache = {
        AppLogger.minimumLevel = .fault
        AppLogger.mirrorsToConsole = false
        return ParakeetCache(root: Product.home)
    }()
    package static var modelState: ModelState { cache.state }
    package static var installed: Bool { modelState == .installed }
    package static var hasFiles: Bool { modelState != .missing }

    package static func removeModel() async throws {
        try await cache.remove { await Runtime.shared.unload() }
    }

    /// FluidAudio 0.17.7 reserves the second half of a repo's progress for
    /// Core ML compilation. That phase has no useful byte count.
    package enum SetupProgress: Sendable {
        case transfer(Double)
        case preparing
    }
    package static func download(progress: @escaping @Sendable (SetupProgress) -> Void) async throws {
        try Task.checkCancellation()
        try cache.prepare()
        try await cache.withLock(exclusive: true) {
            try Task.checkCancellation()
            if installed {
                progress(.preparing)
                _ = try await Runtime.shared.engine()
                return
            }
            try cache.beginTransfer()
            defer { cache.discardEmptyTransfer() }
            do {
                // Use the resumable downloader directly. AsrModels.download
                // skips incomplete repositories when all directories exist.
                try await ModelHub.download(
                    .parakeetUltra, to: cache.parent, additionalModelNames: [ModelNames.ASR.vocabularyFile],
                    // Retry a frozen connection promptly. Slow transfers that
                    // still deliver data should never be cancelled for speed.
                    config: DownloadConfig(timeout: 60, minStallBytes: 1, stallWindow: 15),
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
                guard cache.complete else { throw Reason.localModel }
                _ = try await Runtime.shared.engine()
                try Task.checkCancellation()
                try cache.didValidate()
            } catch {
                await Runtime.shared.unload()
                try Task.checkCancellation()
                throw error
            }
        }
    }

    /// Best effort during capture. At stop, recognition retries and reports any model failure.
    package static func preload() async {
        await Runtime.shared.preload()
    }

    package func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
        let language = try languageHint.flatMap(Language.init(rawValue:))
        do {
            return try await Runtime.shared.withInstalled { provider in
                var state = TdtDecoderState.make(decoderLayers: await provider.decoderLayerCount)
                let output = try await provider.transcribe(Array(pcm), decoderState: &state, language: language)
                let words = output.tokenTimings.map { times in
                    Self.words(times.map { ($0.token, $0.startTime, $0.endTime) })
                }
                return SpeechResult(output.text, words: words)
            }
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

    actor Runtime {
        static let shared = Runtime(cache: Parakeet.cache) { url in
            // Only the explicit download path may fetch weights.
            let models = try AsrModels.loadLocal(from: url, version: .ultra)
            try Task.checkCancellation()
            return AsrManager(models: models)
        }

        private let cache: ParakeetCache
        private let load: @Sendable (URL) throws -> AsrManager
        private var loaded: AsrManager?

        init(cache: ParakeetCache, load: @escaping @Sendable (URL) throws -> AsrManager) {
            self.cache = cache
            self.load = load
        }

        nonisolated func preload() async {
            try? await withInstalled { _ in }
        }

        nonisolated func withInstalled<T>(_ work: (AsrManager) async throws -> T) async throws -> T {
            try await cache.withLock(exclusive: false) {
                guard cache.state == .installed else { throw Reason.localModel }
                return try await work(engine())
            }
        }

        func unload() async {
            let manager = loaded
            loaded = nil
            await manager?.cleanup()
        }

        // Hold the actor without suspension until the manager is cached. An immediate
        // stop shares the in-flight load regardless of which caller arrives first.
        fileprivate func engine() throws -> AsrManager {
            try Task.checkCancellation()
            if let loaded { return loaded }
            let manager = try load(cache.directory)
            try Task.checkCancellation()
            loaded = manager
            return manager
        }
    }
}

package enum Engines {
    /// Fail before starting a take or overwriting a partial archive on a retry.
    package static func prepare(
        _ kind: Engine, language: DictationLanguage, glossary: String, environment: Bool = false,
        loadKey: (Bool) throws(Reason) -> String = APIKey.load
    ) throws(Reason) -> any TranscriptionEngine {
        switch kind {
        case .local: return Parakeet(language: language)
        case .openAI:
            return OpenAIEngine(
                key: try loadKey(environment), language: language, glossary: glossary)
        case .none: return Disabled(reason: .unavailable)
        }
    }
    /// The CLI reports a provider failure only if there are spans to transcribe.
    package static func get(_ kind: Engine, language: DictationLanguage, glossary: String, environment: Bool = false)
        -> any TranscriptionEngine
    {
        do {
            return try prepare(kind, language: language, glossary: glossary, environment: environment)
        } catch {
            return Disabled(reason: error)
        }
    }
    private struct Disabled: TranscriptionEngine {
        let precision = Precision.text
        let reason: Reason
        func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult { throw reason }
    }
}
