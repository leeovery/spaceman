//
//  MissionControlTraceTests.swift
//  SpacemanTests
//
//  Golden traces of the Mission Control labels on macOS 26: scripted sessions driven through the tracker on fakes, a
//  frame at a time, with everything it draws and asks of the world written down and compared with the golden kept
//  for each script in `Traces/Dock`, as `GoldenTraces.dock` keeps them and records them afresh.
//
//  The scripts' inputs follow macOS 26's measurements where they exist (see `DockMeasures`, `DockMotion`,
//  `BarGeometryTests` and `MissionControlLabelsTests`); where one is invented, its comment says so. Text is measured
//  by `FakeText`'s fixed metrics, never the system's fonts.
//

import AppKit
import XCTest
@testable import Spaceman

/// Mission Control's labels on macOS 26, traced frame by frame through scripted sessions: what they draw, and what
/// they ask of the overlay, the Dock reader and the world, must not change unless meant to.
final class MissionControlTraceTests: XCTestCase {

    private var throwaway: ThrowawayDefaults!
    private var defaults: UserDefaults!
    /// The geometry each harness is given, if any, in place of its host's.
    private var geometry: BarGeometry?
    /// The motion each harness is given, if any, in place of its host's.
    private var motion: BarMotion?
    /// While the motion given is meant to move the traces, whether each trace checked parts from its golden, in
    /// place of the check.
    private var parted: [Bool]?

    private let began = WindowServerEvents.missionControlBegan
    private let ended = WindowServerEvents.missionControlEnded
    private let primary = FakeSystem.screen
    private let builtIn = FakeSystem.builtIn
    private let offTheBar = CGPoint(x: 1280, y: 720)

    override func setUp() {
        super.setUp()
        useFreshDefaults()
    }

    /// Defaults of a suite of their own, with each key the tracker reads set.
    private func useFreshDefaults() {
        throwaway = ThrowawayDefaults(prefix: "MissionControlTraceTests")
        defaults = throwaway.defaults
        // Each key the tracker reads, set here, so no value in the app's or the global domain reaches it.
        defaults.set(true, forKey: MissionControlLabelStyle.namesShownKey)
        defaults.set(50, forKey: "missionControlPollMs")
        defaults.set(false, forKey: "missionControlMotionDockButtons")
        defaults.set(53.0, forKey: "missionControlCaptionOffset")
    }

    override func tearDown() {
        throwaway.discard()
        super.tearDown()
    }

    private func harness(
        desktops: Int, style: MissionControlLabelStyle = .spaceColors, screens: [ScreenInfo] = [FakeSystem.screen],
        otherDesktops: Int = 4, frameRate: Double = 60, windowServerTells: Bool = true
    ) -> DockTraceHarness {
        DockTraceHarness(defaults: defaults, desktops: desktops, style: style, screens: screens,
                         otherDesktops: otherDesktops, frameRate: frameRate, windowServerTells: windowServerTells,
                         geometry: geometry, motion: motion)
    }

    // MARK: Script

    /// Where the pointer reaches the name at `place` in a names row of `count` on `screen`.
    private func name(_ place: Int, of count: Int, on screen: ScreenInfo = FakeSystem.screen) -> CGPoint {
        DockBar.names(count, on: screen).point(at: place)
    }

    /// A point on the name at `place` of `count` on `screen`, at its caption's height, over the thumbnail it grows
    /// into: the middle of the stretch the two share across.
    private func nameOverItsThumbnail(_ place: Int, of count: Int, on screen: ScreenInfo) -> CGPoint {
        let name = DockBar.names(count, on: screen).frames[place]
        let thumbnail = DockBar.thumbnails(count, on: screen).frames[place]
        let left = max(name.minX, thumbnail.minX), right = min(name.maxX, thumbnail.maxX)
        XCTAssertLessThan(left, right, "Name \(place + 1) of \(count) is over no part of its thumbnail")
        return CGPoint(x: (left + right) / 2, y: self.name(place, of: count, on: screen).y)
    }

    /// The middle of the thumbnail at `place` of `count` on `screen`, `dx` off the middle.
    private func thumbnail(
        _ place: Int, of count: Int, dx: CGFloat = 0, on screen: ScreenInfo = FakeSystem.screen
    ) -> CGPoint {
        DockBar.thumbnails(count, on: screen, dx: dx).point(at: place)
    }

    /// Mission Control opened from the keyboard `ms` in, onto `bars`: the window server says so twice, and the Dock,
    /// busy until the bar has landed, answers with it 280ms on, about when the open's slide ends (`DockMotion.open`
    /// ends 273ms on; when the Dock answers, invented).
    private func open(_ trace: DockTraceHarness, onto bars: [DockBar], at ms: Double) {
        startOpening(trace, at: ms)
        trace.dockShows(bars, at: ms + 280)
    }

    /// The start of `open`, for a script with more to do before the Dock answers 280ms on.
    private func startOpening(_ trace: DockTraceHarness, at ms: Double) {
        trace.dockBusy(until: ms + 280, at: ms)
        trace.windowServer(began, at: ms)
        trace.windowServer(began, at: ms + 5)
    }

    private func open(_ trace: DockTraceHarness, desktops count: Int, at ms: Double) {
        open(trace, onto: [.names(count)], at: ms)
    }

    /// The Dock growing the names row into `bar` under the pointer, which reached it `ms` in, reporting the
    /// thumbnails 150ms on: the grow starts 86-98ms after the pointer enters and the Dock reports it once well under
    /// way (`DockMotion.expand`); 150 invented within that.
    private func grow(_ trace: DockTraceHarness, into bar: DockBar, at ms: Double) {
        trace.dockShows([bar], at: ms + 150)
    }

    /// Mission Control opened, and its names row grown into thumbnails under the pointer at the middle name; the
    /// pointer then on that thumbnail.
    private func openOnThumbnails(_ trace: DockTraceHarness, desktops count: Int, at ms: Double) {
        open(trace, desktops: count, at: ms)
        trace.movePointer(to: name(count / 2, of: count), at: ms + 500)
        grow(trace, into: .thumbnails(count), at: ms + 500)
        trace.movePointer(to: thumbnail(count / 2, of: count), at: ms + 800)
    }

    /// Escape `ms` in: the Dock reports the bar fully up at once (as `restingPlacement` has it), and Mission Control
    /// gone from it as the close's slide ends, 300ms on, the window server saying it has ended 30ms after (both
    /// invented).
    private func escape(_ trace: DockTraceHarness, at ms: Double) {
        trace.dockSlides(to: 1, at: ms)
        trace.dockShowsNoMissionControl(at: ms + 300)
        trace.windowServer(ended, at: ms + 330)
    }

    // MARK: Checking

    /// Checks the trace of the test calling it against its golden, kept in its file, showing where they first part.
    private func assertTrace(
        _ harness: DockTraceHarness, test: String = #function, file: StaticString = #filePath, line: UInt = #line
    ) {
        if parted != nil {
            guard let golden = GoldenTraces.dock.golden(of: test) else {
                XCTFail("No golden trace for \(test) to part from", file: file, line: line)
                return
            }
            parted?.append(golden != harness.log.lines)
            return
        }
        GoldenTraces.dock.check(harness.log, test: test, file: file, line: line)
    }

    func testAnExcerptShowsWhereATraceFirstPartsAndInTheMomentAtWhatTime() {
        let expected = ["0.0000 labels on", "0.0167 frame: request", "  render r0.0000:", "    101 at 1,2"]
        XCTAssertNil(GoldenTraces.firstDifference(expected: expected, actual: expected))
        XCTAssertEqual(
            GoldenTraces.firstDifference(expected: expected, actual: ["0.0000 labels on", "0.0167 frame: request"]),
            "Trace differs from line 3, at 0.0167s (4 lines expected, 2 traced)\n"
                + "expected:\n  1: 0.0000 labels on\n  2: 0.0167 frame: request\n> 3:   render r0.0000:\n"
                + "  4:     101 at 1,2\n"
                + "traced:\n  1: 0.0000 labels on\n  2: 0.0167 frame: request\n> 3: (none)\n  4: (none)")
    }

    func testAGoldenTraceIsKeptInAFileNamedForItsTestInTheDocksOwnFolder() {
        XCTAssertEqual(GoldenTraces.dock.url(of: "testKeyboardOpenThenEscapeClose()").lastPathComponent,
                       "testKeyboardOpenThenEscapeClose.trace")
        XCTAssertEqual(GoldenTraces.dock.folder.lastPathComponent, "Dock")
        XCTAssertEqual(GoldenTraces.dock.folder.deletingLastPathComponent(), GoldenTraces.root)
        XCTAssertEqual(GoldenTraces.root.deletingLastPathComponent().lastPathComponent, "SpacemanTests")
    }

    /// No golden is left behind by a test renamed or removed.
    func testEveryGoldenTraceHasItsTest() {
        let tests = Self.defaultTestSuite.tests.compactMap { test in
            test.name.split(separator: " ").last.map { String($0.dropLast()) + "()" }
        }
        XCTAssertFalse(tests.isEmpty)
        XCTAssertEqual(GoldenTraces.dock.orphans(among: tests), [])
    }

    // MARK: The environment's geometry

    /// The questions `scenario`, a test of a golden trace, asks of a spy wrapping the Dock's geometry, given to its
    /// harness in place of the Dock's own, in defaults of its own; its trace checked against its golden as ever.
    private func asked(by scenario: () throws -> Void) rethrows -> Set<String> {
        throwaway.discard()
        useFreshDefaults()
        let spy = SpyGeometry()
        geometry = spy
        defer { geometry = nil }
        try scenario()
        return Set(spy.asked)
    }

    /// Each question of where the Dock puts the bars' parts is asked through the environment's geometry: a spy given
    /// in its place, wrapping the Dock's, noting each question and changing no answer, hears a grow's, a hover's, a
    /// click on a close button's, a drag's and a strip's questions, and their traces are as they were.
    func testEveryQuestionOfTheBarsGeometryIsAskedOfTheEnvironments() throws {
        XCTAssertTrue(asked(by: testGrowsOntoAMagnifyingBar).isSuperset(of: ["showsThumbnails(_:)", "centred(_:)"]))
        XCTAssertTrue(try asked(by: testHoverOnAMagnifyingBar).isSuperset(of: [
            "hover(on:pointer:)", "hoverPasses(on:)", "hoverCaptionDelay",
        ]))
        XCTAssertFalse(asked(by: testKeyboardOpenThenEscapeClose).contains("hoverCaptionDelay"),
                       "the caption's delay asked of a bar that doesn't magnify")
        XCTAssertTrue(asked(by: testDesktopsAddedAndRemoved).isSuperset(of: [
            "closeButton(on:clickedAt:)", "predictedCentres(count:shown:screenMinX:screenWidth:width:spacing:)",
        ]))
        XCTAssertTrue(asked(by: testADragReordersTheDesktops).isSuperset(of: [
            "grabOffset(pointerX:thumbnailMidX:)", "dragGap(from:centres:middleX:)",
        ]))
        XCTAssertTrue(try asked(by: testTheNativeLook).isSuperset(of: [
            "captionCentres(below:on:labelHeight:)", "plateCeiling(underThumbnailWidth:barHeight:screen:current:)",
            "retraction(bar:screen:)", "travel(ofBar:)",
        ]))
    }

    // MARK: The environment's motion

    /// Whether `scenario`, a test of a golden trace, traces anything but its golden with the Dock's motion as `change`
    /// leaves it, given to its harness in place of the Dock's own, in defaults of its own. It is never recorded.
    private func traceParts(by scenario: () throws -> Void, with change: (inout BarMotion) -> Void) rethrows -> Bool {
        throwaway.discard()
        useFreshDefaults()
        var changed = BarSource.dock().motion
        change(&changed)
        motion = changed
        parted = []
        defer {
            motion = nil
            parted = nil
        }
        try scenario()
        XCTAssertFalse(parted?.isEmpty ?? true, "The scenario checked no trace")
        return parted?.contains(true) ?? false
    }

