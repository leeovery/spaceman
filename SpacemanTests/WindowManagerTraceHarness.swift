//
//  WindowManagerTraceHarness.swift
//  SpacemanTests
//
//  The Mission Control labels' tracker on fakes as on macOS 27, where WindowManager draws the Spaces Bars, driven
//  through a script of what the window server, the pointer and WindowManager do, a frame at a time, for a golden
//  trace.
//

import AppKit
import XCTest
@testable import Spaceman

/// The tracker on fakes, turned on as on macOS 27, driven as `TraceRun` drives it. WindowManager is read by
/// `FakeWindowManagerReader`, through the reader's own logic, its bar source's Accessibility the fake WindowManager's,
/// which the poll's look for Mission Control asks too. The trace also shows which app the tracker asks for.
///
/// While a frame waits on the reader the main thread is blocked, so no step may fall inside a read the wait landed
/// ahead of the time; one that does fails its test, as the Dock's harness has it.
final class WindowManagerTraceHarness: TraceRun {

    private(set) var windowManager: FakeWindowManagerReader!
    /// Where WindowManager has really drawn its names row, as the script has the screen show it, where the bar is
    /// `watched`.
    private(set) var watcher: TracingBarWatcher?

    /// `desktops` desktops on the first of `screens` and `otherDesktops` on each other, numbered as `spaces` numbers
    /// them, the current ones selected; the labels turned on when the trace starts unless not `on`; the bar watched on
    /// screen where `watched` says how, as live, Screen Recording granted unless not `screenRecording`; the display
    /// refreshing `frameRate` times a second.
    init(
        defaults: UserDefaults, desktops: Int, screens: [ScreenInfo] = [FakeSystem.screen], otherDesktops: Int = 4,
        on: Bool = true, watched: TracingBarWatcher.Stream? = nil, screenRecording: Bool = true, frameRate: Double = 60
    ) {
        let system = FakeSystem(defaults: defaults, screens: screens)
        system.host = .windowManager
        system.screenRecordingGranted = screenRecording
        system.runningApps[SpacesBarHost.windowManager.bundleID] = FakeWindowManagerAccessibility.pid
        system.storedNames = Self.storedNames
        let spaces = Self.spaces(desktops: desktops, on: screens, otherDesktops: otherDesktops)
        for screen in screens {
            if let uuid = screen.uuid { system.spaceOrder[uuid] = spaces[screen.displayID] }
        }
        system.currentSpaceIDs = Self.currentSpaces(among: spaces)
        super.init(system: system, frameRate: frameRate)
        let accessibility = FakeWindowManagerAccessibility()
        for (display, shown) in spaces {
            accessibility.shown.selected[display] = shown.firstIndex(where: system.currentSpaceIDs.contains)
        }
        environment.source.ax = accessibility
        windowManager = FakeWindowManagerReader(environment: environment, accessibility: accessibility)
        windowManager.onRead = { [log] in log.call($0) }
        windowManager.seconds = { [log] in log.seconds($0) }
        environment.source.finding.showsMissionControl = { [windowManager] app, _ in
            windowManager.showsMissionControl(in: app)
        }
        environment.runningApp = { [log, runningApp = environment.runningApp] bundleID in
            log.call("asks for \(bundleID)")
            return runningApp(bundleID)
        }
        if let watched {
            let watcher = TracingBarWatcher(log: log, main: system.main, stream: watched) { [system] in system.now }
            environment.source.screenWatch = ScreenWatch(makeWatcher: { watcher })
            self.watcher = watcher
        }
        attach(reader: TracingReader(windowManager, log: log))
        if on { labelsOn(at: 0) }
    }

    /// The screen showing the names row `offset` points from rest, nil where it can't be read, in the frame shown at
    /// `shownMs`, the watcher's stream sending it to reach Spaceman `ms` in: sent ahead of the script getting there,
    /// so a display frame's wait for the screen may take it in up to then. Running the script, `screenShows` it.
    func screenSends(_ offset: CGFloat?, shownAt shownMs: Double, at ms: Double) -> TracingBarWatcher.Frame {
        let frame = TracingBarWatcher.Frame(offset: offset, shown: start + shownMs / 1000, delivered: start + ms / 1000)
        watcher?.sends(frame)
        return frame
    }

