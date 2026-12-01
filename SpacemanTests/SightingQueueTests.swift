//
//  SightingQueueTests.swift
//  SpacemanTests
//
//  The sightings on their way from the bar watcher's queue to the main thread: each taken once, oldest first, and a
//  wait for the one a frame needs that ends as it comes, or at its bound.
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
