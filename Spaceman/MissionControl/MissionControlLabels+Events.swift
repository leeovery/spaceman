//
//  MissionControlLabels+Events.swift
//  Spaceman
//
//  The window server's Mission Control events, clicks on the Spaces Bar, and desktops added
//  or removed while it is open.
//

import AppKit

extension MissionControlLabels {

    /// The window server posts each event twice, this close together.
    private static let repeatedEventWindow: TimeInterval = 0.1

    /// How long after the window server's event a change of desktops is still timed from it.
    private static let spaceChangeWindow: TimeInterval = 1.5
    /// How long after a click on the add or close button the window server's event belongs to it.
    private static let changeClickWindow: TimeInterval = 0.3
    /// How long after a replayed close's start an event announcing Mission Control's start and end alike is surely the
    /// close's own: WindowManager's comes within 2ms of reporting the bar closed, and a swipe close's again 13ms after
    /// its lift. One later, as the close runs, asks Mission Control back.
    private static let closeOwnEventWindow: TimeInterval = 0.03
    /// How long after a close began an event announcing Mission Control's start and end alike is still its own:
    /// WindowManager's comes within 2ms of reporting the bar closed, but has come 434ms after (B0's probe), and a
    /// keyboard close's up to 0.8s after; a swipe's comes again 13ms after its lift.
    private static let closeEventWindow: TimeInterval = 1
    /// How soon after an event taken for a close's the poll finding Mission Control open makes it that open's, and how
    /// soon after the poll found it open with no event one is still the open's: the poll's 50ms and its timer's
    /// leeway, WindowManager reporting the bar within 5ms of its event, either side.
    private static let openEventReach: TimeInterval = 0.1

    /// Listens for the host's Mission Control events, once per launch.
    func observeWindowServer() {
        guard !registeredWindowServerEvents else { return }
        registeredWindowServerEvents = true
        let types = environment.source.events.types
        seesMissionControlBegin = environment.observeWindowServer(types) { [weak self] type, time, payload in
            self?.windowServerEvent(type, at: time, payload: payload)
        }
    }

    /// A click on a thumbnail closes Mission Control into that desktop, the bar sliding up as it goes,
    /// which the Dock reports only some way in: slide the labels up with it from the click. So does a click off the
    /// bars while one shows thumbnails. A click on the add button, or on a thumbnail's close button, waits for the
    /// window server to confirm it.
    func handleClick(at point: CGPoint) {
        guard environment.source.features.contains(.clicks) else { return }
        let time = environment.now()
        let geometry = environment.source.geometry
        let change = restingLayouts.lazy.compactMap { Self.desktopChange(bar: $0, at: point, geometry: geometry) }.first
        record(String(format: "click at %.0f,%.0f", point.x, point.y) + (change.map { " (\($0))" } ?? ""), at: time)
        guard isTracking, let reader, retraction <= 0, swipe.state == .idle, slide == nil else { return }
        if let change {
            pendingChange = (change, time)
            return
        }
        guard let bar = restingLayouts.first(where: { bar in bar.buttons.contains { $0.frame.contains(point) } }),
              let place = bar.buttons.firstIndex(where: { $0.frame.contains(point) })
        else {
            if Self.closesThumbnails(clickedAt: point, bars: restingLayouts, geometry: geometry) {
                noteMotion()
                slide = environment.source.motion.clickClose?.timing.map {
                    TimedSlide(timing: $0, reference: time, from: 0, to: 1, turnsBack: false)
                }
                record(Self.noted("close expanded from a click", replayed: slide != nil), at: time)
                noteWindowsOverBars(at: "closing")
            }
            return
        }
        let button = bar.buttons[place]
        let reading = reader.latest(waitingUpTo: 0)
        let current = reading.layouts.indices.contains { index in
            reading.layouts[index].screen == bar.screen && index < reading.selected.count
                && reading.selected[index] == place
        }
        noteMotion()
        if current {
            // This desktop: Mission Control closes, the bar sliding up.
            slide = environment.source.motion.choose?.timing.map {
                TimedSlide(timing: $0, reference: time, from: 0, to: 1, turnsBack: false)
            }
            record(Self.noted("chose this desktop", replayed: slide != nil), at: time)
            noteWindowsOverBars(at: "closing")
            return
        }
        // Another desktop zooms out of its thumbnail over the bar, which stays where it is, its captions
        // showing until the zoom covers them: so do the labels, kept to this desktop since they came in.
        zoom = environment.source.motion.zoom?.timing.map { (bar.screen, button.frame, time, $0) }
        record(Self.noted("chose \(button.title)", replayed: zoom != nil), at: time)
    }

    /// Whether a click at `point` closes Mission Control from `bars` as a click on a window or the desktop does,
    /// a bar of thumbnails sliding up: off every bar, with one of them showing thumbnails, as `geometry` tells them. A
    /// bar of names closes as the host reports it, soon after such a click.
    static func closesThumbnails(clickedAt point: CGPoint, bars: [BarLayout], geometry: BarGeometry) -> Bool {
        bars.contains(where: geometry.showsThumbnails) && !bars.contains { $0.frame.contains(point) }
    }

