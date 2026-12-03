//
//  MissionControlLabels+Watch.swift
//  Spaceman
//
//  Watching where the host has really drawn its names row through each Mission Control session, and correcting the
//  motion model by it, on a host that has a watcher: WindowManager on macOS 27.
//

import CoreGraphics
import Foundation

/// A session's watch on the bar on screen.
struct BarWatch {
    /// Whether the bar may be watched this session: the host watches it, and Screen Recording is granted.
    var allowed = false
    /// The correction the watch brings, from when the stream is started.
    var correction: ScreenCorrection?
    /// The display the stream was started on, and the captions it looks for.
    var watched: (displayID: CGDirectDisplayID, captionXs: [CGFloat])?
    /// What the screen last did to the labels, for the debug recording.
    var lastOutcome: String?
    /// Why the watch couldn't start, each reason noted once a session.
    var notStartedBecause: Set<String> = []
    /// The switches the session's watch was started by, from when it is.
    var switches: BarWatchSwitches?
}

extension MissionControlLabels {

    /// How many of the names row's captions are looked for: spread across it, so the pill, the pointer or a full
    /// screen app's name each takes out one at most.
    static let watchedCaptions = 4

    /// Readies this session's watch on the bar, allowed where the host watches it and Screen Recording is granted,
    /// and starts it on the bar the session opens on, where that is known: one stream for the whole session, as a
    /// stream started for each motion would miss its start.
    func beginBarWatch() {
        let granted = environment.watchesTheBar && environment.screenRecordingGranted()
        barWatch = BarWatch(allowed: granted)
        if environment.watchesTheBar && !granted { record("bar watch off: no Screen Recording") }
        if barWatch.allowed, let bar = watchedBar(among: restingLayouts) { startBarWatch(on: bar) }
    }

    /// The bar the watch follows among `layouts`: the one with the most captions, the main display's where tied. With
    /// two displays WindowManager may list first one showing a desktop or two; every bar moves together, so one
    /// stream on the fullest corrects all the labels. Showing thumbnails, it is watched by no one.
    func watchedBar(among layouts: [BarLayout]) -> BarLayout? {
        let main = environment.screens().first?.displayID
        return layouts.max { lhs, rhs in
            (lhs.captions.count, lhs.displayID == main ? 1 : 0) < (rhs.captions.count, rhs.displayID == main ? 1 : 0)
        }
    }

    /// Keeps the watch on `bar`, as a new measurement has it: started where it wasn't, as on a kept bar whose display
    /// is gone; started again on another display; and, the stream running on, looking where its captions have moved,
    /// as a desktop added or removed or an app entering or leaving full screen while Mission Control was closed moves
    /// every caption of the centred row, leaving the kept bar's places reading nothing.
    func followBarWatch(onto bar: BarLayout?) {
        guard barWatch.allowed, let bar, !environment.source.geometry.showsThumbnails(bar) else { return }
        guard let watched = barWatch.watched, watched.displayID == bar.displayID else {
            if barWatch.correction != nil { barWatcher?.stop() }
            startBarWatch(on: bar)
            return
        }
        let captionXs = Self.watchedCaptionXs(of: bar)
        guard captionXs.count >= 2, captionXs != watched.captionXs else { return }
        barWatcher?.retarget(captionXs: captionXs)
        barWatch.watched = (bar.displayID, captionXs)
        record("bar watch looks at captions " + captionXs.map { String(format: "%.0f", $0) }.joined(separator: " "))
    }

    /// Whether the screen lets the bars be captured as at rest: where the watch streams, its latest sightings show the
    /// names row still at rest; where nothing watches the row, nothing says otherwise.
    func screenShowsTheRowAtRest() -> Bool {
        guard barWatch.allowed, barWatcher?.isWatching == true, let correction = barWatch.correction
        else { return true }
        return correction.showsRowStillAtRest(now: environment.now())
    }

    /// Whether the labels' windows are to be redrawn every frame: while the watch streams, its switch on.
    var watchNudgesEveryFrame: Bool {
        barWatch.switches?.nudgeAlways == true && barWatcher?.isWatching == true
    }

    /// Stops watching the bar, and forgets the session's watch.
    func endBarWatch() {
        if barWatch.correction != nil {
            barWatcher?.stop()
            record("bar watch stops")
        }
        barWatch = BarWatch()
    }

    /// The motion model's place for the labels in the frame reaching the screen at `frameTime`, where `placement` is
    /// the model's: a replayed slide, with what led into it, or the fingers down on a swipe the host took, each of
    /// which says where it had them at any time, or on a close it may yet take.
    private func modelled(_ placement: Placement, at frameTime: TimeInterval) -> ScreenCorrection.Model? {
        switch placement {
        case .slide(let timed):
            return .init(place: timed.retraction(at: frameTime), closing: timed.to > timed.from,
                         placeAt: SlideLeadIn.modelled(timed, after: slideLeadIn))
        case .at(let place):
            guard case .swiping(let latest) = swipe.state else { return nil }
            let closing = swipe.gestureStart < 0.5
            let taken = swipe.gesture == confirmedGesture
            // A swipe begun with Mission Control open that WindowManager isn't yet seen to take, 17-27ms and a reading
            // into a close, leaves the labels where they are: the row may already follow the fingers, and the leash
            // takes the labels along. Should the host never take it, the row stays at rest, and so do they.
            guard taken || closing else { return nil }
            let fingers: ((TimeInterval) -> CGFloat)? = taken ? { self.swipeShown(at: $0, latest: latest) } : nil
            return .init(place: place, closing: closing, placeAt: fingers)
        case .hidden, .gone:
            return nil
        }
    }

