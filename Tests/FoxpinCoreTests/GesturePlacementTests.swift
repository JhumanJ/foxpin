import Foundation
import Testing

@testable import FoxpinCore

struct GesturePlacementTests {
    @Test func untimedSpeechKeepsPlacementInLocalDetailsAndRecopiesOldPromptsExactly() throws {
        let home = try makeTemp()
        defer { try? FileManager.default.removeItem(at: home) }
        let store = ArchiveStore(root: home)
        var take = Session(engine: .openAI)
        take.metadataLanguage = .en
        take.durationMs = 1800
        take.markers = [Marker(number: 1, offsetMs: 825, point: Point(15, 30))]
        take.finish([SpeechSpan(0, 1800, text: "Déplace ce bouton.")])
        let saved = try store.save(Snapshot(take))
        let reader = try store.reader(take.id)
        let marker = try reader.marker(1)
        #expect(marker.offsetMs == 825 && Detail(marker, sections: []).placement == .segment)
        #expect(TimelineEntry.entries(reader.session).first { $0.number == 1 }?.placement == .segment)
        let warning = "Approximate placement in the dictation."
        #expect(!saved.prompt.contains(warning))
        #expect(try reader.prompt().hasPrefix("Déplace ce bouton. [#1]\n\n## "))

        // A previous export is a stored document. Never remove its original warning on recopy.
        let archived = Data(saved.prompt.replacingOccurrences(of: "\n\n## ", with: "\n\(warning)\n\n## ").utf8)
        var previous = saved.session
        previous.promptSHA256 = archived.digest
        let folder = home.appendingPathComponent("sessions/\(take.id)")
        try archived.write(to: folder.appendingPathComponent("prompt.md"))
        try Coding.encoder.encode(previous).write(to: folder.appendingPathComponent("session.json"))
        #expect(try Data(store.reader(take.id).prompt().utf8) == archived)
    }

    @Test @MainActor func clickAndDragStartStayAtTheirActualAudioTimes() throws {
        let timeline = Timeline(engine: .local)
        let point = Point(100, 100)
        var clock = RecordingClock(start: 0, microphone: true)
        let times = [3450, 4850, 7050]
        for time in times {
            let down = UInt64(time) * 1_000_000
            clock.record(bufferStart: down - 50_000_000, previousSamples: (time - 50) * 16)
            let ticket = try #require(timeline.reserve(point: point, offset: clock.offset(at: down)))
            if ticket.number == 2 {
                // The user releases the button after saying “barre”.
                clock.record(bufferStart: 5_400_000_000, previousSamples: 5400 * 16)
                timeline.invalidateSpeculation(ticket)
                _ = try #require(timeline.region(ticket, box: Box(100, 100, 150, 100), anchor: point))
            }
        }
        var take = timeline.session
        take.durationMs = 8200
        let text = "je veux que quand je clique là la barre bleue elle glisse en gros de là à là"
        // Synthetic word times. The second gesture is inside “la”, closer to its end.
        let words = [
            TimedWord("je", 2710, 2850), TimedWord(" veux", 2850, 3110), TimedWord(" que", 3110, 3400),
            TimedWord(" quand", 3500, 3730), TimedWord(" je", 3730, 3830), TimedWord(" clique", 3830, 4120),
            TimedWord(" là", 4120, 4480), TimedWord(" la", 4760, 4910), TimedWord(" barre", 4910, 5250),
            TimedWord(" bleue", 5250, 5540), TimedWord(" elle", 5620, 5780), TimedWord(" glisse", 5790, 6210),
            TimedWord(" en", 6410, 6580), TimedWord(" gros", 6580, 7010), TimedWord(" de", 7080, 7290),
            TimedWord(" là", 7290, 7530), TimedWord(" à", 7530, 7690), TimedWord(" là", 7690, 8030),
        ]
        take.finish([SpeechSpan(2400, take.durationMs, text: text, words: words)])
        #expect(take.markers.map(\.offsetMs) == times)
        #expect(take.markers.map(\.kind) == [.element, .region, .element])
        #expect(take.markers.map(\.placement) == [.word, .word, .word])
        #expect(take.transcript == text)
        #expect(
            Composer.render(take).hasPrefix(
                "je veux que [#1] quand je clique là la [#2] barre bleue elle glisse en gros [#3] de là à là\n"))
    }

    @Test func longPausesDoNotAttractClicksInsideAdjacentWords() {
        var take = Session(engine: .local)
        take.durationMs = 2600
        take.markers = [705, 1340, 1740].enumerated().map {
            Marker(number: $0.offset + 1, offsetMs: $0.element, point: Point(0, 0))
        }
        let words = [
            TimedWord(" Déplace", 200, 640), TimedWord(" ça", 640, 820), TimedWord(" de", 1230, 1400),
            TimedWord(" là", 1400, 1640), TimedWord(" à", 1640, 1800), TimedWord(" là", 1800, 2040),
        ]
        take.finish([SpeechSpan(0, take.durationMs, text: "Déplace ça, de là à là.", words: words)])
        #expect(Composer.align(take).text == "Déplace [#1] ça, de [#2] là à [#3] là.")
    }

    @Test func pausesKeepOrderingPunctuationAndOriginalSpacing() {
        var take = Session(engine: .local)
        take.durationMs = 3000
        take.markers = [(8, 2050), (5, 800), (3, 800), (7, 1500), (1, 200), (9, 2150)].map {
            Marker(number: $0.0, offsetMs: $0.1, point: Point(0, 0))
        }
        let words = [
            TimedWord("Ici", 300, 700), TimedWord(" !", 700, 750), TimedWord(" Et", 1550, 1750),
            TimedWord(" là", 1750, 2030),
        ]
        let text = "Ici !  Et là."
        take.finish([SpeechSpan(0, take.durationMs, text: text, words: words)])
        #expect(take.transcript == text)
        #expect(Composer.align(take).text == "[#1] Ici !  [#3] [#5] [#7] Et là. [#8] [#9]")
    }

    @Test func smallOverlapsSplitAtTheirMidpointAndInvalidTimesFallBack() {
        var take = Session(engine: .local)
        take.durationMs = 900
        take.markers = [470, 550].enumerated().map {
            Marker(number: $0.offset + 1, offsetMs: $0.element, point: Point(0, 0))
        }
        let text = "Ici et là."
        let words = [TimedWord("Ici", 300, 540), TimedWord("et", 460, 580), TimedWord("là", 580, 820)]
        take.finish([SpeechSpan(0, take.durationMs, text: text, words: words)])
        #expect(Composer.align(take).text == "Ici [#1] et [#2] là.")
        let inconsistent = [words[0], TimedWord("et", 460, 490), words[2]]
        take.finish([SpeechSpan(0, take.durationMs, text: text, words: inconsistent)])
        #expect(take.markers.map(\.placement) == [.segment, .segment])
        #expect(Composer.align(take).text == "Ici et là. [#1] [#2]")
        for language in AppLanguage.allCases {
            take.metadataLanguage = language
            let heading = language.localized("Repères")
            #expect(Composer.render(take).hasPrefix("Ici et là. [#1] [#2]\n\n## \(heading)\n"))
        }
    }
}
