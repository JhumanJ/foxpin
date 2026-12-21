import Foundation

package struct HTTPReply: Sendable {
    package let code: Int
    package let data: Data
    package var retryAfter: String?
    package init(_ code: Int, _ data: Data = Data(), retryAfter: String? = nil) {
        self.code = code
        self.data = data
        self.retryAfter = retryAfter
    }
}

extension HTTPReply {
    // Only keep the meaning of allowlisted codes. Error messages may echo credentials
    // or user data and must never be shown, logged or written to an archive.
    fileprivate var clientFailure: Reason {
        struct Envelope: Decodable {
            struct Details: Decodable {
                let code: String?
                let type: String?
            }
            let error: Details
        }
        switch code {
        case 401: return .rejectedKey
        case 408: return .timeout
        case 413: return .tooLarge
        default: break
        }
        if data.count < 64_000, let error = try? JSONDecoder().decode(Envelope.self, from: data).error {
            for identifier in [error.code, error.type].compactMap({ $0 }) {
                switch identifier {
                case "invalid_api_key": return .rejectedKey
                case "insufficient_permissions", "permission_denied": return .openAIPermission
                case "model_not_found", "model_not_available": return .openAIModel
                case "credit_balance_exhausted": return .openAICredits
                case "organization_spend_limit_exceeded", "project_spend_limit_exceeded",
                    "api_key_spend_limit_exceeded", "billing_hard_limit_reached":
                    return .openAISpendingLimit
                case "insufficient_quota", "organization_usage_limit_exceeded": return .openAIQuota
                default: continue
                }
            }
        }
        switch code {
        case 403: return .openAIPermission
        case 429: return .rateLimit
        default: return .transcriptionRefused
        }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }
}

package struct OpenAIEngine: TranscriptionEngine {
    package typealias Transport = @Sendable (URLRequest) async throws -> HTTPReply
    package typealias Delay = @Sendable (Double) async throws -> Void
    package let precision = Precision.text
    private let key: String
    private let language: DictationLanguage
    private let keywords: [String]
    private let transport: Transport
    private let delay: Delay

    package init(
        key: String, automatic: Bool = false, language: DictationLanguage? = nil, glossary: String = "",
        transport: Transport? = nil, delay: Delay? = nil
    ) {
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        self.language = language ?? (automatic ? .auto : .technical)
        var seen = Set<String>()
        keywords = glossary.components(separatedBy: CharacterSet(charactersIn: ",\n")).compactMap {
            let term = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, term.count <= 80, !term.contains("\r"), seen.insert(term).inserted else { return nil }
            return term
        }.prefix(60).map { $0 }
        self.transport =
            transport ?? { request in
                let config = URLSessionConfiguration.ephemeral
                config.httpCookieStorage = nil
                config.urlCache = nil
                config.urlCredentialStorage = nil
                config.timeoutIntervalForResource = request.timeoutInterval * 2
                let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
                defer { session.finishTasksAndInvalidate() }
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw Reason.invalidResponse }
                return HTTPReply(http.statusCode, data, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
            }
        self.delay = delay ?? { try await Task.sleep(for: .seconds($0)) }
    }

    private enum Input {
        case connectionTest
        case speech(ArraySlice<Float>)
    }

    private func request(_ input: Input) throws -> URLRequest {
        guard !key.isEmpty else { throw Reason.missingKey }
        guard key.utf8.allSatisfy({ (33...126).contains($0) }), key.count < 4096 else { throw Reason.rejectedKey }
        let boundary = "Foxpin-" + UUID().key
        var body = Data()
        func append(_ s: String) { body.append(Data(s.utf8)) }
        func field(_ name: String, _ value: String) {
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
        }
        field("model", Engine.openAI.rawValue)
        field("response_format", "json")
        let audio: Data
        let timeout: TimeInterval
        switch input {
        case .connectionTest:
            // Generate a second of silence without reading a take, microphone or dictation settings.
            audio = try PCM.wav(ArraySlice(repeating: 0, count: AudioPlan.rate))
            timeout = 15
        case .speech(let samples):
            for code in language.codes { field("languages[]", code) }
            for term in keywords { field("keywords[]", term) }
            audio = try PCM.wav(samples)
            timeout = 90
        }
        append(
            "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
        )
        body.append(audio)
        append("\r\n--\(boundary)--\r\n")
        guard body.count < 25_000_000 else { throw Reason.tooLarge }
        var r = URLRequest(url: URL(string: "https://api.openai.com/v1/audio/transcriptions")!)
        r.httpMethod = "POST"
        r.timeoutInterval = timeout
        r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        r.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
        r.httpBody = body
        return r
    }
    private func retryTime(_ header: String?, _ attempt: Int) -> Double {
        if let header {
            if let seconds = Double(header), seconds.isFinite, seconds >= 0 { return seconds }
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            if let date = f.date(from: header) { return max(0, date.timeIntervalSinceNow) }
        }
        return attempt == 0 ? 0.6 : 1.8
    }
    package func testConnection() async throws {
        // Blank text is expected for silence. Still require a valid transcription response.
        _ = try await send(.connectionTest, retries: 0)
    }

    package func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
        let text = try await send(.speech(pcm), retries: 2)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Reason.noSpeech }
        return SpeechResult(text)
    }

    private func send(_ input: Input, retries: Int) async throws -> String {
        struct Reply: Decodable { let text: String }
        let req = try request(input)
        for attempt in 0...retries {
            try Task.checkCancellation()
            var retryAfter: String?
            let error: Reason
            do {
                let reply = try await transport(req)
                try Task.checkCancellation()
                retryAfter = reply.retryAfter
                switch reply.code {
                case 200...299:
                    guard !reply.data.isEmpty else { throw Reason.emptyResponse }
                    guard reply.data.count < 2_000_000,
                        let result = try? JSONDecoder().decode(Reply.self, from: reply.data),
                        !result.text.contains("\u{1B}")
                    else { throw Reason.invalidResponse }
                    return result.text
                case 400...499:
                    let reason = reply.clientFailure
                    guard reason == .timeout || reason == .rateLimit else { throw reason }
                    error = reason
                case 500...599: error = .server
                default: throw Reason.invalidResponse
                }
            } catch let reason as Reason { throw reason } catch let failure as URLError {
                if failure.code == .cancelled { throw CancellationError() }
                error = failure.code == .timedOut ? .timeout : .network
            } catch is CancellationError { throw CancellationError() } catch { throw Reason.network }
            guard attempt < retries else { throw error }
            let seconds = retryTime(retryAfter, attempt)
            guard seconds <= 20 else { throw error }
            try await delay(seconds)
        }
        throw Reason.network
    }
}
