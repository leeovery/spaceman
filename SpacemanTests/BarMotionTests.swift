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
        let motion = BarSource.dock().motion
        XCTAssertEqual(motion.open, .replay(timing(0.008, 0.265, 0.488, 0.040, 0.587, 1.003)))
        XCTAssertEqual(motion.close, .replay(timing(0.060, 0.240, 0.411, 0.457, 0.337, 1.132)))
        XCTAssertEqual(motion.closeExpanded, .replay(timing(0.060, 0.236, 0.436, 0.241, 0.514, 1.046)))
        XCTAssertEqual(motion.clickClose, .replay(timing(0.064, 0.236, 0.814, 0.835, 0.185, 0.884)))
        XCTAssertEqual(motion.choose, .replay(timing(0.014, 0.305, 0.436, 0.241, 0.514, 1.046)))
        XCTAssertEqual(motion.reverse, .replay(timing(0.010, 0.245, 0.42, 0, 0.58, 1)))
        XCTAssertEqual(motion.shift, .replay(timing(0.040, 0.220, 0.0, 0.6, 0.6, 1.05)))
        XCTAssertEqual(motion.add, .replay(timing(0.023, 1.0, 0.4, 0.0, 0.6, 1.05)))
        XCTAssertEqual(motion.remove, .replay(timing(0.093, 0.200, 0.1, 0.5, 0.3, 0.9)))
        XCTAssertEqual(motion.makeRoom, .replay(timing(0, 0.215, 0.244, 0.674, 0.621, 1.0)))
        XCTAssertEqual(motion.zoom, .replay(timing(0.048, 0.196, 0, 0, 1, 1)))
        XCTAssertEqual(motion.dropSettle, .replay(0.25))
    }

    /// The Dock grows its bar of names on one timing across and down alike, and its captions ride the grow onto a
    /// magnifying bar on another.
    func testTheDockGrowsTheNamesOnOneTimingAcrossAndDownAlike() {
        XCTAssertEqual(BarSource.dock().motion.grow, .replay(GrowMotion(
            thumbnails: .both(timing(0.092, 0.200, 0.1, 0.4, 0.6, 1.05)),
            captions: .both(timing(0.044, 0.197, 0.778, 0.857, 0.59, 0.898)),
            captionsGone: 0.25, pillGone: 0.5, rideSpread: 0.02)))
    }

    /// WindowManager replays its open and its names row's close as filmed: the open on a critically damped spring, ω
    /// 24/s, released 18ms after 1508, late enough to keep the plates over the row's first frames; the close on the
    /// five closes' pooled curve; a close turned back on the open's spring; the thumbnails' slide back to the middle at
    /// 15 as section 5 has it, 35ms after Accessibility reports them centred, over 631ms. Its desktops added and
    /// removed are hidden, on a stated guess, and its grow's start; the thumbnails' close and every click and drag are
    /// followed, with why.
    func testWindowManagerReplaysItsOpenNamesCloseReverseAndShiftHidesWhatItsAccessibilityLeadsAndFollowsTheRest() {
        let motion = SpacesBarHost.windowManager.fakeSource().motion
        XCTAssertEqual(motion.open, .replay(.spring(omega: 24, delay: 0.018)))
        XCTAssertEqual(motion.close, .replay(timing(0.019, 0.261, 0.251, 0.010, 0.238, 1.025)))
        XCTAssertEqual(motion.reverse, motion.open)
        XCTAssertEqual(motion.shift, .replay(timing(0.035, 0.631, 0.358, 0.967, 0.159, 0.994)))
        var spans: [BarMotion.Kind: TimeInterval] = [:]
        for kind in BarMotion.Kind.allCases {
            if case .hide(let span, _)? = answer(kind, in: motion) { spans[kind] = span }
        }
        XCTAssertEqual(spans, [.add: 1, .remove: 1])
        let followed: [BarMotion.Kind] = [
            .closeExpanded, .clickClose, .choose, .makeRoom, .zoom, .dropSettle,
        ]
        for kind in followed {
            guard case .follow(let why)? = answer(kind, in: motion) else { return XCTFail("\(kind) isn't followed") }
            XCTAssertFalse(why.isEmpty, "\(kind)")
        }
    }

    /// WindowManager's grow at 15 is replayed from the pointer reaching the names on the captions' fits (section 2):
    /// across, 105ms on, over 544ms, on (0.160, 1.089, 0.493, 0.980); down from their 11pt jump up, 105ms on, over
    /// 628ms, on (0.143, 1.033, 0.301, 0.992). Its start is hidden until 420ms after the pointer, from the reading that
    /// reports the thumbnails; where it isn't replayed, from that reading, for 550ms onto a magnifying bar, whose every
    /// picture is in place by about 570ms after the pointer, and for 670ms onto any other, the pointer's entry unknown.
    func testWindowManagerReplaysTheGrowsTailOnTheCaptionsFitsItsStartHidden() throws {
        let grow = try XCTUnwrap(SpacesBarHost.windowManager.fakeSource().motion.grow?.timing)
        let ride = MoveTiming.perAxis(
            x: timing(0.105, 0.544, 0.160, 1.089, 0.493, 0.980), y: timing(0.105, 0.628, 0.143, 1.033, 0.301, 0.992))
        XCTAssertEqual(grow.thumbnails, ride)
        XCTAssertEqual(grow.captions, ride)
        XCTAssertEqual(grow.jump, 11)
        XCTAssertEqual(grow.hidden, GrowHide(shown: 0.42, span: 0.67, magnifyingSpan: 0.55))
        XCTAssertEqual(grow.hidden?.span(magnifies: true), 0.55)
        XCTAssertEqual(grow.hidden?.span(magnifies: false), 0.67)
        XCTAssertNil(BarSource.dock().motion.grow?.timing?.hidden, "the Dock's grow is replayed whole")
        XCTAssertEqual(BarSource.dock().motion.grow?.timing?.jump, 0)
    }

    /// The Dock's bar follows the fingers as they go and finishes a swipe as it reports, which the labels follow:
    /// no lag, no finish replayed.
    func testTheDockFollowsASwipeAsItComesAndFinishesItAsItReports() {
        let still = SwipeMotion.Way(lag: 0, finish: nil)
        XCTAssertEqual(BarSource.dock().swipe, SwipeMotion(opening: still, closing: still))
    }

    /// WindowManager shows a swipe 65ms behind the fingers opening and 60ms closing, and finishes it on a critically
    /// damped spring (section 7): opening, ω 25/s released at the lift, however fast the fingers lift. Closing, as
    /// the owner's logged closes and the watch films fit it: ω 26/s released 8ms after the lift, 3/s stiffer for each
    /// bar height a second past 3 up to 40, from no less than 0.4 of the fingers' way. Those count from film27's tap
    /// getting each event, which the event's own timestamp, Spaceman's clock, leads by 7ms: so 7ms more on each.
    func testWindowManagerShowsASwipeBehindTheFingersAndFinishesItOnASpring() throws {
        let swipe = SpacesBarHost.windowManager.fakeSource().swipe
        XCTAssertEqual(WindowManagerMotion.eventLead, 0.007)
        XCTAssertEqual(swipe.opening.lag, 0.072, accuracy: 1e-12)
        XCTAssertEqual(swipe.opening.finish, SwipeFinish(omega: 25, delay: 0.007))
        XCTAssertEqual(swipe.closing.lag, 0.067, accuracy: 1e-12)
        let closing = try XCTUnwrap(swipe.closing.finish)
        XCTAssertEqual(closing.delay, 0.015, accuracy: 1e-12)
        XCTAssertEqual(closing, SwipeFinish(
            omega: 26, delay: closing.delay, stiffening: 3, stiffensPast: 3, stiffest: 40, leastStart: 0.4))
        XCTAssertEqual(swipe.way(startingAt: 1), swipe.opening)
        XCTAssertEqual(swipe.way(startingAt: 0), swipe.closing)
    }

    /// WindowManager springs a close let go slower than 0.5 bar heights a second back open, short of halfway, on the
    /// open's finish (lee-clip-1400's motion.log); every open let go finishes, a slow one unfilmed.
    func testWindowManagerSpringsBackACloseLetGoSlowerThanHalfABarASecond() {
        let swipe = SpacesBarHost.windowManager.fakeSource().swipe
        XCTAssertEqual(swipe.closing.springBack,
                       SwipeSpringBack(speed: 0.5, reach: 0.5, timing: .spring(omega: 25, delay: 0.007)))
        XCTAssertNil(swipe.opening.springBack)
    }

    /// WindowManager holds the row of a closing swipe it never took at rest: its close starts within 60ms of the lift,
    /// its second event 50ms or more after that start, or with none the labels go 180ms after the lift. The Dock holds
    /// none; no open is held.
    func testWindowManagerHoldsAnUntakenSwipesCloseUntilItsSecondEvent() {
        let swipe = SpacesBarHost.windowManager.fakeSource().swipe
        XCTAssertEqual(swipe.closing.hold, SwipeHold(untakenReach: 0.06, eventGap: 0.05, latest: 0.18))
        XCTAssertNil(swipe.opening.hold)
        XCTAssertNil(BarSource.dock().swipe.closing.hold)
    }

    /// A swipe springs back let go slower than its speed, turning back included, and short of its reach; at either
    /// or past it, it finishes.
    func testASwipeSpringsBackLetGoSlowerThanItsSpeedShortOfItsReach() {
        let back = SwipeSpringBack(speed: 0.5, reach: 0.5, timing: .spring(omega: 24.25, delay: 0.007))
        XCTAssertTrue(back.springsBack(reached: 0.107, speed: 0.35))
        XCTAssertTrue(back.springsBack(reached: 0.02, speed: 0))
        XCTAssertTrue(back.springsBack(reached: 0.3, speed: -1))
        XCTAssertFalse(back.springsBack(reached: 0.116, speed: 0.5))
        XCTAssertFalse(back.springsBack(reached: 0.21, speed: 0.57))
        XCTAssertFalse(back.springsBack(reached: 0.5, speed: 0.2))
    }

    // MARK: - A spring

    /// A critically damped spring released at rest goes 1 - (1 + ωt)e^-ωt of the way t seconds in, from no speed,
    /// and lasts until it is within 0.1% of its end, whatever its start: about 0.39s at ω 24.
    func testASpringGoesAsACriticallyDampedSpringReleasedAtRest() {
        let spring = MotionTiming.spring(omega: 24, delay: 0.010)
        XCTAssertEqual(spring.delay, 0.010)
        XCTAssertEqual(spring.duration, 9.24 / 24, accuracy: 1e-12)
        for seconds in [0.01, 0.05, 0.1, 0.2, 0.3] {
            let expected = 1 - (1 + 24 * seconds) * exp(-24 * seconds)
            XCTAssertEqual(Double(spring.progress(at: 10.010 + seconds, from: 10)), expected, accuracy: 1e-9)
        }
        XCTAssertEqual(spring.progress(at: 10.010, from: 10), 0)
        XCTAssertLessThan(spring.progress(at: 10.0101, from: 10), 1e-5)
        let cut = 1 - spring.curve.value(at: 0.999_999)
        XCTAssertLessThanOrEqual(cut, Spring.settled)
        XCTAssertGreaterThan(cut, Spring.settled / 2)
        XCTAssertEqual(spring.progress(at: spring.end(from: 10) + 1e-9, from: 10), 1)
    }

    /// The bar's spring after a swipe's lift, ω 23/s pooled, comes within 1% of its end 289ms on (section 7).
    func testASwipesSpringSettlesAsFilmed() {
        let finish = MotionTiming.spring(omega: 23, delay: 0)
        XCTAssertEqual(Double(finish.progress(at: 0.289, from: 0)), 0.99, accuracy: 0.001)
    }

    /// Only the host's bar source asks for its motion: nowhere else in the app is the Dock's or WindowManager's asked,
    /// so every motion answered is the one the environment hands on, which a test may change.
    func testNothingInTheAppButTheBarSourceAsksForAHostsMotion() throws {
        XCTAssertEqual(try AppSources.lines(
            using: ["DockMotion", "WindowManagerMotion"],
            outside: ["BarSource.swift", "DockMotion.swift", "WindowManagerMotion.swift"]), [])
    }

    // MARK: - An answer

    func testAnAnswerGivesATimingOnlyWhereItReplaysAndASpanOnlyWhereItHides() {
        let replay = Disposition<TimeInterval>.replay(0.25), follow = Disposition<TimeInterval>.follow("why")
        let hide = Disposition<TimeInterval>.hide(for: 0.4, "why")
        XCTAssertEqual([replay.timing, follow.timing, hide.timing], [0.25, nil, nil])
        XCTAssertEqual([replay.span, follow.span, hide.span], [nil, nil, 0.4])
    }

    // MARK: - The gate

    /// What starts a motion in the tracker, where it starts it.
    private enum Trigger {
        /// Tracking beginning, from the poll, a swipe or the window server: `beginTracking`.
        case trackingStart
        /// The window server's "Mission Control began" with no replayed close running: `missionControlBegan`.
        case windowServerBegan
        /// The window server's "Mission Control began" while a replayed close runs: `missionControlBegan`.
        case askedBackWhileClosing
        /// The reader reporting the bar gone or fully up from rest: `restingPlacement`'s `startClose`.
        case closeReported
        /// The reader reporting the bar back in while a close it reported is replayed: `timedPlacement`.
        case closeTurnedBack
        /// The pointer entering a bar of names, followed each frame: `pointerMoved`.
        case pointerIntoNames
        /// A reading showing a bar of names grown into thumbnails: `take`'s `noticeHiddenGrow`.
        case growReported
        /// A reading laying the bar out afresh: thumbnails slid, or a desktop more or fewer, by `take`'s
        /// `noticeShift` and `noticeDesktopsChange`.
        case layoutChange
        /// A click, off the bars or on a thumbnail, from the swipe tracker's tap: `handleClick`.
        case click
        /// A click on the add or a close button, confirmed by the window server: `startReflow`.
        case confirmedClick
        /// A thumbnail pressed and picked up, as the window server announces, then moved and let go: `startDrag`,
        /// `dragMoved`, `handleDrop`.
        case drag
    }

    /// Each motion's triggers in the tracker as it is: those that start its replay, and those that start its hide,
    /// none where the tracker has no hide for it.
    private let triggers: [BarMotion.Kind: (replay: [Trigger], hide: [Trigger])] = [
        .open: ([.windowServerBegan], [.trackingStart]),
        .close: ([.closeReported], []),
        .closeExpanded: ([.closeReported], []),
        .clickClose: ([.click], []),
        .choose: ([.click], []),
        .reverse: ([.askedBackWhileClosing, .closeTurnedBack], [.askedBackWhileClosing, .closeTurnedBack]),
        .shift: ([.layoutChange], [.layoutChange]),
        .grow: ([.pointerIntoNames], [.growReported]),
        .add: ([.layoutChange, .confirmedClick], [.layoutChange]),
        .remove: ([.layoutChange, .confirmedClick], [.layoutChange]),
        .makeRoom: ([.drag], []),
        .zoom: ([.click], []),
        .dropSettle: ([.drag], []),
    ]

    /// Whether the tracker sees `trigger` with `features` on, answering the bar's motions as `motion` does.
    private func sees(_ trigger: Trigger, with features: BarFeatures, motion: BarMotion) -> Bool {
        guard features.contains(.perFrameTracking) else { return false }
        switch trigger {
        case .trackingStart, .closeReported, .pointerIntoNames, .growReported, .layoutChange: return true
        case .windowServerBegan: return features.contains(.windowServerEvents)
        case .askedBackWhileClosing:
            let closes: [BarMotion.Kind] = [.close, .closeExpanded, .clickClose, .choose]
            return features.contains(.windowServerEvents)
                && closes.contains { replays($0, with: features, motion: motion) }
        case .closeTurnedBack:
            let closes: [BarMotion.Kind] = [.close, .closeExpanded]
            return closes.contains { replays($0, with: features, motion: motion) }
        case .click: return features.contains(.clicks)
        case .confirmedClick, .drag: return features.isSuperset(of: [.clicks, .windowServerEvents])
        }
    }

    /// Whether the tracker replays `kind` with `features` on: `motion` has its timing, and something starts it.
    private func replays(_ kind: BarMotion.Kind, with features: BarFeatures, motion: BarMotion) -> Bool {
        guard case .replay? = answer(kind, in: motion) else { return false }
        return triggers[kind]?.replay.contains { sees($0, with: features, motion: motion) } ?? false
    }

    /// Whether the tracker hides the labels for `kind` with `features` on: something it sees starts one of its hides
    /// for it.
    private func hides(_ kind: BarMotion.Kind, with features: BarFeatures, motion: BarMotion) -> Bool {
        triggers[kind]?.hide.contains { sees($0, with: features, motion: motion) } ?? false
    }

    /// An answer, its timing left out.
    private enum Answer: Equatable {
        case replay
        case follow(String)
        case hide(TimeInterval, String)

        /// Why it follows or hides, if it does.
        var why: String? {
            switch self {
            case .replay: return nil
            case .follow(let why), .hide(_, let why): return why
            }
        }
    }

    private func answer<Timing>(_ disposition: Disposition<Timing>?) -> Answer? {
        switch disposition {
        case .replay?: return .replay
        case .follow(let why)?: return .follow(why)
        case .hide(let span, let why)?: return .hide(span, why)
        case nil: return nil
        }
    }

    /// `motion`'s answer to `kind`.
    private func answer(_ kind: BarMotion.Kind, in motion: BarMotion) -> Answer? {
        switch kind {
        case .open: return answer(motion.open)
        case .close: return answer(motion.close)
        case .closeExpanded: return answer(motion.closeExpanded)
        case .clickClose: return answer(motion.clickClose)
        case .choose: return answer(motion.choose)
        case .reverse: return answer(motion.reverse)
        case .shift: return answer(motion.shift)
        case .grow: return answer(motion.grow)
        case .add: return answer(motion.add)
        case .remove: return answer(motion.remove)
        case .makeRoom: return answer(motion.makeRoom)
        case .zoom: return answer(motion.zoom)
        case .dropSettle: return answer(motion.dropSettle)
        }
    }

    /// What is wrong with a motion's answer.
    private enum Fault: Equatable {
        /// It happens on screen, and has none.
        case unanswered
        /// It is replayed or hidden, and nothing the tracker sees starts that.
        case unstarted
        /// It is followed or hidden with no reason why.
        case noReason
        /// It is hidden for no time.
        case noSpan
    }

    /// What is wrong with each of `motion`'s answers on a host with `features` on. Every motion happens on screen
    /// once the tracker follows the bar per frame, as the user causes it, whichever features are on: those decide
    /// only which triggers the tracker sees, and so which motions it can replay or hide.
    private func faults(_ motion: BarMotion, features: BarFeatures) -> [BarMotion.Kind: Fault] {
        var faults: [BarMotion.Kind: Fault] = [:]
        for kind in BarMotion.Kind.allCases {
            let given = answer(kind, in: motion)
            if given?.why?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
                faults[kind] = .noReason
            } else if case .hide(let span, _)? = given, span <= 0 {
                faults[kind] = .noSpan
            } else if features.contains(.perFrameTracking) {
                switch given {
                case nil: faults[kind] = .unanswered
                case .replay? where !replays(kind, with: features, motion: motion),
                     .hide? where !hides(kind, with: features, motion: motion):
                    faults[kind] = .unstarted
                default: break
                }
            }
        }
        return faults
    }

    /// Every motion is named, and has its triggers, so a new one can't slip past the gate.
    func testEveryMotionIsNamedWithTheTriggersThatStartIt() {
        let fields = Mirror(reflecting: BarMotion()).children.compactMap(\.label)
        XCTAssertEqual(fields, BarMotion.Kind.allCases.map(\.rawValue))
        XCTAssertEqual(Set(triggers.keys), Set(BarMotion.Kind.allCases))
    }

    /// The gate itself: each host, under its own features, answers every motion that happens on screen, replays or
    /// hides only what the tracker sees start, and follows or hides with why. The tests after it pin the gate's
    /// workings on today's answers.
    func testEveryHostAnswersEveryMotionAsTheGateHasIt() {
        for host in [SpacesBarHost.dock, .windowManager] {
            let source = host.fakeSource()
            XCTAssertEqual(faults(source.motion, features: source.features), [:], "\(host)")
        }
    }

    /// WindowManager passes the gate with its events and every feature on, as it does with tracking off; tracking per
    /// frame without the window server's events, nothing starts its replayed open. A motion left unanswered is caught.
    func testWindowManagerPassesTheGateWithItsEventsAndAnyOtherFeatures() {
        var motion = SpacesBarHost.windowManager.fakeSource().motion
        let withEvents: BarFeatures = [.perFrameTracking, .windowServerEvents]
        for features in [withEvents, .all, BarFeatures.all.subtracting(.perFrameTracking)] {
            XCTAssertEqual(faults(motion, features: features), [:], "\(features)")
        }
        XCTAssertEqual(faults(motion, features: .perFrameTracking), [.open: .unstarted])
        motion.zoom = nil
        XCTAssertEqual(faults(motion, features: withEvents), [.zoom: .unanswered])
    }

    /// Without the clicks and the window server's events, the Dock's replays of the open, the clicks and the drags
    /// start nothing, though those motions still happen; the swipes alone see none of them. The closes, the reverse,
    /// the shift, the grow and the desktops added and removed start from the reader and the pointer alone.
    func testAReplayNeedsATriggerTheTrackerSees() {
        let motion = BarSource.dock().motion
        XCTAssertEqual(faults(motion, features: .perFrameTracking), [
            .open: .unstarted, .clickClose: .unstarted, .choose: .unstarted, .makeRoom: .unstarted, .zoom: .unstarted,
            .dropSettle: .unstarted,
        ])
        XCTAssertEqual(faults(motion, features: [.perFrameTracking, .windowServerEvents]), [
            .clickClose: .unstarted, .choose: .unstarted, .makeRoom: .unstarted, .zoom: .unstarted,
            .dropSettle: .unstarted,
        ])
        XCTAssertEqual(faults(motion, features: [.perFrameTracking, .clicks]), [
            .open: .unstarted, .makeRoom: .unstarted, .dropSettle: .unstarted,
        ])
        XCTAssertEqual(faults(motion, features: [.perFrameTracking, .swipes, .windowServerEvents]), [
            .clickClose: .unstarted, .choose: .unstarted, .makeRoom: .unstarted, .zoom: .unstarted,
            .dropSettle: .unstarted,
        ])
    }

    /// A reverse starts only from a replayed close: with the closes the reader reports followed, only the window
    /// server's event asking Mission Control back during a click's replayed close starts it, and with those followed
    /// too, nothing does.
    func testAReverseIsStartedOnlyWhileAReplayedCloseRuns() {
        var motion = BarSource.dock().motion
        motion.close = .follow("why")
        motion.closeExpanded = .follow("why")
        XCTAssertEqual(faults(motion, features: .all), [:])
        XCTAssertEqual(faults(motion, features: [.perFrameTracking, .clicks]), [
            .open: .unstarted, .reverse: .unstarted, .makeRoom: .unstarted, .dropSettle: .unstarted,
        ])
        motion.reverse = .hide(for: 0.3, "why")
        XCTAssertNil(faults(motion, features: .all)[.reverse])
        motion.clickClose = .follow("why")
        motion.choose = .follow("why")
        XCTAssertEqual(faults(motion, features: .all)[.reverse], .unstarted)
    }

    /// A hide needs a trigger the tracker sees, and a hide in the tracker that it starts: the open's from tracking's
    /// start, the poll's included, the grow's, the shift's and the desktops' added and removed, the reverse's from a
    /// replayed close, and none of what a click or a drag starts, even with the swipe tracker on.
    func testAHideNeedsATriggerTheTrackerSeesAndAHideOfItsOwn() {
        var motion = BarMotion()
        let hideable: [BarMotion.Kind] = [.open, .shift, .grow, .add, .remove]
        motion.open = .hide(for: 0.2, "why")
        motion.shift = .hide(for: 0.7, "why")
        motion.grow = .hide(for: 0.7, "why")
        motion.add = .hide(for: 1, "why")
        motion.remove = .hide(for: 0.3, "why")
        for kind in [BarMotion.Kind.reverse, .clickClose, .choose, .makeRoom, .zoom, .dropSettle] {
            XCTAssertEqual(faults(motion, features: .perFrameTracking)[kind], .unanswered, "\(kind)")
        }
        XCTAssertTrue(hideable.allSatisfy { faults(motion, features: .perFrameTracking)[$0] == nil })
        motion.zoom = .hide(for: 0.2, "why")
        motion.clickClose = .hide(for: 0.2, "why")
        motion.makeRoom = .hide(for: 0.2, "why")
        XCTAssertEqual(faults(motion, features: .all)[.zoom], .unstarted)
        XCTAssertEqual(faults(motion, features: .all)[.clickClose], .unstarted)
        XCTAssertEqual(faults(motion, features: .all)[.makeRoom], .unstarted)
        motion.close = .hide(for: 0.2, "why")
        XCTAssertEqual(faults(motion, features: .perFrameTracking)[.close], .unstarted)
    }

    /// A follow or a hide always gives why, blank not counting, and a hide lasts some time, whichever features are
    /// on.
    func testAFollowOrAHideAlwaysGivesWhyAndAHideLasts() {
        var motion = SpacesBarHost.windowManager.fakeSource().motion
        motion.close = .follow("")
        motion.closeExpanded = .hide(for: 0.2, " \n")
        motion.grow = .hide(for: 0, "why")
        motion.shift = .hide(for: -0.1, "why")
        for features in [BarFeatures(), .perFrameTracking, .all] {
            let found = faults(motion, features: features)
            XCTAssertEqual(found[.close], .noReason, "\(features)")
            XCTAssertEqual(found[.closeExpanded], .noReason, "\(features)")
            XCTAssertEqual(found[.grow], .noSpan, "\(features)")
            XCTAssertEqual(found[.shift], .noSpan, "\(features)")
        }
    }

    func testTheEnvironmentCarriesItsHostsMotionLiveAndOnFakes() {
        XCTAssertEqual(TrackerEnvironment.live(on: .dock).source.motion, DockMotion.motion)
        XCTAssertEqual(TrackerEnvironment.live(on: .windowManager).source.motion, WindowManagerMotion.motion)
        let throwaway = ThrowawayDefaults(prefix: "BarMotionTests")
        addTeardownBlock { throwaway.discard() }
        let system = FakeSystem(defaults: throwaway.defaults)
        XCTAssertEqual(system.environment().source.motion, DockMotion.motion)
        system.host = .windowManager
        XCTAssertEqual(system.environment().source.motion, WindowManagerMotion.motion)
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

/// The tracker on fakes, on the Dock but for a motion of the bar its host follows: the labels follow the reader's end
/// state as it comes instead of replaying it.
final class MotionNotReplayedTests: MotionOnFakesTestCase {

    private let offTheBars = CGPoint(x: 1259, y: 623)
    /// Why a motion is followed.
    private static let why = "the test follows it"

    // MARK: Opening and closing

    func testWithoutAnOpenTheLabelsWaitForTheReadersFirstBar() throws {
        let labels = makeLabels { $0.open = .follow(Self.why) }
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
        let labels = makeLabels { $0.close = .follow(Self.why) }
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
        let labels = makeLabels { $0.close = .follow(Self.why) }
        try open(labels, onto: layout(.names(3)))

        frame(showing: [])
        XCTAssertNil(labels.slide)
        XCTAssertFalse(labels.isTracking)
    }

    func testWithoutAnExpandedCloseTheLabelsGoUpWithTheThumbnailsAsReported() throws {
        let labels = makeLabels { $0.closeExpanded = .follow(Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))

        try frame(showing: [layout(.thumbnails(3), retraction: 1)])
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 1)
    }

    func testWithoutAClickCloseAClickOffTheBarsLeavesTheLabelsWithTheBar() throws {
        let labels = makeLabels { $0.clickClose = .follow(Self.why) }
        let thumbnails = try layout(.thumbnails(3))
        open(labels, onto: thumbnails)

        labels.handleClick(at: offTheBars)
        XCTAssertNil(labels.slide)
        XCTAssertTrue(noted("close expanded from a click (not replayed)"))
        frame(showing: [thumbnails])
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
    }

    func testWithoutAChoiceAClickOnTheCurrentDesktopLeavesTheLabelsWithTheBar() throws {
        let labels = makeLabels { $0.choose = .follow(Self.why) }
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
        let labels = makeLabels { $0.reverse = .follow(Self.why) }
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
        let labels = makeLabels { $0.reverse = .follow(Self.why) }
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

    /// A replayed close turned back by the window server's event with no reverse replayed, the reader still reporting
    /// the bar up as it returns: no close starts again, and the labels go back to rest once it reports the bar in.
    func testWithoutAReverseACloseTurnedBackStartsNoCloseUntilTheBarIsBackIn() throws {
        let labels = makeLabels { $0.reverse = .follow(Self.why) }
        let names = try layout(.names(3)), up = try layout(.names(3), retraction: 1)
        open(labels, onto: names)
        frame(showing: [up])
        XCTAssertEqual(labels.slide?.to, 1)

        labels.missionControlBegan(at: system.now)
        XCTAssertNil(labels.slide)
        for _ in 0..<3 {
            frame(showing: [up])
            XCTAssertNil(labels.slide)
        }
        frame(showing: [names])
        XCTAssertNil(labels.closeTurnedBackAt)
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
        frame(showing: [up])
        XCTAssertEqual(labels.slide?.to, 1)
    }

    /// Turned back, the reader having the bar gone: the labels wait hidden for it to come back, and go with Mission
    /// Control if it doesn't.
    func testWithoutAReverseACloseTurnedBackWaitsHiddenForTheBar() throws {
        let labels = makeLabels { $0.reverse = .follow(Self.why) }
        open(labels, onto: try layout(.names(3)))
        frame(showing: [])
        XCTAssertEqual(labels.slide?.to, 1)

        labels.missionControlBegan(at: system.now)
        let turned = system.now
        while system.now - turned < 0.28 {
            frame(showing: [])
            XCTAssertTrue(labels.isTracking)
            XCTAssertNil(labels.slide)
        }
        frame(showing: [])
        frame(showing: [])
        XCTAssertFalse(labels.isTracking)
    }

    // MARK: The thumbnails moving

    /// The pointer into the names, and the reader reporting the thumbnails two frames later, as a grow under way: the
    /// labels move to them only once reported, and ride nothing there.
    func testWithoutAGrowTheLabelsStayOnTheNamesUntilTheReaderReportsTheThumbnails() throws {
        let labels = makeLabels { $0.grow = .follow(Self.why) }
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
        let labels = makeLabels { $0.shift = .follow(Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))

        let shifted = try layout(.thumbnails(3, dx: 87))
        frame(showing: [shifted], measured: true)
        XCTAssertNil(labels.shift)
        XCTAssertTrue(noted("shift 87.0 (not replayed)"))
        XCTAssertEqual(drawnCentres, shifted.captions.map(\.centre))
        XCTAssertEqual(overlay.renders.last?.labels.compactMap(\.shift), [])
    }

    func testWithoutAnAddTheLabelsGoStraightToWhereTheReaderReportsTheThumbnails() throws {
        let labels = makeLabels { $0.add = .follow(Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))

        let added = try layout(.thumbnails(4))
        frame(showing: [added], measured: true)
        XCTAssertNil(labels.reflow)
        XCTAssertTrue(noted("desktop added (not replayed)"))
        XCTAssertEqual(drawnCentres, added.captions.map(\.centre))
    }

    func testWithoutARemoveTheLabelsGoStraightToWhereTheReaderReportsTheThumbnails() throws {
        let labels = makeLabels { $0.remove = .follow(Self.why) }
        try open(labels, onto: layout(.thumbnails(3)))

        let removed = try layout(.thumbnails(2))
        frame(showing: [removed], measured: true)
        XCTAssertNil(labels.reflow)
        XCTAssertTrue(noted("desktop removed (not replayed)"))
        XCTAssertEqual(drawnCentres, removed.captions.map(\.centre))
    }

    /// A click on the add button, which the window server confirms: no move towards where the thumbnails will go.
    func testWithoutAnAddAClickOnTheAddButtonMovesNoLabels() throws {
        let labels = makeLabels { $0.add = .follow(Self.why) }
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
        let labels = makeLabels { $0.zoom = .follow(Self.why) }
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
        let labels = makeLabels { $0.makeRoom = .follow(Self.why) }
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
        let labels = makeLabels { $0.dropSettle = .follow(Self.why) }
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

/// The tracker on fakes following a trackpad swipe as its host shows it: the fingers' place its lag behind them while
/// they are down, and, once they lift, its finish replayed or its reports followed.
final class SwipeMotionTests: MotionOnFakesTestCase {

    /// A host whose bar trails the fingers by `lag` either way and finishes a swipe on `finish`, if any.
    private func makeLabels(
        lag: TimeInterval, finish: SwipeFinish? = nil, springBack: SwipeSpringBack? = nil, hold: SwipeHold? = nil
    ) -> MissionControlLabels {
        var environment = system.environment()
        let way = SwipeMotion.Way(lag: lag, finish: finish, springBack: springBack)
        var closing = way
        closing.hold = hold
        environment.source.swipe = SwipeMotion(opening: way, closing: closing)
        return MissionControlLabels(
            environment: environment, overlay: overlay, swipe: swipe, reader: reader, clock: clock)
    }

    private let finish = SwipeFinish(omega: 24, delay: 0)

    /// The fingers down, the swipe starting with the bar where the tracker has it.
    private func fingersDown() {
        swipe.fingersDown(at: system.now)
    }

    /// The trackpad reporting the fingers' place as `retraction`, at `time`.
    private func swipe(to retraction: CGFloat, at time: TimeInterval) {
        system.now = time
        swipe.state = .swiping(retraction: retraction)
        swipe.onSwipe?()
    }

    /// The fingers lifting at `time`, at `retraction`, at `velocity` bar heights a second.
    private func lift(at retraction: CGFloat, at time: TimeInterval, velocity: Double = 0) {
        system.now = time
        swipe.isGestureActive = false
        swipe.state = .released(time: time, retraction: retraction, direction: 0, velocity: velocity)
        swipe.onSwipe?()
    }

    /// A frame reaching the screen at `target`, drawn a frame before, the reader answering with `bars`.
    private func frame(reaching target: TimeInterval, showing bars: [BarLayout]) {
        system.now = target - clock.frameDuration
        reader.answer(layouts: bars, barFrame: bars.first?.frame, selected: bars.map { _ in 0 }, at: system.now,
                      measured: false)
        clock.frame(target: target)
    }

    /// An opening swipe from closed: the fingers at 0.9, 0.8, 0.7, 0.6 and 0.5, 20ms apart from 10ms in.
    private func swipeOpen(from start: TimeInterval) {
        fingersDown()
        for (index, retraction) in [0.9, 0.8, 0.7, 0.6, 0.5].enumerated() {
            swipe(to: CGFloat(retraction), at: start + 0.010 + 0.020 * Double(index))
        }
    }

    // MARK: The trail

    func testATrailIsOnTheLineBetweenTwoReportsAndWhereTheSwipeStartedBeforeThem() {
        var trail = SwipeTrail()
        trail.note(.swiping(retraction: 0.8), of: 1, startingAt: 1, at: 10)
        trail.note(.swiping(retraction: 0.6), of: 1, startingAt: 1, at: 10.02)
        XCTAssertEqual(trail.retraction(at: 9.99, of: 1), 1)
        XCTAssertEqual(trail.retraction(at: 10, of: 1) ?? .nan, 0.8, accuracy: 1e-9)
        XCTAssertEqual(trail.retraction(at: 10.015, of: 1) ?? .nan, 0.65, accuracy: 1e-9)
    }

    /// From the latest report on, the fingers are where the swipe has them now, which the trail leaves to the swipe;
    /// another gesture's trail tells nothing; nor does a report with the fingers lifted.
    func testATrailAnswersNothingFromItsLatestReportOnOrForAnotherGesture() {
        var trail = SwipeTrail()
        trail.note(.swiping(retraction: 0.8), of: 1, startingAt: 1, at: 10)
        trail.note(.swiping(retraction: 0.6), of: 1, startingAt: 1, at: 10.02)
        trail.note(.released(time: 10.03, retraction: 0.5, direction: -1, velocity: 0), of: 1, startingAt: 1, at: 10.03)
        XCTAssertNil(trail.retraction(at: 10.02, of: 1))
        XCTAssertNil(trail.retraction(at: 10.01, of: 2))
        trail.note(.swiping(retraction: 0.1), of: 2, startingAt: 0, at: 11)
        XCTAssertEqual(trail.retraction(at: 10.5, of: 2), 0)
        XCTAssertNil(trail.retraction(at: 10.01, of: 1))
    }

    /// A trail keeps a quarter of a second: before its first report kept, the fingers were where the last one dropped
    /// had them.
    func testATrailKeepsAQuarterSecond() {
        var trail = SwipeTrail()
        for step in 0...40 {
            trail.note(.swiping(retraction: 1 - CGFloat(step) / 40), of: 1, startingAt: 1, at: 10 + Double(step) / 100)
        }
        XCTAssertEqual(trail.retraction(at: 10.1, of: 1) ?? .nan, 0.65, accuracy: 1e-9)
        XCTAssertEqual(trail.retraction(at: 10.375, of: 1) ?? .nan, 0.0625, accuracy: 1e-9)
    }

    // MARK: Fingers down

    /// Once the host has the bar, the labels draw the swipe where the fingers had it the host's lag before their
    /// frame reaches the screen, between the trackpad's reports.
    func testFingersDownTheLabelsDrawTheSwipeTheHostsLagBeforeTheirFrameReachesTheScreen() throws {
        let labels = makeLabels(lag: 0.05)
        let names = try layout(.names(3))
        let start = system.now
        swipeOpen(from: start)

        frame(reaching: start + 0.09, showing: [names])
        XCTAssertEqual(labels.confirmedGesture, swipe.gesture)
        XCTAssertEqual(overlay.renders.last?.retraction ?? .nan, 0.75, accuracy: 1e-9)
        frame(reaching: start + 0.105, showing: [names])
        XCTAssertEqual(overlay.renders.last?.retraction ?? .nan, 0.675, accuracy: 1e-9)
    }

    /// The fingers' place is timed by the trackpad's event, as it was sent, not by when the main thread handed it on.
    func testTheFingersPlaceIsTimedByItsEventNotItsHandling() throws {
        let labels = makeLabels(lag: 0.05)
        let names = try layout(.names(3))
        let start = system.now
        fingersDown()
        for (index, retraction) in [0.9, 0.8, 0.7, 0.6, 0.5].enumerated() {
            let sent = start + 0.010 + 0.020 * Double(index)
            swipe.reportedAt = sent
            swipe(to: CGFloat(retraction), at: sent + 0.008)
        }

        frame(reaching: start + 0.09, showing: [names])
        XCTAssertEqual(labels.confirmedGesture, swipe.gesture)
        XCTAssertEqual(overlay.renders.last?.retraction ?? .nan, 0.75, accuracy: 1e-9)
    }

    /// With no lag, as on the Dock, the labels draw the fingers' latest place.
    func testWithNoLagTheLabelsDrawTheFingersLatestPlace() throws {
        let labels = makeLabels(lag: 0)
        let start = system.now
        swipeOpen(from: start)

        frame(reaching: start + 0.105, showing: [try layout(.names(3))])
        XCTAssertEqual(labels.confirmedGesture, swipe.gesture)
        XCTAssertEqual(overlay.renders.last?.retraction, 0.5)
    }

    // MARK: The lift

    /// The fingers lifting, an opening swipe finishes on the host's finish, timed from the lift, from where the
    /// host showed the bar then, its lag behind the fingers, to rest; the swipe is settled.
    func testAnOpeningSwipeFinishesFromWhereTheHostShowedItAtTheLiftToRest() throws {
        let labels = makeLabels(lag: 0.05, finish: finish)
        let names = try layout(.names(3))
        let start = system.now
        swipeOpen(from: start)
        frame(reaching: start + 0.095, showing: [names])

        lift(at: 0.5, at: start + 0.1)
        frame(reaching: start + 0.115, showing: [names])
        let slide = try XCTUnwrap(labels.slide)
        XCTAssertEqual(slide.timing, finish.spring)
        XCTAssertEqual(slide.reference, start + 0.1)
        XCTAssertEqual(slide.from, 0.7, accuracy: 1e-9)
        XCTAssertEqual(slide.to, 0)
        XCTAssertEqual(swipe.state, .idle)
        XCTAssertEqual(overlay.renders.last?.slide, slide.earlier(by: clock.frameDuration / 2))

        frame(reaching: finish.spring.end(from: start + 0.1) + 0.01, showing: [names])
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
    }

    /// A closing swipe is the host's once the reader has the bar gone, as WindowManager's has it as the close begins;
    /// once the fingers lift it finishes off the screen, and Mission Control is gone.
    func testAClosingSwipeTakenAsTheBarGoesFinishesOffTheScreen() throws {
        let labels = makeLabels(lag: 0.05, finish: finish)
        let names = try layout(.names(3))
        open(labels, onto: names)
        let start = system.now
        fingersDown()
        XCTAssertEqual(swipe.gestureStart, 0)
        swipe(to: 0.1, at: start + 0.010)
        frame(reaching: start + 0.03, showing: [names])
        XCTAssertNotEqual(labels.confirmedGesture, swipe.gesture)
        swipe(to: 0.2, at: start + 0.030)
        frame(reaching: start + 0.05, showing: [])
        XCTAssertEqual(labels.confirmedGesture, swipe.gesture)
        swipe(to: 0.3, at: start + 0.050)

        lift(at: 0.3, at: start + 0.08)
        frame(reaching: start + 0.09, showing: [])
        let slide = try XCTUnwrap(labels.slide)
        XCTAssertEqual(slide.from, 0.2, accuracy: 1e-9)
        XCTAssertEqual(slide.to, 1)
        XCTAssertEqual(labels.closeBegan, start + 0.08)

        frame(reaching: finish.spring.end(from: start + 0.08) + 0.01, showing: [])
        XCTAssertFalse(labels.isTracking)
    }

    /// A finish released after the lift starts from where the host shows the bar as it is released, its lag behind
    /// the fingers then, and runs on its spring however fast the fingers lifted.
    func testAFinishStartsWhereTheHostShowsTheBarAsItIsReleasedOnItsSpringAtAnySpeed() throws {
        let finish = SwipeFinish(omega: 24, delay: 0.01)
        let labels = makeLabels(lag: 0.05, finish: finish)
        let names = try layout(.names(3))
        let start = system.now
        swipeOpen(from: start)
        frame(reaching: start + 0.095, showing: [names])

        lift(at: 0.5, at: start + 0.1, velocity: -4.5)
        frame(reaching: start + 0.115, showing: [names])
        let slide = try XCTUnwrap(labels.slide)
        XCTAssertEqual(slide.timing, finish.spring)
        XCTAssertEqual(slide.reference, start + 0.1)
        XCTAssertEqual(slide.from, 0.65, accuracy: 1e-9)
    }
}

extension SwipeMotionTests {

    // MARK: Before the host takes a swipe

    /// Fingers down opening, before the trackpad's first report moves the bar, the labels are hidden: the host may
    /// show the bar anywhere, though the reader has it at rest.
    func testFingersDownOpeningTheLabelsHideBeforeTheFirstReport() throws {
        let labels = makeLabels(lag: 0.044, finish: finish)
        labels.missionControlBegan(at: system.now)
        fingersDown()
        XCTAssertEqual(swipe.gestureStart, 1)
        let hidden = overlay.hides, drawn = overlay.renders.count

        frame(reaching: system.now + 0.02, showing: [try layout(.names(3))])
        XCTAssertTrue(labels.isTracking)
        XCTAssertEqual(overlay.hides, hidden + 1)
        XCTAssertEqual(overlay.renders.count, drawn)
    }

    /// A closing swipe started while an opening finish runs, on a host that finishes swipes itself, keeps the finish
    /// running until the host takes the swipe, and only then draws the fingers.
    func testAClosingSwipeDuringAnOpeningFinishKeepsItUntilTheHostTakesTheSwipe() throws {
        let labels = makeLabels(lag: 0.06, finish: finish)
        let names = try layout(.names(3))
        open(labels, onto: names)
        let running = TimedSlide(timing: finish.spring, reference: system.now, from: 0.6, to: 0)
        labels.slide = running
        frame(reaching: running.reference + 0.04, showing: [names])
        fingersDown()
        XCTAssertLessThan(swipe.gestureStart, 0.5)

        swipe(to: 0.55, at: running.reference + 0.045)
        frame(reaching: running.reference + 0.06, showing: [names])
        XCTAssertNotEqual(labels.confirmedGesture, swipe.gesture)
        XCTAssertEqual(labels.slide, running)
        XCTAssertEqual(overlay.renders.last?.slide, running.earlier(by: clock.frameDuration / 2))

        frame(reaching: running.reference + 0.08, showing: [])
        XCTAssertEqual(labels.confirmedGesture, swipe.gesture)
        XCTAssertNil(labels.slide)
        XCTAssertNil(overlay.renders.last?.slide)
    }

    // MARK: A close let go slowly

    private var springBack: SwipeSpringBack {
        SwipeSpringBack(speed: 0.5, reach: 0.5, timing: .spring(omega: 24.25, delay: 0.007))
    }

    /// A closing swipe the host has taken from `names`, the fingers at `reached` by 50ms in; when it began.
    private func swipeClose(
        _ labels: MissionControlLabels, onto names: BarLayout, to reached: CGFloat
    ) -> TimeInterval {
        open(labels, onto: names)
        let start = system.now
        fingersDown()
        swipe(to: reached / 2, at: start + 0.01)
        frame(reaching: start + 0.03, showing: [])
        XCTAssertEqual(labels.confirmedGesture, swipe.gesture)
        swipe(to: reached, at: start + 0.05)
        frame(reaching: start + 0.07, showing: [])
        return start
    }

    /// Fingers down with Mission Control open, the swipe's way not yet known, the reader's bar going is no close: the
    /// labels stay at rest until the swipe is seen to close, and then follow it.
    func testFingersDownBeforeASwipesWayIsKnownTheReadersBarGoingStartsNoClose() throws {
        let labels = makeLabels(lag: 0.06, finish: finish, springBack: springBack)
        let names = try layout(.names(3))
        open(labels, onto: names)
        let start = system.now
        fingersDown()
        frame(reaching: start + 0.08, showing: [])
        frame(reaching: start + 0.14, showing: [])
        XCTAssertTrue(labels.isTracking)
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
        XCTAssertFalse(noted("close"))

        swipe(to: 0.02, at: start + 0.16)
        swipe(to: 0.1, at: start + 0.2)
        frame(reaching: start + 0.25, showing: [])
        XCTAssertEqual(labels.confirmedGesture, swipe.gesture)
        XCTAssertEqual(overlay.renders.last?.retraction ?? .nan, 0.08, accuracy: 1e-9)
        XCTAssertFalse(noted("close"))
    }

    /// A close let go slower than the spring back's speed, short of its reach, springs back to rest from where the
    /// labels are, on its timing from the lift; the reader's no bar until it has the bar back starts no close.
    func testACloseLetGoSlowlySpringsBackToRestFromWhereTheLabelsAre() throws {
        let labels = makeLabels(lag: 0.06, finish: finish, springBack: springBack)
        let names = try layout(.names(3))
        let start = swipeClose(labels, onto: names, to: 0.107)
        let shown = try XCTUnwrap(overlay.renders.last?.retraction)

        lift(at: 0.107, at: start + 0.1, velocity: 0.35)
        frame(reaching: start + 0.12, showing: [])
        let back = try XCTUnwrap(labels.slide)
        XCTAssertEqual(back, TimedSlide(timing: springBack.timing, reference: start + 0.1, from: shown, to: 0))
        XCTAssertEqual(swipe.state, .idle)
        frame(reaching: start + 0.14, showing: [])
        XCTAssertEqual(labels.slide, back)

        frame(reaching: start + 0.16, showing: [names])
        frame(reaching: back.timing.end(from: back.reference) + 0.01, showing: [names])
        XCTAssertTrue(labels.isTracking)
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
        XCTAssertTrue(noted("swipe springs back"))
        XCTAssertFalse(noted("close"))
        XCTAssertFalse(noted("swipe finishes closing"))
    }

    /// A close let go slowly, taken to spring back, with a reading still without the bar `springBackWait` after the
    /// lift closed after all: the labels close on the swipe's finish timed from the lift, from where they were then.
    func testACloseTakenToSpringBackWithNoBarAfterTheLiftClosesAfterAll() throws {
        let labels = makeLabels(lag: 0.06, finish: finish, springBack: springBack)
        let names = try layout(.names(3))
        let start = swipeClose(labels, onto: names, to: 0.107)
        lift(at: 0.107, at: start + 0.1, velocity: 0.35)

        frame(reaching: start + 0.099 + MissionControlLabels.springBackWait + clock.frameDuration, showing: [])
        let back = try XCTUnwrap(labels.slide)
        XCTAssertEqual(back.to, 0)
        frame(reaching: start + 0.101 + MissionControlLabels.springBackWait + clock.frameDuration, showing: [])
        XCTAssertEqual(labels.slide, TimedSlide(timing: finish.spring, reference: start + 0.1, from: back.from, to: 1))
        XCTAssertTrue(noted("swipe closes after all"))
    }

    /// A close let go fast enough to close, the reader having the bar back after the lift, as WindowManager's has a
    /// spring back 35-41ms on, turns back as any close the reader has coming back does.
    func testACloseTakenToCloseWithTheBarBackAfterTheLiftTurnsBack() throws {
        let labels = makeLabels(lag: 0.06, finish: finish, springBack: springBack)
        let names = try layout(.names(3))
        let start = swipeClose(labels, onto: names, to: 0.21)
        lift(at: 0.21, at: start + 0.1, velocity: 0.6)
        frame(reaching: start + 0.12, showing: [])
        XCTAssertEqual(labels.slide?.to, 1)

        frame(reaching: start + 0.16, showing: [names])
        XCTAssertTrue(labels.isTracking)
        XCTAssertEqual(labels.slide?.to, 0)
        XCTAssertTrue(noted("reverse"))
    }

    /// A close let go slowly past the spring back's reach closes.
    func testACloseLetGoSlowlyPastItsReachCloses() throws {
        let labels = makeLabels(lag: 0.06, finish: finish, springBack: springBack)
        let names = try layout(.names(3))
        let start = swipeClose(labels, onto: names, to: 0.6)
        lift(at: 0.6, at: start + 0.1, velocity: 0.2)
        frame(reaching: start + 0.12, showing: [])
        XCTAssertEqual(labels.slide?.to, 1)
        XCTAssertTrue(noted("swipe finishes closing"))
    }

    // MARK: A swipe that leaves the bar

    /// The fingers' first move up with Mission Control open, at `time`.
    private func leaveBar(at time: TimeInterval) {
        system.now = time
        swipe.state = .leavingBar(liftedAt: nil)
        swipe.onSwipe?()
    }

    /// The fingers lifting at `time` from a swipe that left the bar.
    private func liftLeavingBar(at time: TimeInterval) {
        system.now = time
        swipe.isGestureActive = false
        swipe.state = .leavingBar(liftedAt: time)
        swipe.onSwipe?()
    }

    /// A swipe up with Mission Control open moves no bar, though WindowManager's reader has none from 59-66ms in to
    /// just after the lift: the labels stay at rest, closing nothing and taking no swipe, until a reading after the
    /// lift has the bar back, which settles the swipe.
    func testASwipeUpWithMissionControlOpenLeavesTheLabelsAtRestUntilTheBarIsBack() throws {
        let labels = makeLabels(lag: 0.044, finish: finish)
        let names = try layout(.names(3))
        open(labels, onto: names)
        let start = system.now
        fingersDown()
        XCTAssertEqual(swipe.gestureStart, 0)
        leaveBar(at: start + 0.02)

        frame(reaching: start + 0.08, showing: [])
        liftLeavingBar(at: start + 0.2)
        frame(reaching: start + 0.22, showing: [])
        XCTAssertTrue(labels.isTracking)
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
        XCTAssertNotEqual(labels.confirmedGesture, swipe.gesture)
        XCTAssertEqual(swipe.state, .leavingBar(liftedAt: start + 0.2))

        frame(reaching: start + 0.24, showing: [names])
        XCTAssertEqual(swipe.state, .idle)
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
        XCTAssertFalse(noted("close"))
    }

    /// The reader still has no bar `releaseGrace` after the lift of a swipe that left it: Mission Control is taken to
    /// be closing, as with no swipe.
    func testNoBarWellAfterASwipeThatLeftItIsAClose() throws {
        let labels = makeLabels(lag: 0.044, finish: finish)
        let names = try layout(.names(3))
        open(labels, onto: names)
        let start = system.now
        fingersDown()
        leaveBar(at: start + 0.02)
        liftLeavingBar(at: start + 0.2)

        frame(reaching: start + 0.59, showing: [])
        XCTAssertNil(labels.slide)
        frame(reaching: start + 0.62, showing: [])
        XCTAssertEqual(swipe.state, .idle)
        XCTAssertEqual(labels.slide?.to, 1)
        XCTAssertTrue(noted("close"))
    }

    /// A swipe up begun while an open's finish runs, not yet at rest, leaves that finish running, though the reader
    /// has no bar from about 60ms in until after the lift, and starts no close.
    func testASwipeThatLeavesABarNotYetAtRestLeavesItsSlideRunning() throws {
        let labels = makeLabels(lag: 0.06, finish: finish)
        let names = try layout(.names(3))
        open(labels, onto: names)
        let running = TimedSlide(timing: finish.spring, reference: system.now, from: 0.6, to: 0)
        labels.slide = running
        frame(reaching: running.reference + 0.04, showing: [names])
        fingersDown()
        XCTAssertGreaterThan(swipe.gestureStart, MissionControlLabels.restSlack)

        leaveBar(at: running.reference + 0.045)
        frame(reaching: running.reference + 0.08, showing: [])
        frame(reaching: running.reference + 0.1, showing: [])
        XCTAssertEqual(labels.slide, running)
        liftLeavingBar(at: running.reference + 0.13)
        frame(reaching: running.reference + 0.15, showing: [])
        XCTAssertEqual(labels.slide, running)
        XCTAssertEqual(overlay.renders.last?.slide, running.earlier(by: clock.frameDuration / 2))

        frame(reaching: running.reference + 0.19, showing: [names])
        XCTAssertEqual(swipe.state, .idle)
        XCTAssertEqual(labels.slide, running)
        XCTAssertEqual(overlay.renders.last?.slide, running.earlier(by: clock.frameDuration / 2))
        XCTAssertFalse(noted("close"))
    }

    /// A swipe up let go before WindowManager reports the bar gone, at 45ms: the readings after the lift that still
    /// have the bar don't end it, so the reader's no bar at 60ms starts no close, and the bar back at 80ms does.
    func testASwipeThatLeavesTheBarLetGoBeforeTheReaderLosesItWaitsForTheBarBack() throws {
        let labels = makeLabels(lag: 0.044, finish: finish)
        let names = try layout(.names(3))
        open(labels, onto: names)
        let start = system.now
        fingersDown()
        leaveBar(at: start + 0.02)
        liftLeavingBar(at: start + 0.045)

        frame(reaching: start + 0.052 + clock.frameDuration, showing: [names])
        XCTAssertEqual(swipe.state, .leavingBar(liftedAt: start + 0.045))
        frame(reaching: start + 0.06 + clock.frameDuration, showing: [])
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 0)

        frame(reaching: start + 0.08 + clock.frameDuration, showing: [names])
        XCTAssertEqual(swipe.state, .idle)
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
        XCTAssertTrue(labels.isTracking)
        XCTAssertFalse(noted("close"))
    }

    /// A swipe that left the bar whose lift never came, its last event lost, holds the labels only `leavingBarLimit`
    /// from its start; then the reader's no bar is a close.
    func testASwipeThatLeftTheBarWithNoLiftHoldsTheLabelsForAtMostItsLimit() throws {
        let labels = makeLabels(lag: 0.044, finish: finish)
        let names = try layout(.names(3))
        open(labels, onto: names)
        let start = system.now
        fingersDown()
        leaveBar(at: start + 0.02)

        frame(reaching: start + MissionControlLabels.leavingBarLimit, showing: [])
        XCTAssertNil(labels.slide)
        XCTAssertFalse(noted("close"))
        frame(reaching: start + MissionControlLabels.leavingBarLimit + 0.02, showing: [])
        XCTAssertEqual(swipe.state, .idle)
        XCTAssertEqual(labels.slide?.to, 1)
    }

    /// Fingers up on a swipe that left the bar with no lift reported: it is taken to have lifted at the trackpad's
    /// latest report, and no bar `releaseGrace` after that is a close.
    func testASwipeThatLeftTheBarWithTheFingersUpButNoLiftEndsFromItsLatestReport() throws {
        let labels = makeLabels(lag: 0.044, finish: finish)
        let names = try layout(.names(3))
        open(labels, onto: names)
        let start = system.now
        fingersDown()
        leaveBar(at: start + 0.02)
        swipe.reportedAt = start + 0.1
        swipe.isGestureActive = false

        frame(reaching: start + 0.49, showing: [])
        XCTAssertNil(labels.slide)
        frame(reaching: start + 0.53, showing: [])
        XCTAssertEqual(swipe.state, .idle)
        XCTAssertEqual(labels.slide?.to, 1)
    }

    /// A swipe let go about where it started, turned back before the lift, isn't finished: the labels are hidden
    /// until the host answers after the lift, then drawn where it has the bar.
    func testASwipeLetGoWhereItStartedIsFollowedNotFinished() throws {
        let labels = makeLabels(lag: 0.06, finish: finish)
        let names = try layout(.names(3))
        open(labels, onto: names)
        let start = system.now
        fingersDown()
        swipe(to: 0.2, at: start + 0.01)
        frame(reaching: start + 0.03, showing: [])
        XCTAssertEqual(labels.confirmedGesture, swipe.gesture)
        swipe(to: 0.02, at: start + 0.04)

        reader.answer(layouts: [], barFrame: nil, selected: [], at: start + 0.045, measured: false)
        lift(at: 0.02, at: start + 0.05)
        let hidden = overlay.hides
        clock.frame(target: start + 0.06)
        XCTAssertEqual(overlay.hides, hidden + 1)
        XCTAssertNil(labels.slide)

        frame(reaching: start + 0.08, showing: [names])
        XCTAssertNil(labels.slide)
        XCTAssertEqual(swipe.state, .idle)
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
        XCTAssertFalse(noted("swipe finishes closing"))
    }
}

extension SwipeMotionTests {

    // MARK: A close the host holds

    /// A closing swipe the host never takes, the reader keeping the bar at rest, let go onto `names`, the reader then
    /// having no bar: the close held. The lift's time.
    private func holdUntakenClose(
        _ labels: MissionControlLabels, onto names: BarLayout, file: StaticString = #filePath, line: UInt = #line
    ) -> TimeInterval {
        open(labels, onto: names, file: file, line: line)
        let start = system.now
        fingersDown()
        swipe(to: 0.1, at: start + 0.01)
        frame(reaching: start + 0.03, showing: [names])
        XCTAssertNotEqual(labels.confirmedGesture, swipe.gesture, file: file, line: line)
        lift(at: 0.1, at: start + 0.05, velocity: 2)
        frame(reaching: start + 0.075, showing: [names])
        frame(reaching: start + 0.09, showing: [])
        XCTAssertNotNil(labels.heldClose, file: file, line: line)
        return start + 0.05
    }

    /// A held close turns back only once the reader has the bar back at rest: a reading of it part way off is no
    /// reopen.
    func testAHeldCloseTurnsBackOnlyOnceTheReaderHasTheBarBackAtRest() throws {
        let labels = makeLabels(lag: 0.06, finish: finish, hold: WindowManagerMotion.closeHold)
        let names = try layout(.names(3))
        let lift = holdUntakenClose(labels, onto: names)

        frame(reaching: lift + 0.07, showing: [try layout(.names(3), retraction: 0.3)])
        XCTAssertNotNil(labels.heldClose)
        XCTAssertFalse(noted("reverse"))

        frame(reaching: lift + 0.09, showing: [names])
        XCTAssertNil(labels.heldClose)
        XCTAssertTrue(noted("reverse"))
    }

    /// A closing swipe the host took, let go about where it started, that then closes is replayed on the host's close
    /// at once, as one never held: only a swipe the host never took holds its close.
    func testATakenSwipeLetGoAtRestThatClosesReplaysItsCloseAtOnce() throws {
        let labels = makeLabels(lag: 0.06, finish: finish, hold: WindowManagerMotion.closeHold)
        let names = try layout(.names(3))
        open(labels, onto: names)
        let start = system.now
        fingersDown()
        swipe(to: 0.1, at: start + 0.01)
        frame(reaching: start + 0.03, showing: [try layout(.names(3), retraction: 0.05)])
        XCTAssertEqual(labels.confirmedGesture, swipe.gesture)
        swipe(to: 0.02, at: start + 0.04)
        lift(at: 0.02, at: start + 0.05)
        frame(reaching: start + 0.075, showing: [names])
        XCTAssertEqual(swipe.state, .idle)

        frame(reaching: start + 0.09, showing: [])
        XCTAssertNil(labels.heldClose)
        XCTAssertEqual(labels.slide?.to, 1)
        XCTAssertTrue(noted("close"))
        XCTAssertFalse(noted("close held, the swipe untaken"))
    }

    /// A swipe the host takes during a held close moves the labels itself: the hold is dropped, as a running close
    /// would be.
    func testASwipeTheHostTakesDuringAHeldCloseDropsTheHold() throws {
        let labels = makeLabels(lag: 0.06, finish: finish, hold: WindowManagerMotion.closeHold)
        let names = try layout(.names(3))
        let lift = holdUntakenClose(labels, onto: names)

        fingersDown()
        swipe(to: 0.1, at: lift + 0.06)
        frame(reaching: lift + 0.08, showing: [])
        XCTAssertEqual(labels.confirmedGesture, swipe.gesture)
        XCTAssertNil(labels.heldClose)
        XCTAssertNil(labels.slide)
    }

    /// The host's event during a later swipe may be that swipe's own: it replays no held close, which goes on to the
    /// hold's latest.
    func testAnEventDuringALaterSwipeIsNoHeldClosesSecond() throws {
        let labels = makeLabels(lag: 0.06, finish: finish, hold: WindowManagerMotion.closeHold)
        let names = try layout(.names(3))
        let lift = holdUntakenClose(labels, onto: names)

        fingersDown()
        labels.noteHeldCloseEvent(at: lift + 0.12)
        XCTAssertNil(labels.heldClose?.close)
        XCTAssertFalse(noted("held close's second event"))
    }
}

/// The tracker on fakes with WindowManager's events, which announce an open and a close alike and come as its
/// Accessibility reports the bar: an open drawn once the bar is seen, a close during an open, and a close turned back.
final class WindowManagerEventMotionTests: MotionOnFakesTestCase {

    private let openedOrClosed = WindowServerEvents.missionControlOpenedOrClosed

    /// A tracker with WindowManager's events, its open and its reverse on WindowManager's spring.
    private func makeLabels() -> MissionControlLabels {
        var environment = system.environment()
        environment.source.events = .windowManager
        environment.source.motion.open = .replay(WindowManagerMotion.open)
        environment.source.motion.reverse = .replay(WindowManagerMotion.open)
        return MissionControlLabels(
            environment: environment, overlay: overlay, swipe: swipe, reader: reader, clock: clock)
    }

    /// Opened by its event and settled at rest on `bar`.
    private func open(_ labels: MissionControlLabels, onto bar: BarLayout) {
        labels.missionControlBegan(at: system.now)
        frame(showing: [bar], measured: true)
        for _ in 0..<30 { frame(showing: [bar]) }
        XCTAssertNil(labels.slide)
        XCTAssertEqual(overlay.renders.last?.retraction, 0)
    }

    /// An open replayed from the event is drawn only once the reader has seen the bar: until then the event may not
    /// have been Mission Control's.
    func testAnOpenFromItsEventIsDrawnOnlyOnceTheBarIsSeen() throws {
        let labels = makeLabels()
        labels.missionControlBegan(at: system.now)
        let open = try XCTUnwrap(labels.slide)
        let hidden = overlay.hides, drawn = overlay.renders.count

        frame(showing: [])
        XCTAssertEqual(overlay.hides, hidden + 1)
        XCTAssertEqual(overlay.renders.count, drawn)

        frame(showing: [try layout(.names(3))])
        XCTAssertEqual(overlay.renders.count, drawn + 1)
        XCTAssertEqual(overlay.renders.last?.slide, open.earlier(by: clock.frameDuration / 2))
    }

    /// The bar seen, its going during the open's replay is a close, started from where the labels are, not the end of
    /// something that wasn't Mission Control.
    func testTheBarGoingDuringTheOpenSlideClosesFromWhereTheLabelsAre() throws {
        let labels = makeLabels()
        let names = try layout(.names(3))
        labels.missionControlBegan(at: system.now)
        frame(showing: [names])
        frame(showing: [names])
        let shown = labels.retraction
        XCTAssertGreaterThan(shown, 0)

        frame(showing: [])
        let close = try XCTUnwrap(labels.slide)
        XCTAssertEqual(close.from, shown)
        XCTAssertEqual(close.to, 1)
        XCTAssertTrue(labels.isTracking)
        XCTAssertFalse(noted("not Mission Control"))
    }

    /// Mission Control asked back during a replayed close, its event later than the close's own: the event alone turns
    /// nothing back; once the reader has the bar back in, the close turns back on the open's spring from that event,
    /// from where the close had the labels then.
    func testACloseAskedBackTurnsBackOnTheOpensSpringFromItsEventOnceTheBarIsBack() throws {
        let labels = makeLabels()
        let names = try layout(.names(3))
        open(labels, onto: names)
        frame(showing: [])
        let close = try XCTUnwrap(labels.slide)
        labels.windowServerEvent(openedOrClosed, at: close.reference + 0.002, payload: [])
        for _ in 0..<3 { frame(showing: []) }

        let asked = system.now
        labels.windowServerEvent(openedOrClosed, at: asked, payload: [])
        XCTAssertEqual(labels.slide, close)
        frame(showing: [names])
        let back = try XCTUnwrap(labels.slide)
        XCTAssertEqual(back.timing, WindowManagerMotion.open)
        XCTAssertEqual(back.reference, asked)
        XCTAssertEqual(back.from, close.retraction(at: asked), accuracy: 1e-9)
        XCTAssertEqual(back.to, 0)
    }

    /// A keyboard close's second event, 85ms in as Spaceman's recording on 27 has one, turns nothing back: the close
    /// runs on to its end, and tracking ends.
    func testAClosesSecondEventLeavesItRunning() throws {
        let labels = makeLabels()
        let names = try layout(.names(3))
        open(labels, onto: names)
        frame(showing: [])
        let close = try XCTUnwrap(labels.slide)
        labels.windowServerEvent(openedOrClosed, at: close.reference + 0.002, payload: [])
        for _ in 0..<5 { frame(showing: []) }

        labels.windowServerEvent(openedOrClosed, at: close.reference + 0.085, payload: [])
        while labels.isTracking {
            XCTAssertEqual(labels.slide, close)
            XCTAssertEqual(overlay.renders.last?.slide, close.earlier(by: clock.frameDuration / 2))
            frame(showing: [])
        }
        XCTAssertNil(labels.closeTurnedBackAt)
    }

    /// The close's own event, as a swipe close's comes 13ms after its lift, times no turn back: the bar back in turns
    /// the close back from about when the reader saw it.
    func testACloseTurnedBackWithOnlyItsOwnEventTurnsBackAsTheReaderSawIt() throws {
        let labels = makeLabels()
        let names = try layout(.names(3))
        open(labels, onto: names)
        frame(showing: [])
        let close = try XCTUnwrap(labels.slide)
        labels.windowServerEvent(openedOrClosed, at: close.reference + 0.013, payload: [])
        for _ in 0..<3 { frame(showing: []) }

        frame(showing: [names])
        let back = try XCTUnwrap(labels.slide)
        XCTAssertEqual(back.reference, labels.readingChangedAt)
        XCTAssertEqual(back.to, 0)
    }
}