    /// `frame` reaching Spaceman, handed on where its stream sends it and no display frame's wait took it in; traced
    /// only then.
    func screenShows(_ frame: TracingBarWatcher.Frame) {
        wait(until: (frame.delivered - start) * 1000)
        guard let watcher, let sighting = watcher.arrives(frame) else { return }
        step(watcher.described(sighting)) { watcher.handOn(sighting) }
    }

    /// The first screen's desktops becoming `desktops`, `ms` in, as one added or removed while Mission Control is
    /// closed.
    func desktopsBecome(_ desktops: Int, at ms: Double) {
        wait(until: ms)
        step("desktops become \(desktops)") {
            guard let screen = system.screens.first, let uuid = screen.uuid else { return }
            let spaces = Self.spaces(desktops: desktops, on: [screen], otherDesktops: 0)
            system.spaceOrder[uuid] = spaces[screen.displayID]
        }
    }

    /// The watcher's stream stopping with an error, `ms` in.
    func streamFails(at ms: Double) {
        wait(until: ms)
        step("the watch's stream fails") { watcher?.fail() }
    }

    override var blockedUntil: TimeInterval { windowManager.answeredAhead }

    /// The window server posting its one event for Mission Control opening and closing, `ms` in.
    func windowServerAnnounces(at ms: Double) {
        wait(until: ms)
        let type = WindowServerEvents.missionControlOpenedOrClosed
        step("window server \(type), Mission Control opening or closing") { system.post(type) }
    }

    /// WindowManager showing Mission Control's `bars`.
    func windowManagerShows(_ bars: [WindowManagerBar], at ms: Double) {
        wait(until: ms)
        step("window manager shows " + bars.map(\.description).joined(separator: ", ")) {
            windowManager.show { $0.bars = bars }
        }
    }

    /// WindowManager with Mission Control gone from it.
    func windowManagerShowsNoBar(at ms: Double) {
        wait(until: ms)
        step("window manager shows no bar") { windowManager.show { $0.bars = [] } }
    }
}

/// The watcher of WindowManager's names row on fakes: its starts and stops written to the trace, and what the script
/// has the screen show handed to the tracker on the main queue while it watches, as the live one does, or taken in
/// early by a display frame waiting for it.
final class TracingBarWatcher: BarWatching {

    /// How the stream sends its frames: one each refresh the script shows, complete or idle, as ScreenCaptureKit's.
    struct Stream {
        /// How long after it is started its first frame comes.
        var startDelay: TimeInterval = 0
        /// Whether a frame showing no change comes idle, its offset the last frame's: a row moved under a hundredth
        /// of a point draws the same pixels.
        var idleWhenUnchanged = false

        /// Every frame complete, from the start.
        static let atOnce = Stream()
        /// As ScreenCaptureKit is taken to stream: the first frame 50ms after its start, unchanged ones idle.
        static let live = Stream(startDelay: 0.05, idleWhenUnchanged: true)
    }

    /// A frame the script has the stream send: the names row's offset from rest it shows, nil where it can't be read,
    /// when it was shown, and when it reaches Spaceman.
    struct Frame: Equatable {
        let offset: CGFloat?
        let shown: TimeInterval
        let delivered: TimeInterval
    }

    var onSighting: ((BarSighting) -> Void)?
    var onNote: ((String) -> Void)?
    private(set) var isWatching = false
    /// Where it looks for the names row's captions, as last started or retargeted.
    private(set) var captionXs: [CGFloat] = []
    /// Where the names row's captions are on screen, where set: looking anywhere else it reads nothing.
    var captionsOnScreen: [CGFloat]?
    private let log: TraceLog
    private let main: FakeQueue
    private let stream: Stream
    private let now: () -> TimeInterval
    private var startedAt = TimeInterval.infinity
    /// The frames sent and not yet handed on, by when they reach Spaceman.
    private var onTheWay: [Frame] = []
    /// When the newest frame handed on was shown.
    private var newestHanded = -TimeInterval.infinity
    /// The offset of the last frame handed on, to the hundredth, and whether any was.
    private var lastSent: CGFloat??
    /// How long a display frame last waited for the screen.
    private var lastWait: TimeInterval?
    /// How many times a display frame waited for the screen, and how many of those waits ran to their bound, none
    /// arriving that was shown late enough.
    private(set) var waits = 0
    private(set) var waitsRunOut = 0

    init(log: TraceLog, main: FakeQueue, stream: Stream = .atOnce, now: @escaping () -> TimeInterval = { 0 }) {
        self.log = log
        self.main = main
        self.stream = stream
        self.now = now
    }

    /// How it was last started.
    private(set) var options: BarStreamOptions?