    /// `timing` 25ms later.
    private static func later(_ timing: MotionTiming) -> MotionTiming {
        MotionTiming(delay: timing.delay + 0.025, duration: timing.duration, curve: timing.curve)
    }

    /// A change of a motion's grow, as `change` leaves the grow it replays.
    private static func changingGrow(_ change: @escaping (inout GrowMotion) -> Void) -> (inout BarMotion) -> Void {
        { motion in
            motion.grow = motion.grow?.map { grow in
                var changed = grow
                change(&changed)
                return changed
            }
        }
    }

    /// A site in the tracker that replays a motion, a scenario of a golden trace that reaches it, and a change of the
    /// Dock's motion there.
    private typealias MotionSite = (site: String, scenario: () throws -> Void, change: (inout BarMotion) -> Void)

    /// Each motion the labels replay is the environment's: given the Dock's as it is, each scenario traces its golden;
    /// given it with the motion one site replays changed, as 25ms later, the scenario reaching that site traces
    /// otherwise. A scenario may reach the changed motion elsewhere first, so for each site the guarantee is the scans,
    /// which keep every host's motion out of the tracker, and review.
    func testEveryReplayedMotionIsTheEnvironments() throws {
        let later = Self.later
        let sites: [MotionSite] = [
            ("open", testKeyboardOpenThenEscapeClose, { $0.open = $0.open?.map(later) }),
            ("close, reported fully up", testKeyboardOpenThenEscapeClose, { $0.close = $0.close?.map(later) }),
            ("close, reported gone", testOpensAndClosesByTheWindowServersEvents, { $0.close = $0.close?.map(later) }),
            ("closeExpanded", testAClickDuringARunningGrow, { $0.closeExpanded = $0.closeExpanded?.map(later) }),
            ("clickClose", testAClickOffTheThumbnailsClosesMissionControl, {
                $0.clickClose = $0.clickClose?.map(later)
            }),
            ("choose", testAClickChoosesTheCurrentDesktop, { $0.choose = $0.choose?.map(later) }),
            ("reverse, asked back", testOpensAndClosesByTheWindowServersEvents, {
                $0.reverse = $0.reverse?.map(later)
            }),
            ("reverse, reported coming back", testAKeyboardCloseTheDockTurnsBackByItsOwnReports, {
                $0.reverse = $0.reverse?.map(later)
            }),
            ("shift", testThumbnailsSlideBackToTheMiddle, { $0.shift = $0.shift?.map(later) }),
            ("grow, thumbnails", testGrowsOntoABarThatDoesNotMagnify, Self.changingGrow {
                $0.thumbnails = .both(later($0.thumbnails.x))
            }),
            ("grow, captions", testGrowsOntoAMagnifyingBar, Self.changingGrow {
                $0.captions = .both(later($0.captions.x))
            }),
            ("grow, captions gone", testGrowsOntoAMagnifyingBar, Self.changingGrow { $0.captionsGone += 0.025 }),
            ("grow, pill gone", testTheNativeLook, Self.changingGrow { $0.pillGone = 0.8 }),
            ("grow, ride spread", testTheNativeLook, Self.changingGrow { $0.rideSpread = 0.05 }),
            ("add, from the click", testDesktopsAddedAndRemoved, { $0.add = $0.add?.map(later) }),
            ("remove, from the click", testDesktopsAddedAndRemoved, { $0.remove = $0.remove?.map(later) }),
            ("add, reported", testADesktopAddedWithNeitherAClickNorAnEvent, { $0.add = $0.add?.map(later) }),
            ("remove, reported", testTheFirstDesktopRemovedUnseenIsMeasuredAtOnce, {
                $0.remove = $0.remove?.map(later)
            }),
            ("zoom", testAClickZoomsIntoAnotherDesktop, { $0.zoom = $0.zoom?.map(later) }),
            ("makeRoom, by the pointer", testADragReordersTheDesktops, { $0.makeRoom = $0.makeRoom?.map(later) }),
            ("makeRoom, by the captions", testANativeLookDragWatchedThroughItsCaptionsAndDroppedWhereItWasPickedUp, {
                $0.makeRoom = $0.makeRoom?.map(later)
            }),
            ("dropSettle", testADragReordersTheDesktops, { $0.dropSettle = $0.dropSettle?.map { $0 + 0.025 } }),
        ]
        for site in sites {
            XCTAssertFalse(try traceParts(by: site.scenario) { _ in }, "\(site.site), unchanged")
            XCTAssertTrue(try traceParts(by: site.scenario, with: site.change), site.site)
        }
    }

    // MARK: Opening and closing

