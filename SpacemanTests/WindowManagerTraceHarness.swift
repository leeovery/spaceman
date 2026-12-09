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

    /// `desktops` desktops on the first of `screens` and `otherDesktops` on each other, numbered as `spaces` numbers
    /// them, the current ones selected; the labels turned on when the trace starts unless not `on`; the display
    /// refreshing `frameRate` times a second.
    init(
        defaults: UserDefaults, desktops: Int, screens: [ScreenInfo] = [FakeSystem.screen], otherDesktops: Int = 4,
        on: Bool = true, frameRate: Double = 60
    ) {
        let system = FakeSystem(defaults: defaults, screens: screens)
        system.host = .windowManager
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
        attach(reader: TracingReader(windowManager, log: log))
        if on { labelsOn(at: 0) }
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

    /// WindowManager's main thread, read by the watch for a close's start: a burst of CPU at each of `bursts`, `ms`
    /// into the trace, using `cpu` milliseconds flat out. Scripted before the trace runs, as the thread does whatever
    /// the watch's time; without it the thread can't be read, and no close is watched.
    func windowManagersMainThread(bursts: [(ms: Double, cpu: Double)]) {
        system.mainThreadBursts = bursts.map { (start + $0.ms / 1000, $0.cpu / 1000) }
    }

    /// WindowManager with Mission Control gone from it.
    func windowManagerShowsNoBar(at ms: Double) {
        wait(until: ms)
        step("window manager shows no bar") { windowManager.show { $0.bars = [] } }
    }
}

extension GoldenTraces {
    /// The macOS 27 harness's goldens, apart from any other harness's.
    static let windowManager = GoldenTraces(folder: "WindowManager")
}
