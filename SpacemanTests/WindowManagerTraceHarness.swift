//
//  WindowManagerTraceHarness.swift
//  SpacemanTests
//
//  The Mission Control labels' tracker on fakes as on macOS 27, where WindowManager draws the Spaces Bars, driven
//  through a script of what WindowManager shows, for a golden trace.
//

import AppKit
import XCTest
@testable import Spaceman

/// The tracker on fakes, turned on as on macOS 27, driven as `TraceRun` drives it. With none of the tracker's features
/// on yet, each poll draws the bars where they rest, read by the bar source's own finding through its Accessibility,
/// `FakeWindowManagerAccessibility`'s, as the live one reads WindowManager's, and what it found is traced. Nothing else
/// reads the bars: the reader's calls are traced, to show there are none. The trace also shows which app the tracker
/// asks for.
final class WindowManagerTraceHarness: TraceRun {

    let windowManager = FakeWindowManagerAccessibility()

    /// `desktops` desktops on the first of `screens` and `otherDesktops` on each other, numbered as `spaces` numbers
    /// them, or with the displays `sharingSpaces`, the first's on every one; the labels turned on when the trace starts
    /// unless not `on`.
    init(
        defaults: UserDefaults, desktops: Int, screens: [ScreenInfo] = [FakeSystem.screen], otherDesktops: Int = 4,
        sharingSpaces: Bool = false, on: Bool = true
    ) {
        let system = FakeSystem(defaults: defaults, screens: screens)
        system.host = .windowManager
        system.runningApps[SpacesBarHost.windowManager.bundleID] = FakeWindowManagerAccessibility.pid
        system.storedNames = Self.storedNames
        system.displaysShareSpaces = sharingSpaces
        let own = Self.spaces(desktops: desktops, on: screens, otherDesktops: otherDesktops)
        let first = screens.first.flatMap { own[$0.displayID] } ?? []
        let spaces = sharingSpaces ? own.mapValues { _ in first } : own
        for screen in screens {
            if let uuid = screen.uuid { system.spaceOrder[uuid] = spaces[screen.displayID] }
        }
        system.currentSpaceIDs = Self.currentSpaces(among: spaces)
        super.init(system: system, frameRate: 60)
        environment.source.ax = windowManager
        let finding = environment.source.finding
        environment.source.finding.bars = { [log] app, ax in
            let bars = finding.bars(app, ax)
            log.call(bars.isEmpty ? "finds no bar" : bars.count == 1 ? "finds a bar" : "finds \(bars.count) bars")
            return bars
        }
        environment.source.finding.list = { [log, windowManager] bar, ax in
            let list = finding.list(bar, ax)
            if let list, let place = windowManager.place(ofBar: bar) {
                log.call("reads bar \(place + 1)'s \(list.buttons.count) buttons")
            } else {
                log.call("reads a bar no longer shown")
            }
            return list
        }
        environment.runningApp = { [log, runningApp = environment.runningApp] bundleID in
            log.call("asks for \(bundleID)")
            return runningApp(bundleID)
        }
        environment.source.finding.showsMissionControl = { _, _ in
            XCTFail("Asked whether WindowManager shows Mission Control, which only tracking asks")
            return false
        }
        attach(reader: TracingReader(FakeBarReader(), log: log))
        if on { labelsOn(at: 0) }
    }

    /// WindowManager showing Mission Control's `bars`.
    func windowManagerShows(_ bars: [WindowManagerBar], at ms: Double) {
        wait(until: ms)
        step("window manager shows " + bars.map(\.description).joined(separator: ", ")) {
            windowManager.shown.bars = bars
        }
    }

    /// WindowManager with Mission Control gone from it.
    func windowManagerShowsNoBar(at ms: Double) {
        wait(until: ms)
        step("window manager shows no bar") { windowManager.shown.bars = [] }
    }
}

extension GoldenTraces {
    /// The macOS 27 harness's goldens, apart from any other harness's.
    static let windowManager = GoldenTraces(folder: "WindowManager")
}
