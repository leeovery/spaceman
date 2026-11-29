//
//  WindowManagerTraceTests.swift
//  SpacemanTests
//
//  Golden traces of the Mission Control labels on macOS 27: scripted sessions driven through the tracker on fakes,
//  with everything it draws and asks of the world written down and compared with the golden kept for each script in
//  `Traces/WindowManager`, as `GoldenTraces.windowManager` keeps them and records them afresh.
//
//  WindowManager's bars follow `tools/measure/notes/macos27-bar.md` (see `WindowManagerBar`). Text is measured by
//  `FakeText`'s fixed metrics, never the system's fonts.
//

import AppKit
import XCTest
@testable import Spaceman

/// Mission Control's labels on macOS 27 as they are before its own tracking: drawn at rest on each poll from
/// WindowManager's bars, traced through scripted sessions, which must not change unless meant to.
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

    private func harness(
        desktops: Int, screens: [ScreenInfo] = [FakeSystem.screen], sharingSpaces: Bool = false
    ) -> WindowManagerTraceHarness {
        WindowManagerTraceHarness(
            defaults: defaults, desktops: desktops, screens: screens, sharingSpaces: sharingSpaces)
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

    // MARK: Traces

    /// Mission Control's names row of 15 appearing between two polls: the first finds no bar, the next draws every
    /// label over it, named or not, and each after draws them again.
    func testTheLabelsAppearOnThePollAfterTheBarShows() {
        let trace = harness(desktops: 15)
        trace.windowManagerShows([.names(15)], at: 70)
        trace.wait(until: 220)
        assertTrace(trace)
    }

    /// The bar going between two polls: the next hides the labels, and those after find nothing to hide. The bar shown
    /// again has every label listed afresh, as the hide in between forgot what was drawn; the labels turned off then
    /// stop the poll.
    func testTheLabelsHideOnThePollAfterTheBarGoes() {
        let trace = harness(desktops: 15)
        trace.windowManagerShows([.names(15)], at: 10)
        trace.windowManagerShowsNoBar(at: 120)
        trace.windowManagerShows([.names(15)], at: 270)
        trace.labelsOff(at: 330)
        trace.wait(until: 400)
        assertTrace(trace)
    }

    /// Two screens sharing their spaces, WindowManager showing a single bar on the primary (assumed: two screens on
    /// macOS 27 are unfilmed): its labels are drawn on the built-in too, centred on it at the same height below its
    /// top.
    func testTwoScreensSharingSpacesShowTheOneBarsLabelsOnBoth() {
        let trace = harness(desktops: 15, screens: [FakeSystem.screen, FakeSystem.builtIn], sharingSpaces: true)
        trace.windowManagerShows([.names(15)], at: 10)
        trace.wait(until: 120)
        assertTrace(trace)
    }

    /// The screens changing while the bar shows: the reset closes the labels' windows and forgets WindowManager, which
    /// the next poll asks for again, drawing every label afresh.
    func testAResetWhileTheBarShowsDrawsItAfreshOnTheNextPoll() {
        let trace = harness(desktops: 15)
        trace.windowManagerShows([.names(15)], at: 10)
        trace.screensChanged(at: 80)
        trace.wait(until: 170)
        assertTrace(trace)
    }

    /// A bar of 15 names over 14 spaces, macOS's order of them and WindowManager's bar disagreeing: no label is drawn,
    /// though the poll goes on counting the bar as shown, so the next poll without it hides the labels' windows. Pinned
    /// as it is.
    func testABarWithMoreNamesThanSpacesDrawsNoLabels() {
        let trace = harness(desktops: 14)
        trace.windowManagerShows([.names(15)], at: 10)
        trace.windowManagerShowsNoBar(at: 120)
        trace.wait(until: 170)
        assertTrace(trace)
    }
}
