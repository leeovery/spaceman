//
//  WindowManagerMotion.swift
//  Spaceman
//
//  How the labels answer WindowManager's motions of its Spaces Bar on macOS 27.
//

import Foundation

/// WindowManager's Spaces Bar on macOS 27: no motion is replayed or hidden yet. Its Accessibility leads the screen, so
/// a motion left to the reader would put labels over nothing, save its closes, whose end state is the bar gone. Each
/// motion is answered here from film, as `BarFeatures` has it, before per-frame tracking is turned on.
enum WindowManagerMotion {

    static let motion = BarMotion(close: .follow(closeFollowed), closeExpanded: .follow(closeFollowed))

    /// Why following WindowManager's report of a close is safe until its closes are replayed.
    private static let closeFollowed = "the bar ends gone: the labels go as WindowManager reports it closed, 31-61ms "
        + "before it moves, so its captions show a moment uncovered and no label sits over nothing"
}
