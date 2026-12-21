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
                config.timeoutIntervalForResource = 180
                let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
                defer { session.finishTasksAndInvalidate() }
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw Reason.invalidResponse }
                return HTTPReply(http.statusCode, data, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
            }
        self.delay = delay ?? { try await Task.sleep(for: .seconds($0)) }
    }

    private func request(_ audio: Data) throws -> URLRequest {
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
        for code in language.codes { field("languages[]", code) }
        for term in keywords { field("keywords[]", term) }
        append(
            "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
        )
        body.append(audio)
        append("\r\n--\(boundary)--\r\n")
        guard body.count < 25_000_000 else { throw Reason.tooLarge }
        var r = URLRequest(url: URL(string: "https://api.openai.com/v1/audio/transcriptions")!)
        r.httpMethod = "POST"
        r.timeoutInterval = 90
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
        return [0.6, 1.8, 4][attempt]
    }
    package func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
        struct Reply: Decodable { let text: String }
        let req = try request(PCM.wav(pcm))
        for attempt in 0...2 {
            try Task.checkCancellation()
            var retryAfter: String?
            let error: Reason
            do {
                let reply = try await transport(req)
                retryAfter = reply.retryAfter
                switch reply.code {
                case 200...299:
                    guard !reply.data.isEmpty else { throw Reason.emptyResponse }
                    guard reply.data.count < 2_000_000,
                        let result = try? JSONDecoder().decode(Reply.self, from: reply.data),
                        !result.text.contains("\u{1B}")
                    else { throw Reason.invalidResponse }
                    guard !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        throw Reason.noSpeech
                    }
                    return SpeechResult(result.text)
                case 401, 403: throw Reason.rejectedKey
                case 413: throw Reason.tooLarge
                case 408: error = .timeout
                case 429: error = .rateLimit
                case 400...499: throw Reason.transcriptionRefused
                case 500...599: error = .server
                default: throw Reason.invalidResponse
                }
            } catch let reason as Reason { throw reason } catch let failure as URLError {
                if failure.code == .cancelled { throw CancellationError() }
                error = failure.code == .timedOut ? .timeout : .network
            } catch is CancellationError { throw CancellationError() } catch { throw Reason.network }
            let seconds = retryTime(retryAfter, attempt)
            guard attempt < 2, seconds <= 20 else { throw error }
            try await delay(seconds)
        }
        throw Reason.network
    }
}
