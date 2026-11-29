//
//  WindowManagerMotion.swift
//  Spaceman
//
//  How the labels answer WindowManager's motions of its Spaces Bar on macOS 27.
//

import Foundation

/// WindowManager's Spaces Bar on macOS 27: no motion is replayed or hidden yet. Its Accessibility leads the screen, so
/// a motion left to the reader would put labels over nothing, save its closes, whose end state is the bar gone. B1,
/// turning per-frame tracking on, answers every other motion here, from film, replaying, hiding or following each with
/// why: B2 replays the closes, measured in `tools/measure/notes/macos27-bar.md`; B4 the grow at 15 desktops, whose
/// captions move on their own curves across and down and jump 11pt up at its first frame, and the slide back to the
/// middle after the pointer leaves; B5 the open.
enum WindowManagerMotion {

    static let motion = BarMotion(close: .follow(closeFollowed), closeExpanded: .follow(closeFollowed))

    /// Why following WindowManager's report of a close is safe until B2 replays it.
    private static let closeFollowed = "the bar ends gone: the labels go as WindowManager reports it closed, 31-61ms "
        + "before it moves, so its captions show a moment uncovered and no label sits over nothing"
}
