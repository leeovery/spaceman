//
//  SightingQueueTests.swift
//  SpacemanTests
//
//  The sightings on their way from the bar watcher's queue to the main thread: each taken once, oldest first, and a
//  wait for the one a frame needs that ends as it comes, or at its bound; and when an idle frame's sighting showed.
//

import XCTest
@testable import Spaceman

final class SightingQueueTests: XCTestCase {

    private let sightings = SightingQueue()

    private func sighting(shownAt shown: TimeInterval) -> BarSighting {
        BarSighting(offset: -1, shown: shown, delivered: shown)
    }

    /// Adds a sighting shown at `shown` from another thread, `after` from now.
    private func adds(shownAt shown: TimeInterval, after delay: TimeInterval) {
        let added = sighting(shownAt: shown)
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + delay) { [sightings] in
            sightings.add(added)
        }
    }

    func testSightingsAreTakenOnceOldestFirst() {
        sightings.add(sighting(shownAt: 1))
        sightings.add(sighting(shownAt: 2))

        XCTAssertEqual(sightings.take(shownFrom: 0, waitingUpTo: 0).map(\.shown), [1, 2])
        XCTAssertEqual(sightings.take(shownFrom: 0, waitingUpTo: 0), [])
    }

    /// One shown at the time expected or later already added, even taken: no wait, however long the bound.
    func testNoWaitOnceTheExpectedSightingHasCome() {
        sightings.add(sighting(shownAt: 2))
        _ = sightings.take(shownFrom: 0, waitingUpTo: 0)
        let started = ProcessInfo.processInfo.systemUptime

        XCTAssertEqual(sightings.take(shownFrom: 2, waitingUpTo: 1), [])
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 0.1)
    }

    /// The sighting expected comes from the stream's queue during the wait: the wait ends as it comes, long before
    /// its bound, with it and the older one waiting.
    func testTheWaitEndsWhenTheExpectedSightingComes() {
        sightings.add(sighting(shownAt: 1))
        adds(shownAt: 2, after: 0.001)
        let started = ProcessInfo.processInfo.systemUptime

        XCTAssertEqual(sightings.take(shownFrom: 2, waitingUpTo: 1).map(\.shown), [1, 2])
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 0.5)
    }

    /// Nothing shown at the time expected comes: the wait gives up at its bound, 4ms, with what came before.
    func testTheWaitGivesUpAtItsBound() {
        sightings.add(sighting(shownAt: 1))
        let started = ProcessInfo.processInfo.systemUptime

        XCTAssertEqual(sightings.take(shownFrom: 2, waitingUpTo: 0.004).map(\.shown), [1])
        let waited = ProcessInfo.processInfo.systemUptime - started
        XCTAssertGreaterThanOrEqual(waited, 0.004)
        XCTAssertLessThan(waited, 0.1)
    }
}

final class IdleSightingStampTests: XCTestCase {

    private let refresh = 1.0 / 60

    /// When an idle frame stamped `stamped`, delivered `delay` after the last frame shown at 100, stands for the row,
    /// the stream sending 60 a second.
    private func shown(stamped: TimeInterval, deliveredAfter delay: TimeInterval) -> TimeInterval? {
        BarWatcher.idleShown(stamped: stamped, delivered: 100 + delay, after: 100, frameRate: 60)
    }

    /// An idle frame stamped with its own refresh, later than the last frame: that stands.
    func testAnIdleFrameStampedLaterKeepsItsStamp() {
        XCTAssertEqual(shown(stamped: 100 + refresh, deliveredAfter: refresh - 0.004), 100 + refresh)
    }

    /// Stamped with the last complete frame's time, it is taken at the stream's latest refresh its delivery is past,
    /// never at the delivery: delivered 4.2ms after the second refresh, it stands for the second, so a frame waiting
    /// for the third's complete frame isn't let off by it.
    func testAnIdleFrameStampedAsTheLastIsTakenAtTheRefreshItsDeliveryIsPast() throws {
        let stamped = try XCTUnwrap(shown(stamped: 100, deliveredAfter: 2 * refresh + 0.0042))
        XCTAssertEqual(stamped, 100 + 2 * refresh, accuracy: 1e-9)
    }

    /// Delivered within a refresh of the last frame, stamped as it or earlier: it tells nothing newer, and isn't
    /// handed on.
    func testAnIdleFrameWithinARefreshOfTheLastIsNothingNew() {
        XCTAssertNil(shown(stamped: 100, deliveredAfter: refresh - 0.004))
        XCTAssertNil(shown(stamped: 99.99, deliveredAfter: 0.012))
    }
}