    /// The first open has no bar from before to slide in: the labels wait for the Dock's answer once the bar has
    /// landed. Escape has the Dock report the bar fully up at once, and the close is replayed from then. The next open
    /// slides the last session's bar in on the Dock's timing from the window server's event.
    func testKeyboardOpenThenEscapeClose() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        escape(trace, at: 600)
        open(trace, desktops: 15, at: 1500)
        trace.wait(until: 2000)
        assertTrace(trace)
    }

    /// Ctrl+Up drops Mission Control from the Dock's Accessibility as the bar starts up: the close is replayed from
    /// then. The window server says Mission Control has ended while the labels are still on their way out, and is
    /// asked to open again: a fresh open. Escape, then asked back before the window server says it has ended: the bar
    /// turns around where it is, the Dock reporting it back in as it turns, then busy for most of the way back
    /// (invented), answering before the labels are in. The window server's start with no bar coming is App Exposé.
    func testOpensAndClosesByTheWindowServersEvents() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.dockShowsNoMissionControl(at: 600)
        trace.windowServer(ended, at: 880)
        open(trace, desktops: 15, at: 890)
        trace.dockSlides(to: 1, at: 1500)
        trace.windowServer(began, at: 1600)
        trace.dockSlides(to: 0, at: 1600)
        trace.dockBusy(until: 1800, at: 1600)
        trace.dockShowsNoMissionControl(at: 2200)
        trace.windowServer(ended, at: 2500)
        trace.windowServer(began, at: 3000)
        trace.wait(until: 3200)
        assertTrace(trace)
    }

    /// Escape, then asked back, the Dock busy from the turn until the bar is back in, and only then reporting it back
    /// (invented). Known macOS 26 behaviour, pinned as it is, doubtful: once the turned-back slide ends at 1.85 the
    /// labels go back to the Dock's last report, the bar out, replaying a close `readingChangedAt` dates from the
    /// readings answered at 1.5677 and 1.5843, not the escape's, and jumping out with it; the session ends at 1.8667
    /// though the reading of the bar back in lands then. The poll starts a session afresh at 2.003.
    func testATurnBackTheDockIsBusyThroughEndsTheSession() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.dockSlides(to: 1, at: 1500)
        trace.dockBusy(until: 1855, at: 1600)
        trace.windowServer(began, at: 1600)
        trace.dockSlides(to: 0, at: 1855)
        trace.wait(until: 2200)
        assertTrace(trace)
    }

    // MARK: Swipes

    /// Where the fingers have the bar `ms` into a swipe that drags it in evenly over a quarter of a second.
    private func swipingIn(at ms: Double) -> CGFloat {
        1 - 0.69 * CGFloat(ms / 248)
    }

    /// The fingers move the bar, and the Dock, busy for the first 206ms, then reports it, measured mid-slide, a few
    /// milliseconds behind them. Once they lift, the labels hold where they were let go until the Dock's reports
    /// pass them, then follow the Dock as it lands the bar, measuring it again at rest.
    func testASwipeOpensAndHandsOffToTheDock() {
        let trace = harness(desktops: 15)
        trace.dockBusy(until: 206, at: 0)
        trace.fingersDown(at: 0)
        for ms in stride(from: 8.0, through: 248, by: 16) {
            trace.swipe(to: swipingIn(at: ms), at: ms)
            if ms == 8 { trace.windowServer(began, at: 14) }
            if ms == 200 { trace.dockShows([.names(15)], retraction: swipingIn(at: 190), at: 206) }
            if ms > 200 { trace.dockSlides(to: swipingIn(at: ms - 12), at: ms + 4) }
        }
        trace.lift(at: swipingIn(at: 248), direction: -1, velocity: -2.8, at: 256)
        for (ms, retraction) in [(264.0, 0.33), (280, 0.22), (296, 0.13), (312, 0.06), (328, 0.02), (344, 0)] {
            trace.dockSlides(to: CGFloat(retraction), at: ms)
        }
        trace.wait(until: 500)
        assertTrace(trace)
    }

    /// A swipe dragging the bar in turns back and lifts moving it off: the Dock finishes the close, and the labels
    /// follow it out.
    func testASwipeTurnedBackClosesAgain() {
        let trace = harness(desktops: 15)
        trace.dockBusy(until: 140, at: 0)
        trace.fingersDown(at: 0)
        for ms in stride(from: 8.0, through: 168, by: 16) {
            trace.swipe(to: swipingIn(at: ms), at: ms)
            if ms == 136 { trace.dockShows([.names(15)], retraction: swipingIn(at: 128), at: 140) }
            if ms > 136 { trace.dockSlides(to: swipingIn(at: ms - 12), at: ms + 4) }
        }
        // The first swipe 2ms late: the frame at 0.1833 waits for its 1ms read, landing it ahead of the swipe.
        for (ms, retraction) in [(186.0, 0.55), (200, 0.62), (216, 0.70), (232, 0.77)] {
            trace.swipe(to: CGFloat(retraction), at: ms)
            trace.dockSlides(to: CGFloat(retraction) - 0.04, at: ms + 4)
        }
        trace.lift(at: 0.77, direction: 1, velocity: 4.5, at: 240)
        for (ms, retraction) in [(248.0, 0.76), (264, 0.85), (280, 0.93), (296, 0.98), (312, 1)] {
            trace.dockSlides(to: CGFloat(retraction), at: ms)
        }
        trace.dockShowsNoMissionControl(at: 340)
        trace.wait(until: 420)
        assertTrace(trace)
    }

    // MARK: Growing into thumbnails

    /// Three grows from the names row onto 16 desktops, the pointer reaching the ninth name. The run's first, where
    /// the thumbnails go and whether they magnify unknown: the Dock reports them too late to replay the grow, and the
    /// labels go to them as reported, the bar learnt to magnify there. The next, onto thumbnails known, and known to
    /// magnify, the Dock reporting them late: the ride is replayed onto where they went before. The last, the Dock
    /// reporting them 15ms after the pointer entered, sooner than it has been seen to (invented, to reach the start
    /// with the report): replayed onto them, two frames before macOS's captions start riding down.
    func testGrowsOntoAMagnifyingBar() {
        let trace = harness(desktops: 16)
        open(trace, desktops: 16, at: 0)
        trace.movePointer(to: name(8, of: 16), at: 500)
        grow(trace, into: .thumbnails(16, magnified: 8), at: 500)
        trace.movePointer(to: thumbnail(8, of: 16), at: 700)
        trace.movePointer(to: offTheBar, at: 1000)
        trace.dockShows([.thumbnails(16)], at: 1050)
        escape(trace, at: 1300)

        open(trace, desktops: 16, at: 2000)
        trace.movePointer(to: name(8, of: 16), at: 2500)
        grow(trace, into: .thumbnails(16, magnified: 8), at: 2500)
        trace.wait(until: 2850)
        escape(trace, at: 2900)
        trace.movePointer(to: offTheBar, at: 3300)

        open(trace, desktops: 16, at: 3600)
        trace.movePointer(to: name(8, of: 16), at: 4100)
        trace.dockShows([.thumbnails(16, magnified: 8)], at: 4115)
        trace.wait(until: 4450)
        escape(trace, at: 4500)
        assertTrace(trace)
    }

    /// Three grows from the names row onto 15 desktops, which don't magnify. The run's first, where the thumbnails go
    /// unknown: the Dock reports them too late to replay the grow, and the pointer resting on one teaches that the
    /// bar doesn't magnify. The next, the pointer reaching the middle name: the grow is replayed onto where the
    /// thumbnails went before, the hovered one under the pointer. The last, the pointer reaching the row past the
    /// names: onto the thumbnails in the middle.
    func testGrowsOntoABarThatDoesNotMagnify() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.movePointer(to: name(7, of: 15), at: 500)
        grow(trace, into: .thumbnails(15), at: 500)
        trace.movePointer(to: thumbnail(7, of: 15), at: 700)
        trace.wait(until: 1100)
        trace.movePointer(to: offTheBar, at: 1100)
        escape(trace, at: 1300)

        open(trace, desktops: 15, at: 2000)
        trace.movePointer(to: name(7, of: 15), at: 2500)
        grow(trace, into: .thumbnails(15), at: 2500)
        trace.wait(until: 2850)
        escape(trace, at: 2900)
        trace.movePointer(to: offTheBar, at: 3300)

        open(trace, desktops: 15, at: 3600)
        trace.movePointer(to: CGPoint(x: 300, y: 20), at: 4100)
        grow(trace, into: .thumbnails(15), at: 4100)
        trace.wait(until: 4450)
        escape(trace, at: 4500)
        assertTrace(trace)
    }

    // MARK: Hovering

    /// The Dock's 16 thumbnails on `screen`, the one under the pointer magnified, as `trace`'s Dock magnifies it.
    private func magnified(_ trace: DockTraceHarness, on screen: ScreenInfo = FakeSystem.screen) -> DockBar {
        trace.magnifying(.thumbnails(16, on: screen))
    }

    /// The pointer sweeping across a bar known to magnify, the Dock magnifying the thumbnail under it a frame later:
    /// the hovered label, with those beside each gap it is about to cross and the one it has just left. At the last
    /// thumbnail the Dock slides the thumbnails along; once the pointer leaves the bar, it lets the magnification go
    /// and slides them back to the middle.
    func testHoverOnAMagnifyingBar() throws {
        let trace = harness(desktops: 16)
        try trace.readKept(magnifying: [(.thumbnails(16), .magnifies)], at: 0)
        open(trace, desktops: 16, at: 0)
        trace.movePointer(to: CGPoint(x: thumbnail(6, of: 16).x, y: 20), at: 500)
        grow(trace, into: .thumbnails(16, magnified: 6), at: 500)
        trace.movePointer(to: thumbnail(6, of: 16), at: 800)
        sweep(trace, from: thumbnail(6, of: 16).x, by: 30, frames: 16, at: 1008)
        trace.movePointer(to: thumbnail(15, of: 16), at: 1500)
        trace.dockShows([.thumbnails(16, magnified: 15)], at: 1520)
        trace.dockShows([.thumbnails(16, dx: -20, magnified: 15)], at: 1600)
        trace.movePointer(to: offTheBar, at: 2000)
        trace.dockShows([.thumbnails(16, dx: -20)], at: 2050)
        trace.dockShows([.thumbnails(16)], at: 2100)
        trace.wait(until: 2400)
        escape(trace, at: 2400)
        assertTrace(trace)
    }

    /// The pointer moving `by` points a frame across 16 thumbnails on `screen` for `frames` frames from `x`, `ms` in,
    /// the Dock magnifying the one under it each frame, a millisecond before the pointer moves on; then once more
    /// where it ends, after the Dock's bars on the screens before it, `others`.
    private func sweep(
        _ trace: DockTraceHarness, from x: CGFloat, by step: CGFloat, frames: Int, at ms: Double,
        on screen: ScreenInfo = FakeSystem.screen, before others: [DockBar] = []
    ) {
        var x = x
        let y = thumbnail(0, of: 16, on: screen).y
        for frame in 0..<frames {
            let at = ms + Double(frame) * trace.frameDuration * 1000
            trace.dockShows(others + [magnified(trace, on: screen)], at: at)
            x += step
            trace.movePointer(to: CGPoint(x: x, y: y), at: at + 1)
        }
        trace.dockShows(others + [magnified(trace, on: screen)],
                        at: ms + Double(frames) * trace.frameDuration * 1000 + 20)
    }

    /// Eight thumbnails, which leave room either side, grown off the middle under the pointer near the bar's left
    /// end, slide back to the middle once the pointer leaves them: the Dock reports them there as they start, and the
    /// labels slide on its timing. Filmed slides went 87 and 303 points (`DockMotion.shift`).
    func testThumbnailsSlideBackToTheMiddle() {
        let trace = harness(desktops: 8)
        open(trace, desktops: 8, at: 0)
        trace.movePointer(to: name(0, of: 8), at: 500)
        grow(trace, into: .thumbnails(8, dx: -300), at: 500)
        trace.movePointer(to: thumbnail(1, of: 8, dx: -300), at: 800)
        trace.movePointer(to: offTheBar, at: 1000)
        trace.dockShows([.thumbnails(8)], at: 1100)
        trace.wait(until: 1500)
        escape(trace, at: 1500)
        assertTrace(trace)
    }

    // MARK: Clicks

    /// A click off the bars with thumbnails showing closes Mission Control: the bar slides up from the click, the
    /// Dock answering nothing for 100ms or so (as `DockMotion.clickClose` was filmed), then still reporting the bar at
    /// rest, which never turns the close back.
    func testAClickOffTheThumbnailsClosesMissionControl() {
        let trace = harness(desktops: 15)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.movePointer(to: offTheBar, at: 1000)
        trace.click(at: 1100)
        trace.dockBusy(until: 1210, at: 1100)
        trace.dockSlides(to: 0.6, at: 1300)
        trace.dockShowsNoMissionControl(at: 1380)
        trace.windowServer(ended, at: 1420)
        trace.wait(until: 1500)
        assertTrace(trace)
    }

    /// A click on the current desktop's thumbnail closes Mission Control into it, the bar sliding up from the click.
    func testAClickChoosesTheCurrentDesktop() {
        let trace = harness(desktops: 15)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.movePointer(to: thumbnail(2, of: 15), at: 1000)
        trace.clickThumbnail(2, at: 1100)
        trace.dockBusy(until: 1400, at: 1100)
        trace.dockShowsNoMissionControl(at: 1400)
        trace.windowServer(ended, at: 1450)
        trace.wait(until: 1500)
        assertTrace(trace)
    }

    /// A click on another desktop's thumbnail zooms it out over the bar, which stays put, covering the labels as it
    /// goes; once it fills the screen Mission Control has gone, and that desktop is the current one.
    func testAClickZoomsIntoAnotherDesktop() {
        let trace = harness(desktops: 15)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.movePointer(to: thumbnail(5, of: 15), at: 1000)
        trace.clickThumbnail(5, at: 1100)
        trace.dockSelects("106", at: 1100)
        trace.dockBusy(until: 1450, at: 1100)
        trace.switchSpace(to: "106", at: 1400)
        trace.windowServer(ended, at: 1450)
        trace.dockShowsNoMissionControl(at: 1450)
        trace.wait(until: 1500)
        assertTrace(trace)
    }

    // MARK: Desktops added, removed and reordered

    /// A desktop added by the add button, the window server's event confirming the click: the labels move to where
    /// the Dock will put the thumbnails, on its timing, until it reports them. One removed by its thumbnail's close
    /// button, the same way. One added with no click seen: timed from the window server's event once the Dock
    /// reports the thumbnails, no periodic measure landing between macOS listing it and the Dock showing it.
    func testDesktopsAddedAndRemoved() {
        let trace = harness(desktops: 14)
        openOnThumbnails(trace, desktops: 14, at: 0)
        let add = DockBar.thumbnails(14).addButton
        trace.movePointer(to: CGPoint(x: add.midX, y: add.midY), at: 1000)
        trace.clickAddButton(at: 1100)
        trace.windowServer(began, at: 1120)
        trace.addSpace("115", at: 1120)
        trace.dockShows([.thumbnails(15)], at: 1400)
        trace.movePointer(to: trace.closeButton(of: 3), at: 2300)
        trace.clickCloseButton(of: 3, at: 2400)
        trace.windowServer(began, at: 2415)
        trace.removeSpace(at: 3, at: 2415)
        trace.dockShows([.thumbnails(14)], at: 2550)
        trace.windowServer(began, at: 3100)
        trace.addSpace("116", at: 3100)
        trace.dockShows([.thumbnails(15)], at: 3400)
        trace.wait(until: 4200)
        escape(trace, at: 4200)
        assertTrace(trace)
    }

    /// A desktop added with no click seen, macOS listing it 300ms before the Dock shows its thumbnail (invented), and
    /// the periodic measure landing between: the Dock's 14 thumbnails match none of the 15 spaces, so every label goes
    /// until the Dock shows the 15th.
    ///
    /// Known macOS 26 behaviour, pinned as it is: with no click on the add button seen, every label goes when a
    /// periodic measure lands between macOS listing a space and the Dock showing it, `captions(_:screen:)`
    /// matching none on a count that differs. A click seen holds the labels on its predicted move instead, as in
    /// `testDesktopsAddedAndRemoved`.
    func testEveryLabelGoesWhenAMeasureLandsBeforeTheDockShowsANewDesktop() {
        let trace = harness(desktops: 14)
        openOnThumbnails(trace, desktops: 14, at: 0)
        trace.windowServer(began, at: 1100)
        trace.addSpace("115", at: 1100)
        trace.dockShows([.thumbnails(15)], at: 1400)
        trace.wait(until: 2300)
        escape(trace, at: 2300)
        assertTrace(trace)
    }

    /// The first desktop removed with neither a click nor the window server's event, as from another app, on a bar
    /// known not to magnify: the reader looks for the first thumbnail it measured by its element, which has gone and
    /// answers nothing, so it measures the bar again in the next read, and the labels move from where the thumbnails
    /// were then. That the Dock gives each space's thumbnail an element of its own, gone with the space, is invented.
    func testTheFirstDesktopRemovedUnseenIsMeasuredAtOnce() throws {
        let trace = harness(desktops: 15)
        try trace.readKept(magnifying: [(.thumbnails(15), .doesNotMagnify), (.thumbnails(14), .doesNotMagnify)], at: 0)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.removeSpace(at: 0, at: 1180)
        trace.dockShows([.thumbnails(14)], at: 1200)
        trace.wait(until: 2000)
        escape(trace, at: 2000)
        assertTrace(trace)
    }

    /// A thumbnail picked up, the window server announcing the drag as it announces Mission Control starting, and
    /// dragged three places right: the others move aside as the Dock's reckoning of it crosses them, and once it is
    /// let go and has settled, the Dock, measured again at once, reports the desktops reordered and the names keep
    /// the spaces' new places. The fake Dock doesn't move the thumbnails aside: it reports them where they rest until
    /// the reorder.
    func testADragReordersTheDesktops() {
        let trace = harness(desktops: 15)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.movePointer(to: thumbnail(1, of: 15), at: 1000)
        trace.press(at: 1100)
        trace.windowServer(began, at: 1180)
        drag(trace, from: thumbnail(1, of: 15).x, by: 24, frames: 23, at: 1200)
        trace.release(at: 1590)
        trace.moveSpace(from: 1, to: 4, at: 1600)
        trace.windowServer(ended, at: 1850)
        trace.wait(until: 2000)
        escape(trace, at: 2000)
        assertTrace(trace)
    }

    /// The pointer dragging `by` points a frame along the thumbnails for `frames` frames from `x`, `ms` in.
    private func drag(_ trace: DockTraceHarness, from x: CGFloat, by step: CGFloat, frames: Int, at ms: Double) {
        var x = x
        for frame in 0..<frames {
            x += step
            trace.movePointer(to: CGPoint(x: x, y: thumbnail(0, of: 15).y), at: ms + Double(frame) * 1000 / 60)
        }
    }

    // MARK: The native look

    /// Each name's look on `screen`'s names row, told apart by width, its top where the row's captions sit.
    private func lookedUp(_ names: [String], on screen: ScreenInfo = FakeSystem.screen) throws
        -> [String: NativeCaptionLook] {
        var looks: [String: NativeCaptionLook] = [:]
        for (index, name) in names.enumerated() {
            let width = 60 + 4 * CGFloat(index)
            looks[name] = try XCTUnwrap(
                FakeCaptures.look(width: width, pillWidth: width + 24, top: DockBar.lookTop(on: screen)))
        }
        return looks
    }

    /// Looks kept from before for Mail and Code on the names row, a strip for the 16 thumbnails' bar and the bar
    /// known to magnify. Opened, Mail and Code wear their looks, and Music, the current space, waits for its own: the
    /// capture of the names row at rest brings it, in its pill. The first grow, onto thumbnails not yet seen, isn't
    /// replayed: the labels land on the strip as the Dock reports them. The next session's, onto Code's thumbnail,
    /// is: the labels ride down in their looks and land on the strip; its capture, once the hover settles, never
    /// comes back.
    func testTheNativeLook() throws {
        let trace = harness(desktops: 16, style: .nativeLook)
        let looks = try lookedUp(["Mail", "Code", "Music"])
        try trace.readKept(
            looks: looks.filter { $0.key != "Music" },
            strips: [(.thumbnails(16), XCTUnwrap(FakeCaptures.strip(background: "hills")))],
            magnifying: [(.thumbnails(16), .magnifies)], at: 0)
        open(trace, desktops: 16, at: 0)
        trace.lookCaptureFinds(looks, at: 900)
        trace.movePointer(to: CGPoint(x: thumbnail(1, of: 16).x, y: 20), at: 1200)
        grow(trace, into: .thumbnails(16, magnified: 1), at: 1200)
        trace.movePointer(to: thumbnail(1, of: 16), at: 1500)
        trace.movePointer(to: offTheBar, at: 1700)
        escape(trace, at: 1800)

        open(trace, desktops: 16, at: 2500)
        trace.movePointer(to: CGPoint(x: thumbnail(1, of: 16).x, y: 20), at: 3000)
        grow(trace, into: .thumbnails(16, magnified: 1), at: 3000)
        trace.movePointer(to: thumbnail(1, of: 16), at: 3300)
        trace.wait(until: 3700)
        trace.movePointer(to: offTheBar, at: 3700)
        escape(trace, at: 3900)
        assertTrace(trace)
    }

    /// A switch of space with Mission Control open: the Dock moves its pill to the new space first, and the label
    /// wearing it moves with it, before macOS announces the space, when the labels may show on every desktop again.
    func testASwitchOfSpaceWhileOpen() throws {
        let trace = harness(desktops: 15, style: .nativeLook)
        try trace.readKept(looks: lookedUp(["Mail", "Code", "Music"]), at: 0)
        open(trace, desktops: 15, at: 0)
        // The Dock's lead on macOS, 200ms, invented.
        trace.dockSelects("101", at: 500)
        trace.switchSpace(to: "101", at: 700)
        trace.wait(until: 900)
        escape(trace, at: 900)
        assertTrace(trace)
    }

    // MARK: Resets

    /// The screens changing with Mission Control open: everything measured is dropped and the labels' windows closed.
    /// The next open has no bar from before to slide in.
    func testTheScreensChangingMidSession() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.screensChanged(at: 600)
        trace.windowServer(ended, at: 900)
        trace.dockShowsNoMissionControl(at: 900)
        open(trace, desktops: 15, at: 1500)
        trace.wait(until: 1900)
        assertTrace(trace)
    }
}

