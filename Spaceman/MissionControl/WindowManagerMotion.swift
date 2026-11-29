//
//  WindowManagerMotion.swift
//  Spaceman
//
//  How the labels answer WindowManager's motions of its Spaces Bar on macOS 27.
//

import Foundation

/// WindowManager's Spaces Bar on macOS 27, every motion answered for now without a replay. Its Accessibility leads the
/// screen, so a motion left to the reader would put labels over nothing, save those whose end state is the bar gone
/// or whose start the reader sees before the screen does. The rest are hidden, on spans from
/// `tools/measure/notes/macos27-bar.md`, until each is filmed well enough to replay.
enum WindowManagerMotion {

    /// Opening, hidden from the window server's event, or from the poll's start of tracking without it, and from the
    /// session's first reading of the bar, whichever ends later. The event comes within 5ms of Accessibility first
    /// reporting the bar (B0's probe), and the names row, sliding down from above the screen, is at rest 129ms after
    /// that, in r1's one `open -a` warm-up: unfilmed from the keyboard (B5).
    static let openSpan: TimeInterval = 0.135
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
        open: .hide(for: openSpan, "Accessibility reports the names row at rest 62-129ms before it lands"),
        close: .follow(closeFollowed), closeExpanded: .follow(closeFollowed),
        clickClose: .follow(clickFollowed), choose: .follow(clickFollowed),
        reverse: .follow("only a replayed close turns back, and every close is followed"),
        shift: .hide(for: shiftSpan, "Accessibility reports the thumbnails centred before they slide back"),
        grow: .hide(for: growSpan, "Accessibility reports the thumbnails in one step before the names move"),
        add: .hide(for: desktopsSpan, desktopsHidden), remove: .hide(for: desktopsSpan, desktopsHidden),
        makeRoom: .follow(dragFollowed), zoom: .follow(clickFollowed), dropSettle: .follow(dragFollowed))

    /// Why following WindowManager's report of a close is safe until its closes are replayed.
    private static let closeFollowed = "the bar ends gone: the labels go as WindowManager reports it closed, 31-61ms "
        + "before it moves, so its captions show a moment uncovered and no label sits over nothing"
    /// Why a click's close or zoom is followed: with the swipe tracker off nothing sees the click.
    private static let clickFollowed = "no click is seen without the swipe tracker: the labels stay until "
        + "WindowManager reports the bar closed, 60-76ms after the click and before the bar moves"
    /// Why a drag's motions are followed: with the swipe tracker off nothing sees one.
    private static let dragFollowed = "no drag is seen without the swipe tracker: the labels go where WindowManager "
        + "reports the thumbnails"
    /// Why a desktop added or removed is hidden.
    private static let desktopsHidden = "Accessibility reports the thumbnails' new places before they glide there"
}
