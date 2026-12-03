//
//  SwipeFinishTests.swift
//  SpacemanTests
//
//  A swipe's finish once the fingers lift, and the motion model replayed against macOS 27's names row: as the owner's
//  screen watch sighted it in the swipe closes logged on 2026-12-03, and as the watch films caught it.
//

import XCTest
@testable import Spaceman

final class SwipeFinishTests: XCTestCase {

    private let finish = SwipeFinish(
        omega: 26, delay: 0.015, stiffening: 3, stiffensPast: 3, stiffest: 40, leastStart: 0.4)

    /// Let go no faster than its knee, a finish runs on its own spring; faster, 3/s stiffer for each bar height a
    /// second more, up to its stiffest. One that never stiffens runs on its spring however fast.
    func testAFinishStiffensPastItsKneeUpToItsStiffest() {
        XCTAssertEqual(finish.spring, .spring(omega: 26, delay: 0.015))
        XCTAssertEqual(finish.timing(liftedAt: 0.6), finish.spring)
        XCTAssertEqual(finish.timing(liftedAt: 3), finish.spring)
        XCTAssertEqual(finish.timing(liftedAt: 5), .spring(omega: 32, delay: 0.015))
        XCTAssertEqual(finish.timing(liftedAt: 20), .spring(omega: 40, delay: 0.015))
        let open = SwipeFinish(omega: 24.25, delay: 0.007)
        XCTAssertEqual(open.timing(liftedAt: 9), open.spring)
    }

    /// A close let go runs from where its bar shows as the spring is released, `lag` behind the fingers, off the
    /// screen on the spring stiffened for the lift's speed, timed from the lift.
    func testACloseFinishesFromWhereItsBarShowsAsTheSpringIsReleased() {
        let release = SwipeRelease(time: 10, began: 0, retraction: 0.4, direction: 1, velocity: 4)
        var asked: TimeInterval?
        let slide = finish.slide(after: release, lag: 0.067) { time in
            asked = time
            return 0.3
        }
        XCTAssertEqual(asked ?? 0, 10 + 0.015 - 0.067, accuracy: 1e-12)
        XCTAssertEqual(slide, TimedSlide(timing: .spring(omega: 29, delay: 0.015), reference: 10, from: 0.3, to: 1))
    }

    /// A flick's trail, its lag behind, is short of where WindowManager shows the bar at the lift: the finish starts
    /// no nearer rest than 0.4 of the fingers' way. Where the fingers have no place for the release, it starts where
    /// they lifted.
    func testAFlicksFinishStartsNoNearerRestThanItsLeastStart() {
        let release = SwipeRelease(time: 10, began: 0, retraction: 0.3, direction: 1, velocity: 7)
        XCTAssertEqual(finish.slide(after: release, lag: 0.067) { _ in 0.01 }.from, 0.12, accuracy: 1e-9)
        XCTAssertEqual(finish.slide(after: release, lag: 0.067) { _ in nil }.from, 0.3)
    }

    /// A close begun mid-slide, 0.3 off its screen, that dips to 0.05 and is flicked up, let go at 0.1: the fingers
    /// took the bar no way its own way, so it starts where the bar shows, not back past where they began.
    func testACloseLetGoShortOfWhereItBeganStartsWhereTheBarShows() {
        let release = SwipeRelease(time: 10, began: 0.3, retraction: 0.1, direction: 1, velocity: 6)
        XCTAssertEqual(finish.slide(after: release, lag: 0.067) { _ in 0.08 }.from, 0.08)
    }

