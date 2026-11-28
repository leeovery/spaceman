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
            environment: system.environment(), overlay: overlay, swipe: swipe, reader: reader,
            clock: { [clock] _ in clock })
    }

    func testATrackerOnFakesStartsNothingUntilDriven() {
        let labels = makeLabels()

        XCTAssertFalse(labels.isTracking)
        XCTAssertEqual(swipe.starts, 0)
        XCTAssertFalse(clock.isRunning)
        XCTAssertEqual(system.trustAsked, 0)
        XCTAssertEqual(system.appsAsked, [])
        XCTAssertEqual(reader.begun, [])
        XCTAssertEqual(overlay.prepared, [])
        XCTAssertNotNil(swipe.onSwipe)
    }

    func testATrackerOnFakesTracksMissionControlAndTicksOnThemAlone() {
        let labels = makeLabels()

        labels.missionControlBegan(at: system.now)

        XCTAssertTrue(labels.isTracking)
        XCTAssertEqual(system.appsAsked, ["com.apple.dock"])
        XCTAssertEqual(reader.begun, [FakeSystem.dockPID])
        XCTAssertEqual(overlay.prepared, [[FakeSystem.screen.frame]])
        XCTAssertTrue(clock.isRunning)

        system.now += clock.frameDuration
        labels.tick()

        // Beginning ticks once; the Dock has answered neither, so the labels wait hidden.
        XCTAssertEqual(reader.requests, 2)
        XCTAssertEqual(overlay.hides, 2)
        XCTAssertEqual(overlay.rendered.count, 0)
    }
}

/// The system as a tracker test has it: one screen, the Dock running, Accessibility granted, nothing named or kept.
final class FakeSystem {
    static let dockPID: pid_t = 4242
    static let screen = ScreenInfo(
        frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), displayID: 1, uuid: "FAKE-SCREEN", scale: 2)

    var now: TimeInterval = 1000
    var mouseLocation = NSPoint(x: 1280, y: 720)
    private(set) var trustAsked = 0
    private(set) var appsAsked: [String] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func environment() -> TrackerEnvironment {
        TrackerEnvironment(
            now: { [unowned self] in self.now },
            mouseLocation: { [unowned self] in self.mouseLocation },
            axPoint: { CGPoint(x: $0.x, y: Self.screen.frame.maxY - $0.y) },
            isTrusted: { [unowned self] in
                self.trustAsked += 1
                return true
            },
            runningApp: { [unowned self] bundleID in
                self.appsAsked.append(bundleID)
                guard bundleID == "com.apple.dock" else { return nil }
                return (Self.dockPID, AXUIElementCreateApplication(Self.dockPID))
            },
            screens: { [Self.screen] },
            currentSpaceIDs: { [] },
            spaceOrder: { _ in [] },
            displaysShareSpaces: { false },
            spacesBarIsInDock: true,
            defaults: self.defaults,
            labelStyle: { .spaceColors },
            storedNames: { [:] },
            backgrounds: { [:] },
            captureLooks: { _, _, _ in nil },
            captureStrip: { _, _, _, _ in nil },
            saveMagnification: { _ in },
            saveStrip: { _, _ in },
            saveLooks: { _, _ in },
            spacesReordered: {})
    }
}

final class FakeBarReader: BarReader {
    var reading = DockReader.Reading()
    private(set) var begun: [pid_t] = []
    private(set) var requests = 0

    func begin(dockPID: pid_t, screens: [ScreenInfo], labelsUnnamed: Bool) {
        begun.append(dockPID)
    }

    func end() {}

    func latest(waitingUpTo timeout: TimeInterval) -> DockReader.Reading {
        reading
    }

    func request(remeasure: Bool, magnification: BarMagnification) {
        requests += 1
    }

    func remeasureSoon() {}
}

final class FakeLabelDrawing: LabelDrawing {
    private(set) var prepared: [[CGRect]] = []
    private(set) var rendered: [[MissionControlLabel]] = []
    private(set) var hides = 0

    var isShowing: Bool { false }
    var debugState: String { "" }

    func render(_ labels: [MissionControlLabel], retraction: CGFloat, slide: TimedSlide?, redrawing: Bool) {
        rendered.append(labels)
    }

    func prepare(screens: [CGRect]) {
        prepared.append(screens)
    }

    func hide() {
        hides += 1
    }

    func close() {}

    func showOnEveryDesktop(_ every: Bool) {}

    func layerState(for screen: CGRect) -> String { "" }

    func drawnLabels(at time: TimeInterval) -> [DrawnLabel] { [] }
}

final class FakeSwipeSource: SwipeSource {
    var state = MissionControlSwipeTracker.State.idle
    var gesture = 0
    var gestureStart: CGFloat = 1
    var isGestureActive = false
    var pressedAt: CGPoint?
    var onSwipe: (() -> Void)?
    var onClick: ((CGPoint) -> Void)?
    var onDrop: ((CGPoint) -> Void)?
    var currentRetraction: () -> CGFloat = { 1 }
    private(set) var starts = 0

    func start() {
        starts += 1
    }

    func stop() {}

    func settle() {
        state = .idle
        isGestureActive = false
    }
}

final class FakeFrameClock: FrameTicking {
    var targetTime: TimeInterval?
    var frameDuration: TimeInterval = 1.0 / 60
    private(set) var isRunning = false

    func start() {
        isRunning = true
    }

    func stop() {
        isRunning = false
    }
}
