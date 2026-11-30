//
//  Motion.swift
//  Spaceman
//
//  What a replayed motion is made of: when it starts after the event it is timed from, how long it
//  takes and the curve it follows, a cubic Bézier or a spring, and the moves, shifts and slides those timings drive.
//

import Foundation

/// A motion that starts `delay` after the event it is timed from and takes `duration`.
struct MotionTiming: Equatable {
    let delay: TimeInterval
    let duration: TimeInterval
    let curve: Easing

    /// How far through the motion it is at `time`, eased, from 0 to 1, when timed from `reference`.
    func progress(at time: TimeInterval, from reference: TimeInterval) -> CGFloat {
        guard duration > 0 else { return 1 }
        return CGFloat(curve.value(at: (time - reference - delay) / duration))
    }

    func end(from reference: TimeInterval) -> TimeInterval {
        reference + delay + duration
    }

    /// How long after `reference` the motion first gets `fraction` of the way.
    func time(toReach fraction: CGFloat) -> TimeInterval {
        var low = 0.0
        var high = duration
        for _ in 0..<30 {
            let middle = (low + high) / 2
            if curve.value(at: middle / duration) < Double(fraction) { low = middle } else { high = middle }
        }
        return delay + (low + high) / 2
    }
}

extension MotionTiming {
    /// A motion on the cubic Bézier `curve`.
    init(delay: TimeInterval, duration: TimeInterval, curve: CubicBezier) {
        self.init(delay: delay, duration: duration, curve: .bezier(curve))
    }

    /// A critically damped spring of natural frequency `omega` (radians a second), released at rest `delay` after the
    /// event it is timed from, lasting until it is within `Spring.settled` of its end: where it starts makes no
    /// difference to how long it takes.
    static func spring(omega: Double, delay: TimeInterval) -> MotionTiming {
        let duration = Spring.settledPhase / omega
        return MotionTiming(delay: delay, duration: duration, curve: .spring(Spring(omega: omega, duration: duration)))
    }
}

/// The path a motion takes from its start to its end: how far along it is, from 0 to 1, `x` of the way through its
/// time.
enum Easing: Equatable {
    case bezier(CubicBezier)
    case spring(Spring)

    /// How far along, 0 before the start and 1 after the end.
    func value(at x: Double) -> Double {
        switch self {
        case .bezier(let curve): return curve.value(at: x)
        case .spring(let spring): return spring.value(at: x)
        }
    }
}

/// A critically damped spring of natural frequency `omega`, released at rest, run over `duration`: from its start, it
/// has gone 1 - (1 + ωt)e^-ωt of the way t seconds in, landing at the end in one step from within `settled` of it.
struct Spring: Equatable {
    let omega: Double
    let duration: TimeInterval

    /// How close to its end the spring is when it is cut, as a share of its travel: 0.04pt of the names row's 44.
    static let settled = 0.001
    /// The phase ωt at which (1 + ωt)e^-ωt falls to `settled`.
    static let settledPhase = 9.24

    func value(at x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        let phase = omega * duration * x
        return 1 - (1 + phase) * exp(-phase)
    }
}

/// When a move runs on each axis: on one timing across and down alike, or on one each.
enum MoveTiming: Equatable {
    case both(MotionTiming)
    case perAxis(x: MotionTiming, y: MotionTiming)

    /// The timing across.
    var x: MotionTiming {
        switch self {
        case .both(let timing), .perAxis(let timing, _): return timing
        }
    }

    /// The timing down.
    var y: MotionTiming {
        switch self {
        case .both(let timing), .perAxis(_, let timing): return timing
        }
    }

    /// How long after the event it is timed from the move starts on either axis.
    var delay: TimeInterval {
        switch self {
        case .both(let timing): return timing.delay
        case .perAxis(let x, let y): return min(x.delay, y.delay)
        }
    }

    /// How long the move takes from its start until it has ended on both axes.
    var duration: TimeInterval {
        switch self {
        case .both(let timing): return timing.duration
        case .perAxis(let x, let y): return max(x.delay + x.duration, y.delay + y.duration) - delay
        }
    }

    func end(from reference: TimeInterval) -> TimeInterval {
        switch self {
        case .both(let timing): return timing.end(from: reference)
        case .perAxis(let x, let y): return max(x.end(from: reference), y.end(from: reference))
        }
    }
}

/// A replayed move of one label, as an offset in points from where it is placed (y down, as in
/// Accessibility): `from` at the start, nothing at the end.
struct TimedMove: Equatable {
    let timing: MoveTiming
    let reference: TimeInterval
    let from: CGVector

    func isFinished(at time: TimeInterval) -> Bool {
        time >= timing.end(from: reference)
    }

    /// When the move starts (system uptime).
    var start: TimeInterval { reference + timing.delay }

