//
//  MissionControlLabels+Grow.swift
//  Spaceman
//
//  The pointer, followed each frame, and the bar of names it enters growing into thumbnails, which the Dock
//  reports only once well under way: when the labels' replay starts, where it takes them, and when it is over.
//

import AppKit

extension MissionControlLabels {

    /// How long a replayed growth waits for the host to report the thumbnails before giving up on it.
    static let growAnswerLimit: TimeInterval = 1.0

    /// Where the pointer is, each frame: global event monitors hear nothing while Mission Control is up.
    func followPointer(at time: TimeInterval) {
        let point = environment.axMouseLocation()
        guard point != pointer?.point else { return }
        if drag != nil, swipe.pressedAt != nil {
            dragMoved(to: point, at: time)
            pointer = (time, point)
        } else {
            pointerMoved(to: point, at: time)
        }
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
              let motion = environment.source.motion.grow?.timing
        else { return }
        pendingGrow = (time, bar, motion)
        record(String(format: "pointer into the bar at x %.0f", point.x), at: time)
    }

    /// Replays the bar growing if the pointer is still in the bar, from as early as `growStart` allows: where the
    /// host reports the thumbnails going, or failing that where an earlier expansion showed them, the hovered
    /// desktop's under the pointer, or all of them in the middle when the pointer is past the names. A grow whose
    /// start is hidden ends its hide as the replay draws the labels.
    func startGrowIfDue(_ pending: (time: TimeInterval, bar: BarLayout, motion: GrowMotion),
                        reading: BarReading, frameTime: TimeInterval) {
        let bar = pending.bar
        let reported = reading.layouts.first {
            $0.screen == bar.screen && environment.source.geometry.showsThumbnails($0)
        }
        let known = Self.knownLayout(of: bar.buttons.count, on: bar, in: expandedLayoutsByCount)
        // Thumbnails reported magnified count as magnifying before that is learned: replayed onto them, a grow hidden
        // at its start would show every label over pictures without captions.
        let magnifies = Self.growMagnifies(onto: reported, known: known, by: magnification)
            || pending.motion.hidden != nil && reported.map(magnification.showsMagnification) == true
        let start = Self.growStart(at: frameTime, frameDuration: clock.frameDuration, entered: pending.time,
                                   reported: reported != nil, known: known != nil, magnifies: magnifies,
                                   motion: pending.motion)
        guard start != .wait else { return }
        pendingGrow = nil
        guard start == .start, let point = pointer?.point, bar.frame.contains(point), restsForGrow(bar) else { return }
        if let hidden = pending.motion.hidden { hides.cut(to: pending.time + hidden.shown, on: bar.screen) }
        var to: BarLayout
        if let reported {
            to = reported.atRest()
        } else if let layout = known {
            // Where as many thumbnails went last time: the places, not the spaces, which may since have moved.
            let hovered = bar.buttons.firstIndex { $0.frame.minX <= point.x && point.x <= $0.frame.maxX }
            let dx = hovered.map { point.x - layout.buttons[$0].frame.midX } ?? 0
            to = layout.offsetBy(dx: dx).placing(
                bar, geometry: environment.source.geometry, labelHeight: environment.textMetrics.labelHeight)
        } else {
            return
        }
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
    static func growMagnifies(onto reported: BarLayout?, known: BarLayout?, by magnification: MagnificationPolicy)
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
    /// the screen at `frameTime`, the host having `reported` where the thumbnails go or an earlier expansion having
    /// shown it (`known`). Onto thumbnails known to magnify, two frames before macOS's captions start riding down,
    /// with the host's report, so the labels' move is on the screen before it starts: the first frame of a ride
    /// started later has been filmed reaching the screen a frame late, the captions already moving. Without the
    /// report, a frame later on what is known; with neither, the report is awaited until the thumbnails start
    /// growing. Onto any other bar, whose labels stay on the names until the thumbnails grow, the frame before they
    /// do: the ride's timing was fitted on magnifying bars only. The grow runs on `motion`. One whose start is hidden
    /// is replayed onto thumbnails the host has reported, and that don't magnify, alone: its hide starts at that
    /// report, and its ride onto magnifying ones is unfitted. Any other is left hidden whole.
    static func growStart(
        at frameTime: TimeInterval, frameDuration: TimeInterval, entered: TimeInterval, reported: Bool, known: Bool,
        magnifies: Bool, motion: GrowMotion
    ) -> GrowStart {
        let hidden = motion.hidden != nil
        guard magnifies else {
            guard frameTime + frameDuration >= entered + motion.thumbnails.delay else { return .wait }
            return reported || known && !hidden ? .start : .giveUp
        }
        if hidden { return .giveUp }
        let rides = entered + motion.captions.delay
        guard frameTime + 2 * frameDuration >= rides else { return .wait }
        if reported { return .start }
        guard frameTime + frameDuration >= rides else { return .wait }
        if known { return .start }
        return frameTime + frameDuration < entered + motion.thumbnails.delay ? .wait : .giveUp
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
