//
//  MotionHiddenTests.swift
//  SpacemanTests
//

import AppKit
import XCTest
@testable import Spaceman

/// The tracker on fakes, on the Dock but for motions of the bar its host hides: from what starts each, the labels on
/// the moving bar's screen are drawn empty for the motion's span, cut at once and never faded, their windows kept in;
/// then, once a reading taken since is in hand, drawn again from it. How hides meet, are held and end is `HidesTests`';
/// these pin where the tracker starts, holds and ends them.
final class MotionHiddenTests: MotionOnFakesTestCase {

    private let span: TimeInterval = 0.25
    /// Why a motion is hidden.
    private static let why = "the test hides it"
    private let offTheBars = CGPoint(x: 1259, y: 623)

    /// What a frame drew, at the time it reached the screen: labels, or none.
    private struct Shown {
        let at: TimeInterval
        let drawn: Bool
    }

    /// Frames until `time`, the reader answering `bars` in each, measured in the first if `measured`: what each drew.
    /// Each renders, and none orders the windows out, while tracking runs.
    private func frames(
        until time: TimeInterval, showing bars: [BarLayout], measured: Bool = false,
        file: StaticString = #filePath, line: UInt = #line
    ) -> [Shown] {
        var shown: [Shown] = []
        var measure = measured
        while system.now < time, clock.isRunning {
            let renders = overlay.renders.count, hides = overlay.hides
            frame(showing: bars, measured: measure)
            measure = false
            guard clock.isRunning else { break }
            XCTAssertEqual(overlay.renders.count, renders + 1, "a frame renders", file: file, line: line)
            XCTAssertEqual(overlay.hides, hides, "a hide keeps the windows in", file: file, line: line)
            XCTAssertTrue(overlay.isShowing, file: file, line: line)
            let drawn = overlay.renders.last?.labels.isEmpty == false
            shown.append(Shown(at: clock.targetTime ?? system.now, drawn: drawn))
        }
        return shown
    }

    /// A frame in which the reader has nothing new: its latest reading stays the one before.
    private func stalledFrame() {
        system.now += clock.frameDuration
        clock.frame(target: system.now + clock.frameDuration)
    }

    /// That `shown` drew no labels in any frame reaching the screen before `until`, and drew them in every one after,
    /// with some of each.
    private func assertHidden(
        until: TimeInterval, in shown: [Shown], file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(shown.map(\.drawn), shown.map { $0.at >= until }, file: file, line: line)
        XCTAssertTrue(shown.contains { !$0.drawn }, "no frame hid the labels", file: file, line: line)
        XCTAssertTrue(shown.contains { $0.drawn }, "no frame drew the labels again", file: file, line: line)
    }

    /// That the labels drawn last sit at rest on `bar`'s captions, neither sliding, shifting nor riding a grow there.
    private func assertDrawnAtRest(on bar: BarLayout, file: StaticString = #filePath, line: UInt = #line) {
        let last = overlay.renders.last
        XCTAssertEqual(last?.retraction, 0, file: file, line: line)
        XCTAssertNil(last?.slide, file: file, line: line)
        XCTAssertEqual(last?.labels.compactMap(\.shift).count, 0, file: file, line: line)
        XCTAssertEqual(last?.labels.compactMap(\.grow).count, 0, file: file, line: line)
        XCTAssertEqual(drawnCentres, bar.captions.map(\.centre), file: file, line: line)
    }

    /// When the reader noticed a change its latest reading shows: halfway back to the reading before.
    private var readingChangedAt: TimeInterval {
        system.now - clock.frameDuration / 2
    }

    /// The labels' one hide's end.
    private func until(of labels: MissionControlLabels) throws -> TimeInterval {
        XCTAssertEqual(labels.hides.all.count, 1)
        return try XCTUnwrap(labels.hides.all.first?.until)
    }

    // MARK: Opening

