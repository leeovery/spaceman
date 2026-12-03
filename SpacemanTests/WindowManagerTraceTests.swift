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
    /// slide in with the names row on its spring, from 44pt above, released 10ms after the event; the reader's first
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
    /// and opening nothing.
    func testAnEscapeFromTheNamesReplaysTheCloseAndItsEventOpensNothing() {
        let trace = harness(desktops: 15)
        open(trace, onto: [.names(15)], at: 110)
        trace.windowManagerShowsNoBar(at: 600)
        trace.windowServerAnnounces(at: 602)
        trace.wait(until: 950)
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
    /// fingers lift 303ms in, a third of the way. Once WindowManager has the bar the labels follow the fingers 44ms
    /// behind, as the row does on screen, 51ms by the events' own times; once they lift, slowly, they finish on the
    /// spring, ω 24.25/s, released 7ms on, from where the row shows then, to rest.
    func testASwipeOpenFollowsTheFingers44msBehindAndFinishesOnTheSpring() {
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
    /// as a slow open's, ω 24.25/s, from where the row shows as it is released, 7ms after the lift.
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
    /// the way, finish off the screen on the spring, ω 24/s, released 7ms on. The window server's event 13ms after
    /// the lift is the close's: it opens nothing.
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

    // MARK: The watch on the bar

    /// The display's refreshes from `from` to `to`, in ms: the frames the harness draws reach the screen then.
    private func refreshes(from: Double, to: Double, hz: Double = 60) -> [Double] {
        let frame = 1000 / hz
        return stride(from: (from / frame).rounded(.up), through: to / frame, by: 1).map { $0 * frame }
    }

    /// The screen showing the names row at `offset(ms)` points from rest at each refresh from `from` to `to`, nil
    /// where it can't be read, each sighting handed on `late` ms after it showed: 4, about the films' delivery, unless
    /// given.
    private func sightings(
        _ trace: WindowManagerTraceHarness, from: Double, to: Double, late: Double = 4, hz: Double = 60,
        _ offset: @escaping (Double) -> CGFloat?
    ) -> [(ms: Double, act: () -> Void)] {
        refreshes(from: from, to: to, hz: hz).map { shown in
            let frame = trace.screenSends(offset(shown), shownAt: shown, at: shown + late)
            return (shown + late, { trace.screenShows(frame) })
        }
    }

    /// Runs `moments` in the order of their times.
    private func run(_ moments: [(ms: Double, act: () -> Void)]) {
        for moment in moments.sorted(by: { $0.ms < $1.ms }) { moment.act() }
    }

    /// Where the screen shows the names row at `shown`, in points from rest, as `timing` brings it in from `start` of
    /// its 44pt travel, released at `ms`; nil while it is over 40pt up, its captions gone and too little band showing.
    private func comingIn(on timing: MotionTiming, from start: CGFloat = 1, at ms: Double, shown: Double) -> CGFloat? {
        let offset = -44 * start * (1 - timing.progress(at: shown / 1000, from: ms / 1000))
        return offset < -40 ? nil : offset
    }

    /// `screen`, but showing at the refresh `repeated` what it showed the refresh before, as WindowManager drawing a
    /// frame twice.
    private func repeating(_ repeated: Double, of screen: @escaping (Double) -> CGFloat?) -> (Double) -> CGFloat? {
        { shown in screen(abs(shown - repeated) < 1 ? shown - 1000.0 / 60 : shown) }
    }

    /// `screen` running `ms` behind: showing at each refresh what it would have shown `ms` before.
    private func trailing(by ms: Double) -> (@escaping (Double) -> CGFloat?) -> (Double) -> CGFloat? {
        { screen in { shown in screen(shown - ms) } }
    }

    /// Where `trace`'s model had the names row at each frame's time, in points from rest, between the frames either
    /// side, `ms` into the trace; nil before its first frame.
    private func modelled(_ trace: WindowManagerTraceHarness) -> (Double) -> CGFloat? {
        let placed = trace.placedByFrame
        return { ms in
            let time = trace.start + ms / 1000
            guard let next = placed.firstIndex(where: { $0.time >= time }), next > 0 else { return nil }
            let from = placed[next - 1], to = placed[next]
            let share = to.time > from.time ? CGFloat((time - from.time) / (to.time - from.time)) : 1
            return -44 * (from.retraction + (to.retraction - from.retraction) * share)
        }
    }

    /// Where the screen shows the names row as `trace`'s model had it, in points from rest, `ms` into the trace; nil
    /// before its first frame, and over 40pt up, too little of the row showing to read.
    private func modelOnScreen(_ trace: WindowManagerTraceHarness) -> (Double) -> CGFloat? {
        let modelled = modelled(trace)
        return { ms in modelled(ms).flatMap { $0 < -40 ? nil : $0 } }
    }

    /// A run watched through a stream, with the run of the same scenario unwatched and where its model had the row by
    /// ms in, the screen it showed, by ms in, when the sighting the frame reaching the screen at a time has was shown,
    /// in ms, and whether the stream sends each frame in time for a frame's wait to take it in.
    private struct WatchedRun {
        let trace: WindowManagerTraceHarness
        let unwatched: WindowManagerTraceHarness
        let modelled: (Double) -> CGFloat?
        let screen: (Double) -> CGFloat?
        let sightingShown: (Double) -> Double
        let onTime: Bool
    }

    /// The streams a run is watched through, unless given: one sending every frame 4ms after it showed, which a
    /// frame's wait takes in, so each frame has the screen's latest as the frame before is made; one sending every
    /// frame a stream's frame late, less a millisecond, and 50ms late to start, which no wait takes in.
    private static let watchedStreams: [(stream: TracingBarWatcher.Stream, late: Double)] = [
        (.atOnce, 4), (.live, 1000.0 / 60 - 1),
    ]

    /// Runs `scenario` with no watcher, then watched through each of `streams`, sending each frame `late` ms after it
    /// showed, the screen showing the names row where that run's model had it, as `alter` changes it, from `from` to
    /// `to`, at the stream's 60 frames a second. The display refreshes `hz` times a second. Each watched run is
    /// checked by `check`.
    private func runWatched(
        from: Double, to: Double, hz: Double,
        altered alter: @escaping (@escaping (Double) -> CGFloat?) -> (Double) -> CGFloat?,
        streams: [(stream: TracingBarWatcher.Stream, late: Double)] = watchedStreams, file: StaticString, line: UInt,
        _ scenario: (WindowManagerTraceHarness, [(ms: Double, act: () -> Void)]) -> Void,
        check: (WatchedRun) -> Void
    ) {
        let unwatched = WindowManagerTraceHarness(defaults: defaults, desktops: 16, frameRate: hz)
        scenario(unwatched, [])
        XCTAssertTrue(unwatched.drawnByFrame.contains { $0.contains("586.50") }, file: file, line: line)
        let screen = alter(modelOnScreen(unwatched))
        let streamHz = 60.0, streamFrame = 1000 / streamHz
        for (stream, late) in streams {
            let trace = WindowManagerTraceHarness(defaults: defaults, desktops: 16, watched: stream, frameRate: hz)
            scenario(trace, sightings(trace, from: from, to: to, late: late, hz: streamHz, screen))
            XCTAssertTrue(trace.log.text.contains("screen shows -"), "the row seen moving", file: file, line: line)
            // Each frame is made a refresh before it reaches the screen, and waits up to 4ms for the screen.
            let reach = late <= 4 ? 4.0 : 0
            let sightingShown = { (frameMs: Double) in
                ((frameMs - 1000 / hz + reach - late) / streamFrame + 1e-6).rounded(.down) * streamFrame
            }
            check(WatchedRun(trace: trace, unwatched: unwatched, modelled: modelled(unwatched), screen: screen,
                             sightingShown: sightingShown, onTime: reach > 0))
        }
    }

    /// `scenario` watched as `runWatched` has it: the labels are drawn frame for frame as with no watcher.
    private func assertDrawnAsTheModelAlone(
        from: Double, to: Double, hz: Double = 60,
        altered alter: @escaping (@escaping (Double) -> CGFloat?) -> (Double) -> CGFloat? = { $0 },
        file: StaticString = #filePath, line: UInt = #line,
        _ scenario: (WindowManagerTraceHarness, [(ms: Double, act: () -> Void)]) -> Void
    ) {
        runWatched(from: from, to: to, hz: hz, altered: alter, file: file, line: line, scenario) { run in
            XCTAssertEqual(run.trace.drawnByFrame, run.unwatched.drawnByFrame, file: file, line: line)
        }
    }

    /// `scenario` watched as `runWatched` has it, opening until `closing` ms in and closing from then: each frame has
    /// the labels where the model alone had them, but no more than 2pt above nor 4pt below the row, half a point above
    /// where the sighting the frame has and the one before showed it still at rest. Closing, the row is where that
    /// sighting showed it; opening, that carried on by the model's move from when it showed to the frame, never past
    /// rest. Where it showed none, the row over 40pt up, the model's. The leash keeps them so in at least one frame.
    /// Frames wait for the screen, and with a stream on time none waits out its bound.
    private func assertLeashedToTheScreen(
        closingFrom closing: Double = .infinity, from: Double, to: Double, hz: Double = 60,
        altered alter: @escaping (@escaping (Double) -> CGFloat?) -> (Double) -> CGFloat? = { $0 },
        streams: [(stream: TracingBarWatcher.Stream, late: Double)] = watchedStreams,
        file: StaticString = #filePath, line: UInt = #line,
        _ scenario: (WindowManagerTraceHarness, [(ms: Double, act: () -> Void)]) -> Void
    ) {
        runWatched(
            from: from, to: to, hz: hz, altered: alter, streams: streams, file: file, line: line, scenario
        ) { run in
            let frames = zip(run.trace.placedByFrame, run.unwatched.placedByFrame)
            XCTAssertEqual(run.trace.placedByFrame.count, run.unwatched.placedByFrame.count, file: file, line: line)
            var leashed = 0
            for (drawn, modelled) in frames {
                let ms = (drawn.time - run.trace.start) * 1000, model = modelled.retraction * 44
                XCTAssertEqual(drawn.time, modelled.time, accuracy: 1e-9, file: file, line: line)
                let shown = run.sightingShown(ms)
                let modelThen = run.modelled(shown).map { -$0 }
                let carry = ms < closing ? modelThen.map { model - $0 } ?? 0 : 0
                let expected = run.screen(shown).map { offset in
                    let above = Self.leashAbove(row: -offset, before: run.screen(shown - 1000.0 / 60).map { -$0 })
                    let row = ms < closing ? max(-offset + carry, 0) : -offset
                    return min(max(model, row - 4), row + above)
                } ?? model
                if abs(expected - model) > 1e-6 { leashed += 1 }
                XCTAssertEqual(drawn.retraction * 44, expected, accuracy: 0.01, "at \(ms)ms", file: file, line: line)
            }
            XCTAssertGreaterThan(leashed, 0, "the leash acted", file: file, line: line)
            XCTAssertGreaterThan(run.trace.watcher?.waits ?? 0, 0, "waited", file: file, line: line)
            if run.onTime {
                XCTAssertEqual(run.trace.watcher?.waitsRunOut, 0, "no wait for nothing", file: file, line: line)
            }
        }
    }

    /// How far above the row the labels may go, in points, the screen showing it `row` points up and `before` the
    /// sighting before: half a point where the two show it still at rest, within 0.3pt and under 1pt up.
    private static func leashAbove(row: CGFloat, before: CGFloat?) -> CGFloat {
        guard let before, abs(row - before) <= 0.3, abs(row) < 1 else { return 2 }
        return 0.5
    }

    /// The keyboard open from 1508 at 110ms.
    private func keyboardOpen(_ trace: WindowManagerTraceHarness, _ seen: [(ms: Double, act: () -> Void)]) {
        run([(110, { self.open(trace, onto: [.names(16)], at: 110) })] + seen)
        trace.wait(until: 900)
    }

    /// The open from 1508 as the model has it, with WindowManager drawing one refresh twice, 73ms in, nearly half the
    /// way, the row moving 6pt a refresh, or holding the row for three refreshes 28pt up before landing back on its
    /// spring, as it held b2-watch1's swipe 5, or running a whole refresh behind the model: the labels go with the
    /// model, no more than 4pt below the row carried on by the model's move since it showed, nor 2pt above it.
    func testAKeyboardOpenHeldOrBehindKeepsTheLabelsWithinReachOfTheRowCarriedOn() {
        let twice = refreshes(from: 175, to: 1000)[0]
        assertLeashedToTheScreen(from: 110, to: 700, altered: { self.repeating(twice, of: $0) }, keyboardOpen)
        assertLeashedToTheScreen(from: 110, to: 700, altered: { model in
            let held = self.refreshes(from: 110, to: 1000).first { (model($0) ?? -44) > -28 } ?? 0
            return { shown in shown >= held && shown < held + 3 * 1000 / 60 ? -28 : model(shown) }
        }, keyboardOpen)
        assertLeashedToTheScreen(from: 110, to: 700, altered: trailing(by: 1000.0 / 60), keyboardOpen)
    }

    /// The open from 1508 as the model has it, on screen as the model drew it: the row carried on by the model's move
    /// since each sighting showed is where the model is, and the labels move as with no watcher.
    func testAKeyboardOpenTheRowFollowsMovesTheLabelsAsTheModelAlone() {
        assertDrawnAsTheModelAlone(from: 110, to: 700, keyboardOpen)
    }

    /// b2-watch1's swipe 9 as the model has it, with WindowManager drawing one refresh of the finish twice, 20ms after
    /// the lift: the labels move as with no watcher.
    func testASwipeOpensFinishDrawnTwiceMovesTheLabelsAsTheModelAlone() {
        let twice = refreshes(from: 205, to: 1000)[0]
        assertDrawnAsTheModelAlone(from: 100, to: 700, altered: { self.repeating(twice, of: $0) }) { trace, seen in
            swipe(trace, opening: true, at: 100, lift: 85, progress: 0.321, meanwhile: [
                (127, { trace.windowManagerShows([.names(16)], at: 127) }),
                (133, { trace.windowServerAnnounces(at: 133) }),
            ] + seen)
            trace.wait(until: 900)
        }
    }

    /// A fast swipe open, 0.9 of the way in 120ms, about 5.5pt a refresh, the row a refresh behind the fingers as the
    /// model has them: the labels go with the model, no more than 4pt below the row carried on by the model's move
    /// since it showed, nor 2pt above it, with the fingers down and through the lift onto the finish, whose model
    /// before its start is the fingers'. So too with every sighting reaching Spaceman 30ms after it showed, 2 to 3
    /// refreshes old as a frame takes it across the lift.
    func testASwipeOpenBehindTheFingersKeepsTheLabelsWithinReachOfTheRowCarriedOn() {
        let fastOpen = { (trace: WindowManagerTraceHarness, seen: [(ms: Double, act: () -> Void)]) in
            self.swipe(trace, opening: true, at: 100, lift: 120, progress: 0.9, meanwhile: [
                (127, { trace.windowManagerShows([.names(16)], at: 127) }),
                (133, { trace.windowServerAnnounces(at: 133) }),
            ] + seen)
            trace.wait(until: 900)
        }
        let behind = trailing(by: 1000.0 / 60)
        assertLeashedToTheScreen(from: 100, to: 700, altered: behind, fastOpen)
        assertLeashedToTheScreen(from: 100, to: 700, altered: behind, streams: [(.atOnce, 30)], fastOpen)
    }

    /// Ctrl+Up from the names row.
    private func keyboardClose(_ trace: WindowManagerTraceHarness, _ seen: [(ms: Double, act: () -> Void)]) {
        run([(110, { self.open(trace, onto: [.names(16)], at: 110) }),
             (607, { trace.windowServerAnnounces(at: 607) }),
             (608, { trace.windowManagerShowsNoBar(at: 608) })] + seen)
        trace.wait(until: 1000)
    }

    /// Ctrl+Up from the names row, as the model has it on `WindowManagerMotion.close` from its event, plain, with
    /// WindowManager drawing a refresh twice mid-way, and running 8ms or a whole refresh behind the model, as its
    /// start, taken between two readings, may leave it: the labels go with the model, no more than 2pt above nor 4pt
    /// below the row the frame has the screen show.
    func testAKeyboardCloseKeepsTheLabelsWithinReachOfTheRow() {
        let twice = refreshes(from: 607 + 19 + 100, to: 1000)[0]
        assertLeashedToTheScreen(closingFrom: 607, from: 110, to: 950, keyboardClose)
        assertLeashedToTheScreen(
            closingFrom: 607, from: 110, to: 950, altered: { self.repeating(twice, of: $0) }, keyboardClose)
        for behind in [8, 1000.0 / 60] {
            assertLeashedToTheScreen(closingFrom: 607, from: 110, to: 950, altered: trailing(by: behind), keyboardClose)
        }
    }

    /// The open from 1508 and Ctrl+Up from the names row, the screen's frames reaching Spaceman 2ms after they showed:
    /// from the stream's first sighting on, opening as closing, each frame waits up to 4ms for the screen's frame
    /// before it, and takes it in as it comes. 5ms after: each gives up at its bound, taking none in. No frame waits
    /// for the screen before its first sighting, while the stream started with the open gets going.
    func testEveryFrameFromTheFirstSightingWaitsUpTo4msForTheScreensFrameBeforeIt() {
        for (late, takesIn) in [(2.0, true), (5.0, false)] {
            let trace = WindowManagerTraceHarness(defaults: defaults, desktops: 16, watched: .atOnce)
            keyboardClose(trace, sightings(trace, from: 110, to: 950, late: late) { _ in 0 })
            let text = trace.log.text
            let end = text.endIndex

            let firstSighting = text.range(of: "screen shows 0.00")
            let waits = text.range(of: "watch waits up to 4ms for the screen")
            let closes = text.range(of: "\n0.6070 window server")
            XCTAssertNotNil(closes)
            XCTAssertLessThan(firstSighting?.lowerBound ?? end, waits?.lowerBound ?? end, "none before it, \(late)")
            XCTAssertLessThan(waits?.lowerBound ?? end, closes?.lowerBound ?? end, "opening, \(late)")
            let opening = text[..<(closes?.lowerBound ?? end)]
            XCTAssertEqual(opening.contains("2.0ms into the wait"), takesIn, "opening, \(late)")
            XCTAssertEqual(text[(closes?.lowerBound ?? end)...].contains("2.0ms into the wait"), takesIn, "\(late)")
            XCTAssertEqual(text.contains("into the wait"), takesIn, "\(late)")
        }
    }

    /// The keyboard close at 120Hz, plain and running a refresh behind the model: the labels within reach of the row.
    func testAKeyboardCloseAt120HzKeepsTheLabelsWithinReachOfTheRow() {
        assertLeashedToTheScreen(closingFrom: 607, from: 110, to: 950, hz: 120, keyboardClose)
        assertLeashedToTheScreen(
            closingFrom: 607, from: 110, to: 950, hz: 120, altered: trailing(by: 1000.0 / 120), keyboardClose)
    }

    /// A close whose row follows the fingers from the start, 300pt/s, but which WindowManager reports taking only 60ms
    /// in: before the reader has seen the host take the swipe, the labels go up from where they are with the row, no
    /// more than 4pt below it nor 2pt above, where with no watcher they stay at rest.
    func testATrackedSwipeCloseKeepsTheLabelsWithinReachOfTheRowBeforeTheHostIsSeenToTakeIt() {
        let watched = WindowManagerTraceHarness(defaults: defaults, desktops: 16, watched: .atOnce)
        let unwatched = WindowManagerTraceHarness(defaults: defaults, desktops: 16)
        let screen = { (shown: Double) -> CGFloat? in
            guard shown >= 700 else { return self.comingIn(on: WindowManagerMotion.open, at: 10, shown: shown) }
            return max(-0.3 * CGFloat(shown - 700), -40)
        }
        for trace in [watched, unwatched] {
            let seen = trace.watcher == nil ? [] : sightings(trace, from: 10, to: 1250, screen)
            run([(10, { self.open(trace, onto: [.names(16)], at: 10) })] + seen.filter { $0.ms < 700 })
            swipe(trace, opening: false, at: 700, lift: 180, progress: 0.6, meanwhile: [
                (760, { trace.windowManagerShowsNoBar(at: 760) }),
                (769, { trace.windowServerAnnounces(at: 769) }),
                (893, { trace.windowServerAnnounces(at: 893) }),
            ] + seen.filter { $0.ms >= 700 })
            trace.wait(until: 1300)
        }

        // Each frame has the screen's frame a refresh before it, taken in by its wait.
        for frame in watched.placedByFrame {
            let ms = (frame.time - watched.start) * 1000
            guard ms > 700, ms <= 800, let row = screen(ms - 1000.0 / 60).map({ -$0 }) else { continue }
            XCTAssertGreaterThanOrEqual(frame.retraction * 44, row - 4 - 1e-6, "at \(ms)ms")
            XCTAssertLessThanOrEqual(frame.retraction * 44, row + 2 + 1e-6, "at \(ms)ms")
        }
        XCTAssertEqual(highest(unwatched, from: 700, to: 760), 0, "at rest until taken, with no watcher")
        XCTAssertGreaterThan(highest(watched, from: 700, to: 760), 4, "with the row")
    }

    /// A close WindowManager takes, 26pt in 180ms, about 150pt/s, timed as swipe1's swipe 4 is, as the model has it:
    /// the labels within reach of the row.
    func testATrackedSwipeCloseKeepsTheLabelsWithinReachOfTheRow() {
        assertLeashedToTheScreen(closingFrom: 700, from: 10, to: 1250) { trace, seen in
            run([(10, { self.open(trace, onto: [.names(16)], at: 10) })] + seen.filter { $0.ms < 700 })
            swipe(trace, opening: false, at: 700, lift: 180, progress: 0.6, meanwhile: [
                (727, { trace.windowManagerShowsNoBar(at: 727) }),
                (736, { trace.windowServerAnnounces(at: 736) }),
                (893, { trace.windowServerAnnounces(at: 893) }),
            ] + seen.filter { $0.ms >= 700 })
            trace.wait(until: 1300)
        }
    }

    /// A fast flick closing, 12pt in 30ms, 400pt/s, WindowManager taking it 19ms in, as the model has it, and running
    /// 8ms or a whole refresh behind it, as the swipe's pooled lag may leave it: the labels within reach of the row.
    func testAFastFlickCloseKeepsTheLabelsWithinReachOfTheRow() {
        let flick = { (trace: WindowManagerTraceHarness, seen: [(ms: Double, act: () -> Void)]) in
            self.run([(10, { self.open(trace, onto: [.names(16)], at: 10) })] + seen.filter { $0.ms < 703 })
            self.swipe(trace, opening: false, at: 703, lift: 30, progress: 12.0 / 44, meanwhile: [
                (722, { trace.windowManagerShowsNoBar(at: 722) }),
                (729, { trace.windowServerAnnounces(at: 729) }),
                (746, { trace.windowServerAnnounces(at: 746) }),
            ] + seen.filter { $0.ms >= 703 })
            trace.wait(until: 1200)
        }
        assertLeashedToTheScreen(closingFrom: 703, from: 10, to: 1150, flick)
        for behind in [8, 1000.0 / 60] {
            assertLeashedToTheScreen(closingFrom: 703, from: 10, to: 1150, altered: trailing(by: behind), flick)
        }
    }

    /// When swipe 7 starts, the open long over: the row at rest 2s and more before it.
    private let untrackedCloseStart = 2700.0

    /// b2-watch2's swipe 7, closing from rest, which WindowManager left untracked: WindowManager announces it 35ms in
    /// and reports the bar gone 63ms in, the fingers lift 104ms in, 0.17 of the way, the close is announced again 15ms
    /// after the lift, and the screen shows the names row as `screen` has it at each refresh from the open on, until
    /// `seenUntil` ms after the swipe starts; `meanwhile` happens too.
    private func untrackedClose(
        _ trace: WindowManagerTraceHarness, onto bars: [WindowManagerBar] = [.names(16)],
        seen screen: @escaping (Double) -> CGFloat?, seenUntil: Double = 400,
        meanwhile: [(ms: Double, act: () -> Void)] = []
    ) {
        let start = untrackedCloseStart
        let seen = sightings(trace, from: 10, to: start + seenUntil, screen) + meanwhile
        run([(10, { self.open(trace, onto: bars, at: 10) })] + seen.filter { $0.ms < start })
        swipe(trace, opening: false, at: start, lift: 104, progress: 0.169, meanwhile: [
            (start + 35, { trace.windowServerAnnounces(at: start + 35) }),
            (start + 63, { trace.windowManagerShowsNoBar(at: start + 63) }),
            (start + 119, { trace.windowServerAnnounces(at: start + 119) }),
        ] + seen.filter { $0.ms >= start })
        trace.wait(until: start + 600)
    }

    /// Where swipe 7's names row showed, by refresh, after the open: at rest until 58ms after the lift, then drawn as
    /// it went, a refresh apart, and off the screen.
    private func untrackedCloseOnScreen(_ shown: Double) -> CGFloat? {
        let start = untrackedCloseStart
        guard shown >= start else { return comingIn(on: WindowManagerMotion.open, at: 10, shown: shown) }
        let moved: [CGFloat] = [-2.4, -8.2, -8.2, -15.0, -27.1, -31.5, -35.0, -37.5]
        let firstMoved = refreshes(from: start + 104 + 58, to: start + 2000)[0]
        let refresh = Int(((shown - firstMoved) * 60 / 1000).rounded())
        return refresh < 0 ? 0 : moved.indices.contains(refresh) ? moved[refresh] : nil
    }

    /// The most `trace` drew the labels above rest from `from` to `to` ms in, in points.
    private func highest(_ trace: WindowManagerTraceHarness, from: Double, to: Double) -> CGFloat {
        trace.placedByFrame.filter { frame in
            frame.time >= trace.start + from / 1000 && frame.time <= trace.start + to / 1000
        }.map { $0.retraction * 44 }.max() ?? 0
    }

    /// The most swipe 7's labels go above rest in `trace` until its row moves, 58ms after the lift, every frame till
    /// then having the screen show it at rest, in points.
    private func highestAtRest(_ trace: WindowManagerTraceHarness) -> CGFloat {
        highest(trace, from: untrackedCloseStart, to: untrackedCloseStart + 104 + 58)
    }

    /// The stream runs from the open, 50ms late to start, sending every refresh, the row at rest from the open's end.
    /// The labels follow the fingers no more than half a point above the row still at rest, where the model alone takes
    /// them higher, go up with it once the screen shows it moving, within reach of it, and, once it has gone past where
    /// the finder reads it, no lower than 22pt; they go as the model's close ends.
    func testAnUntrackedCloseKeepsTheLabelsWithinHalfAPointAboveTheRowAtRest() {
        let trace = WindowManagerTraceHarness(defaults: defaults, desktops: 16, watched: .live)
        let unwatched = WindowManagerTraceHarness(defaults: defaults, desktops: 16)
        for run in [trace, unwatched] { untrackedClose(run, seen: untrackedCloseOnScreen) }

        XCTAssertLessThanOrEqual(highestAtRest(trace), 0.5 + 1e-6)
        XCTAssertGreaterThan(highestAtRest(unwatched), 2, "the model alone")
        assertTrace(trace)
    }

    /// swipe1's swipe 4, a close WindowManager took, with the row left at rest for its first 250ms, then following the
    /// fingers 60ms behind as the model does: the labels stay within half a point above the row at rest, then go with
    /// the model, within reach of the row, once it moves.
    func testATrackedCloseLeftAtRestAtFirstKeepsTheLabelsWithinReachOfTheRow() {
        let trace = WindowManagerTraceHarness(defaults: defaults, desktops: 16, watched: .live)
        let screen = { (shown: Double) -> CGFloat? in
            guard shown >= 700 else { return self.comingIn(on: WindowManagerMotion.open, at: 10, shown: shown) }
            return shown < 950 ? 0 : -44 * 0.432 * CGFloat((shown - 760) / 603)
        }
        let seen = sightings(trace, from: 10, to: 1250, screen)
        run([(10, { self.open(trace, onto: [.names(16)], at: 10) })] + seen.filter { $0.ms < 700 })
        swipe(trace, opening: false, at: 700, lift: 603, progress: 0.432, meanwhile: [
            (727, { trace.windowManagerShowsNoBar(at: 727) }),
            (736, { trace.windowServerAnnounces(at: 736) }),
            (1316, { trace.windowServerAnnounces(at: 1316) }),
        ] + seen.filter { $0.ms >= 700 })
        trace.wait(until: 1800)

        XCTAssertLessThanOrEqual(highest(trace, from: 700, to: 950), 0.5 + 1e-6)
        assertTrace(trace)
    }

    /// b2-watch1's swipe 9, an open let go fast that WindowManager finished on a stiffer spring, ω 36.5/s against the
    /// model's 24.25: from the lift the screen runs ahead of the model, and the labels go no more than 2pt above the
    /// row carried on by the finish's move since it showed, and half a point once the screen shows it still at rest.
    func testAStiffOpenOnScreenLeashesTheLabelsToIt() {
        let trace = WindowManagerTraceHarness(defaults: defaults, desktops: 16, watched: .live)
        let lift = 185.0, shownAtLift: CGFloat = 1 - 0.321 * 41 / 85
        let stiff = MotionTiming.spring(omega: 36.5, delay: 0)
        let screen = { (shown: Double) -> CGFloat? in
            shown < lift ? nil : self.comingIn(on: stiff, from: shownAtLift, at: lift, shown: shown)
        }
        swipe(trace, opening: true, at: 100, lift: 85, progress: 0.321, meanwhile: [
            (127, { trace.windowManagerShows([.names(16)], at: 127) }),
            (133, { trace.windowServerAnnounces(at: 133) }),
        ] + sightings(trace, from: 100, to: 560, screen))
        trace.wait(until: 900)
        assertTrace(trace)
    }

    /// Where the watch looks for the names row's captions on a bar of `desktops` desktops.
    private func watchedCaptions(desktops: Int) -> [CGFloat] {
        let trace = WindowManagerTraceHarness(defaults: defaults, desktops: 16, watched: .atOnce)
        open(trace, onto: [.names(desktops)], at: 10)
        trace.wait(until: 200)
        return trace.watcher?.captionXs ?? []
    }

    /// A desktop added while Mission Control was closed: the next session opens on the bar kept from the last, a
    /// desktop fewer, its captions half a pitch from where the centred row now has them, so the watch started on them
    /// reads nothing. Once the reader measures the bar the watch looks where the captions are, the stream running on,
    /// and swipe 7's untracked close keeps the labels within half a point above the row at rest.
    func testAWatchStartedOnAKeptBarOfADesktopFewerLooksWhereTheCaptionsNowAre() {
        let trace = WindowManagerTraceHarness(defaults: defaults, desktops: 15, watched: .live)
        trace.watcher?.captionsOnScreen = watchedCaptions(desktops: 16)
        open(trace, onto: [.names(15)], at: 10)
        trace.windowManagerShowsNoBar(at: 600)
        trace.windowServerAnnounces(at: 602)
        trace.desktopsBecome(16, at: 1000)
        trace.wait(until: 1500)
        let start = untrackedCloseStart, opened = 1600.0
        let screen = { (shown: Double) -> CGFloat? in
            shown < start
                ? self.comingIn(on: WindowManagerMotion.open, at: opened, shown: shown)
                : self.untrackedCloseOnScreen(shown)
        }
        let seen = sightings(trace, from: opened, to: start + 400, screen)
        run([(opened, { self.open(trace, onto: [.names(16)], at: opened) })] + seen.filter { $0.ms < start })
        swipe(trace, opening: false, at: start, lift: 104, progress: 0.169, meanwhile: [
            (start + 35, { trace.windowServerAnnounces(at: start + 35) }),
            (start + 63, { trace.windowManagerShowsNoBar(at: start + 63) }),
            (start + 119, { trace.windowServerAnnounces(at: start + 119) }),
        ] + seen.filter { $0.ms >= start })
        trace.wait(until: start + 600)

        let text = trace.log.text
        let retargeted = text.range(of: "watch looks at captions")?.upperBound ?? text.endIndex
        XCTAssertLessThan(retargeted, text.endIndex, "retargeted")
        XCTAssertEqual(text.components(separatedBy: "watch starts").count - 1, 2, "a stream a session, not restarted")
        XCTAssertNotNil(text.range(of: "screen shows 0.00", range: retargeted..<text.endIndex), "read after it")
        XCTAssertLessThanOrEqual(highestAtRest(trace), 0.5 + 1e-6, "leashed to the row at rest")
        assertTrace(trace)
    }

    /// The session opening on a bar kept from the last on another display, as one kept on a display since gone, where
    /// the watch couldn't start: the first measurement, on the display the bar is on, starts it there.
    func testAWatchKeptOnAnotherDisplayStartsOnTheBarsDisplayAtTheFirstReading() {
        let trace = WindowManagerTraceHarness(
            defaults: defaults, desktops: 16, screens: [FakeSystem.screen, FakeSystem.builtIn], watched: .live)
        open(trace, onto: [.names(4, on: FakeSystem.builtIn)], at: 10)
        trace.windowManagerShowsNoBar(at: 600)
        trace.windowServerAnnounces(at: 602)
        trace.wait(until: 1500)
        open(trace, onto: [.names(16)], at: 1600)
        trace.wait(until: 2000)

        let starts = trace.log.text.components(separatedBy: "watch starts on display ").dropFirst().map { $0.prefix(1) }
        XCTAssertEqual(starts, ["2", "2", "1"], "on the kept bar's display, then on the bar's")
    }

    /// Two displays, WindowManager listing first the second's bar, a single desktop, then the main display's 15, as on
    /// the owner's Mac: the watch starts on the 15, whose captions it can find, and swipe 7's untracked close on it
    /// keeps the labels within half a point above the row at rest.
    func testWithTwoDisplaysTheWatchStartsOnTheBarWithTheMostCaptions() {
        let trace = WindowManagerTraceHarness(
            defaults: defaults, desktops: 15, screens: [FakeSystem.screen, FakeSystem.builtIn], otherDesktops: 1,
            watched: .live)
        untrackedClose(trace, onto: [.names(1, on: FakeSystem.builtIn), .names(15)], seen: untrackedCloseOnScreen)

        let starts = trace.log.text.components(separatedBy: "watch starts on display ").dropFirst()
        XCTAssertEqual(starts.map { $0.prefix(1) }, ["1"], "one stream, on the main display's bar")
        XCTAssertLessThanOrEqual(highestAtRest(trace), 0.5 + 1e-6, "leashed to the row at rest")
    }

    /// A session whose only bar shows a single desktop: the watch can't start, and the recording says why, once.
    func testAWatchThatCantStartNotesWhyOnce() {
        let trace = WindowManagerTraceHarness(
            defaults: defaults, desktops: 15, screens: [FakeSystem.screen, FakeSystem.builtIn], otherDesktops: 1,
            watched: .live)
        trace.system.isRecording = true
        open(trace, onto: [.names(1, on: FakeSystem.builtIn)], at: 10)
        trace.wait(until: 600)

        XCTAssertFalse(trace.log.text.contains("watch starts"))
        let why = trace.system.notes.filter { $0.text.hasPrefix("bar watch can't start") }.map(\.text)
        XCTAssertEqual(why, ["bar watch can't start: 1 caption to find, of 2"])
    }

    /// Whether each frame of `trace` drawn from `from` to `to` ms in had the labels' windows redrawn, whatever was
    /// placed.
    private func nudged(_ trace: WindowManagerTraceHarness, from: Double, to: Double) -> [Bool] {
        zip(trace.placedByFrame, trace.nudgedByFrame).filter { frame, _ in
            frame.time >= trace.start + from / 1000 && frame.time <= trace.start + to / 1000
        }.map { $0.1 }
    }

    /// While the watch streams, every frame has the labels' windows redrawn, the labels at rest and held to the
    /// fingers as well as sliding, as the window server, Spaceman streaming the screen, otherwise left them stuck;
    /// with no watch, none is.
    func testWhileTheWatchStreamsEveryFrameIsNudged() {
        let watched = WindowManagerTraceHarness(defaults: defaults, desktops: 16, watched: .live)
        let unwatched = WindowManagerTraceHarness(defaults: defaults, desktops: 16)
        for trace in [watched, unwatched] { untrackedClose(trace, seen: untrackedCloseOnScreen) }

        let atRest = nudged(watched, from: 1000, to: untrackedCloseStart - 10)
        let fingersDown = nudged(watched, from: untrackedCloseStart + 10, to: untrackedCloseStart + 100)
        XCTAssertGreaterThan(atRest.count, 90)
        XCTAssertGreaterThan(fingersDown.count, 4)
        XCTAssertTrue((atRest + fingersDown).allSatisfy { $0 })
        XCTAssertFalse(unwatched.nudgedByFrame.contains(true))
        XCTAssertEqual(watched.watcher?.options, BarStreamOptions(excludedWindows: [7001, 7002], frameRate: 60),
                       "the labels' windows left out, 60 frames a second")
    }

    /// The watch's switches set off in the defaults, the frame rate 30: no frame is nudged, Spaceman is left out
    /// whole, the stream runs at 30, and the recording notes them as the watch starts.
    func testTheWatchsSwitchesAreReadFromTheDefaultsAsItStarts() {
        defaults.set(false, forKey: BarWatchSwitches.nudgeAlwaysKey)
        defaults.set(false, forKey: BarWatchSwitches.excludeWindowsKey)
        defaults.set(30, forKey: BarWatchSwitches.frameRateKey)
        let trace = WindowManagerTraceHarness(defaults: defaults, desktops: 16, watched: .live)
        trace.system.isRecording = true
        untrackedClose(trace, seen: untrackedCloseOnScreen)

        XCTAssertFalse(trace.nudgedByFrame.contains(true))
        XCTAssertEqual(trace.watcher?.options, BarStreamOptions(excludedWindows: nil, frameRate: 30))
        XCTAssertTrue(trace.system.notes.contains {
            $0.text == "bar watch switches: nudge always off, exclude windows off, 30 frames a second"
        })
    }

    /// A stream that stalls, running on but sending nothing after showing the row at rest 67ms into swipe 7: the
    /// labels are leashed to the row while that sighting is 50ms old or less, then drawn as with no watcher.
    func testAStalledStreamLeavesTheLabelsToTheModel() {
        let unwatched = WindowManagerTraceHarness(defaults: defaults, desktops: 16)
        let stalling = WindowManagerTraceHarness(defaults: defaults, desktops: 16, watched: .live)
        for trace in [unwatched, stalling] { untrackedClose(trace, seen: untrackedCloseOnScreen, seenUntil: 70) }

        // Made over 50ms after the last sighting showed, each frame reaches the screen a refresh on.
        let lastShown = untrackedCloseStart + 4 * 1000.0 / 60
        let stale = stalling.start + (lastShown + 50 + 1000.0 / 60 + 1) / 1000
        let after = { (trace: WindowManagerTraceHarness) in
            trace.drawnByFrame.filter { (Double($0.prefix { $0 != " " }) ?? 0) > stale }
        }
        XCTAssertNotEqual(stalling.drawnByFrame, unwatched.drawnByFrame, "leashed before")
        XCTAssertTrue(after(unwatched).contains { $0.contains("586.50") })
        XCTAssertEqual(after(stalling), after(unwatched))
    }

    /// A stream stopped by an error while the labels are leashed to the row: from then they are drawn as with no
    /// watcher.
    func testAStreamStoppedByAnErrorLeavesTheLabelsToTheModel() {
        let unwatched = WindowManagerTraceHarness(defaults: defaults, desktops: 16)
        let failing = WindowManagerTraceHarness(defaults: defaults, desktops: 16, watched: .live)
        let failed = untrackedCloseStart + 175
        for trace in [unwatched, failing] {
            let fails = (ms: failed, act: { trace.streamFails(at: failed) })
            untrackedClose(trace, seen: untrackedCloseOnScreen, meanwhile: [fails])
        }

        // Frames reach the screen a frame after they are made: the first made after the failure is a frame on.
        let failedAt = failing.start + failed / 1000 + 1.0 / 60
        let after = { (trace: WindowManagerTraceHarness) in
            trace.drawnByFrame.filter { (Double($0.prefix { $0 != " " }) ?? 0) > failedAt }
        }
        XCTAssertNotEqual(failing.drawnByFrame, unwatched.drawnByFrame, "leashed before")
        XCTAssertTrue(after(unwatched).contains { $0.contains("586.50") })
        XCTAssertEqual(after(failing), after(unwatched))
    }

    /// The labels are drawn frame for frame the same without a watcher, without the Screen Recording one needs, and
    /// with one whose screen shows nothing it can read: the motion model alone.
    func testWithNothingSeenOnScreenTheLabelsMoveAsWithNoWatcher() {
        let unwatched = WindowManagerTraceHarness(defaults: defaults, desktops: 16)
        let refused = WindowManagerTraceHarness(
            defaults: defaults, desktops: 16, watched: .atOnce, screenRecording: false)
        let unread = WindowManagerTraceHarness(defaults: defaults, desktops: 16, watched: .atOnce)
        for trace in [unwatched, refused, unread] {
            untrackedClose(trace) { _ in nil }
        }

        XCTAssertTrue(unwatched.drawnByFrame.contains { $0.contains("586.50") })
        for trace in [refused, unread] {
            XCTAssertEqual(trace.drawnByFrame, unwatched.drawnByFrame)
        }
        XCTAssertFalse(refused.log.text.contains("watch starts"), "never watched without Screen Recording")
        XCTAssertTrue(unread.log.text.contains("watch starts"))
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