    /// `placement`, corrected by where the screen has shown the names row while the motion model places the labels
    /// over a names row and the bar is watched: a stream stopped, by an error among others, corrects nothing. Once the
    /// stream has sent a sighting, the frame first waits up to `wait` for the screen's sighting of the frame before it,
    /// which the stream sends a few milliseconds either side of its display time, as this frame is being made. Before,
    /// as through an open's first frames while the stream started with it gets going, no frame waits for nothing.
    func correctedByTheScreen(
        _ placement: Placement, reading: BarReading, frameTime: TimeInterval, waitingUpTo wait: TimeInterval
    ) -> Placement {
        guard barWatch.allowed else { return placement }
        let bar = watchedBar(among: reading.layouts)
        if barWatch.correction == nil, let bar = bar ?? watchedBar(among: restingLayouts) { startBarWatch(on: bar) }
        let model = modelled(placement, at: frameTime)
        let overNames = bar.map { !environment.source.geometry.showsThumbnails($0) } ?? true
        guard let model, overNames, let watcher = barWatcher, watcher.isWatching, barWatch.correction != nil else {
            return placement
        }
        if barWatch.correction?.hasSighted == true {
            watcher.handOnSightings(shownFrom: newestSightingShown(before: frameTime), waitingUpTo: wait)
        }
        guard let outcome = barWatch.correction?.correct(model, now: environment.now()) else { return placement }
        recordScreen(outcome, at: frameTime)
        switch outcome {
        case .model: return placement
        case .leashed(let place): return .at(place)
        }
    }

    /// The earliest the newest sighting the frame reaching the screen at `frameTime` can have was shown: a frame
    /// before it, less half a frame's slack, a frame being the display's refresh or the stream's, whichever is longer,
    /// as a stream sending 60 a second to a 120Hz display shows a new frame only every other refresh.
    private func newestSightingShown(before frameTime: TimeInterval) -> TimeInterval {
        let streamInterval = 1 / Double(barWatch.switches?.frameRate ?? BarWatchSwitches().frameRate)
        return frameTime - clock.frameDuration / 2 - max(clock.frameDuration, streamInterval)
    }

    /// Starts watching `bar`'s names row, where it is one and shows enough captions to find; notes why not otherwise.
    private func startBarWatch(on bar: BarLayout) {
        let geometry = environment.source.geometry
        guard !geometry.showsThumbnails(bar) else { return noteNotStarted("the bar shows thumbnails") }
        let captionXs = Self.watchedCaptionXs(of: bar)
        guard captionXs.count >= 2 else { return noteNotStarted("\(captionXs.count) caption to find, of 2") }
        guard let watcher = barWatcher ?? makeBarWatcher() else { return noteNotStarted("no watcher") }
        let switches = BarWatchSwitches(in: environment.defaults)
        barWatch.switches = switches
        record("bar watch switches: " + switches.noted)
        watcher.start(displayID: bar.displayID, screen: bar.screen, captionXs: captionXs,
                      options: switches.options(labelWindows: overlay.windowIDs))
        barWatch.watched = (bar.displayID, captionXs)
        barWatch.correction = ScreenCorrection(travel: geometry.travel(ofBar: bar.frame))
        record("bar watch starts")
    }

    /// Notes in the debug recording why the watch couldn't start, once a session for each reason.
    private func noteNotStarted(_ reason: String) {
        guard barWatch.notStartedBecause.insert(reason).inserted else { return }
        record("bar watch can't start: " + reason)
    }

    private func makeBarWatcher() -> BarWatching? {
        guard let watcher = environment.source.screenWatch?.makeWatcher() else { return nil }
        watcher.onSighting = { [weak self] in self?.barSighted($0) }
        watcher.onNote = { [weak self] in self?.record($0) }
        barWatcher = watcher
        return watcher
    }

    /// Up to `watchedCaptions` of `bar`'s captions, spread from its first to its last, across from its screen's left.
    static func watchedCaptionXs(of bar: BarLayout) -> [CGFloat] {
        let xs = bar.captions.map(\.centre.x).sorted()
        guard xs.count > watchedCaptions else { return xs.map { $0 - bar.screen.minX } }
        let spacing = Double(xs.count - 1) / Double(watchedCaptions - 1)
        return (0..<watchedCaptions).map { xs[Int((Double($0) * spacing).rounded())] - bar.screen.minX }
    }

    /// Takes in a frame of the names row as the screen showed it, while the bar is watched; the debug recording notes
    /// it, and how late it came, an idle frame's apart, for a film to tell how macOS stamps one.
    func barSighted(_ sighting: BarSighting) {
        guard barWatch.correction != nil else { return }
        barWatch.correction?.note(sighting)
        let offset = sighting.offset.map { String(format: "%.2f", $0) } ?? "unknown"
        let late = (sighting.delivered - sighting.shown) * 1000
        let kind = sighting.idle ? "screen idle" : "screen"
        record(String(format: "%@ %@, %.1fms after it showed", kind, offset, late), at: sighting.shown)
    }

    /// Notes in the debug recording what the screen did to the labels, as it changes.
    private func recordScreen(_ outcome: ScreenCorrection.Outcome, at frameTime: TimeInterval) {
        let line: String
        switch outcome {
        case .model: line = "screen leaves the model"
        case .leashed: line = "screen leashes the labels"
        }
        guard line != barWatch.lastOutcome else { return }
        barWatch.lastOutcome = line
        record(line, at: frameTime)
    }
}
