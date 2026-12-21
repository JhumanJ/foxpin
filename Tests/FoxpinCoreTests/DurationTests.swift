import AppKit
import Darwin
import Foundation
import FoxpinCore
import FoxpinMac
import Testing

private actor AudioProbe {
    var counts: [Int] = []
    func receive(_ request: URLRequest) throws -> HTTPReply {
        guard let data = request.httpBody, data.count < 25_000_000 else { throw Reason.tooLarge }
        counts.append(data.count)
        return HTTPReply(200, Data(#"{"text":"Laisse cet élément puis regarde la suite."}"#.utf8))
    }
}

/// Use an isolated, optimized test process for comparable RSS and timings.
struct DurationTests {
    @Test
    @MainActor func tenMinuteTake() async throws {
        func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
        func ms(_ t: UInt64) -> String { String(format: "%.3f", Double(t) / 1e6) }
        func peak() -> Int {
            var usage = rusage()
            _ = getrusage(RUSAGE_SELF, &usage)
            return Int(usage.ru_maxrss)
        }
        let folder = try makeTemp()
        defer { try? FileManager.default.removeItem(at: folder) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let base = peak()
        var samples = [Float](repeating: 0.14, count: 600 * 16000)
        // Two real valleys in 600 seconds. Bursts of points and passive clicks don't add cuts.
        for center in [200, 425] {
            for i in (center * 16000 - 3200)..<(center * 16000 + 3200) { samples[i] = 0 }
        }
        let recorder = Timeline(engine: .openAI, navigation: true)
        let id = recorder.session.id
        let hit = Acceptance.sample().markers[0]
        var latencies: [UInt64] = []
        for offset in [45_000, 45_080, 200_000, 200_100, 305_000, 425_000, 515_000, 599_990] {
            let time = now()
            let ticket = recorder.reserve(point: Point(708, 268), offset: offset)
            latencies.append(now() - time)
            guard let ticket, var marker = recorder.marker(for: ticket) else { throw Reason.noElement }
            marker.app = hit.app
            marker.ax = hit.ax
            marker.web = hit.web
            #expect(recorder.publish(ticket, marker, finished: true))
        }
        for i in 0..<30 {
            recorder.action(.init(.click, i * 20_000 + 1000, role: "AXButton", label: "Ouvrir"))
            if i % 10 == 0 {
                recorder.action(.init(.switchApp, i * 20_000 + 1200, app: i == 10 ? "Finder" : "Google Chrome"))
            }
        }
        let store = ArchiveStore(root: folder)
        let finalizer = Finalizer(archive: store, compress: { _ in throw Reason.unavailable })
        let probe = AudioProbe()
        let engine = OpenAIEngine(key: "fake", transport: { try await probe.receive($0) })
        let delivery = Delivery()
        #expect(delivery.begin(id))
        let start = now()
        let result = await finalizer.stop(
            recorder, samples: samples, durationMs: 600_000, engine: engine, keepAudio: false)
        let copy = delivery.finish(id, result: result) { Clipboard.write($0, to: board) }
        let elapsed = now() - start
        let high = peak()
        let calls = await probe.counts
        let r = try store.reader(id)
        let prompt = try r.prompt()
        #expect(calls.count == 3)
        #expect(r.session.markers.count == 8)
        #expect(r.session.actions.filter { $0.kind == .click }.count == 30)
        #expect(copy == true && board.string(forType: .string) == prompt)
        print("MESURE · 600 s PCM 16 kHz · 8 repères · 30 clics ordinaires · 3 changements d’app")
        print("MESURE · requêtes simulées \(calls.count) · octets multipart \(calls.sorted())")
        print("MESURE · réservation max \(ms(latencies.max()!)) ms · Stop à la copie \(ms(elapsed)) ms")
        print(
            "MESURE · texte \(prompt.count) caractères / \(prompt.utf8.count) octets · RSS initial max \(base) octets · pic \(high) octets"
        )
    }
}