// MARK: - Two screens

extension MissionControlTraceTests {

    private var bothScreens: [ScreenInfo] { [primary, builtIn] }

    /// Mission Control on the owner's two screens: the built-in's names row, 72pt tall, grows into its thumbnails
    /// under the pointer and closes with Escape, while the primary's rests on its names, in both sessions.
    ///
    /// Known macOS 26 behaviour, pinned as it is: no grow is replayed on the built-in, in either session. Its names
    /// row, taller than `expandedBarHeight` (60pt), counts as a bar of thumbnails already. In the first session the
    /// built-in's bar isn't yet known not to magnify, so the reader follows it, measures the grow at 0.6667 as the bar
    /// rests off its place, and the labels jump to the thumbnails then. In the second it is known not to magnify, so
    /// the reader watches its first thumbnail as any bar's it doesn't follow one by one, sees it move at 2.65 and
    /// measures the grow, and the labels jump to the thumbnails then. And a row taller than 60pt is never kept in
    /// `namesRows`, so the second session's open slides the built-in's labels in at the last session's thumbnail
    /// places.
    func testTheBuiltInGrowsAndClosesWhileThePrimaryRests() {
        let trace = harness(desktops: 15, screens: bothScreens)
        let rest: [DockBar] = [.names(15), .names(4, on: builtIn)]
        let grown: [DockBar] = [.names(15), .thumbnails(4, on: builtIn)]
        open(trace, onto: rest, at: 0)
        trace.movePointer(to: name(1, of: 4, on: builtIn), at: 500)
        trace.dockShows(grown, at: 650)
        trace.movePointer(to: thumbnail(1, of: 4, on: builtIn), at: 800)
        escape(trace, at: 1200)

        open(trace, onto: rest, at: 2000)
        trace.movePointer(to: name(2, of: 4, on: builtIn), at: 2500)
        trace.dockShows(grown, at: 2650)
        trace.wait(until: 2900)
        escape(trace, at: 2900)
        assertTrace(trace)
    }

    /// A desktop added by the built-in's add button: its labels move to where the Dock will put five thumbnails, on
    /// the add's timing, while the primary's stay where they are.
    func testADesktopAddedOnTheBuiltInLeavesThePrimaryBe() {
        let trace = harness(desktops: 15, screens: bothScreens)
        open(trace, onto: [.names(15), .names(4, on: builtIn)], at: 0)
        trace.movePointer(to: name(1, of: 4, on: builtIn), at: 500)
        trace.dockShows([.names(15), .thumbnails(4, on: builtIn)], at: 650)
        let add = DockBar.thumbnails(4, on: builtIn).addButton
        trace.movePointer(to: CGPoint(x: add.midX, y: add.midY), at: 1000)
        trace.clickAddButton(on: builtIn, at: 1100)
        trace.windowServer(began, at: 1120)
        trace.addSpace("205", on: builtIn.displayID, at: 1120)
        trace.dockShows([.names(15), .thumbnails(5, on: builtIn)], at: 1400)
        trace.wait(until: 2300)
        escape(trace, at: 2300)
        assertTrace(trace)
    }

    /// The built-in's 16 thumbnails, known to magnify there (invented: nothing was filmed of that display's
    /// magnification), in the native look with a strip kept for its bar: the grow from its second name, unnamed,
    /// then the pointer sweeping across the thumbnails from the second past Photos and Chat, the Dock magnifying the
    /// thumbnail under it, the labels cut from the built-in's strip, placed from its left edge, under its top.
    ///
    /// Known macOS 26 behaviour, pinned as it is: the grow isn't replayed, the built-in's 72pt names row counting as
    /// thumbnails already (`expandedBarHeight`). And every strip face is drawn at the strip's own depth, the
    /// magnified caption's: a face beside the one hovered is drawn from 1023.58 as the hovered one's is, about the
    /// caption at 1038.58, while the fake Dock puts its own caption, under a thumbnail less tall, at 1025.98.
    func testAGrowAndAHoverOnTheBuiltIn() throws {
        let trace = harness(desktops: 15, style: .nativeLook, screens: bothScreens, otherDesktops: 16)
        let strip = try XCTUnwrap(FakeCaptures.strip(background: "sea", on: builtIn))
        try trace.readKept(strips: [(.thumbnails(16, on: builtIn), strip)],
                           magnifying: [(.thumbnails(16, on: builtIn), .magnifies)], at: 0)
        open(trace, onto: [.names(15), .names(16, on: builtIn)], at: 0)
        trace.movePointer(to: nameOverItsThumbnail(1, of: 16, on: builtIn), at: 500)
        trace.dockShows([.names(15), .thumbnails(16, on: builtIn, magnified: 1)], at: 650)
        trace.movePointer(to: thumbnail(1, of: 16, on: builtIn), at: 800)
        sweep(trace, from: thumbnail(1, of: 16, on: builtIn).x, by: 25, frames: 24, at: 1008, on: builtIn,
              before: [.names(15)])
        trace.wait(until: 1600)
        escape(trace, at: 1600)
        assertTrace(trace)
    }
}

extension MissionControlTraceTests {

    /// The built-in's 16 thumbnails, known to magnify (invented), in the native look with looks kept for its names
    /// row but no strip for its thumbnails: hovered, the labels wait `hoverWait` for a strip, then fall back to plates
    /// in the colours of the looks measured on the built-in, placed under its top, and the strip capture, failing,
    /// leaves them so.
    ///
    /// Known macOS 26 behaviour, pinned as it is: the built-in's 72pt names row shares its magnification key with its
    /// thumbnails, so `magnifies(bar)` holds for the names row too, which then waits for a strip, and the looks kept
    /// for it never show on it.
    func testPlatesOnTheBuiltInWhileItsStripIsAwaited() throws {
        let trace = harness(desktops: 15, style: .nativeLook, screens: bothScreens, otherDesktops: 16)
        try trace.readKept(looks: lookedUp(["Notes", "Photos", "Chat"], on: builtIn), looksOn: builtIn,
                           magnifying: [(.thumbnails(16, on: builtIn), .magnifies)], at: 0)
        open(trace, onto: [.names(15), .names(16, on: builtIn)], at: 0)
        trace.movePointer(to: nameOverItsThumbnail(2, of: 16, on: builtIn), at: 500)
        trace.dockShows([.names(15), .thumbnails(16, on: builtIn, magnified: 2)], at: 650)
        trace.movePointer(to: thumbnail(2, of: 16, on: builtIn), at: 800)
        trace.wait(until: 2000)
        trace.stripCaptureFails(at: 2000)
        trace.wait(until: 2300)
        escape(trace, at: 2300)
        assertTrace(trace)
    }
}

// MARK: - 120 frames a second

extension MissionControlTraceTests {

    /// The magnifying grow at 120 frames a second: the first, onto thumbnails not seen yet, as reported; the next
    /// session's replayed onto where they went, its start and its lead worked out from frames half as long.
    func testAMagnifyingGrowAt120Hz() {
        let trace = harness(desktops: 16, frameRate: 120)
        open(trace, desktops: 16, at: 0)
        trace.movePointer(to: name(8, of: 16), at: 500)
        grow(trace, into: .thumbnails(16, magnified: 8), at: 500)
        trace.movePointer(to: thumbnail(8, of: 16), at: 700)
        escape(trace, at: 1000)

        open(trace, desktops: 16, at: 1600)
        trace.movePointer(to: name(8, of: 16), at: 2100)
        grow(trace, into: .thumbnails(16, magnified: 8), at: 2100)
        trace.wait(until: 2450)
        escape(trace, at: 2450)
        assertTrace(trace)
    }

    /// The hover at 120 frames a second: the labels kept either side of a gap the pointer is about to cross reach
    /// as far as it goes in two frames half as long.
    func testAHoverAt120Hz() throws {
        let trace = harness(desktops: 16, frameRate: 120)
        try trace.readKept(magnifying: [(.thumbnails(16), .magnifies)], at: 0)
        open(trace, desktops: 16, at: 0)
        trace.movePointer(to: CGPoint(x: thumbnail(6, of: 16).x, y: 20), at: 500)
        grow(trace, into: .thumbnails(16, magnified: 6), at: 500)
        trace.movePointer(to: thumbnail(6, of: 16), at: 800)
        sweep(trace, from: thumbnail(6, of: 16).x, by: 15, frames: 24, at: 1004)
        trace.wait(until: 1400)
        escape(trace, at: 1400)
        assertTrace(trace)
    }

