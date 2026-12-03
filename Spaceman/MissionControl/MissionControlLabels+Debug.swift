//
//  MissionControlLabels+Debug.swift
//  Spaceman
//
//  Notes for the debug motion recording, and traces of where the labels go.
//

import AppKit
import os

extension MissionControlLabels {

    /// Notes `text` in the debug motion recording, when it is on, at `time`.
    func record(_ text: @autoclosure () -> String, at time: TimeInterval) {
        guard environment.isRecording() else { return }
        environment.note(text(), time)
    }

    /// Notes `text` in the debug motion recording, when it is on, now.
    func record(_ text: @autoclosure () -> String) {
        record(text(), at: environment.now())
    }

    /// `text`, a motion of the host's noted, marked unless it is `replayed`: the fits of a host's motions are read from
    /// these recordings, and one with no timing to replay it on leaves the labels with the reader.
    static func noted(_ text: String, replayed: Bool) -> String {
        replayed ? text : text + " (not replayed)"
    }

    /// `text`, a motion of the host's noted, marked as the host's `answer` hides it or doesn't replay it.
    static func noted<Timing>(_ text: String, _ answer: Disposition<Timing>?) -> String {
        answer?.span == nil ? noted(text, replayed: answer?.timing != nil) : text + " (hidden)"
    }

    /// The display frames after a hide that took labels off at which the label windows are read from the window
    /// server for the debug recording.
    static let hideProbeFrames = [1, 2, 4, 8, 16, 30]

    /// Takes every label off the screens. While the debug recording is on, a hide that took labels off has the label
    /// windows read from the window server at each of `hideProbeFrames` after it, to tell when it took them off: as
    /// Mission Control closed on macOS 27, labels emptied from their windows were seen on the desktop for up to 0.4s.
    func hideLabels() {
        let tookLabelsOff = overlay.hide()
        guard tookLabelsOff, environment.isRecording() else { return }
        hideProbes &+= 1
        probeHide(hideProbes, from: environment.now(), frames: Self.hideProbeFrames[...],
                  frameDuration: clock.frameDuration)
    }

    /// Reads the label windows `frames` display frames of `frameDuration` after the hide at `start`, one frame count
    /// at a time, each on a timer of its own, as the frame clock has stopped: until the last, or a later hide's probe
    /// starts.
    private func probeHide(
        _ probe: Int, from start: TimeInterval, frames: ArraySlice<Int>, frameDuration: TimeInterval
    ) {
        guard let frame = frames.first else { return }
        environment.runOnce(start + Double(frame) * frameDuration - environment.now()) { [weak self] in
            guard let self, probe == self.hideProbes else { return }
            self.record(self.hideProbeLine(since: start))
            self.probeHide(probe, from: start, frames: frames.dropFirst(), frameDuration: frameDuration)
        }
    }

    /// "hide probe +33ms: window 1508 onscreen a0.00; window 1509 offscreen a0.00": each label window as the window
    /// server has it, that long after the hide at `start`.
    private func hideProbeLine(since start: TimeInterval) -> String {
        let windows = overlay.windowIDs.map { id in
            guard let state = environment.windowServerState(id) else { return "window \(id) not listed" }
            return String(format: "window %u %@ a%.2f", id, state.isOnScreen ? "onscreen" : "offscreen", state.alpha)
        }
        return String(format: "hide probe +%.0fms: ", (environment.now() - start) * 1000)
            + windows.joined(separator: "; ")
    }

    /// Notes in the debug motion recording, when it is on, where each label is placed for the frame
    /// reaching the screen at `frameTime`; none, once they are hidden.
    func recordDrawn(at frameTime: TimeInterval) {
        guard environment.isRecording() else { return }
        environment.noteDrawn(overlay.drawnLabels(at: frameTime), frameTime)
    }