    /// Drawn empty from tracking's start, though the last session's bar would slide in, and for the span from the
    /// bar's first reading, where it ends later; then drawn from the reader at once, with no slide; the windows kept
    /// in all along, so the labels are on time.
    func testAHiddenOpenDrawsNothingFromTrackingsStartUntilItsSpanFromTheFirstBarThenTheLatestReading() throws {
        let labels = makeLabels { $0.open = .hide(for: self.span, Self.why) }
        let names = try layout(.names(3))
        labels.restingLayouts = [names]

        labels.missionControlBegan(at: system.now)
        XCTAssertTrue(labels.isTracking)
        XCTAssertNil(labels.slide)
        XCTAssertTrue(noted("open (hidden)"))
        XCTAssertEqual(labels.hides.all.map(\.until), [labels.trackingStarted + span])
        XCTAssertNil(labels.hides.all.first?.screen)

        let until = system.now + clock.frameDuration + span
        assertHidden(until: until, in: frames(until: until + 0.1, showing: [names], measured: true))
        assertDrawnAtRest(on: names)
        XCTAssertEqual(labels.hides.all.count, 0)
    }

    /// The poll's tracking hides the open too: its start is all the tracker sees of it without the window server.
    func testAHiddenOpenIsHiddenFromTheStartOfTrackingThePollBegan() throws {
        let labels = makeLabels { $0.open = .hide(for: self.span, Self.why) }
        labels.beginTracking()
        XCTAssertEqual(labels.hides.all.map(\.until), [labels.trackingStarted + span])
    }

    /// Past its span, a hide waits for a reading taken after its trigger: the reader stalled, the labels stay empty
    /// until one lands, and then for the open's span from that first reading of the bar.
    func testAHideOutlastsItsSpanUntilAReadingTakenSinceIsInHand() throws {
        let labels = makeLabels { $0.open = .hide(for: self.span, Self.why) }
        let names = try layout(.names(3))
        labels.missionControlBegan(at: system.now)
        let opened = labels.trackingStarted

        while system.now < opened + span + 0.2 {
            stalledFrame()
            XCTAssertEqual(overlay.renders.last?.labels.count, 0)
        }
        XCTAssertEqual(labels.hides.all.count, 1)
        frame(showing: [names], measured: true)
        let until = system.now + span
        XCTAssertEqual(labels.hides.all.map(\.until), [until])
        assertHidden(until: until, in: frames(until: until + 0.1, showing: [names]))
        assertDrawnAtRest(on: names)
    }

    /// An open whose session began on an event that came too soon, its span over before the host reports the bar, is
    /// hidden from the bar's first reading all the same, as a stray 1508 leaves it on WindowManager.
    func testAnOpenIsHiddenFromItsFirstBarAfterTrackingsStartOutlastedItsSpan() throws {
        let labels = makeLabels { $0.open = .hide(for: self.span, Self.why) }
        let names = try layout(.names(3))
        labels.missionControlBegan(at: system.now)
        let opened = labels.trackingStarted
        while system.now < opened + span + clock.frameDuration { frame(showing: []) }
        XCTAssertTrue(labels.isTracking)
        XCTAssertTrue(labels.hides.isEmpty)

        frame(showing: [names], measured: true)
        let until = readingChangedAt + span
        XCTAssertEqual(labels.hides.all.map(\.until), [until])
        XCTAssertNil(labels.hides.all.first?.screen)
        XCTAssertEqual(overlay.renders.last?.labels.count, 0)
        assertHidden(until: until, in: frames(until: until + 0.1, showing: [names]))
        assertDrawnAtRest(on: names)
    }

    // MARK: The thumbnails moving