    /// What a click at `point` on `bar` does to its desktops, if anything: the add button in the
    /// screen's corner, or a thumbnail's close button, where `geometry` has it.
    private static func desktopChange(bar: BarLayout, at point: CGPoint, geometry: BarGeometry) -> DesktopChange? {
        if bar.addButton?.contains(point) == true { return .add(screen: bar.screen) }
        return geometry.closeButton(on: bar, clickedAt: point).map { .remove(screen: bar.screen, index: $0) }
    }

    /// A desktop added or removed: the Dock reports the thumbnails' new places some way into moving them
    /// there, so replay the move from the window server's event, or from now without one.
    func noticeDesktopsChange(from old: [BarLayout], to new: [BarLayout], at time: TimeInterval) -> Bool {
        guard let after = new.first(where: { bar in
                  old.contains { $0.screen == bar.screen && $0.buttons.count != bar.buttons.count }
              }),
              let before = old.first(where: { $0.screen == after.screen }),
              before.frame.height == after.frame.height
        else { return false }
        if var running = reflow, running.screen == after.screen, running.count == after.buttons.count {
            // Replaying it already, from the click: carry on to where the host has put the thumbnails.
            running.predicted = nil
            reflow = running
            record("desktops reported", at: time)
            return true
        }
        let added = after.buttons.count > before.buttons.count
        let answer = added ? environment.source.motion.add : environment.source.motion.remove
        let began = spaceChangeBeganAt.flatMap { time - $0 < Self.spaceChangeWindow ? $0 : nil }
        spaceChangeBeganAt = nil
        reflow = answer?.timing.map { timing in
            Reflow(screen: after.screen, timing: timing, reference: began ?? time - timing.delay,
                   from: Self.centres(of: before.atRest()), spacesBefore: before.spaceIDs, count: after.buttons.count)
        }
        shift = nil
        hides.add(for: answer?.span, from: began ?? time, on: after.screen)
        record(Self.noted(added ? "desktop added" : "desktop removed", answer), at: began ?? time)
        return true
    }

    /// A click to add or remove a desktop, confirmed by the window server at `time`: the host starts
    /// moving the thumbnails on its timing, and the Dock reports where it puts them only some way in, so move
    /// the labels towards where it will put them.
    private func startReflow(_ change: DesktopChange, at time: TimeInterval) {
        guard let before = restingLayouts.first(where: { $0.screen == change.screen }), !before.buttons.isEmpty
        else { return }
        let count: Int
        let removed: Int?
        let answer: Disposition<MotionTiming>?
        switch change {
        case .add:
            count = before.buttons.count + 1
            removed = nil
            answer = environment.source.motion.add
        case .remove(_, let index):
            guard before.buttons.indices.contains(index) else { return }
            count = before.buttons.count - 1
            removed = index
            answer = environment.source.motion.remove
        }
        guard let timing = answer?.timing else {
            record(Self.noted("\(change) from the click", answer), at: time)
            return
        }
        let known = Self.knownLayout(of: count, on: before, in: expandedLayoutsByCount)
        let centres = known.map { $0.buttons.map(\.frame.midX) } ?? before.buttons.first.map { first in
            environment.source.geometry.predictedCentres(
                count: count, shown: before.buttons.count, screenMinX: before.screen.minX,
                screenWidth: before.screen.width, width: first.frame.width,
                spacing: before.buttons.count > 1 ? before.buttons[1].frame.midX - first.frame.midX : first.frame.width)
        } ?? []
        guard centres.count == count,
              let predicted = Self.predictedLayout(before, centres: centres, removing: removed)
        else { return }
        reflow = Reflow(screen: before.screen, timing: timing, reference: time, from: Self.centres(of: before),
                        spacesBefore: before.spaceIDs, count: count, predicted: predicted)
        shift = nil
        record("\(change) from the click" + (known == nil ? ", places worked out" : ", places seen before"), at: time)
    }

    /// `before`'s labels at the thumbnails' places `centres` once the one at `removed`, if any, is gone,
    /// or nil when a label's place falls outside them, as when a measurement already left it out.
    static func predictedLayout(_ before: BarLayout, centres: [CGFloat], removing removed: Int?) -> BarLayout? {
        var predicted = before
        // Which space each thumbnail shows is known only once the host reports them.
        predicted.spaceIDs = []
        var captions: [Caption] = []
        let gap = CaptionMatcher.labelGap
        for caption in before.captions where caption.index != removed {
            let place = removed.map { caption.index > $0 ? caption.index - 1 : caption.index } ?? caption.index
            guard centres.indices.contains(place) else { return nil }
            let spacing = centres.count > 1 ? abs(centres[1] - centres[0]) : caption.maxWidth + gap
            var moved = caption
            moved.centre.x = centres[place]
            moved.maxWidth = spacing - gap
            moved.index = place
            captions.append(moved)
        }
        predicted.captions = captions
        return predicted
    }