    /// The offset at `time`.
    func offset(at time: TimeInterval) -> CGVector {
        CGVector(dx: from.dx * (1 - timing.x.progress(at: time, from: reference)),
                 dy: from.dy * (1 - timing.y.progress(at: time, from: reference)))
    }

    func earlier(by lead: TimeInterval) -> TimedMove {
        TimedMove(timing: timing, reference: reference - lead, from: from)
    }

    /// The offset at `steps + 1` evenly spaced moments from the move's start to its end.
    func keyframes(steps: Int) -> [CGVector] {
        (0...steps).map { step in
            let fraction = Double(step) / Double(steps)
            // On one timing, straight off its curve: sampled by time instead, the keyframes would round
            // differently, and they stay bit-identical to before moves had a timing each way.
            guard case .both(let both) = timing else { return offset(at: start + fraction * timing.duration) }
            let left = 1 - CGFloat(both.curve.value(at: fraction))
            return CGVector(dx: from.dx * left, dy: from.dy * left)
        }
    }
}

extension TimedMove {
    /// A move on `timing` across and down alike.
    init(timing: MotionTiming, reference: TimeInterval, from: CGVector) {
        self.init(timing: .both(timing), reference: reference, from: from)
    }
}

/// A replayed sideways slide of a bar's thumbnails, as an offset in points from where the host now
/// reports them: `from` at the start, 0 at the end.
struct TimedShift: Equatable {
    let timing: MotionTiming
    let reference: TimeInterval
    let from: CGFloat

    func offset(at time: TimeInterval) -> CGFloat {
        from * (1 - timing.progress(at: time, from: reference))
    }

    func isFinished(at time: TimeInterval) -> Bool {
        time >= timing.end(from: reference)
    }

    /// When the slide starts moving (system uptime).
    var start: TimeInterval { reference + timing.delay }

    func earlier(by lead: TimeInterval) -> TimedShift {
        TimedShift(timing: timing, reference: reference - lead, from: from)
    }

    /// The offset at `steps + 1` evenly spaced moments from the slide's start to its end.
    func keyframes(steps: Int) -> [CGFloat] {
        (0...steps).map { step in from * (1 - CGFloat(timing.curve.value(at: Double(step) / Double(steps)))) }
    }
}

/// A replayed slide of the bar, as a retraction: 0 with the bar in place, 1 with it off the screen.
struct TimedSlide: Equatable {
    let timing: MotionTiming
    let reference: TimeInterval
    let from: CGFloat
    let to: CGFloat
    /// Whether a close turns back as the reader reports the bar coming back in: not one timed from a click, which the
    /// reader may still report at rest just after.
    var turnsBack = true

    func retraction(at time: TimeInterval) -> CGFloat {
        from + (to - from) * timing.progress(at: time, from: reference)
    }

    func isFinished(at time: TimeInterval) -> Bool {
        time >= timing.end(from: reference)
    }

    /// The same slide, `lead` seconds sooner.
    func earlier(by lead: TimeInterval) -> TimedSlide {
        TimedSlide(timing: timing, reference: reference - lead, from: from, to: to, turnsBack: turnsBack)
    }

    /// When the slide starts moving (system uptime).
    var start: TimeInterval { reference + timing.delay }

    /// The slide's retraction at `steps + 1` evenly spaced moments from its start to its end, for a
    /// keyframe animation.
    func keyframes(steps: Int) -> [CGFloat] {
        (0...steps).map { step in
            from + (to - from) * CGFloat(timing.curve.value(at: Double(step) / Double(steps)))
        }
    }
}

/// An easing curve from (0, 0) to (1, 1) with control points (x1, y1) and (x2, y2), as CSS's
/// cubic-bezier(). The y values may leave 0...1, for curves that overshoot and settle back.
struct CubicBezier: Equatable {
    let x1: Double
    let y1: Double
    let x2: Double
    let y2: Double

    init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
    }

    /// The curve's height `x` of the way across: 0 before the start and 1 after the end.
    func value(at x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        return Self.coordinate(parameter(forX: x), c1: y1, c2: y2)
    }

    /// One coordinate at curve parameter `s`, for control-point coordinates `c1` and `c2`.
    private static func coordinate(_ s: Double, c1: Double, c2: Double) -> Double {
        let u = 1 - s
        return 3 * u * u * s * c1 + 3 * u * s * s * c2 + s * s * s
    }

    /// The parameter where the curve is `x` across, by bisection: with x1 and x2 in 0...1 the curve
    /// only ever moves right.
    private func parameter(forX x: Double) -> Double {
        var low = 0.0
        var high = 1.0
        for _ in 0..<32 {
            let mid = (low + high) / 2
            if Self.coordinate(mid, c1: x1, c2: x2) < x { low = mid } else { high = mid }
        }
        return (low + high) / 2
    }
}
