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

    // MARK: - Readings

    private func namesRow(_ count: Int) -> BarLayout {
        DockBar.names(count).layout(spaces: (1...count).map(String.init), labelsUnnamed: true, storedNames: [:])
    }

    func testTheFakeReaderStampsItsAnswersAsTheDockReaderDoes() {
        let bar = namesRow(3)
        reader.begin(dockPID: FakeSystem.dockPID, screens: system.screens, labelsUnnamed: true)

        reader.answer(layouts: [bar], barFrame: bar.frame, selected: [0], at: 5, latency: 0.001, measured: true)
        XCTAssertEqual(reader.reading.session, 1)
        XCTAssertEqual(reader.reading.time, 5)
        XCTAssertEqual(reader.reading.requested, 5)
        XCTAssertEqual(reader.reading.answered, 5.001)
        XCTAssertEqual(reader.reading.layoutsVersion, 1)
        XCTAssertEqual(reader.reading.selected, [0])

        // Following the bar as measured is no new measurement.
        reader.answer(layouts: [bar], barFrame: bar.frame, selected: [0], at: 5.02, measured: false)
        XCTAssertEqual(reader.reading.layoutsVersion, 1)
        reader.answer(layouts: [bar], barFrame: bar.frame, selected: [0], at: 5.04, measured: true)
        XCTAssertEqual(reader.reading.layoutsVersion, 2)

        // A session counts its measurements afresh.
        reader.end()
        reader.begin(dockPID: FakeSystem.dockPID, screens: system.screens, labelsUnnamed: true)
        reader.answer(layouts: [bar], barFrame: bar.frame, selected: [0], at: 6, measured: true)
        XCTAssertEqual(reader.reading.session, 3)
        XCTAssertEqual(reader.reading.layoutsVersion, 1)
    }

    func testATrackerDrawsTheBarTheReaderAnswers() {
        let labels = makeLabels()
        let bar = namesRow(3)
        labels.missionControlBegan(at: system.now)

        system.now += clock.frameDuration
        reader.answer(layouts: [bar], barFrame: bar.frame, selected: [nil], at: system.now, measured: true)
        clock.frame(target: system.now + clock.frameDuration)

        XCTAssertEqual(overlay.renders.last?.labels.map(\.key), ["1", "2", "3"])
        XCTAssertEqual(labels.restingLayouts.map(\.buttons.count), [3])
    }

    // MARK: - Running

    func testTurningTheLabelsOnListensPollsAndRecordsAndTurningThemOffUndoesIt() {
        let labels = makeLabels()

        labels.start()
        labels.start()

        XCTAssertTrue(labels.isRunning)
        XCTAssertNotNil(system.windowServerHandler)
        // The window server's events catch every open: the poll is only a safety net.
        XCTAssertEqual(system.polls.map(\.interval), [1])
        XCTAssertEqual(swipe.starts, 1)
        XCTAssertEqual(system.recorderStarts, 1)

        labels.stop()

        XCTAssertFalse(labels.isRunning)
        XCTAssertEqual(system.polls.map(\.stopped), [true])
        XCTAssertEqual(swipe.stops, 1)
        XCTAssertEqual(swipe.starts, 1)
        XCTAssertEqual(system.recorderStops, 1)
        XCTAssertEqual(overlay.closes, 1)
    }

    func testWithoutTheWindowServersEventsTheLabelsPollEvery50ms() {
        system.takesWindowServerEvents = false
        let labels = makeLabels()

        labels.start()

        XCTAssertEqual(system.polls.map(\.interval), [0.05])
    }

    func testTheWindowServersEventsReachRunningLabels() {
        let labels = makeLabels()
        labels.start()

        system.post(WindowServerEvents.missionControlBegan)

        XCTAssertTrue(labels.isTracking)
    }

    func testRunningLabelsAskForScreenRecordingOnceWhenTheNativeLookNeedsIt() {
        system.needsScreenRecording = true
        let labels = makeLabels()

        labels.start()
        labels.stop()
        labels.start()

        XCTAssertEqual(system.screenRecordingRequests, 1)
    }

    func testASwitchOfSpaceHasRunningLabelsReadWhatTheScreensShowOnceTheRunLoopTurns() {
        system.labelStyle = .nativeLook
        let labels = makeLabels()
        labels.start()
        XCTAssertEqual(system.backgroundReads, 1)

        system.currentSpaceIDs = ["7"]
        labels.activeSpaceChanged()

        XCTAssertEqual(labels.currentSpaceIDs, ["7"])
        XCTAssertEqual(system.backgroundReads, 1)
        system.main.drain()
        XCTAssertEqual(system.backgroundReads, 2)
    }

    func testASwitchOfSpaceHasLabelsThatAreOffReadNothing() {
        system.labelStyle = .nativeLook
        let labels = makeLabels()

        labels.activeSpaceChanged()
        system.main.drain()

        XCTAssertEqual(system.backgroundReads, 0)
    }

    func testAnEndedDockIsLookedForAfresh() {
        let labels = makeLabels()
        labels.start()
        labels.missionControlBegan(at: system.now)
        labels.endTracking()
        labels.missionControlBegan(at: system.now + 1)
        labels.endTracking()
        XCTAssertEqual(system.appsAsked, ["com.apple.dock"])

        labels.appTerminated(FakeSystem.dockPID)
        labels.missionControlBegan(at: system.now + 2)

        XCTAssertEqual(system.appsAsked, ["com.apple.dock", "com.apple.dock"])
    }

    func testResettingRunningLabelsEndsTrackingClosesTheWindowsAndListensForSwipesAfresh() {
        system.labelStyle = .nativeLook
        system.backgrounds = [CaptionLooks.screenKey(FakeSystem.screen.frame): "hills"]
        let labels = makeLabels()
        labels.start()
        labels.missionControlBegan(at: system.now)
        let reads = system.backgroundReads

        labels.reset(reason: "screens changed")

        XCTAssertFalse(labels.isTracking)
        XCTAssertEqual(reader.ends, 1)
        XCTAssertEqual(overlay.closes, 1)
        XCTAssertEqual(swipe.stops, 1)
        XCTAssertEqual(swipe.starts, 2)
        XCTAssertEqual(system.backgroundReads, reads)
        system.main.drain()
        XCTAssertEqual(system.backgroundReads, reads + 1)
    }

    func testTheWindowsOverTheBarsAreListedOffTheMainThreadAndNotedOnIt() {
        system.isRecording = true
        system.windows = [ListedWindow(
            layer: 20, owner: "Dock", pid: FakeSystem.dockPID, bounds: CGRect(x: 0, y: 0, width: 2560, height: 146),
            name: nil)]
        let labels = makeLabels()
        let noted = { (prefix: String) in self.system.notes.contains { $0.text.hasPrefix(prefix) } }

        labels.missionControlBegan(at: system.now)
        XCTAssertFalse(noted("windows over the bar"))
        system.background.drain()
        XCTAssertFalse(noted("windows over the bar"))
        system.main.drain()

        XCTAssertTrue(noted("windows over the bar (tracking began): 20 Dock 0,0,2560,146; +0 at layer 0"))
        XCTAssertTrue(noted("overlay level 21 would be: above the Dock's layer 20, below the menu bar's 24"))
    }
}
