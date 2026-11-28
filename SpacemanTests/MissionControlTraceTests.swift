//
//  MissionControlTraceTests.swift
//  SpacemanTests
//
//  Golden traces of the Mission Control labels on macOS 26: scripted sessions driven through the tracker on fakes, a
//  frame at a time, with everything it draws and asks of the world written down and compared with the golden kept
//  for each script in `Traces`, as `GoldenTraces` keeps them and records them afresh.
//
//  The scripts' inputs follow macOS 26's measurements where they exist (see `DockGeometry`, `DockMotion` and
//  `MissionControlLabelsTests`); where one is invented, its comment says so. Text is measured by `FakeText`'s fixed
//  metrics, never the system's fonts.
//

import AppKit
import XCTest
@testable import Spaceman

/// Mission Control's labels on macOS 26, traced frame by frame through scripted sessions: what they draw, and what
/// they ask of the overlay, the Dock reader and the world, must not change unless meant to.
final class MissionControlTraceTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!

    private let began = WindowServerEvents.missionControlBegan
    private let ended = WindowServerEvents.missionControlEnded
    private let primary = FakeSystem.screen
    private let builtIn = FakeSystem.builtIn
    private let offTheBar = CGPoint(x: 1280, y: 720)

    override func setUp() {
        super.setUp()
        suiteName = "MissionControlTraceTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.set(true, forKey: MissionControlLabelStyle.namesShownKey)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func harness(
        desktops: Int, style: MissionControlLabelStyle = .spaceColors, screens: [ScreenInfo] = [FakeSystem.screen],
        otherDesktops: Int = 4, frameRate: Double = 60, windowServerTells: Bool = true
    ) -> TraceHarness {
        TraceHarness(defaults: defaults, desktops: desktops, style: style, screens: screens,
                     otherDesktops: otherDesktops, frameRate: frameRate, windowServerTells: windowServerTells)
    }

    // MARK: Script

    /// Where the pointer reaches the name at `place` in a names row of `count` on `screen`.
    private func name(_ place: Int, of count: Int, on screen: ScreenInfo = FakeSystem.screen) -> CGPoint {
        DockBar.names(count, on: screen).point(at: place)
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
    private func open(_ trace: TraceHarness, onto bars: [DockBar], at ms: Double) {
        trace.dockBusy(until: ms + 280, at: ms)
        trace.windowServer(began, at: ms)
        trace.windowServer(began, at: ms + 5)
        trace.dockShows(bars, at: ms + 280)
    }

    private func open(_ trace: TraceHarness, desktops count: Int, at ms: Double) {
        open(trace, onto: [.names(count)], at: ms)
    }

    /// The Dock growing the names row into `bar` under the pointer, which reached it `ms` in, reporting the
    /// thumbnails 150ms on: the grow starts 86-98ms after the pointer enters and the Dock reports it once well under
    /// way (`DockMotion.expand`); 150 invented within that.
    private func grow(_ trace: TraceHarness, into bar: DockBar, at ms: Double) {
        trace.dockShows([bar], at: ms + 150)
    }

    /// Mission Control opened, and its names row grown into thumbnails under the pointer at the middle name; the
    /// pointer then on that thumbnail.
    private func openOnThumbnails(_ trace: TraceHarness, desktops count: Int, at ms: Double) {
        open(trace, desktops: count, at: ms)
        trace.movePointer(to: name(count / 2, of: count), at: ms + 500)
        grow(trace, into: .thumbnails(count), at: ms + 500)
        trace.movePointer(to: thumbnail(count / 2, of: count), at: ms + 800)
    }

    /// Escape `ms` in: the Dock reports the bar fully up at once (as `restingPlacement` has it), and Mission Control
    /// gone from it as the window server says it has ended, 330ms on (invented: the close lasts 300ms).
    private func escape(_ trace: TraceHarness, at ms: Double) {
        trace.dockSlides(to: 1, at: ms)
        trace.windowServer(ended, at: ms + 330)
        trace.dockShowsNoMissionControl(at: ms + 330)
    }

    // MARK: Checking

    /// Checks the trace of the test calling it against its golden, kept in its file, showing where they first part.
    private func assertTrace(
        _ harness: TraceHarness, test: String = #function, file: StaticString = #filePath, line: UInt = #line
    ) {
        GoldenTraces.check(harness.log, test: test, file: file, line: line)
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

    func testAGoldenTraceIsKeptInAFileNamedForItsTest() {
        XCTAssertEqual(GoldenTraces.url(of: "testKeyboardOpenThenEscapeClose()").lastPathComponent,
                       "testKeyboardOpenThenEscapeClose.trace")
        XCTAssertEqual(GoldenTraces.folder.lastPathComponent, "Traces")
        XCTAssertEqual(GoldenTraces.folder.deletingLastPathComponent().lastPathComponent, "SpacemanTests")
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
    /// turns around where it is, the Dock, as for an open, busy until the bar is back in and then reporting it at rest
    /// (invented). The window server's start with no bar coming is App Exposé.
    func testOpensAndClosesByTheWindowServersEvents() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.dockShowsNoMissionControl(at: 600)
        trace.windowServer(ended, at: 880)
        open(trace, desktops: 15, at: 890)
        trace.dockSlides(to: 1, at: 1500)
        trace.dockBusy(until: 1855, at: 1600)
        trace.windowServer(began, at: 1600)
        trace.dockSlides(to: 0, at: 1855)
        trace.dockShowsNoMissionControl(at: 2200)
        trace.windowServer(ended, at: 2500)
        trace.windowServer(began, at: 3000)
        trace.wait(until: 3200)
        assertTrace(trace)
    }

    // MARK: Swipes

    /// Where the fingers have the bar `ms` into a swipe that drags it in evenly over a quarter of a second.
    private func swipingIn(at ms: Double) -> CGFloat {
        1 - 0.69 * CGFloat(ms / 248)
    }

    /// The fingers move the bar, and the Dock, busy for the first 200ms, then reports it, measured mid-slide, a few
    /// milliseconds behind them. Once they lift, the labels hold where they were let go until the Dock's reports
    /// pass them, then follow the Dock as it lands the bar, measuring it again at rest.
    func testASwipeOpensAndHandsOffToTheDock() {
        let trace = harness(desktops: 15)
        trace.dockBusy(until: 204, at: 0)
        trace.fingersDown(at: 0)
        for ms in stride(from: 8.0, through: 248, by: 16) {
            trace.swipe(to: swipingIn(at: ms), at: ms)
            if ms == 8 { trace.windowServer(began, at: 14) }
            if ms == 200 { trace.dockShows([.names(15)], retraction: swipingIn(at: 188), at: 204) }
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
        for (ms, retraction) in [(184.0, 0.55), (200, 0.62), (216, 0.70), (232, 0.77)] {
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

    /// The Dock's 16 thumbnails, `dx` off the middle, with the one under the pointer at `x` magnified.
    private func magnified(at x: CGFloat, dx: CGFloat = 0, on screen: ScreenInfo = FakeSystem.screen) -> DockBar {
        .thumbnails(16, on: screen, dx: dx, magnified: DockBar.thumbnails(16, on: screen, dx: dx).hovered(at: x))
    }

    /// The pointer sweeping across a bar known to magnify, the Dock magnifying the thumbnail under it a frame later:
    /// the hovered label, with those beside each gap it is about to cross and the one it has just left. At the last
    /// thumbnail the Dock slides the thumbnails along; once the pointer leaves the bar, it lets the magnification go
    /// and slides them back to the middle.
    func testHoverOnAMagnifyingBar() {
        let trace = harness(desktops: 16)
        trace.readKept(magnifying: [(.thumbnails(16), .magnifies)], at: 0)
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
        _ trace: TraceHarness, from x: CGFloat, by step: CGFloat, frames: Int, at ms: Double,
        on screen: ScreenInfo = FakeSystem.screen, before others: [DockBar] = []
    ) {
        var x = x
        let y = thumbnail(0, of: 16, on: screen).y
        for frame in 0..<frames {
            let at = ms + Double(frame) * trace.frameDuration * 1000
            trace.dockShows(others + [magnified(at: x, on: screen)], at: at)
            x += step
            trace.movePointer(to: CGPoint(x: x, y: y), at: at + 1)
        }
        trace.dockShows(others + [magnified(at: x, on: screen)],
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
        trace.click(at: 1100)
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
        trace.click(at: 1100)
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
    /// reports the thumbnails.
    func testDesktopsAddedAndRemoved() {
        let trace = harness(desktops: 14)
        openOnThumbnails(trace, desktops: 14, at: 0)
        let add = DockBar.thumbnails(14).addButton
        trace.movePointer(to: CGPoint(x: add.midX, y: add.midY), at: 1000)
        trace.click(at: 1100)
        trace.windowServer(began, at: 1120)
        trace.addSpace("115", at: 1120)
        trace.dockShows([.thumbnails(15)], at: 1400)
        let closeButton = DockBar.thumbnails(15).frames[3].origin
        trace.movePointer(to: CGPoint(x: closeButton.x + 4, y: closeButton.y + 4), at: 2300)
        trace.click(at: 2400)
        trace.windowServer(began, at: 2415)
        trace.removeSpace(at: 3, at: 2415)
        trace.dockShows([.thumbnails(14)], at: 2550)
        trace.windowServer(began, at: 3000)
        trace.addSpace("116", at: 3000)
        trace.dockShows([.thumbnails(15)], at: 3300)
        trace.wait(until: 4200)
        escape(trace, at: 4200)
        assertTrace(trace)
    }

    /// A thumbnail picked up, the window server announcing the drag as it announces Mission Control starting, and
    /// dragged three places right: the others move aside as the Dock's reckoning of it crosses them, and once it is
    /// let go and has settled, the Dock, measured again at once, reports the desktops reordered and the names keep
    /// the spaces' new places.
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
    private func drag(_ trace: TraceHarness, from x: CGFloat, by step: CGFloat, frames: Int, at ms: Double) {
        var x = x
        for frame in 0..<frames {
            x += step
            trace.movePointer(to: CGPoint(x: x, y: thumbnail(0, of: 15).y), at: ms + Double(frame) * 1000 / 60)
        }
    }

    // MARK: The native look

    /// Each name's look, told apart by width.
    private func lookedUp(_ names: [String]) throws -> [String: NativeCaptionLook] {
        var looks: [String: NativeCaptionLook] = [:]
        for (index, name) in names.enumerated() {
            let width = 60 + 4 * CGFloat(index)
            looks[name] = try XCTUnwrap(FakeCaptures.look(width: width, pillWidth: width + 24))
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
        trace.readKept(
            looks: looks.filter { $0.key != "Music" },
            strips: [(.thumbnails(16), try XCTUnwrap(FakeCaptures.strip(background: "hills")))],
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

    /// A switch of space with Mission Control open: the pill, and the label wearing it, move to the new space, and the
    /// labels may show on every desktop again.
    func testASwitchOfSpaceWhileOpen() throws {
        let trace = harness(desktops: 15, style: .nativeLook)
        trace.readKept(looks: try lookedUp(["Mail", "Code", "Music"]), at: 0)
        open(trace, desktops: 15, at: 0)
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
    /// under the pointer and closes with Escape, while the primary's rests on its names; the next session's grow on the
    /// built-in is replayed onto where its thumbnails went, there, not on the primary.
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
        trace.click(at: 1100)
        trace.windowServer(began, at: 1120)
        trace.addSpace("205", on: builtIn.displayID, at: 1120)
        trace.dockShows([.names(15), .thumbnails(5, on: builtIn)], at: 1400)
        trace.wait(until: 2300)
        escape(trace, at: 2300)
        assertTrace(trace)
    }

    /// The built-in's 16 thumbnails, known to magnify there (invented: nothing was filmed of that display's
    /// magnification), in the native look with a strip kept for its bar: the grow from its names row, then the
    /// pointer sweeping across it from Notes past Photos and Chat, the Dock magnifying the thumbnail under it, the
    /// labels cut from the built-in's strip, placed from its left edge, under its top.
    func testAGrowAndAHoverOnTheBuiltIn() throws {
        let trace = harness(desktops: 15, style: .nativeLook, screens: bothScreens, otherDesktops: 16)
        let strip = try XCTUnwrap(FakeCaptures.strip(background: "sea", on: builtIn))
        trace.readKept(strips: [(.thumbnails(16, on: builtIn), strip)],
                       magnifying: [(.thumbnails(16, on: builtIn), .magnifies)], at: 0)
        open(trace, onto: [.names(15), .names(16, on: builtIn)], at: 0)
        trace.movePointer(to: name(1, of: 16, on: builtIn), at: 500)
        trace.dockShows([.names(15), .thumbnails(16, on: builtIn, magnified: 1)], at: 650)
        trace.movePointer(to: thumbnail(1, of: 16, on: builtIn), at: 800)
        sweep(trace, from: thumbnail(1, of: 16, on: builtIn).x, by: 25, frames: 24, at: 1008, on: builtIn,
              before: [.names(15)])
        trace.wait(until: 1600)
        escape(trace, at: 1600)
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
    func testAHoverAt120Hz() {
        let trace = harness(desktops: 16, frameRate: 120)
        trace.readKept(magnifying: [(.thumbnails(16), .magnifies)], at: 0)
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
        for ms in stride(from: 608.0, through: 784, by: 16) {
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