    /// Cut in the frame whose reading shows the thumbnails slid, drawn empty, not ordered out, for the span from when
    /// the reader noticed it; then drawn where they went.
    func testAHiddenShiftCutsTheLabelsAtTheReadingThatShowsItForItsSpan() throws {
        let labels = makeLabels { $0.shift = .hide(for: self.span, Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))
        let renders = overlay.renders.count, hides = overlay.hides

        let shifted = try layout(.thumbnails(3, dx: 87))
        frame(showing: [shifted], measured: true)
        XCTAssertEqual(overlay.renders.count, renders + 1)
        XCTAssertEqual(overlay.renders.last?.labels.count, 0)
        XCTAssertEqual(overlay.hides, hides)
        XCTAssertNil(labels.shift)
        XCTAssertTrue(noted("shift 87.0 (hidden)"))
        XCTAssertEqual(labels.hides.all.first?.screen, shifted.screen)
        let until = try until(of: labels)
        XCTAssertEqual(until, readingChangedAt + span, accuracy: 1e-9)

        assertHidden(until: until, in: frames(until: until + 0.1, showing: [shifted]))
        assertDrawnAtRest(on: shifted)
    }

    /// A second shift inside the span restarts it from the second, past where the first would have ended, and the
    /// labels are drawn where the latest reading has the thumbnails.
    func testASecondTriggerInsideTheSpanRestartsIt() throws {
        let labels = makeLabels { $0.shift = .hide(for: self.span, Self.why) }
        let middle = try layout(.thumbnails(3))
        open(labels, onto: middle)
        let shifted = try layout(.thumbnails(3, dx: 87))
        frame(showing: [shifted], measured: true)
        let first = try until(of: labels)

        XCTAssertTrue(frames(until: system.now + span / 2, showing: [shifted]).allSatisfy { !$0.drawn })
        frame(showing: [middle], measured: true)
        let until = try until(of: labels)
        XCTAssertEqual(until, readingChangedAt + span, accuracy: 1e-9)
        XCTAssertGreaterThan(until, first + span / 3)

        assertHidden(until: until, in: frames(until: until + 0.1, showing: [middle]))
        assertDrawnAtRest(on: middle)
    }

    /// The pointer entering the names hides nothing: the labels stay on them until the reading that shows the names
    /// grown into thumbnails, which cuts them for the span from when the reader noticed; they ride no grow, then are
    /// drawn on the thumbnails.
    func testAHiddenGrowCutsTheLabelsAtTheReadingThatShowsTheNamesGrown() throws {
        let labels = makeLabels { $0.grow = .hide(for: self.span, Self.why) }
        let names = try layout(.names(3)), thumbnails = try layout(.thumbnails(3))
        open(labels, onto: names)

        movePointer(to: DockBar.names(3).point(at: 1))
        frame(showing: [names])
        XCTAssertEqual(overlay.renders.last?.labels.count, names.captions.count)
        XCTAssertNil(labels.pendingGrow)
        XCTAssertTrue(labels.hides.isEmpty)

        frame(showing: [thumbnails], measured: true)
        XCTAssertEqual(overlay.renders.last?.labels.count, 0)
        XCTAssertTrue(noted("grow (hidden)"))
        XCTAssertEqual(labels.hides.all.first?.screen, thumbnails.screen)
        let until = try until(of: labels)
        XCTAssertEqual(until, readingChangedAt + span, accuracy: 1e-9)

        assertHidden(until: until, in: frames(until: until + 0.1, showing: [thumbnails]))
        XCTAssertNil(labels.grow)
        assertDrawnAtRest(on: thumbnails)
    }

    /// A bar whose first reading this session has it grown already, the pointer in the names' band as Mission Control
    /// opened, is hidden for the grow from that reading.
    func testAHiddenGrowCutsTheLabelsOfABarFirstSeenGrown() throws {
        let labels = makeLabels { $0.grow = .hide(for: self.span, Self.why) }
        let thumbnails = try layout(.thumbnails(3))
        labels.missionControlBegan(at: system.now)

        frame(showing: [thumbnails], measured: true)
        let until = system.now + span
        XCTAssertTrue(noted("grow (hidden)"))
        XCTAssertEqual(labels.hides.all.map(\.screen), [thumbnails.screen])
        XCTAssertEqual(labels.hides.all.map(\.until), [until])

        assertHidden(until: until, in: frames(until: until + 0.1, showing: [thumbnails]))
        assertDrawnAtRest(on: thumbnails)
    }

