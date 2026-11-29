//
//  DockReader.swift
//  Spaceman
//
//  Reads the Dock's Spaces Bars through Accessibility, off the main thread.
//

import AppKit
import ApplicationServices

/// Reads the Dock's Spaces Bars on a background queue. The main thread asks for a reading each
/// display frame and draws with the latest one it has, so a slow Dock delays the labels a little
/// but never stalls the drawing.
final class DockReader: BarReader {

    private let readings: ReadingQueue
    /// The environment's clock, which stamps each reading as it starts.
    private let now: () -> TimeInterval
    private let ax = AX()
    /// The app that draws the bars it reads, which finds them in its app's element.
    private let host: SpacesBarHost
    /// The height of one label, which places each caption below its thumbnail.
    private let labelHeight: CGFloat
    /// Where the host of the bars it reads puts their parts: the tracker's own, so a reading and its drawing agree.
    private let geometry: BarGeometry

    // Used only on `readings`' queue.
    private var app: (pid: pid_t, element: AXUIElement)?
    private var layouts: [BarLayout] = []
    private var layoutsVersion = 0
    private var mismatch: String?
    private var layoutsSession = -1
    private var lastMeasured: TimeInterval = 0
    /// Each followed bar's frame at the last reading, by its place among the bars, to tell it has come to rest.
    private var followedBarFrames: [Int: CGRect] = [:]

    /// A reader of the bars `environment`'s host draws, placing captions below thumbnails as its geometry places them,
    /// for labels as tall as its text metrics, measured on the main thread, have them.
    init(environment: TrackerEnvironment) {
        readings = ReadingQueue(label: "\(Constants.AppInfo.bundleId).dockReader", now: environment.now)
        now = environment.now
        host = environment.host
        labelHeight = environment.textMetrics.labelHeight
        geometry = environment.geometry
    }

    /// Starts a Mission Control session, forgetting the last one's readings. `labelsUnnamed` gives
    /// spaces never named a label too, as the session's style has it.
    func begin(dockPID: pid_t, screens: [ScreenInfo], labelsUnnamed: Bool) {
        readings.begin(ReadingQueue.Subject(pid: dockPID, screens: screens, labelsUnnamed: labelsUnnamed))
    }

    func end() {
        readings.end()
    }

    func latest(waitingUpTo timeout: TimeInterval) -> BarReading {
        readings.latest(waitingUpTo: timeout)
    }

    func remeasureSoon() {
        readings.remeasureSoon()
    }

    /// Asks for a fresh reading unless one is already under way; never waits. `remeasure` allows
    /// the periodic full measurement, which takes many more AX calls than following the bar. The
    /// thumbnails of bars `magnification` knows to magnify are followed as they resize.
    func request(remeasure: Bool, magnification: BarMagnification) {
        readings.request { [weak self] session, subject, force in
            self?.read(
                session: session, screens: subject.screens, dockPID: subject.pid, labelsUnnamed: subject.labelsUnnamed,
                remeasure: remeasure, force: force, magnification: magnification)
        }
    }

    private func read(
        session: Int, screens: [ScreenInfo], dockPID: pid_t, labelsUnnamed: Bool, remeasure: Bool,
        force: Bool, magnification: BarMagnification
    ) -> BarReading {
        let now = self.now()
        if layoutsSession != session {
            layouts = []
            layoutsVersion = 0
            mismatch = nil
            layoutsSession = session
            lastMeasured = 0
            followedBarFrames = [:]
        }

        // Follow the bars measured already: the first bar's frame, and every thumbnail of a bar whose
        // thumbnails resize under the pointer, or else the first bar's first thumbnail to notice a shift.
        if let layout = layouts.first, let bar = layout.bar, let barFrame = ax.frame(of: bar) {
            let reshaped = abs(barFrame.width - layout.frame.width) > 0.5
                || abs(barFrame.height - layout.frame.height) > 0.5
            var shifted = false
            if !magnification.follows(layout), let button = layout.firstButton,
               let measuredX = layout.firstButtonX, let buttonX = ax.position(of: button)?.x {
                shifted = abs(buttonX - measuredX) > 0.5
                // The thumbnails sliding together, as the Dock moves them back to the middle: move the
                // layout with them rather than measure it all again, which takes many calls to a Dock
                // that is slow to answer as it starts the slide.
                let dx = buttonX - measuredX
                if shifted, !reshaped, let last = layout.lastButton, let lastX = layout.lastButtonX,
                   let lastNow = ax.position(of: last)?.x, abs((lastNow - lastX) - dx) <= 0.5 {
                    layouts[0] = layout.offsetBy(dx: dx)
                    layoutsVersion += 1
                    lastMeasured = now
                    return BarReading(session: session, time: now, layouts: layouts, layoutsVersion: layoutsVersion,
                                      barFrame: barFrame, mismatch: mismatch, selected: selected())
                }
            }
            let due = force || remeasure && now - lastMeasured >= ReadingQueue.measureInterval
            if !reshaped, !shifted, !due, followThumbnails(magnification, firstBarFrame: barFrame) {
                return BarReading(session: session, time: now, layouts: layouts, layoutsVersion: layoutsVersion,
                                  barFrame: barFrame, mismatch: mismatch, selected: selected())
            }
        }

        // No bar yet, the bar was replaced, or it changed: measure everything.
        mismatch = measure(screens: screens, dockPID: dockPID, labelsUnnamed: labelsUnnamed, now: now)
        layoutsVersion += 1
        return BarReading(session: session, time: now, layouts: layouts, layoutsVersion: layoutsVersion,
                          barFrame: layouts.first?.frame, mismatch: mismatch, selected: selected())
    }

