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

    private var throwaway: ThrowawayDefaults!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        throwaway = ThrowawayDefaults(prefix: "WindowManagerTraceTests")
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

    /// Opened by the window server's event, as `open -a` and Ctrl+Up open it: tracking begins at it and the labels
    /// slide in with the names row on its spring, from 44pt above, released 18ms after the event; the reader's first
    /// bar, 4ms after it, gives them their places.
    func testAnOpenTheWindowServerAnnouncesSlidesTheLabelsInOnTheNamesSpring() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.wait(until: 560)
        assertTrace(trace)
    }

    /// The window server silent, as a hot corner's open may be, unfilmed: the poll after the bar shows starts
    /// tracking, nothing drawn for 30ms while its event may yet come, and with none to time the open from, the labels
    /// are drawn where the reader has the bar.
    func testThePollStartsTrackingAnOpenNoEventAnnounces() {
        let trace = harness(desktops: 15)
        trace.windowManagerShows([.names(15)], at: 70)
        trace.wait(until: 320)
        assertTrace(trace)
    }

    /// Ctrl+Up, WindowManager's Accessibility reporting the bar just before 1508, as it has by 0.5ms: the poll finds
    /// Mission Control open between the two, and the event 2ms after the poll is the open's, the labels sliding in on
    /// the spring from it.
    func testAnOpenThePollFindsJustBeforeItsEventSlidesInFromTheEvent() {
        let trace = harness(desktops: 15)
        trace.windowManagerShows([.names(15)], at: 102)
        trace.windowServerAnnounces(at: 105)
        trace.wait(until: 520)
        assertTrace(trace)
    }

    /// Escape from the names row: the reading that has the bar gone starts the close, replayed on its curve from
    /// about when the reader noticed, the close's event coming 2ms after WindowManager reported it, as in B0's probe,
    /// and opening nothing. The labels in the spaces' colours, as every trace here draws them unless it says, start
    /// it 20ms later than the native look does, ending as it does.
    func testAnEscapeFromTheNamesReplaysTheCloseAndItsEventOpensNothing() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.windowManagerShowsNoBar(at: 600)
        trace.windowServerAnnounces(at: 602)
        trace.wait(until: 950)
        XCTAssertTrue(trace.log.text.contains("[0.039+0.241 c0.251,0.010,0.238,1.025]"))
        XCTAssertFalse(trace.log.text.contains("[0.019+0.261"))
        assertTrace(trace)
    }

    /// That Escape in the native look: its close keeps WindowManager's timing.
    func testAnEscapeInTheNativeLookClosesOnWindowManagersTiming() {
        let trace = harness(desktops: 15)
        trace.system.grantedStyle = .nativeLook
        open(trace, onto: [.names(15)], at: 110)
        trace.windowManagerShowsNoBar(at: 600)
        trace.windowServerAnnounces(at: 602)
        trace.wait(until: 950)
        XCTAssertTrue(trace.log.text.contains("[0.019+0.261 c0.251,0.010,0.238,1.025]"))
        XCTAssertFalse(trace.log.text.contains("[0.039+0.241"))
        assertTrace(trace)
    }

    /// A click on a window in the spaces' colours: WindowManager announces the close 25ms after it and reports the bar
    /// gone 1ms later, and the close is replayed from the event, 20ms later than the native look's.
    func testAClickOnAWindowInTheSpacesColoursClosesTwentyMillisecondsLater() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.movePointer(to: offTheBar, at: 500)
        trace.click(at: 600)
        trace.windowServerAnnounces(at: 625)
        trace.windowManagerShowsNoBar(at: 626)
        trace.wait(until: 950)
        XCTAssertTrue(trace.log.text.contains("[0.039+0.241 c0.251,0.010,0.238,1.025]"))
        assertTrace(trace)
    }

    /// Ctrl+Up from the names row, its event coming just before WindowManager reports the bar gone: the close is
    /// replayed from the event, which is that report on the window server's clock.
    func testACloseIsReplayedFromItsEventWhereItCameAsTheBarWent() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.windowServerAnnounces(at: 607)
        trace.windowManagerShowsNoBar(at: 608)
        trace.wait(until: 950)
        assertTrace(trace)
    }

    /// Ctrl+Up from the names row, a second 1508 coming 85ms after the first, as Spaceman's own recording on 27 has
    /// one: it turns nothing back, and the close runs cleanly off the screen.
    func testAKeyboardClosesSecondEventLeavesTheCloseRunning() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.windowServerAnnounces(at: 602)
        trace.windowManagerShowsNoBar(at: 603)
        trace.windowServerAnnounces(at: 687)
        trace.wait(until: 950)
        assertTrace(trace)
    }

    /// The close's event 0.8s after the bar went, as a keyboard close's has come: still the close's, within a second
    /// of its start, it opens nothing; the next, a real open over a second after the close began, opens.
    func testAClosesEventComingLateOpensNothingAndTheNextOpens() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.windowManagerShowsNoBar(at: 600)
        trace.windowServerAnnounces(at: 1400)
        open(trace, onto: [.names(15)], at: 1660)
        trace.wait(until: 2000)
        assertTrace(trace)
    }

    /// Ctrl+Up again 100ms into a close from Escape, its own event long past: once WindowManager reports the bar back
    /// in, the close turns back on the open's spring from that event, from where the close had the labels then.
    func testAnOpenDuringACloseTurnsItBackOnTheOpensSpringFromItsEvent() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.windowManagerShowsNoBar(at: 600)
        trace.windowServerAnnounces(at: 602)
        open(trace, onto: [.names(15)], at: 704)
        trace.wait(until: 1150)
        assertTrace(trace)
    }

    /// Mission Control opened again 0.5s after a close began, its event taken for the close's: the poll finds it open
    /// 50ms on and replays the open from that event, the labels still above the screen.
    func testAnOpenTakenForTheClosesEventIsReplayedFromItOnceThePollFindsIt() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.windowManagerShowsNoBar(at: 600)
        open(trace, onto: [.names(15)], at: 1100)
        trace.wait(until: 1500)
        assertTrace(trace)
    }

    /// A stray 1508 starts a session: its open slides in from 44pt above, so nothing shows before the reader, 30ms
    /// on, still finds no bar, and the session ends as not Mission Control. Mission Control opened 200ms on has its
    /// event taken for that session's close, and the poll replays its open from it.
    func testAStrayEventsSessionShowsNothingAndTheOpenAfterIsReplayedFromItsEvent() {
        let trace = harness(desktops: 15)
        trace.windowServerAnnounces(at: 110)
        open(trace, onto: [.names(15)], at: 310)
        trace.wait(until: 760)
        assertTrace(trace)
    }

    /// The screens changing while tracked: the reset ends tracking, closes the labels' windows and puts them back,
    /// and forgets WindowManager, which the next poll asks for again, starting tracking afresh.
    func testAResetWhileTrackedEndsItAndTheNextPollTracksAfresh() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 10)
        trace.screensChanged(at: 400)
        trace.wait(until: 620)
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

    // MARK: Swipes

    /// What the fingers, WindowManager and the window server do in a swipe: the fingers down at `ms`, moving the bar
    /// at an even pace until they lift `lift` later, `progress` of the way, opening from closed or closing from open;
    /// the trackpad reporting 60 times a second, as swipe1's did, halfway between display frames; and `meanwhile`, at
    /// its times. Each is scripted off a frame's read, as the harness needs.
    private func swipe(
        _ trace: WindowManagerTraceHarness, opening: Bool, at ms: Double, lift: Double, progress: CGFloat,
        meanwhile: [(ms: Double, act: () -> Void)]
    ) {
        trace.fingersDown(at: ms)
        var moments = meanwhile
        for time in stride(from: ms + 8, to: ms + lift, by: 1000.0 / 60) {
            let done = progress * CGFloat((time - ms) / lift)
            moments.append((time, { trace.swipe(to: opening ? 1 - done : done, at: time) }))
        }
        let speed = Double(progress) / (lift / 1000)
        moments.append((ms + lift, {
            trace.lift(at: opening ? 1 - progress : progress, direction: opening ? -1 : 1,
                       velocity: opening ? -speed : speed, at: ms + lift)
        }))
        for moment in moments.sorted(by: { $0.ms < $1.ms }) { moment.act() }
    }

    /// swipe1's swipe 3, opening: WindowManager reports the names row 27ms in and announces it 36ms in, and the
    /// fingers lift 303ms in, a third of the way. Once WindowManager has the bar the labels follow the fingers 65ms
    /// behind, as the row does on screen, 72ms by the events' own times; once they lift, slowly, they finish on the
    /// spring, ω 25/s, released 7ms on, from where the row shows then, to rest.
    func testASwipeOpenFollowsTheFingers65msBehindAndFinishesOnTheSpring() {
        let trace = harness(desktops: 16)
        swipe(trace, opening: true, at: 100, lift: 303, progress: 0.337, meanwhile: [
            (127, { trace.windowManagerShows([.names(16)], at: 127) }),
            (136, { trace.windowServerAnnounces(at: 136) }),
        ])
        trace.wait(until: 900)
        assertTrace(trace)
    }

    /// b2-watch1's swipe 9, an open let go fast: WindowManager reports the names row 27ms in and announces it 33ms in,
    /// and the fingers lift 85ms in, 0.32 of the way, at 3.8 bar heights a second. The finish runs on the same spring
    /// as a slow open's, ω 25/s, from where the row shows as it is released, 7ms after the lift.
    func testAFastSwipeOpenFinishesOnTheSameSpringAsASlowOne() {
        let trace = harness(desktops: 16)
        swipe(trace, opening: true, at: 100, lift: 85, progress: 0.321, meanwhile: [
            (127, { trace.windowManagerShows([.names(16)], at: 127) }),
            (133, { trace.windowServerAnnounces(at: 133) }),
        ])
        trace.wait(until: 600)
        assertTrace(trace)
    }

    /// swipe1's swipe 4, closing from the names row: WindowManager has the bar gone 27ms in and announces it 36ms in;
    /// the labels follow the fingers 60ms behind, 67ms by the events' own times, and once they lift, 603ms in, 0.43 of
    /// the way, at 0.72 bar heights a second, finish off the screen on the spring, ω 26/s, released 15ms on. The window
    /// server's event 13ms after the lift is the close's: it opens nothing.
    func testASwipeCloseFollowsTheFingers60msBehindAndFinishesOffTheScreen() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 10)
        swipe(trace, opening: false, at: 700, lift: 603, progress: 0.432, meanwhile: [
            (727, { trace.windowManagerShowsNoBar(at: 727) }),
            (736, { trace.windowServerAnnounces(at: 736) }),
            (1316, { trace.windowServerAnnounces(at: 1316) }),
        ])
        trace.wait(until: 1800)
        assertTrace(trace)
    }

    /// A close from the names row: the fingers down at `ms`, its way known `decided` later, from when they move the bar
    /// at an even pace from 0.02 to `progress`, lifting `lift` after they went down at `speed` bar heights a second;
    /// the trackpad reporting 60 times a second; and `meanwhile`, at its times.
    private func slowClose(
        _ trace: WindowManagerTraceHarness, at ms: Double, decided: Double, lift: Double, progress: CGFloat,
        speed: Double, meanwhile: [(ms: Double, act: () -> Void)]
    ) {
        trace.fingersDown(at: ms)
        var moments = meanwhile
        for time in stride(from: ms + decided, to: ms + lift, by: 1000.0 / 60) {
            let done = 0.02 + (progress - 0.02) * CGFloat((time - ms - decided) / (lift - decided))
            moments.append((time, { trace.swipe(to: done, at: time) }))
        }
        moments.append((ms + lift, {
            trace.lift(at: progress, direction: speed < 0 ? -1 : 1, velocity: speed, at: ms + lift)
        }))
        for moment in moments.sorted(by: { $0.ms < $1.ms }) { moment.act() }
    }

    /// lee-clip-1400's slow close: WindowManager has the bar gone 60ms after the fingers go down and announces it 62ms
    /// after, but the fingers pass the swipe's threshold only 160ms in. Until then the labels stay at rest, closing
    /// nothing; then they follow the fingers, and once they lift, 590ms in, 0.36 of the way at 0.8 bar heights a
    /// second, finish off the screen.
    func testASlowCloseLeavesTheLabelsAtRestUntilItsWayIsKnown() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 10)
        slowClose(trace, at: 700, decided: 160, lift: 590, progress: 0.36, speed: 0.8, meanwhile: [
            (760, { trace.windowManagerShowsNoBar(at: 760) }),
            (762, { trace.windowServerAnnounces(at: 762) }),
            (1305, { trace.windowServerAnnounces(at: 1305) }),
        ])
        trace.wait(until: 1900)
        assertTrace(trace)
    }

    /// lee-clip-1400's close let go 0.02 of the way, still: WindowManager springs it back, having the bar gone 60ms
    /// in, announcing the lift 15 and 23ms after it and having the bar back 41ms after. The labels spring back to rest
    /// from the lift and close nothing.
    func testACloseLetGoStillSpringsBackAndClosesNothing() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 10)
        slowClose(trace, at: 700, decided: 160, lift: 590, progress: 0.02, speed: 0, meanwhile: [
            (760, { trace.windowManagerShowsNoBar(at: 760) }),
            (762, { trace.windowServerAnnounces(at: 762) }),
            (1305, { trace.windowServerAnnounces(at: 1305) }),
            (1313, { trace.windowServerAnnounces(at: 1313) }),
            (1331, { trace.windowManagerShows([.names(16)], at: 1331) }),
        ])
        trace.wait(until: 1900)
        assertTrace(trace)
    }

    /// lee-clip-1400's close let go 0.107 of the way at 0.35 bar heights a second: its way known 33ms in, WindowManager
    /// announcing it 77ms in and having the bar gone 80ms in; announcing the lift, 1142ms in, 15 and 23ms after it,
    /// and having the bar back 41ms after. The labels spring back to rest from where they are and close nothing.
    func testACloseLetGoSlowlySpringsBackAndClosesNothing() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 10)
        slowClose(trace, at: 700, decided: 33, lift: 1142, progress: 0.107, speed: 0.35, meanwhile: [
            (777, { trace.windowServerAnnounces(at: 777) }),
            (780, { trace.windowManagerShowsNoBar(at: 780) }),
            (1857, { trace.windowServerAnnounces(at: 1857) }),
            (1865, { trace.windowServerAnnounces(at: 1865) }),
            (1883, { trace.windowManagerShows([.names(16)], at: 1883) }),
        ])
        trace.wait(until: 2500)
        assertTrace(trace)
    }

    /// lee-clip-1400's close let go 0.103 of the way at 0.01 bar heights a second that closed: taken to spring back,
    /// but WindowManager announces the lift 13ms after it, as a close's, and has no bar 100ms after it. The labels
    /// spring back until that reading, then close on the swipe's finish timed from the lift, from where they were then.
    func testACloseTakenToSpringBackThatClosesFinishesFromTheLift() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 10)
        slowClose(trace, at: 700, decided: 33, lift: 1142, progress: 0.103, speed: 0.01, meanwhile: [
            (777, { trace.windowServerAnnounces(at: 777) }),
            (780, { trace.windowManagerShowsNoBar(at: 780) }),
            (1855, { trace.windowServerAnnounces(at: 1855) }),
        ])
        trace.wait(until: 2400)
        assertTrace(trace)
    }

    /// A close let go 0.21 of the way at 0.6 bar heights a second, faster than a spring back: it closes, the labels
    /// finishing off the screen, as lee-clip-1400's let go at 0.57 did.
    func testACloseLetGoAtSixTenthsOfABarASecondCloses() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 10)
        slowClose(trace, at: 700, decided: 33, lift: 402, progress: 0.21, speed: 0.6, meanwhile: [
            (777, { trace.windowServerAnnounces(at: 777) }),
            (780, { trace.windowManagerShowsNoBar(at: 780) }),
            (1115, { trace.windowServerAnnounces(at: 1115) }),
        ])
        trace.wait(until: 1700)
        assertTrace(trace)
    }

    /// b2-watch2's swipe 2, up with Mission Control open, which moves no bar: the fingers move past the threshold 19ms
    /// in; WindowManager reports the bar closed 66ms in and announces it 76ms in; the fingers lift 201ms in, 0.33 of
    /// the way; WindowManager reports the names row back 35ms after the lift and announces it 40ms after. The labels
    /// stay at rest throughout: no close, tracking never ends, and no session starts.
    func testASwipeUpWithMissionControlOpenLeavesTheLabelsAtRest() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 10)
        trace.fingersDown(at: 706)
        trace.swipeLeavesBar(at: 725)
        trace.windowManagerShowsNoBar(at: 772)
        trace.windowServerAnnounces(at: 782)
        trace.liftLeavingBar(at: 907)
        trace.windowManagerShows([.names(16)], at: 942)
        trace.windowServerAnnounces(at: 947)
        trace.wait(until: 1500)
        assertTrace(trace)
    }

    /// Ctrl+Up while a closing swipe finishes, 90ms after the lift, 77ms after its event: once WindowManager reports
    /// the bar back in, the finish turns back on the open's spring from Ctrl+Up's event, from where it had the labels.
    func testAnOpenDuringASwipeClosesFinishTurnsItBackOnTheOpensSpring() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 10)
        swipe(trace, opening: false, at: 700, lift: 603, progress: 0.432, meanwhile: [
            (727, { trace.windowManagerShowsNoBar(at: 727) }),
            (736, { trace.windowServerAnnounces(at: 736) }),
            (1316, { trace.windowServerAnnounces(at: 1316) }),
        ])
        open(trace, onto: [.names(16)], at: 1393)
        trace.wait(until: 1850)
        assertTrace(trace)
    }

    // MARK: A close WindowManager holds

    /// The owner's close at 439218.905: the fingers move the bar 0.136 of the way in 66ms, but WindowManager keeps it
    /// at rest, still reporting it there, so the labels never take the swipe. It reports the bar gone 35ms after the
    /// lift and announces the close 48ms after; it announces it again 171ms after and moves the row 71ms after that.
    /// The labels hold at rest from the bar gone, then close on the keyboard close from that second event.
    func testASwipeCloseWindowManagerNeverTookClosesFromItsSecondEvent() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 10)
        swipe(trace, opening: false, at: 700, lift: 66, progress: 0.136, meanwhile: [
            (802, { trace.windowManagerShowsNoBar(at: 802) }),
            (814, { trace.windowServerAnnounces(at: 814) }),
            (937, { trace.windowServerAnnounces(at: 937) }),
        ])
        trace.wait(until: 1400)
        assertTrace(trace)
    }

    /// The same close, announced only once: the labels hold at rest until 180ms after the lift, later than any second
    /// event seen, then close on the keyboard close from then.
    func testASwipeCloseWindowManagerNeverTookAndAnnouncesOnceClosesFromTheHoldsLatest() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 10)
        swipe(trace, opening: false, at: 700, lift: 66, progress: 0.136, meanwhile: [
            (802, { trace.windowManagerShowsNoBar(at: 802) }),
            (814, { trace.windowServerAnnounces(at: 814) }),
        ])
        trace.wait(until: 1400)
        assertTrace(trace)
    }

    /// That close announced once, the fingers down again 120ms after the lift, up, a swipe that moves no bar, the
    /// window server announcing it 51ms in. The labels hold, then follow the keyboard close from the hold's latest,
    /// 180ms after the lift: never at rest while the bar has gone, though the swipe runs on 200ms more. The swipe's own
    /// event replays nothing.
    func testASwipeDuringAnUntakenClosesHoldLeavesTheLabelsOnItsClose() throws {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 10)
        swipe(trace, opening: false, at: 700, lift: 66, progress: 0.136, meanwhile: [
            (802, { trace.windowManagerShowsNoBar(at: 802) }),
            (814, { trace.windowServerAnnounces(at: 814) }),
        ])
        trace.fingersDown(at: 886)
        trace.swipeLeavesBar(at: 905)
        trace.windowServerAnnounces(at: 937)
        trace.liftLeavingBar(at: 1146)
        trace.wait(until: 1700)
        assertTrace(trace)

        let lift = trace.start + 0.766
        let latest = lift + WindowManagerMotion.closeHold.latest
        let close = TimedSlide(timing: WindowManagerMotion.close, reference: latest, from: 0, to: 1)
        let held = trace.placedByFrame.filter { $0.time > lift + 0.05 && $0.time < close.reference }
        XCTAssertFalse(held.isEmpty)
        XCTAssertTrue(held.allSatisfy { $0.retraction == 0 }, "held at rest")
        let closing = trace.placedByFrame.filter { $0.time > close.reference }
        XCTAssertGreaterThan(closing.count, 30)
        for frame in closing {
            XCTAssertEqual(frame.retraction, close.retraction(at: frame.time), accuracy: 0.001,
                           "on the close at \(frame.time - trace.start)s, never frozen at rest")
        }
    }

    // MARK: A close watched for its start

    /// WindowManager's main thread as one of close3's closes had it: each burst's start, in ms from the close's
    /// 1508, which comes `event` ms into `trace`, and its CPU in ms (`Fixtures/CloseStart/close3.json`).
    private func mainThread(_ trace: WindowManagerTraceHarness, _ bursts: [(Double, Double)], event: Double) {
        trace.windowManagersMainThread(bursts: bursts.map { (event + $0.0, $0.1) })
    }

    /// Checks a key's or a click's close watched for its start, announced `event` ms into `trace`: the labels at rest
    /// in every frame until the one reaching the screen `letGo` ms in, then, from that one on, where the watched close
    /// timed from the event has the row, until it is gone.
    private func assertHeldThenLetGo(
        _ trace: WindowManagerTraceHarness, event: Double, letGo: Double, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let close = TimedSlide(
            timing: WindowManagerMotion.watchedClose.close, reference: trace.start + event / 1000, from: 0, to: 1)
        let letGoAt = trace.start + letGo / 1000
        let held = trace.placedByFrame.filter { $0.time > close.reference && $0.time < letGoAt - 0.001 }
        XCTAssertGreaterThan(held.count, 2, file: file, line: line)
        XCTAssertTrue(held.allSatisfy { $0.retraction == 0 }, "held at rest", file: file, line: line)
        let going = trace.placedByFrame.filter { $0.time > letGoAt - 0.001 }
        XCTAssertGreaterThan(going.count, 5, file: file, line: line)
        XCTAssertEqual(going.first?.time ?? 0, letGoAt, accuracy: 0.0005, "the first frame let go", file: file,
                       line: line)
        XCTAssertGreaterThan(going.first?.retraction ?? 0, 0, "moving from the first frame let go", file: file,
                             line: line)
        for frame in going {
            XCTAssertEqual(frame.retraction, close.retraction(at: frame.time), accuracy: 0.001,
                           "on the close at \(frame.time - trace.start)s", file: file, line: line)
        }
    }

    /// close3's key close 3, a stall, in the native look: Ctrl+Up's event 605ms in, WindowManager reporting the bar
    /// gone 1ms later. Its main thread set the close up from 26ms before the event, and did the row's first frame's
    /// work 82ms after it, as the row jumped 22pt onto its curve. The watch begins at the event, and the labels hold
    /// at rest from the reading without the bar. The watch knows the 1.4ms burst is over once the thread has rested
    /// 5ms, 693ms in, and the next frame, reaching the screen 717ms in, lets the labels go where the close timed from
    /// the event has the row, 5ms on over 261ms, and on with it.
    func testAKeyboardCloseHoldsUntilWindowManagersMainThreadStartsTheRow() {
        let trace = harness(desktops: 15)
        trace.system.grantedStyle = .nativeLook
        mainThread(trace, [(-26.3, 37.85), (81.6, 1.39), (99.2, 1.34), (115.9, 2.73), (148.9, 1.34), (165.3, 1.33),
                           (182.6, 1.32), (199.0, 1.32)], event: 605)
        open(trace, onto: [.names(15)], at: 110)
        trace.windowServerAnnounces(at: 605)
        trace.windowManagerShowsNoBar(at: 606)
        trace.wait(until: 950)
        XCTAssertTrue(trace.log.text.contains("[0.005+0.261 c0.251,0.010,0.238,1.025]"))
        assertTrace(trace)
        assertHeldThenLetGo(trace, event: 605, letGo: 716.667)
    }

    /// close3's key close 1, a stall its main thread stays busy through, in the native look: 55ms of CPU from 38ms
    /// after the event, through the row's first moved frame 92ms in, then 45ms more from 124ms. No burst is the row's,
    /// and the frame reaching the screen at the cap, 100ms after the event, or the first after it, lets the labels go
    /// onto the close timed from the event. A second event 60ms after the first, as a keyboard close can announce,
    /// lets nothing go.
    func testAKeyboardCloseWhoseMainThreadStaysBusyIsLetGoAtTheCap() {
        let trace = harness(desktops: 15)
        trace.system.grantedStyle = .nativeLook
        mainThread(trace, [(37.6, 54.99), (124.1, 45.29)], event: 605)
        open(trace, onto: [.names(15)], at: 110)
        trace.windowServerAnnounces(at: 605)
        trace.windowManagerShowsNoBar(at: 606)
        trace.windowServerAnnounces(at: 665)
        trace.wait(until: 950)
        assertTrace(trace)
        assertHeldThenLetGo(trace, event: 605, letGo: 716.667)
    }

    /// close3's click 6 in the spaces' colours: a click on a window 25ms before the event, at 605ms, WindowManager
    /// reporting the bar gone 1ms after it. The row's first frame's burst comes 27ms after the event, a frame before
    /// the row moves, and the watch knows it 34ms after; the frame reaching the screen 667ms in lets the labels go
    /// onto the close timed from the event, the native look's, not the colours' later one.
    func testAClickCloseInTheSpacesColoursHoldsUntilItsStart() {
        let trace = harness(desktops: 15)
        mainThread(trace, [(-23.0, 31.68), (27.0, 1.28), (43.0, 1.33), (60.5, 2.69), (93.7, 1.38), (110.7, 1.31),
                           (125.7, 1.45), (144.2, 1.33), (161.1, 1.97), (177.6, 2.84), (191.4, 8.08)], event: 605)
        open(trace, onto: [.names(15)], at: 110)
        trace.movePointer(to: offTheBar, at: 500)
        trace.click(at: 580)
        trace.windowServerAnnounces(at: 605)
        trace.windowManagerShowsNoBar(at: 606)
        trace.wait(until: 950)
        XCTAssertTrue(trace.log.text.contains("[0.005+0.261 c0.251,0.010,0.238,1.025]"))
        XCTAssertFalse(trace.log.text.contains("[0.039+0.241"))
        assertTrace(trace)
        assertHeldThenLetGo(trace, event: 605, letGo: 666.667)
    }

    /// An event 540ms in with the names row at rest that isn't a close (invented), a small burst of the main thread's
    /// 15ms on firing its watch, then close3's key close 3 from 605ms, 65ms later. That close's own event starts a
    /// fresh watch, so it holds until its own row's first frame, as it would alone, and isn't let go by the stray
    /// event's burst.
    func testAStrayEventsWatchLetsNoLaterCloseGo() {
        let trace = harness(desktops: 15)
        trace.windowManagersMainThread(bursts: [(555, 1.4)] + [
            (-26.3, 37.85), (81.6, 1.39), (99.2, 1.34), (115.9, 2.73), (148.9, 1.34), (165.3, 1.33), (182.6, 1.32),
        ].map { (605 + $0.0, $0.1) })
        open(trace, onto: [.names(15)], at: 110)
        trace.windowServerAnnounces(at: 540)
        trace.windowServerAnnounces(at: 605)
        trace.windowManagerShowsNoBar(at: 606)
        trace.wait(until: 950)
        XCTAssertTrue(trace.log.text.contains("the watch sees the close start at 0.5560"))
        assertTrace(trace)
        assertHeldThenLetGo(trace, event: 605, letGo: 716.667)
    }

    /// A close the reader reports a frame after its event, as when WindowManager, busy setting the close up, answers
    /// the read asked just before its 1508 only after it, with the bar still in: busy until 612ms, the event 605ms
    /// in, the bar gone at 613ms and each read answered 6ms after it is asked from then (invented). The reader has the
    /// bar gone only at the read answered 623ms in, so the close is reported between that read and the one before,
    /// 617ms in. The hold carries on the watch begun at the event and is timed from it: with close3's key close 1,
    /// its main thread busy throughout, it is let go at the cap 100ms after the event, onto the close timed from it.
    func testACloseReportedAfterItsEventIsTimedFromTheEvent() {
        let trace = harness(desktops: 15)
        mainThread(trace, [(37.6, 54.99), (124.1, 45.29)], event: 605)
        open(trace, onto: [.names(15)], at: 110)
        trace.wait(until: 590)
        trace.step("window manager busy until 0.6120") { trace.windowManager.busy(until: trace.start + 0.612) }
        trace.windowServerAnnounces(at: 605)
        trace.wait(until: 613)
        trace.step("window manager answers in 6ms, and shows no bar") {
            trace.windowManager.answer(after: 0.006)
            trace.windowManager.show { $0.bars = [] }
        }
        trace.wait(until: 950)
        XCTAssertEqual(trace.log.text.components(separatedBy: "watches process").count, 2, "one watch, from the event")
        assertTrace(trace)
        assertHeldThenLetGo(trace, event: 605, letGo: 716.667)
    }

    // MARK: The thumbnails

    /// Each frame `trace` rendered, its time in ms from the trace's start as it reaches the screen, with where it drew
    /// each label, by key; none for a frame that hid the windows.
    private func drawnPlaces(_ trace: WindowManagerTraceHarness) -> [(ms: Double, places: [String: CGPoint])] {
        trace.drawnByFrame.compactMap { frame in
            let words = frame.split(separator: " ").map(String.init).filter { $0 != "drawn" }
            guard let time = words.first.flatMap(Double.init), !words.contains("hide") else { return nil }
            var places: [String: CGPoint] = [:]
            for key in stride(from: 1, to: words.count - 1, by: 2) {
                let xy = words[key + 1].split(separator: ",").compactMap { Double($0) }
                places[words[key]] = CGPoint(x: xy[0], y: xy[1])
            }
            return ((time - trace.start) * 1000, places)
        }
    }

    /// At 15 the pointer enters the names at x 1280, Mission Control at rest, and WindowManager reports the thumbnails
    /// 41ms later, as in r1's grow there. The labels stay on the names until that reading and are drawn empty from it
    /// until 420ms after the pointer entered. Then they show where section 2's fits have the captions then, timed from
    /// the pointer: across, 105ms on, over 544ms, on (0.160, 1.089, 0.493, 0.980); down from 11pt above the names,
    /// where the captions jump, 105ms on, over 628ms, on (0.143, 1.033, 0.301, 0.992); half a frame early, as every
    /// replay's frames are. They ride the rest of the way under every thumbnail, never faded.
    func testAGrowAtFifteenIsHiddenUntil420msAfterTheEntryThenRidesTheCaptionsToTheThumbnails() throws {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.movePointer(to: intoTheNames(at: 1280), at: 600)
        trace.windowManagerShows([.thumbnails(15)], at: 641)
        trace.wait(until: 1500)

        let frames = drawnPlaces(trace)
        let names = try XCTUnwrap(frames.last { $0.ms < 600 }?.places)
        let grown = try XCTUnwrap(frames.last?.places)
        XCTAssertEqual(names.count, 15)
        XCTAssertEqual(Set(grown.keys), Set(names.keys))
        let hidden = frames.filter { $0.ms > 660 && $0.places.isEmpty }
        let shown = try XCTUnwrap(frames.first { $0.ms > 660 && !$0.places.isEmpty })
        XCTAssertGreaterThan(hidden.count, 20)
        XCTAssertTrue(hidden.allSatisfy { $0.ms < 1020 }, "drawn empty only until 420ms after the entry")
        XCTAssertEqual(shown.ms, 1020, accuracy: 1000.0 / 60, "drawn again at 420ms after the entry")
        XCTAssertGreaterThanOrEqual(shown.ms, 1020)

        let across = MotionTiming(delay: 0.105, duration: 0.544, curve: CubicBezier(0.160, 1.089, 0.493, 0.980))
        let down = MotionTiming(delay: 0.105, duration: 0.628, curve: CubicBezier(0.143, 1.033, 0.301, 0.992))
        let ridden = (shown.ms + 1000.0 / 120 - 600) / 1000
        let leftAcross = 1 - across.progress(at: ridden, from: 0), leftDown = 1 - down.progress(at: ridden, from: 0)
        XCTAssertGreaterThan(leftDown, 0.01, "still riding")
        for (key, end) in grown {
            let start = try XCTUnwrap(names[key])
            let place = try XCTUnwrap(shown.places[key])
            XCTAssertEqual(place.x, end.x + (start.x - end.x) * leftAcross, accuracy: 0.01, key)
            XCTAssertEqual(place.y, end.y + (start.y - 11 - end.y) * leftDown, accuracy: 0.01, key)
        }
        let riding = frames.filter { $0.ms >= shown.ms && $0.ms < 600 + 733 }
        XCTAssertTrue(riding.allSatisfy { $0.places.count == 15 }, "every label rides, none cut")
        XCTAssertTrue(frames.filter { $0.ms >= 600 + 733 + 1000.0 / 60 }.allSatisfy { $0.places == grown })
        assertTrace(trace)
    }

    /// Mission Control opened with the pointer already in the names' band, at the screen's top, as a hot corner or
    /// Ctrl+Up with the pointer on the menu bar opens it: the bar's first reading has it grown already, the pointer's
    /// entry unknown, so the grow is hidden whole from that reading, for 670ms, and the labels wait for the captions to
    /// ride down under the thumbnails, riding nothing (invented: the open of a bar grown at once is unfilmed).
    func testABarFirstSeenGrownIsHiddenForTheGrow() {
        let trace = harness(desktops: 15)
        trace.movePointer(to: CGPoint(x: 1280, y: 0), at: 50)
        open(trace, onto: [.thumbnails(15)], at: 110)
        trace.wait(until: 900)
        XCTAssertFalse(trace.log.text.contains(" move "), "no label rides the grow")
        assertTrace(trace)
    }

    /// The same, timed: a bar that doesn't magnify, seen grown with no entry known, waits the whole 670ms from the
    /// reading that shows its thumbnails, 114ms in, as 15's captions settle 650-700ms after the pointer.
    func testABarThatDoesntMagnifyFirstSeenGrownWaits670ms() throws {
        let trace = harness(desktops: 15)
        trace.movePointer(to: CGPoint(x: 1280, y: 0), at: 50)
        open(trace, onto: [.thumbnails(15)], at: 110)
        trace.wait(until: 1500)
        let shown = try XCTUnwrap(drawnPlaces(trace).first { !$0.places.isEmpty })
        XCTAssertEqual(shown.ms, 114 + 670, accuracy: 1000.0 / 60)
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

    /// At 16, the thumbnails grown as the probe read them, the pointer sweeps the pictures' row across the gap between
    /// Desktop 7's and 8's pictures, 1087.7 to 1114.5: Desktop 7's label stays out to its frame's edge at 1099, none
    /// shows in the sliver to Desktop 8's at 1101, and Desktop 8's shows from there, before its picture, as the person
    /// sees macOS caption them. Above the pictures, at the film's y 15, the gap shows none.
    func testASweepAcrossAGapAtSixteenChangesTheLabelAtTheFramesEdge() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 110)
        trace.movePointer(to: intoTheNames(at: WindowManagerBar.probePointer.x), at: 500)
        trace.windowManagerShows([.thumbnails(16)], at: 527)
        trace.wait(until: 1300)
        let sweep: [(x: CGFloat, y: CGFloat, shown: Set<String>)] = [
            (1088, 78, ["107"]), (1098.5, 78, ["107"]), (1100, 78, []), (1101.5, 78, ["108"]), (1114, 78, ["108"]),
            (1101.5, 15, []), (1115, 15, ["108"]),
        ]
        for (step, point) in sweep.enumerated() {
            trace.movePointer(to: CGPoint(x: point.x, y: point.y), at: 1300 + Double(step) * 100)
        }
        trace.wait(until: 1300 + Double(sweep.count) * 100)

        let frames = drawnPlaces(trace)
        for (step, point) in sweep.enumerated() {
            let last = frames.last { $0.ms < 1300 + Double(step + 1) * 100 }
            XCTAssertEqual(last.map { Set($0.places.keys) }, point.shown, "x \(point.x), y \(point.y)")
        }
        assertTrace(trace)
    }

    /// At 16, entered with Mission Control at rest and the bar not yet learned to magnify: WindowManager reports the
    /// thumbnails magnified under the pointer, whose captions' ride is unfitted, so the grow is hidden whole, for 550ms
    /// from the reading that shows them, every picture in its place by then; then only the hovered picture's label
    /// shows.
    func testAGrowAtSixteenEnteredAtRestIsHiddenWhole() {
        let trace = harness(desktops: 16)
        open(trace, onto: [.names(16)], at: 110)
        trace.movePointer(to: intoTheNames(at: WindowManagerBar.hoverPointer.x), at: 600)
        trace.windowManagerShows([.thumbnails(16, hovering: 9)], at: 627)
        trace.wait(until: 1500)

        let frames = drawnPlaces(trace).filter { $0.ms > 650 }
        let shown = frames.first { !$0.places.isEmpty }
        XCTAssertEqual(shown?.ms ?? 0, 627 + 550, accuracy: 1000.0 / 60, "hidden for 550ms from the reading")
        XCTAssertEqual(shown.map { Set($0.places.keys) }, ["110"])
        XCTAssertFalse(trace.log.text.contains(" move "), "no label rides the grow")
    }

    /// At 16 with a second display of one desktop, as on the owner's Mac: the main display's magnifying grow hides its
    /// own labels alone, for 550ms from the reading. The other display's bar stays names, and its label is drawn
    /// throughout, never back later than the main display's.
    func testAMagnifyingGrowLeavesTheOtherDisplaysLabelShowing() throws {
        let trace = WindowManagerTraceHarness(
            defaults: defaults, desktops: 16, screens: [FakeSystem.screen, FakeSystem.builtIn], otherDesktops: 1)
        let other = WindowManagerBar.names(1, on: FakeSystem.builtIn)
        open(trace, onto: [other, .names(16)], at: 110)
        trace.movePointer(to: intoTheNames(at: WindowManagerBar.hoverPointer.x), at: 600)
        trace.windowManagerShows([other, .thumbnails(16, hovering: 9)], at: 627)
        trace.wait(until: 1500)

        let frames = drawnPlaces(trace).filter { $0.ms > 550 }
        XCTAssertGreaterThan(frames.count, 50)
        XCTAssertTrue(frames.allSatisfy { $0.places["201"] != nil }, "the other display's label drawn throughout")
        let main = frames.filter { $0.ms > 650 && $0.places.keys.contains { $0.hasPrefix("1") } }
        XCTAssertEqual(main.first?.ms ?? 0, 627 + 550, accuracy: 1000.0 / 60, "the main display's back after 550ms")
    }

    /// At 15, entered at x 600: the thumbnails grow off centre, 456 right of their rest, and once the pointer leaves
    /// the band WindowManager reports them centred 23ms later. The labels slide back from where they were with them,
    /// as section 5 has it: 35ms after that reading, over 631ms, on (0.358, 0.967, 0.159, 0.994).
    func testAShiftAtFifteenIsReplayedFromTheReadingThatShowsTheThumbnailsCentred() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.movePointer(to: intoTheNames(at: 600), at: 500)
        trace.windowManagerShows([.thumbnails(15, dx: 456)], at: 528)
        trace.movePointer(to: CGPoint(x: 600, y: 300), at: 1300)
        trace.windowManagerShows([.thumbnails(15)], at: 1323)
        trace.wait(until: 2100)
        assertTrace(trace)
    }

    /// How far `key`'s label moved across from each frame drawing it to the next drawing it, in `frames`.
    private func steps(of key: String, in frames: [(ms: Double, places: [String: CGPoint])]) -> [CGFloat] {
        let xs = frames.compactMap { $0.places[key]?.x }
        return zip(xs, xs.dropFirst()).map { $1 - $0 }
    }

    /// At 15, entered at x 600, Mission Control at rest: the strip grows off centre, 456 right of its rest, and the
    /// pointer leaves the band `leaveMs` after it entered, before the grow is over, WindowManager reporting the strip
    /// centred 23ms later.
    private func leaveMidGrow(after leaveMs: Double) -> WindowManagerTraceHarness {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.movePointer(to: intoTheNames(at: 600), at: 600)
        trace.windowManagerShows([.thumbnails(15, dx: 456)], at: 628)
        trace.movePointer(to: CGPoint(x: 600, y: 300), at: 600 + leaveMs)
        trace.windowManagerShows([.thumbnails(15)], at: 600 + leaveMs + 23)
        trace.wait(until: 2000)
        return trace
    }

    /// The pointer leaving 500ms into the grow, the labels riding it: the report of the strip centred starts the slide
    /// back's replay over the grow, which keeps its course. The labels never jump to the centre: they ride on, carried
    /// back with the strip, and end under the centred thumbnails.
    func testLeavingAnOffCentreStripMidGrowSlidesTheRidingLabelsBack() throws {
        let trace = leaveMidGrow(after: 500)

        let frames = drawnPlaces(trace).filter { $0.ms > 900 }
        let moves = steps(of: "101", in: frames)
        XCTAssertGreaterThan(moves.count, 50)
        XCTAssertTrue(moves.allSatisfy { abs($0) <= 40 }, "never jumping: \(moves)")
        XCTAssertEqual(try XCTUnwrap(frames.last?.places["101"]).x, 143.25, accuracy: 0.01)
        XCTAssertTrue(trace.log.text.contains("shift 456.00"), "the slide back replayed")
        assertTrace(trace)
    }

    /// The pointer leaving 300ms into the grow, before the labels show: from 420ms after the entry they show where the
    /// grow and the slide back under way have them, and ride on to the centre, never jumping.
    func testLeavingAnOffCentreStripBeforeTheGrowShowsDrawsTheLabelsSlidingBack() throws {
        let trace = leaveMidGrow(after: 300)

        let frames = drawnPlaces(trace).filter { $0.ms > 700 }
        let shown = try XCTUnwrap(frames.first { $0.places["101"] != nil })
        XCTAssertGreaterThanOrEqual(shown.ms, 1020)
        XCTAssertGreaterThan(try XCTUnwrap(shown.places["101"]).x, 143.25 + 100, "still sliding back")
        let moves = steps(of: "101", in: frames)
        XCTAssertTrue(moves.allSatisfy { abs($0) <= 40 }, "never jumping: \(moves)")
        XCTAssertEqual(try XCTUnwrap(frames.last?.places["101"]).x, 143.25, accuracy: 0.01)
    }

    /// A second 2560-point display beside the main one, their tops level.
    private let beside = ScreenInfo(
        frame: CGRect(x: 2560, y: 0, width: 2560, height: 1440), displayID: 3, uuid: "FAKE-BESIDE", scale: 2)

    /// Two displays side by side, 15 desktops on each: the pointer enters the main display's names and, its grow
    /// running, slides along the top into the other's, which grows too, with no entry of its own known. The grow
    /// running goes on; the other's is hidden whole, for 670ms from the reading that shows it, and its labels never
    /// jump to its thumbnails while its captions ride.
    func testAGrowOnTheOtherDisplayWhileOneRunsIsHiddenWhole() throws {
        let trace = WindowManagerTraceHarness(
            defaults: defaults, desktops: 15, screens: [FakeSystem.screen, beside], otherDesktops: 15)
        let other = WindowManagerBar.names(15, on: beside)
        open(trace, onto: [.names(15), other], at: 110)
        trace.movePointer(to: intoTheNames(at: 1280), at: 600)
        trace.windowManagerShows([.thumbnails(15), other], at: 641)
        trace.movePointer(to: intoTheNames(at: 2560 + 1280), at: 800)
        trace.windowManagerShows([.thumbnails(15), .thumbnails(15, on: beside)], at: 841)
        trace.wait(until: 1700)

        let frames = drawnPlaces(trace)
        let others = { (frame: (ms: Double, places: [String: CGPoint])) in
            frame.places.keys.filter { $0.hasPrefix("2") }
        }
        let onNames = try XCTUnwrap(frames.last { $0.ms < 841 }.map(others))
        XCTAssertEqual(onNames.count, 15)
        let hidden = frames.filter { $0.ms > 870 && $0.ms < 841 + 670 - 1000.0 / 60 }
        XCTAssertGreaterThan(hidden.count, 30)
        XCTAssertTrue(hidden.allSatisfy { others($0).isEmpty }, "the other display's labels hidden")
        XCTAssertEqual(frames.last.map(others)?.count, 15, "drawn again once its grow is over")
        let main = frames.filter { $0.ms > 1020 && $0.ms < 1300 }
        XCTAssertTrue(main.allSatisfy { $0.places["101"] != nil }, "the main display's grow rides on")
    }

    /// An entry in the open spring's settled tail, the names within half a point of rest as the screen shows them, is
    /// timed as from rest: the grow rides from 420ms after it.
    func testAGrowEnteredAsTheOpenSettlesRides() throws {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.movePointer(to: intoTheNames(at: 1280), at: 450)
        trace.windowManagerShows([.thumbnails(15)], at: 491)
        trace.wait(until: 1300)

        XCTAssertTrue(trace.log.text.contains(" move "), "the labels ride the grow")
        let shown = try XCTUnwrap(drawnPlaces(trace).first { $0.ms > 520 && !$0.places.isEmpty })
        XCTAssertEqual(shown.ms, 870, accuracy: 1000.0 / 60)
    }

    /// An entry mid-open, the names still dropping in: Accessibility switches 184-195ms after the pointer there, an
    /// unfitted grow, so it is hidden whole, for 670ms from the reading that shows the thumbnails.
    func testAGrowEnteredMidOpenIsHiddenWhole() throws {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.movePointer(to: intoTheNames(at: 1280), at: 250)
        trace.windowManagerShows([.thumbnails(15)], at: 440)
        trace.wait(until: 1300)

        XCTAssertFalse(trace.log.text.contains(" move "), "no label rides the grow")
        let shown = try XCTUnwrap(drawnPlaces(trace).first { $0.ms > 470 && !$0.places.isEmpty })
        XCTAssertGreaterThanOrEqual(shown.ms, 440 + 670 - 1000.0 / 60)
    }

    /// When the pointer leaves the band, 1900ms in.
    private let leftTheBand: Double = 1900

    /// Two displays, WindowManager listing first the second's bar, a single desktop, then the main display's 15, as on
    /// the owner's Mac in thumbs1. The pointer enters the main display's names at x `entry`, Mission Control at rest,
    /// WindowManager reporting the thumbnails `dx` right of their rest `switchMs` later; it rests on the picture under
    /// it, long enough for the bar to be learned not to magnify, then leaves the band, and WindowManager reports them
    /// centred 23ms later, as in section 5.
    private func leaveAfterAGrowOnTwoDisplays(
        entry: CGFloat, dx: CGFloat, switchMs: Double
    ) -> WindowManagerTraceHarness {
        let trace = WindowManagerTraceHarness(
            defaults: defaults, desktops: 15, screens: [FakeSystem.screen, FakeSystem.builtIn], otherDesktops: 1)
        let other = WindowManagerBar.names(1, on: FakeSystem.builtIn)
        open(trace, onto: [other, .names(15)], at: 110)
        trace.movePointer(to: intoTheNames(at: entry), at: 600)
        trace.windowManagerShows([other, .thumbnails(15, dx: dx)], at: 600 + switchMs)
        trace.movePointer(to: CGPoint(x: entry, y: 78), at: 1400)
        trace.movePointer(to: CGPoint(x: entry, y: 300), at: leftTheBand)
        trace.windowManagerShows([other, .thumbnails(15)], at: leftTheBand + 23)
        trace.wait(until: leftTheBand + 800)
        return trace
    }

    /// Entered at x 600 with the second display's bar listed first: the main display's thumbnails, learned not to
    /// magnify and so not followed one by one, are seen to slide back in the first reading after WindowManager reports
    /// them centred, the main bar told against the main bar, and the labels slide back with them on section 5's
    /// replay from where they were, never jumping; the other display's label stays.
    func testWithTwoDisplaysAnOffCentreSlideBackIsNoticedAndReplayed() throws {
        let trace = leaveAfterAGrowOnTwoDisplays(entry: 600, dx: 456, switchMs: 28)

        XCTAssertTrue(trace.log.text.contains("following no thumbnails"), "learned not to magnify")
        XCTAssertTrue(trace.log.text.contains("window manager moves the layout -456.0"), "followed as it slid")
        let frames = drawnPlaces(trace).filter { $0.ms > leftTheBand - 100 }
        let before = try XCTUnwrap(frames.first?.places), after = try XCTUnwrap(frames.last?.places)
        let mail = try XCTUnwrap(before["101"]), notes = try XCTUnwrap(before["201"])
        XCTAssertEqual(try XCTUnwrap(after["101"]).x, mail.x - 456, accuracy: 0.01)
        XCTAssertEqual(after["201"], notes)
        let xs = frames.compactMap { $0.places["101"]?.x }
        XCTAssertEqual(xs.count, frames.count, "drawn every frame")
        let steps = zip(xs, xs.dropFirst()).map { $1 - $0 }
        XCTAssertTrue(steps.allSatisfy { $0 <= 0.01 && $0 > -40 }, "slides back, never jumping: \(steps)")
        let replayed = frames.filter { $0.ms < leftTheBand + 23 + 35 + 631 && $0.places["101"]?.x ?? 0 < mail.x }
        XCTAssertGreaterThan(replayed.count, 30, "over the slide's 631ms")
        assertTrace(trace)
    }

    /// Entered at x 1280, the thumbnails grow centred, and leaving the band changes nothing: WindowManager reports
    /// them where they were, and every label stays put, on either display.
    func testWithTwoDisplaysACentredLeaveChangesNothing() throws {
        let trace = leaveAfterAGrowOnTwoDisplays(entry: 1280, dx: 0, switchMs: 41)

        let frames = drawnPlaces(trace).filter { $0.ms > leftTheBand - 100 }
        let before = try XCTUnwrap(frames.first?.places)
        XCTAssertEqual(before.count, 16)
        XCTAssertTrue(frames.allSatisfy { $0.places == before })
        let left = try XCTUnwrap(trace.log.text.range(of: "pointer to 1280,300"))
        let after = trace.log.text[left.upperBound...]
        XCTAssertFalse(after.contains("moves the layout"))
        XCTAssertFalse(after.contains("shift "))
        XCTAssertFalse(after.contains("held"))
    }
}
