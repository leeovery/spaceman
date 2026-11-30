//
//  DockMotion.swift
//  Spaceman
//
//  How the Dock moves Mission Control's Spaces Bar where it reports only where the bar ends up:
//  opening and closing from the keyboard, a hot corner or a click. Each motion starts a fixed time
//  after an event Spaceman sees, lasts a fixed time and follows a fixed curve, so the labels replay
//  it from that event and move with the bar instead of waiting for the Dock to say where it went.
//  Swipes need none of this: the bar follows the fingers, then the Dock reports it as it finishes.
//
//  The curves come from 120fps recordings of macOS 26. The open and close timings were then fitted
//  with the debug motion recorder, to the native captions on macOS 26.7 over eight keyboard opens
//  and closes: within about a point once the timing for each one is known. What is left is when
//  Spaceman learns of each one: 5-8ms either way for an open, about 10ms for a close. Escape and
//  Ctrl+Up close on the same timing. Opening Mission Control as an app (its Dock icon, `open -a`)
//  runs about 14ms behind Ctrl+Up, and the window server's event doesn't say which it was.
//

import Foundation

enum DockMotion {

    /// Opening, timed from the window server's "Mission Control began" event.
    static let open = MotionTiming(delay: 0.008, duration: 0.265, curve: CubicBezier(0.488, 0.040, 0.587, 1.003))
    /// Closing the bar of names, timed from the Dock reporting the bar gone or fully up.
    static let close = MotionTiming(delay: 0.060, duration: 0.240, curve: CubicBezier(0.411, 0.457, 0.337, 1.132))
    /// Closing the bar of thumbnails, timed the same way. Not yet fitted on this Mac: it takes the
    /// close's correction to the delay.
    static let closeExpanded = MotionTiming(
        delay: 0.060, duration: 0.236, curve: CubicBezier(0.436, 0.241, 0.514, 1.046))
    /// Closing the bar of thumbnails by a click off the bars, on a window or the desktop, timed from the click (its
    /// release, as Spaceman sees it). The Dock answers nothing for 100ms or so after such a click, so the close can't
    /// wait for its report, as the keyboard's does. Fitted on macOS 26.7 to two such closes with 15 desktops, filmed:
    /// to within 5pt of the captions' rise, 3pt on average; macOS's captions stay opaque as they go.
    static let clickClose = MotionTiming(delay: 0.064, duration: 0.236, curve: CubicBezier(0.814, 0.835, 0.185, 0.884))
    /// Mission Control asked back while closing: the Dock turns the bar around from where it is.
    static let reverse = MotionTiming(delay: 0.010, duration: 0.245, curve: CubicBezier(0.42, 0, 0.58, 1))
    /// The thumbnails of a hover-expanded bar sliding back to the middle once the pointer leaves them,
    /// timed from the Dock reporting them at their new places. Fitted on macOS 26.7 to slides of 87 and
    /// 303 points, filmed: the same timing whatever the distance, to within 2% of the travel.
    static let shift = MotionTiming(delay: 0.040, duration: 0.220, curve: CubicBezier(0.0, 0.6, 0.6, 1.05))
    /// The bar of names growing into thumbnails, timed from the pointer entering it. Fitted on macOS
    /// 26.7 to three expansions, filmed: to within 2% of the travel, each starting 86-98ms after the
    /// pointer entered. Once, with the Dock still making its thumbnails, it started about 0.5s after.
    static let expand = MotionTiming(delay: 0.092, duration: 0.200, curve: CubicBezier(0.1, 0.4, 0.6, 1.05))
    /// The captions riding that grow on a magnifying bar, from the names down to under the thumbnails, timed the
    /// same way: they start sooner and land sooner than the thumbnails finish, along and down alike. Fitted on macOS
    /// 26.7 to three expansions with 16 desktops, filmed: to within 4.5pt of the 112pt ride down, 2pt on average.
    static let growCaptions = MotionTiming(delay: 0.044, duration: 0.197, curve: CubicBezier(0.778, 0.857, 0.59, 0.898))
    /// A desktop added in Mission Control: the thumbnails narrow and glide to make room, timed from the
    /// window server's "Mission Control began", which it sends for this too. Fitted on macOS 26.7 to
    /// two additions, filmed: to within 1% of the travel, both starting 23ms after the event.
    static let add = MotionTiming(delay: 0.023, duration: 1.0, curve: CubicBezier(0.4, 0.0, 0.6, 1.05))
    /// A desktop removed in Mission Control: the others close the gap, timed the same way. Fitted to two
    /// removals, starting 89-98ms after the event.
    static let remove = MotionTiming(delay: 0.093, duration: 0.200, curve: CubicBezier(0.1, 0.5, 0.3, 0.9))
    /// A desktop chosen by clicking its thumbnail: Mission Control closes into it, the bar sliding up,
    /// timed from the click. Fitted on macOS 26.7 to one click, filmed: to within 3% of the travel.
    static let choose = MotionTiming(delay: 0.014, duration: 0.305, curve: CubicBezier(0.436, 0.241, 0.514, 1.046))
    /// A thumbnail moving aside, one place along, to make room for one dragged over its place. Fitted on
    /// macOS 26.7 to ten such moves, filmed at 60 frames a second, each from its own start: to within 2%
    /// of the travel.
    static let makeRoom = MotionTiming(delay: 0, duration: 0.215, curve: CubicBezier(0.244, 0.674, 0.621, 1.0))
    /// Another desktop chosen by clicking its thumbnail: it zooms out of the thumbnail to fill the
    /// screen, over the bar, timed from the click. Fitted on macOS 26.7 to five zooms, filmed, from
    /// when each caption went under it: evenly over 0.2s, three starting 42-54ms after the click and
    /// two later, at 94 and 134ms, so this starts with the earlier ones.
    static let zoom = MotionTiming(delay: 0.048, duration: 0.196, curve: CubicBezier(0, 0, 1, 1))
    /// How long after a dragged thumbnail is let go its caption shows: when it has settled in its place.
    /// Filmed on macOS 26.7 at 0.24-0.27s after two drops, before the window server says so. Its label shows
    /// then, just before the caption comes back, which an earlier film put 0.26-0.29s after the drop: watching
    /// for the caption would show the label a frame or two after it.
    static let dropSettle: TimeInterval = 0.25