    /// Re-reads the thumbnails of each bar followed as they resize or slide under the pointer: a call for
    /// the list's count and one per thumbnail. Not while the bar itself is off its place, sliding in or out:
    /// the thumbnails move with it, which its frame tells, and taking their places too would move the labels
    /// twice. False, to measure everything, when they can't be read, their number changed, or the bar has
    /// come to rest off the place it was measured at.
    private func followThumbnails(_ magnification: BarMagnification, firstBarFrame: CGRect) -> Bool {
        var changed = false
        for (index, layout) in layouts.enumerated() where magnification.follows(layout) {
            guard let barFrame = index == 0 ? firstBarFrame : layout.bar.flatMap(ax.frame(of:)) else { continue }
            let before = followedBarFrames[index]
            followedBarFrames[index] = barFrame
            guard layout.isWhereMeasured(now: barFrame) else {
                if layout.restsOffItsPlace(now: barFrame, before: before) { return false }
                continue
            }
            guard let followed = layout.following(
                count: layout.list.flatMap(ax.childCount(of:)),
                frames: ax.frames(of: layout.buttons.map(\.element)), geometry: geometry, labelHeight: labelHeight)
            else { return false }
            guard followed.buttons.map(\.frame) != layout.buttons.map(\.frame) else { continue }
            layouts[index] = followed
            changed = true
        }
        if changed { layoutsVersion += 1 }
        return true
    }

    /// Each bar's selected thumbnail, as the Dock has it: it moves the pill the moment it changes,
    /// before macOS announces the new space.
    private func selected() -> [Int?] {
        layouts.map { layout in
            guard let list = layout.list, let chosen = ax.selectedChild(of: list) else { return nil }
            return layout.buttons.firstIndex { CFEqual($0.element, chosen) }
        }
    }

    /// Measures every Dock Spaces Bar and its captions: dozens of AX calls, so it runs when a bar
    /// appears or changes, and twice a second while it rests.
    private func measure(
        screens: [ScreenInfo], dockPID: pid_t, labelsUnnamed: Bool, now: TimeInterval
    ) -> String? {
        lastMeasured = now
        var measured: [BarLayout] = []
        var mismatch: String?
        for bar in host.bars(in: appElement(dockPID), through: ax) {
            guard let barFrame = ax.frame(of: bar) else { continue }
            let foot = CGPoint(x: barFrame.midX, y: barFrame.maxY)
            guard let screen = screens.first(where: { $0.frame.contains(foot) }) else { continue }
            let list = ax.list(in: bar)
            let found = list?.buttons ?? []
            let result = MissionControlLabels.captions(
                found, screen: screen, labelsUnnamed: labelsUnnamed, geometry: geometry, labelHeight: labelHeight)
            mismatch = result.mismatch ?? mismatch
            measured.append(BarLayout(
                bar: bar,
                firstButton: found.first?.element,
                frame: barFrame,
                firstButtonX: found.first?.frame.minX,
                screen: screen.frame,
                displayID: screen.displayID,
                captions: result.captions,
                list: list?.element,
                buttons: found.map { ($0.element, $0.title, $0.frame) },
                spaceIDs: result.spaceIDs,
                lastButton: found.last?.element,
                lastButtonX: found.last?.frame.minX,
                addButton: ax.children(of: bar).first { ax.identifier(of: $0) == "mc.spaces.add" }
                    .flatMap(ax.frame(of:))))
        }
        layouts = measured
        return mismatch
    }

    /// The element of the host's app, whose process is `pid`: made once, and again only for another process.
    private func appElement(_ pid: pid_t) -> AXUIElement {
        if let app, app.pid == pid { return app.element }
        let element = ax.element(ofProcess: pid)
        app = (pid, element)
        return element
    }
}
