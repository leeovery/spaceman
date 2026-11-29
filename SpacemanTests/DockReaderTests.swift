//
//  DockReaderTests.swift
//  SpacemanTests
//
//  The Dock reader as it runs live, its read queue, read logic and clock together, over a fake Dock's Accessibility.
//

import XCTest
@testable import Spaceman

final class DockReaderTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "DockReaderTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    /// A request reads the Dock on the reader's own queue through the Accessibility it was given, the spaces and names
    /// its environment's: the latest reading has what it measured, stamped by the environment's clock as asked for, as
    /// read and as answered, in that order.
    func testARequestReadsTheDockOnItsQueueStampedByTheEnvironmentsClock() {
        let system = FakeSystem(defaults: defaults)
        let clock = TickingClock()
        var environment = system.environment()
        environment.now = clock.now
        environment.spaceOrder = { _ in ["101", "102", "103"] }
        environment.storedNames = { TraceRun.storedNames }
        let display = FakeSystem.screen.displayID
        let dock = FakeDockAccessibility { _ in [] }
        dock.shown = FakeDockReader.Shown(
            bars: [.names(3)], missionControl: true, selected: [display: "103"],
            lists: [display: ["101", "102", "103"]])
        let reader = DockReader(environment: environment, ax: dock)

        reader.begin(ReadingQueue.Subject(pid: FakeSystem.dockPID, screens: [FakeSystem.screen], labelsUnnamed: false))
        reader.request(remeasure: true, follows: BarMagnification(geometry: environment.source.geometry).follows)
        let reading = reader.latest(waitingUpTo: 5)

        XCTAssertEqual(reading.session, 1)
        XCTAssertEqual([reading.requested, reading.time, reading.answered], [1, 2, 3])
        XCTAssertEqual(reading.layoutsVersion, 1)
        XCTAssertEqual(reading.layouts.first?.captions.map(\.name), ["Mail", "Code", "Music"])
        XCTAssertEqual(reading.selected, [2])
    }

    /// The reader measures the bars afresh as often as its environment's bar source has it, and follows them between.
    func testTheReaderMeasuresAfreshAsOftenAsItsBarSourceHasIt() {
        let system = FakeSystem(defaults: defaults)
        let clock = TickingClock()
        var environment = system.environment()
        environment.now = clock.now
        environment.spaceOrder = { _ in ["101", "102", "103"] }
        environment.storedNames = { TraceRun.storedNames }
        environment.source.measureInterval = 4
        let dock = FakeDockAccessibility { _ in [] }
        dock.shown = FakeDockReader.Shown(bars: [.names(3)], missionControl: true)
        let reader = DockReader(environment: environment, ax: dock)
        reader.begin(ReadingQueue.Subject(pid: FakeSystem.dockPID, screens: [FakeSystem.screen], labelsUnnamed: false))

        // Each reading takes three ticks of the clock, read 2, 5 and 8 seconds in.
        let versions = (1...3).map { _ in
            reader.request(remeasure: true) { _ in false }
            return reader.latest(waitingUpTo: 5).layoutsVersion
        }

        XCTAssertEqual(versions, [1, 1, 2])
    }

    /// A bar is on the screen holding the middle of its bottom edge: one slid up off the primary is the primary's, not
    /// a bar at rest on a display above it, and one on no screen is measured on none.
    func testABarIsOnTheScreenHoldingTheMiddleOfItsBottomEdge() {
        let above = ScreenInfo(
            frame: CGRect(x: 0, y: -1117, width: 1728, height: 1117), displayID: 3, uuid: "FAKE-ABOVE", scale: 2)
        let screens = [FakeSystem.screen, above, FakeSystem.builtIn]
        func screen(_ bar: CGRect) -> String? { BarFollower.screen(holding: bar, among: screens)?.uuid }

        XCTAssertEqual(screen(CGRect(x: 0, y: 0, width: 2560, height: 40)), "FAKE-SCREEN")
        XCTAssertEqual(screen(CGRect(x: 0, y: -40, width: 2560, height: 40)), "FAKE-SCREEN")
        XCTAssertEqual(screen(CGRect(x: 0, y: -1117, width: 1728, height: 40)), "FAKE-ABOVE")
        XCTAssertEqual(screen(CGRect(x: 2560, y: 868, width: 1728, height: 72)), "FAKE-BUILT-IN")
        XCTAssertNil(screen(CGRect(x: 9000, y: 9000, width: 100, height: 40)))
    }

    /// The readers, their queue and the caption matching take the spaces' order, the names stored and the clock from
    /// the environment, so a test's stand in for the window server's, the store's and the uptime: nowhere in the app
    /// but where the live environment is made, and the few that keep the time of what they draw or record, are they
    /// asked of the system.
    func testNoReaderAsksTheSystemForTheSpacesTheNamesOrTheTime() throws {
        XCTAssertEqual(try AppSources.lines(
            matching: [#"SpaceOrder\.orderedSpaceIDs\b"#], outside: ["TrackerEnvironment.swift", "SpaceOrder.swift"]),
            [], "the spaces' order")
        XCTAssertEqual(try AppSources.lines(
            matching: [#"SpaceNameStore\.shared\b"#],
            outside: ["TrackerEnvironment.swift", "SpaceNameStore.swift", "StatusBar.swift"]), [], "the names stored")
        XCTAssertEqual(try AppSources.lines(
            matching: [#"ProcessInfo\.processInfo\.systemUptime\b"#],
            outside: [
                "TrackerEnvironment.swift", "FrameClock.swift", "WindowServerEvents.swift", "SpacesBarProbe.swift",
                "MissionControlCaptionLook.swift", "MissionControlCaptionWatcher.swift",
                "MissionControlLabelOverlay.swift", "MissionControlMotionRecorder.swift",
                "MissionControlSwipeTracker.swift",
            ]), [], "the time")
    }
}
