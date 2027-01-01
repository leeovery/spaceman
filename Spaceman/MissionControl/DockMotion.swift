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
        reverse: .replay(reverse), shift: .replay(shift),
        grow: .replay(GrowMotion(
            thumbnails: .both(expand), captions: .both(growCaptions), captionsGone: growCaptionsGone,
            pillGone: ridePillGone, rideSpread: rideSpread)),
        add: .follow("its glide is not replayed"), remove: .follow("its glide is not replayed"))
}
