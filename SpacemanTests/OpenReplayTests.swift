//
//  OpenReplayTests.swift
//  SpacemanTests
//
//  The opens' model replayed against macOS 27's names row: the keyboard's open and the swipe's, as the films caught
//  them and as the owner's screen watch sighted them in the swipe opens logged on 2026-12-03.
//

import XCTest
@testable import Spaceman

/// The opens' model replayed against WindowManager's names row (`PlateReplay`).
final class OpenReplayTests: XCTestCase {

    private typealias Frame = PlateReplay.Frame
    private typealias Report = PlateReplay.Report

    // MARK: The keyboard's open

    /// r1's first open, `open -a`, timed from 1508, which r1 doesn't log, taken as 4ms before AX's first open bar, as
    /// probe logged it: the row's first frames on the screen, 35pt up 64ms on, in which the open's spring released at
    /// the fit's 10ms ran up to 7.2pt ahead of the row, a square below the band in three of them.
    func testAKeyboardOpenKeepsThePlatesOverTheRowFromItsFirstFrame() {
        let rows: [Frame] = [
            (63.9, 34.87), (80.5, 29.03), (97.2, 22.04), (113.9, 16.90), (130.5, 12.53), (147.2, 9.29), (163.9, 6.71),
            (180.5, 4.96), (197.2, 3.51),
        ]
        let open = TimedSlide(timing: WindowManagerMotion.open, reference: 0, from: 1, to: 0)
        let model = rows.map { open.retraction(at: $0.ms / 1000) * PlateReplay.travel }
        XCTAssertEqual(PlateReplay.uncovered(rows, model: model), [])
    }

    // MARK: Swipe opens, as the films caught them

    /// Where a swipe open from closed has the labels at `rows`' times: following the fingers, `fingers` (as
    /// `PlateReplay.followed` takes them), until they lift at the last, then on the open's finish, let go at `speed`
    /// bar heights a second.
    private func opened(fingers: [Report], speed: Double, at rows: [Frame]) throws -> [CGFloat] {
        let way = WindowManagerMotion.swipe.opening
        let lift = try XCTUnwrap(fingers.last).ms
        let down = rows.filter { $0.ms < lift }
        let finish = try PlateReplay.finish(
            of: way, startingAt: 1,
            trail: fingers.map { ($0.ms / 1000 - WindowManagerMotion.eventLead, $0.at) }, velocity: -speed)
        return PlateReplay.followed(fingers: fingers, on: way, startingAt: 1, at: down)
            + rows.dropFirst(down.count).map { finish.retraction(at: $0.ms / 1000) * PlateReplay.travel }
    }

    /// b2-watch1's first open, let go at 2.12 bar heights a second 137ms in: WindowManager holds the row a refresh
    /// either side of an 11pt jump, and the labels stay over it throughout, where a 44ms lag and ω 24.25/s left a
    /// square below the band in two frames.
    func testASwipeOpensFinishKeepsThePlatesOverTheRow() throws {
        let fingers: [Report] = [
            (17.4, 0.9564), (33.1, 0.9293), (49.8, 0.8945), (67.8, 0.8586), (85.8, 0.8260), (102.3, 0.7816),
            (119.5, 0.7410), (136.6, 0.7088),
        ]
        let rows: [Frame] = [
            (128.5, 38.15), (145.2, 38.15), (161.8, 36.48), (178.5, 25.53), (195.2, 25.53), (211.8, 16.95),
            (228.5, 12.86), (245.2, 9.50), (261.8, 7.00), (278.5, 5.04), (311.8, 2.58), (328.5, 1.95),
        ]
        let model = try opened(fingers: fingers, speed: 2.12, at: rows)
        XCTAssertEqual(PlateReplay.uncovered(rows, model: model), [])
    }