    /// An open begun mid-slide, 0.6 off its screen, that dips to 0.55 and is let go at 0.7, past where it began: with
    /// no least start, as WindowManager's open has none, it starts where the bar shows, held to no point of the way.
    func testAnOpenLetGoPastWhereItBeganStartsWhereTheBarShows() {
        let release = SwipeRelease(time: 10, began: 0.6, retraction: 0.7, direction: 1, velocity: 1)
        XCTAssertEqual(WindowManagerMotion.openFinish.slide(after: release, lag: 0.051) { _ in 0.68 }.from, 0.68)
        let floored = SwipeFinish(omega: 24.25, delay: 0.007, leastStart: 0.5)
        XCTAssertEqual(floored.slide(after: release, lag: 0.051) { _ in 0.68 }.from, 0.68)
    }

    /// An open let go runs to rest, at the lift's speed the way it goes, its least start measured from closed.
    func testAnOpensFinishRunsToRestFromNoFurtherThanItsLeastStart() {
        let opening = SwipeFinish(omega: 24.25, delay: 0.007, stiffening: 2, stiffensPast: 1, leastStart: 0.5)
        let release = SwipeRelease(time: 10, began: 1, retraction: 0.6, direction: -1, velocity: -2)
        let slide = opening.slide(after: release, lag: 0.051) { _ in 0.95 }
        XCTAssertEqual(slide.from, 0.8, accuracy: 1e-9)
        XCTAssertEqual(slide.to, 0)
        XCTAssertEqual(slide.timing, .spring(omega: 26.25, delay: 0.007))
        XCTAssertEqual(opening.slide(after: release, lag: 0.051) { _ in 0.7 }.from, 0.7, accuracy: 1e-9)
    }

    /// A swipe let go closes begun on its screen, reaches as far as it took the bar, and goes at its velocity the way
    /// it goes.
    func testAReleaseKnowsItsWayReachAndSpeed() {
        let close = SwipeRelease(time: 0, began: 0, retraction: 0.3, direction: 1, velocity: 2)
        XCTAssertTrue(close.closing)
        XCTAssertEqual(close.reached, 0.3)
        XCTAssertEqual(close.speed, 2)
        let open = SwipeRelease(time: 0, began: 1, retraction: 0.6, direction: -1, velocity: -2)
        XCTAssertFalse(open.closing)
        XCTAssertEqual(open.reached, 0.4, accuracy: 1e-9)
        XCTAssertEqual(open.speed, 2)
    }
}

/// The swipes' model replayed against WindowManager's names row (`PlateReplay`).
final class SwipeReplayTests: XCTestCase {

    private typealias Frame = PlateReplay.Frame
    private typealias Report = PlateReplay.Report

    // MARK: Finishes, as the owner's screen watch sighted them

    /// Where the closing swipe's finish has the labels at `rows`' times, from the lift: the fingers' trail as the
    /// labels drew it before the lift, at each frame's time less the lag, ending where they lifted, `fingers` (points);
    /// let go at `speed` bar heights a second.
    private func finished(fingers: [Report], speed: Double, at rows: [Frame]) throws -> [CGFloat] {
        let slide = try PlateReplay.finish(
            of: WindowManagerMotion.swipe.closing, startingAt: 0,
            trail: fingers.map { ($0.ms / 1000, $0.at / PlateReplay.travel) }, velocity: speed)
        return rows.map { slide.retraction(at: $0.ms / 1000) * PlateReplay.travel }
    }

    /// A slow close, let go at 0.62 bar heights a second 11.4pt up (439351.50): WindowManager catches up 9pt in a
    /// refresh 43ms on, and the labels stay over the row throughout.
    func testASlowSwipeClosesFinishKeepsThePlatesOverTheRow() throws {
        let fingers: [Report] = [(-124.0, 0.0), (-107.3, 0.0), (-104.0, 0.0), (-90.6, 3.7), (-57.3, 7.8), (0, 11.44)]
        let rows: [Frame] = [(26.4, 8.24), (43.0, 17.41), (59.7, 22.17), (93.0, 31.95), (109.7, 35.12)]
        XCTAssertEqual(PlateReplay.uncovered(rows, model: try finished(fingers: fingers, speed: 0.62, at: rows)), [])
    }

