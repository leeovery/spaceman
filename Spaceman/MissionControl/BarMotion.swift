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
    /// The bar of names growing into thumbnails, timed from the pointer entering it, its start hidden where it can't
    /// be replayed, or hidden from the reader reporting the thumbnails. Followed, the labels stay on the names until
    /// the reader reports the thumbnails.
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
    /// How far up the host's captions jump in the grow's first frame, before they move: the move down is timed from
    /// there, so a label's starts that far up too.
    var jump: CGFloat = 0
    /// Where the grow's start can't be replayed, how long it is hidden; nil where it is replayed from the start.
    var hidden: GrowHide? = nil
}

/// A grow whose start can't be replayed, as the host starts it late or stalls it. The labels are hidden, as for a
/// hidden motion, from the reading that reports the thumbnails until `shown` after the pointer entered the names,
/// then drawn where the replay has them by then, riding the rest of the way. Where it isn't replayed, they are hidden
/// from that reading for `magnifyingSpan` onto thumbnails that magnify, and for `span` onto any others, the pointer's
/// entry unknown.
struct GrowHide: Equatable {
    var shown: TimeInterval
    var span: TimeInterval
    var magnifyingSpan: TimeInterval

    /// How long a grow left hidden whole is hidden from the reading that shows its thumbnails.
    func span(magnifies: Bool) -> TimeInterval {
        magnifies ? magnifyingSpan : span
    }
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
        /// The swipe let go too slowly to finish, which the host springs back to where it started instead; nil where
        /// every swipe let go finishes, as far as is known.
        var springBack: SwipeSpringBack? = nil
        /// The swipe the host never took, its bar held where it was while the fingers moved, which it closes late; nil
        /// where none is known.
        var hold: SwipeHold? = nil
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

/// A swipe the fingers have let go: at `time` (system uptime), with the bar `retraction` of its travel off its screen,
/// started at `began`, last moving in `direction` (1 sliding off, -1 sliding on, 0 still) at `velocity` bar heights a
/// second, positive sliding off.
struct SwipeRelease {
    let time: TimeInterval
    let began: CGFloat
    let retraction: CGFloat
    let direction: CGFloat
    let velocity: Double

    /// Whether it closes Mission Control, begun with the bar on its screen.
    var closing: Bool { began < 0.5 }

    /// How far it took the bar, as a share of its travel.
    var reached: CGFloat { abs(retraction - began) }

    /// Bar heights a second the way it goes, negative turning back.
    var speed: Double { closing ? velocity : -velocity }
}

/// How the host finishes a swipe once the fingers lift: a critically damped spring of `omega`, released `delay` after
/// the lift, from where its bar shows then to where the swipe was taking it. Let go faster than `stiffensPast` bar
/// heights a second the way it goes, it runs `stiffening` radians a second stiffer for each bar height a second more,
/// up to `stiffest`. It starts no nearer where the swipe began than `leastStart` of the way the fingers took the bar.
struct SwipeFinish: Equatable {
    var omega: Double
    var delay: TimeInterval
    var stiffening: Double = 0
    var stiffensPast: Double = 0
    var stiffest: Double = .infinity
    var leastStart: CGFloat = 0

    /// The finish of a swipe let go no faster than `stiffensPast`.
    var spring: MotionTiming { .spring(omega: omega, delay: delay) }

    /// The finish of a swipe let go at `speed` bar heights a second the way it goes.
    func timing(liftedAt speed: Double) -> MotionTiming {
        .spring(omega: min(omega + stiffening * max(speed - stiffensPast, 0), stiffest), delay: delay)
    }

