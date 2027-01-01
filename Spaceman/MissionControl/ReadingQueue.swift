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

    private let queue: DispatchQueue
    /// The clock the readings are stamped by, asked on the requesting thread and on the queue.
    private let now: () -> TimeInterval
    private let condition = NSCondition()

    // Guarded by `condition`.
    private var reading = BarReading()
    private var session = 0
    private var inFlight = false
    private var subject = Subject()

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

    /// Starts `read` on the queue unless a reading is already under way; never waits. It is handed the session and what
    /// the session reads, and answers nil to drop the reading, as when its reader has gone: the latest is kept, and the
    /// next request reads again.
    func request(_ read: @escaping (_ session: Int, _ subject: Subject) -> BarReading?) {
        condition.lock()
        guard !inFlight else {
            condition.unlock()
            return
        }
        inFlight = true
        let session = self.session
        let subject = self.subject
        condition.unlock()
        let requested = now()

        queue.async { [weak self] in
            guard let self else { return }
            var fresh = read(session, subject)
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
