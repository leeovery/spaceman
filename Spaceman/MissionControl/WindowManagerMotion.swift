//
//  WindowManagerMotion.swift
//  Spaceman
//
//  How WindowManager moves its Spaces Bar on macOS 27, as far as the labels replay it.
//

import Foundation

/// WindowManager's Spaces Bar on macOS 27: no motion is replayed yet, so the labels follow the reader's end states.
/// Each step of the port that turns on a feature moving the bar answers its motion here, from film: B2 the closes,
/// measured in `tools/measure/notes/macos27-bar.md`, and B4 the grow at 15 desktops, whose captions move on their own
/// curves across and down, and jump 11pt up at its first frame.
enum WindowManagerMotion {

    static let motion = BarMotion()
}
