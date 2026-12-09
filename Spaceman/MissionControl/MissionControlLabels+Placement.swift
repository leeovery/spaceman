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

    /// How long after a swipe that leaves the bar begins to stop waiting for its lift, should the trackpad's last event
    /// be lost: the longest filmed swipe held the fingers down 2.4s.
    static let leavingBarLimit: TimeInterval = 2.5

    /// How long after the lift of a swipe springing back the reader may still have no bar: WindowManager's has it back
    /// about 40ms after (41ms in lee-clip-1400's log), so none by twice that and a frame means it closed.
    static let springBackWait: TimeInterval = 0.1

    /// How long to wait for the host to report a bar once Mission Control has appeared.
    private static let appearGrace: TimeInterval = 0.3

    /// How long after a replayed open ends to hold the labels in place for the host's first answer.
    private static let openAnswerLimit: TimeInterval = 0.3

    /// How long after a replayed close's start an event announcing Mission Control's start and end alike is surely the
    /// close's own: WindowManager's comes within 2ms of reporting the bar closed, and a swipe close's again 13ms after
    /// its lift. A later one, a keyboard close's second as often as a reopen's, times the turn back only once the
    /// reader has the bar back in.
    private static let closeOwnEventWindow: TimeInterval = 0.03
    /// How long before the reading that has the bar back in an event can be the reopen's: WindowManager reports its
    /// bar within 5ms of its event, and the reader may answer a frame or two on.
    private static let reopenEventReach: TimeInterval = 0.1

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
    var readingChangedAt: TimeInterval {
        previousReadingTime > 0 ? (previousReadingTime + latestReadingTime) / 2 : latestReadingTime
    }

    /// Whether the host is moving the bar with the current swipe, the reader having the bar's retraction at
    /// `reported`. The Dock doesn't with some: pulling down after pushing the open Mission Control up arrives as a
    /// fresh closing swipe, which it ignores.
    /// Closing shows within a point of travel on the Dock, and as the bar goes from WindowManager's Accessibility,
    /// which jumps to the close's end 17-27ms after it begins. Opening shows once the host reports the bar: for the
    /// first 140-300ms of an opening swipe the Dock is busy setting Mission Control up, and the bar on
    /// screen doesn't follow the fingers, so neither do the labels; WindowManager reports it 26-34ms in.
    func hostTookSwipe(reported: CGFloat?) -> Bool {
        guard swipe.gestureStart < 0.5 else { return reported != nil }
        return reported.map { $0 > 0.001 } ?? sawBar
    }

    /// The trackpad has moved a swipe on, or let it go: the fingers' place noted when the trackpad reported it, and
    /// Mission Control tracked.
    func swipeMoved() {
        let reported = swipe.reportedAt ?? environment.now()
        swipeTrail.note(swipe.state, of: swipe.gesture, startingAt: swipe.gestureStart, at: reported)
        beginTracking()
    }

    /// Where the host shows the bar of the swipe under way in the frame reaching the screen at `frameTime`: where the
    /// fingers had it its lag before then, the frame's time standing for Spaceman's own drawing reaching the screen;
    /// or, once that is past their latest report, as with no lag, where they have it now, at `latest`.
    func swipeShown(at frameTime: TimeInterval, latest: CGFloat) -> CGFloat {
        let lag = environment.source.swipe.way(startingAt: swipe.gestureStart).lag
        return swipeTrail.retraction(at: frameTime - lag, of: swipe.gesture) ?? latest
    }

    func placement(
        reading: BarReading, reported: CGFloat?, now: TimeInterval, frameTime: TimeInterval
    ) -> Placement {
        let confirmed = swipe.gesture == confirmedGesture
        switch swipe.state {
        case .swiping(let swipeRetraction):
            if confirmed {
                // The swipe moves the bar, not a replayed slide. Fingers down: the trackpad's progress is finer and
                // more frequent than the host's.
                slide = nil
                heldClose = nil
                return .at(swipeShown(at: frameTime, latest: swipeRetraction))
            }
            return unconfirmedSwipePlacement(reported: reported, now: now, frameTime: frameTime)
        case let .released(time, released, direction, velocity):
            guard confirmed else {
                // The host never acted on this swipe: carry on as before it.
                if swipe.gestureStart < 0.5 { closingSwipeLift = time }
                swipe.settle()
                return restingPlacement(reading: reading, reported: reported, now: now, frameTime: frameTime)
            }
            return releasedPlacement(
                SwipeRelease(time: time, began: swipe.gestureStart, retraction: released, direction: direction,
                             velocity: velocity),
                reading: reading, reported: reported, now: now, frameTime: frameTime)
        case .leavingBar(let lifted):
            return barLeftPlacement(liftedAt: lifted, reading: reading, reported: reported, now: now,
                                    frameTime: frameTime)
        case .idle:
            // Fingers down opening, before the trackpad's first report moves the bar: the host may show it anywhere.
            if swipe.isGestureActive, swipe.gestureStart >= 0.5 { return .hidden }
            return restingPlacement(reading: reading, reported: reported, now: now, frameTime: frameTime)
        }
    }

    /// Where the labels go while a swipe the host hasn't been seen to take moves: nowhere opening, as the host may yet
    /// show the bar anywhere. Closing, on a host that finishes swipes itself, where they were, a held close or running
    /// slide going on, until the host takes the swipe, as it may not; on any other, where the host reports the bar.
    private func unconfirmedSwipePlacement(
        reported: CGFloat?, now: TimeInterval, frameTime: TimeInterval
    ) -> Placement {
        guard swipe.gestureStart < 0.5 else {
            slide = nil
            return .hidden
        }
        if environment.source.swipe.closing.finish != nil { return carriedOn(now: now, frameTime: frameTime) }
        slide = nil
        return .at(reported ?? retraction)
    }

    /// Where the labels go during a swipe up begun with Mission Control open, which moves no bar, though
    /// WindowManager's Accessibility reports the bar closed 59-66ms in and open again 35-38ms after the lift (section
    /// 7). The labels stay where they are, a held close or slide running on, a reading without the bar meanwhile
    /// starting no close, until the swipe is over (`leftBarIsOver`).
    private func barLeftPlacement(
        liftedAt lifted: TimeInterval?, reading: BarReading, reported: CGFloat?, now: TimeInterval,
        frameTime: TimeInterval
    ) -> Placement {
        if reported == nil { barGoneInGesture = swipe.gesture }
        guard !leftBarIsOver(liftedAt: lifted, reading: reading, reported: reported, now: now) else {
            swipe.settle()
            return restingPlacement(reading: reading, reported: reported, now: now, frameTime: frameTime)
        }
        return carriedOn(now: now, frameTime: frameTime)
    }

    /// Where the labels go while a swipe the host hasn't taken moves nothing: on the close held or the slide running,
    /// else where they are.
    private func carriedOn(now: TimeInterval, frameTime: TimeInterval) -> Placement {
        heldCloseRunning(now: now, frameTime: frameTime) ?? slide.map(Placement.slide) ?? .at(retraction)
    }

    /// Whether a swipe that left the bar is over: once the fingers have lifted, a reading after the lift has the bar
    /// back, after one without it, as a lift may come before WindowManager reports it gone; or `releaseGrace` has
    /// passed. A lift the trackpad never reported is taken at its latest report once the fingers are up, and while
    /// they are down the swipe is over `leavingBarLimit` after it began.
    private func leftBarIsOver(
        liftedAt lifted: TimeInterval?, reading: BarReading, reported: CGFloat?, now: TimeInterval
    ) -> Bool {
        let lift = lifted ?? (swipe.isGestureActive ? nil : swipe.reportedAt ?? swipe.gestureBeganAt)
        guard let lift else { return now - swipe.gestureBeganAt >= Self.leavingBarLimit }
        let barBack = barGoneInGesture == swipe.gesture && reported != nil && reading.time > lift
        return barBack || now - lift >= Self.releaseGrace
    }

    /// Once the fingers lift, the host finishes the swipe: replayed on its finish where it has one, as
    /// WindowManager's Accessibility reports only its end, or springs it back, let go too slowly; else followed, as
    /// the Dock reports the bar as it goes, within about a frame of the bar on screen. A swipe with a finish let go
    /// about where it started, turned back before the lift, which way its finish then goes unfilmed, is followed too,
    /// hidden until the host answers.
    private func releasedPlacement(
        _ release: SwipeRelease, reading: BarReading, reported: CGFloat?, now: TimeInterval,
        frameTime: TimeInterval
    ) -> Placement {
        let way = environment.source.swipe.way(startingAt: release.began)
        if let finish = way.finish {
            if let back = way.springBack, back.springsBack(reached: release.reached, speed: release.speed) {
                return springSwipeBack(release, on: back.timing)
            }
            if release.reached > Self.restSlack {
                return finishSwipe(release, on: finish, lag: way.lag)
            }
            if reading.time <= release.time { return .hidden }
            swipe.settle()
            return restingPlacement(reading: reading, reported: reported, now: now, frameTime: frameTime)
        }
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

    /// Replays the host finishing the swipe let go as `release` has it, on `finish` from the lift, its bar shown `lag`
    /// behind the fingers.
    private func finishSwipe(_ release: SwipeRelease, on finish: SwipeFinish, lag: TimeInterval) -> Placement {
        let trail = swipeTrail, gesture = swipe.gesture
        swipe.settle()
        let finishing = finish.slide(after: release, lag: lag) { trail.retraction(at: $0, of: gesture) }
        slide = finishing
        record(release.closing ? "swipe finishes closing" : "swipe finishes opening", at: release.time)
        return .slide(finishing)
    }

    /// Springs the swipe let go as `release` has it back to rest on `timing` from the lift, from where the labels are.
    private func springSwipeBack(_ release: SwipeRelease, on timing: MotionTiming) -> Placement {
        swipe.settle()
        let back = TimedSlide(timing: timing, reference: release.time, from: retraction, to: 0)
        slide = back
        swipeSpringBack = back
        record("swipe springs back", at: release.time)
        return .slide(back)
    }

    /// Where the labels go while a swipe springs back, until the reader has the bar back after the lift, as
    /// WindowManager's has it about 40ms after: on the spring back, a reading without the bar meanwhile starting no
    /// close. A reading `springBackWait` after the lift still without the bar means the host closed after all: the
    /// swipe's close, timed from the lift from where the labels were then, as its finish would have been, catching the
    /// host's close up. Nil once the reader has the bar back, or with no spring back running.
    private func springBackPlacement(reading: BarReading, reported: CGFloat?) -> Placement? {
        guard let back = swipeSpringBack, slide == back else {
            swipeSpringBack = nil
            return nil
        }
        if reported != nil, reading.time > back.reference {
            swipeSpringBack = nil
            return nil
        }
        guard reading.time - back.reference >= Self.springBackWait else { return .slide(back) }
        swipeSpringBack = nil
        guard let close = environment.source.swipe.closing.finish else { return nil }
        let closing = TimedSlide(timing: close.spring, reference: back.reference, from: back.from, to: 1)
        slide = closing
        record("swipe closes after all", at: back.reference)
        return .slide(closing)
    }

    /// No fingers on the trackpad: replay a slide the host reports only the end of, or follow its reports.
    private func restingPlacement(
        reading: BarReading, reported: CGFloat?, now: TimeInterval, frameTime: TimeInterval
    ) -> Placement {
        if let springingBack = springBackPlacement(reading: reading, reported: reported) { return springingBack }
        if let held = heldPlacement(reading: reading, reported: reported, now: now, frameTime: frameTime) {
            return held
        }
        // Found open by the poll, its open's event may yet come to replay it from.
        if openAwaitsEvent, let within = environment.source.events.barReportedWithin, now - trackingStarted < within {
            return .hidden
        }
        if let timed = slide,
           let placement = timedPlacement(timed, reading: reading, reported: reported, frameTime: frameTime) {
            return placement
        }
        if let reported {
            if reported <= Self.restSlack { closeTurnedBackAt = nil }
            // A close from the keyboard or a click: the Dock reports the bar fully up at once.
            if retraction <= Self.restSlack, reported >= 0.9, closeTurnedBackAt == nil {
                return startClose(reference: readingChangedAt) ?? .at(reported)
            }
            return .at(reported)
        }
        // Before the reader's first answer, or while Mission Control is still appearing, keep waiting.
        if reading.time == 0 || now - trackingStarted < Self.appearGrace { return .hidden }
        // A close turned back: the bar returns, though the reader may not have it yet.
        if let turned = closeTurnedBackAt { return now - turned < Self.appearGrace ? .hidden : .gone }
        // The bar has gone. From rest, a close is starting: Ctrl+Up drops Mission Control from the
        // Dock's Accessibility as the bar starts up, and WindowManager's Accessibility drops it at once, before the
        // bar moves, as any close from the names row begins. From off the screen, one has ended.
        if sawBar, retraction <= Self.restSlack, !restingLayouts.isEmpty {
            return startClose(reference: reportedCloseStart) ?? .gone
        }
        return .gone
    }

    /// When the close the reader has just reported the bar gone for began: at the host's event announcing it, where
    /// that comes as a close starts and came between the reading that last had the bar and the one without; else
    /// about when the reader noticed.
    private var reportedCloseStart: TimeInterval {
        guard environment.source.events.announcesBothAlike, let event = missionControlEndedAt,
              event > previousReadingTime, event <= latestReadingTime
        else { return readingChangedAt }
        return event
    }

    /// When Mission Control was asked back during the close begun at `start`, the reader now having the bar back in:
    /// at the latest event announcing its start and end alike, where one did, later than the close's own and within
    /// `reopenEventReach` of this reading. WindowManager's Accessibility can report the bar just before it.
    private func reopenEvent(after start: TimeInterval) -> TimeInterval? {
        guard environment.source.events.announcesBothAlike, let event = missionControlEndedAt,
              event > start + Self.closeOwnEventWindow, latestReadingTime - event < Self.reopenEventReach
        else { return nil }
        return event
    }

    /// Where a replayed slide puts the labels, or nil once it is over and the host has the bar.
    private func timedPlacement(
        _ timed: TimedSlide, reading: BarReading, reported: CGFloat?, frameTime: TimeInterval
    ) -> Placement? {
        let closing = timed.to > timed.from
        let barReportedWithin = environment.source.events.barReportedWithin
        // The Dock answers an open only once the bar is in, and WindowManager within a few milliseconds of its event,
        // so an answer with no bar after that means it wasn't Mission Control, such as App Exposé, which the window
        // server announces the same way; or, the bar seen this session, that it is closing.
        if !closing, reading.time > timed.reference + (barReportedWithin ?? 0), reported == nil,
           reading.layouts.isEmpty {
            slide = nil
            if sawBar { return startClose(reference: reportedCloseStart) ?? .gone }
            record("not Mission Control")
            return .gone
        }
        // WindowManager reports the bar within a few milliseconds of its open's event, well before it shows: until
        // then, the event may not have been Mission Control's.
        if !closing, barReportedWithin != nil, !sawBar { return .hidden }
        if !timed.isFinished(at: frameTime) {
            // A close turned back: the host reports the bar coming back in.
            if closing, timed.turnsBack, let reported, reported <= Self.restSlack,
               reading.time > timed.reference {
                turnBack(timed, at: reopenEvent(after: timed.reference) ?? readingChangedAt)
                return slide.map(Placement.slide) ?? .at(reported)
            }
            return .slide(timed)
        }
        // A close ends tracking, its slide kept for `endTracking` to tell it was replayed.
        if closing { return .gone }
        // Open. The Dock answers about when the bar lands: hold the labels in place until it does.
        if reported != nil {
            slide = nil
            return nil
        }
        if frameTime < timed.timing.end(from: timed.reference) + Self.openAnswerLimit { return .at(timed.to) }
        slide = nil
        return .gone
    }

    /// Where the labels go while the host holds a close: on it (`heldCloseRunning`), until the reader has the bar back
    /// in at rest, when the close turns back from where the labels are. Nil with no close held.
    private func heldPlacement(
        reading: BarReading, reported: CGFloat?, now: TimeInterval, frameTime: TimeInterval
    ) -> Placement? {
        guard let held = heldClose else { return nil }
        if let reported, reported <= Self.restSlack, reading.time > held.since {
            heldClose = nil
            if held.watched { stopCloseWatch() }
            let asked = reopenEvent(after: held.lift) ?? readingChangedAt
            turnBack(from: held.retraction(at: asked), at: asked)
            return slide.map(Placement.slide) ?? .at(retraction)
        }
        return heldCloseRunning(now: now, frameTime: frameTime)
    }

    /// Where the close held has the labels: where they were, until its close catches them up; then on that close. A
    /// swipe's is replayed from its second event or, none come by `now`, from the hold's latest; a key's or a click's
    /// is let go as the watch on the host sees it start, or at its cap (`watchedCloseLetGo`). Nil with no close held.
    private func heldCloseRunning(now: TimeInterval, frameTime: TimeInterval) -> Placement? {
        guard var held = heldClose else { return nil }
        if held.close == nil, held.watched {
            held.close = watchedCloseLetGo(held, frameTime: frameTime)
            heldClose = held
        } else if held.close == nil, let latest = environment.source.swipe.closing.hold?.latest,
                  now >= held.lift + latest {
            held.close = hostClose(from: held.lift + latest)
            heldClose = held
            record("held close replayed with no second event", at: held.lift + latest)
        }
        guard let close = held.close, held.caughtUp(at: frameTime) else { return .at(held.retraction(at: frameTime)) }
        heldClose = nil
        slide = close
        return .slide(close)
    }

    /// The host's close of the names row from rest, replayed from `time`; nil where it isn't replayed.
    func hostClose(from time: TimeInterval) -> TimedSlide? {
        environment.source.motion.close?.timing.map { TimedSlide(timing: $0, reference: time, from: 0, to: 1) }
    }

    /// Holds the close starting at `start` where the labels are, where it is the host's of a closing swipe it never
    /// took, lifted just before; nil for any other.
    private func holdUntakenClose(startingAt start: TimeInterval) -> Placement? {
        guard let hold = environment.source.swipe.closing.hold, let lift = closingSwipeLift,
              hold.holds(closeStartingAt: start, liftedAt: lift), hostClose(from: start) != nil
        else { return nil }
        heldClose = HeldClose(at: retraction, lift: lift, since: start)
        closeBegan = start
        record("close held, the swipe untaken", at: start)
        noteWindowsOverBars(at: "closing")
        return .at(retraction)
    }

    /// The host's event at `time`, taken for a close's: the second it announces for a close held after a swipe, which
    /// it closes on its keyboard close from then, for the labels to follow. One during a later swipe may be that
    /// swipe's own, and one during a key's or a click's close held for its start lets nothing go.
    func noteHeldCloseEvent(at time: TimeInterval) {
        guard !swipe.isGestureActive, swipe.state == .idle,
              var held = heldClose, !held.watched, held.close == nil, let hold = environment.source.swipe.closing.hold,
              time - held.since >= hold.eventGap, let close = hostClose(from: time)
        else { return }
        held.close = close
        heldClose = held
        record("held close's second event", at: time)
    }

    /// Starts replaying the close the host has just begun, timed from `reference`; nil when its close isn't replayed.
    /// The names row's, from a swipe the host never took or from a key or a click where the host's start is watched,
    /// is held first.
    private func startClose(reference: TimeInterval) -> Placement? {
        let expanded = restingLayouts.first.map(environment.source.geometry.showsThumbnails) ?? false
        if !expanded, let held = holdUntakenClose(startingAt: reference) ?? holdForItsStart(startingAt: reference) {
            return held
        }
        let motion = environment.source.motion
        guard let timing = expanded ? motion.closeExpanded?.timing : namesClose(in: motion) else { return nil }
        let close = TimedSlide(timing: timing, reference: reference, from: retraction, to: 1)
        slide = close
        record(expanded ? "close expanded" : "close", at: reference)
        noteWindowsOverBars(at: "closing")
        return .slide(close)
    }

    /// The names row's close as this session's labels replay it: in the spaces' colours, the host's close for them
    /// where it has one; nil where the close isn't replayed.
    private func namesClose(in motion: BarMotion) -> MotionTiming? {
        guard let close = motion.close?.timing else { return nil }
        return labelStyle == .spaceColors ? environment.source.closeInColours ?? close : close
    }

    /// Turns the replayed close `timed` back at `time`, as the host answers the reverse: replayed from where the close
    /// has the labels, hidden, or followed.
    func turnBack(_ timed: TimedSlide, at time: TimeInterval) {
        turnBack(from: timed.retraction(at: time), at: time)
    }

    /// Turns a close back at `time` from `retraction`, as the host answers the reverse.
    private func turnBack(from retraction: CGFloat, at time: TimeInterval) {
        let answer = environment.source.motion.reverse
        slide = answer?.timing.map { TimedSlide(timing: $0, reference: time, from: retraction, to: 0) }
        if slide == nil { closeTurnedBackAt = time }
        hides.add(for: answer?.span, from: time, on: nil)
        record(Self.noted("reverse", answer), at: time)
    }

    /// After the fingers lift, the Dock's reports (`reportedRetraction`) can trail the bar on screen; holding the
    /// labels where they are (`released`) until a report passes them stops them stepping back against the swipe.
    static func handOff(reportedRetraction: CGFloat, released: CGFloat, direction: CGFloat) -> CGFloat {
        if direction > 0 { return max(reportedRetraction, released) }
        if direction < 0 { return min(reportedRetraction, released) }
        return reportedRetraction
    }
}
