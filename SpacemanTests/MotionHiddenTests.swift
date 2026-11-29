//
//  MotionHiddenTests.swift
//  SpacemanTests
//

import AppKit
import XCTest
@testable import Spaceman

/// The tracker on fakes, on the Dock but for motions of the bar its host hides: from what starts each, the labels are
/// drawn nowhere for the motion's span, cut at once and never faded, then drawn again from the latest reading.
final class MotionHiddenTests: MotionOnFakesTestCase {

    private let span: TimeInterval = 0.25
    /// Why a motion is hidden.
    private static let why = "the test hides it"

    /// What a frame did, at the time it reached the screen: drew the labels, or hid them.
    private struct Shown {
        let at: TimeInterval
        let drawn: Bool
    }

    /// Frames until `time`, the reader answering `bars` in each, measured in the first if `measured`: what each did.
    private func frames(until time: TimeInterval, showing bars: [BarLayout], measured: Bool = false) -> [Shown] {
        var shown: [Shown] = []
        var measure = measured
        while system.now < time {
            let renders = overlay.renders.count, hides = overlay.hides
            frame(showing: bars, measured: measure)
            measure = false
            let drawn = overlay.renders.count > renders
            XCTAssertNotEqual(drawn, overlay.hides > hides, "a frame either draws the labels or hides them")
            shown.append(Shown(at: clock.targetTime ?? system.now, drawn: drawn))
        }
        return shown
    }

    /// That `shown` hid the labels in every frame reaching the screen before `until`, and drew them in every one
    /// after, with some of each.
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

    // MARK: Opening

    /// Hidden from tracking's start, though the last session's bar would slide in, then drawn from the reader at
    /// once, with no slide.
    func testAHiddenOpenDrawsNothingFromTrackingsStartForItsSpanThenTheLatestReading() throws {
        let labels = makeLabels { $0.open = .hide(for: self.span, Self.why) }
        let names = try layout(.names(3))
        labels.restingLayouts = [names]

        labels.missionControlBegan(at: system.now)
        XCTAssertTrue(labels.isTracking)
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.count, 0)
        XCTAssertTrue(noted("open (hidden)"))
        let until = labels.trackingStarted + span
        XCTAssertEqual(labels.hiddenUntil, until)

