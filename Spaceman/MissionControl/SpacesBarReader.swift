//
//  SpacesBarReader.swift
//  Spaceman
//
//  Reads the host's Spaces Bars through Accessibility, off the main thread.
//

import AppKit
import ApplicationServices

/// Reads the host's Spaces Bars on a background queue. The main thread asks for a reading each display frame and draws
/// with the latest one it has, so a slow host delays the labels a little but never stalls the drawing.
final class SpacesBarReader: BarReader {

    private let readings: ReadingQueue
    /// The environment's clock, which stamps each reading as it starts.
    private let now: () -> TimeInterval
    /// Used only on `readings`' queue.
    private var follower: BarFollower

    /// A reader of the bars of `environment`'s host, as its bar source reads and measures them, their captions matched
    /// with its spaces and names, and placed below thumbnails as its geometry places them, for labels as tall as its
    /// text metrics, measured on the main thread, have them; on a queue named for the host.
    init(environment: TrackerEnvironment) {
        let source = environment.source
        readings = ReadingQueue(label: Self.queueLabel(reading: source.bundleID), now: environment.now)
        now = environment.now
        follower = BarFollower(source: source, matcher: CaptionMatcher(environment: environment))
    }

    /// The label of the queue that reads the bars of the host whose app's bundle ID is `bundleID`: Spaceman's, then
    /// the app's name and "Reader", as the Dock's has always been, `….dockReader`.
    static func queueLabel(reading bundleID: String) -> String {
        let app = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        return "\(Constants.AppInfo.bundleId).\(app)Reader"
    }

    func begin(_ subject: ReadingQueue.Subject) {
        readings.begin(subject)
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

    /// The full measurement `remeasure` allows takes many more AX calls than following the bar.
    func request(remeasure: Bool, follows: @escaping (BarLayout) -> Bool) {
        readings.request { [weak self] session, subject, force in
            self?.read(session: session, subject: subject, remeasure: remeasure, force: force, follows: follows)
        }
    }

    private func read(
        session: Int, subject: ReadingQueue.Subject, remeasure: Bool, force: Bool, follows: (BarLayout) -> Bool
    ) -> BarReading {
        let now = self.now()
        return follower.read(
            session: session, subject: subject, remeasure: remeasure, force: force, follows: follows, at: now
        ).reading
    }
}
