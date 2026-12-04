//
//  PlateReplay.swift
//  SpacemanTests
//
//  The motion model replayed against macOS 27's names row, for the native look's plates.
//

import XCTest
@testable import Spaceman

/// The motion model replayed against WindowManager's names row, frame by frame. A plate covers its caption while the
/// labels trail the row by no more than the band's edge lies below the plate's bottom, past which the plate shows over
/// the desktop, a square of band; and lead it by no more than the plate's bottom lies below the native ink's, past
/// which the ink shows below the plate. Rows are in points up from rest, times in ms.
enum PlateReplay {

    /// The band's edge and the bottom of the captions' ink, below the bar's top, at rest (`native-look-27.md`).
    static let bandEdge: CGFloat = 40.5
    static let inkBottom: CGFloat = 28.48
    /// The names row's travel, from rest to off the screen.
    static let travel: CGFloat = 44

    typealias Frame = (ms: Double, row: CGFloat)
    typealias Report = (ms: Double, at: CGFloat)

    /// The plate's bottom as it shows: half way down the fade it ends in.
    static let plateBottom = NamesRowPlates.plateBottom - NamesRowPlates.edgeFade / 2

    /// The frames of `rows` whose plates show a square or native ink, the labels at `model`.
    static func uncovered(_ rows: [Frame], model: [CGFloat]) -> [Double] {
        let trailing = bandEdge - plateBottom
        let leading = plateBottom - inkBottom
        return zip(rows, model).filter { frame, labels in
            frame.row - labels > trailing || labels - frame.row > leading
        }.map(\.0.ms)
    }

    /// Where the fingers have the labels at `rows`' times, as the app follows them on `way`, the swipe started with the
    /// bar at `start`: each of the fingers' events, `fingers` (ms on the films' clock, film27's tap getting it, and the
    /// bar's retraction), noted as it comes, timed by its own timestamp, `eventLead` sooner; each frame drawn the way's
    /// lag behind them.
    static func followed(fingers: [Report], on way: SwipeMotion.Way, startingAt start: CGFloat,
                         at rows: [Frame]) -> [CGFloat] {
        var trail = SwipeTrail(), noted = 0, latest = start
        return rows.map { frame in
            while noted < fingers.count, fingers[noted].ms <= frame.ms {
                let report = fingers[noted]
                trail.note(.swiping(retraction: report.at), of: 1, startingAt: start,
                           at: report.ms / 1000 - WindowManagerMotion.eventLead)
                latest = report.at
                noted += 1
            }
            return (trail.retraction(at: frame.ms / 1000 - way.lag, of: 1) ?? latest) * travel
        }
    }

    /// `way`'s finish of a swipe started with the bar at `start`, its fingers noted at `trail`'s times (system uptime)
    /// and lifted at its last, let go at `velocity`, the bar's retraction a second.
    static func finish(
        of way: SwipeMotion.Way, startingAt start: CGFloat,
        trail fingers: [(time: TimeInterval, retraction: CGFloat)], velocity: Double
    ) throws -> TimedSlide {
        let finish = try XCTUnwrap(way.finish)
        let lifted = try XCTUnwrap(fingers.last)
        var trail = SwipeTrail()
        for report in fingers {
            trail.note(.swiping(retraction: report.retraction), of: 1, startingAt: start, at: report.time)
        }
        let release = SwipeRelease(time: lifted.time, began: start, retraction: lifted.retraction,
                                   direction: start == 0 ? 1 : -1, velocity: velocity)
        return finish.slide(after: release, lag: way.lag) { trail.retraction(at: $0, of: 1) }
    }
}
