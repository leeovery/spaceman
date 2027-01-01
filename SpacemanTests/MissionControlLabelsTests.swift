//
//  MissionControlLabelsTests.swift
//  SpacemanTests
//

import AppKit
import CoreText
import XCTest
@testable import Spaceman

/// On a 2560x1440 primary display and a 1728x1117 built-in display to its right, its top 904pt below the primary's top.
/// All frames are in AX coordinates.
final class MissionControlLabelsTests: XCTestCase {

    private let primary = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    private let geometry = BarSource.fake().geometry

    private let builtIn = CGRect(x: 2560, y: 904, width: 1728, height: 1117)

    // MARK: - Swipe progress

    func testSwipeUpFromClosedSlidesTheBarOn() {
        XCTAssertEqual(MissionControlSwipeTracker.retraction(start: 1, progress: -0.5), 0.5)
        XCTAssertEqual(MissionControlSwipeTracker.retraction(start: 1, progress: -1.08), 0)
    }

    func testSwipeDownFromOpenSlidesTheBarOff() {
        XCTAssertEqual(MissionControlSwipeTracker.retraction(start: 0, progress: 0.25), 0.25)
        XCTAssertEqual(MissionControlSwipeTracker.retraction(start: 0, progress: 1.08), 1)
    }

    func testSwipesThatMoveNoBarAreClamped() {
        // Swipe down while closed (App Exposé), or up while open.
        XCTAssertEqual(MissionControlSwipeTracker.retraction(start: 1, progress: 0.4), 1)
        XCTAssertEqual(MissionControlSwipeTracker.retraction(start: 0, progress: -0.4), 0)
    }

    func testSwipesFirstMovingTheWayNoBarCanGoMoveNoBar() {
        // Open, swiping up only pushes the windows back; closed, swiping down is App Exposé.
        XCTAssertFalse(MissionControlSwipeTracker.drivesBar(start: 0, progress: -0.05))
        XCTAssertFalse(MissionControlSwipeTracker.drivesBar(start: 1, progress: 0.05))
        XCTAssertTrue(MissionControlSwipeTracker.drivesBar(start: 0, progress: 0.05))
        XCTAssertTrue(MissionControlSwipeTracker.drivesBar(start: 1, progress: -0.05))
    }

    /// A swipe begun with Mission Control open leaves the bar from the fingers down, whichever way it then goes, until
    /// it is seen to close it; one up goes on leaving it to its lift, noted at the event's time, telling the labels.
    func testTheTrackerTellsASwipeUpWithMissionControlOpenFromItsStartToItsLift() {
        let tracker = MissionControlSwipeTracker()
        tracker.currentRetraction = { 0 }
        var told = 0
        tracker.onSwipe = { told += 1 }

        tracker.follow(phase: MissionControlSwipeTracker.phaseBegan, progress: -0.004, at: 10)
        XCTAssertEqual(tracker.state, .leavingBar(liftedAt: nil))
        tracker.follow(phase: MissionControlSwipeTracker.phaseChanged, progress: -0.008, at: 10.01)
        tracker.follow(phase: MissionControlSwipeTracker.phaseChanged, progress: -0.2, at: 10.15)
        XCTAssertEqual(tracker.state, .leavingBar(liftedAt: nil))
        XCTAssertTrue(tracker.isGestureActive)
        XCTAssertEqual(told, 0)

        tracker.follow(phase: MissionControlSwipeTracker.phaseEnded, progress: -0.33, at: 10.2)
        XCTAssertEqual(tracker.state, .leavingBar(liftedAt: 10.2))
        XCTAssertFalse(tracker.isGestureActive)
        XCTAssertEqual(told, 1)
        XCTAssertEqual(tracker.gestureBeganAt, 10)
    }

    /// A swipe down begun with Mission Control open leaves the bar until its first move past the threshold, which
    /// closes it; one let go before that has left the bar, lifted at the event's time.
    func testTheTrackerLeavesTheBarUntilASwipeDownIsSeenToCloseIt() {
        let tracker = MissionControlSwipeTracker()
        tracker.currentRetraction = { 0 }
        tracker.follow(phase: MissionControlSwipeTracker.phaseBegan, progress: 0.002, at: 10)
        tracker.follow(phase: MissionControlSwipeTracker.phaseChanged, progress: 0.008, at: 10.1)
        XCTAssertEqual(tracker.state, .leavingBar(liftedAt: nil))
        tracker.follow(phase: MissionControlSwipeTracker.phaseChanged, progress: 0.021, at: 10.16)
        guard case .swiping(let retraction) = tracker.state else { return XCTFail("\(tracker.state)") }
        XCTAssertEqual(retraction, 0.021, accuracy: 1e-9)

        tracker.settle()
        tracker.follow(phase: MissionControlSwipeTracker.phaseBegan, progress: 0.002, at: 11)
        tracker.follow(phase: MissionControlSwipeTracker.phaseChanged, progress: 0.008, at: 11.1)
        tracker.follow(phase: MissionControlSwipeTracker.phaseEnded, progress: 0.009, at: 11.2)
        XCTAssertEqual(tracker.state, .leavingBar(liftedAt: 11.2))
    }

    /// A swipe up begun with Mission Control closed opens it: it moves the bar and never leaves it.
    func testTheTrackerTakesASwipeUpWithMissionControlClosedForAnOpen() {
        let tracker = MissionControlSwipeTracker()
        tracker.follow(phase: MissionControlSwipeTracker.phaseBegan, progress: -0.004, at: 10)
        tracker.follow(phase: MissionControlSwipeTracker.phaseChanged, progress: -0.021, at: 10.02)
        guard case .swiping(let retraction) = tracker.state else { return XCTFail("\(tracker.state)") }
        XCTAssertEqual(retraction, 0.979, accuracy: 1e-9)
    }

    /// A swipe's events are timed by their own timestamps, the host's absolute time, which the system uptime counts:
    /// not by when the main thread hands them on.
    func testASwipeEventIsTimedByItsOwnTimestamp() throws {
        let sent = mach_absolute_time()
        let now = ProcessInfo.processInfo.systemUptime + 0.02
        let uptime = try XCTUnwrap(MissionControlSwipeTracker.uptime(ofTimestamp: sent, now: now))
        XCTAssertEqual(uptime, now - 0.02, accuracy: 0.005)
    }

    /// An event with no timestamp, as a synthetic one may have, or one not on the uptime's clock, gives no time.
    func testASwipeEventsTimestampNotItsOwnTimeGivesNone() {
        let ticksPerSecond = Double(mach_absolute_time()) / ProcessInfo.processInfo.systemUptime
        let now = ProcessInfo.processInfo.systemUptime
        XCTAssertNil(MissionControlSwipeTracker.uptime(ofTimestamp: 0, now: now))
        XCTAssertNil(MissionControlSwipeTracker.uptime(ofTimestamp: UInt64((now + 0.5) * ticksPerSecond), now: now))
        XCTAssertNil(MissionControlSwipeTracker.uptime(ofTimestamp: UInt64((now - 1.5) * ticksPerSecond), now: now))
    }

    // MARK: - What the screens show

    private func caption(_ number: Int, _ name: String) -> Caption {
        Caption(
            centre: CGPoint(x: CGFloat(number) * 200, y: 30), maxWidth: 180, index: number - 1,
            covers: "Desktop \(number)", name: name, colorHex: nil, spaceID: "\(number)")
    }

    /// A bar on `screen`, `retraction` of its height above its place at rest.
    private func bar(_ screen: CGRect, height: CGFloat = 40, retraction: CGFloat = 0, _ captions: [Caption])
        -> BarLayout {
        let lift = retraction * height
        return BarLayout(
            bar: nil, firstButton: nil,
            frame: CGRect(x: screen.minX, y: screen.minY - lift, width: screen.width, height: height),
            firstButtonX: nil, screen: screen, displayID: 1,
            captions: captions.map { caption in
                var lifted = caption
                lifted.centre.y -= lift
                return lifted
            })
    }

    private var mail: Caption { caption(1, "Mail") }

    /// A pattern wallpaper's fill colour describes itself with its address, different each time it is read.
    func testAFillColourIsDescribedTheSameEachTime() {
        let first = ScreenBackgrounds.describe(NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        XCTAssertEqual(first, ScreenBackgrounds.describe(NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1)))
        XCTAssertEqual(first, "0.200 0.400 0.600 1.000")
    }

    // MARK: - Motion

    /// Each motion runs from 0 to 1 without turning back on the way, though some overshoot a little and settle back.
    func testTimedMotionsRunFromStartToEnd() {
        for timing in [WindowManagerMotion.open, WindowManagerMotion.close, WindowManagerMotion.closeInColours,
                       WindowManagerMotion.closeInPlates, WindowManagerMotion.shift] {
            XCTAssertEqual(timing.progress(at: 10, from: 10), 0)
            XCTAssertEqual(timing.progress(at: timing.end(from: 10) + 0.001, from: 10), 1)
            var last: CGFloat = 0
            for step in 0...100 {
                let progress = timing.progress(at: 10 + timing.end(from: 0) * Double(step) / 100, from: 10)
                if last < 1 {
                    XCTAssertGreaterThanOrEqual(progress, last - 0.001, "\(timing) goes back at step \(step)")
                }
                XCTAssertLessThan(progress, 1.02, "\(timing) overshoots at step \(step)")
                last = progress
            }
        }
    }