    /// The keyboard open and Escape at 120 frames a second: the slides replayed half a frame early, of frames half as
    /// long.
    func testAKeyboardOpenAndEscapeAt120Hz() {
        let trace = harness(desktops: 15, frameRate: 120)
        open(trace, desktops: 15, at: 0)
        escape(trace, at: 600)
        open(trace, desktops: 15, at: 1500)
        trace.wait(until: 1900)
        escape(trace, at: 1900)
        assertTrace(trace)
    }
}

// MARK: - Swipes from open

extension MissionControlTraceTests {

    /// Where the fingers have the bar `ms` after they started pushing it off from open, evenly over a quarter of a
    /// second.
    private func swipingOut(at ms: Double, from start: Double) -> CGFloat {
        min(1, max(0, 0.69 * CGFloat((ms - start) / 248)))
    }

    /// Opened from the keyboard, then swiped down to close: the Dock takes the swipe once it reports the bar a point
    /// off its place, about 12ms behind the fingers (invented), and once they lift the labels hold against the swipe
    /// until the Dock's reports pass them, then follow it off the screen.
    func testASwipeDownClosesFromOpenWithTheDockJustBehind() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.fingersDown(at: 600)
        // The last swipe 2ms late: the frame at 0.7833 waits for its 1ms read, landing it ahead of the swipe.
        for ms in stride(from: 608.0, through: 768, by: 16) + [786] {
            trace.swipe(to: swipingOut(at: ms, from: 600), at: ms)
            trace.dockSlides(to: swipingOut(at: ms - 12, from: 600), at: ms + 4)
        }
        trace.lift(at: swipingOut(at: 792, from: 600), direction: 1, velocity: 2.8, at: 792)
        for (ms, retraction) in [(800.0, 0.56), (816, 0.68), (832, 0.80), (848, 0.90), (864, 0.97), (880, 1)] {
            trace.dockSlides(to: CGFloat(retraction), at: ms)
        }
        trace.dockShowsNoMissionControl(at: 920)
        trace.windowServer(ended, at: 930)
        trace.wait(until: 1000)
        assertTrace(trace)
    }

    /// Opened, then swiped down, a swipe the Dock never takes (invented: what makes it ignore one isn't known): it
    /// never reports the bar moving, so the labels stay on it, and carry on as before once the fingers lift.
    func testASwipeTheDockIgnores() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.fingersDown(at: 600)
        for ms in stride(from: 608.0, through: 704, by: 16) {
            trace.swipe(to: swipingOut(at: ms, from: 600), at: ms)
        }
        trace.lift(at: swipingOut(at: 712, from: 600), direction: 1, velocity: 2.8, at: 712)
        trace.wait(until: 1100)
        escape(trace, at: 1100)
        assertTrace(trace)
    }

    /// Swiped down from open and let go halfway, the Dock then busy for half a second, more than `releaseGrace`, with
    /// its last report from before the lift: the labels hold where it last had the bar until it answers, with Mission
    /// Control gone.
    func testAReleaseWhileTheDockStaysBusy() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.fingersDown(at: 600)
        for ms in stride(from: 608.0, through: 704, by: 16) {
            trace.swipe(to: swipingOut(at: ms, from: 600), at: ms)
            trace.dockSlides(to: swipingOut(at: ms - 12, from: 600), at: ms + 4)
        }
        trace.dockBusy(until: 1220, at: 712)
        trace.lift(at: swipingOut(at: 712, from: 600), direction: 1, velocity: 2.8, at: 712)
        trace.dockShowsNoMissionControl(at: 900)
        trace.windowServer(ended, at: 950)
        trace.wait(until: 1400)
        assertTrace(trace)
    }

    /// The keyboard's open replaying its slide from the last session's bar, and the fingers coming down 100ms in and
    /// pulling the bar the rest of the way: the swipe takes over from the slide, the labels on the fingers once the
    /// Dock, busy with the open, reports the bar.
    func testASwipeStartedDuringTheKeyboardOpensSlide() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        escape(trace, at: 600)
        trace.dockBusy(until: 1690, at: 1500)
        trace.windowServer(began, at: 1500)
        trace.fingersDown(at: 1600)
        for ms in stride(from: 1608.0, through: 1720, by: 16) {
            let retraction = max(0, 0.4 - 0.4 * CGFloat((ms - 1600) / 130))
            trace.swipe(to: retraction, at: ms)
            if ms == 1688 { trace.dockShows([.names(15)], retraction: retraction + 0.03, at: 1690) }
            if ms > 1690 { trace.dockSlides(to: retraction + 0.03, at: ms + 4) }
        }
        trace.lift(at: 0, direction: -1, velocity: -3, at: 1736)
        trace.dockSlides(to: 0, at: 1750)
        trace.wait(until: 2000)
        assertTrace(trace)
    }
}

// MARK: - Grow edges

extension MissionControlTraceTests {

    /// A session `ms` in whose names row of `count` grows into thumbnails under the pointer at the middle name, the
    /// Dock reporting them, and closes: the next session knows where they go. Over by `ms` + 1230.
    private func learnTheThumbnails(_ trace: DockTraceHarness, of count: Int, at ms: Double) {
        open(trace, desktops: count, at: ms)
        trace.movePointer(to: name(count / 2, of: count), at: ms + 500)
        grow(trace, into: .thumbnails(count), at: ms + 500)
        escape(trace, at: ms + 900)
        trace.movePointer(to: offTheBar, at: ms + 1300)
    }

    /// The pointer into the names row and out again 30ms later: the grow it would have started is let go, the
    /// pointer gone from the bar by its time.
    func testThePointerInAndOut30msLaterGrowsNothing() {
        let trace = harness(desktops: 15)
        learnTheThumbnails(trace, of: 15, at: 0)
        open(trace, desktops: 15, at: 1500)
        trace.movePointer(to: name(7, of: 15), at: 2000)
        trace.movePointer(to: offTheBar, at: 2030)
        trace.wait(until: 2400)
        escape(trace, at: 2400)
        assertTrace(trace)
    }

    /// Escape 60ms after the pointer entered the names row, before the grow is due: the close's slide drops the grow
    /// pending.
    func testEscape60msIntoAPendingGrow() {
        let trace = harness(desktops: 15)
        learnTheThumbnails(trace, of: 15, at: 0)
        open(trace, desktops: 15, at: 1500)
        trace.movePointer(to: name(7, of: 15), at: 2000)
        escape(trace, at: 2060)
        assertTrace(trace)
    }

    /// A click on where a thumbnail is growing, while the grow is replayed and before the Dock reports the
    /// thumbnails: the labels' bars are still the names row, which has no thumbnail there, so the click changes
    /// nothing.
    func testAClickDuringARunningGrow() {
        let trace = harness(desktops: 15)
        learnTheThumbnails(trace, of: 15, at: 0)
        open(trace, desktops: 15, at: 1500)
        trace.movePointer(to: name(7, of: 15), at: 2000)
        trace.movePointer(to: thumbnail(7, of: 15), at: 2105)
        trace.click(at: 2120)
        grow(trace, into: .thumbnails(15), at: 2000)
        trace.wait(until: 2500)
        escape(trace, at: 2500)
        assertTrace(trace)
    }

    /// A grow replayed onto where the thumbnails went before, which the Dock never reports: once `growAnswerLimit`
    /// has passed, the labels go back to the names row the Dock still shows.
    func testAReplayedGrowTheDockNeverReports() {
        let trace = harness(desktops: 15)
        learnTheThumbnails(trace, of: 15, at: 0)
        open(trace, desktops: 15, at: 1500)
        trace.movePointer(to: name(7, of: 15), at: 2000)
        trace.wait(until: 3200)
        escape(trace, at: 3200)
        assertTrace(trace)
    }

    /// The Dock reporting the thumbnails it grows into with one caption fewer than the grow was replayed with, the
    /// tenth thumbnail untitled as while the Dock makes it (invented): the labels keep the captions replayed until
    /// the grow is over, then drop the untitled thumbnail's.
    func testReportedCaptionsOneFewerThanPredicted() {
        let trace = harness(desktops: 15)
        learnTheThumbnails(trace, of: 15, at: 0)
        open(trace, desktops: 15, at: 1500)
        trace.movePointer(to: name(7, of: 15), at: 2000)
        var untitled = DockBar.thumbnails(15)
        untitled.untitled = [9]
        grow(trace, into: untitled, at: 2000)
        trace.wait(until: 2500)
        escape(trace, at: 2500)
        assertTrace(trace)
    }

    /// The pointer entering the names row while the open's slide still runs: no grow is replayed, the labels going to
    /// the thumbnails only as the Dock reports them.
    ///
    /// Known macOS 26 behaviour, pinned as it is, doubtful: no pending grow is made while the slide runs, so the
    /// labels jump to the thumbnails rather than ride down with them.
    func testThePointerEnteringDuringTheOpenSlide() {
        let trace = harness(desktops: 15)
        learnTheThumbnails(trace, of: 15, at: 0)
        startOpening(trace, at: 1500)
        trace.movePointer(to: name(7, of: 15), at: 1600)
        trace.dockShows([.names(15)], at: 1780)
        trace.dockShows([.thumbnails(15)], at: 1950)
        trace.wait(until: 2300)
        escape(trace, at: 2300)
        assertTrace(trace)
    }

    /// Where 15 thumbnails went on the 2560 display is known, then the built-in is made the main display, which moves
    /// the 2560 one to its left: what was known of it is on a screen no longer where it was, so the next grow there
    /// waits for the Dock's report.
    func testAKnownLayoutIsRejectedAfterTheScreensChange() {
        let trace = harness(desktops: 15, screens: [primary, builtIn])
        open(trace, onto: [.names(15), .names(4, on: builtIn)], at: 0)
        trace.movePointer(to: name(7, of: 15), at: 500)
        trace.dockShows([.thumbnails(15), .names(4, on: builtIn)], at: 650)
        escape(trace, at: 900)
        let main = ScreenInfo(frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), displayID: builtIn.displayID,
                              uuid: builtIn.uuid, scale: 2)
        let moved = ScreenInfo(frame: CGRect(x: -2560, y: -323, width: 2560, height: 1440),
                               displayID: primary.displayID, uuid: primary.uuid, scale: 2)
        trace.screensChanged(to: [main, moved], at: 1300)
        trace.movePointer(to: CGPoint(x: 800, y: 600), at: 1350)
        open(trace, onto: [.names(15, on: moved), .names(4, on: main)], at: 1500)
        trace.movePointer(to: name(7, of: 15, on: moved), at: 2000)
        trace.dockShows([.thumbnails(15, on: moved), .names(4, on: main)], at: 2150)
        trace.wait(until: 2500)
        escape(trace, at: 2500)
        assertTrace(trace)
    }
}

// MARK: - The reader

extension MissionControlTraceTests {

    /// A slow Dock, each read answered 40ms after it is asked for (invented), through an open and a grow, then the
    /// next session's open and replayed grow: each reading is stamped as asked, well before it was answered, and a
    /// frame draws with the reading before while one is under way.
    func testASlowDockAnswers40msLate() {
        let trace = harness(desktops: 15)
        trace.dockAnswers(after: 40, at: 0)
        learnTheThumbnails(trace, of: 15, at: 0)
        open(trace, desktops: 15, at: 1500)
        trace.movePointer(to: name(7, of: 15), at: 2000)
        grow(trace, into: .thumbnails(15), at: 2000)
        trace.wait(until: 2500)
        escape(trace, at: 2500)
        assertTrace(trace)
    }