    /// A typical close, let go at 1.37 bar heights a second 14.9pt up (439248.57): WindowManager holds the row a
    /// refresh, then jumps 8pt, and the labels stay over it throughout.
    func testATypicalSwipeClosesFinishKeepsThePlatesOverTheRow() throws {
        let fingers: [Report] = [
            (-124.5, 7.63), (-107.8, 7.96), (-91.1, 8.44), (-74.5, 10.12), (-57.8, 11.46), (0, 14.87),
        ]
        let rows: [Frame] = [(25.9, 11.76), (42.5, 19.86), (75.9, 29.54), (92.5, 32.99), (109.2, 35.97)]
        XCTAssertEqual(PlateReplay.uncovered(rows, model: try finished(fingers: fingers, speed: 1.37, at: rows)), [])
    }

    /// A quick close, let go at 2.53 bar heights a second 15.1pt up (439341.78): WindowManager shows it 18.4pt up 45ms
    /// on, and the labels stay over it throughout.
    func testAQuickSwipeClosesFinishKeepsThePlatesOverTheRow() throws {
        let fingers: [Report] = [
            (-122.2, 4.66), (-105.6, 4.99), (-88.9, 5.75), (-72.2, 7.05), (-55.6, 8.86), (0, 15.09),
        ]
        let rows: [Frame] = [(44.8, 18.41), (61.4, 24.53), (78.1, 29.0), (94.8, 32.99), (111.4, 35.97)]
        XCTAssertEqual(PlateReplay.uncovered(rows, model: try finished(fingers: fingers, speed: 2.53, at: rows)), [])
    }

    /// A flick, let go at 7.43 bar heights a second 13.9pt up, 50ms after the fingers went down (439343.15).
    /// WindowManager shows the row 5.8pt up at the lift, holds it a refresh, then jumps 23pt in one. The finish starts
    /// at 0.4 of the fingers' way, where the trail had it at rest, on a spring stiffened to ω 39/s; still, it trails
    /// the jump by under 12pt in the two frames after, where ω 24/s from the trail trailed it by 19. No spring that
    /// fits the other closes catches that jump.
    func testAFlicksFinishTrailsWindowManagersCatchUpByUnder12Points() throws {
        let fingers: [Report] = [(-57.6, 0.31), (-18.2, 0.31), (0, 13.86)]
        let rows: [Frame] = [(26.1, 5.79), (42.7, 28.61), (59.4, 34.9)]
        let model = try finished(fingers: fingers, speed: 7.43, at: rows)
        XCTAssertEqual(PlateReplay.uncovered(rows, model: model), [42.7, 59.4])
        for (frame, labels) in zip(rows, model) {
            XCTAssertLessThan(frame.row - labels, 12, "at +\(frame.ms)ms")
        }
    }

    // MARK: Starts, as the films caught them

    /// Where the fingers have the labels at `rows`' times, as the app follows a close from rest.
    private func followed(fingers: [Report], at rows: [Frame]) -> [CGFloat] {
        PlateReplay.followed(fingers: fingers, on: WindowManagerMotion.swipe.closing, startingAt: 0, at: rows)
    }

