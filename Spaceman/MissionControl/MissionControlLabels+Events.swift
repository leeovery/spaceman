//
//  MissionControlLabels+Events.swift
//  Spaceman
//
//  The window server's Mission Control events, clicks noted for the debug recording, and desktops added or removed
//  while Mission Control is open.
//

import AppKit

extension MissionControlLabels {

    /// An open's event this soon after the last one's is the same open's.
    private static let repeatedEventWindow: TimeInterval = 0.1

    /// How long after an open's event WindowManager's Accessibility has reported the bar: a reading without one taken
    /// sooner says nothing of whether Mission Control is opening. It reports its bar within about 5ms of the event.
    static let barReportedWithin: TimeInterval = 0.03

    /// How long after a close began an event is still its own: WindowManager's comes within 2ms of reporting the bar
    /// closed, but has come 434ms after (B0's probe), and a keyboard close's up to 0.8s after; a swipe's comes again
    /// 13ms after its lift.
    private static let closeEventWindow: TimeInterval = 1
    /// How soon after an event taken for a close's the poll finding Mission Control open makes it that open's, and how
    /// soon after the poll found it open with no event one is still the open's: the poll's 50ms and its timer's
    /// leeway, WindowManager reporting the bar within 5ms of its event, either side.
    private static let openEventReach: TimeInterval = 0.1

    /// Listens for the window server's Mission Control event, once per launch.
    func observeWindowServer() {
        guard !registeredWindowServerEvents else { return }
        registeredWindowServerEvents = true
        let event = WindowServerEvents.missionControlOpenedOrClosed
        environment.observeWindowServer([event]) { [weak self] type, time, payload in
            self?.windowServerEvent(type, at: time, payload: payload)
        }
    }

    /// Notes a click in Mission Control at `point` in the debug recording, with what it hit, for its timing to be
    /// measured.
    func handleClick(at point: CGPoint) {
        guard isTracking else { return }
        let hit = Self.hit(at: point, bars: restingLayouts, geometry: environment.source.geometry)
        record(String(format: "click at %.0f,%.0f on ", point.x, point.y) + hit)
    }

    /// What a click at `point` hit among `bars`, as `geometry` tells them: a desktop's thumbnail or its name in a row
    /// of names; a bar between its desktops; or off every bar, a window or the desktop behind them.
    static func hit(at point: CGPoint, bars: [BarLayout], geometry: WindowManagerGeometry) -> String {
        guard let bar = bars.first(where: { $0.frame.contains(point) }) else { return "a window or the desktop" }
        guard let button = bar.buttons.first(where: { $0.frame.contains(point) }) else {
            return "the bar, off its desktops"
        }
        return (geometry.showsThumbnails(bar) ? "thumbnail " : "names row ") + "\"\(button.title)\""
    }

    /// A desktop added or removed: the host reports the thumbnails' new places as they start gliding there, so the
    /// labels are hidden for the glide, or go straight there, as the host answers it, from `time`.
    func noticeDesktopsChange(from old: [BarLayout], to new: [BarLayout], at time: TimeInterval) -> Bool {
        guard let after = new.first(where: { bar in
                  old.contains { $0.screen == bar.screen && $0.buttons.count != bar.buttons.count }
              }),
              let before = old.first(where: { $0.screen == after.screen }),
              before.frame.height == after.frame.height
        else { return false }
        let added = after.buttons.count > before.buttons.count
        let answer = added ? environment.source.motion.add : environment.source.motion.remove
        shift = nil
        hides.add(for: answer.span, from: time, on: after.screen)
        record(Self.noted(added ? "desktop added" : "desktop removed", answer), at: time)
        return true
    }

    func windowServerEvent(_ type: Int32, at time: TimeInterval, payload: [UInt8]) {
        record("window server \(type) " + payload.map { String(format: "%02x", $0) }.joined(), at: time)
        if missionControlShows(at: time) { missionControlEnded(at: time) } else { missionControlBegan(at: time) }
    }

    /// Whether Mission Control shows at `time`, to tell which the event announces, its start or its end: while it is
    /// tracked; while a swipe moves it or is let go, as the window server announces a swipe's start, and a closing
    /// one's lift; and for `closeEventWindow` after a close began, as its own event may come once tracking has ended.
    /// An open that soon after is the poll's to find (`pollFoundMissionControl`).
    private func missionControlShows(at time: TimeInterval) -> Bool {
        isTracking || swipe.isGestureActive || swipe.state != .idle
            || closeBegan.map { time - $0 < Self.closeEventWindow } ?? false
    }

    /// The window server says Mission Control is closing, as it shows; or is opening, where the poll had found it
    /// first.
    private func missionControlEnded(at time: TimeInterval) {
        if isAwaitedOpenEvent(at: time) {
            openAwaitsEvent = false
            record("the event was the open's", at: time)
            replayOpen(from: time)
            return
        }
        missionControlEndedAt = time
        if !isTracking { closeEventAfterTracking = time }
        noteHeldCloseEvent(at: time)
    }

    /// The window server says Mission Control is opening. Slide the labels in on the host's timing, from the last
    /// session's layout or the reader's first bar, as WindowManager reports it as the open starts.
    func missionControlBegan(at time: TimeInterval) {
        if let last = missionControlBeganAt, time - last < Self.repeatedEventWindow { return }
        missionControlBeganAt = time
        guard isEnabled else { return }
        // A swipe opening Mission Control confirms itself with the bar (see `hostTookSwipe`).
        if swipe.isGestureActive || swipe.state != .idle { return }
        replayOpen(from: time)
        beginTracking(announcedAt: time)
        if !isTracking { slide = nil }
    }

    /// Replays the host's open, where it is replayed, from its event at `time`.
    private func replayOpen(from time: TimeInterval) {
        guard let open = environment.source.motion.open.timing else { return }
        slide = TimedSlide(timing: open, reference: time, from: 1, to: 0)
        record("open", at: time)
    }

    /// Whether the event at `time`, taken for a close's, is the open's of the session the poll found with no event:
    /// within `openEventReach` of it, before anything has moved the bar.
    private func isAwaitedOpenEvent(at time: TimeInterval) -> Bool {
        isTracking && openAwaitsEvent && slide == nil && swipe.state == .idle && !swipe.isGestureActive
            && (closeBegan ?? -.infinity) < trackingStarted && time - trackingStarted < Self.openEventReach
    }

    /// The poll found Mission Control open, nothing tracking it: an open whose event came under `openEventReach`
    /// before, taken for a close's as it came within `closeEventWindow` of one, opens from that event, as any other
    /// event's open would; any other open is tracked from now.
    func pollFoundMissionControl() {
        if let event = closeEventAfterTracking, environment.now() - event < Self.openEventReach {
            closeEventAfterTracking = nil
            record("the close's event was the open's", at: event)
            missionControlBegan(at: event)
            if isTracking { return }
        }
        beginTracking(foundByThePoll: true)
    }
}
