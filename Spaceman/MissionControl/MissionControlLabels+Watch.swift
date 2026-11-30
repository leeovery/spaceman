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
    /// Whether the motion model placed the labels last frame.
    var modelling = false
    /// What the screen last did to the labels, for the debug recording.
    var lastOutcome: String?
}

extension MissionControlLabels {

    /// How many of the names row's captions are looked for: spread across it, so the pill, the pointer or a full
    /// screen app's name each takes out one at most.
    static let watchedCaptions = 4

    /// Readies this session's watch on the bar, allowed where the host watches it and Screen Recording is granted,
    /// and starts it on the bar the session opens on, where that is known: one stream for the whole session, as a
    /// stream started for each motion would miss its start.
    func beginBarWatch() {
        barWatch = BarWatch(allowed: environment.watchesTheBar && environment.screenRecordingGranted())
        if barWatch.allowed, let bar = restingLayouts.first { startBarWatch(on: bar) }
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

    /// Stops watching the bar, and forgets the session's watch.
    func endBarWatch() {
        if barWatch.correction != nil {
            barWatcher?.stop()
            record("bar watch stops")
        }
        barWatch = BarWatch()
    }

    /// The motion model's place for the labels in the frame reaching the screen at `frameTime`, where `placement` is
    /// the model's: a replayed slide, or the fingers down on a swipe the host took.
    private func modelled(_ placement: Placement, at frameTime: TimeInterval) -> ScreenCorrection.Model? {
        switch placement {
        case .slide(let timed):
            return .init(place: timed.retraction(at: frameTime), frameTime: frameTime, closing: timed.to > timed.from,
                         released: timed.reference)
        case .at(let place):
            guard case .swiping = swipe.state, swipe.gesture == confirmedGesture else { return nil }
            return .init(place: place, frameTime: frameTime, closing: swipe.gestureStart < 0.5, released: nil)
        case .hidden, .gone:
            return nil
        }
    }

    /// `placement`, corrected by where the screen has shown the names row while the motion model places the labels
    /// over a names row and the bar is watched: a stream stopped, by an error among others, corrects nothing.
    func correctedByTheScreen(_ placement: Placement, reading: BarReading, frameTime: TimeInterval) -> Placement {
        guard barWatch.allowed else { return placement }
        let bar = reading.layouts.first
        if barWatch.correction == nil, let bar = bar ?? restingLayouts.first { startBarWatch(on: bar) }
        let model = modelled(placement, at: frameTime)
        let overNames = bar.map { !environment.source.geometry.showsThumbnails($0) } ?? true
        guard let model, overNames, barWatcher?.isWatching == true, var correction = barWatch.correction else {
            barWatch.modelling = false
            return placement
        }
        if !barWatch.modelling { correction.resume() }
        barWatch.modelling = true
        let outcome = correction.correct(model, now: environment.now())
        barWatch.correction = correction
        recordScreen(outcome, at: frameTime)
        switch outcome {
        case .model: return placement
        case .at(let place): return .at(place)
        case .replay(let close): return .slide(close)
        }
    }

    /// Starts watching `bar`'s names row, where it is one and shows enough captions to find.
    private func startBarWatch(on bar: BarLayout) {
        let geometry = environment.source.geometry
        guard !geometry.showsThumbnails(bar) else { return }
        let captionXs = Self.watchedCaptionXs(of: bar)
        guard captionXs.count >= 2, let watcher = barWatcher ?? makeBarWatcher() else { return }
        watcher.start(displayID: bar.displayID, screen: bar.screen, captionXs: captionXs)
        barWatch.watched = (bar.displayID, captionXs)
        barWatch.correction = ScreenCorrection(
            travel: geometry.travel(ofBar: bar.frame), close: environment.source.screenWatch?.closeFromRest)
        record("bar watch starts")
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
    /// it, and how late it came.
    func barSighted(_ sighting: BarSighting) {
        guard barWatch.correction != nil else { return }
        barWatch.correction?.note(sighting)
        let offset = sighting.offset.map { String(format: "%.2f", $0) } ?? "unknown"
        let late = (sighting.delivered - sighting.shown) * 1000
        record(String(format: "screen %@, %.1fms after it showed", offset, late), at: sighting.shown)
    }

    /// Notes in the debug recording what the screen did to the labels, as it changes.
    private func recordScreen(_ outcome: ScreenCorrection.Outcome, at frameTime: TimeInterval) {
        let line: String
        switch outcome {
        case .model: line = "screen leaves the model"
        case .at: line = barWatch.correction?.held == true ? "screen holds the labels" : "screen eases the labels"
        case .replay(let close): line = String(format: "screen shows a close from %.4f", close.reference)
        }
        guard line != barWatch.lastOutcome else { return }
        barWatch.lastOutcome = line
        record(line, at: frameTime)
    }
}