    /// The Dock measured afresh, on its half-second round, while the eight thumbnails slide back to the middle: the
    /// measurement shows them where the slide is taking them, which leaves it running.
    func testARemeasureArrivingDuringAShift() {
        let trace = harness(desktops: 8)
        open(trace, desktops: 8, at: 0)
        trace.movePointer(to: name(0, of: 8), at: 500)
        grow(trace, into: .thumbnails(8, dx: -300), at: 500)
        trace.movePointer(to: offTheBar, at: 1000)
        trace.dockShows([.thumbnails(8)], at: 1050)
        trace.wait(until: 1500)
        escape(trace, at: 1500)
        assertTrace(trace)
    }

    /// The Dock measured afresh, on its half-second round, while a grow is replayed onto where the thumbnails went
    /// before, the Dock not yet growing them: the measurement, of the names row, leaves the grow running.
    func testARemeasureArrivingDuringAGrow() {
        let trace = harness(desktops: 15)
        learnTheThumbnails(trace, of: 15, at: 0)
        open(trace, desktops: 15, at: 1500)
        trace.movePointer(to: name(7, of: 15), at: 2400)
        grow(trace, into: .thumbnails(15), at: 2400)
        trace.wait(until: 2900)
        escape(trace, at: 2900)
        assertTrace(trace)
    }

    /// A thumbnail dropped two places on, the Dock measured again at once as `handleDrop` asks: that first reading,
    /// asked for as the thumbnail is let go, may predate the reorder, so another is asked for until one answered
    /// after `dropReorderTime` shows it.
    func testARemeasureArrivingDuringADrop() {
        let trace = harness(desktops: 15)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.movePointer(to: thumbnail(1, of: 15), at: 1000)
        trace.press(at: 1100)
        trace.windowServer(began, at: 1180)
        drag(trace, from: thumbnail(1, of: 15).x, by: 24, frames: 14, at: 1200)
        trace.release(at: 1450)
        trace.moveSpace(from: 1, to: 3, at: 1480)
        trace.windowServer(ended, at: 1720)
        trace.wait(until: 1900)
        escape(trace, at: 1900)
        assertTrace(trace)
    }
}

// MARK: - The native look's captures and drags

extension MissionControlTraceTests {

    /// Looks for 15 of the 146pt thumbnails' captions, as a capture of the bar at rest finds them, 25pt tall about
    /// where the fake Dock puts the captions.
    private func thumbnailLooks(_ names: [String]) throws -> [String: NativeCaptionLook] {
        var looks: [String: NativeCaptionLook] = [:]
        let top = DockBar.thumbnails(15).captionY(at: 0) - 12.5
        for (index, name) in names.enumerated() {
            let width = 70 + 4 * CGFloat(index)
            looks[name] = try XCTUnwrap(FakeCaptures.look(width: width, pillWidth: width + 24, top: top))
        }
        return looks
    }

    /// The captions Mission Control shows under 15 thumbnails while the one picked up from `origin` is dragged, none
    /// under it: each at its place, but the one at `moving`, `gone` of the way to the place beside it towards
    /// `origin`.
    private func captions(dragging origin: Int, moving: Int? = nil, gone: CGFloat = 0) -> [CGFloat] {
        let bar = DockBar.thumbnails(15)
        return (0..<15).filter { $0 != origin }.map { place in
            let middle = bar.middle(of: place)
            guard place == moving else { return middle }
            let towards = place > origin ? -bar.pitch : bar.pitch
            return middle + gone * towards
        }
    }

    /// A thumbnail dragged in the native look: the window server announces it, a caption watcher is made and started
    /// over the bar's captions, and once `watchAfter` has passed the Dock's own captions tell when it makes room, the
    /// labels moving with them. Dragged a place right and back, and let go on its own place 9pt from where it was
    /// picked up, past `clickSlop`, which would make it a click: the Dock keeps the order, and the dragged label shows
    /// once it has settled.
    ///
    /// Known macOS 26 behaviour, not driven here: let go within `clickSlop` (4pt) of where it was picked up, a drag
    /// counts as a click, and zooms into its desktop, `handleClick` never asking whether a drag ran. Whether macOS
    /// itself switches desktops on such a drop is unknown.
    func testANativeLookDragWatchedThroughItsCaptionsAndDroppedWhereItWasPickedUp() throws {
        let trace = harness(desktops: 15, style: .nativeLook)
        try trace.readKept(looks: lookedUp(["Mail", "Code", "Music"]), at: 0)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.lookCaptureFinds(try thumbnailLooks(["Mail", "Code", "Music"]), at: 1300)
        trace.movePointer(to: thumbnail(1, of: 15), at: 1400)
        trace.press(at: 1500)
        trace.windowServer(began, at: 1580)
        trace.captionsShow(captions(dragging: 1), at: 1600)
        drag(trace, from: thumbnail(1, of: 15).x, by: 18, frames: 9, at: 1700)
        trace.captionsShow(captions(dragging: 1), at: 1950)
        trace.captionsShow(captions(dragging: 1, moving: 2, gone: 0.1), at: 1970)
        trace.captionsShow(captions(dragging: 1, moving: 2, gone: 0.5), at: 2000)
        trace.captionsShow(captions(dragging: 1, moving: 2, gone: 1), at: 2050)
        drag(trace, from: thumbnail(1, of: 15).x + 162, by: -17, frames: 9, at: 2100)
        trace.captionsShow(captions(dragging: 1, moving: 2, gone: 0.6), at: 2300)
        trace.captionsShow(captions(dragging: 1), at: 2400)
        trace.release(at: 2450)
        trace.windowServer(ended, at: 2720)
        trace.wait(until: 2900)
        escape(trace, at: 2900)
        assertTrace(trace)
    }

    /// 16 desktops in the native look, the bar known to magnify, its names row's looks kept but no strip: hovered,
    /// the labels wait for a strip, then, once none has come for `hoverWait`, fall back to plates of the bar's
    /// colour. The capture's strip, when it comes, is drawn. The next capture, to confirm it, is shot as the Dock
    /// moves the bar 6pt along, the hover unchanged, so it is taken as moved; the one after agrees with the first,
    /// and the strip is kept.
    func testSixteenDesktopsWithNoKeptStrip() throws {
        let trace = harness(desktops: 16, style: .nativeLook)
        try trace.readKept(looks: lookedUp(["Mail", "Code", "Music"]), magnifying: [(.thumbnails(16), .magnifies)],
                           at: 0)
        open(trace, desktops: 16, at: 0)
        trace.movePointer(to: CGPoint(x: thumbnail(1, of: 16).x, y: 20), at: 700)
        grow(trace, into: .thumbnails(16, magnified: 1), at: 700)
        trace.movePointer(to: thumbnail(1, of: 16), at: 900)
        let strip = try XCTUnwrap(FakeCaptures.strip(background: "hills"))
        trace.stripCaptureBrings(strip, at: 2300)
        trace.dockShows([.thumbnails(16, dx: 6, magnified: 1)], at: 2600)
        trace.stripCaptureBrings(strip, at: 2650)
        trace.stripCaptureBrings(strip, at: 3200)
        trace.wait(until: 3600)
        escape(trace, at: 3600)
        assertTrace(trace)
    }

    /// The native look with no look kept: the labels wait for one, macOS's captions showing, while a capture of the
    /// names row at rest runs, then, once the bars have rested `lookWait` with none, fall back to boxes; the capture's
    /// looks, when they come, are worn.
    func testBoxFallbacksWhileLooksAreAwaited() throws {
        let trace = harness(desktops: 15, style: .nativeLook)
        open(trace, desktops: 15, at: 0)
        trace.lookCaptureFinds(try lookedUp(["Mail", "Code", "Music"]), at: 2200)
        trace.wait(until: 2500)
        escape(trace, at: 2500)
        assertTrace(trace)
    }

    /// Looks kept over the hills worn for a session, then the background changed while Mission Control is closed, read
    /// by the poll: the next session drops the looks, and the labels wait for a capture over the new one.
    func testASessionOverANewBackgroundDropsTheLooks() throws {
        let trace = harness(desktops: 15, style: .nativeLook)
        try trace.readKept(looks: lookedUp(["Mail", "Code", "Music"]), at: 0)
        open(trace, desktops: 15, at: 0)
        escape(trace, at: 700)
        trace.backgroundChanged(to: "desert", at: 1500)
        open(trace, desktops: 15, at: 2500)
        trace.lookCaptureFinds(try lookedUp(["Mail", "Code", "Music"]), at: 3300)
        trace.wait(until: 3500)
        escape(trace, at: 3500)
        assertTrace(trace)
    }

    /// A look capture that fails on its screen, as without Screen Recording: the bars are captured again after another
    /// rest, and that capture finds the looks.
    func testALookCaptureThatFailsOnceThenRetries() throws {
        let trace = harness(desktops: 15, style: .nativeLook)
        open(trace, desktops: 15, at: 0)
        trace.lookCaptureFails(at: 700)
        trace.lookCaptureFinds(try lookedUp(["Mail", "Code", "Music"]), at: 1200)
        trace.wait(until: 1400)
        escape(trace, at: 1400)
        assertTrace(trace)
    }

    /// Look captures failing every time: after `attemptLimit` of them the captions are spent, and no capture is asked
    /// for again in the session; their labels, boxes since `lookWait` passed, stay boxes.
    func testTheLookCaptureAttemptLimit() {
        let trace = harness(desktops: 15, style: .nativeLook)
        open(trace, desktops: 15, at: 0)
        for attempt in 0..<CaptionLooks.attemptLimit {
            trace.lookCaptureFails(at: 700 + Double(attempt) * 400)
        }
        trace.wait(until: 2600)
        escape(trace, at: 2600)
        assertTrace(trace)
    }
}

// MARK: - Closes and opens

extension MissionControlTraceTests {

    /// Escape, and the Dock, without the window server saying a thing, reporting the bar back in 100ms later
    /// (invented): the close is turned back by the Dock's own report, sliding in from where the close had them when
    /// the reading changed.
    ///
    /// Known macOS 26 behaviour, pinned as it is, doubtful: the reverse is anchored at `readingChangedAt`, between the
    /// last two readings, so the labels step back about two frames' worth as it starts.
    func testAKeyboardCloseTheDockTurnsBackByItsOwnReports() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.dockSlides(to: 1, at: 600)
        trace.dockSlides(to: 0, at: 700)
        trace.wait(until: 1200)
        escape(trace, at: 1200)
        assertTrace(trace)
    }

    /// An open replayed from the last session's bar that the Dock, slow but within the AX timeout, answers only 800ms
    /// on (invented), past the slide's end and `openAnswerLimit` after it: the labels hold where the slide left them
    /// for the limit, then the session ends, its read discarded when it lands; the next poll finds Mission Control
    /// and starts another.
    func testAnOpenTheDockAnswersPastTheOpenAnswerLimit() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        escape(trace, at: 600)
        trace.dockBusy(until: 2300, at: 1500)
        trace.windowServer(began, at: 1500)
        trace.windowServer(began, at: 1505)
        trace.dockShows([.names(15)], at: 2300)
        trace.wait(until: 3300)
        escape(trace, at: 3300)
        assertTrace(trace)
    }

    /// An open replayed while the Dock hangs past the AX timeout (invented): the read made as the session starts, its
    /// first, makes one call, which times out, and lands empty 100ms on, a reading with no bar, which an open never
    /// has, so it was not Mission Control and the session ends. The polls find nothing while the Dock hangs, and
    /// Mission Control once it answers again. The call times out as it is made on the Dock's application element,
    /// the only one `SpacesBarReader` gives the AX timeout.
    func testAnOpenTheDockHangsOnIsTakenForNotMissionControl() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        escape(trace, at: 600)
        trace.dockHangs(until: 2500, at: 1500)
        trace.windowServer(began, at: 1500)
        trace.windowServer(began, at: 1505)
        trace.dockShows([.names(15)], at: 1780)
        trace.wait(until: 3300)
        escape(trace, at: 3300)
        assertTrace(trace)
    }

    /// The Dock hanging 150ms mid-session, just after the periodic measure (invented), while the reader follows the
    /// bar it measured: the read's call for the bar's frame, on the bar's element, which the reader gives no timeout
    /// of its own, waits out the hang, and the read follows the bar once the Dock answers, measuring nothing, the
    /// labels holding meanwhile. On macOS 26, left as it is, a longer hang blocks the reader's queue as long, up to
    /// the default timeout of about 6 seconds.
    func testAReadFollowingTheBarWaitsOutAHang() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.dockHangs(until: 1750, at: 1600)
        trace.wait(until: 2100)
        escape(trace, at: 2100)
        assertTrace(trace)
    }

    /// The window server saying Mission Control began again 150ms into an open's slide, past the repeat it always
    /// sends: the slide carries on, untouched.
    func testABeganDuringAnOpeningSlide() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        escape(trace, at: 600)
        startOpening(trace, at: 1500)
        trace.windowServer(began, at: 1650)
        trace.dockShows([.names(15)], at: 1780)
        trace.wait(until: 2000)
        escape(trace, at: 2000)
        assertTrace(trace)
    }
}