    /// As Mission Control closes, macOS brings the menu bar back over its captions: the label windows would sit just
    /// above the host's windows over the bar, below the menu bar's, so it covers them too.
    func testTheLabelWindowsWouldSitAboveTheHostsWindowsAndBelowTheMenuBar() {
        let area = CGRect(x: 0, y: 0, width: 2560, height: 400)
        func window(_ layer: Int, _ pid: pid_t, _ bounds: CGRect, owner: String = "App") -> ListedWindow {
            ListedWindow(layer: layer, owner: owner, pid: pid, bounds: bounds, name: nil)
        }
        let host: pid_t = 50
        let bar = window(20, host, CGRect(x: 0, y: 0, width: 2560, height: 146), owner: "WindowManager")
        let wallpaper = window(-2147483624, host, CGRect(x: 0, y: 0, width: 2560, height: 1440), owner: "WindowManager")
        let atBottom = window(30, host, CGRect(x: 0, y: 1360, width: 2560, height: 80), owner: "WindowManager")
        let menuBar = window(24, 70, CGRect(x: 0, y: 0, width: 2560, height: 33), owner: "Window Server")
        let status = window(25, 80, CGRect(x: 2400, y: 0, width: 40, height: 33))
        let labels = window(MissionControlLabelOverlay.defaultLevel, 60, area, owner: "Spaceman")
        let app = window(0, 90, CGRect(x: 300, y: 200, width: 900, height: 700))
        func level(_ windows: [ListedWindow]?) -> Int {
            MissionControlLabelOverlay.level(windows: windows, over: [area], pid: host).level
        }
        XCTAssertEqual(level([labels, status, menuBar, bar, app, wallpaper, atBottom]), 21)
        // With the menu bar hidden while Mission Control is open, below the main menu's level.
        XCTAssertEqual(level([labels, bar, wallpaper]), 21)
        XCTAssertEqual(level([window(22, 70, CGRect(x: 0, y: 0, width: 2560, height: 33)), bar]), 21)
        // No room between them, no host window over the bar, or no list: over everything, as before.
        let defaultLevel = MissionControlLabelOverlay.defaultLevel
        XCTAssertEqual(level([window(23, host, bar.bounds), menuBar]), defaultLevel)
        XCTAssertEqual(level([window(23, host, bar.bounds)]), defaultLevel)
        XCTAssertEqual(level([window(1000, host, bar.bounds), menuBar]), defaultLevel)
        XCTAssertEqual(level([menuBar, app, atBottom]), defaultLevel)
        XCTAssertEqual(level(nil), defaultLevel)
        // Each window off the normal layer, and a count of the rest.
        XCTAssertEqual(MissionControlLabelOverlay.describe([menuBar, bar, app, atBottom], over: [area]),
                       "24 Window Server 0,0,2560,33; 20 WindowManager 0,0,2560,146; +1 at layer 0")
    }

    // MARK: - Labels never fade

    /// A screen off every display, so the overlay's windows show nothing while they are tested.
    private let offscreen = CGRect(x: -20000, y: -20000, width: 600, height: 300)

    /// A label in its space's colour on the off-screen screen.
    private var boxLabel: MissionControlLabel {
        var label = MissionControlLabel(
            name: "Mail", covers: "Desktop 1", maxWidth: 120, colorHex: "E5484D",
            centre: CGPoint(x: offscreen.minX + 100, y: offscreen.minY + 20), screen: offscreen, look: nil)
        label.travel = 44
        return label
    }

    /// Every layer the labels are drawn with takes no implicit action, for any change Core Animation would otherwise
    /// animate: a label is added, shown and hidden, moved and given new contents in one frame, never faded in.
    func testNoLayerTheLabelsAreDrawnWithTakesAnImplicitAction() {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        overlay.render([boxLabel], retraction: 0, slide: nil, held: [])
        overlay.render([], retraction: 0, slide: nil, held: [])
        overlay.render([boxLabel, boxLabel], retraction: 0.5, slide: nil, held: [])

        func tree(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(tree) }
        let layers = overlay.rootLayers.flatMap(tree)
        XCTAssertGreaterThanOrEqual(layers.count, 6)
        let keys = [kCAOnOrderIn, kCAOnOrderOut, kCATransition, "hidden", "opacity", "contents", "position",
                    "bounds", "backgroundColor", "sublayers", "string", "foregroundColor", "contentsRect"]
        for layer in layers {
            for key in keys {
                XCTAssertNil(layer.action(forKey: key), "\(type(of: layer)) takes an action for \(key)")
            }
        }
    }

    /// The current desktop's label, raised, is drawn above its neighbours, so no neighbour's plate cuts its pill; once
    /// another desktop is current, that one is.
    func testTheCurrentDesktopsLabelIsDrawnAboveItsNeighbours() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        let labels = { (raised: String) in
            ["1", "2", "3"].map { key -> MissionControlLabel in
                var label = self.boxLabel
                label.key = key
                label.raised = key == raised
                return label
            }
        }
        // Each label's layer, in the labels' order, on the layer that slides them.
        func heights() throws -> [CGFloat] {
            try XCTUnwrap(overlay.rootLayers.first?.sublayers?.first?.sublayers).map(\.zPosition)
        }

