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
            captions: .both(timing(0.044, 0.197, 0.778, 0.857, 0.59, 0.898)),
            captionsGone: 0.25, pillGone: 0.5, rideSpread: 0.02))
    }

    /// The Dock leaves no motion to its reader.
    func testTheDockFollowsNoMotion() {
        XCTAssertEqual(SpacesBarHost.dock.motion.followed, [:])
    }

    /// No film of WindowManager has measured a motion the labels replay yet: none is, and only its closes, which end
    /// with the bar gone, are left to the reader on purpose.
    func testWindowManagerReplaysNoMotionUntilEachIsFilmedAndFollowsOnlyItsCloses() {
        let motion = SpacesBarHost.windowManager.motion
        XCTAssertEqual(motion, BarMotion(followed: motion.followed))
        XCTAssertEqual(Set(motion.followed.keys), [.close, .closeExpanded])
    }

    /// Only the host makes its motion: nowhere else in the app is the Dock's or WindowManager's asked, so every motion
    /// replayed is the one the environment hands on.
    func testNothingInTheAppButTheHostAsksForAHostsMotion() throws {
        XCTAssertEqual(try AppSources.lines(
            using: ["DockMotion", "WindowManagerMotion"],
            outside: ["SpacesBarHost.swift", "DockMotion.swift", "WindowManagerMotion.swift"]), [])
    }

    /// Nor is a host asked for its motion anywhere but where the live environment is made: the tracker replays the
    /// environment's, which a test may change.
    func testNothingInTheAppButTheLiveEnvironmentAsksAHostForItsMotion() throws {
        XCTAssertEqual(try AppSources.lines(
            matching: [#"\bhost\.motion\b"#, #"SpacesBarHost\.\w+\.motion\b"#],
            outside: ["TrackerEnvironment.swift", "SpacesBarHost.swift"]), [])
    }

    // MARK: - The motions each feature reaches

    /// The least set of features that reaches each motion, every one with per-frame tracking.
    private let reach: [BarMotion.Replay: BarFeatures] = [
        .open: [.perFrameTracking, .windowServerEvents],
        .close: .perFrameTracking,
        .closeExpanded: .perFrameTracking,
        .clickClose: [.perFrameTracking, .swipes],
        .choose: [.perFrameTracking, .swipes],
        .reverse: .perFrameTracking,
        .shift: .perFrameTracking,
        .grow: .perFrameTracking,
        .add: .perFrameTracking,
        .remove: .perFrameTracking,
        .makeRoom: [.perFrameTracking, .swipes, .windowServerEvents],
        .zoom: [.perFrameTracking, .swipes],
        .dropSettle: [.perFrameTracking, .swipes, .windowServerEvents],
    ]

    /// Whether `motion` has a timing for `replay`.
    private func replays(_ replay: BarMotion.Replay, in motion: BarMotion) -> Bool {
        switch replay {
        case .open: return motion.open != nil
        case .close: return motion.close != nil
        case .closeExpanded: return motion.closeExpanded != nil
        case .clickClose: return motion.clickClose != nil
        case .choose: return motion.choose != nil
        case .reverse: return motion.reverse != nil
        case .shift: return motion.shift != nil
        case .grow: return motion.grow != nil
        case .add: return motion.add != nil
        case .remove: return motion.remove != nil
        case .makeRoom: return motion.makeRoom != nil
        case .zoom: return motion.zoom != nil
        case .dropSettle: return motion.dropSettle != nil
        }
    }

    /// The motions a host with `features` on reaches that `motion` neither replays nor leaves to the reader on purpose.
    private func unanswered(_ motion: BarMotion, features: BarFeatures) -> [BarMotion.Replay] {
        BarMotion.Replay.allCases.filter { replay in
            features.isSuperset(of: reach[replay] ?? []) && !replays(replay, in: motion)
                && motion.followed[replay] == nil
        }
    }

    /// Every motion is named, and mapped to the features that reach it, so a new one can't slip past the gate.
    func testEveryMotionIsMappedToTheFeaturesThatReachIt() {
        let fields = Mirror(reflecting: BarMotion()).children.compactMap(\.label).filter { $0 != "followed" }
        XCTAssertEqual(fields, BarMotion.Replay.allCases.map(\.rawValue))
        XCTAssertEqual(Set(reach.keys), Set(BarMotion.Replay.allCases))
    }

    /// Following the reader is safe only where its end state trails the screen: a host with a feature on replays
    /// every motion that feature reaches, or lists it as followed with why.
    func testNoHostHasAFeatureOnWhoseMotionsItNeitherReplaysNorFollows() {
        for host in [SpacesBarHost.dock, .windowManager] {
            XCTAssertEqual(unanswered(host.motion, features: host.features), [], "\(host)")
        }
    }

    func testAHostFollowsOnlyMotionsItDoesntReplay() {
        for host in [SpacesBarHost.dock, .windowManager] {
            XCTAssertEqual(host.motion.followed.keys.filter { replays($0, in: host.motion) }, [], "\(host)")
        }
    }

    /// Turning a feature on WindowManager calls for its motions: per-frame tracking alone for the reverse, the shift,
    /// the grow and desktops added and removed, its closes being followed; every feature for all but those.
    func testAFeatureTurnedOnWithItsMotionsUnansweredIsCaught() {
        let motion = SpacesBarHost.windowManager.motion
        XCTAssertEqual(unanswered(motion, features: .perFrameTracking), [.reverse, .shift, .grow, .add, .remove])
        XCTAssertEqual(unanswered(motion, features: .all), [
            .open, .clickClose, .choose, .reverse, .shift, .grow, .add, .remove, .makeRoom, .zoom, .dropSettle,
        ])
        var followed = motion
        followed.followed[.grow] = "a reason"
        XCTAssertEqual(unanswered(followed, features: .perFrameTracking), [.reverse, .shift, .add, .remove])
    }

    func testTheEnvironmentCarriesItsHostsMotionLiveAndOnFakes() {
        XCTAssertEqual(TrackerEnvironment.live(on: .dock).motion, SpacesBarHost.dock.motion)
        XCTAssertEqual(TrackerEnvironment.live(on: .windowManager).motion, SpacesBarHost.windowManager.motion)
        let defaults = UserDefaults(suiteName: "BarMotionTests.\(UUID().uuidString)")!
        let system = FakeSystem(defaults: defaults)
        XCTAssertEqual(system.environment().motion, SpacesBarHost.dock.motion)
        system.host = .windowManager
        XCTAssertEqual(system.environment().motion, SpacesBarHost.windowManager.motion)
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
        system.isRecording = true
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    /// Whether the debug recording noted `text`.
    private func noted(_ text: String) -> Bool {
        system.notes.contains { $0.text == text }
    }

    /// A tracker on the Dock, its motion as `adjust` leaves it.
    private func makeLabels(_ adjust: (inout BarMotion) -> Void) -> MissionControlLabels {
        var environment = system.environment()
        adjust(&environment.motion)
        return MissionControlLabels(
            environment: environment, overlay: overlay, swipe: swipe, reader: reader, clock: clock)
    }

    /// `bar` showing spaces 1 on, `retraction` of the way off its screen.
    private func layout(_ bar: DockBar, retraction: CGFloat = 0) throws -> BarLayout {
        try bar.layout(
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

    func testWithoutAnOpenTheLabelsWaitForTheReadersFirstBar() throws {
        let labels = makeLabels { $0.open = nil }
        let names = try layout(.names(3))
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

    func testWithoutACloseTheLabelsGoUpWithTheBarAsReportedAndGoWithIt() throws {
        let labels = makeLabels { $0.close = nil }
        try open(labels, onto: layout(.names(3)))

        try frame(showing: [layout(.names(3), retraction: 1)])
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 1)
        XCTAssertTrue(labels.isTracking)

        frame(showing: [])
        XCTAssertFalse(labels.isTracking)
    }

    /// As Ctrl+Up has it: Mission Control gone from the reader with the bar at rest.
    func testWithoutACloseABarGoneFromRestTakesTheLabelsWithIt() throws {
        let labels = makeLabels { $0.close = nil }
        try open(labels, onto: layout(.names(3)))

        frame(showing: [])
        XCTAssertNil(labels.slide)
        XCTAssertFalse(labels.isTracking)
    }

    func testWithoutAnExpandedCloseTheLabelsGoUpWithTheThumbnailsAsReported() throws {
        let labels = makeLabels { $0.closeExpanded = nil }
        try open(labels, onto: layout(.thumbnails(3)))

        try frame(showing: [layout(.thumbnails(3), retraction: 1)])
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 1)
    }

    func testWithoutAClickCloseAClickOffTheBarsLeavesTheLabelsWithTheBar() throws {
        let labels = makeLabels { $0.clickClose = nil }
        let thumbnails = try layout(.thumbnails(3))
        open(labels, onto: thumbnails)

        labels.handleClick(at: offTheBars)
        XCTAssertNil(labels.slide)
        XCTAssertTrue(noted("close expanded from a click (not replayed)"))
        frame(showing: [thumbnails])
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
    }

    func testWithoutAChoiceAClickOnTheCurrentDesktopLeavesTheLabelsWithTheBar() throws {
        let labels = makeLabels { $0.choose = nil }
        let thumbnails = try layout(.thumbnails(3))
        open(labels, onto: thumbnails)

        labels.handleClick(at: DockBar.thumbnails(3).point(at: 0))
        XCTAssertNil(labels.slide)
        XCTAssertNil(labels.zoom)
        XCTAssertTrue(noted("chose this desktop (not replayed)"))
        frame(showing: [thumbnails])
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
    }

    /// A replayed close turned back, the reader reporting the bar coming back in: the labels go back with it at once.
    func testWithoutAReverseAReplayedCloseTurnedBackFollowsTheReader() throws {
        let labels = makeLabels { $0.reverse = nil }
        let names = try layout(.names(3))
        open(labels, onto: names)
        try frame(showing: [layout(.names(3), retraction: 1)])
        XCTAssertNotNil(labels.slide)

        frame(showing: [names])
        XCTAssertNil(labels.slide)
        XCTAssertTrue(noted("reverse (not replayed)"))
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
        XCTAssertNil(overlay.renders.last?.slide)
    }

    /// Mission Control asked back while closing, as the window server says: the replayed close stops, and the labels
    /// follow the reader.
    func testWithoutAReverseMissionControlAskedBackStopsTheReplayedClose() throws {
        let labels = makeLabels { $0.reverse = nil }
        let names = try layout(.names(3))
        open(labels, onto: names)
        try frame(showing: [layout(.names(3), retraction: 1)])
        XCTAssertNotNil(labels.slide)

        labels.missionControlBegan(at: system.now)
        XCTAssertNil(labels.slide)
        XCTAssertTrue(noted("reverse (not replayed)"))
        XCTAssertTrue(labels.isTracking)
        frame(showing: [names])
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
    }

    // MARK: The thumbnails moving

    /// The pointer into the names, and the reader reporting the thumbnails two frames later, as a grow under way: the
    /// labels move to them only once reported, and ride nothing there.
    func testWithoutAGrowTheLabelsStayOnTheNamesUntilTheReaderReportsTheThumbnails() throws {
        let labels = makeLabels { $0.grow = nil }
        let names = try layout(.names(3)), thumbnails = try layout(.thumbnails(3))
        open(labels, onto: names)

        movePointer(to: DockBar.names(3).point(at: 1))
        frame(showing: [names])
        XCTAssertNil(labels.pendingGrow)
        XCTAssertEqual(drawnCentres, names.captions.map(\.centre))

        frame(showing: [thumbnails], measured: true)
        for _ in 0..<6 { frame(showing: [thumbnails]) }
        XCTAssertNil(labels.grow)
        XCTAssertEqual(drawnCentres, thumbnails.captions.map(\.centre))
        XCTAssertEqual(overlay.renders.last?.labels.compactMap(\.grow), [])
    }

    func testWithoutAShiftTheLabelsGoStraightToTheThumbnailsNewPlaces() throws {
        let labels = makeLabels { $0.shift = nil }
        try open(labels, onto: layout(.thumbnails(3)))

        let shifted = try layout(.thumbnails(3, dx: 87))
        frame(showing: [shifted], measured: true)
        XCTAssertNil(labels.shift)
        XCTAssertTrue(noted("shift 87.0 (not replayed)"))
        XCTAssertEqual(drawnCentres, shifted.captions.map(\.centre))
        XCTAssertEqual(overlay.renders.last?.labels.compactMap(\.shift), [])
    }

    func testWithoutAnAddTheLabelsGoStraightToWhereTheReaderReportsTheThumbnails() throws {
        let labels = makeLabels { $0.add = nil }
        try open(labels, onto: layout(.thumbnails(3)))

        let added = try layout(.thumbnails(4))
        frame(showing: [added], measured: true)
        XCTAssertNil(labels.reflow)
        XCTAssertTrue(noted("desktop added (not replayed)"))
        XCTAssertEqual(drawnCentres, added.captions.map(\.centre))
    }

    func testWithoutARemoveTheLabelsGoStraightToWhereTheReaderReportsTheThumbnails() throws {
        let labels = makeLabels { $0.remove = nil }
        try open(labels, onto: layout(.thumbnails(3)))

        let removed = try layout(.thumbnails(2))
        frame(showing: [removed], measured: true)
        XCTAssertNil(labels.reflow)
        XCTAssertTrue(noted("desktop removed (not replayed)"))
        XCTAssertEqual(drawnCentres, removed.captions.map(\.centre))
    }

    /// A click on the add button, which the window server confirms: no move towards where the thumbnails will go.
    func testWithoutAnAddAClickOnTheAddButtonMovesNoLabels() throws {
        let labels = makeLabels { $0.add = nil }
        let thumbnails = try layout(.thumbnails(3))
        open(labels, onto: thumbnails)

        let add = try XCTUnwrap(thumbnails.addButton)
        labels.handleClick(at: CGPoint(x: add.midX, y: add.midY))
        labels.missionControlBegan(at: system.now)
        XCTAssertNil(labels.reflow)
        XCTAssertTrue(noted("add from the click (not replayed)"))
        frame(showing: [thumbnails])
        XCTAssertEqual(drawnCentres, thumbnails.captions.map(\.centre))
    }

    /// Another desktop chosen: the labels stay with the bar, uncovered, until the reader reports the close.
    func testWithoutAZoomAClickOnAnotherDesktopLeavesTheLabelsWithTheBar() throws {
        let labels = makeLabels { $0.zoom = nil }
        let thumbnails = try layout(.thumbnails(3))
        open(labels, onto: thumbnails)

        labels.handleClick(at: DockBar.thumbnails(3).point(at: 1))
        XCTAssertNil(labels.zoom)
        XCTAssertTrue(noted("chose Desktop 2 (not replayed)"))
        frame(showing: [thumbnails])
        XCTAssertTrue(labels.isTracking)
        XCTAssertNil(labels.zoomCover)
        XCTAssertEqual(drawnCentres, thumbnails.captions.map(\.centre))
    }

    /// The first thumbnail picked up, as the window server announces it, with the pointer on it.
    private func pickUpTheFirstThumbnail(_ labels: MissionControlLabels, of thumbnails: BarLayout) {
        open(labels, onto: thumbnails)
        let first = DockBar.thumbnails(3).point(at: 0)
        movePointer(to: first)
        frame(showing: [thumbnails])
        swipe.press(at: first)
        labels.missionControlBegan(at: system.now)
        XCTAssertNotNil(labels.drag)
    }

    func testWithoutMakingRoomTheThumbnailsADragPassesGoAsideAtOnce() throws {
        let labels = makeLabels { $0.makeRoom = nil }
        let thumbnails = try layout(.thumbnails(3))
        pickUpTheFirstThumbnail(labels, of: thumbnails)

        movePointer(to: DockBar.thumbnails(3).point(at: 2))
        frame(showing: [thumbnails])
        // Taken one place along, the second thumbnail moves aside into the first's place.
        XCTAssertEqual(labels.drag?.gap, 1)
        XCTAssertEqual(labels.drag?.moves.isEmpty, true)
        XCTAssertEqual(labels.drag?.movingUntil.isEmpty, true)
        let centres = thumbnails.buttons.map(\.frame.midX)
        XCTAssertEqual(overlay.renders.last?.labels.map(\.key), ["2", "3"])
        XCTAssertEqual(overlay.renders.last?.labels.map(\.centre.x), [centres[0], centres[2]])
        XCTAssertEqual(overlay.renders.last?.labels.compactMap(\.grow), [])
    }

    /// A dragged thumbnail let go: its label shows once the window server says the drag is over.
    func testWithoutADropSettleTheDroppedLabelShowsOnceTheDragIsOver() throws {
        let labels = makeLabels { $0.dropSettle = nil }
        let thumbnails = try layout(.thumbnails(3))
        pickUpTheFirstThumbnail(labels, of: thumbnails)

        labels.handleDrop(at: DockBar.thumbnails(3).point(at: 0))
        XCTAssertEqual(labels.drag?.dropped, true)
        XCTAssertNil(labels.drag?.settlesAt)
        for _ in 0..<30 { frame(showing: [thumbnails]) }
        XCTAssertEqual(overlay.renders.last?.labels.map(\.key), ["2", "3"])

        labels.windowServerEvent(WindowServerEvents.missionControlEnded, at: system.now, payload: [])
        frame(showing: [thumbnails])
        XCTAssertEqual(overlay.renders.last?.labels.map(\.key), ["1", "2", "3"])
    }
}