    /// swipe1's swipe 4, a slow close from rest, its fingers down 600ms: the labels stay over the row in all 32
    /// frames, within 1pt of it.
    func testASlowSwipeClosesStartKeepsThePlatesOverTheRow() {
        let fingers: [Report] = [
            (0.1, 0.0084), (16.5, 0.0192), (33.4, 0.0298), (54.8, 0.0429), (66.4, 0.0563), (84.7, 0.0691),
            (100.0, 0.0817), (117.6, 0.0931), (134.8, 0.1021), (151.2, 0.109), (166.8, 0.1157), (185.0, 0.1213),
            (201.0, 0.1268), (217.3, 0.1327), (234.2, 0.1384), (251.3, 0.1448), (268.1, 0.1507), (283.6, 0.1566),
            (301.0, 0.1609), (317.5, 0.1644), (334.1, 0.1671), (350.8, 0.1696), (368.4, 0.1724), (385.0, 0.1753),
            (400.4, 0.1792), (418.2, 0.183), (434.6, 0.187), (449.9, 0.1921), (468.2, 0.1979), (484.0, 0.2086),
            (499.9, 0.2267), (517.7, 0.2516), (533.6, 0.2849), (551.1, 0.3231), (567.8, 0.3632), (584.0, 0.4042),
            (600.2, 0.4317),
        ]
        let rows: [Frame] = [
            (12.4, 0.02), (62.4, 0.48), (79.1, 0.48), (95.8, 0.47), (112.4, 2.0), (129.1, 2.0), (145.8, 2.53),
            (179.1, 3.51), (195.8, 4.0), (212.4, 4.47), (229.1, 4.88), (245.8, 5.04), (262.4, 5.44), (279.1, 5.57),
            (295.8, 5.96), (312.4, 6.09), (329.1, 6.47), (345.8, 6.6), (362.4, 6.96), (379.1, 7.04), (395.8, 7.57),
            (412.4, 7.75), (429.1, 7.98), (445.7, 8.05), (462.4, 8.35), (479.1, 8.51), (495.8, 8.7), (512.4, 9.16),
            (529.1, 9.16), (545.7, 9.44), (562.4, 9.87), (579.1, 10.5),
        ]
        let model = followed(fingers: fingers, at: rows)
        XCTAssertEqual(PlateReplay.uncovered(rows, model: model), [])
        for (frame, labels) in zip(rows, model) {
            XCTAssertEqual(labels, frame.row, accuracy: 1, "at +\(frame.ms)ms")
        }
    }

    /// b2-watch2's swipe 13, a fast close from rest let go 85ms in at 4.27 bar heights a second: WindowManager jumps
    /// 4pt in the refresh before the lift, and the labels trail it past the plate's slack in that one frame alone.
    func testAFastSwipeClosesStartTrailsTheRowInOneFrameAlone() {
        let fingers: [Report] = [(17.6, 0.0874), (36.9, 0.1453), (50.8, 0.2184), (69.4, 0.2993), (84.8, 0.3497)]
        let rows: [Frame] = [(27.5, 0.02), (44.1, 1.46), (60.8, 1.46), (77.5, 5.53)]
        XCTAssertEqual(PlateReplay.uncovered(rows, model: followed(fingers: fingers, at: rows)), [77.5])
    }

    // MARK: Closes WindowManager holds, as the owner's screen watch sighted them

    private let hold = WindowManagerMotion.closeHold

    /// The host's keyboard close of the names row, from rest, replayed from `seconds`.
    private func hostClose(from seconds: TimeInterval) -> TimedSlide {
        TimedSlide(timing: WindowManagerMotion.close, reference: seconds, from: 0, to: 1)
    }

    /// The close at 439218.905, a swipe WindowManager never took, its rows from the fingers' lift: it reports the bar
    /// gone 35.7ms after the lift and announces the close 49.3 and 172.1ms after, the row moving 71ms after the second.
    /// Held at rest from the bar gone and replayed from the second event, the labels stay over the row throughout,
    /// where the keyboard close from the bar gone led it past the plate in 12 frames, by as much as 36.8pt.
    func testAnUntakenSwipeCloseHeldForItsSecondEventKeepsThePlatesOverTheRow() {
        let rows: [Frame] = [
            (42.6, -0.15), (59.2, -0.15), (75.9, -0.17), (92.6, -0.17), (109.2, -0.17), (125.9, -0.17),
            (142.6, -0.17), (159.2, -0.17), (192.6, -0.17), (209.2, -0.17), (225.9, -0.17), (242.6, 5.19),
            (259.2, 18.24), (275.9, 18.24), (292.6, 25.05), (309.2, 33.54),
        ]
        let start = 0.0357, events = [0.0493, 0.1721]
        XCTAssertTrue(hold.holds(closeStartingAt: start, liftedAt: 0))
        XCTAssertLessThan(events[0] - start, hold.eventGap)
        XCTAssertGreaterThanOrEqual(events[1] - start, hold.eventGap)
        let held = HeldClose(at: 0, lift: 0, since: start, close: hostClose(from: events[1]))
        let model = rows.map { held.retraction(at: $0.ms / 1000) * PlateReplay.travel }
        XCTAssertEqual(PlateReplay.uncovered(rows, model: model), [])
        let unheld = rows.map { hostClose(from: start).retraction(at: $0.ms / 1000) * PlateReplay.travel }
        XCTAssertEqual(PlateReplay.uncovered(rows, model: unheld),
                       [109.2, 125.9, 142.6, 159.2, 192.6, 209.2, 225.9, 242.6, 259.2, 275.9, 292.6, 309.2])
    }

