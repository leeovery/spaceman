//
//  MissionControlLabels+Watch.swift
//  Spaceman
//
//  Watching where the host has really drawn its names row while the labels follow the motion model, and correcting
//  the model by it, on a host that has a watcher: WindowManager on macOS 27.
//

import Foundation

/// A session's watch on the bar on screen.
struct BarWatch {
    /// Whether the bar may be watched this session: the host watches it, and Screen Recording is granted.
    var allowed = false
    /// The correction the watch brings, while the bar is watched.
    var correction: ScreenCorrection?
    /// When the motion model last placed the labels.
    var modelledAt = -TimeInterval.infinity
    /// What the screen last did to the labels, for the debug recording.
    var lastOutcome: String?
}

extension MissionControlLabels {

    /// How long the bar is still watched after the motion model last placed the labels, for a motion that follows.
    static let watchLinger: TimeInterval = 0.3
    /// How many of the names row's captions are looked for: spread across it, so the pill, the pointer or a full
    /// screen app's name each takes out one at most.
    static let watchedCaptions = 4

    /// Readies this session's watch on the bar: allowed where the host watches it and Screen Recording is granted.
    func beginBarWatch() {
        barWatch = BarWatch(allowed: environment.watchesTheBar && environment.screenRecordingGranted())
    }

    /// Stops watching the bar, and forgets the session's watch.
    func endBarWatch() {
        if barWatch.correction != nil {
            barWatcher?.stop()
            record("bar watch stops")
        }
        barWatch = BarWatch()
    }

    /// The motion model's place for the labels in the frame reaching the screen at `frameTime`, and which way it moves
    /// them, where `placement` is the model's: a replayed slide, or the fingers down on a swipe the host took.
    private func modelled(_ placement: Placement, at frameTime: TimeInterval) -> (place: CGFloat, closing: Bool)? {
        switch placement {
        case .slide(let timed):
            return (timed.retraction(at: frameTime), timed.to > timed.from)
        case .at(let place):
            guard case .swiping = swipe.state, swipe.gesture == confirmedGesture else { return nil }
            return (place, swipe.gestureStart < 0.5)
        case .hidden, .gone:
            return nil
        }
    }

    /// `placement`, corrected by where the screen has shown the names row while the motion model places the labels;
    /// the bar watched from when the model first does until `watchLinger` after it last did.
    func correctedByTheScreen(_ placement: Placement, reading: BarReading, frameTime: TimeInterval) -> Placement {
        guard barWatch.allowed else { return placement }
        let model = modelled(placement, at: frameTime)
        let now = environment.now()
        if model != nil {
            barWatch.modelledAt = now
            if barWatch.correction == nil { startBarWatch(reading: reading) }
        } else if barWatch.correction != nil, now - barWatch.modelledAt >= Self.watchLinger {
            barWatcher?.stop()
            barWatch.correction = nil
            record("bar watch stops")
        }
        guard let model, var correction = barWatch.correction else { return placement }
        let outcome = correction.correct(model.place, at: frameTime, closing: model.closing)
        barWatch.correction = correction
        recordScreen(outcome, at: frameTime)
        switch outcome {
        case .model: return placement
        case .at(let place): return .at(place)
        case .replay(let close): return .slide(close)
        }
    }

    /// Starts watching the names row the reader has, or the last session's, where it shows enough captions to find.
    private func startBarWatch(reading: BarReading) {
        let geometry = environment.source.geometry
        guard let bar = reading.layouts.first ?? restingLayouts.first, !geometry.showsThumbnails(bar) else { return }
        let captionXs = Self.watchedCaptionXs(of: bar)
        guard captionXs.count >= 2, let watcher = barWatcher ?? makeBarWatcher() else { return }
        watcher.start(displayID: bar.displayID, screen: bar.screen, captionXs: captionXs)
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
        case .model: line = "screen agrees"
        case .at: line = barWatch.correction?.held != nil ? "screen holds the labels" : "screen eases the labels"
        case .replay(let close): line = String(format: "screen shows a close from %.4f", close.reference)
        }
        guard line != barWatch.lastOutcome else { return }
        barWatch.lastOutcome = line
        record(line, at: frameTime)
    }
}
