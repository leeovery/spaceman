//
//  BarFeatures.swift
//  Spaceman
//
//  Which of the Mission Control labels' tracker's features are on, as its host has them or a test sets them.
//

import Foundation

/// The tracker's features, as coarse for now as the Dock's machinery they share: each bit says what else it carries.
/// They split as steps B to E of the macOS 27 port switch them on, one at a time, on WindowManager, each once it has
/// been filmed. Every one needs `perFrameTracking`.
struct BarFeatures: OptionSet {
    let rawValue: Int

    /// Following the Spaces Bar every display frame, from when Mission Control appears until it is gone, from the
    /// host's own reports; without it the poll draws the bars at rest. Carries, for now, learning which bars magnify.
    /// Needs a reader of the host's bars and the host's check that it shows Mission Control.
    static let perFrameTracking = BarFeatures(rawValue: 1 << 0)
    /// Following the trackpad's swipes that open and close Mission Control. Carries, for now, everything the swipe
    /// tracker's one event tap delivers: clicks, the closes they start, desktops added and removed, and drags.
    static let swipes = BarFeatures(rawValue: 1 << 1)
    /// Listening for the window server's Mission Control events. Carries, for now, the timing of opens, reverses,
    /// desktops added and removed and drags, and, with per-frame tracking, the 1s safety-net poll in place of the
    /// 50ms one.
    static let windowServerEvents = BarFeatures(rawValue: 1 << 2)
    /// Labels drawn to match the native captions, from captures of the bar at rest. Carries, for now, magnifying bars'
    /// caption strips, and reading what the screens show behind their bars while Mission Control is closed, which
    /// nothing else needs. Needs Screen Recording.
    static let nativeLook = BarFeatures(rawValue: 1 << 3)

    static let all: BarFeatures = [.perFrameTracking, .swipes, .windowServerEvents, .nativeLook]
}
