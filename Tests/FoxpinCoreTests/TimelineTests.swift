import Foundation
import Testing

@testable import FoxpinCore

struct GestureTests {
    @Test func consumption() {
        let p = Point(80, 100)
        var g = GestureGate()
        #expect(g.start(at: p, modifiers: [], pointing: .option) == .pass)
        #expect(
            g.start(at: p, modifiers: [.option, .control], pointing: .option, heldRecord: [.option, .control])
                == .begin(p))
        #expect(g.move(to: Point(80, 104)) == .swallow)
        #expect(g.release(at: Point(80, 106)) == .end(nil))
        for x in [-12.0, 12] {
            for y in [-31.0, 31] {
                let target = Point(p.x + x, p.y + y)
                #expect(
                    g.start(at: p, modifiers: [.option, .control], pointing: [.option, .control]).consumed)
                #expect(g.move(to: target) == .dragging(Box(from: p, to: target)))
                #expect(g.release(at: target) == .end(Box(from: p, to: target)))
            }
        }
        g.armRegion()
        #expect(g.selectingRegion)
        #expect(g.start(at: p, modifiers: [], pointing: [.option, .control]) == .begin(p))
        #expect(g.selectingRegion)
        #expect(g.cancel() == .cancelled)
        #expect(!g.selectingRegion)
        #expect(g.move(to: p) == .swallow)
        #expect(g.release(at: p) == .swallow)
        #expect(g.release(at: p) == .pass)
        _ = g.start(at: p, modifiers: .option, pointing: .option)
        #expect(g.stop() == .end(nil))
        #expect(g.release(at: p) == .swallow)
    }
    @Test func stoppingDuringARegionCommitsTheGestureOnce() {
        let start = Point(80, 100)
        for end in [Point(81, 102), Point(120, 132)] {
            var gate = GestureGate()
            gate.armRegion()
            #expect(gate.start(at: start, modifiers: [], pointing: .option) == .begin(start))
            _ = gate.move(to: end)
            #expect(gate.stop() == .end(end.x == 81 ? nil : Box(from: start, to: end)))
            #expect(gate.stop() == .pass)
            #expect(gate.release(at: end) == .swallow)
        }
    }

    @Test func sampleClockAndHold() {
        var clock = RecordingClock(start: 1_000_000_000, microphone: true)
        #expect(clock.offset(at: 1_320_000_000) == 0)
        clock.record(bufferStart: 1_400_000_000, previousSamples: 0)
        #expect(clock.offset(at: 1_441_000_000) == 41)
        clock.record(bufferStart: 1_500_000_000, previousSamples: 1600)
        #expect(clock.offset(at: 1_501_000_000) == 101)
        #expect(RecordingClock(start: 1_000_000_000, microphone: false).offset(at: 1_501_000_000) == 501)
        var key = RecordKey()
        #expect(key.press(0, recording: false) == .start)
        #expect(key.release(120_000_000) == .ignore)
        #expect(key.press(410_000_000, recording: true) == .stop)
        #expect(key.release(940_000_000) == .ignore)
        #expect(key.press(1_000_000_000, recording: false) == .start)
        #expect(key.release(1_600_000_000) == .stop)
    }
}
@MainActor struct TimelineTests {
    let p = Point(-4, 100)
    @Test func journalHidesUnverifiedAndRemovedTargets() throws {
        let timeline = Timeline(engine: .local)
        let token = try #require(timeline.reserve(point: p, offset: 52))
        var target = try #require(timeline.marker(for: token))
        target.ax = AXTarget("AXButton", label: "Provisoire")
        #expect(timeline.publish(token, target, finished: false))
        let provisional = try #require(timeline.checkpoint.session.markers.first)
        #expect(provisional.number == token.number && provisional.offsetMs == 52)
        #expect(provisional.ax == nil && provisional.screenPointPt == nil && !provisional.canHaveImage)
        #expect(timeline.publish(token, target, images: ImagePair(crop: Acceptance.png()), finished: true))
        #expect(timeline.checkpoint.session.markers.first?.ax?.label == "Provisoire")
        #expect(timeline.checkpoint.images.count == 1)
        timeline.undo()
        #expect(timeline.checkpoint.session.markers.isEmpty && timeline.checkpoint.images.isEmpty)
    }

