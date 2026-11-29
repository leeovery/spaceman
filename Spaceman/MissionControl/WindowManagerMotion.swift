//
//  WindowManagerMotion.swift
//  Spaceman
//
//  How WindowManager moves its Spaces Bar on macOS 27, as far as the labels replay it.
//

import Foundation

/// WindowManager's Spaces Bar on macOS 27: no motion is replayed yet. Its Accessibility leads the screen, so a motion
/// left to the reader would put labels over nothing, save its closes, whose end state is the bar gone. Each step of
/// the port that turns on a feature moving the bar answers its motion here, from film: B2 the closes, measured in
/// `tools/measure/notes/macos27-bar.md`; B4 the grow at 15 desktops, whose captions move on their own curves across
/// and down and jump 11pt up at its first frame, and the slide back to the middle after the pointer leaves; B5 the
/// open.
enum WindowManagerMotion {

    static let motion = BarMotion(followed: [
        .close: closeFollowed,
        .closeExpanded: closeFollowed,
    ])

    /// Why following WindowManager's report of a close is safe until B2 replays it.
    private static let closeFollowed = "the bar ends gone: the labels go as WindowManager reports it closed, 31-61ms "
        + "before it moves, so its captions show a moment uncovered and no label sits over nothing"
}
