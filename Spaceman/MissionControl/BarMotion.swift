//
//  BarMotion.swift
//  Spaceman
//
//  How the labels answer each motion of Mission Control's Spaces Bar, as its host runs it: replayed where the host
//  reports only where the bar ends up, hidden while it moves, or left to the reader.
//

import Foundation

/// How the labels answer one motion of the bar. They replay it on its timing, measured from the event the tracker
/// sees it start by. Or they follow the reader's end state as it comes, safe only where that trails the screen, as
/// the Dock's does, with why. Or, where the reader leads the screen, as WindowManager's does, they hide for `span`
/// from what starts the motion, cut at once and never faded, on the moving bar's screen or, for the open and the
/// reverse, on all of them; then, once a reading taken since is in hand, they are drawn again from it. A close or a
/// zoom starting while they are hidden keeps them hidden until it ends.
enum Disposition<Timing: Equatable>: Equatable {
    case replay(Timing)
    case follow(String)
    case hide(for: TimeInterval, String)

    /// The timing it replays the motion on, if it does.
    var timing: Timing? {
        guard case .replay(let timing) = self else { return nil }
        return timing
    }

    /// How long it hides the labels for from the motion's start, if it does.
    var span: TimeInterval? {
        guard case .hide(let span, _) = self else { return nil }
        return span
    }
}

/// The motions of the Spaces Bar, as its host runs them, each with the labels' answer to it, or nil where the host has
/// none yet, which the tracker follows. Every one happens on screen whenever the tracker follows the bar per frame, as
/// the user causes them. The tracker asks these of the environment's motion and of nothing else.
struct BarMotion: Equatable {

    // MARK: Opening and closing

    /// Opening, replayed from the window server's "Mission Control began" event, or hidden from tracking's start.
    /// Followed, the labels wait for the reader's first bar.
    var open: Disposition<MotionTiming>?
    /// Closing the bar of names, timed from the reader reporting the bar gone or fully up. Followed, the labels go with
    /// the bar as the reader reports it, and once it is gone, go.
    var close: Disposition<MotionTiming>?
    /// Closing the bar of thumbnails, timed the same way, and followed the same way.
    var closeExpanded: Disposition<MotionTiming>?
    /// Closing the bar of thumbnails by a click off the bars, timed from the click. Followed, the labels stay until
    /// the reader reports the close.
    var clickClose: Disposition<MotionTiming>?
    /// Closing into the current desktop by a click on its thumbnail, timed from the click. Followed, the labels stay
    /// until the reader reports the close.
    var choose: Disposition<MotionTiming>?
    /// Mission Control asked back while a replayed close runs, the bar turned around from where it is, timed from the
    /// window server's event or the reader reporting the bar coming back in. Followed, the labels follow the reader.
    var reverse: Disposition<MotionTiming>?

    // MARK: The thumbnails moving

    /// The thumbnails of a bar sliding sideways, timed from the reader reporting them at their new places. Followed,
    /// the labels go straight there.
    var shift: Disposition<MotionTiming>?
    /// The bar of names growing into thumbnails, timed from the pointer entering it, or hidden from the reader
    /// reporting the thumbnails. Followed, the labels stay on the names until the reader reports the thumbnails.
    var grow: Disposition<GrowMotion>?
    /// A desktop added, the thumbnails gliding to make room, timed from the window server's "Mission Control began",
    /// or from the reader reporting them without it. Followed, the labels go straight to where the reader reports the
    /// thumbnails.
    var add: Disposition<MotionTiming>?
    /// A desktop removed, the others closing the gap, timed the same way, and followed the same way.
    var remove: Disposition<MotionTiming>?
    /// A thumbnail moving aside, one place along, for one dragged over its place. Followed, the labels move aside at
    /// once.
    var makeRoom: Disposition<MotionTiming>?
    /// Another desktop chosen by clicking its thumbnail, zooming out of it to fill the screen, timed from the click.
    /// Followed, the labels stay until the reader reports the close.
    var zoom: Disposition<MotionTiming>?
    /// How long after a dragged thumbnail is let go it has settled in its place and shows its caption. Followed, its
    /// label shows once the drag is over.
    var dropSettle: Disposition<TimeInterval>?

    /// Each of the motions above, by name.
    enum Kind: String, CaseIterable {
        case open, close, closeExpanded, clickClose, choose, reverse
        case shift, grow, add, remove, makeRoom, zoom, dropSettle
    }
}

/// The bar of names growing into thumbnails, timed from the pointer entering it.
struct GrowMotion: Equatable {
    /// The thumbnails growing: when they start and are grown, and the labels' move with them onto a bar that doesn't
    /// magnify.
    var thumbnails: MoveTiming
    /// The captions riding the grow onto a bar that magnifies, from the names down to under the thumbnails.
    var captions: MoveTiming
    /// How long after the pointer enters the names the host's captions under a magnifying bar's thumbnails not hovered
    /// are gone, every label staying until then.
    var captionsGone: TimeInterval
    /// How far down its ride the current space's label riding onto a magnifying bar loses its pill.
    var pillGone: CGFloat
    /// How far, as a share of its travel, a label riding onto a magnifying bar reaches past its look either side.
    var rideSpread: CGFloat
}

/// How the host moves the bar under a trackpad swipe that opens or closes Mission Control, which isn't among its
/// motions: the fingers drive it. While they are down the bar trails their progress on screen by a lag; once they lift,
/// the host finishes the swipe from where its bar shows then, as the labels replay it or as its reader reports it.
struct SwipeMotion: Equatable {

    /// One way of swiping.
    struct Way: Equatable {
        /// How long after the trackpad reports the fingers' progress the host's bar shows it on screen: the labels draw
        /// the swipe as it was this long before their frame reaches the screen.
        var lag: TimeInterval
        /// The bar finishing the swipe once the fingers lift, timed from the lift, from where it shows as it starts to
        /// where the swipe was taking it; nil where the labels follow the reader instead.
        var finish: SwipeFinish?
    }

    /// Opening Mission Control, from closed.
    var opening: Way
    /// Closing it, from open.
    var closing: Way

    /// The way a swipe goes that started with the bar `start` of its travel off its screen: closing from open.
    func way(startingAt start: CGFloat) -> Way {
        start < 0.5 ? closing : opening
    }
}

/// How the host finishes a swipe once the fingers lift: on a critically damped spring released `delay` after the lift,
/// whose ω may climb with the fingers' speed as they lift, in bar heights a second: `omega` up to `stiffening`'s lower
/// bound, `stiffOmega` from its upper, on a line between.
struct SwipeFinish: Equatable {
    var delay: TimeInterval
    var omega: Double
    var stiffOmega: Double
    var stiffening: ClosedRange<Double>

    /// A spring of the same ω however fast the fingers lift.
    static func spring(omega: Double, delay: TimeInterval) -> SwipeFinish {
        SwipeFinish(delay: delay, omega: omega, stiffOmega: omega, stiffening: 0...0)
    }

    /// The spring's ω for fingers lifting at `speed` bar heights a second, either way.
    func omega(liftingAt speed: Double) -> Double {
        let speed = abs(speed)
        guard speed > stiffening.lowerBound else { return omega }
        guard speed < stiffening.upperBound else { return stiffOmega }
        let share = (speed - stiffening.lowerBound) / (stiffening.upperBound - stiffening.lowerBound)
        return omega + (stiffOmega - omega) * share
    }

    /// The finish of a swipe whose fingers lift at `speed` bar heights a second, timed from the lift.
    func timing(liftingAt speed: Double) -> MotionTiming {
        .spring(omega: omega(liftingAt: speed), delay: delay)
    }
}