        overlay.render(labels("2"), retraction: 0, slide: nil, held: [])
        XCTAssertEqual(try heights(), [0, 1, 0])
        overlay.render(labels("3"), retraction: 0, slide: nil, held: [])
        XCTAssertEqual(try heights(), [0, 0, 1])
    }

    /// With nothing running, the windows are left as they were: the corner layer keeps its shade.
    func testTheWindowsAreLeftAsTheyWereWithNothingRunning() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        overlay.render([boxLabel], retraction: 0, slide: nil, held: [])
        let corner = try XCTUnwrap(overlay.rootLayers.first?.sublayers?.last)
        let still = corner.backgroundColor?.alpha
        overlay.render([boxLabel], retraction: 0, slide: nil, held: [])
        XCTAssertEqual(corner.backgroundColor?.alpha, still)
    }

    /// Moved up by a retraction, as the fingers hold or move the bar, the labels are lifted by exactly the retraction
    /// of their travel, between pixels as macOS's names are, not snapped to the nearest one.
    func testTheLabelsAreLiftedByTheExactFractionalRetraction() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        var label = boxLabel
        label.travel = 10
        overlay.render([label], retraction: 0, slide: nil, held: [])
        let rest = try XCTUnwrap(overlay.drawnLabels(at: 0).first).frame.minY
        for retraction: CGFloat in [0.03, 0.47, 0.81] {
            overlay.render([label], retraction: retraction, slide: nil, held: [])
            let lifted = try XCTUnwrap(overlay.drawnLabels(at: 0).first).frame.minY
            XCTAssertEqual(rest - lifted, retraction * 10, accuracy: 1e-9, "retraction \(retraction)")
        }
    }

    /// A slide leaves the labels at exactly its end's share of the travel, where its keyframes end, not snapped to a
    /// pixel: they would jump by the difference as the slide is taken off.
    func testASlideLeavesTheLabelsAtItsExactEnd() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        var label = boxLabel
        label.travel = 10.3
        let slide = TimedSlide(timing: WindowManagerMotion.close, reference: 50, from: 0, to: 0.5)
        overlay.render([label], retraction: 0, slide: slide, held: [])
        let slider = try XCTUnwrap(overlay.rootLayers.first?.sublayers?.first)
        XCTAssertEqual(slider.position.y, 5.15, accuracy: 1e-9)
    }

    /// At rest, a label placed between pixels is drawn on whole ones, so its text stays crisp.
    func testAtRestTheLabelsSitOnWholePixels() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        let label = MissionControlLabel(
            name: "Mail", covers: "Desktop 1", maxWidth: 120, colorHex: "E5484D",
            centre: CGPoint(x: offscreen.minX + 100.3, y: offscreen.minY + 20.3), screen: offscreen, look: nil)
        overlay.render([label], retraction: 0, slide: nil, held: [])
        let frame = try XCTUnwrap(overlay.drawnLabels(at: 0).first).frame
        // Whole device pixels at 1x or 2x: on half points at least.
        XCTAssertEqual(frame.minX * 2, (frame.minX * 2).rounded(), accuracy: 1e-9)
        XCTAssertEqual(frame.minY * 2, (frame.minY * 2).rounded(), accuracy: 1e-9)
    }

    /// Hiding the labels leaves their windows in, empty: a window ordered back in as Mission Control opens on macOS 27
    /// shows late and fades in. Only closing them takes them out.
    func testHidingTheLabelsKeepsTheirWindowsInUntilClosed() {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        overlay.prepare(screens: [offscreen])
        XCTAssertTrue(overlay.isShowing)
        overlay.render([boxLabel], retraction: 0, slide: nil, held: [])
        overlay.hide()
        XCTAssertTrue(overlay.isShowing)
        XCTAssertEqual(overlay.drawnLabels(at: 0), [])
        overlay.close()
        XCTAssertFalse(overlay.isShowing)
    }

    /// Hidden, the windows are clear as well as empty, an empty window drawn meanwhile too; the first labels shown give
    /// them back their all-but-transparent shade.
    func testHiddenTheWindowsAreClearUntilLabelsShowAgain() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        overlay.render([boxLabel], retraction: 0, slide: nil, held: [])
        let root = try XCTUnwrap(overlay.rootLayers.first)
        func shade() -> CGFloat { root.backgroundColor?.alpha ?? 0 }
        XCTAssertGreaterThan(shade(), 0)

        overlay.hide()
        XCTAssertEqual(shade(), 0)
        overlay.render([], retraction: 0, slide: nil, held: [offscreen])
        XCTAssertEqual(shade(), 0)

        overlay.render([boxLabel], retraction: 0, slide: nil, held: [])
        XCTAssertGreaterThan(shade(), 0)
        XCTAssertLessThanOrEqual(shade(), 2 / 255 + 1e-6)
    }

    /// The label window's opacity as the window server has it now, the run loop not turned since the overlay set it.
    private func serverAlpha(of overlay: MissionControlLabelOverlay) throws -> Double {
        let id = try XCTUnwrap(overlay.windowIDs.first)
        return try XCTUnwrap(WindowServerState.of(id), "window \(id) not listed").alpha
    }

    /// Hidden, the windows are made clear at the window server at once, not only emptied, and kept in: on macOS 27 the
    /// window server was seen to show emptied labels on the desktop for up to 0.4s as Mission Control closed. A hide
    /// says whether it took labels off.
    func testHidingMakesTheWindowsClearAtTheWindowServerAtOnce() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        overlay.render([boxLabel], retraction: 0, slide: nil, held: [])
        XCTAssertEqual(try serverAlpha(of: overlay), 1)

        XCTAssertTrue(overlay.hide())
        XCTAssertEqual(try serverAlpha(of: overlay), 0)
        XCTAssertTrue(overlay.isShowing)
        XCTAssertFalse(overlay.hide(), "nothing left to take off")
        XCTAssertEqual(try serverAlpha(of: overlay), 0)
    }

    /// A window with no label to show is clear at the window server: made for a screen, prepared, held empty by a
    /// hidden motion, or left with none; given labels, it is opaque again.
    func testAWindowIsClearWhileItHasNoLabelAndOpaqueWithLabels() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        overlay.prepare(screens: [offscreen])
        XCTAssertEqual(try serverAlpha(of: overlay), 0, "prepared")

        overlay.render([boxLabel], retraction: 0, slide: nil, held: [])
        XCTAssertEqual(try serverAlpha(of: overlay), 1, "labelled")
        overlay.render([], retraction: 0, slide: nil, held: [offscreen])
        XCTAssertEqual(try serverAlpha(of: overlay), 0, "held")
        overlay.render([boxLabel], retraction: 0, slide: nil, held: [])
        XCTAssertEqual(try serverAlpha(of: overlay), 1, "labelled again")
        overlay.render([], retraction: 0, slide: nil, held: [])
        XCTAssertEqual(try serverAlpha(of: overlay), 0, "left with none")
    }

    /// Prepared again, as each session starts, a window already in is left where it is: ordered again, macOS 27 may
    /// fade it in afresh.
    func testPreparingAgainLeavesAWindowAlreadyInWhereItIs() {
        var ordered = 0
        let overlay = MissionControlLabelOverlay { window in
            ordered += 1
            window.orderFrontRegardless()
        }
        defer { overlay.close() }
        overlay.prepare(screens: [offscreen])
        XCTAssertEqual(ordered, 1)
        XCTAssertTrue(overlay.isShowing)

        overlay.prepare(screens: [offscreen])
        XCTAssertEqual(ordered, 1)
    }

    func testASlidesKeyframesFollowItsCurve() {
        let slide = TimedSlide(timing: WindowManagerMotion.close, reference: 50, from: 0.2, to: 1)
        let frames = slide.keyframes(steps: 60)
        XCTAssertEqual(frames.count, 61)
        XCTAssertEqual(frames[0], 0.2, accuracy: 1e-9)
        XCTAssertEqual(frames[60], 1, accuracy: 1e-9)
        for step in 0...60 {
            let time = slide.start + slide.timing.duration * Double(step) / 60
            XCTAssertEqual(frames[step], slide.retraction(at: time), accuracy: 1e-6)
        }
    }

    func testThumbnailsMovingTogetherCountAsASidewaysShift() {
        let old = [CGPoint(x: 100, y: 130), CGPoint(x: 274, y: 130), CGPoint(x: 448, y: 130)]
        XCTAssertEqual(MissionControlLabels.uniformShift(from: old, to: old.map { CGPoint(x: $0.x - 8, y: $0.y) }), -8)
        XCTAssertEqual(MissionControlLabels.uniformShift(from: old, to: old), 0)
        // Growing thumbnails spread out instead.
        let spread = [CGPoint(x: 100, y: 130), CGPoint(x: 290, y: 130), CGPoint(x: 480, y: 130)]
        XCTAssertNil(MissionControlLabels.uniformShift(from: old, to: spread))
        XCTAssertNil(MissionControlLabels.uniformShift(from: old, to: Array(old.prefix(2))))
    }

    func testASidewaysShiftSlidesFromWhereTheLabelsWereToTheirNewPlaces() {
        let shift = TimedShift(timing: WindowManagerMotion.shift, reference: 10, from: 8)
        XCTAssertEqual(shift.offset(at: 10), 8)
        XCTAssertEqual(shift.offset(at: WindowManagerMotion.shift.end(from: 10)), 0, accuracy: 1e-9)
        let frames = shift.keyframes(steps: 20)
        XCTAssertEqual(frames.first, 8)
        XCTAssertEqual(frames.last ?? 1, 0, accuracy: 1e-9)
        XCTAssertGreaterThan(frames.min() ?? -8, -8 * 0.06, "overshoots")
    }

    func testALabelsMoveRunsFromItsOffsetToWhereItIsPlaced() {
        let timing = MoveTiming(x: WindowManagerMotion.growAcross, y: WindowManagerMotion.growDown)
        let move = TimedMove(timing: timing, reference: 10, from: CGVector(dx: -40, dy: -112))
        let frames = move.keyframes(steps: 20)
        XCTAssertEqual(frames.first?.dx ?? 0, -40, accuracy: 1e-6)
        XCTAssertEqual(frames.first?.dy ?? 0, -112, accuracy: 1e-6)
        XCTAssertEqual(frames.last?.dx ?? 1, 0, accuracy: 1e-9)
        XCTAssertEqual(frames.last?.dy ?? 1, 0, accuracy: 1e-9)
        XCTAssertEqual(move.start, 10 + timing.delay, accuracy: 1e-9)
        XCTAssertFalse(move.isFinished(at: move.start))
        XCTAssertTrue(move.isFinished(at: timing.end(from: 10)))
    }

    func testCubicBezierMatchesKnownCurves() {
        // cubic-bezier(0, 0, 1, 1) is a straight line; ease-in-out is symmetric about the middle.
        XCTAssertEqual(CubicBezier(0, 0, 1, 1).value(at: 0.3), 0.3, accuracy: 0.0001)
        XCTAssertEqual(CubicBezier(0.42, 0, 0.58, 1).value(at: 0.5), 0.5, accuracy: 0.0001)
        XCTAssertEqual(CubicBezier(0.42, 0, 0.58, 1).value(at: 0.2) + CubicBezier(0.42, 0, 0.58, 1).value(at: 0.8),
                       1, accuracy: 0.0001)
        XCTAssertEqual(CubicBezier(0.42, 0, 0.58, 1).value(at: -1), 0)
        XCTAssertEqual(CubicBezier(0.42, 0, 0.58, 1).value(at: 2), 1)
    }

    func testAReplayedOpenSlidesTheBarIn() {
        let open = TimedSlide(timing: WindowManagerMotion.open, reference: 100, from: 1, to: 0)
        XCTAssertEqual(open.retraction(at: 100), 1)
        XCTAssertEqual(open.retraction(at: WindowManagerMotion.open.end(from: 100)), 0, accuracy: 1e-9)
        XCTAssertFalse(open.isFinished(at: 100.1))
        XCTAssertTrue(open.isFinished(at: WindowManagerMotion.open.end(from: 100)))
        let onItsWay = open.retraction(at: 100 + WindowManagerMotion.open.delay + 0.05)
        XCTAssertGreaterThan(onItsWay, 0.1)
        XCTAssertLessThan(onItsWay, 0.9)
    }

    func testTheLiftingSpeedIsMeasuredOverTheLastFewFrames() {
        let samples: [(time: TimeInterval, retraction: CGFloat)] = [(0, 1), (0.02, 0.9), (0.04, 0.8), (0.06, 0.7)]
        XCTAssertEqual(MissionControlSwipeTracker.velocity(of: samples), -5, accuracy: 0.0001)
        XCTAssertEqual(MissionControlSwipeTracker.velocity(of: [(0, 1)]), 0)
    }

    /// The lifting speed is measured from the earliest report within 50ms of the last, as `swipe_follow.py` measures
    /// it: one older than that, however close, plays no part.
    func testTheLiftingSpeedCountsOnlyTheReportsWithinTheLast50ms() {
        let samples: [(time: TimeInterval, retraction: CGFloat)] = [(0, 1), (0.015, 0.98), (0.035, 0.9), (0.07, 0.7)]
        XCTAssertEqual(MissionControlSwipeTracker.velocity(of: samples), -0.2 / 0.035, accuracy: 0.0001)
    }

    // MARK: - Which spaces get a label

    func testOnlySpaceColorsLabelsUnnamedSpaces() {
        XCTAssertTrue(MissionControlLabelStyle.spaceColors.labelsUnnamed)
        XCTAssertFalse(MissionControlLabelStyle.nativeLook.labelsUnnamed)
    }

    /// Mail, named in red; a space with only a colour; and one with no stored entry.
    private let storedNames = [
        "11": SpaceNameInfo(spaceNum: 1, spaceName: "Mail", spaceLabel: "1", colorHex: "FF0000"),
        "12": SpaceNameInfo(spaceNum: 2, spaceName: SpaceObserver.unnamedSpaceName, spaceLabel: "2",
                            colorHex: "00FF00"),
    ]

    private func thumbnails(_ titles: [String], spacing: CGFloat = 100) -> [AXButton] {
        let element = AXUIElementCreateApplication(getpid())
        return titles.indices.map { index in
            (element, CGRect(x: CGFloat(index + 1) * spacing, y: 0, width: 80, height: 24), titles[index])
        }
    }

    /// The bar `thumbnails` sit in: a names row across the primary.
    private let namesBar = CGRect(x: 0, y: 0, width: 2560, height: 40)

    private func matchedCaptions(
        labelsUnnamed: Bool, titles: [String] = ["Desktop 1", "Desktop 2", "Desktop 3"]
    ) -> [Caption] {
        CaptionMatcher.captions(
            thumbnails(titles), in: namesBar, spaceIDs: ["11", "12", "13"], labelsUnnamed: labelsUnnamed,
            storedNames: storedNames, geometry: geometry
        ).captions
    }

    func testInSpaceColorsAnUnnamedSpaceIsLabelledWithItsCaptionAndColour() throws {
        let caption = try XCTUnwrap(matchedCaptions(labelsUnnamed: true).first { $0.spaceID == "12" })
        XCTAssertEqual(caption.name, "Desktop 2")
        XCTAssertEqual(caption.covers, "Desktop 2")
        XCTAssertEqual(caption.colorHex, "00FF00")
    }

    func testInSpaceColorsASpaceWithNoEntryIsLabelledWithItsCaptionAndNoColour() throws {
        let caption = try XCTUnwrap(matchedCaptions(labelsUnnamed: true).first { $0.spaceID == "13" })
        XCTAssertEqual(caption.name, "Desktop 3")
        XCTAssertNil(caption.colorHex)
    }

    func testAnUnnamedSpaceWithNoCaptionTitleGetsNoLabel() {
        let captions = matchedCaptions(labelsUnnamed: true, titles: ["Desktop 1", "", "Desktop 3"])
        XCTAssertEqual(captions.map(\.spaceID), ["11", "13"])
    }

    func testAnEmptyNameCountsAsUnnamed() {
        let named = ["1": SpaceNameInfo(spaceNum: 1, spaceName: "", spaceLabel: "1")]
        let match = { (labelsUnnamed: Bool) in
            CaptionMatcher.captions(
                self.thumbnails(["Desktop 1"]), in: self.namesBar, spaceIDs: ["1"], labelsUnnamed: labelsUnnamed,
                storedNames: named, geometry: self.geometry
            ).captions
        }
        XCTAssertEqual(match(true).map(\.name), ["Desktop 1"])
        XCTAssertTrue(match(false).isEmpty)
    }

    func testInTheNativeLookUnnamedSpacesKeepTheirNativeCaptions() {
        XCTAssertEqual(matchedCaptions(labelsUnnamed: false).map(\.spaceID), ["11"])
    }

    func testANamedSpaceShowsItsNameInEitherStyle() throws {
        for labelsUnnamed in [true, false] {
            let caption = try XCTUnwrap(matchedCaptions(labelsUnnamed: labelsUnnamed).first { $0.spaceID == "11" })
            XCTAssertEqual(caption.name, "Mail")
            XCTAssertEqual(caption.covers, "Desktop 1")
            XCTAssertEqual(caption.colorHex, "FF0000")
        }
    }

    /// A reader matches a bar with the spaces of its screen's display, asked for by its UUID, and then the names
    /// stored, both from its world; it keeps the spaces only as many as the thumbnails.
    func testAReaderMatchesABarWithItsDisplaysSpacesThenTheNamesStored() {
        var asked: [String] = []
        let matcher = CaptionMatcher(
            geometry: geometry,
            spaceOrder: { uuid in
                asked.append("spaces of \(uuid ?? "none")")
                return ["11", "12", "13"]
            },
            storedNames: {
                asked.append("names")
                return self.storedNames
            })
        let screen = ScreenInfo(frame: primary, displayID: 1, uuid: "PRIMARY", scale: 2)

        let matched = matcher.captions(thumbnails(["Desktop 1", "Desktop 2", "Desktop 3"]), in: namesBar, on: screen,
                                       labelsUnnamed: false)
        XCTAssertEqual(asked, ["spaces of PRIMARY", "names"])
        XCTAssertEqual(matched.spaceIDs, ["11", "12", "13"])
        XCTAssertEqual(matched.captions.map(\.name), ["Mail"])
        XCTAssertNil(matched.mismatch)

        let fewer = matcher.captions(
            thumbnails(["Desktop 1", "Desktop 2"]), in: namesBar, on: screen, labelsUnnamed: false)
        XCTAssertEqual(fewer.spaceIDs, [])
        XCTAssertEqual(fewer.mismatch, "2 thumbnails but 3 spaces")
    }

    /// Two full-screen windows of one app share a title: each caption knows its own thumbnail.
    func testCaptionsKnowTheirThumbnailsWhenTitlesRepeat() {
        let captions = matchedCaptions(labelsUnnamed: true, titles: ["Safari", "Safari", "Desktop 3"])
        XCTAssertEqual(captions.map(\.index), [0, 1, 2])
        XCTAssertEqual(captions.map(\.spaceID), ["11", "12", "13"])
    }

    /// A names row of `titles` showing `spaceIDs`, its captions matched in the native look.
    private func measuredBar(
        _ titles: [String], spaceIDs: [String], labelsUnnamed: Bool = false, spacing: CGFloat = 100
    ) -> BarLayout {
        let found = thumbnails(titles, spacing: spacing)
        return BarLayout(
            bar: nil, firstButton: nil, frame: namesBar, firstButtonX: nil,
            screen: primary, displayID: 1,
            captions: CaptionMatcher.captions(
                found, in: namesBar, spaceIDs: spaceIDs, labelsUnnamed: labelsUnnamed, storedNames: storedNames,
                geometry: geometry).captions,
            buttons: found.map { ($0.element, $0.title, $0.frame) }, spaceIDs: spaceIDs)
    }

    func testAKeptLayoutIsRematchedInTheNewSessionsStyle() {
        let native = measuredBar(["Desktop 1", "Desktop 2", "Desktop 3"], spaceIDs: ["11", "12", "13"])
        XCTAssertEqual(native.captions.map(\.spaceID), ["11"])
        let colours = native.rematched(
            labelsUnnamed: true, storedNames: storedNames, geometry: geometry)
        XCTAssertEqual(colours.captions.map(\.name), ["Mail", "Desktop 2", "Desktop 3"])
        XCTAssertEqual(colours.captions.map(\.centre), matchedCaptions(labelsUnnamed: true).map(\.centre))
        XCTAssertEqual(
            colours.rematched(
                labelsUnnamed: false, storedNames: storedNames, geometry: geometry
            ).captions.map(\.spaceID),
            ["11"])
    }

    // MARK: - The current desktop's pill

    /// The host selects the third thumbnail; drawn as the first is removed, its label is renumbered second.
    func testTheCurrentDesktopIsToldBySpaceNotPlace() {
        let measured = measuredBar(["Desktop 1", "Desktop 2", "Desktop 3"], spaceIDs: ["1", "2", "3"])
        var third = caption(3, "Notes")
        third.index = 1
        var second = caption(2, "Code")
        second.index = 0
        let current = { (caption: Caption) in
            MissionControlLabels.isCurrent(caption, selected: 2, on: measured, currentSpaceIDs: ["2"])
        }
        XCTAssertTrue(current(third))
        XCTAssertFalse(current(second))
    }

    func testASelectionWhoseSpaceIsUnknownHasNoPill() {
        let unknown = measuredBar(["Desktop 1", "Desktop 2"], spaceIDs: [])
        XCTAssertFalse(MissionControlLabels.isCurrent(caption(1, "Mail"), selected: 0, on: unknown,
                                                      currentSpaceIDs: ["1"]))
    }

    func testWithoutASelectionMacOSsCurrentSpaceHasThePill() {
        let measured = measuredBar(["Desktop 1", "Desktop 2"], spaceIDs: ["1", "2"])
        XCTAssertTrue(MissionControlLabels.isCurrent(caption(2, "Code"), selected: nil, on: measured,
                                                     currentSpaceIDs: ["2"]))
        XCTAssertFalse(MissionControlLabels.isCurrent(caption(1, "Mail"), selected: nil, on: measured,
                                                      currentSpaceIDs: ["2"]))
    }

    // MARK: - Magnification

    /// An expanded bar of `count` thumbnails too many to show at their full size, 127pt wide at a 152pt pitch, those in
    /// `widths` resized about their middles, each labelled.
    private func thumbnailBar(
        count: Int = 16, height: CGFloat = 146, widths: [Int: CGFloat] = [:], on screen: CGRect? = nil
    ) -> BarLayout {
        let screen = screen ?? primary
        let element = AXUIElementCreateApplication(getpid())
        let buttons = (0..<count).map { index -> (element: AXUIElement, title: String, frame: CGRect) in
            let width = widths[index] ?? 127
            let midX = screen.minX + 100 + CGFloat(index) * 152
            let thumbnailHeight: CGFloat = height > WindowManagerRow.namesHeightLimit ? 77 : 24
            return (element, "Desktop \(index + 1)",
                    CGRect(x: midX - width / 2, y: screen.minY + 8, width: width, height: thumbnailHeight))
        }
        let frame = CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: height)
        let centres = geometry.captionCentres(below: buttons.map(\.frame), on: frame)
        let captions = buttons.indices.map { index in
            Caption(centre: centres[index], maxWidth: 148,
                    index: index, covers: buttons[index].title, name: "Space \(index + 1)", colorHex: nil,
                    spaceID: "\(index + 1)")
        }
        return BarLayout(
            bar: nil, firstButton: nil, frame: frame, firstButtonX: nil, screen: screen,
            displayID: screen == primary ? 1 : 2, captions: captions,
            buttons: buttons, spaceIDs: captions.map(\.spaceID))
    }

    /// Where the thumbnails went before is in their screen's frame as it was: once the screens are rearranged, or a
    /// display's resolution changes, it would replay a grow, or a desktop coming or going, off the thumbnails.
    func testThumbnailsPlacesSeenBeforeAreTakenOnlyWhileTheirScreenIsWhereItWas() {
        let seen = thumbnailBar(on: builtIn)
        let layouts = [BarKey.Layout(display: seen.displayID, count: 16): seen.atRest()]
        func known(_ count: Int, on screen: CGRect) -> BarLayout? {
            MissionControlLabels.knownLayout(of: count, on: thumbnailBar(height: 40, on: screen), in: layouts)
        }
        XCTAssertEqual(known(16, on: builtIn)?.buttons.count, 16)
        XCTAssertNil(known(15, on: builtIn))
        XCTAssertNil(known(16, on: builtIn.offsetBy(dx: -builtIn.width - primary.width, dy: 0)))
        XCTAssertNil(known(16, on: CGRect(x: builtIn.minX, y: builtIn.minY, width: 1512, height: 982)))
    }

    /// The sixth thumbnail hovered and grown, its neighbours resized.
    private let magnifiedWidths: [Int: CGFloat] = [4: 104, 5: 164, 6: 104]
    private var magnifiedBar: BarLayout { thumbnailBar(widths: magnifiedWidths) }
    private func middle(of place: Int, on bar: BarLayout) -> CGFloat { bar.buttons[place].frame.midX }

    /// `bar`'s labels shown, as `ShownLabels.on` has them.
    private func shownLabels(
        on bar: BarLayout, magnifies: Bool, pointer: CGPoint?, keeping kept: Int? = nil
    ) -> ShownLabels {
        ShownLabels.on(bar, geometry: geometry, magnifies: magnifies, pointer: pointer, keeping: kept)
    }

    /// A session that ended with a bar grown into thumbnails, as when one is clicked, opens the next on its bar of
    /// names, as macOS does: the slide in shows every name, not the none a magnifying bar shows unhovered.
    func testMissionControlOpensOnEachBarsNamesThoughTheLastSessionEndedGrown() {
        let names = thumbnailBar(height: 40)
        let grownElsewhere = thumbnailBar(on: builtIn)
        let opening = MissionControlLabels.openingLayouts(
            kept: [thumbnailBar(), grownElsewhere, thumbnailBar(count: 3, height: 40, on: builtIn)],
            namesRows: [names.displayID: names], geometry: geometry)
        XCTAssertEqual(opening.map(\.frame.height), [40, 146, 40])
        XCTAssertEqual(opening.map(\.buttons.count), [16, 16, 3])
    }

    /// Whether `bar` shows thumbnails differing in width, as `BarMagnification` tells it.
    private func showsMagnification(_ bar: BarLayout) -> Bool {
        BarMagnification(geometry: geometry).showsMagnification(bar)
    }

    func testThumbnailsOfOneWidthDoNotMagnify() {
        XCTAssertFalse(showsMagnification(thumbnailBar()))
        let withinTolerance = thumbnailBar(widths: [5: 127 + BarMagnification.widthTolerance])
        XCTAssertFalse(showsMagnification(withinTolerance))
    }

    func testThumbnailsDifferingInWidthBeyondTheToleranceMagnify() {
        XCTAssertTrue(showsMagnification(magnifiedBar))
        let justBeyond = thumbnailBar(widths: [5: 127 + BarMagnification.widthTolerance + 0.5])
        XCTAssertTrue(showsMagnification(justBeyond))
    }

    func testABarOfNamesNeverMagnifies() {
        XCTAssertFalse(showsMagnification(thumbnailBar(height: 40, widths: magnifiedWidths)))
    }

    /// Over the sixth thumbnail, the one `magnifiedBar` has grown.
    private var overSixth: CGPoint { CGPoint(x: middle(of: 5, on: magnifiedBar), y: 60) }

    /// Learning that magnifies from `magnifiedBar`, hovered, at time 10.
    private func learnedToMagnify() -> BarMagnification {
        var magnification = BarMagnification(geometry: geometry)
        _ = magnification.learn(from: magnifiedBar, read: 10, pointer: overSixth, at: 10)
        return magnification
    }

    /// A later session's bar, with no thumbnail yet magnified, is known to magnify from its first report.
    func testABarFoundToMagnifyIsRememberedByScreenAndCount() {
        var magnification = BarMagnification(geometry: geometry)
        XCTAssertNil(magnification.learn(from: thumbnailBar(), read: 10, pointer: overSixth, at: 10))
        XCTAssertFalse(magnification.magnifies(thumbnailBar()))
        XCTAssertEqual(magnification.learn(from: magnifiedBar, read: 10.02, pointer: overSixth, at: 10.02), .magnifies)
        XCTAssertNil(magnification.learn(from: magnifiedBar, read: 10.04, pointer: overSixth, at: 10.04))
        XCTAssertTrue(magnification.magnifies(thumbnailBar()))
        XCTAssertFalse(magnification.magnifies(thumbnailBar(count: 15)))
        XCTAssertFalse(magnification.magnifies(thumbnailBar(count: 11, on: builtIn)))
    }

    /// A thumbnail grown for some other reason, such as a window dragged onto it, tells nothing with the
    /// pointer off the bar.
    func testWidthsTellNothingWithThePointerOffTheBar() {
        var magnification = BarMagnification(geometry: geometry)
        let below = CGPoint(x: overSixth.x, y: 400)
        XCTAssertNil(magnification.learn(from: magnifiedBar, read: 10, pointer: below, at: 10))
        XCTAssertNil(magnification.learn(from: magnifiedBar, read: 10, pointer: nil, at: 10))
        XCTAssertFalse(magnification.magnifies(magnifiedBar))
    }

    /// The bar's top margin and caption row may not magnify: only the pointer on a thumbnail itself tells.
    func testEvenWidthsTellNothingWithThePointerOffTheThumbnailsThemselves() {
        var magnification = BarMagnification(geometry: geometry)
        let even = thumbnailBar()
        let thumbnail = even.buttons[5].frame
        for pointer in [CGPoint(x: thumbnail.midX, y: thumbnail.maxY + 5), CGPoint(x: thumbnail.midX, y: 2)] {
            XCTAssertNil(magnification.learn(from: even, read: 10, pointer: pointer, at: 10))
            XCTAssertNil(magnification.learn(from: even, read: 11, pointer: pointer, at: 11))
        }
        XCTAssertTrue(magnification.follows(even))
    }

    /// A host slow to answer leaves a reading from before the pointer came onto the thumbnail: only a reading
    /// taken long enough after tells.
    func testEvenWidthsCountOnlyInReadingsTakenAfterThePointerArrived() {
        var magnification = BarMagnification(geometry: geometry)
        let even = thumbnailBar()
        XCTAssertNil(magnification.learn(from: even, read: 9.9, pointer: overSixth, at: 10))
        XCTAssertNil(magnification.learn(from: even, read: 9.9, pointer: overSixth, at: 10.5))
        XCTAssertNil(magnification.learn(from: even, read: 10.25, pointer: overSixth, at: 10.6))
        XCTAssertEqual(magnification.learn(from: even, read: 10.3, pointer: overSixth, at: 10.62), .doesNotMagnify)
    }

    /// Measured still landing, the bar never matches its measurement once at rest: measured again then, but
    /// not while it moves.
    func testABarAtRestOffWhereItWasMeasuredIsMeasuredAgain() {
        let bar = thumbnailBar()
        let landed = bar.frame.offsetBy(dx: 0, dy: 3)
        XCTAssertTrue(bar.restsOffItsPlace(now: landed, before: landed.offsetBy(dx: 0, dy: 0.3)))
        XCTAssertFalse(bar.restsOffItsPlace(now: landed, before: landed.offsetBy(dx: 0, dy: -4)))
        XCTAssertFalse(bar.restsOffItsPlace(now: landed, before: nil))
        XCTAssertFalse(bar.restsOffItsPlace(now: bar.frame, before: bar.frame))
    }

    func testThumbnailsOfOneWidthUnderThePointerForAWhileDoNotMagnify() {
        var magnification = BarMagnification(geometry: geometry)
        let even = thumbnailBar()
        let settled = 10 + BarMagnification.evenWidthsTime
        XCTAssertNil(magnification.learn(from: even, read: 10, pointer: overSixth, at: 10))
        let justShort = settled - 0.01
        XCTAssertNil(magnification.learn(from: even, read: justShort, pointer: overSixth, at: justShort))
        XCTAssertEqual(magnification.learn(from: even, read: settled, pointer: overSixth, at: settled),
                       .doesNotMagnify)
        XCTAssertFalse(magnification.magnifies(even))
        XCTAssertFalse(magnification.follows(even))
    }

    /// A run of even widths counts only unbroken, with the pointer over a thumbnail and nothing else moving
    /// them.
    func testARunOfEvenWidthsStartsAgainWhenBroken() {
        var magnification = BarMagnification(geometry: geometry)
        let even = thumbnailBar()
        let frames = even.buttons.map(\.frame)
        let inGap = CGPoint(x: (frames[5].maxX + frames[6].minX) / 2, y: 60)
        _ = magnification.learn(from: even, read: 10, pointer: overSixth, at: 10)
        XCTAssertNil(magnification.learn(from: even, read: 10.2, pointer: inGap, at: 10.2))
        XCTAssertNil(magnification.learn(from: even, read: 10.35, pointer: overSixth, at: 10.35))
        magnification.interrupt()
        XCTAssertNil(magnification.learn(from: even, read: 10.6, pointer: overSixth, at: 10.6))
        XCTAssertNil(magnification.learn(from: even, read: 10.8, pointer: overSixth, at: 10.8))
        XCTAssertEqual(magnification.learn(from: even, read: 10.9, pointer: overSixth, at: 10.9), .doesNotMagnify)
    }

    func testEvenWidthsUndoAWrongGuessThatABarMagnifies() {
        var magnification = learnedToMagnify()
        let even = thumbnailBar()
        _ = magnification.learn(from: even, read: 11, pointer: overSixth, at: 11)
        XCTAssertEqual(magnification.learn(from: even, read: 11.3, pointer: overSixth, at: 11.3), .doesNotMagnify)
        XCTAssertFalse(magnification.magnifies(magnifiedBar))
    }

    /// Thumbnails not yet known are followed one by one, so one reading tells; those known not to magnify,
    /// and bars of names, never are.
    func testOnlyThumbnailsThatMagnifyOrAreNotYetKnownAreFollowed() {
        var magnification = BarMagnification(geometry: geometry)
        XCTAssertTrue(magnification.follows(thumbnailBar()))
        XCTAssertFalse(magnification.follows(thumbnailBar(height: 40)))
        _ = magnification.learn(from: magnifiedBar, read: 10, pointer: overSixth, at: 10)
        XCTAssertTrue(magnification.follows(thumbnailBar()))
        let fifteen = thumbnailBar(count: 15)
        _ = magnification.learn(from: fifteen, read: 10, pointer: overSixth, at: 10)
        _ = magnification.learn(from: fifteen, read: 10.3, pointer: overSixth, at: 10.3)
        XCTAssertFalse(magnification.follows(fifteen))
    }

    func testFifteenDesktopsShowEveryLabelWhereverThePointerIs() {
        var magnification = learnedToMagnify()
        let fifteen = thumbnailBar(count: 15)
        XCTAssertNil(magnification.learn(from: fifteen, read: 10, pointer: overSixth, at: 10))
        for pointer in [CGPoint(x: middle(of: 5, on: fifteen), y: 60), CGPoint(x: 5, y: 60), CGPoint(x: 900, y: 700)] {
            let shown = shownLabels(on: fifteen, magnifies: magnification.magnifies(fifteen), pointer: pointer)
            XCTAssertEqual(shown, .all)
            XCTAssertEqual(fifteen.captions.filter(shown.shows).count, 15)
        }
    }

    func testABarOfNamesShowsEveryLabelThoughItsThumbnailsMagnify() {
        let magnification = learnedToMagnify()
        let names = thumbnailBar(height: 40)
        XCTAssertFalse(magnification.magnifies(names))
        XCTAssertEqual(shownLabels(on: names, magnifies: magnification.magnifies(names),
                                   pointer: CGPoint(x: 400, y: 20)), .all)
    }

    /// The sixth thumbnail hovered, re-read as it grows and its neighbours shrink.
    func testReReadThumbnailsMoveTheirCaptionsUnderThemAtTheWidthsLeft() throws {
        let bar = thumbnailBar()
        let frames = magnifiedBar.buttons.map(\.frame)
        let followed = try XCTUnwrap(
            bar.following(count: 16, frames: frames))
        XCTAssertEqual(followed.buttons.map(\.frame), frames)
        XCTAssertEqual(followed.captions.map(\.centre), geometry.captionCentres(below: frames, on: bar.frame))
        XCTAssertEqual(followed.captions.map(\.spaceID), bar.captions.map(\.spaceID))
        let centres = frames.map(\.midX)
        XCTAssertEqual(followed.captions[5].maxWidth, min(centres[5] - centres[4], centres[6] - centres[5])
                       - CaptionMatcher.labelGap)
        XCTAssertEqual(followed.captions[0].maxWidth, centres[1] - centres[0] - CaptionMatcher.labelGap)
    }

    /// Only the labelled thumbnails have captions: each keeps its own thumbnail's place.
    func testReReadThumbnailsMoveOnlyTheCaptionsThereAre() throws {
        var bar = thumbnailBar()
        bar.captions = [bar.captions[2], bar.captions[9]]
        let frames = magnifiedBar.buttons.map(\.frame)
        let followed = try XCTUnwrap(
            bar.following(count: 16, frames: frames))
        XCTAssertEqual(followed.captions.map(\.centre),
                       [2, 9].map { geometry.captionCentres(below: frames, on: bar.frame)[$0] })
    }

    func testThumbnailsThatCannotBeReReadOrChangedInNumberAreMeasuredAgain() {
        let bar = thumbnailBar()
        let frames = magnifiedBar.buttons.map(\.frame)
        XCTAssertNil(bar.following(count: 16, frames: nil))
        XCTAssertNil(bar.following(count: nil, frames: frames))
        XCTAssertNil(bar.following(count: 17, frames: frames))
        XCTAssertNil(bar.following(count: 16, frames: Array(frames.dropLast())))
    }

    /// So the reader's test for the strip sliding compares with the thumbnails as last read.
    func testReReadThumbnailsMoveTheFirstAndLastMarkers() throws {
        let frames = magnifiedBar.buttons.map(\.frame)
        let followed = try XCTUnwrap(thumbnailBar().following(count: 16, frames: frames))
        XCTAssertEqual(followed.firstButtonX, frames[0].minX)
        XCTAssertEqual(followed.lastButtonX, frames[15].minX)
    }

    /// Re-read thumbnails are made rects by the host's normaliser, given the bar's frame, but their markers stay
    /// where Accessibility has them, which the reader's test for the strip sliding reads again.
    func testReReadThumbnailsAreTheNormalisersRectsTheirMarkersAccessibilitys() throws {
        let bar = thumbnailBar()
        let raw = magnifiedBar.buttons.map(\.frame)
        var given: CGRect?
        let normaliser = RowNormaliser(row: { frames, barFrame in
            given = barFrame
            return frames.map { $0.offsetBy(dx: -$0.width / 2, dy: -$0.height / 2) }
        })
        let followed = try XCTUnwrap(bar.following(
            count: 16, frames: raw, normalisedBy: normaliser, geometry: geometry))
        let rects = raw.map { $0.offsetBy(dx: -$0.width / 2, dy: -$0.height / 2) }
        XCTAssertEqual(given, bar.frame)
        XCTAssertEqual(followed.buttons.map(\.frame), rects)
        XCTAssertEqual(followed.captions.map(\.centre), geometry.captionCentres(below: rects, on: bar.frame))
        XCTAssertEqual(followed.firstButtonX, raw[0].minX)
        XCTAssertEqual(followed.lastButtonX, raw[15].minX)
    }

    /// Sliding in or out, the bar carries its thumbnails: they are followed only with the bar where it was
    /// measured, or the labels would move twice.
    func testThumbnailsAreFollowedOnlyWithTheBarWhereItWasMeasured() {
        let bar = thumbnailBar()
        XCTAssertTrue(bar.isWhereMeasured(now: bar.frame))
        XCTAssertTrue(bar.isWhereMeasured(now: bar.frame.offsetBy(dx: 0.4, dy: -0.4)))
        XCTAssertFalse(bar.isWhereMeasured(now: bar.frame.offsetBy(dx: 0, dy: -20)))
        XCTAssertFalse(bar.isWhereMeasured(now: bar.frame.insetBy(dx: 0, dy: 10)))
    }

    func testThumbnailsSlidingTogetherAtTheirWidthsAreAShift() {
        let before = magnifiedBar
        XCTAssertEqual(before.offsetBy(dx: 76).thumbnailShift(since: before), 76)
        XCTAssertNil(magnifiedBar.thumbnailShift(since: thumbnailBar()))
        var oneResized = thumbnailBar().offsetBy(dx: 76)
        oneResized.buttons[0].frame = oneResized.buttons[0].frame.insetBy(dx: 10, dy: 0)
        XCTAssertNil(oneResized.thumbnailShift(since: thumbnailBar()))
    }

    /// With one labelled space, its caption moving as its thumbnail grows looked like the whole strip sliding.
    func testOnAResizingBarALoneCaptionMovingIsNoShift() throws {
        var before = thumbnailBar()
        before.captions = [before.captions[5]]
        // The sixth grows 4pt to the right, pushing the rest along.
        let frames = before.buttons.map(\.frame).enumerated().map { index, frame in
            index == 5 ? CGRect(x: frame.minX, y: frame.minY, width: frame.width + 4, height: frame.height)
                : index > 5 ? frame.offsetBy(dx: 4, dy: 0) : frame
        }
        let after = try XCTUnwrap(
            before.following(count: 16, frames: frames))
        XCTAssertEqual(MissionControlLabels.sidewaysShift(from: before, to: after, byThumbnails: false), 2)
        XCTAssertNil(MissionControlLabels.sidewaysShift(from: before, to: after, byThumbnails: true))
        let slid = before.offsetBy(dx: -40)
        XCTAssertEqual(MissionControlLabels.sidewaysShift(from: before, to: slid, byThumbnails: true), -40)
    }

    func testThumbnailsMovingOverHalfAPointCountAsMotion() {
        let bar = thumbnailBar()
        XCTAssertFalse(bar.thumbnailsMoved(since: bar))
        XCTAssertFalse(bar.offsetBy(dx: 0.4).thumbnailsMoved(since: bar))
        XCTAssertTrue(bar.offsetBy(dx: 0.6).thumbnailsMoved(since: bar))
        XCTAssertTrue(magnifiedBar.thumbnailsMoved(since: bar))
        XCTAssertTrue(thumbnailBar(count: 15).thumbnailsMoved(since: bar))
    }

    /// A frame is another to within a tolerance when its least x and y, its width and its height each are, the bound
    /// included, either way.
    func testAFrameIsAnotherWithinATolerance() {
        let frame = CGRect(x: 10, y: 20, width: 30, height: 40)
        func nudged(_ field: WritableKeyPath<CGRect, CGFloat>, by distance: CGFloat) -> CGRect {
            var nudged = frame
            nudged[keyPath: field] += distance
            return nudged
        }
        XCTAssertTrue(frame.isWithin(0, of: frame))
        for field in [\CGRect.origin.x, \.origin.y, \.size.width, \.size.height] {
            for distance in [0.5, -0.5] as [CGFloat] {
                XCTAssertTrue(nudged(field, by: distance).isWithin(0.5, of: frame))
                XCTAssertTrue(frame.isWithin(0.5, of: nudged(field, by: distance)))
                XCTAssertFalse(nudged(field, by: distance * 1.5).isWithin(0.5, of: frame))
                XCTAssertFalse(frame.isWithin(0.5, of: nudged(field, by: distance * 1.5)))
            }
        }
    }

    func testAMagnifyingBarsReadingLogsEachThumbnailsLeftEdgeAndWidth() {
        let bar = thumbnailBar(count: 2, widths: [1: 163])
        XCTAssertEqual(MissionControlLabels.thumbnailFrames(of: bar), "display 1 thumbnails 36.5,127.0 170.5,163.0")
    }

    func testOnlyTheHoveredThumbnailsLabelShows() {
        let pointer = CGPoint(x: middle(of: 5, on: magnifiedBar), y: 60)
        let shown = shownLabels(on: magnifiedBar, magnifies: true, pointer: pointer)
        XCTAssertEqual(shown, .only(5))
        XCTAssertEqual(magnifiedBar.captions.filter(shown.shows).map(\.spaceID), ["6"])
    }

    private let frameDuration: TimeInterval = 1.0 / 60

    /// The hover moving from the sixth thumbnail to the seventh: the sixth's label stays in the frame of the crossing,
    /// one drawn a little late still counting as it, then goes.
    func testTheLabelTheHoverLeftIsKeptOnlyInTheFrameItLeftIn() {
        var trail = HoverTrail()
        trail.note(5, overBar: true, at: 0)
        XCTAssertNil(trail.kept(at: 0, frameDuration: frameDuration))
        trail.note(6, overBar: true, at: frameDuration)
        XCTAssertEqual(trail.kept(at: frameDuration, frameDuration: frameDuration), 5)
        XCTAssertEqual(trail.kept(at: 1.4 * frameDuration, frameDuration: frameDuration), 5)
        XCTAssertNil(trail.kept(at: 2 * frameDuration, frameDuration: frameDuration))
        let seventh = CGPoint(x: middle(of: 6, on: magnifiedBar), y: 60)
        XCTAssertEqual(shownLabels(on: magnifiedBar, magnifies: true, pointer: seventh, keeping: 5), .only(6, left: 5))
    }

    func testTheHoverLeavingTheBarKeepsNoLabel() {
        var trail = HoverTrail()
        trail.note(5, overBar: true, at: 0)
        trail.note(nil, overBar: false, at: frameDuration)
        XCTAssertNil(trail.kept(at: frameDuration, frameDuration: frameDuration))
        trail.note(nil, overBar: false, at: 2 * frameDuration)
        trail.note(6, overBar: true, at: 3 * frameDuration)
        XCTAssertNil(trail.kept(at: 3 * frameDuration, frameDuration: frameDuration))
    }

    /// The hover leaving a thumbnail for the gap beside it keeps its label as it would moving on to the next thumbnail,
    /// and only from when it left.
    func testTheHoverLeavingAThumbnailForAGapOfTheBarKeepsItsLabel() {
        var trail = HoverTrail()
        trail.note(5, overBar: true, at: 0)
        trail.note(nil, overBar: true, at: frameDuration)
        XCTAssertEqual(trail.kept(at: frameDuration, frameDuration: frameDuration), 5)
        trail.note(6, overBar: true, at: 2 * frameDuration)
        XCTAssertNil(trail.kept(at: 2 * frameDuration, frameDuration: frameDuration))
    }

    /// The pointer in the gap after the sixth thumbnail shows no label but the one just left; off the bar, none.
    func testThePointerBetweenThumbnailsShowsOnlyTheLabelJustLeft() {
        let frames = magnifiedBar.buttons.map(\.frame)
        let gap = (frames[5].maxX + frames[6].minX) / 2
        func shown(y: CGFloat = 60, keeping kept: Int? = nil) -> ShownLabels {
            shownLabels(on: magnifiedBar, magnifies: true, pointer: CGPoint(x: gap, y: y), keeping: kept)
        }
        XCTAssertEqual(shown(), .only(nil))
        XCTAssertEqual(shown(keeping: 5), .only(nil, left: 5))
        XCTAssertEqual(shown(y: 300, keeping: 5), .none)
        XCTAssertTrue(shown().isOverBar)
        XCTAssertFalse(shown(y: 300).isOverBar)
        XCTAssertNil(shown(keeping: 5).hovered)
        XCTAssertEqual(magnifiedBar.captions.filter(shown(keeping: 5).shows).map(\.spaceID), ["6"])
    }

    func testTheRecordingListsEveryLabelShown() {
        let bar = magnifiedBar
        XCTAssertEqual(MissionControlLabels.shownRecord(bar: bar, shown: .only(9, left: 8)), "display 1 hovered 9+10")
        XCTAssertEqual(MissionControlLabels.shownRecord(bar: bar, shown: .only(4)), "display 1 hovered 5")
        XCTAssertEqual(MissionControlLabels.shownRecord(bar: bar, shown: .all), "display 1 all")
        XCTAssertEqual(MissionControlLabels.shownRecord(bar: bar, shown: .none), "display 1 none")
        XCTAssertEqual(MissionControlLabels.shownRecord(bar: bar, shown: .only(nil)), "display 1 between")
        XCTAssertEqual(MissionControlLabels.shownRecord(bar: bar, shown: .only(nil, left: 8)), "display 1 between 9")
    }

    func testWithThePointerOffAMagnifyingBarNoLabelShows() {
        let x = middle(of: 5, on: magnifiedBar)
        XCTAssertEqual(shownLabels(on: magnifiedBar, magnifies: true, pointer: CGPoint(x: x, y: 146)), .only(5))
        XCTAssertEqual(shownLabels(on: magnifiedBar, magnifies: true, pointer: CGPoint(x: x, y: 146.5)), .none)
        XCTAssertEqual(shownLabels(on: magnifiedBar, magnifies: true, pointer: nil), .none)
        XCTAssertTrue(magnifiedBar.captions.filter(ShownLabels.none.shows).isEmpty)
    }

    // MARK: Riding the grow

    /// The grow is replayed only onto thumbnails the host has reported, its hide starting at that report, and that
    /// don't magnify, the ride onto magnifying ones unfitted: with no report, or onto a magnifying bar, it gives up,
    /// left hidden whole. It starts the frame before the thumbnails grow.
    func testAGrowIsReplayedOnlyOntoReportedThumbnailsThatDontMagnify() throws {
        let frame = 1.0 / 60, grow = try XCTUnwrap(WindowManagerMotion.motion.grow.timing)
        func start(at ms: Double, reported: Bool = true, magnifies: Bool = false) -> MissionControlLabels.GrowStart {
            MissionControlLabels.growStart(at: 10 + ms / 1000, frameDuration: frame, entered: 10,
                                           reported: reported, magnifies: magnifies, motion: grow)
        }
        let grows = grow.thumbnails.delay * 1000, frameMs = frame * 1000
        XCTAssertEqual(start(at: grows - frameMs - 1), .wait)
        XCTAssertEqual(start(at: grows - frameMs - 1, reported: false), .wait)
        XCTAssertEqual(start(at: grows - frameMs + 0.01), .start)
        XCTAssertEqual(start(at: grows - frameMs + 0.01, reported: false), .giveUp)
        XCTAssertEqual(start(at: 0, magnifies: true), .giveUp)
        XCTAssertEqual(start(at: 0, reported: false, magnifies: true), .giveUp)
    }

    /// The grow is onto a magnifying bar if the thumbnails the host reports magnify, or failing a report, those an
    /// earlier expansion laid out, whatever the labels' style.
    func testTheGrowIsOntoAMagnifyingBarAsTheHostReportsItOrFailingThatAsLastLaidOut() {
        let magnification = magnificationLearned()
        func magnifies(onto reported: BarLayout?, known: BarLayout?) -> Bool {
            MissionControlLabels.growMagnifies(onto: reported, known: known, by: magnification)
        }
        let sixteen = thumbnailBar(), fifteen = thumbnailBar(count: 15)
        XCTAssertTrue(magnifies(onto: sixteen, known: nil))
        XCTAssertTrue(magnifies(onto: nil, known: sixteen))
        XCTAssertFalse(magnifies(onto: fifteen, known: sixteen))
        XCTAssertFalse(magnifies(onto: nil, known: fifteen))
        XCTAssertFalse(magnifies(onto: nil, known: thumbnailBar(height: 40)))
        XCTAssertFalse(magnifies(onto: nil, known: nil))
    }

    /// What the screens show is read while Mission Control is closed, every second, and at once after a Space switch,
    /// which forgets when it was last read; never while it is tracked, as a fresh open ends and begins it at once.
    func testBackgroundsAreReadOnlyWhileClosedEverySecondOrAtOnceAfterASpaceSwitch() {
        func due(at now: TimeInterval, readAt: TimeInterval?, tracking: Bool = false) -> Bool {
            MissionControlLabels.backgroundsDue(at: now, readAt: readAt, tracking: tracking)
        }
        XCTAssertTrue(due(at: 10, readAt: nil))
        XCTAssertFalse(due(at: 10, readAt: nil, tracking: true))
        XCTAssertFalse(due(at: 10.9, readAt: 10))
        XCTAssertTrue(due(at: 11, readAt: 10))
        XCTAssertFalse(due(at: 11, readAt: 10, tracking: true))
    }

    // MARK: - Kept across launches

    private let primaryInfo = ScreenInfo(frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), displayID: 1,
                                         uuid: "PRIMARY", scale: 2)

    /// What a run learns of the magnified bar, on the primary display known by its UUID.
    private func magnificationLearned() -> BarMagnification {
        var magnification = BarMagnification(geometry: geometry)
        magnification.know([primaryInfo])
        _ = magnification.learn(from: magnifiedBar, read: 10, pointer: overSixth, at: 10)
        return magnification
    }

    func testWhatIsLearnedOfABarSurvivesTheTripToDiskByDisplayUUID() throws {
        let kept = magnificationLearned().kept
        XCTAssertEqual(kept, ["PRIMARY|2560|16": .magnifies])
        let stored = try XCTUnwrap(BarMagnificationStore.encode(kept))
        XCTAssertEqual(BarMagnificationStore.decode(stored), kept)
        let notMagnifying: [String: BarMagnification.Learned] = ["PRIMARY|2560|15": .doesNotMagnify]
        let other = try XCTUnwrap(BarMagnificationStore.encode(notMagnifying))
        XCTAssertEqual(BarMagnificationStore.decode(other), notMagnifying)
    }

    /// The first session after a launch: macOS captions only the hovered thumbnail from the first frame of the grow.
    func testABarKnownToMagnifyBeforeALaunchShowsOnlyTheHoveredLabelFromItsFirstFrame() throws {
        let stored = try XCTUnwrap(BarMagnificationStore.decode(
            try XCTUnwrap(BarMagnificationStore.encode(magnificationLearned().kept))))
        var launched = BarMagnification(geometry: geometry)
        launched.know([primaryInfo])
        XCTAssertEqual(
            shownLabels(on: magnifiedBar, magnifies: launched.magnifies(magnifiedBar), pointer: overSixth), .all)
        launched.adopt(stored)
        XCTAssertTrue(launched.magnifies(magnifiedBar))
        XCTAssertEqual(
            shownLabels(on: magnifiedBar, magnifies: launched.magnifies(magnifiedBar), pointer: overSixth).hovered, 5)
        XCTAssertFalse(launched.magnifies(thumbnailBar(count: 15)))
    }

    func testWhatThisRunLearnedOfABarBeatsWhatWasKept() {
        var magnification = magnificationLearned()
        magnification.adopt(["PRIMARY|2560|16": .doesNotMagnify])
        XCTAssertTrue(magnification.magnifies(magnifiedBar))
    }

    /// A display's ID can change from one launch to the next: a bar on a display with no known UUID is kept for the
    /// run only.
    func testABarOnADisplayWithNoKnownUUIDIsKeptOnlyForTheRun() {
        var magnification = BarMagnification(geometry: geometry)
        _ = magnification.learn(from: magnifiedBar, read: 10, pointer: overSixth, at: 10)
        XCTAssertTrue(magnification.magnifies(magnifiedBar))
        XCTAssertTrue(magnification.kept.isEmpty)
    }

    // MARK: - Keys bars are kept by

    /// A screen 1511.4 by 982.5 points, beside the primary, on a display known as "BUILTIN": its size rounds to the
    /// nearest whole point in every key, a half away from zero, as v2.1.0 rounded it.
    private let fractionalInfo = ScreenInfo(frame: CGRect(x: 2560, y: 0, width: 1511.4, height: 982.5), displayID: 2,
                                            uuid: "BUILTIN", scale: 2)

    /// What is learned of bars is kept on disk by these keys, letter for letter: one changed loses all that was kept.
    func testWhatIsLearnedOfABarIsKeptByDisplayUUIDScreenWidthAndNumberOfThumbnails() {
        var magnification = BarMagnification(geometry: geometry)
        magnification.know([primaryInfo, fractionalInfo])
        let fractionalBar = thumbnailBar(count: 9, widths: [4: 160], on: fractionalInfo.frame)
        let overFifth = CGPoint(x: middle(of: 4, on: fractionalBar), y: 60)
        _ = magnification.learn(from: magnifiedBar, read: 10, pointer: overSixth, at: 10)
        _ = magnification.learn(from: fractionalBar, read: 10, pointer: overFifth, at: 10)
        XCTAssertEqual(magnification.kept, ["PRIMARY|2560|16": .magnifies, "BUILTIN|1511|9": .magnifies])
    }

    /// What is learned of bars on a display whose UUID isn't known is kept by its ID, marked to keep it off disk.
    func testWhatIsLearnedOfABarOnADisplayWithNoKnownUUIDIsKeptByItsMarkedID() {
        var magnification = BarMagnification(geometry: geometry)
        magnification.adopt(["1|2560|16": .magnifies])
        XCTAssertFalse(magnification.magnifies(magnifiedBar))
        magnification.adopt(["#1|2560|16": .magnifies])
        XCTAssertTrue(magnification.magnifies(magnifiedBar))
    }

    /// A screen's background, which every strip and screen's looks are kept with, names its size and scale as read,
    /// letter for letter, not rounded as keys are: one changed makes every strip and look kept as if over another.
    func testABackgroundNamesItsScreensSizeAndScaleUnrounded() {
        XCTAssertEqual(ScreenBackgrounds.describeScreen(display: "BUILTIN", size: fractionalInfo.frame.size, scale: 2),
                       "BUILTIN|1511.4x982.5@2.0")
        XCTAssertEqual(ScreenBackgrounds.describeScreen(display: "PRIMARY", size: primary.size, scale: 2),
                       "PRIMARY|2560.0x1440.0@2.0")
    }

    /// Each magnifying bar's hover is kept for the run by display, screen width to the nearest whole point and number
    /// of thumbnails, whatever the thumbnails' widths.
    func testAMagnifyingBarsHoverIsKeptForTheRunByDisplayScreenWidthAndNumberOfThumbnails() {
        func hover(count: Int = 9, width: CGFloat) -> BarKey.Hover {
            BarKey.Hover(thumbnailBar(count: count, on: CGRect(x: 2560, y: 0, width: width, height: 982.5)))
        }
        XCTAssertEqual(hover(width: 1511.4), hover(width: 1511))
        XCTAssertEqual(hover(width: 1510.5), hover(width: 1511))
        XCTAssertNotEqual(hover(width: 1511.4), hover(width: 1511.6))
        XCTAssertNotEqual(hover(width: 1511), hover(count: 8, width: 1511))
        XCTAssertEqual(BarKey.Hover(magnifiedBar), BarKey.Hover(thumbnailBar()))
    }

    // MARK: - Files written by v2.1.0

    private let shippedMagnificationFile = Data(base64Encoded:
        """
        YnBsaXN0MDDSAQIDBFd2ZXJzaW9uWW1hZ25pZmllcxAB0gUGBwheQlVJTFRJTnwxNTExfDlfEA9QUklNQVJZfDI1NjB8MTYICQgN
        FR8hJjVHSAAAAAAAAAEBAAAAAAAAAAkAAAAAAAAAAAAAAAAAAABJ
        """, options: .ignoreUnknownCharacters)

    /// The file of bars learned that v2.1.0 wrote reads as it was written. Written again it may differ in order: a
    /// dictionary's order changes from one run to the next.
    func testTheBarsFileWrittenByV210ReadsAsWritten() throws {
        XCTAssertEqual(BarMagnificationStore.decode(try XCTUnwrap(shippedMagnificationFile)),
                       ["PRIMARY|2560|16": .magnifies, "BUILTIN|1511|9": .doesNotMagnify])
    }

    // MARK: - Motion recording

    func testDrawnLabelsAreLoggedByKeyAtTheirFrames() {
        let labels = [
            DrawnLabel(key: "12", frame: CGRect(x: 1180.5, y: -4, width: 76.5, height: 20)),
            DrawnLabel(key: "7", frame: CGRect(x: 2600, y: 1023.04, width: 80, height: 22)),
        ]
        XCTAssertEqual(
            MissionControlMotionRecorder.drawnLine(labels),
            "ours 12@1180.5,-4.0,76.5,20.0 7@2600.0,1023.0,80.0,22.0")
    }

    func testAFrameWithNoLabelsIsStillLogged() {
        XCTAssertEqual(MissionControlMotionRecorder.drawnLine([]), "ours")
    }

    /// Left out as an application, Spaceman's windows made after a film starts are left out too.
    func testTheFilmOfMacOSAloneLeavesOutSpacemanItself() {
        let applications: [(pid: pid_t, name: String)] = [(1, "Dock"), (getpid(), "Spaceman"), (2, "Finder")]
        XCTAssertEqual(MissionControlMotionRecorder.spaceman(among: applications) { $0.pid }.map(\.name), ["Spaceman"])
    }

    /// Films a start brings in after the recorder was stopped would film on, unseen, until the next launch.
    func testFilmsStartedBeforeAStopAreStoppedAsTheyComeIn() {
        var starts = FilmStarts()
        var stopped: [String] = []
        XCTAssertTrue(starts.start(filming: true, filmsRunning: false))
        starts.stop()
        XCTAssertEqual(starts.landed(["native", "shown"]) { stopped.append($0) }, [])
        XCTAssertEqual(stopped, ["native", "shown"])
    }

    /// Started again while its first start was under way, the recorder was left on with no films: those the first
    /// start brings in serve the second.
    func testFilmsStartedBeforeAStopServeAStartMadeWhileTheyCameIn() {
        var starts = FilmStarts()
        var stopped: [String] = []
        XCTAssertTrue(starts.start(filming: true, filmsRunning: false))
        starts.stop()
        XCTAssertFalse(starts.start(filming: true, filmsRunning: false))
        XCTAssertEqual(starts.landed(["native", "shown"]) { stopped.append($0) }, ["native", "shown"])
        XCTAssertEqual(stopped, [])
        XCTAssertTrue(starts.start(filming: true, filmsRunning: false))
    }

    /// Started again, after a stop, with the video turned off or the screen no longer recordable, the recorder
    /// films nothing: the first start's films are stopped as they come in, and none start with films running.
    func testFilmsAreWantedOnlyByAStartThatWouldFilm() {
        var starts = FilmStarts()
        var stopped: [String] = []
        XCTAssertTrue(starts.start(filming: true, filmsRunning: false))
        starts.stop()
        XCTAssertFalse(starts.start(filming: false, filmsRunning: false))
        XCTAssertEqual(starts.landed(["native", "shown"]) { stopped.append($0) }, [])
        XCTAssertEqual(stopped, ["native", "shown"])
        XCTAssertFalse(starts.start(filming: true, filmsRunning: true))
    }

    func testTheFilmedBandIs150PointsUnlessAskedOtherwise() {
        XCTAssertEqual(MissionControlMotionRecorder.band(0, displayHeight: 1440), 150)
        XCTAssertEqual(MissionControlMotionRecorder.band(-20, displayHeight: 1440), 150)
        XCTAssertEqual(MissionControlMotionRecorder.band(80, displayHeight: 1440), 80)
    }

    func testTheFilmedBandIsEven() {
        XCTAssertEqual(MissionControlMotionRecorder.band(151, displayHeight: 1440), 152)
        XCTAssertEqual(MissionControlMotionRecorder.band(100.4, displayHeight: 1440), 100)
        XCTAssertEqual(MissionControlMotionRecorder.band(0.5, displayHeight: 1440), 2)
    }

    func testTheFilmedBandStaysWithinTheDisplay() {
        XCTAssertEqual(MissionControlMotionRecorder.band(5000, displayHeight: 1440), 1440)
        XCTAssertEqual(MissionControlMotionRecorder.band(5000, displayHeight: 1117), 1116)
    }

    func testTheTallyWaitsForItsInterval() {
        var tally = FrameTally(name: "video", interval: 5)
        XCTAssertNil(tally.count(.complete(shown: 10, written: true), at: 10.01))
        XCTAssertNil(tally.count(.idle, at: 14.9))
    }

    func testTheTallySumsUpEachInterval() {
        var tally = FrameTally(name: "video", interval: 5)
        _ = tally.count(.complete(shown: 10, written: true), at: 10.01)
        _ = tally.count(.complete(shown: 10.05, written: false), at: 10.07)
        _ = tally.count(.idle, at: 12)
        _ = tally.count(.other, at: 13)
        XCTAssertEqual(
            tally.count(.complete(shown: 15, written: true), at: 15.01),
            "video tally 5.0s: 3 complete, 1 idle, 1 other, 1 unwritten, longest gap 4950.0ms, "
                + "longest delay 20.0ms")
    }

    func testTheTallyStartsAfreshAfterEachSummaryButCarriesTheGapOn() {
        var tally = FrameTally(name: "video", interval: 5)
        _ = tally.count(.complete(shown: 10, written: true), at: 10.01)
        _ = tally.count(.idle, at: 15.01)
        XCTAssertNil(tally.count(.complete(shown: 15.1, written: true), at: 15.11))
        XCTAssertEqual(
            tally.summary(at: 16),
            "video tally 0.9s: 1 complete, 0 idle, 0 other, 0 unwritten, longest gap 5100.0ms, "
                + "longest delay 10.0ms")
        XCTAssertNil(tally.summary(at: 17))
    }

    func testTheTallyIsNamedForItsFilmInEverySummary() {
        var tally = FrameTally(name: "shown", interval: 5)
        _ = tally.count(.complete(shown: 10, written: true), at: 10.01)
        XCTAssertEqual(
            tally.summary(at: 11),
            "shown tally 1.0s: 1 complete, 0 idle, 0 other, 0 unwritten, longest gap 0.0ms, longest delay 10.0ms")
        _ = tally.count(.idle, at: 12)
        XCTAssertEqual(
            tally.summary(at: 12.5),
            "shown tally 0.5s: 0 complete, 1 idle, 0 other, 0 unwritten, longest gap 0.0ms, longest delay 0.0ms")
    }
}

private extension BarLayout {
    /// This layout following its thumbnails to `frames`, taken as they are.
    func following(count: Int?, frames: [CGRect]?) -> BarLayout? {
        following(count: count, frames: frames, normalisedBy: RowNormaliser(row: { raw, _ in raw }),
                  geometry: BarSource.fake().geometry)
    }
}