    /// How long after the pointer enters the bar of names macOS's captions under a magnifying bar's thumbnails
    /// not hovered are gone. They ride the grow down with the hovered one's, fading, and vanish once landed: filmed
    /// on macOS 26.7 with 16 desktops, the last frame showing them came 0.204-0.217s after, in three expansions,
    /// and the first without them 0.221-0.234s after. Labels never fade: every one stays until a frame past that,
    /// the pointer's entry being noticed up to a frame late.
    static let growCaptionsGone: TimeInterval = 0.25
    /// How far through the ride down onto a magnifying bar the current space's caption loses its pill. macOS fades
    /// the pill out as it rides, its opacity close to the share of the ride still to go, and draws none under the
    /// thumbnails: filmed on macOS 26.7, half of it was gone 0.117-0.134s after the pointer entered, as the ride
    /// passed halfway, and none was left by 0.217s. Labels never fade: theirs goes at once, halfway.
    static let ridePillGone: CGFloat = 0.5
    /// How far a label riding the grow onto a magnifying bar reaches past its look either side, as a share of its
    /// travel: macOS's ride starts up to 4ms sooner or later from one expansion to the next (filmed on macOS 26.7),
    /// which puts its captions up to 1.7% of the way across off the labels' and out past their plates on the longest.
    static let rideSpread: CGFloat = 0.02

    /// The Dock's bar under a swipe: it follows the fingers' progress as it comes, its own reports a few
    /// milliseconds behind, and once they lift it finishes as it reports, which the labels follow. No lag is measured.
    static let swipe = SwipeMotion(
        opening: SwipeMotion.Way(lag: 0, finish: nil), closing: SwipeMotion.Way(lag: 0, finish: nil))

    /// The Dock's motion, every one replayed.
    static let motion = BarMotion(
        open: .replay(open), close: .replay(close), closeExpanded: .replay(closeExpanded),
        clickClose: .replay(clickClose), choose: .replay(choose), reverse: .replay(reverse), shift: .replay(shift),
        grow: .replay(GrowMotion(
            thumbnails: .both(expand), captions: .both(growCaptions), captionsGone: growCaptionsGone,
            pillGone: ridePillGone, rideSpread: rideSpread)),
        add: .replay(add), remove: .replay(remove), makeRoom: .replay(makeRoom), zoom: .replay(zoom),
        dropSettle: .replay(dropSettle))
}
