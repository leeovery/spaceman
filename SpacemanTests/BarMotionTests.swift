//
//  BarMotionTests.swift
//  SpacemanTests
//

import AppKit
import XCTest
@testable import Spaceman

/// How each host moves the Spaces Bar, as the labels replay it, and the moves that replay it on each axis.
final class BarMotionTests: XCTestCase {

    // MARK: - Each host's

    /// A timing of `delay` and `duration` on the curve with control points (x1, y1) and (x2, y2).
    private func timing(
        _ delay: TimeInterval, _ duration: TimeInterval, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double
    ) -> MotionTiming {
        MotionTiming(delay: delay, duration: duration, curve: CubicBezier(x1, y1, x2, y2))
    }

    /// The Dock's motions, every one replayed on its timing as measured on macOS 26.7.
    func testTheDockReplaysEveryMotionOnItsMeasuredTiming() {
        let motion = SpacesBarHost.dock.motion
        XCTAssertEqual(motion.open, timing(0.008, 0.265, 0.488, 0.040, 0.587, 1.003))
        XCTAssertEqual(motion.close, timing(0.060, 0.240, 0.411, 0.457, 0.337, 1.132))
        XCTAssertEqual(motion.closeExpanded, timing(0.060, 0.236, 0.436, 0.241, 0.514, 1.046))
        XCTAssertEqual(motion.clickClose, timing(0.064, 0.236, 0.814, 0.835, 0.185, 0.884))
        XCTAssertEqual(motion.choose, timing(0.014, 0.305, 0.436, 0.241, 0.514, 1.046))
        XCTAssertEqual(motion.reverse, timing(0.010, 0.245, 0.42, 0, 0.58, 1))
        XCTAssertEqual(motion.shift, timing(0.040, 0.220, 0.0, 0.6, 0.6, 1.05))
        XCTAssertEqual(motion.add, timing(0.023, 1.0, 0.4, 0.0, 0.6, 1.05))
        XCTAssertEqual(motion.remove, timing(0.093, 0.200, 0.1, 0.5, 0.3, 0.9))
        XCTAssertEqual(motion.makeRoom, timing(0, 0.215, 0.244, 0.674, 0.621, 1.0))
        XCTAssertEqual(motion.zoom, timing(0.048, 0.196, 0, 0, 1, 1))
        XCTAssertEqual(motion.dropSettle, 0.25)
    }

    /// The Dock grows its bar of names on one timing across and down alike, and its captions ride the grow onto a
    /// magnifying bar on another.
    func testTheDockGrowsTheNamesOnOneTimingAcrossAndDownAlike() {
        XCTAssertEqual(SpacesBarHost.dock.motion.grow, GrowMotion(
            thumbnails: .both(timing(0.092, 0.200, 0.1, 0.4, 0.6, 1.05)),
            captions: .both(timing(0.044, 0.197, 0.778, 0.857, 0.59, 0.898))))
    }

    /// The Dock's closes timed from a click are the choice of the current desktop and the click off the bars.
    func testTheDocksClosesTimedFromAClickAreTheChoiceAndTheClickOffTheBars() {
        let motion = SpacesBarHost.dock.motion
        XCTAssertEqual(motion.clickTimings, [DockMotion.choose, DockMotion.clickClose])
    }

    /// No film of WindowManager has measured a motion the labels replay yet: none is.
    func testWindowManagerReplaysNoMotionUntilEachIsFilmed() {
        XCTAssertEqual(SpacesBarHost.windowManager.motion, BarMotion())
        XCTAssertEqual(BarMotion().clickTimings, [])
    }

    func testTheEnvironmentCarriesItsHostsMotionLiveAndOnFakes() {
        XCTAssertEqual(TrackerEnvironment.live(on: .dock).motion, SpacesBarHost.dock.motion)
        XCTAssertEqual(TrackerEnvironment.live(on: .windowManager).motion, BarMotion())
        let defaults = UserDefaults(suiteName: "BarMotionTests.\(UUID().uuidString)")!
        let system = FakeSystem(defaults: defaults)
        XCTAssertEqual(system.environment().motion, SpacesBarHost.dock.motion)
        system.host = .windowManager
        XCTAssertEqual(system.environment().motion, BarMotion())
    }

    // MARK: - A move on each axis

    private let across = MotionTiming(delay: 0.1, duration: 0.4, curve: CubicBezier(0.4, 0, 0.6, 1))
    private let down = MotionTiming(delay: 0.05, duration: 0.2, curve: CubicBezier(0, 0, 1, 1))

    /// A move on one timing takes that timing's start, length and end.
    func testAMoveOnOneTimingRunsAsThatTimingDoes() {
        let both = MoveTiming.both(across)
        XCTAssertEqual(both.x, across)
        XCTAssertEqual(both.y, across)
        XCTAssertEqual(both.delay, across.delay)
        XCTAssertEqual(both.duration, across.duration)
        XCTAssertEqual(both.end(from: 10), across.end(from: 10))
    }

