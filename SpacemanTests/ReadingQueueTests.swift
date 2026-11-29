//
//  ReadingQueueTests.swift
//  SpacemanTests
//
//  The machinery a reader of the Spaces Bars reads on: one reading at a time, stamped, kept for its session.
//

import XCTest
@testable import Spaceman

final class ReadingQueueTests: XCTestCase {

    private let readings = ReadingQueue(label: "test.readingQueue")
    private let subject = ReadingQueue.Subject(pid: 42, screens: [], labelsUnnamed: true)

    /// A read of `session` that waits for `release` before answering, read at `time`.
    private func held(by release: DispatchSemaphore, time: TimeInterval = 1)
        -> (Int, ReadingQueue.Subject, Bool) -> BarReading? {
        { session, _, _ in
            release.wait()
            return BarReading(session: session, time: time)
        }
    }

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

    /// Stamped as asked for before the read starts, and as answered once it is done.
    func testTheLatestReadingIsStampedWhenAskedForAndAnswered() {
        readings.begin(subject)
        let before = ProcessInfo.processInfo.systemUptime
        readings.request { session, _, _ in BarReading(session: session, time: 1) }
        let reading = readings.latest(waitingUpTo: 1)
        let after = ProcessInfo.processInfo.systemUptime
        XCTAssertGreaterThanOrEqual(reading.requested, before)
        XCTAssertGreaterThanOrEqual(reading.answered, reading.requested)
        XCTAssertLessThanOrEqual(reading.answered, after)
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

    /// A reading dropped by its read is left under way: nothing more is read.
    func testAReadingDroppedByItsReadIsLeftUnderWay() {
        readings.begin(subject)
        readings.request { _, _, _ in nil }
        _ = readings.latest(waitingUpTo: 0.05)
        var again = false
        readings.request { session, _, _ in
            again = true
            return BarReading(session: session)
        }
        _ = readings.latest(waitingUpTo: 0.05)
        XCTAssertFalse(again)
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
}