    /// The close at 439348.467, a swipe the labels took that WindowManager held at rest, its rows from the lift: it
    /// announces the close 0.1 and 107.6ms after the lift, and the finish has the labels 30.69pt up at the frame
    /// before the second. From it they hold there, never moving back, where the finish ran on to 37.27pt over the
    /// still row; and trail the row's jump to 37pt by 6.3pt for its two frames, where the finish was ahead of it.
    func testAHeldSwipeClosesFinishHoldsFromItsSecondEvent() {
        let rows: [Frame] = [(111.6, -0.16), (128.2, -0.16), (144.9, 37.00), (161.6, 37.00)]
        XCTAssertFalse(hold.heldBy(eventAt: 0.0001, liftedAt: 0))
        XCTAssertTrue(hold.heldBy(eventAt: 0.1076, liftedAt: 0))
        let held = HeldClose(at: 30.69 / PlateReplay.travel, lift: 0, since: 0.1076, close: hostClose(from: 0.1076))
        let model = rows.map { held.retraction(at: $0.ms / 1000) * PlateReplay.travel }
        for labels in model { XCTAssertEqual(labels, 30.69, accuracy: 1e-9) }
        XCTAssertEqual(PlateReplay.uncovered(rows, model: model), [111.6, 128.2, 144.9, 161.6])
        XCTAssertFalse(held.caughtUp(at: 0.1616))
    }

    /// The 41 closes WindowManager followed announce the close 9-36ms after the lift and none again until the next
    /// session, 261ms on at the soonest: none is held. The 6 it held announce it again 61-125ms after the lift.
    func testOnlyAHeldSwipeClosesSecondEventHoldsIt() {
        for followed in [0.009, 0.019, 0.036, 0.261, 0.342] {
            XCTAssertFalse(hold.heldBy(eventAt: 10 + followed, liftedAt: 10), "at +\(followed)s")
        }
        for heldBy in [0.061, 0.087, 0.098, 0.101, 0.108, 0.125] {
            XCTAssertTrue(hold.heldBy(eventAt: 10 + heldBy, liftedAt: 10), "at +\(heldBy)s")
        }
    }

    /// With no second event, a held close holds where the labels are; once its close passes them, it follows it.
    func testAHeldCloseHoldsUntilItsCloseCatchesItUp() {
        var held = HeldClose(at: 0.3, lift: 0, since: 0.04)
        XCTAssertEqual(held.retraction(at: 5), 0.3)
        XCTAssertFalse(held.caughtUp(at: 5))
        held.close = hostClose(from: 1)
        XCTAssertEqual(held.retraction(at: 1.05), 0.3)
        XCTAssertFalse(held.caughtUp(at: 1.05))
        let past = hostClose(from: 1).retraction(at: 1.2)
        XCTAssertGreaterThan(past, 0.3)
        XCTAssertEqual(held.retraction(at: 1.2), past)
        XCTAssertTrue(held.caughtUp(at: 1.2))
    }
}