    private static func centres(of bar: BarLayout) -> [String: CGPoint] {
        Dictionary(bar.captions.map { ($0.spaceID, $0.centre) }) { first, _ in first }
    }

    func windowServerEvent(_ type: Int32, at time: TimeInterval, payload: [UInt8]) {
        record("window server \(type) " + payload.map { String(format: "%02x", $0) }.joined(), at: time)
        switch environment.source.events.announced(by: type, showing: missionControlShows(at: time)) {
        case .began?: missionControlBegan(at: time)
        case .ended?: missionControlEnded(at: time)
        case nil: break
        }
    }

    /// Whether Mission Control shows at `time`, for an event announcing its start and its end alike: while it is
    /// tracked; while a swipe moves it or is let go, as the window server announces a swipe's start, and a closing
    /// one's lift; and for `closeEventWindow` after a close began, as its own event may come once tracking has ended.
    /// An open that soon after is the poll's to find (`pollFoundMissionControl`).
    private func missionControlShows(at time: TimeInterval) -> Bool {
        isTracking || swipe.isGestureActive || swipe.state != .idle
            || closeBegan.map { time - $0 < Self.closeEventWindow } ?? false
    }

    /// The window server says Mission Control has finished closing, or, where one event announces its start and end
    /// alike, that it is closing.
    private func missionControlEnded(at time: TimeInterval) {
        if isAwaitedOpenEvent(at: time) {
            openAwaitsEvent = false
            record("the event was the open's", at: time)
            replayOpen(from: time)
            return
        }
        missionControlEndedAt = time
        if let close = closeAskedBack(at: time) {
            turnBack(close, at: time)
            return
        }
        if !isTracking, environment.source.events.announcesBothAlike { closeEventAfterTracking = time }
        guard isTracking, drag != nil else { return }
        // The dragged thumbnail has settled in its new place.
        drag = nil
        stopWatching()
        reader?.remeasureSoon()
        record("drag over", at: time)
        // Have the space names keep their new places: a later launch or wake matches names to spaces by place, and
        // would swap them by the old ones.
        environment.spacesReordered()
    }

    /// The window server says Mission Control is starting: 12-19ms after the key that opens it, while
    /// the Dock won't answer Accessibility requests until the bar has landed. Slide the labels in on
    /// the host's timing, from the last session's layout.
    func missionControlBegan(at time: TimeInterval) {
        // It comes twice for each start.
        if let last = missionControlBeganAt, time - last < Self.repeatedEventWindow { return }
        missionControlBeganAt = time
        guard isEnabled, environment.source.features.contains(.windowServerEvents) else { return }
        // A swipe opening Mission Control confirms itself with this time (see `hostTookSwipe`).
        if swipe.isGestureActive || swipe.state != .idle { return }
        if isTracking, let timed = slide, timed.to > timed.from,
           let ended = missionControlEndedAt, ended >= timed.reference {
            // The host has finished closing, though the labels are still on their way out: a fresh open.
            endTracking()
        }
        if isTracking {
            // Asked back while closing: the Dock turns the bar around from where it is.
            if let timed = slide, timed.to > timed.from {
                turnBack(timed, at: time)
            } else if slide == nil {
                // Open already: a desktop is being added or removed, or a thumbnail dragged.
                spaceChangeBeganAt = time
                if let pending = pendingChange, time - pending.time < Self.changeClickWindow {
                    startReflow(pending.change, at: time)
                } else if environment.source.features.contains(.clicks), let pressed = swipe.pressedAt {
                    startDrag(from: pressed, at: time)
                }
                pendingChange = nil
            }
            return
        }
        // Slid in on the host's timing, from the last session's layout, or from the reader's first bar where the host
        // reports it as the open starts; with neither there is nothing to slide in: wait for the host.
        let barComing = environment.source.events.barReportedWithin != nil
        if !restingLayouts.isEmpty || barComing { replayOpen(from: time) }
        beginTracking(announcedAt: time)
        if !isTracking { slide = nil }
    }

    /// Replays the host's open, where it is replayed, from its event at `time`.
    private func replayOpen(from time: TimeInterval) {
        guard let open = environment.source.motion.open?.timing else { return }
        slide = TimedSlide(timing: open, reference: time, from: 1, to: 0)
        record("open", at: time)
    }

    /// The replayed close the event at `time`, taken for a close's, asks Mission Control back during, where one event
    /// announces its start and end alike: one coming later than the close's own, with no swipe under way. A
    /// keyboard close's own event late by that much turns it back wrongly, until the reader, 30ms on, still has no
    /// bar, and the close starts again from where the labels are (`timedPlacement`).
    private func closeAskedBack(at time: TimeInterval) -> TimedSlide? {
        guard isTracking, environment.source.events.announcesBothAlike, let close = slide, close.to > close.from,
              close.turnsBack, time > close.reference + Self.closeOwnEventWindow, swipe.state == .idle,
              !swipe.isGestureActive
        else { return nil }
        return close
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