    /// A move on a timing each way starts as the sooner starts and runs until the later ends.
    func testAMoveOnATimingEachWayRunsFromTheSoonerStartToTheLaterEnd() {
        let each = MoveTiming.perAxis(x: across, y: down)
        XCTAssertEqual(each.x, across)
        XCTAssertEqual(each.y, down)
        XCTAssertEqual(each.delay, 0.05, accuracy: 1e-12)
        XCTAssertEqual(each.duration, 0.45, accuracy: 1e-12)
        XCTAssertEqual(each.end(from: 10), 10.5, accuracy: 1e-12)
    }

    /// A move given one timing moves on it across and down alike.
    func testAMoveGivenOneTimingMovesOnItBothWays() {
        let move = TimedMove(timing: across, reference: 10, from: CGVector(dx: -40, dy: -112))
        XCTAssertEqual(move.timing, .both(across))
        let left = 1 - across.progress(at: 10.3, from: 10)
        XCTAssertEqual(move.offset(at: 10.3), CGVector(dx: -40 * left, dy: -112 * left))
        XCTAssertEqual(move.keyframes(steps: 4), (0...4).map { step in
            let left = 1 - CGFloat(across.curve.value(at: Double(step) / 4))
            return CGVector(dx: -40 * left, dy: -112 * left)
        })
    }

    /// A move on a timing each way goes across on one and down on the other, starting with the sooner and ending with
    /// the later; its keyframes are its offsets at evenly spaced moments over that span.
    func testAMoveOnATimingEachWayGoesAcrossOnOneAndDownOnTheOther() {
        let move = TimedMove(timing: .perAxis(x: across, y: down), reference: 10, from: CGVector(dx: -40, dy: -112))
        XCTAssertEqual(move.start, 10.05, accuracy: 1e-12)
        XCTAssertFalse(move.isFinished(at: 10.3))
        XCTAssertTrue(move.isFinished(at: 10.5))
        // Down is done by 0.25s; across is still on its way.
        let offset = move.offset(at: 10.25)
        XCTAssertEqual(offset.dy, 0, accuracy: 1e-9)
        XCTAssertEqual(offset.dx, -40 * (1 - across.progress(at: 10.25, from: 10)), accuracy: 1e-9)
        XCTAssertEqual(move.offset(at: 10.05).dx, -40, accuracy: 1e-9)
        XCTAssertEqual(move.offset(at: 10.05).dy, -112, accuracy: 1e-9)
        let keyframes = move.keyframes(steps: 9)
        XCTAssertEqual(keyframes.count, 10)
        for (step, keyframe) in keyframes.enumerated() {
            let expected = move.offset(at: 10.05 + 0.45 * Double(step) / 9)
            XCTAssertEqual(keyframe.dx, expected.dx, accuracy: 1e-9, "at step \(step)")
            XCTAssertEqual(keyframe.dy, expected.dy, accuracy: 1e-9, "at step \(step)")
        }
        XCTAssertEqual(keyframes.last?.dx ?? .nan, 0, accuracy: 1e-9)
        XCTAssertEqual(keyframes.last?.dy ?? .nan, 0, accuracy: 1e-9)
    }
}