    /// A bar's motion hides its own screen's labels only: the grow on one display leaves the other's drawn.
    func testAHideOfOneBarsMotionLeavesTheOtherScreensLabelsDrawn() throws {
        system.screens = [FakeSystem.screen, FakeSystem.builtIn]
        let labels = makeLabels { $0.grow = .hide(for: self.span, Self.why) }
        let names = try layout(.names(3)), other = try layout(.names(3, on: FakeSystem.builtIn))
        labels.missionControlBegan(at: system.now)
        _ = frames(until: system.now + 0.35, showing: [names, other], measured: true)
        XCTAssertEqual(Set(overlay.renders.last?.labels.map(\.screen) ?? []), [names.screen, other.screen])

        movePointer(to: DockBar.names(3).point(at: 1))
        let thumbnails = try layout(.thumbnails(3))
        frame(showing: [thumbnails, other], measured: true)
        let grown = readingChangedAt
        XCTAssertEqual(labels.hides.all.map(\.screen), [thumbnails.screen])
        while system.now < grown + span + 0.1 {
            frame(showing: [thumbnails, other])
            let drawnOn = Set(overlay.renders.last?.labels.map(\.screen) ?? [])
            let hidden = try XCTUnwrap(clock.targetTime) < grown + span
            XCTAssertEqual(drawnOn, hidden ? [other.screen] : [thumbnails.screen, other.screen])
        }
    }

    /// Hidden from the window server's event that starts a desktop added, the reader reporting the thumbnails some
    /// frames later: the labels go to them with no glide.
    func testAHiddenAddIsHiddenFromTheWindowServersEventForItsSpan() throws {
        let labels = makeLabels { $0.add = .hide(for: self.span, Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))
        let began = system.now
        labels.missionControlBegan(at: began)
        _ = try frames(until: system.now + 3 * clock.frameDuration, showing: [layout(.thumbnails(3))])

        let added = try layout(.thumbnails(4))
        frame(showing: [added], measured: true)
        XCTAssertNil(labels.reflow)
        XCTAssertTrue(noted("desktop added (hidden)"))
        XCTAssertEqual(labels.hides.all.map(\.until), [began + span])
        XCTAssertEqual(labels.hides.all.map(\.screen), [added.screen])

        assertHidden(until: began + span, in: frames(until: began + span + 0.1, showing: [added]))
        assertDrawnAtRest(on: added)
    }

    /// Without the window server's event, hidden from when the reader noticed the desktop gone.
    func testAHiddenRemoveIsHiddenFromTheReadingThatShowsIt() throws {
        let labels = makeLabels { $0.remove = .hide(for: self.span, Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))

        let removed = try layout(.thumbnails(2))
        frame(showing: [removed], measured: true)
        XCTAssertNil(labels.reflow)
        XCTAssertTrue(noted("desktop removed (hidden)"))
        XCTAssertEqual(labels.hides.all.map(\.screen), [removed.screen])
        let until = try until(of: labels)
        XCTAssertEqual(until, readingChangedAt + span, accuracy: 1e-9)

        assertHidden(until: until, in: frames(until: until + 0.1, showing: [removed]))
        assertDrawnAtRest(on: removed)
    }

    // MARK: Closing

    /// A keyboard close turned back, the reader reporting the bar coming back in: the replayed close stops, and the
    /// labels are hidden from when the reader noticed it, then drawn on the bar at rest.
    func testAHiddenReverseCutsTheLabelsAsTheReaderReportsTheBarBackIn() throws {
        let labels = makeLabels { $0.reverse = .hide(for: self.span, Self.why) }
        let names = try layout(.names(3))
        open(labels, onto: names)
        try frame(showing: [layout(.names(3), retraction: 1)])
        XCTAssertEqual(labels.slide?.to, 1)

        frame(showing: [names])
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.labels.count, 0)
        XCTAssertTrue(noted("reverse (hidden)"))
        XCTAssertNil(labels.hides.all.first?.screen)
        let until = try until(of: labels)
        XCTAssertEqual(until, readingChangedAt + span, accuracy: 1e-9)