    /// The host finishing the swipe let go as `release` has it, its bar shown `lag` behind the fingers, which had it at
    /// `fingers(time)`: from where the bar shows as the spring is released, or where the fingers lifted where they
    /// have no place then, or `leastStart` of their way, whichever is further along; to rest opening, off the screen
    /// closing.
    func slide(after release: SwipeRelease, lag: TimeInterval, fingers: (TimeInterval) -> CGFloat?) -> TimedSlide {
        let shown = fingers(release.time + delay - lag) ?? release.retraction
        return TimedSlide(
            timing: timing(liftedAt: release.speed), reference: release.time,
            from: start(after: release, shown: shown), to: release.closing ? 1 : 0)
    }

    /// Where the finish of `release` starts, its bar `shown` as the spring is released: no nearer where the swipe began
    /// than `leastStart` of the way the fingers took the bar, a point between where they began and where they lifted.
    /// A swipe begun mid-slide can be let go short of where it began, the fingers having taken the bar no way its own
    /// way: it starts where the bar shows, as does any finish with no `leastStart`.
    private func start(after release: SwipeRelease, shown: CGFloat) -> CGFloat {
        let way = release.retraction - release.began
        guard leastStart > 0, release.closing ? way > 0 : way < 0 else { return shown }
        let least = release.began + way * leastStart
        return release.closing ? max(shown, least) : min(shown, least)
    }
}

/// A closing swipe the host never took, its bar held at rest while the fingers moved: its close, starting within
/// `untakenReach` of the lift, is announced again at least `eventGap` after that start, and the host closes the bar on
/// its keyboard close from that second event. The labels hold where they are until then, or, with none, until
/// `latest` after the lift.
struct SwipeHold: Equatable {
    var untakenReach: TimeInterval
    var eventGap: TimeInterval
    var latest: TimeInterval

    /// Whether a close starting at `start` is the host's of a swipe it never took, lifted at `lift`.
    func holds(closeStartingAt start: TimeInterval, liftedAt lift: TimeInterval) -> Bool {
        (0...untakenReach).contains(start - lift)
    }
}

/// A close the host holds: the labels stay `at` where they were, from `since`, until `close` catches them up. After a
/// swipe the host never took, lifted at `lift`, that is the host's close replayed from its second event. For a key's
/// or a click's close (`watched`), `lift` and `since` are both its event, and `close` is the close timed from it, set
/// once the watch on the host's main thread sees the row start, or at the cap.
struct HeldClose: Equatable {
    let at: CGFloat
    let lift: TimeInterval
    let since: TimeInterval
    var close: TimedSlide?
    /// Whether a watch on the host's main thread lets the close go, not a second event.
    var watched = false

    /// Where the labels go at `time`: where they are held, or on the close once past it.
    func retraction(at time: TimeInterval) -> CGFloat {
        max(at, close?.retraction(at: time) ?? at)
    }

    /// Whether the close has caught the labels up by `time`.
    func caughtUp(at time: TimeInterval) -> Bool {
        close.map { $0.retraction(at: time) >= at } ?? false
    }
}

/// A key's or a click's close of the names row from rest, which the host announces as it starts and then starts late,
/// or holds while the window server stalls and then jumps onto its curve: the labels hold where they are from its
/// event until a watch on the host's main thread sees the row start, as `rule` reads it, or until `rule.cap` after the
/// event, then go where `close`, timed from the event, has the row, and on with it, never back. Let go once the row
/// is moving, they show it from their next frame.
struct WatchedClose: Equatable {
    var rule: CloseStartRule
    var close: MotionTiming
}

/// A swipe the host springs back to where it started once the fingers lift: let go slower than `speed` bar heights a
/// second the way it goes, short of `reach` of the bar's travel; back to rest on `timing` from the lift.
struct SwipeSpringBack: Equatable {
    var speed: Double
    var reach: CGFloat
    var timing: MotionTiming

    /// Whether a swipe let go `reached` of the travel from where it started, at `speed` bar heights a second the way it
    /// goes (negative turning back), springs back.
    func springsBack(reached: CGFloat, speed liftSpeed: Double) -> Bool {
        liftSpeed < speed && reached < reach
    }
}
