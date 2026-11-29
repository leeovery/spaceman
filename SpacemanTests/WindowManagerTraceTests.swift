//
//  WindowManagerTraceTests.swift
//  SpacemanTests
//
//  Golden traces of the Mission Control labels on macOS 27: scripted sessions driven through the tracker on fakes, a
//  frame at a time, with everything it draws and asks of the world written down and compared with the golden kept
//  for each script in `Traces/WindowManager`, as `GoldenTraces.windowManager` keeps them and records them afresh.
//
//  WindowManager's bars and timings follow `tools/measure/notes/macos27-bar.md` and B0's probe (see
//  `WindowManagerBar`); where one is invented, its comment says so. Text is measured by `FakeText`'s fixed metrics,
//  never the system's fonts.
//

import AppKit
import XCTest
@testable import Spaceman

/// Mission Control's labels on macOS 27, traced frame by frame through scripted sessions: what they draw, and what
/// they ask of the overlay, the reader and the world, must not change unless meant to.
final class WindowManagerTraceTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "WindowManagerTraceTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        // Each key the tracker reads, set here, so no value in the app's or the global domain reaches it.
        defaults.set(true, forKey: MissionControlLabelStyle.namesShownKey)
        defaults.set(50, forKey: "missionControlPollMs")
        defaults.set(false, forKey: "missionControlMotionDockButtons")
        defaults.set(53.0, forKey: "missionControlCaptionOffset")
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func harness(desktops: Int) -> WindowManagerTraceHarness {
        WindowManagerTraceHarness(defaults: defaults, desktops: desktops)
    }

    /// Checks the trace of the test calling it against its golden, kept in its file, showing where they first part.
    private func assertTrace(
        _ harness: WindowManagerTraceHarness, test: String = #function, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        GoldenTraces.windowManager.check(harness.log, test: test, file: file, line: line)
    }

    func testAGoldenTraceIsKeptInWindowManagersOwnFolder() {
        XCTAssertEqual(GoldenTraces.windowManager.folder.lastPathComponent, "WindowManager")
        XCTAssertEqual(GoldenTraces.windowManager.folder.deletingLastPathComponent(), GoldenTraces.root)
    }

    /// No golden is left behind by a test renamed or removed.
    func testEveryGoldenTraceHasItsTest() {
        let tests = Self.defaultTestSuite.tests.compactMap { test in
            test.name.split(separator: " ").last.map { String($0.dropLast()) + "()" }
        }
        XCTAssertFalse(tests.isEmpty)
        XCTAssertEqual(GoldenTraces.windowManager.orphans(among: tests), [])
    }

    // MARK: Script

    /// Mission Control opened `ms` in onto `bars`, as `open -a` opens it in B0's probe: the window server's event,
    /// then WindowManager's Accessibility reporting the bar 4ms later.
    private func open(_ trace: WindowManagerTraceHarness, onto bars: [WindowManagerBar], at ms: Double) {
        trace.windowServerAnnounces(at: ms)
        trace.windowManagerShows(bars, at: ms + 4)
    }

    /// Where the pointer reaches the names row `x` across, at y 15, as the films' grows enter it.
    private func intoTheNames(at x: CGFloat) -> CGPoint {
        CGPoint(x: x, y: 15)
    }

    /// Off every bar, below the thumbnails' band.
    private let offTheBar = CGPoint(x: 1280, y: 720)

    // MARK: Opening and closing

    /// Opened by the window server's event: tracking begins at it and the labels are drawn empty, their windows in,
    /// until the names row has landed, 135ms on; then over every name, named or not.
    func testAnOpenTheWindowServerAnnouncesIsHiddenFromItsEventUntilTheNamesLand() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.wait(until: 320)
        assertTrace(trace)
    }

    /// The window server silent, as it may be for a swipe's open, which isn't filmed: the poll after the bar shows
    /// starts tracking, and the open is hidden from then.
    func testThePollStartsTrackingAnOpenNoEventAnnounces() {
        let trace = harness(desktops: 15)
        trace.windowManagerShows([.names(15)], at: 70)
        trace.wait(until: 320)
        assertTrace(trace)
    }

    /// Escape from the names row: the labels go with the reading that has the bar gone, and the close's event, 2ms
    /// after WindowManager reported it closed in B0's probe, opens nothing.
    func testTheLabelsGoWithTheBarAndTheClosesEventOpensNothing() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.windowManagerShowsNoBar(at: 500)
        trace.windowServerAnnounces(at: 502)
        trace.wait(until: 620)
        assertTrace(trace)
    }

    /// The close's event 434ms after the bar went, as from the thumbnails in B0's probe: still the close's, it opens
    /// nothing; the next, a real open, does.
    func testAClosesEventComingLateOpensNothingAndTheNextOpens() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.windowManagerShowsNoBar(at: 500)
        trace.windowServerAnnounces(at: 934)
        open(trace, onto: [.names(15)], at: 1310)
        trace.wait(until: 1500)
        assertTrace(trace)
    }

    /// A stray 1508, or a close's later than the window allows, starts a session that finds no bar; Mission Control
    /// opened 200ms on, inside its wait for one, has its event taken for a close. The open is hidden all the same,
    /// from the session's first reading of the bar, and the labels wait for the names row to land.
    func testAnOpenInsideASessionAStrayEventBeganIsHiddenFromItsFirstBar() {
        let trace = harness(desktops: 15)
        trace.windowServerAnnounces(at: 110)
        open(trace, onto: [.names(15)], at: 310)
        trace.wait(until: 520)
        assertTrace(trace)
    }

    /// The screens changing while tracked: the reset ends tracking, closes the labels' windows and forgets
    /// WindowManager, which the next poll asks for again, starting tracking afresh.
    func testAResetWhileTrackedEndsItAndTheNextPollTracksAfresh() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 10)
        trace.screensChanged(at: 300)
        trace.wait(until: 520)
        assertTrace(trace)
    }

    /// A bar of 15 names over 14 spaces, macOS's order of them and WindowManager's bar disagreeing: tracked, with no
    /// label drawn, until the bar goes. Pinned as it is.
    func testABarWithMoreNamesThanSpacesDrawsNoLabels() {
        let trace = harness(desktops: 14)
        open(trace, onto: [.names(15)], at: 10)
        trace.windowManagerShowsNoBar(at: 300)
        trace.wait(until: 370)
        assertTrace(trace)
    }

    // MARK: The thumbnails

    /// At 15 the pointer enters the names at x 1280, and WindowManager reports the thumbnails 41ms later, as in r1's
    /// grow there: the labels stay on the names until that reading, are drawn empty for 670ms from it, then under
    /// every thumbnail.
    func testAGrowAtFifteenIsHiddenFromTheReadingThatShowsTheThumbnails() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.movePointer(to: intoTheNames(at: 1280), at: 500)
        trace.windowManagerShows([.thumbnails(15)], at: 541)
        trace.wait(until: 1300)
        assertTrace(trace)
    }

    /// Mission Control opened with the pointer already in the names' band, at the screen's top, as a hot corner or
    /// Ctrl+Up with the pointer on the menu bar opens it: the bar's first reading has it grown already, so the grow is
    /// hidden from that reading too, for 670ms, past the open's 135ms, and the labels wait for the captions to ride
    /// down under the thumbnails (invented: the open of a bar grown at once is unfilmed).
    func testABarFirstSeenGrownIsHiddenForTheGrow() {
        let trace = harness(desktops: 15)
        trace.movePointer(to: CGPoint(x: 1280, y: 0), at: 50)
        open(trace, onto: [.thumbnails(15)], at: 110)
        trace.wait(until: 900)
        assertTrace(trace)
    }

    /// At 16 the pointer enters the names at x 1508, and WindowManager reports the thumbnails 27ms later, Desktop 10
    /// magnified under it. The bar is learned to magnify while the grow is hidden, so once it is over only Desktop
    /// 10's label shows, as macOS captions only the hovered picture, on the pictures' row too; with the pointer off
    /// the bar, none.
    func testAGrowAtSixteenLabelsOnlyTheHoveredPicture() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 110)
        trace.movePointer(to: intoTheNames(at: WindowManagerBar.hoverPointer.x), at: 500)
        trace.windowManagerShows([.thumbnails(16, hovering: 9)], at: 527)
        trace.wait(until: 1300)
        trace.movePointer(to: WindowManagerBar.hoverPointer, at: 1300)
        trace.movePointer(to: offTheBar, at: 1400)
        trace.wait(until: 1450)
        assertTrace(trace)
    }

    /// At 15, entered at x 600: the thumbnails grow off centre, 456 right of their rest, and once the pointer leaves
    /// the band WindowManager reports them centred 23ms later. The labels are drawn empty for 670ms from that reading,
    /// then under the thumbnails where they settle.
    func testAShiftAtFifteenIsHiddenFromTheReadingThatShowsTheThumbnailsCentred() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.movePointer(to: intoTheNames(at: 600), at: 500)
        trace.windowManagerShows([.thumbnails(15, dx: 456)], at: 528)
        trace.movePointer(to: CGPoint(x: 600, y: 300), at: 1300)
        trace.windowManagerShows([.thumbnails(15)], at: 1323)
        trace.wait(until: 2100)
        assertTrace(trace)
    }
}
