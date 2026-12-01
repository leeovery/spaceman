//
//  Hides.swift
//  Spaceman
//
//  The motions of the bar the host hides, running: where the labels are drawn nowhere, and how a hide starts, meets
//  another, is held on by a replayed motion and ends.
//

import CoreGraphics
import Foundation

/// The motions the host hides, running: the labels on their screens are drawn nowhere, their windows kept in, while the
/// bar is still placed where the reader has it. A hide covers one screen, or every screen; hides of the same screen,
/// or of every screen, are one.
struct Hides {

    /// Labels drawn nowhere for a motion the host hides, on `screen`, or on every screen where nil: until `until`,
    /// and until a reading taken after `trigger` is in hand, the reader having caught up with the motion.
    struct Hide: Equatable {
        let screen: CGRect?
        var trigger: TimeInterval
        var until: TimeInterval

        /// Whether it blanks the frame reaching the screen at `time`, the latest reading having been taken at `read`.
        func isInForce(at time: TimeInterval, read: TimeInterval) -> Bool {
            time < until || read <= trigger
        }

        func covers(_ screen: CGRect) -> Bool {
            self.screen.map { $0 == screen } ?? true
        }
    }

    /// The hides running, in the order they started.
    private(set) var all: [Hide] = []

    var isEmpty: Bool {
        all.isEmpty
    }

    /// Hides the labels on `screen`, or on every screen, for `span` from `time`, where a motion's answer hides it; no
    /// span, no hide. A hide of the same screen already there carries on to whichever ends later, and waits for a
    /// reading taken after the later trigger.
    mutating func add(for span: TimeInterval?, from time: TimeInterval, on screen: CGRect?) {
        guard let span else { return }
        guard let index = all.firstIndex(where: { $0.screen == screen }) else {
            all.append(Hide(screen: screen, trigger: time, until: time + span))
            return
        }
        all[index].trigger = max(all[index].trigger, time)
        all[index].until = max(all[index].until, time + span)
    }

    /// Runs each hide of `screen`'s labels, its own and every screen's, or every hide where nil, on to `end`, as a
    /// replayed motion moving them starts: the labels it blanks were never drawn where that motion would take them
    /// from. Every hide listed blanked the last frame, the tracker pruning each as it ends.
    mutating func hold(until end: TimeInterval, on screen: CGRect?) {
        for index in all.indices where screen.map(all[index].covers) ?? true {
            all[index].until = max(all[index].until, end)
        }
    }

    /// Ends the hide of `screen`'s labels by `end`, where it would run on later, as a replay starts that draws them
    /// from then on: every screen's hide is left as it is. Another motion's hide of the screen merged into it is cut
    /// too: for the grow's replay, the only one that cuts, that would be a desktop added or removed, which needs
    /// thumbnails where the grow starts from names, so is taken not to happen.
    mutating func cut(to end: TimeInterval, on screen: CGRect) {
        for index in all.indices where all[index].screen == screen {
            all[index].until = min(all[index].until, end)
        }
    }

    /// Ends every hide that no longer blanks the frame reaching the screen at `time`, the latest reading having been
    /// taken at `read`.
    mutating func prune(at time: TimeInterval, read: TimeInterval) {
        all.removeAll { !$0.isInForce(at: time, read: read) }
    }

    /// Ends the hide of every screen, as a swipe the host has taken moves the bar up and down itself; a bar's own
    /// hides, of its sideways motions, stay.
    mutating func endAllScreen() {
        all.removeAll { $0.screen == nil }
    }

    /// Those of `screens` a hide covers, each once, in their order: their labels drawn nowhere, their windows kept in.
    func held(among screens: [CGRect]) -> [CGRect] {
        var held: [CGRect] = []
        for screen in screens where !held.contains(screen) && all.contains(where: { $0.covers(screen) }) {
            held.append(screen)
        }
        return held
    }
}
