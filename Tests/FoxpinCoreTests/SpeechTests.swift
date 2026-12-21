import Foundation
import Testing

@testable import FoxpinCore

private actor TransportStub {
    enum Step {
        case response(HTTPReply)
        case timeout
    }
    var steps: [Step]
    var requests: [URLRequest] = []
    var delays: [Double] = []
    init(_ list: [Step]) { steps = list }
    func send(_ req: URLRequest) throws -> HTTPReply {
        requests.append(req)
        guard !steps.isEmpty else { throw Reason.invalidResponse }
        switch steps.removeFirst() {
        case .timeout: throw URLError(.timedOut)
        case .response(let reply): return reply
        }
    }
    func pause(_ seconds: Double) { delays.append(seconds) }
    nonisolated func engine(auto: Bool = false) -> OpenAIEngine {
        OpenAIEngine(
            key: "fake", automatic: auto, glossary: "Vue, Nuxt, Vue\nRayDocs",
            transport: { try await self.send($0) }, delay: { await self.pause($0) })
    }
}
private let good = HTTPReply(200, Data(#"{"text":"Ne déplace pas ce bouton Nuxt.","languages":[{"code":"fr"}]}"#.utf8))
private func pcm(_ parts: [(Int, Float)]) -> [Float] {
    parts.flatMap { ms, value in Array(repeating: value, count: ms * 16) }
}
private actor ReverseEngine: TranscriptionEngine {
    nonisolated let precision = Precision.text
    var started: [Int] = []
    var active = 0, peak = 0
    var fail: Bool
    init(_ fail: Bool = false) { self.fail = fail }
    func recognize(_ pcm: ArraySlice<Float>) async throws -> SpeechResult {
        let value = Int((pcm.max()! * 10).rounded())
        started.append(value)
        active += 1
        peak = max(active, peak)
        defer { active -= 1 }
        try await Task.sleep(for: .milliseconds(max(0, 5 - value) * 12))
        if fail && value == 2 { throw Reason.server }
        return SpeechResult("Extrait \(value)")
    }
}
struct SpeechTests {
    @Test func multipartRetry() async throws {
        let net = TransportStub([.response(HTTPReply(429, retryAfter: "2")), .timeout, .response(good)])
        let result = try await net.engine().recognize([0.1, 0.2][...])
        #expect(result.text == "Ne déplace pas ce bouton Nuxt.")
        #expect(await net.delays == [2, 1.8])
        let requests = await net.requests
        #expect(requests.count == 3)
        let req = try #require(requests.first)
        #expect(req.httpMethod == "POST")
        #expect(req.url?.absoluteString == "https://api.openai.com/v1/audio/transcriptions")
        #expect(req.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
        let data = String(decoding: req.httpBody!, as: UTF8.self)
        for part in [
            "gpt-transcribe", "languages[]", "keywords[]", "Vue", "Nuxt", "RayDocs", "speech.wav", "audio/wav", "RIFF",
            "json", "\r\nfr\r\n", "\r\nen\r\n",
        ] {
            #expect(data.contains(part))
        }
        for forbidden in [
            "prompt", "timestamp_granularities", "png", "fake", "selector", "window", "DOM", "name=\"language\"",
        ] {
            #expect(!data.contains(forbidden))
        }
        #expect(data.components(separatedBy: "keywords[]").count == 4)
        let automatic = TransportStub([.response(good)])
        _ = try await automatic.engine(auto: true).recognize([0.5][...])
        #expect(!String(decoding: await automatic.requests[0].httpBody!, as: UTF8.self).contains("languages"))
    }

    @Test func failureContracts() async {
        for (code, reason, limit) in [
            (401, Reason.rejectedKey, 1), (413, .tooLarge, 1), (429, .rateLimit, 3), (500, .server, 3),
            (503, .server, 3), (200, .invalidResponse, 1),
        ] {
            let stub = TransportStub(Array(repeating: .response(HTTPReply(code, Data("{}".utf8))), count: 3))
            await #expect(throws: reason) { try await stub.engine().recognize([0.2][...]) }
            #expect(await stub.requests.count == limit)
        }
        let stub = TransportStub([.timeout, .timeout, .timeout])
        await #expect(throws: Reason.timeout) { try await stub.engine().recognize([0.2][...]) }
        let slow = TransportStub([.response(HTTPReply(429, retryAfter: "60"))])
        await #expect(throws: Reason.rateLimit) { try await slow.engine().recognize([0.3][...]) }
        #expect(await slow.delays.isEmpty)
    }

    @Test func boundedAndOrderedRetry() async throws {
        let data = pcm([(500, 0), (1100, 0.1), (300, 0), (1100, 0.2), (300, 0), (1100, 0.3), (300, 0), (1100, 0.4)])
        let engine = ReverseEngine(true)
        let results = await Transcriber.run(samples: data, anchors: [1750, 1810, 3150, 4550], engine: engine)
        #expect(results.map(\.text) == ["Extrait 1", "", "Extrait 3", "Extrait 4"])
        #expect(results.compactMap(\.failure) == [.server])
        #expect(await engine.peak == 3)
        let second = ReverseEngine()
        let fixed = await Transcriber.run(samples: data, anchors: [], engine: second, retry: results)
        #expect(await second.started == [2])
        #expect(fixed.map(\.text) == ["Extrait 1", "Extrait 2", "Extrait 3", "Extrait 4"])
        var session = Session(engine: .openAI)
        session.finish(results)
        #expect(session.status == .partial && !session.canCopyAutomatically)
        #expect(Composer.render(session).contains("⟦"))
        session.finish(fixed)
        #expect(Composer.render(session) == "Extrait 1 Extrait 2 Extrait 3 Extrait 4")
    }
    @Test func voiceAndSilence() async {
        let engine = ReverseEngine()
        let s = await Transcriber.run(samples: pcm([(10000, 0.00006)]), anchors: [100, 2300], engine: engine)
        #expect(s.isEmpty)
        #expect(await engine.started.isEmpty)
        let speech = pcm([(800, 0), (4000, 0.2)])
        #expect(AudioPlan.spans(samples: speech, anchors: [1150, 2100, 2230, 3500]).count == 1)
        let long = AudioPlan.spans(samples: speech, anchors: [], maximumMs: 1500)
        #expect(long.count >= 3 && long.allSatisfy { $0.count <= 24000 })
        var session = Session(engine: .openAI)
        session.markers = [5, 6, 7, 8].enumerated().map {
            Marker(number: $0.element, offsetMs: [100, 2140, 2240, 4900][$0.offset], point: Point(1, 2))
        }
        session.finish([SpeechSpan(800, 4800, text: "Resserre ça et aligne-le sur ça.")])
        #expect(
            Composer.align(session).text
                == "[#5] Resserre ça et aligne-le sur ça. [#6] [#7] [#8]")
        #expect(session.markers.map(\.placement) == [.pause, .segment, .segment, .pause])
        session.finish([])
        #expect(!Composer.render(session).contains("Mes commentaires"))
        #expect(session.canCopyAutomatically)
    }
}

extension SpeechTests {
    @Test func noMoreUploadsAfterKeyFailure() async throws {
        var segments = [(Int, Float)]()
        for _ in 0..<8 {
            segments.append((1100, 0.2))
            segments.append((300, 0))
        }
        let network = TransportStub(Array(repeating: .response(HTTPReply(401)), count: 8))
        let results = await Transcriber.run(
            samples: pcm(segments), anchors: (0..<7).map { $0 * 1400 + 1250 },
            engine: network.engine())
        #expect(results.count == 8)
        #expect(results.allSatisfy { $0.failure == .rejectedKey })
        #expect(await network.requests.count <= 3)
        #expect(await network.delays.isEmpty)
    }

    @Test func placementPreservesOriginalSpelling() {
        var take = Session(engine: .local)
        take.durationMs = 3900
        take.markers = [400, 1270, 1410, 2770].enumerated().map {
            Marker(number: $0.offset + 1, offsetMs: $0.element, point: Point(0, 0))
        }
        let raw = "Je n’aime pas ce tooltip. Garde-le !"
        let words = [
            TimedWord("Je", 450, 520), TimedWord("n’aime", 550, 900), TimedWord("pas", 940, 1100),
            TimedWord("ce", 1600, 1650), TimedWord("tooltip", 1800, 2510), TimedWord("Garde-le", 3050, 3440),
        ]
        take.finish([SpeechSpan(0, 3900, text: raw, words: words)])
        #expect(take.transcript == raw)
        #expect(Composer.align(take).text == "[#1] Je n’aime pas [#2] [#3] ce tooltip. [#4] Garde-le !")
        take.finish([SpeechSpan(0, 3900, text: raw, words: [TimedWord("Autre texte", 50, 120)])])
        #expect(take.markers.allSatisfy { $0.placement == .segment })
        #expect(Composer.align(take).text.hasPrefix(raw))
    }
}

extension SpeechTests {
    @Test func isolatedClickAfterDictationKeepsBothMarkersInThePause() async throws {
        // The last two active 20 ms frames are a faint click at 19.040 s.
        let samples = pcm([(1700, 0), (10_200, 0.02), (7140, 0), (20, 0.003261), (20, 0.002878), (1705, 0)])
        #expect(samples.count == 20_785 * 16)
        let anchors = [12_505, 14_725]
        let sent = (1400 * 16)..<(12_500 * 16)
        #expect(AudioPlan.spans(samples: samples, anchors: anchors) == [sent])
        let stub = TransportStub([.response(good)])
        let spans = await Transcriber.run(samples: samples, anchors: anchors, engine: stub.engine())
        let requests = await stub.requests
        #expect(requests.count == 1)
        let body = try #require(requests.first?.httpBody)
        let expected = try PCM.wav(samples[sent])
        #expect(body.range(of: expected) != nil)
        let text = "Ne déplace pas ce bouton Nuxt."
        #expect(spans == [SpeechSpan(1400, 12_500, text: text)])

        var session = Session(engine: .openAI)
        session.durationMs = 20_785
        session.markers = anchors.enumerated().map {
            Marker(number: $0.offset + 1, offsetMs: $0.element, point: Point(1, 2))
        }
        let ids = session.markers.map(\.id)
        session.finish(spans)
        #expect(session.status == .complete && session.canCopyAutomatically)
        #expect(session.transcript == text)
        #expect(session.markers.map(\.id) == ids)
        #expect(session.markers.map(\.number) == [1, 2])
        #expect(session.markers.map(\.offsetMs) == anchors)
        #expect(session.markers.map(\.placement) == [.pause, .pause])
        let export = Composer.render(session)
        #expect(export.hasPrefix(text + " [#1] [#2]\n"))
        #expect(!export.contains("00:12.505") && !export.contains("00:14.725"))
    }

    @Test func shortAndSoftSyllablesStayWithTheAdjacentPhrase() throws {
        let endings: [[(Int, Float)]] = [
            [(100, 0.0031)], [(40, 0.0031), (80, 0.0013)], [(20, 0.0016), (40, 0.0031)], [(40, 0.012)],
        ]
        for ending in endings {
            let samples = pcm([(200, 0), (1200, 0.02), (1600, 0)] + ending + [(300, 0)])
            let ranges = AudioPlan.spans(samples: samples, anchors: [1700])
            #expect(ranges.count == 1)
            let range = try #require(ranges.first)
            #expect(range.contains(200 * 16))
            #expect(range.contains(samples.count - 300 * 16 - 1))
        }
        let opening = pcm([(300, 0), (80, 0.0031), (1500, 0), (1200, 0.02), (300, 0)])
        #expect(AudioPlan.spans(samples: opening, anchors: [1100]) == [0..<opening.count])
    }

    @Test func realSecondPhraseKeepsItsErrorUntilTargetedRetrySucceeds() async throws {
        let samples = pcm([(200, 0), (1200, 0.02), (600, 0), (900, 0.01), (300, 0)])
        let cut = 1700 * 16
        let second = cut..<samples.count
        #expect(AudioPlan.spans(samples: samples, anchors: [1700]) == [0..<cut, second])
        let expected = try PCM.wav(samples[second])
        let first = SpeechSpan(0, 1700, text: "Garde le bouton.")
        let previous = [first, SpeechSpan(1700, 3200, failure: .invalidResponse)]
        let cases: [(HTTPReply, Reason)] = [
            (HTTPReply(204), .emptyResponse), (HTTPReply(200), .emptyResponse),
            (HTTPReply(200, Data(#"{"text":""}"#.utf8)), .noSpeech),
            (HTTPReply(200, Data(#"{"text":"  \n"}"#.utf8)), .noSpeech),
            (HTTPReply(200, Data("{bad".utf8)), .invalidResponse),
            (HTTPReply(400), .transcriptionRefused), (HTTPReply(422), .transcriptionRefused),
        ]
        for (reply, reason) in cases {
            let stub = TransportStub([.response(reply), .response(good)])
            let failed = await Transcriber.run(samples: samples, anchors: [], engine: stub.engine(), retry: previous)
            #expect(failed == [first, SpeechSpan(1700, 3200, failure: reason)])
            #expect(await stub.requests.count == 1)
            var session = Session(engine: .openAI)
            session.finish(failed)
            #expect(session.status == .partial && !session.canCopyAutomatically)
            #expect(session.transcript == first.text)

            let fixed = await Transcriber.run(samples: samples, anchors: [], engine: stub.engine(), retry: failed)
            let requests = await stub.requests
            #expect(requests.count == 2)
            #expect(await stub.delays.isEmpty)
            for request in requests {
                let body = try #require(request.httpBody)
                #expect(body.range(of: expected) != nil)
            }
            #expect(fixed == [first, SpeechSpan(1700, 3200, text: "Ne déplace pas ce bouton Nuxt.")])
            session.finish(fixed)
            #expect(session.status == .complete && session.canCopyAutomatically)
            #expect(session.transcript == "Garde le bouton. Ne déplace pas ce bouton Nuxt.")
        }
    }
}