    @Test func navigationNeverRunsOutsideTheEnabledTake() async throws {
        let disabled = Timeline(engine: .none)
        let actions = [
            Navigation(.click, 10), Navigation(.scroll, 15), Navigation(.switchApp, 20, app: "Finder"),
            Navigation(.page, 25, page: "https://example.org/demo"),
            Navigation(.modal, 30, role: "AXDialog", label: "Confirmation"),
        ]
        for action in actions { #expect(disabled.action(action) == nil) }
        #expect(disabled.session.actions.isEmpty)
        let timeline = Timeline(engine: .none, navigation: true)
        for action in actions { #expect(timeline.action(action) != nil) }
        #expect(!timeline.session.hasContent && !timeline.session.canCopyAutomatically)
        let snapshot = await timeline.seal(durationMs: 40)
        #expect(snapshot?.session.actions == actions)
        #expect(timeline.action(.init(.click, 50)) == nil)
        #expect(!timeline.labelClick(.init(.click, 10, app: "Finder"), at: 0))
        #expect(timeline.session.actions == actions)
        #expect(await timeline.seal(durationMs: 100) == nil)
    }

    @Test func delayedEvidenceNeverReordersOrRelabelsClicks() async throws {
        let timeline = Timeline(engine: .none, navigation: true)
        timeline.action(.init(.scroll, 20))
        timeline.action(.init(.scroll, 60))
        let first = try #require(timeline.action(.init(.click, 100)))
        let second = try #require(timeline.action(.init(.click, 100)))
        timeline.action(.init(.switchApp, 140, app: "Finder"))
        timeline.action(.init(.page, 80, page: "https://example.org/items/9271?filter=open&code=hidden#dialog"))
        let valid = Navigation(
            .click, 100, app: "Chrome", role: "AXButton", label: "Éditer", page: "https://example.org/items/:id")
        #expect(!timeline.labelClick(valid, at: -1))
        #expect(!timeline.labelClick(valid, at: 1))
        #expect(!timeline.labelClick(.init(.click, 101, app: "Chrome"), at: first))
        #expect(!timeline.labelClick(.init(.modal, 100, role: "AXSheet"), at: second))
        #expect(timeline.labelClick(valid, at: second))
        #expect(!timeline.labelClick(.init(.click, 100, app: "Autre"), at: second))
        let snapshot = await timeline.seal(durationMs: 120)
        let session = try #require(snapshot?.session)
        #expect(session.durationMs == 140)
        #expect(session.actions.map(\.kind) == [.scroll, .page, .click, .click, .switchApp])
        #expect(session.actions.map(\.offsetMs) == [20, 80, 100, 100, 140])
        #expect(session.actions[0].endMs == 60)
        #expect(session.actions[1].page == "https://example.org/items/:id?filter=open&code=hidden")
        #expect(session.actions[2] == Navigation(.click, 100))
        #expect(session.actions[3] == valid)
        #expect(!timeline.labelClick(valid, at: first))
    }

    @Test func latePageOrModalSeparatesScrollingEpisodes() async throws {
        let timeline = Timeline(engine: .local, navigation: true)
        for offset in [10, 50, 140, 400, 950, 1000] {
            timeline.action(.init(.scroll, offset))
        }
        timeline.action(.init(.modal, 300, role: "AXSheet", label: "Confirmer"))
        timeline.action(.init(.page, 100, page: "https://example.org/demo"))
        #expect(timeline.action(.init(.page, 350)) == nil)
        #expect(timeline.action(.init(.modal, 1100, role: "AXGroup")) == nil)
        let snapshot = await timeline.seal(durationMs: 200)
        let session = try #require(snapshot?.session)
        #expect(session.durationMs == 1000)
        #expect(session.actions.map(\.kind) == [.scroll, .page, .scroll, .modal, .scroll, .scroll])
        #expect(session.actions.map(\.offsetMs) == [10, 100, 140, 300, 400, 950])
        #expect(session.actions.compactMap(\.endMs) == [50, 1000])
    }

    @Test func reverseAndUndo() async throws {
        let timeline = Timeline(engine: .none)
        let tickets = [150, 150, 490].map { timeline.reserve(point: p, offset: $0)! }
        #expect(Set(tickets.map(\.marker)).count == 3)
        for t in tickets.reversed() {
            var marker = try #require(timeline.marker(for: t))
            marker.ax = AXTarget("AXButton", label: "Item \(t.number)")
            #expect(timeline.publish(t, marker, finished: true))
            #expect(!timeline.publish(t, marker, finished: true))
        }
        #expect(timeline.session.markers.map(\.number) == [1, 2, 3])
        let snap = await timeline.seal(durationMs: 500)
        #expect(snap?.session.markers.compactMap(\.ax?.label) == ["Item 1", "Item 2", "Item 3"])
        let second = await timeline.seal(durationMs: 500)
        #expect(second == nil)
        let next = Timeline(engine: .none)
        let a = next.reserve(point: p, offset: 1)!
        let b = next.reserve(point: p, offset: 2)!
        let oldB = next.marker(for: b)!
        #expect(next.undo() == 2)
        #expect(!next.publish(b, oldB, finished: true))
        let c = next.reserve(point: p, offset: 3)!
        let d = next.reserve(point: p, offset: 4)!
        #expect([a, c, d].map(\.number) == [1, 3, 4])
    }
    @Test func boundedStopAndLateResult() async throws {
        let t = Timeline(engine: .openAI)
        let a = t.reserve(point: p, offset: 300)!
        let b = t.reserve(point: p, offset: 310)!
        var blocked = t.marker(for: a)!
        blocked.ax = AXTarget("AXButton", label: "Publier")
        #expect(t.publish(a, blocked, finished: false))
        let last = t.marker(for: b)!
        // This test and seal run on MainActor. The queued delivery can only
        // run once seal has suspended with its continuation installed.
        let delivery = Task { @MainActor in
            #expect(t.phase == .finalizing)
            #expect(t.publish(b, last, finished: true))
        }
        let start = ContinuousClock.now
        let result = await t.seal(durationMs: 320, budgetMs: 120)
        let end = ContinuousClock.now
        await delivery.value
        let sealed = try #require(result)
        #expect(start.duration(to: end) < .milliseconds(500))
        #expect(sealed.session.markers.map(\.number) == [1, 2])
        #expect(sealed.session.markers.first?.ax?.label == "Publier")
        #expect(sealed.session.markers.map(\.warnings) == [[.timeout], []])
        #expect(!t.publish(a, blocked, finished: true))
        #expect(!Timeline(engine: .none).publish(a, blocked, finished: true))
    }
    @Test func speculationDoesNotLeak() async {
        let t = Timeline(engine: .none, navigation: true)
        t.action(.init(.scroll, 4))
        t.action(.init(.scroll, 33))
        let a = t.reserve(point: p, offset: 100)!
        let first = t.marker(for: a)!
        let region = t.region(a, box: Box(-4, 100, 180, 90), anchor: p)!
        #expect(!t.publish(a, first, finished: true))
        #expect(t.publish(region, t.marker(for: region)!, finished: true))
        let snapshot = await t.seal(durationMs: 300)
        #expect(snapshot?.session.markers.first?.kind == .region)
        #expect(snapshot?.session.actions.count == 1)
        #expect(snapshot?.session.actions.first?.endMs == 33)
    }
}
