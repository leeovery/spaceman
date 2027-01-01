//
//  MissionControlLabels+Grow.swift
//  Spaceman
//
//  The pointer, followed each frame, and the bar of names it enters growing into thumbnails: when the labels' replay
//  starts, where it takes them, and when it is over.
//

import AppKit

extension MissionControlLabels {

    /// How long a replayed growth waits for the host to report the thumbnails before giving up on it.
    static let growAnswerLimit: TimeInterval = 1.0

    /// Where the pointer is, each frame: global event monitors hear nothing while Mission Control is up.
    func followPointer(at time: TimeInterval) {
        let point = environment.axMouseLocation()
        guard point != pointer?.point else { return }
        pointerMoved(to: point, at: time)
    }

    /// How far from rest, in points, the screen may show a bar whose names the pointer enters for the grow to be
    /// timed as from rest (section 2): an open's spring is that close from about 275ms of its 395ms.
    static let growRestSlack: CGFloat = 0.5

    /// Whether the screen shows `bar` at rest, for its grow to start or run: no slide replayed, or an open's within
    /// `growRestSlack` of rest, in its settled tail. A grow entered earlier in the open is unfitted, Accessibility
    /// switching 184-195ms after the pointer there (section 2), and is left hidden whole.
    func restsForGrow(_ bar: BarLayout) -> Bool {
        guard let slide else { return true }
        let travel = environment.source.geometry.travel(ofBar: bar.frame)
        return slide.to < slide.from && retraction * travel <= Self.growRestSlack
    }

    /// The pointer entering a bar of names at rest: the host grows it into thumbnails a moment later, replayed from
    /// now where the host's grow is replayed. A hidden grow is hidden from the reading that shows it (`take`).
    private func pointerMoved(to point: CGPoint, at time: TimeInterval) {
        guard isTracking else { return }
        let wasIn = pointer.map { last in restingLayouts.contains { $0.frame.contains(last.point) } } ?? true
        pointer = (time, point)
        guard !wasIn, grow == nil, pendingGrow == nil, retraction <= Self.restSlack, swipe.state == .idle,
              let bar = restingLayouts.first(where: { $0.frame.contains(point) }), restsForGrow(bar),
              !environment.source.geometry.showsThumbnails(bar),
              let motion = environment.source.motion.grow.timing
        else { return }
        pendingGrow = (time, bar, motion)
        record(String(format: "pointer into the bar at x %.0f", point.x), at: time)
    }

    /// Replays the bar growing if the pointer is still in the bar, once `growStart` has it start: to where the host
    /// reports the thumbnails going. Its start's hide ends as the replay draws the labels.
    func startGrowIfDue(_ pending: (time: TimeInterval, bar: BarLayout, motion: GrowMotion),
                        reading: BarReading, frameTime: TimeInterval) {
        let bar = pending.bar
        let reported = reading.layouts.first {
            $0.screen == bar.screen && environment.source.geometry.showsThumbnails($0)
        }
        let known = Self.knownLayout(of: bar.buttons.count, on: bar, in: expandedLayoutsByCount)
        // Thumbnails reported magnified count as magnifying before that is learned: replayed onto them, a grow would
        // show every label over pictures without captions.
        let magnifies = Self.growMagnifies(onto: reported, known: known, by: magnification)
            || reported.map(magnification.showsMagnification) == true
        let start = Self.growStart(at: frameTime, frameDuration: clock.frameDuration, entered: pending.time,
                                   reported: reported != nil, magnifies: magnifies, motion: pending.motion)
        guard start != .wait else { return }
        pendingGrow = nil
        guard start == .start, let reported, let point = pointer?.point, bar.frame.contains(point), restsForGrow(bar)
        else { return }
        hides.cut(to: pending.time + pending.motion.hidden.shown, on: bar.screen)
        var to = reported.atRest()
        // The names as they are now.
        to.captions = to.captions.map { caption in
            guard var now = bar.captions.first(where: { $0.spaceID == caption.spaceID }) else { return caption }
            now.centre = caption.centre
            now.maxWidth = caption.maxWidth
            now.index = caption.index
            return now
        }
        grow = (bar.screen, pending.time, bar, to, pending.motion)
        record("grow", at: pending.time + pending.motion.thumbnails.delay)
    }

    /// Whether a bar of names grows into thumbnails known to magnify, by `magnification`, whatever the labels' style:
    /// as the host has `reported` them, or failing that as an earlier expansion laid them out (`known`).
    static func growMagnifies(onto reported: BarLayout?, known: BarLayout?, by magnification: BarMagnification)
        -> Bool {
        (reported ?? known).map(magnification.magnifies) ?? false
    }

    /// Where `count` thumbnails went when the host last laid them out on `bar`'s display, of `layouts`
    /// (`expandedLayoutsByCount`): only while its screen is where it was then, their frames being on it.
    static func knownLayout(of count: Int, on bar: BarLayout, in layouts: [BarKey.Layout: BarLayout]) -> BarLayout? {
        layouts[BarKey.Layout(display: bar.displayID, count: count)].flatMap { $0.screen == bar.screen ? $0 : nil }
    }

    enum GrowStart { case wait, start, giveUp }

    /// Whether to start replaying the grow of a bar of names the pointer entered at `entered`, in the frame reaching
    /// the screen at `frameTime`, the host having `reported` where the thumbnails go or not. The grow runs on `motion`,
    /// its start hidden from that report, so it is replayed only onto thumbnails reported, from the frame before they
    /// start growing. Its ride onto thumbnails that magnify is unfitted: that one is left hidden whole, as is any other
    /// it gives up on.
    static func growStart(
        at frameTime: TimeInterval, frameDuration: TimeInterval, entered: TimeInterval, reported: Bool,
        magnifies: Bool, motion: GrowMotion
    ) -> GrowStart {
        if magnifies { return .giveUp }
        guard frameTime + frameDuration >= entered + motion.thumbnails.delay else { return .wait }
        return reported ? .start : .giveUp
    }

    /// A replayed growth is over once it has run and the host reports the thumbnails, or once the
    /// host has taken too long to.
    func growIsOver(
        _ running: (screen: CGRect, reference: TimeInterval, from: BarLayout, to: BarLayout, motion: GrowMotion),
        reading: BarReading, frameTime: TimeInterval
    ) -> Bool {
        let reported = reading.layouts.contains {
            $0.screen == running.screen && environment.source.geometry.showsThumbnails($0)
        }
        if reported, frameTime >= running.motion.thumbnails.end(from: running.reference) { return true }
        return frameTime >= running.reference + Self.growAnswerLimit
    }
}
