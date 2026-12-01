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
            environment.source.screenWatch = ScreenWatch(
                makeWatcher: { watcher }, closeFromRest: WindowManagerMotion.closeFromRest)
            self.watcher = watcher
        }
        attach(reader: TracingReader(windowManager, log: log))
        if on { labelsOn(at: 0) }
    }

    /// The screen showing the names row `offset` points from rest, nil where it can't be read, in the frame shown at
    /// `shownMs`, the watcher handing it on `ms` in where its stream sends it; traced only then.
    func screenShows(_ offset: CGFloat?, shownAt shownMs: Double, at ms: Double) {
        wait(until: ms)
        guard let watcher, watcher.sends(watcher.read(offset), deliveredAt: system.now) else { return }
        let shown = start + shownMs / 1000
        let what = watcher.read(offset).map { TraceLog.number($0, 2) } ?? "nothing"
        step("screen shows \(what) at \(log.seconds(shown))") {
            watcher.show(offset, shownAt: shown, deliveredAt: system.now)
        }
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
/// has the screen show handed to the tracker on the main queue while it watches, as the live one does.
final class TracingBarWatcher: BarWatching {

    /// How the stream sends its frames.
    struct Stream {
        /// How long after it is started its first frame comes.
        var startDelay: TimeInterval = 0
        /// Whether it sends only frames that show a change, as ScreenCaptureKit does: a row moved under a hundredth
        /// of a point draws the same pixels.
        var changesOnly = false

        /// Every frame the script shows, from the start.
        static let everyFrame = Stream()
        /// As ScreenCaptureKit is taken to stream: changes only, the first 50ms after its start.
        static let live = Stream(startDelay: 0.05, changesOnly: true)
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
    /// The offset of the last frame sent, to the hundredth, and whether any was.
    private var lastSent: CGFloat??

    init(log: TraceLog, main: FakeQueue, stream: Stream = .everyFrame, now: @escaping () -> TimeInterval = { 0 }) {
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

    /// Whether the stream sends a frame reading the names row `read` points from rest, ready at `delivered`.
    func sends(_ read: CGFloat?, deliveredAt delivered: TimeInterval) -> Bool {
        guard isWatching, delivered >= startedAt + stream.startDelay else { return false }
        return !stream.changesOnly || lastSent != .some(Self.drawn(read))
    }

    /// The screen showing the names row `offset` points from rest in the frame shown at `shown`, handed on at
    /// `delivered`, where the stream sends it, as it reads it.
    func show(_ offset: CGFloat?, shownAt shown: TimeInterval, deliveredAt delivered: TimeInterval) {
        let read = read(offset)
        guard sends(read, deliveredAt: delivered) else { return }
        lastSent = .some(Self.drawn(read))
        let sighting = BarSighting(offset: read, shown: shown, delivered: delivered)
        main.run { [weak self] in self?.onSighting?(sighting) }
    }

    /// `offset` to the hundredth of a point, as the screen draws it.
    private static func drawn(_ offset: CGFloat?) -> CGFloat? {
        offset.map { ($0 * 100).rounded() / 100 }
    }
}

extension GoldenTraces {
    /// The macOS 27 harness's goldens, apart from any other harness's.
    static let windowManager = GoldenTraces(folder: "WindowManager")
}
