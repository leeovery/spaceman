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
    /// screen where `watched`, as live, Screen Recording granted unless not `screenRecording`.
    init(
        defaults: UserDefaults, desktops: Int, screens: [ScreenInfo] = [FakeSystem.screen], otherDesktops: Int = 4,
        on: Bool = true, watched: Bool = false, screenRecording: Bool = true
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
        super.init(system: system, frameRate: 60)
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
        if watched {
            let watcher = TracingBarWatcher(log: log, main: system.main)
            environment.source.screenWatch = ScreenWatch(
                makeWatcher: { watcher }, closeFromRest: WindowManagerMotion.closeFromRest)
            self.watcher = watcher
        }
        attach(reader: TracingReader(windowManager, log: log))
        if on { labelsOn(at: 0) }
    }

    /// The screen showing the names row `offset` points from rest, nil where it can't be read, in the frame shown at
    /// `shownMs`, the watcher handing it on `ms` in.
    func screenShows(_ offset: CGFloat?, shownAt shownMs: Double, at ms: Double) {
        wait(until: ms)
        let shown = start + shownMs / 1000
        let what = offset.map { TraceLog.number($0, 2) } ?? "nothing"
        step("screen shows \(what) at \(log.seconds(shown))") {
            watcher?.show(offset, shownAt: shown, deliveredAt: system.now)
        }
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
    var onSighting: ((BarSighting) -> Void)?
    var onNote: ((String) -> Void)?
    private(set) var isWatching = false
    private let log: TraceLog
    private let main: FakeQueue

    init(log: TraceLog, main: FakeQueue) {
        self.log = log
        self.main = main
    }

    func start(displayID: CGDirectDisplayID, screen: CGRect, captionXs: [CGFloat]) {
        isWatching = true
        log.call("watch starts on display \(displayID), captions at "
                 + captionXs.map { TraceLog.number($0, 1) }.joined(separator: " "))
    }

    func stop() {
        isWatching = false
        log.call("watch stops")
    }

    /// The screen showing the names row `offset` points from rest in the frame shown at `shown`, handed on at
    /// `delivered`.
    func show(_ offset: CGFloat?, shownAt shown: TimeInterval, deliveredAt delivered: TimeInterval) {
        guard isWatching else { return }
        let sighting = BarSighting(offset: offset, shown: shown, delivered: delivered)
        main.run { [weak self] in self?.onSighting?(sighting) }
    }
}

extension GoldenTraces {
    /// The macOS 27 harness's goldens, apart from any other harness's.
    static let windowManager = GoldenTraces(folder: "WindowManager")
}
