//
//  ReadingQueue.swift
//  Spaceman
//
//  Runs a reader's readings of the Spaces Bars one at a time on a background queue, for the main thread to take
//  the latest each display frame.
//

import Foundation

/// One reading at a time on its own queue, each stamped when it was asked for and answered, and kept as the latest
/// unless its session has ended meanwhile.
final class ReadingQueue {

    /// What a session reads: the host's process `pid`, on `screens`, giving spaces never named a label too when
    /// `labelsUnnamed`, as the session's style has it.
    struct Subject {
        var pid: pid_t = 0
        var screens: [ScreenInfo] = []
        var labelsUnnamed = false
    }

    /// The readers' shared cadence: each re-measures the bars this often while the bar rests, for reorders and
    /// renames. The queue itself never reads it.
    static let measureInterval: TimeInterval = 0.5

    private let queue: DispatchQueue
    /// The clock the readings are stamped by, asked on the requesting thread and on the queue.
    private let now: () -> TimeInterval
    private let condition = NSCondition()

    // Guarded by `condition`.
    private var reading = BarReading()
    private var session = 0
    private var inFlight = false
    private var subject = Subject()
    /// Asked to measure everything at the next reading, whether due or not.
    private var measureRequested = false

    /// Readings on a queue labelled `label`, stamped by `now`.
    init(label: String, now: @escaping () -> TimeInterval) {
        queue = DispatchQueue(label: label, qos: .userInteractive)
        self.now = now
    }

    /// Starts a session reading `subject`, forgetting the last one's readings.
    func begin(_ subject: Subject) {
        condition.lock()
        session += 1
        reading = BarReading(session: session)
        self.subject = subject
        condition.unlock()
    }

    func end() {
        condition.lock()
        session += 1
        reading = BarReading(session: session)
        condition.unlock()
    }

    /// The latest reading, after waiting up to `timeout` for one under way to finish.
    func latest(waitingUpTo timeout: TimeInterval) -> BarReading {
        condition.lock()
        defer { condition.unlock() }
        let deadline = Date(timeIntervalSinceNow: timeout)
        while inFlight {
            if !condition.wait(until: deadline) { break }
        }
        return reading
    }

    /// Measures everything at the next reading, as after desktops are reordered.
    func remeasureSoon() {
        condition.lock()
        measureRequested = true
        condition.unlock()
    }

    /// Starts `read` on the queue unless a reading is already under way; never waits. It is handed the session, what
    /// the session reads and whether to measure everything, and answers nil to drop the reading, as when its reader
    /// has gone: the latest is kept, and the next request reads again.
    func request(_ read: @escaping (_ session: Int, _ subject: Subject, _ force: Bool) -> BarReading?) {
        condition.lock()
        guard !inFlight else {
            condition.unlock()
            return
        }
        inFlight = true
        let force = measureRequested
        measureRequested = false
        let session = self.session
        let subject = self.subject
        condition.unlock()
        let requested = now()

        queue.async { [weak self] in
            guard let self else { return }
            var fresh = read(session, subject, force)
            fresh?.answered = self.now()
            fresh?.requested = requested
            self.condition.lock()
            if let fresh, fresh.session == self.session { self.reading = fresh }
            self.inFlight = false
            self.condition.broadcast()
            self.condition.unlock()
        }
    }
}