    func start(displayID: CGDirectDisplayID, screen: CGRect, captionXs: [CGFloat], options: BarStreamOptions) {
        isWatching = true
        self.options = options
        startedAt = now()
        lastSent = nil
        self.captionXs = captionXs
        log.call("watch starts on display \(displayID), captions at "
                 + captionXs.map { TraceLog.number($0, 1) }.joined(separator: " "))
    }

    func retarget(captionXs: [CGFloat]) {
        self.captionXs = captionXs
        log.call("watch looks at captions " + captionXs.map { TraceLog.number($0, 1) }.joined(separator: " "))
    }

    /// What it reads of the names row shown `offset` points from rest: nothing unless it looks where the captions are.
    func read(_ offset: CGFloat?) -> CGFloat? {
        captionsOnScreen.map { $0 == captionXs } ?? true ? offset : nil
    }

    func stop() {
        isWatching = false
        log.call("watch stops")
    }

    /// The stream stopping with an error, as ScreenCaptureKit's may: no longer watching, until started again.
    func fail() {
        isWatching = false
    }

    /// The stream sending `frame`, on its way until it arrives or a display frame's wait takes it in.
    func sends(_ frame: Frame) {
        onTheWay.append(frame)
        onTheWay.sort { $0.delivered < $1.delivered }
    }

    /// The sighting `frame` arrives as, where it arrives to be handed on: not taken in early, and sent by a stream
    /// running when it arrives.
    func arrives(_ frame: Frame) -> BarSighting? {
        guard let index = onTheWay.firstIndex(of: frame) else { return nil }
        onTheWay.remove(at: index)
        return streams(at: frame.delivered) ? sighting(of: frame) : nil
    }

    /// Hands `sighting` on to the tracker on the main queue.
    func handOn(_ sighting: BarSighting) {
        main.run { [weak self] in self?.onSighting?(sighting) }
    }

    /// What the trace says the screen showed in `sighting`.
    func described(_ sighting: BarSighting) -> String {
        let what = sighting.offset.map { TraceLog.number($0, 2) } ?? "nothing"
        return "screen \(sighting.idle ? "idle" : "shows") \(what) at \(log.seconds(sighting.shown))"
    }

    /// Where no frame shown at `expected` or later has been handed on and one arrives within `wait`, hands on at once
    /// every frame sent that arrives by then. Otherwise nothing: each frame is handed on as it arrives. Unlike a read
    /// landed ahead, a frame taken in early hangs on nothing the script changes, so its wait holds off no step.
    func handOnSightings(shownFrom expected: TimeInterval, waitingUpTo wait: TimeInterval) {
        if wait != lastWait {
            lastWait = wait
            log.call("watch waits up to \(TraceLog.number(wait * 1000, 0))ms for the screen")
        }
        guard newestHanded < expected - 1e-9 else { return }
        waits += 1
        guard let due = onTheWay.first(where: {
            $0.shown >= expected - 1e-9 && $0.delivered <= now() + wait + 1e-9
        }) else {
            waitsRunOut += 1
            return
        }
        let taken = onTheWay.prefix { $0.delivered <= due.delivered }
        onTheWay.removeFirst(taken.count)
        for frame in taken where streams(at: frame.delivered) {
            let sighting = sighting(of: frame)
            log.call("watch takes in the \(described(sighting)), "
                     + "\(TraceLog.number((frame.delivered - now()) * 1000, 1))ms into the wait")
            onSighting?(sighting)
        }
    }

    /// Whether the stream sends a frame reaching Spaceman at `delivered`.
    private func streams(at delivered: TimeInterval) -> Bool {
        isWatching && delivered >= startedAt + stream.startDelay
    }

    /// The sighting `frame` hands on, as it reads it: idle where the stream sends unchanged frames so, its offset the
    /// last frame's.
    private func sighting(of frame: Frame) -> BarSighting {
        newestHanded = max(newestHanded, frame.shown)
        let drawn = read(frame.offset).map { ($0 * 100).rounded() / 100 }
        let idle = stream.idleWhenUnchanged && lastSent == .some(drawn)
        let offset = idle ? drawn : read(frame.offset)
        lastSent = .some(drawn)
        return BarSighting(offset: offset, shown: frame.shown, delivered: frame.delivered, idle: idle)
    }
}

extension GoldenTraces {
    /// The macOS 27 harness's goldens, apart from any other harness's.
    static let windowManager = GoldenTraces(folder: "WindowManager")
}
