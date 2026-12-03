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
/// close turned back on the open's spring, the grow from its tail, its start hidden, the thumbnails' slide back to the
/// middle, and the swipe followed on its measured lag and finish; the rest are hidden, on spans from film, until each
/// is filmed well enough to replay.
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

    /// The names growing into thumbnails, timed from the pointer reaching the names, its start hidden. At 15 the labels
    /// ride the rest of the way with the captions, on their fits (section 2, three grows pooled), from the captions'
    /// jump. At 16 the names cut out and the hovered caption's ride is unfitted, so the grow is hidden whole, for less
    /// time than where the pointer's entry isn't known, and the parts of a ride onto a magnifying bar go unused.
    static let grow = GrowMotion(
        thumbnails: .perAxis(x: growAcross, y: growDown), captions: .perAxis(x: growAcross, y: growDown),
        captionsGone: 0, pillGone: 0, rideSpread: 0, jump: growJump,
        hidden: GrowHide(shown: growShown, span: growSpan, magnifyingSpan: growMagnifyingSpan))
    /// The captions' left edge across, from rest: rms 0.60pt, worst 2.78, on 924 of 1189 samples.
    static let growAcross = MotionTiming(
        delay: 0.105, duration: 0.544, curve: CubicBezier(0.160, 1.089, 0.493, 0.980))
    /// The top of the captions' ink down, from 4.5 to 116: rms 0.48pt, worst 1.84, on 986 of 1145 samples.
    static let growDown = MotionTiming(
        delay: 0.105, duration: 0.628, curve: CubicBezier(0.143, 1.033, 0.301, 0.992))
    /// How far up the captions jump in the grow's first frame, 41-55ms after the pointer, from 15.5 to 4.5, before
    /// they ride down from there.
    static let growJump: CGFloat = 11
    /// How long after the pointer enters the names the grow is hidden: in the owner's grows WindowManager starts the
    /// ride late and stalls it for up to 80ms, so its first 400ms can't be replayed; from 420ms the fits cover 99.1% of
    /// the captions' frames (437 of 441, thumbs1).
    static let growShown: TimeInterval = 0.42
    /// The grow hidden whole from the reading that shows the thumbnails of a bar that doesn't magnify, or that first
    /// shows one already grown, the pointer in the names' band as Mission Control opened. Accessibility switches
    /// 27-41ms after the pointer enters, and at 15 the captions settle 650-700ms after it: 670ms after the switch.
    static let growSpan: TimeInterval = 0.67
    /// A magnifying bar's grow hidden whole from the reading that shows its thumbnails. At 16 Accessibility switches
    /// 27-41ms after the pointer enters; the pictures' bottom edge settles 152 + 243 = 395ms after it, the strip's
    /// ends, on overshooting curves, 153 + 334 to 154 + 336ms, about 490ms, and the band 53 + 472 = 525ms. With
    /// WindowManager's late start and stalls of up to 80ms (`growShown`), every picture is in its place by about 570ms
    /// after the pointer: about 540ms after the switch.
    static let growMagnifyingSpan: TimeInterval = 0.55
    /// 15's thumbnails sliding back to the middle once the pointer leaves an off-centre row, from the reading that
    /// shows them centred (section 5). Accessibility reports it 23ms after the pointer leaves the band, and the first
    /// picture moves 58ms after it, over 631ms, rms 0.44pt and worst 2.5 on 60 of 73 samples: 35ms after Accessibility.
    /// Fitted on one slide; timed from the pointer leaving, it fits thumbs1's two big slides, of 258 and 417pt, within
    /// 13.7pt, mostly under 7, against about 11.5pt of plate margin.
    static let shift = MotionTiming(delay: 0.035, duration: 0.631, curve: CubicBezier(0.358, 0.967, 0.159, 0.994))
    /// A desktop added or removed, hidden from the reading that shows it: unfilmed on 27 (E), so a guess, the Dock's
    /// longest such glide, its add's second.
    static let desktopsSpan: TimeInterval = 1

    static let motion = BarMotion(
        open: .replay(open), close: .replay(close), closeExpanded: .follow(closeExpandedFollowed),
        clickClose: .follow(clickFollowed), choose: .follow(clickFollowed),
        reverse: .replay(open),
        shift: .replay(shift),
        grow: .replay(grow),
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
