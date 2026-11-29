//
//  MissionControlLabels+Placement.swift
//  Spaceman
//
//  Where the labels go each frame: with the fingers while a swipe moves the bar, with the host's reports
//  once they lift, or on a replayed slide the host reports only the end of, as Mission Control opens and closes.
//

import AppKit

extension MissionControlLabels {

    /// For this long after the fingers lift, the labels do not move back against the swipe while
    /// the Dock's reports, a few milliseconds behind the trackpad, catch up.
    static let handOffWindow: TimeInterval = 0.06

    /// How long after the fingers lift to keep waiting for the host to report the bar.
    private static let releaseGrace: TimeInterval = 0.4

    /// How long to wait for the host to report a bar once Mission Control has appeared.
    private static let appearGrace: TimeInterval = 0.3

    /// How long after a replayed open ends to hold the labels in place for the host's first answer.
    private static let openAnswerLimit: TimeInterval = 0.3

    /// Where the labels go on a frame.
    enum Placement {
        case at(CGFloat)
        /// Replaying a slide on the host's timing, which the render server runs.
        case slide(TimedSlide)
        /// Nowhere for now, while tracking carries on.
        case hidden
        /// Mission Control has gone.
        case gone
    }

    /// About when the host made the change its latest reading shows: between that answer and the one before.
    private var readingChangedAt: TimeInterval {
        previousReadingTime > 0 ? (previousReadingTime + latestReadingTime) / 2 : latestReadingTime
    }

    /// Whether the host is moving the bar with the current swipe, the reader having the bar's retraction at
    /// `reported`. The Dock doesn't with some: pulling down after pushing the open Mission Control up arrives as a
    /// fresh closing swipe, which it ignores.
    /// Closing shows within a point of travel. Opening shows once the host reports the bar: for the
    /// first 140-300ms of an opening swipe the Dock is busy setting Mission Control up, and the bar on
    /// screen doesn't follow the fingers, so neither do the labels.
    func hostTookSwipe(reported: CGFloat?) -> Bool {
        swipe.gestureStart < 0.5 ? (reported ?? 0) > 0.001 : reported != nil
    }

    func placement(
        reading: BarReading, reported: CGFloat?, now: TimeInterval, frameTime: TimeInterval
    ) -> Placement {
        let confirmed = swipe.gesture == confirmedGesture
        switch swipe.state {
        case .swiping(let swipeRetraction):
            // The swipe moves the bar, not a replayed open.
            slide = nil
            if confirmed {
                // Fingers down: the trackpad's progress is finer and more frequent than the host's.
                return .at(swipeRetraction)
            }
            return swipe.gestureStart < 0.5 ? .at(reported ?? retraction) : .hidden
        case .released where !confirmed:
            // The host never acted on this swipe: carry on as before it.
            swipe.settle()
            return restingPlacement(reading: reading, reported: reported, now: now, frameTime: frameTime)
        case let .released(time, released, direction, _):
            return releasedPlacement(
                SwipeRelease(time: time, retraction: released, direction: direction),
                reading: reading, reported: reported, now: now, frameTime: frameTime)
        case .idle:
            return restingPlacement(reading: reading, reported: reported, now: now, frameTime: frameTime)
        }
    }

    private struct SwipeRelease {
        let time: TimeInterval
        let retraction: CGFloat
        let direction: CGFloat
    }

    /// Once the fingers lift, the host finishes the swipe, and the Dock reports the bar as it goes, within about
    /// a frame of the bar on screen: follow its reports.
    private func releasedPlacement(
        _ release: SwipeRelease, reading: BarReading, reported: CGFloat?, now: TimeInterval,
        frameTime: TimeInterval
    ) -> Placement {
        if now - release.time < Self.handOffWindow {
            return .at(reported.map {
                Self.handOff(reportedRetraction: $0, released: release.retraction, direction: release.direction)
            } ?? release.retraction)
        }
        if let reported {
            swipe.settle()
            return .at(reported)
        }
        // Still waiting for the host's report: hidden, as the bar may already be elsewhere.
        if now - release.time < Self.releaseGrace { return .hidden }
        swipe.settle()
        return restingPlacement(reading: reading, reported: reported, now: now, frameTime: frameTime)
    }

    /// No fingers on the trackpad: replay a slide the host reports only the end of, or follow its reports.
    private func restingPlacement(
        reading: BarReading, reported: CGFloat?, now: TimeInterval, frameTime: TimeInterval
    ) -> Placement {
        if let timed = slide,
           let placement = timedPlacement(timed, reading: reading, reported: reported, frameTime: frameTime) {
            return placement
        }
        if let reported {
            // A close from the keyboard or a click: the Dock reports the bar fully up at once.
            if retraction <= Self.restSlack, reported >= 0.9 {
                return startClose(reference: readingChangedAt) ?? .at(reported)
            }
            return .at(reported)
        }
        // Before the reader's first answer, or while Mission Control is still appearing, keep waiting.
        if reading.time == 0 || now - trackingStarted < Self.appearGrace { return .hidden }
        // The bar has gone. From rest, a close is starting: Ctrl+Up drops Mission Control from the
        // Dock's Accessibility as the bar starts up. From off the screen, one has ended.
        if sawBar, retraction <= Self.restSlack, !restingLayouts.isEmpty {
            return startClose(reference: readingChangedAt) ?? .gone
        }
        return .gone
    }