// MARK: - Keyboard and clicks

extension MissionControlTraceTests {

    /// A click on a name in the names row, which switches to its desktop: the labels' names row has no thumbnail
    /// under the click, so it replays nothing, and the close is taken from the Dock's reports: the Dock drops
    /// Mission Control with the click and is busy for 150ms after it (invented). The close is replayed once the Dock
    /// answers, dated by `readingChangedAt` midway between the last reading before the click and that answer, about
    /// 0.867, not from the click: the labels jump in at r0.23 at 0.95.
    ///
    /// Known macOS 26 behaviour, pinned as it is: a click on a name hits no button. That is inferred, not observed:
    /// `captionCentre` puts the caption 18pt below its button, which puts the invented names-row frames above the
    /// screen.
    func testAClickOnANameInTheNamesRow() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.movePointer(to: name(4, of: 15), at: 700)
        trace.click(at: 800)
        trace.dockSelects("105", at: 800)
        trace.dockShowsNoMissionControl(at: 800)
        trace.dockBusy(until: 950, at: 800)
        trace.switchSpace(to: "105", at: 1100)
        trace.windowServer(ended, at: 1150)
        trace.wait(until: 1300)
        assertTrace(trace)
    }

    /// A click on a thumbnail while the open's slide still runs: the guard ignores it, as the bar isn't in.
    func testAClickTheGuardIgnoresMidSlide() {
        let trace = harness(desktops: 15)
        openOnThumbnails(trace, desktops: 15, at: 0)
        escape(trace, at: 1000)
        startOpening(trace, at: 1600)
        trace.movePointer(to: thumbnail(5, of: 15), at: 1650)
        trace.click(at: 1700)
        trace.dockShows([.names(15)], at: 1880)
        trace.wait(until: 2100)
        escape(trace, at: 2100)
        assertTrace(trace)
    }

    /// A click on another desktop's thumbnail held 90ms: the zoom is timed from the release.
    func testAClickHeld90msZoomsFromItsRelease() {
        let trace = harness(desktops: 15)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.movePointer(to: thumbnail(5, of: 15), at: 1000)
        trace.clickThumbnail(5, holding: 90, at: 1100)
        trace.dockSelects("106", at: 1190)
        trace.dockBusy(until: 1550, at: 1190)
        trace.switchSpace(to: "106", at: 1500)
        trace.windowServer(ended, at: 1550)
        trace.dockShowsNoMissionControl(at: 1550)
        trace.wait(until: 1600)
        assertTrace(trace)
    }

    /// A desktop added with neither a click seen nor the window server's event, as from another app: once the Dock
    /// reports the thumbnails, the move is timed back from that answer by the add's delay.
    func testADesktopAddedWithNeitherAClickNorAnEvent() {
        let trace = harness(desktops: 14)
        openOnThumbnails(trace, desktops: 14, at: 0)
        trace.addSpace("115", at: 1200)
        trace.dockShows([.thumbnails(15)], at: 1300)
        trace.wait(until: 2400)
        escape(trace, at: 2400)
        assertTrace(trace)
    }
}

// MARK: - Across sessions

extension MissionControlTraceTests {

    /// Between sessions a space is named Docs, then the labels' style changes to the native look, with looks kept for
    /// the names from before: each next open's slide replays the last session's bar matched afresh, with Docs, then
    /// with only the named spaces labelled, but Docs, which awaits its look.
    func testStyleAndNamesChangedBetweenSessions() throws {
        let trace = harness(desktops: 15)
        try trace.readKept(looks: lookedUp(["Mail", "Code", "Music"]), at: 0)
        open(trace, desktops: 15, at: 0)
        escape(trace, at: 600)
        trace.named("104", "Docs", at: 1200)
        open(trace, desktops: 15, at: 1500)
        escape(trace, at: 2100)
        trace.styleChanged(to: .nativeLook, at: 2600)
        open(trace, desktops: 15, at: 3000)
        trace.wait(until: 3500)
        escape(trace, at: 3500)
        assertTrace(trace)
    }

    /// The screens changing in the turn of the run loop in which Mission Control begins: the reset drops what the
    /// screens showed while closed, so the open reads it, the one read as it opens, and the read the reset asks for
    /// once the turn is over finds the labels tracking and reads nothing.
    func testBackgroundsReadAtTheOpenAfterAReset() throws {
        let trace = harness(desktops: 15, style: .nativeLook)
        try trace.readKept(looks: lookedUp(["Mail", "Code", "Music"]), at: 0)
        open(trace, desktops: 15, at: 0)
        escape(trace, at: 700)
        trace.dockBusy(until: 2280, at: 2000)
        trace.screensChangedAsMissionControlBegins(at: 2000)
        trace.windowServer(began, at: 2005)
        trace.dockShows([.names(15)], at: 2280)
        trace.wait(until: 2600)
        escape(trace, at: 2600)
        assertTrace(trace)
    }

    /// The labels turned off with Mission Control open: everything is stopped and closed, and the window server's
    /// next start is ignored.
    func testTheLabelsTurnedOffMidSession() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.labelsOff(at: 600)
        escape(trace, at: 700)
        open(trace, desktops: 15, at: 1500)
        trace.wait(until: 2000)
        assertTrace(trace)
    }

    /// The window server not taking the labels' Mission Control events: the poll runs every 50ms, and finds Mission
    /// Control once the Dock shows it, here as the open starts (invented), then the session runs on the Dock's reports.
    func testThePollFindsMissionControlWhenTheWindowServerIsSilent() {
        let trace = harness(desktops: 15, windowServerTells: false)
        trace.dockBusy(until: 280, at: 20)
        trace.dockShows([.names(15)], at: 20)
        trace.wait(until: 700)
        escape(trace, at: 700)
        trace.wait(until: 1300)
        assertTrace(trace)
    }
}

// MARK: - The Dock's own state

extension MissionControlTraceTests {

    /// The Dock selecting Code's thumbnail, under the pointer on the magnifying bar, 300ms before macOS announces
    /// the space (invented): the label that is current goes by the Dock's selection, so Code's strip is cut at once
    /// below the selected thumbnail's border, while macOS still says Music.
    func testTheDocksSelectionLeadsMacOSOnAMagnifyingBar() throws {
        let trace = harness(desktops: 16, style: .nativeLook)
        try trace.readKept(looks: lookedUp(["Mail", "Code", "Music"]),
                           strips: [(.thumbnails(16), XCTUnwrap(FakeCaptures.strip(background: "hills")))],
                           magnifying: [(.thumbnails(16), .magnifies)], at: 0)
        open(trace, desktops: 16, at: 0)
        trace.movePointer(to: CGPoint(x: thumbnail(1, of: 16).x, y: 20), at: 500)
        grow(trace, into: .thumbnails(16, magnified: 1), at: 500)
        trace.movePointer(to: thumbnail(1, of: 16), at: 800)
        trace.dockSelects("102", at: 1100)
        trace.switchSpace(to: "102", at: 1400)
        trace.wait(until: 1600)
        escape(trace, at: 1600)
        assertTrace(trace)
    }

    /// The first thumbnail, at place 0, dragged two places right and let go: the labels make room as the pointer
    /// crosses the others, the Dock reorders the desktops at the drop, and, measured again at once, reports them so.
    /// The fake Dock doesn't move the thumbnails aside while dragged; its reorder is only seen by measuring.
    func testADragOfTheFirstThumbnail() {
        let trace = harness(desktops: 15)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.movePointer(to: thumbnail(0, of: 15), at: 1000)
        trace.press(at: 1100)
        trace.windowServer(began, at: 1180)
        drag(trace, from: thumbnail(0, of: 15).x, by: 24, frames: 14, at: 1200)
        trace.release(at: 1450)
        trace.moveSpace(from: 0, to: 2, at: 1460)
        trace.windowServer(ended, at: 1700)
        trace.wait(until: 1900)
        escape(trace, at: 1900)
        assertTrace(trace)
    }

    /// A thumbnail dragged along a bar known to magnify, the Dock magnifying the one under the pointer as it goes
    /// (invented: what the Dock magnifies under a drag wasn't filmed): the reader follows the thumbnails as they
    /// resize, and the reorder, measured again at once, once let go. The fake Dock doesn't move the thumbnails aside
    /// while dragged.
    func testADragOnAMagnifyingBar() throws {
        let trace = harness(desktops: 16)
        try trace.readKept(magnifying: [(.thumbnails(16), .magnifies)], at: 0)
        open(trace, desktops: 16, at: 0)
        trace.movePointer(to: CGPoint(x: thumbnail(4, of: 16).x, y: 20), at: 500)
        grow(trace, into: .thumbnails(16, magnified: 4), at: 500)
        trace.movePointer(to: thumbnail(4, of: 16), at: 800)
        trace.press(at: 1000)
        trace.windowServer(began, at: 1080)
        var x = thumbnail(4, of: 16).x
        for frame in 0..<12 {
            let ms = 1100 + Double(frame) * 1000 / 60
            x += 26
            trace.movePointer(to: CGPoint(x: x, y: thumbnail(4, of: 16).y), at: ms)
            trace.dockShows([magnified(trace)], at: ms + 8)
        }
        trace.release(at: 1320)
        trace.moveSpace(from: 4, to: 6, at: 1330)
        trace.windowServer(ended, at: 1570)
        trace.wait(until: 1800)
        escape(trace, at: 1800)
        assertTrace(trace)
    }

    /// A poll landing between the labels' close ending and the Dock letting Mission Control go, the Dock keeping it
    /// 50ms past the slide's end (invented): the poll finds it still up and starts a session over a bar fully up;
    /// the next reading, with no bar, hides it, and once `appearGrace` has passed with none the session ends.
    func testAPollBetweenTheClosesEndAndTheDockLettingGo() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.dockSlides(to: 1, at: 700)
        trace.dockShowsNoMissionControl(at: 1050)
        trace.windowServer(ended, at: 1060)
        trace.wait(until: 1400)
        assertTrace(trace)
    }
}

// MARK: - Swipes the Dock hasn't taken yet

extension MissionControlTraceTests {

    /// An opening swipe lifted 128ms in, before the Dock, busy setting Mission Control up, has reported the bar: the
    /// swipe is let go as one the Dock never acted on, and the labels carry on from rest, sliding in with the Dock's
    /// reports once it answers, finishing the open (invented: where it has the bar then).
    func testAnOpeningSwipeLiftedBeforeTheDocksFirstReport() {
        let trace = harness(desktops: 15)
        trace.dockBusy(until: 300, at: 0)
        trace.fingersDown(at: 0)
        for ms in stride(from: 8.0, through: 120, by: 16) {
            trace.swipe(to: swipingIn(at: ms), at: ms)
            if ms == 8 { trace.windowServer(began, at: 14) }
        }
        trace.lift(at: swipingIn(at: 120), direction: -1, velocity: -2.8, at: 128)
        trace.dockShows([.names(15)], retraction: 0.2, at: 300)
        trace.dockSlides(to: 0.05, at: 330)
        trace.dockSlides(to: 0, at: 360)
        trace.wait(until: 700)
        escape(trace, at: 700)
        assertTrace(trace)
    }

