//
//  WindowManagerMotion.swift
//  Spaceman
//
//  How the labels answer WindowManager's motions of its Spaces Bar on macOS 27.
//

import Foundation

/// WindowManager's Spaces Bar on macOS 27, each motion answered from `tools/measure/notes/macos27-bar.md`. Its
/// Accessibility leads the screen, jumping to each motion's end as it starts, so a motion left to the reader puts
/// labels over nothing, save those whose end state is the bar gone. The open and the names row's close are replayed, a
/// close turned back on the open's spring, and the swipe followed on its measured lag and finish; the rest are hidden,
/// on spans from film, until each is filmed well enough to replay.
enum WindowManagerMotion {

    /// Opening, from the window server's event: the bar drops from 44pt above the screen's top on a critically damped
    /// spring, ω 24/s, released 10ms after 1508, fitted on 23 opens, from `open -a` and Ctrl+Up alike (section 8),
    /// rms 2.0pt. The bar first shows 31-62ms after the event and rests 298-329ms after it. A close turned back, by
    /// the keyboard during a close or a swipe's finish, unfilmed, is taken to be this spring from where the close has
    /// the bar, once WindowManager reports the bar back in, timed from its event where one came after the close's own.
    static let open = MotionTiming.spring(omega: 24, delay: 0.010)
    /// The names row closing, from WindowManager reporting the bar gone, or from its event where that came between the
    /// reading that had the bar and the one without: five closes, Escape and a click, pooled, travel 44pt, rms 1.35pt
    /// (section 4). 1508 is that report on the window server's clock, within 2ms of it.
    static let close = MotionTiming(delay: 0.019, duration: 0.261, curve: CubicBezier(0.251, 0.010, 0.238, 1.025))

    /// The names row closing by itself from rest, as WindowManager closes one it left at rest under the fingers, once
    /// the screen shows it begin: section 4's close as a critically damped spring, ω 24.75/s, released at rest, which
    /// section 7 fits to the six untracked closes, each from its own release, at rms 0.12-2.24pt. `close`'s Bézier
    /// starts slower, so a close found already moving, backdated on it, ran far ahead of the screen.
    static let closeFromRest = MotionTiming.spring(omega: 24.75, delay: 0)

    /// The names growing into thumbnails, hidden from the reading that shows the thumbnails, or that first shows a
    /// bar already grown, the pointer in the names' band as Mission Control opened. Accessibility switches 27-41ms
    /// after the pointer enters; at 15 the captions settle 650-700ms after the pointer, at 16 the band about 525ms
    /// after, so about 670ms after the switch covers both.
    static let growSpan: TimeInterval = 0.67
    /// 15's thumbnails sliding back to the middle once the pointer leaves an off-centre row, hidden from the reading
    /// that shows them centred. Accessibility reports it 23ms after the pointer leaves, and the film settles about
    /// 690ms after (58ms + 631ms): about 670ms after Accessibility. One slide filmed.
    static let shiftSpan: TimeInterval = 0.67
    /// A desktop added or removed, hidden from the reading that shows it: unfilmed on 27 (E), so a guess, the Dock's
    /// longest such glide, its add's second.
    static let desktopsSpan: TimeInterval = 1

    static let motion = BarMotion(
        open: .replay(open), close: .replay(close), closeExpanded: .follow(closeExpandedFollowed),
        clickClose: .follow(clickFollowed), choose: .follow(clickFollowed),
        reverse: .replay(open),
        shift: .hide(for: shiftSpan, "Accessibility reports the thumbnails centred before they slide back"),
        grow: .hide(for: growSpan, "Accessibility reports the thumbnails in one step before the names move"),
        add: .hide(for: desktopsSpan, desktopsHidden), remove: .hide(for: desktopsSpan, desktopsHidden),
        makeRoom: .follow(dragFollowed), zoom: .follow(clickFollowed), dropSettle: .follow(dragFollowed))

    /// The trackpad's swipes (section 7). Fingers down, the names row's offset from rest is the progress times its
    /// 44pt travel, shown 44ms after the event opening and 60ms after it closing (the captions' fits). Once they lift,
    /// it finishes the way it was going on a critically damped spring from where it shows then, released at the lift,
    /// whatever the distance left or the fingers' speed: opening, ω 24.25/s, rms 2.71pt over the three films' 17
    /// opens, whose fast ones run stiff or not by no measure of their speed; closing, ω 24/s, fitted on the 9 closes
    /// WindowManager tracked (rms 1.77pt). Those times count from when film27's tap got each event; Spaceman times the
    /// fingers by the event's own timestamp, 6-8ms sooner, so `eventLead` more on the lags and on the release.
    /// A close let go slower than 0.5 bar heights a second springs back open: in lee-clip-1400's motion.log the 10
    /// closes let go at 0-0.44/s stayed open and 5 of 6 at 0.57-2.35/s closed, as all 15 filmed at 1.03-4.27/s did.
    /// Its spring back is unfilmed, so taken to be the open's finish. One let go past halfway is taken to close however
    /// slowly, and a slow open to finish, both unfilmed.
    static let swipe = SwipeMotion(
        opening: SwipeMotion.Way(lag: 0.044 + eventLead, finish: openFinish),
        closing: SwipeMotion.Way(
            lag: 0.060 + eventLead, finish: .spring(omega: 24, delay: eventLead),
            springBack: SwipeSpringBack(speed: 0.5, reach: 0.5, timing: openFinish)))
    /// An opening swipe's finish, and a closing one's spring back.
    static let openFinish = MotionTiming.spring(omega: 24.25, delay: eventLead)
    /// How much sooner a trackpad event's own timestamp is than film27's tap getting it: the labels fit their model
    /// 6-8ms early on b2-watch1's swipes.
    static let eventLead: TimeInterval = 0.007

    /// Why the thumbnails' close is followed until B2b films it at full length.
    private static let closeExpandedFollowed = "the thumbnails leave the film under the menu bar within 6 frames, so "
        + "no curve fits them: the labels go as WindowManager reports the bar closed, 31-61ms before it moves, its "
        + "captions showing a moment uncovered and no label over nothing"
    /// Why a click's close or zoom is followed: clicks aren't seen until they are filmed.
    private static let clickFollowed = "clicks are off until filmed: the labels stay until WindowManager reports the "
        + "bar closed, 60-76ms after the click and before the bar moves"
    /// Why a drag's motions are followed: drags aren't seen until they are filmed.
    private static let dragFollowed = "drags are off until filmed: the labels go where WindowManager reports the "
        + "thumbnails"
    /// Why a desktop added or removed is hidden.
    private static let desktopsHidden = "Accessibility reports the thumbnails' new places before they glide there"
}
