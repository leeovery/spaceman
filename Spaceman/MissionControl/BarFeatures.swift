//
//  BarFeatures.swift
//  Spaceman
//
//  Which of the Mission Control labels' tracker's features are on, as its host has them or a test sets them.
//

import Foundation

/// The tracker's features, as coarse for now as the Dock's machinery they share: each bit says what else it carries.
/// Every one needs `perFrameTracking`.
///
/// They are what keeps macOS 27 off the answers not yet measured there. WindowManager has per-frame tracking, the
/// window server's events and the swipes on, every motion of its bar answered, and only a feature off on it asks its
/// geometry or motion for an unmeasured answer; each other is switched on, one at a time, once it has been filmed on
/// 27, and its answers measured with it. They split as they are switched on, as the clicks split from the swipes. A
/// fail-safe answer that WindowManager's geometry gives, should one be asked all the same, is a last resort and not a
/// design.
struct BarFeatures: OptionSet {
    let rawValue: Int

    /// Following the Spaces Bar every display frame, from when Mission Control appears until it is gone, from the
    /// host's own reports; without it no label is drawn. Carries, for now, learning which bars magnify. Needs a reader
    /// of the host's bars and the host's check that it shows Mission Control.
    static let perFrameTracking = BarFeatures(rawValue: 1 << 0)
    /// Following the trackpad's swipes that open and close Mission Control, through the swipe tracker's event tap,
    /// which listens while this or `clicks` is on.
    static let swipes = BarFeatures(rawValue: 1 << 1)
    /// Seeing clicks and drags in Mission Control, through the swipe tracker's event tap: the closes and zooms clicks
    /// start, desktops added and removed by a click, and thumbnails dragged. Needs `windowServerEvents` for the clicks
    /// it confirms and the drags.
    static let clicks = BarFeatures(rawValue: 1 << 4)
    /// Listening for the window server's Mission Control events, the host's `events`. Carries, for now, the timing of
    /// opens, reverses, desktops added and removed and drags, and, with per-frame tracking and events that announce
    /// every open, the 1s safety-net poll in place of the 50ms one.
    static let windowServerEvents = BarFeatures(rawValue: 1 << 2)
    /// Labels drawn to match the native captions, from captures of the bar at rest, on the bars the host's look
    /// covers: every bar with `thumbnailLooks` on, the names row alone without it. Carries, for now, reading what the
    /// screens show behind their bars while Mission Control is closed, which nothing else needs. Needs Screen
    /// Recording.
    static let nativeLook = BarFeatures(rawValue: 1 << 3)
    /// The native look under thumbnails too, and on magnifying bars from their caption strips. Needs `nativeLook`.
    static let thumbnailLooks = BarFeatures(rawValue: 1 << 5)

    static let all: BarFeatures = [
        .perFrameTracking, .swipes, .clicks, .windowServerEvents, .nativeLook, .thumbnailLooks,
    ]

    /// Whether the swipe tracker's event tap is wanted: for swipes, clicks or both.
    var listensToTheTrackpad: Bool {
        !isDisjoint(with: [.swipes, .clicks])
    }
}
