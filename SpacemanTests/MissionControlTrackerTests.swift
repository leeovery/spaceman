//
//  MissionControlTrackerTests.swift
//  SpacemanTests
//

import AppKit
import XCTest
@testable import Spaceman

/// The tracker built on fakes, moved only by what the test drives.
final class MissionControlTrackerTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!
    private var system: FakeSystem!
    private let overlay = FakeLabelDrawing()
    private let swipe = FakeSwipeSource()
    private let reader = FakeBarReader()
    private let clock = FakeFrameClock()

    override func setUp() {
        super.setUp()
        suiteName = "MissionControlTrackerTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.set(true, forKey: MissionControlLabelStyle.namesShownKey)
        system = FakeSystem(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func makeLabels() -> MissionControlLabels {
        MissionControlLabels(
            environment: system.environment(), overlay: overlay, swipe: swipe, reader: reader, clock: clock)
    }

    func testATrackerOnFakesStartsNothingUntilDriven() {
        let labels = makeLabels()

        XCTAssertFalse(labels.isTracking)
        XCTAssertEqual(swipe.starts, 0)
        XCTAssertFalse(clock.isRunning)
        XCTAssertEqual(system.trustAsked, 0)
        XCTAssertEqual(system.appsAsked, [])
        XCTAssertEqual(reader.begins.count, 0)
        XCTAssertEqual(overlay.prepared, [])
        XCTAssertEqual(system.main.pending.count, 0)
        XCTAssertEqual(system.background.pending.count, 0)
    }

    func testATrackerOnFakesTracksMissionControlAndTicksOnThemAlone() {
        let labels = makeLabels()

        labels.missionControlBegan(at: system.now)

        XCTAssertTrue(labels.isTracking)
        XCTAssertEqual(reader.begins.map(\.dockPID), [FakeSystem.dockPID])
        XCTAssertEqual(overlay.prepared, [[FakeSystem.screen.frame]])
        XCTAssertTrue(clock.isRunning)

        system.now += clock.frameDuration
        clock.frame(target: system.now + clock.frameDuration)

        // Beginning ticks once; the Dock has answered neither, so the labels wait hidden.
        XCTAssertEqual(reader.requests.count, 2)
        XCTAssertEqual(overlay.hides, 2)
        XCTAssertEqual(overlay.renders.count, 0)
        // With the recording off, nothing but the Dock is looked for and nothing is noted.
        XCTAssertEqual(system.appsAsked, ["com.apple.dock"])
        XCTAssertEqual(system.notes, [])
    }

    func testTheSwipeSourcesSwipesClicksAndDropsReachTheTracker() {
        system.isRecording = true
        let labels = makeLabels()

        swipe.onSwipe?()
        XCTAssertTrue(labels.isTracking)

        swipe.onClick?(CGPoint(x: 10, y: 20))
        XCTAssertTrue(system.notes.contains { $0.text == "click at 10,20" })

        swipe.onDrop?(CGPoint(x: 30, y: 40))
        XCTAssertTrue(system.notes.contains { $0.text == "drop at 30,40" })
        XCTAssertEqual(reader.remeasuresSoon, 1)
    }
}