    /// Where a replayed slide puts the labels, or nil once it is over and the host has the bar.
    private func timedPlacement(
        _ timed: TimedSlide, reading: BarReading, reported: CGFloat?, frameTime: TimeInterval
    ) -> Placement? {
        let closing = timed.to > timed.from
        // The Dock answers an open only once the bar is in, so an answer with no bar means it wasn't
        // Mission Control, such as App Exposé, which the window server announces the same way.
        if !closing, reading.time > timed.reference, reported == nil, reading.layouts.isEmpty {
            slide = nil
            record("not Mission Control")
            return .gone
        }
        if !timed.isFinished(at: frameTime) {
            // A close turned back: the Dock reports the bar coming back in.
            if closing, timed.turnsBack, let reported, reported <= Self.restSlack,
               reading.time > timed.reference {
                turnBack(timed, at: readingChangedAt)
                return slide.map(Placement.slide) ?? .at(reported)
            }
            return .slide(timed)
        }
        if closing {
            slide = nil
            return .gone
        }
        // Open. The Dock answers about when the bar lands: hold the labels in place until it does.
        if reported != nil {
            slide = nil
            return nil
        }
        if frameTime < timed.timing.end(from: timed.reference) + Self.openAnswerLimit { return .at(timed.to) }
        slide = nil
        return .gone
    }

    /// Starts replaying the close the host has just begun, timed from `reference`; nil when its close isn't replayed.
    private func startClose(reference: TimeInterval) -> Placement? {
        let expanded = restingLayouts.first.map(environment.source.geometry.showsThumbnails) ?? false
        let motion = environment.source.motion
        guard let timing = (expanded ? motion.closeExpanded : motion.close)?.timing else { return nil }
        let close = TimedSlide(timing: timing, reference: reference, from: retraction, to: 1)
        slide = close
        record(expanded ? "close expanded" : "close", at: reference)
        noteWindowsOverBars(at: "closing")
        return .slide(close)
    }

    /// Turns the replayed close `timed` back at `time`, as the host answers the reverse: replayed from where the close
    /// has the labels, hidden, or followed.
    func turnBack(_ timed: TimedSlide, at time: TimeInterval) {
        let answer = environment.source.motion.reverse
        slide = answer?.timing.map {
            TimedSlide(timing: $0, reference: time, from: timed.retraction(at: time), to: 0)
        }
        hide(for: answer?.span, from: time, on: nil)
        record(Self.noted("reverse", answer), at: time)
    }

    /// Labels drawn nowhere for a motion the host hides, on `screen`, or on every screen where nil: until `until`,
    /// and until a reading taken after `trigger` is in hand, the reader having caught up with the motion.
    struct Hide {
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

    /// Hides the labels on `screen`, or on every screen, for `span` from `time`, where a motion's answer hides it: a
    /// hide already there carries on to whichever ends later, and waits for a reading taken after the later trigger.
    func hide(for span: TimeInterval?, from time: TimeInterval, on screen: CGRect?) {
        guard let span else { return }
        guard let index = hides.firstIndex(where: { $0.screen == screen }) else {
            hides.append(Hide(screen: screen, trigger: time, until: time + span))
            return
        }
        hides[index].trigger = max(hides[index].trigger, time)
        hides[index].until = max(hides[index].until, time + span)
    }

    /// Runs each hide of `screen`'s labels, or every hide where nil, on to `end`, as a replayed motion moving them
    /// starts: the labels it blanks were never drawn where that motion would take them from. Every hide listed blanked
    /// the last frame, the tick dropping each as it ends.
    func holdHides(until end: TimeInterval, on screen: CGRect?) {
        for index in hides.indices where screen.map(hides[index].covers) ?? true {
            hides[index].until = max(hides[index].until, end)
        }
    }

    /// Those of `bars`' screens a hide covers, whose labels are drawn nowhere and windows kept in.
    func heldScreens(of bars: [BarLayout]) -> [CGRect] {
        var held: [CGRect] = []
        for bar in bars where !held.contains(bar.screen) && hides.contains(where: { $0.covers(bar.screen) }) {
            held.append(bar.screen)
        }
        return held
    }

    /// After the fingers lift, the Dock's reports (`reportedRetraction`) can trail the bar on screen; holding the
    /// labels where they are (`released`) until a report passes them stops them stepping back against the swipe.
    static func handOff(reportedRetraction: CGFloat, released: CGFloat, direction: CGFloat) -> CGFloat {
        if direction > 0 { return max(reportedRetraction, released) }
        if direction < 0 { return min(reportedRetraction, released) }
        return reportedRetraction
    }
}
