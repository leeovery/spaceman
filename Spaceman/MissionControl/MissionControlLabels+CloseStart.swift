//
//  MissionControlLabels+CloseStart.swift
//  Spaceman
//
//  A key's or a click's close of the names row, held at rest from its event until a watch on the host's main thread
//  sees the row start to move, or until a cap, then let go onto the close timed from the event (`WatchedClose`).
//

import AppKit

extension MissionControlLabels {

    /// How long before the host's event its Accessibility may already report the bar gone: WindowManager reports it
    /// within 2ms of its 1508.
    private static let barGoneBeforeEvent: TimeInterval = 0.002

    /// The host's event at `time` with the names row at rest and nothing moving it, as a key's or a click's close
    /// starts, a frame or so before the reader has the bar gone: a fresh watch for the close's start begins from it,
    /// so it sees the row's first burst even where that comes before the close is replayed. One that isn't a close's
    /// leaves its watch to run out.
    func noteEventAtRest(at time: TimeInterval) {
        let expanded = restingLayouts.first.map(environment.source.geometry.showsThumbnails) ?? false
        guard environment.source.watchedClose != nil, isTracking, sawBar, !expanded, heldClose == nil, slide == nil,
              retraction <= Self.restSlack, swipe.state == .idle, !swipe.isGestureActive, drag == nil
        else { return }
        startCloseWatch(from: time)
    }

    /// Holds the close of the names row the reader reports starting at `start`, a key's or a click's from rest, where
    /// the labels are until the watch on the host sees it start; nil where the host's close isn't watched, or its main
    /// thread can't be read, when the close is replayed from its event as before. The watch begun at this close's own
    /// event carries on, the hold and its close timed from that event, though the reader reported the bar gone later;
    /// with none, a watch begins from `start`.
    func holdForItsStart(startingAt start: TimeInterval) -> Placement? {
        guard environment.source.watchedClose != nil, retraction <= Self.restSlack else { return nil }
        let event: TimeInterval
        if let from = closeWatchedFrom, isThisClosesEvent(from, reportedAt: start) {
            event = from
        } else {
            guard startCloseWatch(from: start) else { return nil }
            event = start
        }
        heldClose = HeldClose(at: retraction, lift: event, since: event, watched: true)
        closeBegan = event
        record("close held for its start", at: event)
        noteWindowsOverBars(at: "closing")
        return .at(retraction)
    }

    /// Whether the event at `time` is the own of the close the reader reports starting at `start`: no later than that,
    /// and after the reading before the one without the bar was taken, as that reading still had the bar. An event
    /// before that reading, the bar still at rest after it, wasn't this close's.
    private func isThisClosesEvent(_ time: TimeInterval, reportedAt start: TimeInterval) -> Bool {
        time <= start && time >= previousReadingTaken - Self.barGoneBeforeEvent
    }

    /// The close of `held`, a key's or a click's held for its start, once let go for the frame reaching the screen at
    /// `frameTime`: timed from its event, from the frame after the watch saw the row start, or from the frame at its
    /// cap with none seen; nil until then.
    func watchedCloseLetGo(_ held: HeldClose, frameTime: TimeInterval) -> TimedSlide? {
        guard let watched = environment.source.watchedClose else { return hostClose(from: held.since) }
        let close = TimedSlide(timing: watched.close, reference: held.since, from: 0, to: 1)
        if let seen = closeStartSeen {
            record(String(format: "close let go, %.1fms after its event", (seen - held.since) * 1000), at: seen)
            stopCloseWatch()
            return close
        }
        let cap = held.since + watched.rule.cap
        guard frameTime >= cap else { return nil }
        stopCloseWatch()
        record("close let go at the cap", at: cap)
        return close
    }

    /// Starts a fresh watch on the host's main thread from the event at `time`, ending any before and forgetting what
    /// it saw: whether one runs.
    @discardableResult
    func startCloseWatch(from time: TimeInterval) -> Bool {
        guard environment.source.watchedClose != nil, let watch = closeStartWatch,
              let pid = apps.keptPID(of: environment.source.bundleID)
        else { return false }
        closeStartSeen = nil
        guard watch.start(watching: pid, from: time) else {
            closeWatchedFrom = nil
            return false
        }
        closeWatchedFrom = time
        record("watching the main thread for the close's start", at: time)
        return true
    }

    /// Takes what the watch has seen since the last frame: each burst of the main thread's, noted in the debug
    /// recording at its start, and the close's start, once seen.
    func takeCloseStartWatch() {
        guard closeWatchedFrom != nil, let watch = closeStartWatch else { return }
        for event in watch.take() {
            switch event {
            case let .burst(start, cpu, span, running):
                let burst = String(format: "main thread burst, %.2fms CPU over %.1fms", cpu * 1000, span * 1000)
                record(burst + (running ? ", running as the watch began" : ""), at: start)
            case .fired(let time):
                closeStartSeen = time
                record("close's start seen", at: time)
            }
        }
    }

    /// Whether the watch on the host's main thread may still be sampling at `time`: from its event until it saw the
    /// close start or its cap passed.
    func closeWatchRuns(at time: TimeInterval) -> Bool {
        guard let from = closeWatchedFrom, closeStartSeen == nil,
              let cap = environment.source.watchedClose?.rule.cap
        else { return false }
        return time < from + cap
    }

    /// Ends the watch, and forgets what it saw.
    func stopCloseWatch() {
        guard closeWatchedFrom != nil else { return }
        closeStartWatch?.stop()
        closeWatchedFrom = nil
        closeStartSeen = nil
    }
}