/// The tracker on fakes, on the Dock but for a motion of the bar its host doesn't replay: the labels follow the
/// reader's end state as it comes instead.
final class MotionNotReplayedTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!
    private var system: FakeSystem!
    private let overlay = FakeLabelDrawing()
    private let swipe = FakeSwipeSource()
    private let reader = FakeBarReader()
    private let clock = FakeFrameClock()
    private let offTheBars = CGPoint(x: 1259, y: 623)

    override func setUp() {
        super.setUp()
        suiteName = "MotionNotReplayedTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.set(true, forKey: MissionControlLabelStyle.namesShownKey)
        system = FakeSystem(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    /// A tracker on the Dock, its motion as `adjust` leaves it.
    private func makeLabels(_ adjust: (inout BarMotion) -> Void) -> MissionControlLabels {
        var environment = system.environment()
        adjust(&environment.motion)
        return MissionControlLabels(
            environment: environment, overlay: overlay, swipe: swipe, reader: reader, clock: clock)
    }

    /// `bar` showing spaces 1 on, `retraction` of the way off its screen.
    private func layout(_ bar: DockBar, retraction: CGFloat = 0) -> BarLayout {
        bar.layout(
            spaces: (1...bar.count).map(String.init), retraction: retraction, labelsUnnamed: true, storedNames: [:])
    }

    /// A frame, the reader answering with `bars`, the first thumbnail of each selected, or with no bar; a new
    /// measurement of them if `measured`.
    private func frame(showing bars: [BarLayout], measured: Bool = false) {
        system.now += clock.frameDuration
        reader.answer(layouts: bars, barFrame: bars.first?.frame, selected: bars.map { _ in 0 }, at: system.now,
                      measured: measured)
        clock.frame(target: system.now + clock.frameDuration)
    }

    /// Mission Control opened onto `bar`, at rest for long enough that the labels have settled on it.
    private func open(_ labels: MissionControlLabels, onto bar: BarLayout) {
        labels.missionControlBegan(at: system.now)
        frame(showing: [bar], measured: true)
        for _ in 0..<20 { frame(showing: [bar]) }
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
    }

    /// The pointer at `point`, in Accessibility's coordinates.
    private func movePointer(to point: CGPoint) {
        system.mouseLocation = NSPoint(x: point.x, y: (system.screens.first?.frame.maxY ?? 0) - point.y)
    }

    /// Where the labels drawn last sit.
    private var drawnCentres: [CGPoint]? {
        overlay.renders.last?.labels.map(\.centre)
    }

    // MARK: Opening and closing

    func testWithoutAnOpenTheLabelsWaitForTheReadersFirstBar() {
        let labels = makeLabels { $0.open = nil }
        let names = layout(.names(3))
        labels.restingLayouts = [names]

        labels.missionControlBegan(at: system.now)
        XCTAssertTrue(labels.isTracking)
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.count, 0)

        frame(showing: [names], measured: true)
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
        XCTAssertNil(overlay.renders.last?.slide)
    }

    func testWithoutACloseTheLabelsGoUpWithTheBarAsReportedAndGoWithIt() {
        let labels = makeLabels { $0.close = nil }
        open(labels, onto: layout(.names(3)))

        frame(showing: [layout(.names(3), retraction: 1)])
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 1)
        XCTAssertTrue(labels.isTracking)

        frame(showing: [])
        XCTAssertFalse(labels.isTracking)
    }

    /// As Ctrl+Up has it: Mission Control gone from the reader with the bar at rest.
    func testWithoutACloseABarGoneFromRestTakesTheLabelsWithIt() {
        let labels = makeLabels { $0.close = nil }
        open(labels, onto: layout(.names(3)))

        frame(showing: [])
        XCTAssertNil(labels.slide)
        XCTAssertFalse(labels.isTracking)
    }

    func testWithoutAnExpandedCloseTheLabelsGoUpWithTheThumbnailsAsReported() {
        let labels = makeLabels { $0.closeExpanded = nil }
        open(labels, onto: layout(.thumbnails(3)))

        frame(showing: [layout(.thumbnails(3), retraction: 1)])
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 1)
    }

    func testWithoutAClickCloseAClickOffTheBarsLeavesTheLabelsWithTheBar() {
        let labels = makeLabels { $0.clickClose = nil }
        let thumbnails = layout(.thumbnails(3))
        open(labels, onto: thumbnails)

        labels.handleClick(at: offTheBars)
        XCTAssertNil(labels.slide)
        frame(showing: [thumbnails])
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
    }

    func testWithoutAChoiceAClickOnTheCurrentDesktopLeavesTheLabelsWithTheBar() {
        let labels = makeLabels { $0.choose = nil }
        let thumbnails = layout(.thumbnails(3))
        open(labels, onto: thumbnails)

        labels.handleClick(at: DockBar.thumbnails(3).point(at: 0))
        XCTAssertNil(labels.slide)
        XCTAssertNil(labels.zoom)
        frame(showing: [thumbnails])
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
    }

    /// A replayed close turned back, the reader reporting the bar coming back in: the labels go back with it at once.
    func testWithoutAReverseAReplayedCloseTurnedBackFollowsTheReader() {
        let labels = makeLabels { $0.reverse = nil }
        let names = layout(.names(3))
        open(labels, onto: names)
        frame(showing: [layout(.names(3), retraction: 1)])
        XCTAssertNotNil(labels.slide)

        frame(showing: [names])
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
        XCTAssertNil(overlay.renders.last?.slide)
    }

    /// Mission Control asked back while closing, as the window server says: the replayed close stops, and the labels
    /// follow the reader.
    func testWithoutAReverseMissionControlAskedBackStopsTheReplayedClose() {
        let labels = makeLabels { $0.reverse = nil }
        let names = layout(.names(3))
        open(labels, onto: names)
        frame(showing: [layout(.names(3), retraction: 1)])
        XCTAssertNotNil(labels.slide)

        labels.missionControlBegan(at: system.now)
        XCTAssertNil(labels.slide)
        XCTAssertTrue(labels.isTracking)
        frame(showing: [names])
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
    }

    // MARK: The thumbnails moving

    func testWithoutAGrowTheLabelsStayOnTheNamesUntilTheReaderReportsTheThumbnails() {
        let labels = makeLabels { $0.grow = nil }
        let names = layout(.names(3)), thumbnails = layout(.thumbnails(3))
        open(labels, onto: names)

        movePointer(to: DockBar.names(3).point(at: 1))
        for _ in 0..<12 { frame(showing: [names]) }
        XCTAssertNil(labels.pendingGrow)
        XCTAssertNil(labels.grow)
        XCTAssertEqual(drawnCentres, names.captions.map(\.centre))

        frame(showing: [thumbnails], measured: true)
        XCTAssertNil(labels.grow)
        XCTAssertEqual(drawnCentres, thumbnails.captions.map(\.centre))
        XCTAssertEqual(overlay.renders.last?.labels.compactMap(\.grow), [])
    }
}
