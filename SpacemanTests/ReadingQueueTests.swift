//
//  ReadingQueueTests.swift
//  SpacemanTests
//
//  The machinery a reader of the Spaces Bars reads on: one reading at a time, stamped, kept for its session.
//

import XCTest
@testable import Spaceman

final class ReadingQueueTests: XCTestCase {

    private let clock = TickingClock()
    private lazy var readings = ReadingQueue(label: "test.readingQueue", now: clock.now)
    private let subject = ReadingQueue.Subject(pid: 42, screens: [], labelsUnnamed: true)

    /// A read of `session` that waits for `release` before answering, read at `time`.
    private func held(by release: DispatchSemaphore, time: TimeInterval = 1)
        -> (Int, ReadingQueue.Subject, Bool) -> BarReading? {
        { session, _, _ in
            release.wait()
            return BarReading(session: session, time: time)
        }
    }

    /// Turned away while one is under way: a request queued once it is done runs, and the one turned away never has.
    func testAReadingAskedForWhileOneIsUnderWayStartsNothing() {
        let release = DispatchSemaphore(value: 0)
        readings.begin(subject)
        readings.request(held(by: release))
        var second = false
        readings.request { session, _, _ in
            second = true
            return BarReading(session: session, time: 2)
        }
        release.signal()
        XCTAssertEqual(readings.latest(waitingUpTo: 1).time, 1)
        readings.request { session, _, _ in BarReading(session: session, time: 3) }
        XCTAssertEqual(readings.latest(waitingUpTo: 1).time, 3)
        XCTAssertFalse(second)
    }

    func testAReadingIsHandedItsSessionAndWhatTheSessionReads() {
        readings.begin(subject)
        var handed: (session: Int, pid: pid_t, labelsUnnamed: Bool)?
        readings.request { session, subject, _ in
            handed = (session, subject.pid, subject.labelsUnnamed)
            return BarReading(session: session, time: 1)
        }
        _ = readings.latest(waitingUpTo: 1)
        XCTAssertEqual(handed?.session, 1)
        XCTAssertEqual(handed?.pid, 42)
        XCTAssertEqual(handed?.labelsUnnamed, true)
    }

    /// Stamped by its clock as asked for, before the read starts, and as answered once it is done, over whatever the
    /// read stamped.
    func testTheLatestReadingIsStampedByItsClockWhenAskedForAndAnswered() {
        readings.begin(subject)
        var readAt: TimeInterval?
        readings.request { [clock] session, _, _ in
            readAt = clock.time
            return BarReading(session: session, time: 1, answered: -1, requested: -1)
        }
        let reading = readings.latest(waitingUpTo: 1)
        XCTAssertEqual(reading.requested, 1)
        XCTAssertEqual(readAt, 1)
        XCTAssertEqual(reading.answered, 2)
    }

    func testAReadingOfASessionEndedMeanwhileIsDropped() {
        let release = DispatchSemaphore(value: 0)
        readings.begin(subject)
        readings.request(held(by: release))
        readings.end()
        release.signal()
        let reading = readings.latest(waitingUpTo: 1)
        XCTAssertEqual(reading.session, 2)
        XCTAssertEqual(reading.time, 0)
    }

    /// A reading dropped by its read keeps the latest, and the next request reads.
    func testADroppedReadingKeepsTheLatestAndTheNextRequestReads() {
        readings.begin(subject)
        readings.request { session, _, _ in BarReading(session: session, time: 1) }
        _ = readings.latest(waitingUpTo: 1)
        readings.request { _, _, _ in nil }
        XCTAssertEqual(readings.latest(waitingUpTo: 1).time, 1)
        readings.request { session, _, _ in BarReading(session: session, time: 2) }
        XCTAssertEqual(readings.latest(waitingUpTo: 1).time, 2)
    }

    func testTheLatestReadingWaitsNoLongerThanItsTimeout() {
        let release = DispatchSemaphore(value: 0)
        readings.begin(subject)
        readings.request(held(by: release))
        let start = Date()
        XCTAssertEqual(readings.latest(waitingUpTo: 0.05).time, 0)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
        release.signal()
        XCTAssertEqual(readings.latest(waitingUpTo: 1).time, 1)
    }

    func testRemeasureSoonForcesOnlyTheNextReading() {
        readings.begin(subject)
        var forced: [Bool] = []
        let read: (Int, ReadingQueue.Subject, Bool) -> BarReading? = { session, _, force in
            forced.append(force)
            return BarReading(session: session)
        }
        readings.remeasureSoon()
        readings.request(read)
        _ = readings.latest(waitingUpTo: 1)
        readings.request(read)
        _ = readings.latest(waitingUpTo: 1)
        XCTAssertEqual(forced, [true, false])
    }

    /// Asked for while a reading is under way, a full measurement waits through a request turned away for the next.
    func testRemeasureSoonSurvivesARequestTurnedAway() {
        let release = DispatchSemaphore(value: 0)
        readings.begin(subject)
        readings.request(held(by: release))
        readings.remeasureSoon()
        var turnedAway = false
        readings.request { session, _, _ in
            turnedAway = true
            return BarReading(session: session)
        }
        release.signal()
        _ = readings.latest(waitingUpTo: 1)
        var forced: Bool?
        readings.request { session, _, force in
            forced = force
            return BarReading(session: session)
        }
        _ = readings.latest(waitingUpTo: 1)
        XCTAssertFalse(turnedAway)
        XCTAssertEqual(forced, true)
    }
}

/// A clock a second further on each time it is read, from 1; safe from any thread, as the queue reads it on its own.
private final class TickingClock {
    private let lock = NSLock()
    private var last: TimeInterval = 0

    /// The time it last read, without moving it on.
    var time: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return last
    }

    func now() -> TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        last += 1
        return last
    }
}