        assertHidden(until: until, in: frames(until: until + 0.1, showing: [names]))
        assertDrawnAtRest(on: names)
    }

    /// Mission Control asked back while closing, as the window server says: hidden from its event.
    func testAHiddenReverseCutsTheLabelsAsMissionControlIsAskedBack() throws {
        let labels = makeLabels { $0.reverse = .hide(for: self.span, Self.why) }
        let names = try layout(.names(3))
        open(labels, onto: names)
        try frame(showing: [layout(.names(3), retraction: 1)])

        let asked = system.now
        labels.missionControlBegan(at: asked)
        XCTAssertNil(labels.slide)
        XCTAssertEqual(labels.hides.all.map(\.until), [asked + span])

        assertHidden(until: asked + span, in: frames(until: asked + span + 0.1, showing: [names]))
        assertDrawnAtRest(on: names)
    }

    /// The renders since `count`, every one empty, and tracking over: what a close or zoom under a hide leaves.
    private func assertNothingDrawn(since count: Int, by labels: MissionControlLabels,
                                    file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(labels.isTracking, file: file, line: line)
        XCTAssertGreaterThan(overlay.renders.count, count, file: file, line: line)
        XCTAssertTrue(overlay.renders.dropFirst(count).allSatisfy { $0.labels.isEmpty }, file: file, line: line)
    }

    /// A close reported inside the span is replayed as any close is, from the bar at rest where the reader had it,
    /// but the labels were never drawn there: the hide holds until the close is over, and they never show.
    func testACloseInsideTheSpanKeepsTheLabelsHiddenUntilItsOver() throws {
        let labels = makeLabels { $0.open = .hide(for: 0.5, Self.why) }
        let names = try layout(.names(3))
        labels.missionControlBegan(at: system.now)
        XCTAssertTrue(frames(until: system.now + 0.4, showing: [names], measured: true).allSatisfy { !$0.drawn })
        XCTAssertEqual(labels.retraction, 0)

        let up = try layout(.names(3), retraction: 1)
        frame(showing: [up])
        XCTAssertTrue(noted("close"))
        let close = try XCTUnwrap(labels.slide)
        XCTAssertEqual(close.from, 0)
        XCTAssertEqual(labels.hides.all.map(\.until), [close.timing.end(from: close.reference)])

        while labels.isTracking { frame(showing: [up]) }
        assertNothingDrawn(since: 0, by: labels)
    }

    /// A click off the thumbnails inside the span closes Mission Control as it would; the hide holds until the close
    /// is over.
    func testAClickCloseInsideTheSpanKeepsTheLabelsHiddenUntilItsOver() throws {
        let labels = makeLabels { $0.shift = .hide(for: self.span, Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))
        let shifted = try layout(.thumbnails(3, dx: 87))
        frame(showing: [shifted], measured: true)
        let renders = overlay.renders.count
        _ = frames(until: system.now + span / 2, showing: [shifted])

        labels.handleClick(at: offTheBars)
        let close = try XCTUnwrap(labels.slide)
        XCTAssertEqual(labels.hides.all.map(\.until), [close.timing.end(from: close.reference)])
        while labels.isTracking { frame(showing: [shifted]) }
        assertNothingDrawn(since: renders, by: labels)
    }

    /// Another desktop chosen inside the span zooms as it would; the hide holds until the zoom is over.
    func testAZoomInsideTheSpanKeepsTheLabelsHiddenUntilItsOver() throws {
        let labels = makeLabels { $0.shift = .hide(for: self.span, Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))
        let shifted = try layout(.thumbnails(3, dx: 87))
        frame(showing: [shifted], measured: true)
        let renders = overlay.renders.count
        _ = frames(until: system.now + span / 2, showing: [shifted])

        labels.handleClick(at: DockBar.thumbnails(3, dx: 87).point(at: 1))
        let zoom = try XCTUnwrap(labels.zoom)
        XCTAssertEqual(labels.hides.all.map(\.until), [zoom.timing.end(from: zoom.reference)])
        while labels.isTracking { frame(showing: [shifted]) }
        assertNothingDrawn(since: renders, by: labels)
    }

    /// A close the host follows, reported inside the span: the labels stay hidden as the bar goes up, and go with it.
    func testAFollowedCloseInsideTheSpanTakesTheLabelsWhenTheBarGoes() throws {
        let labels = makeLabels { motion in
            motion.shift = .hide(for: self.span, Self.why)
            motion.closeExpanded = .follow("the test follows it")
        }
        try open(labels, onto: layout(.thumbnails(3)))
        let shifted = try layout(.thumbnails(3, dx: 87))
        frame(showing: [shifted], measured: true)
        let renders = overlay.renders.count

        try frame(showing: [layout(.thumbnails(3, dx: 87), retraction: 1)])
        XCTAssertNil(labels.slide)
        XCTAssertTrue(labels.isTracking)
        frame(showing: [])
        assertNothingDrawn(since: renders, by: labels)
    }

    /// A choice of the current desktop inside the span closes Mission Control as it would; the hide holds until the
    /// close is over.
    func testAChoiceInsideTheSpanKeepsTheLabelsHiddenUntilItsOver() throws {
        let labels = makeLabels { $0.shift = .hide(for: self.span, Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))
        let shifted = try layout(.thumbnails(3, dx: 87))
        frame(showing: [shifted], measured: true)
        let renders = overlay.renders.count
        _ = frames(until: system.now + span / 2, showing: [shifted])

        labels.handleClick(at: DockBar.thumbnails(3, dx: 87).point(at: 0))
        XCTAssertTrue(noted("chose this desktop"))
        let close = try XCTUnwrap(labels.slide)
        XCTAssertEqual(labels.hides.all.map(\.until), [close.timing.end(from: close.reference)])
        while labels.isTracking { frame(showing: [shifted]) }
        assertNothingDrawn(since: renders, by: labels)
    }

    /// A close held under a hide and turned back: the replayed reverse holds the hide too, until it ends, so no label
    /// shows mid-reverse; then they are drawn on the bar at rest.
    func testAReverseOfAHeldCloseHoldsTheHideUntilItEnds() throws {
        let labels = makeLabels { $0.open = .hide(for: 0.5, Self.why) }
        let names = try layout(.names(3))
        labels.missionControlBegan(at: system.now)
        _ = frames(until: system.now + 0.4, showing: [names], measured: true)
        let up = try layout(.names(3), retraction: 1)
        frame(showing: [up])
        let close = try XCTUnwrap(labels.slide)
        XCTAssertEqual(close.to, 1)
        _ = frames(until: system.now + 0.1, showing: [up])

        frame(showing: [names])
        XCTAssertTrue(noted("reverse"))
        let reverse = try XCTUnwrap(labels.slide)
        XCTAssertEqual(reverse.to, 0)
        let until = reverse.timing.end(from: reverse.reference)
        XCTAssertGreaterThan(until, close.timing.end(from: close.reference))
        XCTAssertEqual(labels.hides.all.map(\.until), [until])
        XCTAssertEqual(overlay.renders.last?.labels.count, 0)

        assertHidden(until: until, in: frames(until: until + 0.1, showing: [names]))
        assertDrawnAtRest(on: names)
    }

    /// A zoom moves its own bar: it holds the hides of its screen and of every screen, not another display's.
    func testAZoomHoldsOnlyTheHidesOfItsScreen() throws {
        system.screens = [FakeSystem.screen, FakeSystem.builtIn]
        let labels = makeLabels { motion in
            motion.remove = .hide(for: 0.1, Self.why)
            motion.shift = .hide(for: 0.1, Self.why)
        }
        let thumbnails = try layout(.thumbnails(3)), other = try layout(.thumbnails(3, on: FakeSystem.builtIn))
        labels.missionControlBegan(at: system.now)
        _ = frames(until: system.now + 0.35, showing: [thumbnails, other], measured: true)
        let shifted = try layout(.thumbnails(3, dx: 87)), removed = try layout(.thumbnails(2, on: FakeSystem.builtIn))
        frame(showing: [shifted, other], measured: true)
        frame(showing: [shifted, removed], measured: true)
        let elsewhere = try XCTUnwrap(labels.hides.all.first { $0.screen == removed.screen })
        XCTAssertNotNil(labels.hides.all.first { $0.screen == shifted.screen })

        labels.handleClick(at: DockBar.thumbnails(3, dx: 87).point(at: 1))
        let zoom = try XCTUnwrap(labels.zoom)
        let zoomEnd = zoom.timing.end(from: zoom.reference)
        XCTAssertEqual(labels.hides.all.first { $0.screen == shifted.screen }?.until, zoomEnd)
        XCTAssertLessThan(elsewhere.until, zoomEnd)
        XCTAssertEqual(labels.hides.all.first { $0.screen == removed.screen }?.until, elsewhere.until)
    }

    // MARK: Under a hide

    /// The reader yet to report the bar under a hide: those frames draw empty too, the windows kept in.
    func testWaitingForTheReaderUnderAHideDrawsEmptyAndKeepsTheWindowsIn() throws {
        let labels = makeLabels { $0.open = .hide(for: self.span, Self.why) }
        labels.missionControlBegan(at: system.now)
        XCTAssertEqual(overlay.hides, 0)

        let waiting = frames(until: system.now + 0.2, showing: [])
        XCTAssertFalse(waiting.isEmpty)
        XCTAssertTrue(waiting.allSatisfy { !$0.drawn })
        XCTAssertTrue(labels.isTracking)
    }

    /// A hide starting while the labels are hidden, the swipe's report awaited, draws its screen's window, empty, held
    /// for the labels to come back on time.
    func testAHideStartingWhileTheLabelsAreHiddenHoldsItsScreensWindow() throws {
        let labels = makeLabels { $0.shift = .hide(for: self.span, Self.why) }
        let thumbnails = try layout(.thumbnails(3)), shifted = try layout(.thumbnails(3, dx: 87))
        open(labels, onto: thumbnails)

        swipe.gesture = 1
        swipe.state = .swiping(retraction: 0.3)
        let hidden = overlay.hides, drawn = overlay.renders.count
        unreportedFrame(showing: thumbnails, measured: false)
        XCTAssertEqual(overlay.hides, hidden + 1)
        XCTAssertEqual(overlay.renders.count, drawn)
        unreportedFrame(showing: shifted, measured: true)
        XCTAssertEqual(labels.hides.all.map(\.screen), [shifted.screen])
        XCTAssertEqual(overlay.renders.count, drawn + 1)
        XCTAssertEqual(overlay.renders.last?.labels.count, 0)
        XCTAssertEqual(overlay.renders.last?.held, [shifted.screen])
    }

    /// A frame in which the reader answers with `bar` measured as given, but no bar frame: the bar not reported.
    private func unreportedFrame(showing bar: BarLayout, measured: Bool) {
        system.now += clock.frameDuration
        reader.answer(layouts: [bar], barFrame: nil, selected: [0], at: system.now, measured: measured)
        clock.frame(target: system.now + clock.frameDuration)
    }

    /// A frame under a hide counts as motion: it is never still, so nothing is captured, until the hide ends.
    func testAFrameUnderAHideIsNeverStill() throws {
        let labels = makeLabels { $0.shift = .hide(for: self.span, Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))
        let shifted = try layout(.thumbnails(3, dx: 87))
        frame(showing: [shifted], measured: true)
        let until = try until(of: labels)

        while try XCTUnwrap(clock.targetTime) < until {
            XCTAssertNil(labels.stillSince)
            frame(showing: [shifted])
        }
        frame(showing: [shifted])
        XCTAssertNotNil(labels.stillSince)
    }

    /// Which bars magnify is still learned under a hide: the readings then are where the thumbnails are.
    func testMagnificationIsLearnedUnderAHide() throws {
        let labels = makeLabels { $0.shift = .hide(for: self.span, Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))
        frame(showing: [try layout(.thumbnails(3, dx: 87))], measured: true)
        XCTAssertEqual(labels.hides.all.count, 1)

        movePointer(to: DockBar.thumbnails(3, dx: 87).point(at: 1))
        let magnified = try layout(.thumbnails(3, dx: 87, magnified: 1))
        XCTAssertFalse(labels.magnification.magnifies(magnified))
        frame(showing: [magnified], measured: true)
        XCTAssertEqual(labels.hides.all.count, 1)
        XCTAssertTrue(labels.magnification.magnifies(magnified))
    }

    // MARK: Swiping

    /// A swipe the host has taken moves the bar up and down itself: it ends the hides of every screen, the open's,
    /// but a bar's sideways motion stays hidden.
    func testASwipeTakenEndsOnlyTheHidesOfEveryScreen() throws {
        let labels = try openUnderTwoHides()

        swipe.gesture = 1
        swipe.state = .swiping(retraction: 0.2)
        frame(showing: [try layout(.thumbnails(3, dx: 87))])
        XCTAssertEqual(labels.confirmedGesture, swipe.gesture)
        XCTAssertEqual(labels.hides.all.map(\.screen), [FakeSystem.screen.frame])
    }

    /// So does one taken only as the fingers lift.
    func testASwipeTakenAtItsReleaseEndsOnlyTheHidesOfEveryScreen() throws {
        let labels = try openUnderTwoHides()

        swipe.gesture = 1
        swipe.state = .released(time: system.now, retraction: 0, direction: -1, velocity: 0)
        frame(showing: [try layout(.thumbnails(3, dx: 87))])
        XCTAssertEqual(labels.confirmedGesture, swipe.gesture)
        XCTAssertEqual(labels.hides.all.map(\.screen), [FakeSystem.screen.frame])
    }

    /// One the host hasn't taken, swiping or released, ends none.
    func testASwipeNotTakenEndsNoHide() throws {
        let labels = try openUnderTwoHides()
        let shifted = try layout(.thumbnails(3, dx: 87))

        swipe.gesture = 1
        swipe.gestureStart = 0
        swipe.state = .swiping(retraction: 0.2)
        frame(showing: [shifted])
        XCTAssertNotEqual(labels.confirmedGesture, swipe.gesture)
        XCTAssertEqual(labels.hides.all.count, 2)
        XCTAssertEqual(overlay.renders.last?.labels.count, 0)

        swipe.state = .released(time: system.now, retraction: 0, direction: -1, velocity: 0)
        frame(showing: [shifted])
        XCTAssertNotEqual(labels.confirmedGesture, swipe.gesture)
        XCTAssertEqual(labels.hides.all.count, 2)
        XCTAssertEqual(overlay.renders.last?.labels.count, 0)
    }

    /// Mission Control opened under a long hide of every screen, then the thumbnails slid under a hide of their own.
    private func openUnderTwoHides() throws -> MissionControlLabels {
        let labels = makeLabels { motion in
            motion.open = .hide(for: 2, Self.why)
            motion.shift = .hide(for: 2, Self.why)
        }
        labels.missionControlBegan(at: system.now)
        _ = try frames(until: system.now + 0.35, showing: [layout(.thumbnails(3))], measured: true)
        frame(showing: [try layout(.thumbnails(3, dx: 87))], measured: true)
        XCTAssertEqual(Set(labels.hides.all.map(\.screen)), [nil, FakeSystem.screen.frame])
        return labels
    }
}