    /// Swiped down from open, the Dock following, and lifted halfway, Mission Control gone from the Dock 30ms after
    /// the lift (invented): past `handOffWindow`, with no bar reported, the labels hide, waiting `releaseGrace` for
    /// the Dock to report the bar, then, with none, rest, and the bar gone, end.
    func testMissionControlGoneJustAfterAConfirmedLift() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.fingersDown(at: 600)
        for ms in stride(from: 608.0, through: 704, by: 16) {
            trace.swipe(to: swipingOut(at: ms, from: 600), at: ms)
            trace.dockSlides(to: swipingOut(at: ms - 12, from: 600), at: ms + 4)
        }
        trace.lift(at: swipingOut(at: 712, from: 600), direction: 1, velocity: 2.8, at: 712)
        trace.dockShowsNoMissionControl(at: 742)
        trace.windowServer(ended, at: 760)
        trace.wait(until: 1300)
        assertTrace(trace)
    }

    /// An opening swipe on both screens at 120 frames a second: each label window lifts by its own bar's height, the
    /// primary's 40pt names row and the built-in's 72pt one, with the fingers, then with the Dock once they lift.
    func testASwipeOnBothScreensAt120Hz() {
        let trace = harness(desktops: 15, screens: [primary, builtIn], frameRate: 120)
        let bars: [DockBar] = [.names(15), .names(4, on: builtIn)]
        trace.dockBusy(until: 206, at: 0)
        trace.fingersDown(at: 0)
        for ms in stride(from: 8.0, through: 248, by: 8) {
            trace.swipe(to: swipingIn(at: ms), at: ms)
            if ms == 8 { trace.windowServer(began, at: 14) }
            if ms == 200 { trace.dockShows(bars, retraction: swipingIn(at: 190), at: 206) }
            if ms > 200 { trace.dockSlides(to: swipingIn(at: ms - 12), at: ms + 4) }
        }
        trace.lift(at: swipingIn(at: 248), direction: -1, velocity: -2.8, at: 256)
        for (ms, retraction) in [(264.0, 0.33), (280, 0.22), (296, 0.13), (312, 0.06), (328, 0.02), (344, 0)] {
            trace.dockSlides(to: CGFloat(retraction), at: ms)
        }
        trace.wait(until: 500)
        escape(trace, at: 500)
        assertTrace(trace)
    }
}

// MARK: - Captures that come back late or moved

extension MissionControlTraceTests {

    /// A look capture of the names row at rest, shot 250ms after it was asked for (invented), after the pointer has
    /// grown the bar into thumbnails: it was shot moving, so nothing it found is taken, and the bar is captured
    /// again once it rests.
    func testALookCaptureShotWhileTheBarsMoved() throws {
        let trace = harness(desktops: 15, style: .nativeLook)
        open(trace, desktops: 15, at: 0)
        trace.movePointer(to: name(7, of: 15), at: 600)
        grow(trace, into: .thumbnails(15), at: 600)
        trace.lookCaptureFinds(try lookedUp(["Mail", "Code", "Music"]), shotAfter: 250, at: 900)
        trace.wait(until: 1600)
        escape(trace, at: 1600)
        assertTrace(trace)
    }

    /// A look capture asked for in one session finishing in the next, after that session's own was asked for: it
    /// is an earlier session's, shot at rest over what the screen still shows, so its looks are kept and worn; the
    /// session's own capture then agrees with them.
    func testAnEarlierSessionsLookCaptureFinishingLate() throws {
        let trace = harness(desktops: 15, style: .nativeLook)
        open(trace, desktops: 15, at: 0)
        escape(trace, at: 700)
        open(trace, desktops: 15, at: 1500)
        trace.lookCaptureFinds(try lookedUp(["Mail", "Code", "Music"]), capture: 0, at: 2200)
        trace.lookCaptureFinds(try lookedUp(["Mail", "Code", "Music"]), at: 2300)
        trace.wait(until: 2500)
        escape(trace, at: 2500)
        assertTrace(trace)
    }

    /// A look capture of both screens' names rows failing on the built-in: the primary's looks are kept and worn, the
    /// built-in's labels waiting, and the next capture, asking about both screens again, brings the built-in's.
    func testALookCaptureFailingOnOneOfTwoScreens() throws {
        let trace = harness(desktops: 15, style: .nativeLook, screens: [primary, builtIn])
        open(trace, onto: [.names(15), .names(4, on: builtIn)], at: 0)
        let looks = try lookedUp(["Mail", "Code", "Music"])
            .merging(try lookedUp(["Notes", "Photos"], on: builtIn)) { first, _ in first }
        trace.lookCaptureFinds(looks, failingOn: [builtIn], at: 800)
        trace.lookCaptureFinds(looks, at: 1400)
        trace.wait(until: 1600)
        escape(trace, at: 1600)
        assertTrace(trace)
    }

    /// The built-in's magnifying bar in the native look, its names row's looks kept: a strip capture there misses
    /// the hovered caption, having seen where its baseline sits (invented), so the labels fall back to plates set by
    /// that baseline below the built-in's top once `hoverWait` has passed with no strip; the next brings a strip,
    /// drawn, and the one after a strip whose text is another colour, which disagrees, so it is held and the strip
    /// never kept.
    ///
    /// Known macOS 26 behaviour, pinned as it is: the 72pt names row shares the thumbnails' magnification key, so
    /// `magnifies(bar)` holds for it, and the looks kept for it never show on it.
    func testAStripOnTheBuiltInThatNoCaptureConfirms() throws {
        let trace = harness(desktops: 15, style: .nativeLook, screens: [primary, builtIn], otherDesktops: 16)
        try trace.readKept(looks: lookedUp(["Notes", "Photos", "Chat"], on: builtIn), looksOn: builtIn,
                           magnifying: [(.thumbnails(16, on: builtIn), .magnifies)], at: 0)
        open(trace, onto: [.names(15), .names(16, on: builtIn)], at: 0)
        trace.movePointer(to: nameOverItsThumbnail(2, of: 16, on: builtIn), at: 500)
        trace.dockShows([.names(15), .thumbnails(16, on: builtIn, magnified: 2)], at: 650)
        trace.movePointer(to: thumbnail(2, of: 16, on: builtIn), at: 800)
        let seen = CaptionSighting(barColor: CGColor(srgbRed: 0.1, green: 0.1, blue: 0.4, alpha: 1),
                                   textColor: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
                                   baseline: DockBar.stripTop(on: builtIn) + 19,
                                   lineOffset: 0.5)
        trace.stripCaptureMisses(seeing: seen, at: 1000)
        trace.wait(until: 1900)
        trace.stripCaptureBrings(try XCTUnwrap(FakeCaptures.strip(background: "sea", on: builtIn)), at: 1900)
        trace.wait(until: 2500)
        let reddened = CGColor(srgbRed: 1, green: 0.5, blue: 0.5, alpha: 1)
        trace.stripCaptureBrings(
            try XCTUnwrap(FakeCaptures.strip(background: "sea", on: builtIn, color: reddened)), at: 2500)
        trace.wait(until: 2800)
        escape(trace, at: 2800)
        assertTrace(trace)
    }
}

// MARK: - More bars than one

extension MissionControlTraceTests {

    /// The Dock listing the built-in's bar first, the primary's second: the grow learned on the primary's names row
    /// in one session is replayed there in the next, on the second bar, its labels alone moving.
    ///
    /// The reader watches the first thumbnail of each bar it doesn't follow one by one, the second as the first, so it
    /// sees the second bar's grow in the next reading and measures it: in the first session, with no earlier
    /// expansion to replay onto, the labels go to the thumbnails then, at 0.65; in the second, the replay running takes
    /// the thumbnails' places from that measure, and ends once it has run.
    func testAReplayedGrowOnTheSecondBar() {
        let trace = harness(desktops: 15, screens: [primary, builtIn])
        open(trace, onto: [.names(4, on: builtIn), .names(15)], at: 0)
        trace.movePointer(to: name(7, of: 15), at: 500)
        trace.dockShows([.names(4, on: builtIn), .thumbnails(15)], at: 650)
        escape(trace, at: 900)
        trace.movePointer(to: offTheBar, at: 1300)
        open(trace, onto: [.names(4, on: builtIn), .names(15)], at: 1500)
        trace.movePointer(to: name(7, of: 15), at: 2000)
        trace.dockShows([.names(4, on: builtIn), .thumbnails(15)], at: 2150)
        trace.wait(until: 2500)
        escape(trace, at: 2500)
        assertTrace(trace)
    }

    /// A desktop added to a bar of 16 known to magnify, the pointer on the add button, so nothing magnified, and one
    /// removed by its close button: the pointer is taken below the bar to the fourth thumbnail and up onto it, which
    /// the Dock magnifies (invented: the 17's widths, none being measured), then to its close button in the corner
    /// the magnified thumbnail has. With nothing hovered on the magnifying bar no label shows through the add; on the
    /// removal the labels of the thumbnails beside it move with the reflow, the bar going back to 16, the pointer
    /// then on the third of those, whose label then moves on as the one hovered.
    ///
    /// Known macOS 26 behaviour, pinned as it is: the third's label goes at 2.4333, 20ms into the replayed reflow,
    /// and shows again only once the Dock reports the 16 at 2.55.
    func testADesktopAddedAndRemovedOnAMagnifyingBar() throws {
        let trace = harness(desktops: 16)
        try trace.readKept(magnifying: [(.thumbnails(16), .magnifies), (.thumbnails(17), .magnifies)], at: 0)
        open(trace, desktops: 16, at: 0)
        trace.movePointer(to: CGPoint(x: thumbnail(8, of: 16).x, y: 20), at: 500)
        grow(trace, into: .thumbnails(16, magnified: 8), at: 500)
        let add = DockBar.thumbnails(16).addButton
        trace.movePointer(to: CGPoint(x: add.midX, y: add.midY), at: 1000)
        trace.dockShows([.thumbnails(16)], at: 1010)
        trace.clickAddButton(at: 1100)
        trace.windowServer(began, at: 1120)
        trace.addSpace("117", at: 1120)
        trace.dockShows([.thumbnails(17)], at: 1400)
        // Taken below the bar, off the thumbnails, so the Dock magnifies none on the way.
        let fourth = thumbnail(3, of: 17)
        let below = DockBar.thumbnails(17).frame.minY + 300
        for frame in 0...20 {
            let along = CGFloat(frame) / 20
            trace.movePointer(to: CGPoint(x: add.midX + (fourth.x - add.midX) * along, y: below),
                              at: 1900 + Double(frame) * 1000 / 60)
        }
        for frame in 1...4 {
            let up = CGFloat(frame) / 4
            trace.movePointer(to: CGPoint(x: fourth.x, y: below + (fourth.y - below) * up),
                              at: 2240 + Double(frame) * 1000 / 60)
        }
        trace.dockShows([trace.magnifying(.thumbnails(17))], at: 2320)
        let closeButton = trace.closeButton(of: 3)
        for frame in 1...3 {
            let along = CGFloat(frame) / 3
            trace.movePointer(to: CGPoint(x: fourth.x + (closeButton.x - fourth.x) * along,
                                          y: fourth.y + (closeButton.y - fourth.y) * along),
                              at: 2330 + Double(frame) * 1000 / 60)
        }
        trace.clickCloseButton(of: 3, at: 2400)
        trace.windowServer(began, at: 2415)
        trace.removeSpace(at: 3, at: 2415)
        trace.dockShows([trace.magnifying(.thumbnails(16))], at: 2550)
        trace.wait(until: 3300)
        escape(trace, at: 3300)
        assertTrace(trace)
    }
}