    /// Notes in the debug motion recording, when it is on and it changes, which labels each bar shows: all,
    /// or on a magnifying bar those shown about the hovered thumbnail, by their spaces left to right, or none.
    func recordShown(_ shownByBar: [(bar: BarLayout, shown: ShownLabels)], at frameTime: TimeInterval) {
        guard environment.isRecording() else { return }
        let line = "labels shown: "
            + shownByBar.map { Self.shownRecord(bar: $0.bar, shown: $0.shown) }.joined(separator: ", ")
        guard line != lastShownRecord else { return }
        lastShownRecord = line
        record(line, at: frameTime)
    }

    /// "display <id> all", "display <id> none", "display <id> hovered 9+10", or "display <id> between 9" with the
    /// pointer on the bar between thumbnails: the spaces whose labels `bar` shows.
    static func shownRecord(bar: BarLayout, shown: ShownLabels) -> String {
        let which: String
        switch shown {
        case .all: which = "all"
        case .none: which = "none"
        case .only(let place, _):
            let spaces = shown.places.map {
                bar.spaceIDs.indices.contains($0) ? bar.spaceIDs[$0] : "place \($0 + 1)"
            }.joined(separator: "+")
            which = place == nil ? (spaces.isEmpty ? "between" : "between \(spaces)") : "hovered \(spaces)"
        }
        return "display \(bar.displayID) \(which)"
    }

    /// "display <id> thumbnails <x>,<width> ...": each thumbnail's left edge and width as the host last reported
    /// them, in points, to check a magnifying bar's against the film.
    static func thumbnailFrames(of bar: BarLayout) -> String {
        "display \(bar.displayID) thumbnails " + bar.buttons.map {
            String(format: "%.1f,%.1f", $0.frame.minX, $0.frame.width)
        }.joined(separator: " ")
    }

    /// Has WindowManager's Spaces Bar buttons read for the debug recording, when it is on, and the Dock's
    /// with `missionControlMotionDockButtons` too: each probe reads off the main thread, as often as its app
    /// answers, at most once a frame. The Dock's is off by default, as it delays the labels' own readings.
    func recordBars() {
        guard environment.isRecording() else { return }
        if let pid = apps.pid(of: SpacesBarHost.windowManager.bundleID) { windowManagerProbe.request(pid: pid) }
        if environment.defaults.bool(forKey: "missionControlMotionDockButtons"),
           let pid = apps.pid(of: SpacesBarHost.dock.bundleID) {
            dockProbe.request(pid: pid)
        }
    }

    func recordPointer() {
        guard environment.isRecording() else { return }
        let point = environment.mouseLocation()
        guard point != lastPointerRecord else { return }
        lastPointerRecord = point
        record(String(format: "pointer %.0f %.0f", point.x, point.y))
    }

    func recordSwipe() {
        let state: String
        switch swipe.state {
        case .idle: state = "idle"
        case .swiping: state = "swiping"
        case let .released(_, released, _, velocity):
            state = String(format: "released %.3f at %.2f/s", released, velocity)
        case .leavingBar(let lifted): state = lifted == nil ? "leaving the bar" : "leaving the bar, lifted"
        }
        let line = "swipe \(state)" + (swipe.gesture == confirmedGesture ? " taken" : "")
        guard line != lastSwipeRecord else { return }
        lastSwipeRecord = line
        record(line)
    }

    /// Notes, for the debug recording, whether a dragged thumbnail's label is drawn, when that changes.
    func traceDrag(_ bars: [BarLayout], labels: [MissionControlLabel], at time: TimeInterval) {
        guard let drag else {
            lastDragTrace = nil
            return
        }
        let bar = bars.first { $0.screen == drag.screen }
        let caption = bar?.captions.first { $0.spaceID == drag.spaceID }
        let drawn = caption.map { caption in labels.contains { $0.key == caption.spaceID && $0.screen == drag.screen } }
        let line = "drag of space \(drag.spaceID ?? "none"): bar \(bar == nil ? "missing" : "found"), caption "
            + "\(caption.map { "\($0.covers) at \(Int($0.centre.x.rounded()))" } ?? "missing"), label "
            + "\(drawn.map { $0 ? "drawn" : "hidden" } ?? "-"), gap \(drag.gap), dropped \(drag.dropped)"
        guard line != lastDragTrace else { return }
        lastDragTrace = line
        record(line + "; " + overlay.layerState(for: drag.screen), at: time)
    }

