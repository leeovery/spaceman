//
//  BarFeatures.swift
//  Spaceman
//
//  Which of the Mission Control labels' tracker's features are on, as its host has them or a test sets them.
//

import Foundation

struct BarFeatures: OptionSet {
    let rawValue: Int

    /// Following the Spaces Bar every display frame, from when Mission Control appears until it is gone, from the
    /// host's own reports, and learning which bars magnify as it goes. Without it the poll draws the bars at rest.
    static let perFrameTracking = BarFeatures(rawValue: 1 << 0)
    /// Following the trackpad's swipes that open and close Mission Control, and the clicks and drops in it.
    static let swipes = BarFeatures(rawValue: 1 << 1)
    /// Listening for the window server's Mission Control events, which time opens, reverses, added and removed
    /// desktops and drags, and slow the poll.
    static let windowServerEvents = BarFeatures(rawValue: 1 << 2)
    /// Labels drawn to match the native captions, from captures of the bar at rest, and magnifying bars' caption
    /// strips.
    static let nativeLook = BarFeatures(rawValue: 1 << 3)
    /// Reading what the screens show behind their bars while Mission Control is closed, for the native look.
    static let backgroundReads = BarFeatures(rawValue: 1 << 4)

    static let all: BarFeatures = [.perFrameTracking, .swipes, .windowServerEvents, .nativeLook, .backgroundReads]
}