        assertHidden(until: until, in: frames(until: until + 0.1, showing: [names], measured: true))
        assertDrawnAtRest(on: names)
        XCTAssertNil(labels.hiddenUntil)
    }

    /// The poll's tracking hides the open too: its start is all the tracker sees of it without the window server.
    func testAHiddenOpenIsHiddenFromTheStartOfTrackingThePollBegan() throws {
        let labels = makeLabels { $0.open = .hide(for: self.span, Self.why) }
        labels.beginTracking()
        XCTAssertEqual(labels.hiddenUntil, labels.trackingStarted + span)
    }

    // MARK: The thumbnails moving

    /// Cut in the frame whose reading shows the thumbnails slid, for the span from when the reader noticed it, then
    /// drawn where they went.
    func testAHiddenShiftCutsTheLabelsAtTheReadingThatShowsItForItsSpan() throws {
        let labels = makeLabels { $0.shift = .hide(for: self.span, Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))
        let renders = overlay.renders.count, hides = overlay.hides

        let shifted = try layout(.thumbnails(3, dx: 87))
        frame(showing: [shifted], measured: true)
        XCTAssertEqual(overlay.renders.count, renders)
        XCTAssertEqual(overlay.hides, hides + 1)
        XCTAssertNil(labels.shift)
        XCTAssertTrue(noted("shift 87.0 (hidden)"))
        let until = try XCTUnwrap(labels.hiddenUntil)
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
        let first = try XCTUnwrap(labels.hiddenUntil)

        XCTAssertTrue(frames(until: system.now + span / 2, showing: [shifted]).allSatisfy { !$0.drawn })
        frame(showing: [middle], measured: true)
        let until = try XCTUnwrap(labels.hiddenUntil)
        XCTAssertEqual(until, readingChangedAt + span, accuracy: 1e-9)
        XCTAssertGreaterThan(until, first + span / 3)

        assertHidden(until: until, in: frames(until: until + 0.1, showing: [middle]))
        assertDrawnAtRest(on: middle)
    }

    /// A shorter hide starting inside a longer one leaves it to run on to its end.
    func testAShorterHideInsideALongerOneNeverCutsItShort() throws {
        let labels = makeLabels { motion in
            motion.open = .hide(for: 1, Self.why)
            motion.shift = .hide(for: 0.1, Self.why)
        }
        let middle = try layout(.thumbnails(3))
        labels.missionControlBegan(at: system.now)
        let until = labels.trackingStarted + 1
        _ = frames(until: system.now + 0.3, showing: [middle], measured: true)

        try frame(showing: [layout(.thumbnails(3, dx: 87))], measured: true)
        XCTAssertTrue(noted("shift 87.0 (hidden)"))
        XCTAssertEqual(labels.hiddenUntil, until)
    }

    /// Hidden as the pointer enters the names, for the span from then: the labels ride no grow and wait on no
    /// report of the thumbnails, then are drawn on them.
    func testAHiddenGrowCutsTheLabelsAsThePointerEntersTheNames() throws {
        let labels = makeLabels { $0.grow = .hide(for: self.span, Self.why) }
        let names = try layout(.names(3)), thumbnails = try layout(.thumbnails(3))
        open(labels, onto: names)

        let entry = DockBar.names(3).point(at: 1)
        movePointer(to: entry)
        let hides = overlay.hides
        frame(showing: [names])
        let entered = system.now
        XCTAssertEqual(overlay.hides, hides + 1)
        XCTAssertNil(labels.pendingGrow)
        XCTAssertTrue(noted(String(format: "pointer into the bar at x %.0f (hidden)", entry.x)))
        XCTAssertEqual(labels.hiddenUntil, entered + span)

        let shown = frames(until: system.now + 2 * clock.frameDuration, showing: [names])
            + frames(until: entered + span + 0.1, showing: [thumbnails], measured: true)
        assertHidden(until: entered + span, in: shown)
        XCTAssertNil(labels.grow)
        assertDrawnAtRest(on: thumbnails)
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
        XCTAssertEqual(labels.hiddenUntil, began + span)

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
        let until = try XCTUnwrap(labels.hiddenUntil)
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

        let hides = overlay.hides
        frame(showing: [names])
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.hides, hides + 1)
        XCTAssertTrue(noted("reverse (hidden)"))
        let until = try XCTUnwrap(labels.hiddenUntil)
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
        XCTAssertEqual(labels.hiddenUntil, asked + span)

        assertHidden(until: asked + span, in: frames(until: asked + span + 0.1, showing: [names]))
        assertDrawnAtRest(on: names)
    }

    /// A close reported inside the span is replayed as any close is, from the bar at rest, where the reader had it
    /// while the labels were hidden though they were never drawn there: it takes them from the hide.
    func testACloseInsideTheSpanIsReplayedAsClosesAre() throws {
        let labels = makeLabels { $0.open = .hide(for: 1, Self.why) }
        let names = try layout(.names(3))
        labels.missionControlBegan(at: system.now)
        XCTAssertTrue(frames(until: system.now + 0.4, showing: [names], measured: true).allSatisfy { !$0.drawn })
        XCTAssertEqual(labels.retraction, 0)

        try frame(showing: [layout(.names(3), retraction: 1)])
        XCTAssertNil(labels.hiddenUntil)
        XCTAssertTrue(noted("close"))
        XCTAssertEqual(labels.slide?.from, 0)
        XCTAssertEqual(labels.slide?.to, 1)
        XCTAssertEqual(overlay.renders.count, 1)
        XCTAssertEqual(overlay.renders.last?.slide?.to, 1)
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
        XCTAssertFalse(labels.isTracking)
        XCTAssertEqual(overlay.renders.count, renders)
    }

    /// A swipe moves the bar itself: it takes the labels from a hide, which ends.
    func testASwipeTakesTheLabelsFromAHide() throws {
        let labels = makeLabels { $0.shift = .hide(for: self.span, Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))
        let shifted = try layout(.thumbnails(3, dx: 87))
        frame(showing: [shifted], measured: true)
        XCTAssertNotNil(labels.hiddenUntil)

        swipe.gestureStart = 0
        swipe.state = .swiping(retraction: 0)
        let renders = overlay.renders.count
        frame(showing: [shifted])
        XCTAssertNil(labels.hiddenUntil)
        XCTAssertEqual(overlay.renders.count, renders + 1)
    }
}