    /// Notes, for the debug recording, how the dropped thumbnail's label is drawn for a second after.
    func traceDropped(
        _ caption: Caption, label: MissionControlLabel, look found: FoundLook?, at time: TimeInterval,
        since: TimeInterval
    ) {
        guard time - since < 1.2 else {
            droppedSpace = nil
            return
        }
        let kind = found.map { $0.exact ? "exact" : "by name" } ?? "none"
        let origin = label.lookOrigin.map { String(format: "%.0f,%.0f", $0.x, $0.y) } ?? "centred"
        record(String(format: "dropped %@ %@, caption %.0f,%.0f, look %@ at %@", caption.name, caption.covers,
                      caption.centre.x, caption.centre.y, kind, origin), at: time)
    }

    /// Logs where the labels over the first bar's first two captions go, when it changes.
    func trace(_ bar: BarLayout?, labels: [MissionControlLabel], retraction: CGFloat) {
        guard let bar else { return }
        let parts = bar.captions.prefix(2).map { caption in
            guard let label = labels.first(where: { $0.key == caption.spaceID && $0.screen == bar.screen }) else {
                return "\(caption.covers) at x \(Int(caption.centre.x.rounded())) not covered"
            }
            let look = label.strip != nil ? "strip" : label.look == nil ? "box"
                : captionLooks.look(for: caption, on: bar)?.exact == true ? "exact" : "borrowed"
            let lift = retraction * environment.source.geometry.travel(ofBar: bar.frame)
            let drawn = label.lookOrigin.map { "\(Int($0.x.rounded())),\(Int(($0.y - lift).rounded()))" } ?? "centred"
            return "\(caption.covers) at x \(Int(caption.centre.x.rounded())) drawn \(drawn) \(look)"
        }
        let state: String
        switch swipe.state {
        case .idle: state = "idle"
        case .swiping(let value): state = String(format: "swiping %.3f", value)
        case .released(_, let value, _, _): state = String(format: "released %.3f", value)
        case .leavingBar: state = "leaving the bar"
        }
        let line = String(format: "v%d bar %.0f,%.0f %.0fx%.0f r=%.3f %@: ", layoutsVersion, bar.frame.minX,
                          bar.frame.minY, bar.frame.width, bar.frame.height, retraction, state)
            + parts.joined(separator: "; ") + "; windows " + overlay.debugState
        guard line != lastTrace else { return }
        lastTrace = line
        Self.log.log("\(line, privacy: .public)")
    }

    /// Lists the windows over the bars off the main thread and notes them in the recording, as at `moment`, with the
    /// level they would give the label windows. Only noted: under the menu bar's level macOS moves a window below
    /// the menu bar, and the list at tracking start lacks Mission Control's windows, so applying it put the labels
    /// 30pt low and under Mission Control (filmed 2026-11-27). Skipped without the recording: the list asks the
    /// window server.
    func noteWindowsOverBars(at moment: String, pid: pid_t? = nil, screens: [ScreenInfo]? = nil) {
        guard environment.isRecording(), let pid = pid ?? apps.keptPID(of: environment.source.bundleID)
        else { return }
        let areas = (screens ?? environment.screens()).map { screen in
            CGRect(origin: screen.frame.origin, size: CGSize(
                width: screen.frame.width, height: min(MissionControlLabelOverlay.stripHeight, screen.frame.height)))
        }
        let windowsOnScreen = environment.windowsOnScreen, onMain = environment.onMain
        environment.offMain { [weak self] in
            let windows = windowsOnScreen()
            let chosen = MissionControlLabelOverlay.level(windows: windows, over: areas, pid: pid)
            onMain {
                guard let self else { return }
                self.record("windows over the bar (\(moment)): "
                            + (windows.map { MissionControlLabelOverlay.describe($0, over: areas) } ?? "no list"))
                self.record("overlay level \(chosen.level) would be: \(chosen.reason)")
            }
        }
    }
}
