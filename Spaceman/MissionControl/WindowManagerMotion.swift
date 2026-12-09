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
    /// spring, ω 24/s, fitted on 23 opens, from `open -a` and Ctrl+Up alike (section 8), rms 2.0pt. The bar first
    /// shows 31-62ms after the event and rests 298-329ms after it. Released 18ms after 1508, not the fit's 10, as the
    /// plates have 4.5pt to spare below the band and 7.5 above the captions: the labels ran ahead of the row in its
    /// first frames, a square below the band in 21 of the films' 360, and now in 2, rms 2.02pt. A close turned back,
    /// by the keyboard during a close or a swipe's finish, unfilmed, is taken to be this spring from where the close
    /// has the bar, once WindowManager reports the bar back in, timed from its event where one came after the close's.
    static let open = MotionTiming.spring(omega: 24, delay: 0.018)
    /// The names row closing, from WindowManager reporting the bar gone, or from its event where that came between the
    /// reading that had the bar and the one without: five closes, Escape and a click, pooled, travel 44pt, rms 1.35pt
    /// (section 4). 1508 is that report on the window server's clock, within 2ms of it.
    static let close = MotionTiming(delay: 0.019, duration: 0.261, curve: CubicBezier(0.251, 0.010, 0.238, 1.025))
    /// That close as labels in the spaces' colours replay it: 20ms later, ending as it does. WindowManager starts a
    /// key's or a click's close up to 93ms late, or holds the row and then jumps it onto the curve, and nothing the
    /// app can see without Screen Recording says which (2026-12-03). Replayed on 24 such closes, logged and filmed,
    /// the later start cuts the labels' lead on the row for some trail: rms 10.28 to 9.99pt on clicks, 8.84 to 8.04 on
    /// keys. The native look keeps `close`: its plates would trade the native captions' ink showing for frames
    /// squared off below the band, about one for one.
    static let closeInColours = MotionTiming(delay: 0.039, duration: 0.241, curve: close.curve)
    /// A key's or a click's close of the names row in either look, held at rest from its event (1508) until
    /// WindowManager's main thread starts the row's per-frame work: its first burst of 0.8-5ms of CPU begun after the
    /// event, over once the thread has rested 5ms, sampled every millisecond; with none, until 100ms after the event.
    /// Then on `close`'s curve from 5ms after the event (section 7, close3). In close3's 9 closes (4 keys, 3 of them
    /// stalls, and 5 clicks) that burst began within 2ms of the row's first moved frame in 5 and a frame before it in
    /// 3; in the ninth, a stall, the thread stayed busy and the row moved 92ms in, a frame before the cap lets it go.
    /// Once moving, the row sits on the curve begun 5-19ms after the event, stalls and all, so the labels join it
    /// there: from the burst, they would trail the stalls by 49-67ms of curve. The burst comes with the row's first
    /// frame, not before it, so the labels show the row moving from their next frame or the one after. On close3 no
    /// frame leads the row by more than 0.9pt, where `close` from the event led the stalls by up to 13.4pt; 12 frames,
    /// the first one or two of each close but one, trail it by more than 7.5pt, by up to 27.7pt at the stalls' jumps,
    /// against 16 frames and 10.8pt on `close` and 43 and 16.7pt on `closeInColours`. Rms 6.95pt, against 5.96 and
    /// 9.50.
    static let watchedClose = WatchedClose(
        rule: CloseStartRule(least: 0.0008, most: 0.005, quiet: 0.005, period: 0.001, cap: 0.1),
        close: MotionTiming(delay: 0.005, duration: close.duration, curve: close.curve))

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
    /// 44pt travel, shown 65ms after the event opening and 60ms after it closing (the captions' fits). Once they lift,
    /// it finishes the way it was going on a critically damped spring from where it shows then: `openFinish` and
    /// `closeFinish`. Those times count from when film27's tap got each event; Spaceman times the fingers by the
    /// event's own timestamp, 6-8ms sooner, so `eventLead` more on the lags and on the release.
    /// A close let go slower than 0.5 bar heights a second springs back open: in lee-clip-1400's motion.log the 10
    /// closes let go at 0-0.44/s stayed open and 5 of 6 at 0.57-2.35/s closed, as all 15 filmed at 1.03-4.27/s did.
    /// Its spring back is unfilmed, so taken to be the open's finish. One let go past halfway is taken to close however
    /// slowly, and a slow open to finish, both unfilmed.
    static let swipe = SwipeMotion(
        opening: SwipeMotion.Way(lag: 0.065 + eventLead, finish: openFinish),
        closing: SwipeMotion.Way(
            lag: 0.060 + eventLead, finish: closeFinish,
            springBack: SwipeSpringBack(speed: 0.5, reach: 0.5, timing: openFinish.spring), hold: closeHold))
    /// An opening swipe's finish, and a closing one's spring back: ω 25/s from the lift, fast opens running stiff or
    /// not by no measure of their speed. It and the opening's lag are fitted to the six watch films' 41 swipe opens and
    /// the owner's 61 in 2026-12-03's two logs (section 7). In the row's first 200ms on the screen it is 65ms behind
    /// the fingers, not the 44 once fitted, which had the labels about 1pt ahead of it. As after a close's lift,
    /// WindowManager holds the row for 1-3 refreshes, then jumps, and no hold can be replayed; the longer lag starts
    /// the finish from further up. Against a 44ms lag and ω 24.25/s, frames with a square below the band fall from 62
    /// to 30 of the films' 1022 and 13 to 11 of the logs' 781, the worst from 16.3 to 14.6pt and 19.4 to 18.4; rms from
    /// 2.52 to 2.42pt and 1.90 to 1.84; frames with a caption's ink below the plate rise from 13 to 27, and stay at 5.
    static let openFinish = SwipeFinish(omega: 25, delay: eventLead)
    /// A closing swipe's finish, fitted to the owner's 41 tracked swipe closes on the screen watch (2026-12-03's two
    /// logs) and the six watch films' 22 together (section 7). WindowManager holds the row for 1-3 refreshes from about
    /// 10ms after the lift, then jumps ahead of a spring released at the lift, by up to 19pt after a flick. No hold can
    /// be replayed, as its length and start vary by a refresh either way, so the spring is released 8ms later than
    /// filmed, at ω 26/s, quicker once under way; 3/s stiffer for each bar height a second the fingers lift faster than
    /// 3, up to ω 40/s at 7.67/s, just past the fastest flick logged; and from no less than 0.4 of the fingers' way, as
    /// WindowManager shows 0.36-0.5 of it at the lift of a flick that the lag leaves the trail short of. Against ω 24
    /// from the lift, the finishes' rms falls from 4.56 to 4.10pt on the logs' 201 frames and from 2.84 to 2.69 on the
    /// films' 161, and their worst trail from 19.1 to 14.5 and 4.8 to 3.9.
    static let closeFinish = SwipeFinish(
        omega: 26, delay: eventLead + 0.008, stiffening: 3, stiffensPast: 3, stiffest: 40, leastStart: 0.4)
    /// A closing swipe WindowManager never took, its row held at rest while the fingers moved and its Accessibility
    /// reporting the bar there, as 2 of the owner's sighted closes of 2026-12-03 and 2-3 more that day: its close
    /// starts 22-36ms after the lift by the fingers' own times, announced within 14ms of that start and again 80-136ms
    /// after it, 103-174ms after the lift; the row moves 43-70ms after the second event, jumping 36pt in a refresh in
    /// one, on a 230ms curve in the other. Held and replayed from the second event, the labels lead the row past the
    /// plates' 7.5pt in no frame, where the keyboard close from the start did in 17, by as much as 40.8pt; they trail
    /// the jump, by 34.1pt, in its 2 frames. Swipes it took and then held, 6 of the 47 logged, are left as they are:
    /// their second event comes with the finish most of the way off, and holding then gains little.
    static let closeHold = SwipeHold(untakenReach: 0.06, eventGap: 0.05, latest: 0.18)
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