    /// b2-watch2's first open, slow, its fingers down 1066ms, from 600ms on: in the 22 frames the row shows before the
    /// lift the labels are within 0.75pt of it, 65ms behind the fingers, where 44ms had them up to 1.6pt ahead; and
    /// they stay over it through the finish.
    func testASlowSwipeOpenFollowsTheRow65msBehindTheFingers() throws {
        let fingers: [Report] = [
            (599.2, 0.9048), (616.2, 0.9001), (633.0, 0.8942), (649.1, 0.8887), (666.0, 0.8823), (683.0, 0.8765),
            (700.4, 0.8710), (716.6, 0.8650), (733.2, 0.8601), (749.5, 0.8559), (765.7, 0.8517), (782.3, 0.8473),
            (800.1, 0.8428), (816.5, 0.8386), (833.5, 0.8343), (849.2, 0.8303), (865.4, 0.8249), (883.4, 0.8202),
            (900.0, 0.8151), (916.2, 0.8089), (933.6, 0.7977), (950.5, 0.7824), (966.7, 0.7602), (982.4, 0.7325),
            (999.8, 0.7076), (1016.0, 0.6803), (1033.6, 0.6546), (1050.0, 0.6292), (1066.4, 0.6188),
        ]
        let rows: [Frame] = [
            (709.0, 38.50), (725.6, 38.50), (742.3, 38.50), (759.0, 38.50), (775.6, 38.13), (792.3, 38.03),
            (809.0, 38.03), (825.6, 37.54), (842.3, 37.52), (859.0, 37.18), (875.6, 37.18), (892.3, 37.03),
            (909.0, 36.55), (925.6, 36.51), (942.3, 36.05), (975.6, 35.55), (992.3, 35.49), (1009.0, 34.49),
            (1025.6, 33.58), (1042.3, 32.56), (1059.0, 31.49), (1075.6, 30.49), (1092.3, 30.49), (1109.0, 22.96),
            (1125.6, 18.42), (1142.3, 14.17), (1159.0, 10.86), (1175.6, 8.02), (1192.3, 5.98), (1209.0, 4.40),
            (1225.6, 3.06), (1242.3, 2.18), (1259.0, 1.55),
        ]
        let model = try opened(fingers: fingers, speed: 1.09, at: rows)
        XCTAssertEqual(PlateReplay.uncovered(rows, model: model), [])
        for (frame, labels) in zip(rows, model) where frame.ms < 1066.4 {
            XCTAssertEqual(labels, frame.row, accuracy: 0.75, "at +\(frame.ms)ms")
        }
    }

    // MARK: Swipe opens, as the owner's screen watch sighted them

    /// 439234.98, let go at 2.62 bar heights a second 30.4pt up: the fingers' trail as the labels drew it before the
    /// lift, 51ms behind (points, ms from the lift). WindowManager shows the row 31.7pt up 45ms on, which a 44ms lag
    /// and ω 24.25/s trailed by 4.8pt, a square below the band; now the labels stay over it throughout.
    func testALoggedSwipeOpensFinishKeepsThePlatesOverTheRow() throws {
        let fingers: [Report] = [
            (-127.9, 44.00), (-105.8, 42.06), (-89.1, 40.67), (-72.4, 39.18), (-55.8, 37.17), (-39.1, 34.53),
            (0.0, 30.40),
        ]
        let rows: [Frame] = [
            (45.2, 31.71), (61.9, 20.81), (78.6, 15.91), (95.2, 11.98), (111.9, 8.88), (128.6, 6.33), (145.2, 4.63),
            (161.9, 3.19), (178.6, 2.20), (195.2, 1.51),
        ]
        let finish = try PlateReplay.finish(
            of: WindowManagerMotion.swipe.opening, startingAt: 1,
            trail: fingers.map { ($0.ms / 1000, $0.at / PlateReplay.travel) }, velocity: -2.62)
        let model = rows.map { finish.retraction(at: $0.ms / 1000) * PlateReplay.travel }
        XCTAssertEqual(PlateReplay.uncovered(rows, model: model), [])
    }
}
