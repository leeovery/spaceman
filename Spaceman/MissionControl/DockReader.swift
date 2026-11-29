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
    /// Used only on `readings`' queue.
    private var follower: BarFollower

    /// A reader of the Dock's bars through `ax`, the system's Accessibility unless given, their captions matched with
    /// `environment`'s spaces and names, and placed below thumbnails as its geometry places them, for labels as tall
    /// as its text metrics, measured on the main thread, have them.
    init(environment: TrackerEnvironment, ax: AXClient = AX()) {
        readings = ReadingQueue(label: "\(Constants.AppInfo.bundleId).dockReader", now: environment.now)
        now = environment.now
        follower = BarFollower(ax: ax, host: .dock, matcher: CaptionMatcher(environment: environment))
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
                session: session, subject: subject, remeasure: remeasure, force: force, magnification: magnification)
        }
    }

    private func read(
        session: Int, subject: ReadingQueue.Subject, remeasure: Bool, force: Bool, magnification: BarMagnification
    ) -> BarReading {
        let now = self.now()
        return follower.read(
            session: session, subject: subject, remeasure: remeasure, force: force, magnification: magnification,
            at: now
        ).reading
    }
}
