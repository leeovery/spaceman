//
//  SpacesBarReaderTests.swift
//  SpacemanTests
//
//  The reader as it runs live, its read queue, read logic and clock together, over a fake Dock's Accessibility and a
//  fake WindowManager's.
//

import XCTest
@testable import Spaceman

final class SpacesBarReaderTests: XCTestCase {

    private var throwaway: ThrowawayDefaults!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        throwaway = ThrowawayDefaults(prefix: "SpacesBarReaderTests")
        defaults = throwaway.defaults
    }

    override func tearDown() {
        throwaway.discard()
        super.tearDown()
    }

    /// A request reads the Dock on the reader's own queue through its bar source's Accessibility, the spaces and names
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
        dock.shown = FakeDockAccessibility.Shown(
            bars: [.names(3)], missionControl: true, selected: [display: "103"],
            lists: [display: ["101", "102", "103"]])
        environment.source.ax = dock
        let reader = SpacesBarReader(environment: environment)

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
        dock.shown = FakeDockAccessibility.Shown(bars: [.names(3)], missionControl: true)
        environment.source.ax = dock
        let reader = SpacesBarReader(environment: environment)
        reader.begin(ReadingQueue.Subject(pid: FakeSystem.dockPID, screens: [FakeSystem.screen], labelsUnnamed: false))

        // Each reading takes three ticks of the clock, read 2, 5 and 8 seconds in.
        let versions = (1...3).map { _ in
            reader.request(remeasure: true) { _ in false }
            return reader.latest(waitingUpTo: 5).layoutsVersion
        }

        XCTAssertEqual(versions, [1, 1, 2])
    }

    /// The reader finds the bars as its bar source's finding has them, not as its host keeps them: a finding that
    /// finds none measures none, though the Dock shows a bar.
    func testTheReaderFindsTheBarsByItsBarSourcesFinding() {
        let system = FakeSystem(defaults: defaults)
        var environment = system.environment()
        let dock = FakeDockAccessibility { _ in [] }
        dock.shown = FakeDockAccessibility.Shown(bars: [.names(3)], missionControl: true)
        environment.source.ax = dock
        var found = 0
        environment.source.finding.bars = { _, ax in
            found += 1
            XCTAssertTrue(ax as AnyObject === dock)
            return []
        }
        let reader = SpacesBarReader(environment: environment)
        reader.begin(ReadingQueue.Subject(pid: FakeSystem.dockPID, screens: [FakeSystem.screen], labelsUnnamed: false))

        reader.request(remeasure: true) { _ in false }
        let reading = reader.latest(waitingUpTo: 5)

        XCTAssertEqual(found, 1)
        XCTAssertEqual(reading.layoutsVersion, 1)
        XCTAssertTrue(reading.layouts.isEmpty)
    }

    /// The reader reads on a queue of its own at the interactive QoS, named for its host from its app's bundle ID: the
    /// Dock's as it always was, so instruments and logs read as before.
    func testTheReaderReadsOnAQueueNamedForItsHost() {
        let spaceman = Constants.AppInfo.bundleId
        XCTAssertEqual(SpacesBarReader.queueLabel(reading: SpacesBarHost.dock.bundleID), "\(spaceman).dockReader")
        XCTAssertEqual(SpacesBarReader.queueLabel(reading: SpacesBarHost.windowManager.bundleID),
                       "\(spaceman).WindowManagerReader")

        let system = FakeSystem(defaults: defaults)
        var environment = system.environment()
        let dock = FakeDockAccessibility { _ in [] }
        dock.shown = FakeDockAccessibility.Shown(bars: [.names(3)], missionControl: true)
        environment.source.ax = dock
        let lock = NSLock()
        var queue: (label: String, qos: qos_class_t)?
        environment.spaceOrder = { _ in
            lock.lock()
            queue = (String(cString: __dispatch_queue_get_label(nil)), qos_class_self())
            lock.unlock()
            return []
        }
        let reader = SpacesBarReader(environment: environment)
        reader.begin(ReadingQueue.Subject(pid: FakeSystem.dockPID, screens: [FakeSystem.screen], labelsUnnamed: false))
        reader.request(remeasure: true) { _ in false }
        _ = reader.latest(waitingUpTo: 5)

        lock.lock()
        defer { lock.unlock() }
        XCTAssertEqual(queue?.label, "\(spaceman).dockReader")
        XCTAssertEqual(queue?.qos, QOS_CLASS_USER_INTERACTIVE)
    }

    /// A host's normaliser makes the rects a layout holds, its buttons' and its add button's, but never the positions
    /// a shift is told by: over a Dock whose frames a normaliser centres on their origins, a read after the measure
    /// finds no shift, though its rects sit half a thumbnail left of Accessibility's frames, and the thumbnails sliding
    /// together are a shift by as far as Accessibility has them slide.
    func testANormalisersRectsNeverMakeAShiftOfTheirOwn() throws {
        let dock = FakeDockAccessibility { _ in ["101", "102", "103"] }
        dock.shown = FakeDockAccessibility.Shown(bars: [.thumbnails(3)], missionControl: true)
        let centred = { (frame: CGRect) in frame.offsetBy(dx: -frame.width / 2, dy: -frame.height / 2) }
        var source = BarSource.dock(through: dock)
        source.normaliser = RowNormaliser(row: { raw, _ in raw.map(centred) }, button: { raw, _ in centred(raw) })
        var follower = BarFollower(
            source: source,
            matcher: CaptionMatcher(geometry: DockGeometry(), labelHeight: FakeText.labelHeight,
                                    spaceOrder: { _ in ["101", "102", "103"] }, storedNames: { TraceRun.storedNames }))
        let subject = ReadingQueue.Subject(pid: FakeSystem.dockPID, screens: [FakeSystem.screen], labelsUnnamed: false)
        func read(at time: TimeInterval) -> (reading: BarReading, change: BarFollower.Change?) {
            follower.read(
                session: 1, subject: subject, remeasure: true, force: false, follows: { _ in false }, at: time)
        }

        let measured = read(at: 0)
        let layout = try XCTUnwrap(measured.reading.layouts.first)
        XCTAssertEqual(layout.buttons.map(\.frame), DockBar.thumbnails(3).frames.map(centred))
        XCTAssertEqual(layout.addButton, centred(DockBar.thumbnails(3).addButton))
        let followed = read(at: 0.1)
        XCTAssertNil(followed.change)
        XCTAssertEqual(followed.reading.layoutsVersion, 1)

        dock.shown.bars = [.thumbnails(3, dx: 87)]
        let slid = read(at: 0.2)
        guard case .shifted(let dx)? = slid.change else {
            return XCTFail("no shift but \(String(describing: slid.change))")
        }
        XCTAssertEqual(dx, 87)
        XCTAssertEqual(slid.reading.layouts.first?.buttons.map(\.frame),
                       DockBar.thumbnails(3, dx: 87).frames.map(centred))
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

    // MARK: - WindowManager

    /// The spaces of a bar of `count` desktops, by place.
    private func spaces(_ count: Int) -> [String] {
        (1...count).map { "\(100 + $0)" }
    }

    /// The environment of `system`, which the test keeps, as on WindowManager, read through `windowManager`, listing
    /// `count` spaces, every one labelled.
    private func windowManagersEnvironment(
        _ windowManager: FakeWindowManagerAccessibility, spaces count: Int, of system: FakeSystem
    ) -> TrackerEnvironment {
        system.host = .windowManager
        var environment = system.environment()
        let spaces = spaces(count)
        environment.spaceOrder = { _ in spaces }
        environment.storedNames = { [:] }
        environment.source.ax = windowManager
        return environment
    }

    private let windowManagersSubject = ReadingQueue.Subject(
        pid: FakeWindowManagerAccessibility.pid, screens: [FakeSystem.screen], labelsUnnamed: true)

    /// The reader built by WindowManager's own source, on its queue, reads its names row at 16 as B0's probe found it,
    /// through the source's finding and normaliser: the bar's group as it is, on the screen holding its foot, though
    /// its names reach above it; each name the rect about its centre, its label 53pt below that; the current desktop
    /// selected; no button that adds a desktop.
    func testWindowManagersReaderReadsItsNamesRowAsItsSourceHasIt() throws {
        let windowManager = FakeWindowManagerAccessibility()
        let names = WindowManagerBar.names(16)
        windowManager.shown = .init(bars: [names], selected: [FakeSystem.screen.displayID: 14])
        let system = FakeSystem(defaults: defaults)
        var environment = windowManagersEnvironment(windowManager, spaces: 16, of: system)
        environment.now = TickingClock().now
        let make = try XCTUnwrap(environment.source.makeReader)
        let reader = make(environment)

        reader.begin(windowManagersSubject)
        reader.request(remeasure: true) { _ in false }
        let reading = reader.latest(waitingUpTo: 5)

        let layout = try XCTUnwrap(reading.layouts.first)
        XCTAssertEqual(reading.layouts.count, 1)
        XCTAssertEqual(layout.frame, CGRect(x: 0, y: 0, width: 2560, height: 40))
        XCTAssertEqual(layout.screen, FakeSystem.screen.frame)
        XCTAssertEqual(layout.buttons.map(\.frame), names.buttonFrames.map { $0.centredOnOrigin() })
        XCTAssertEqual(layout.buttons.map(\.title), names.titles)
        XCTAssertEqual(layout.firstButtonX, 586.5)
        XCTAssertEqual(layout.lastButtonX, 1970)
        XCTAssertEqual(layout.captions.map(\.centre), names.buttonFrames.map { CGPoint(x: $0.minX, y: 20.5) })
        XCTAssertEqual(layout.captions.map(\.name), names.titles)
        XCTAssertEqual(layout.spaceIDs, spaces(16))
        XCTAssertEqual(reading.selected, [14])
        XCTAssertNil(layout.addButton)
        XCTAssertNil(reading.mismatch)
    }

    /// Over the fake reader, its read timed by the fake WindowManager's calls: 15's thumbnails, read as measured,
    /// are moved to where the film has them, their captions under them, and the strip sliding back from where it was
    /// entered at x 600 is a shift by as far as Accessibility has it slide, its rects moved with it, as the measure
    /// would place them.
    func testFifteensThumbnailsAreReadWhereTheFilmHasThemAndSlideBackAsAShift() throws {
        let windowManager = FakeWindowManagerAccessibility()
        let entered = WindowManagerBar.thumbnails(15, dx: 456)
        windowManager.shown.bars = [entered]
        let system = FakeSystem(defaults: defaults)
        let environment = windowManagersEnvironment(windowManager, spaces: 15, of: system)
        let reader = FakeWindowManagerReader(environment: environment, accessibility: windowManager)
        var notes: [String] = []
        reader.onRead = { notes.append($0) }
        let normalised = { (bar: WindowManagerBar) in
            RowNormaliser.windowManager.rects(of: bar.buttonFrames, on: bar.frame)
        }

        reader.begin(windowManagersSubject)
        reader.request(remeasure: false) { _ in false }
        let measured = try XCTUnwrap(reader.latest(waitingUpTo: 0.01).layouts.first)
        XCTAssertEqual(measured.buttons.map(\.frame), normalised(entered))
        XCTAssertEqual(measured.buttons.first?.frame.midX ?? 0, 600 - 0.75, accuracy: 1e-9)
        XCTAssertEqual(measured.captions.map(\.centre.x), measured.buttons.map(\.frame.midX))

        reader.show { $0.bars = [.thumbnails(15)] }
        reader.request(remeasure: false) { _ in false }
        let slid = try XCTUnwrap(reader.latest(waitingUpTo: 0.01).layouts.first)

        XCTAssertEqual(notes, ["window manager measures", "window manager answers in 1ms",
                               "window manager moves the layout -456.0"])
        for (rect, expected) in zip(slid.buttons.map(\.frame), normalised(.thumbnails(15))) {
            XCTAssertEqual(rect.minX, expected.minX, accuracy: 1e-9)
        }
        XCTAssertEqual(slid.buttons.first?.frame.midX ?? 0, 143.2, accuracy: 0.1)
    }

    /// With two displays, WindowManager listing first the second's bar, a single desktop, as on the owner's Mac: the
    /// main display's strip sliding back from where it was entered at x 600, its thumbnails not followed one by one,
    /// is seen in the next read as a shift of its own bar, moved as far as Accessibility has it slide, the other bar
    /// left as it was.
    func testAStripSlidingOnABarListedAfterAnotherIsAShiftOfThatBar() throws {
        let windowManager = FakeWindowManagerAccessibility()
        let other = WindowManagerBar.names(1, on: FakeSystem.builtIn)
        windowManager.shown.bars = [other, .thumbnails(15, dx: 456)]
        let system = FakeSystem(defaults: defaults, screens: [FakeSystem.screen, FakeSystem.builtIn])
        let environment = windowManagersEnvironment(windowManager, spaces: 15, of: system)
        let reader = FakeWindowManagerReader(environment: environment, accessibility: windowManager)
        var notes: [String] = []
        reader.onRead = { notes.append($0) }
        let subject = ReadingQueue.Subject(
            pid: FakeWindowManagerAccessibility.pid, screens: [FakeSystem.screen, FakeSystem.builtIn],
            labelsUnnamed: true)

        reader.begin(subject)
        reader.request(remeasure: false) { _ in false }
        let measured = reader.latest(waitingUpTo: 0.01).layouts
        XCTAssertEqual(measured.map(\.displayID), [FakeSystem.builtIn.displayID, FakeSystem.screen.displayID])
        XCTAssertEqual(measured.last?.buttons.first?.frame.midX ?? 0, 600 - 0.75, accuracy: 1e-9)

        reader.show { $0.bars = [other, .thumbnails(15)] }
        reader.request(remeasure: false) { _ in false }
        let slid = reader.latest(waitingUpTo: 0.01).layouts

        XCTAssertEqual(notes.filter { $0.contains("measures") }.count, 1)
        XCTAssertEqual(notes.last, "window manager moves the layout -456.0")
        XCTAssertEqual(slid.first?.buttons.map(\.frame), measured.first?.buttons.map(\.frame))
        XCTAssertEqual(slid.last?.buttons.first?.frame.midX ?? 0, 143.2, accuracy: 0.1)
    }

    /// With two displays, the second's bar listed first, and WindowManager making the main display's buttons afresh as
    /// its names grow into thumbnails (R70, unknown): the first name no longer answering, the main bar is measured
    /// again in the next read, its thumbnails found, rather than taken as unmoved until the periodic measure.
    func testABarWhoseFirstButtonNoLongerAnswersIsMeasuredAgain() throws {
        let windowManager = FakeWindowManagerAccessibility()
        let other = WindowManagerBar.names(1, on: FakeSystem.builtIn)
        windowManager.shown.bars = [other, .names(15)]
        let system = FakeSystem(defaults: defaults, screens: [FakeSystem.screen, FakeSystem.builtIn])
        let environment = windowManagersEnvironment(windowManager, spaces: 15, of: system)
        let reader = FakeWindowManagerReader(environment: environment, accessibility: windowManager)
        var notes: [String] = []
        reader.onRead = { notes.append($0) }
        let subject = ReadingQueue.Subject(
            pid: FakeWindowManagerAccessibility.pid, screens: [FakeSystem.screen, FakeSystem.builtIn],
            labelsUnnamed: true)

        reader.begin(subject)
        reader.request(remeasure: false) { _ in false }
        XCTAssertEqual(reader.latest(waitingUpTo: 0.01).layouts.last?.frame.height, 40)

        reader.show { $0.bars = [other, .thumbnails(15)] }
        windowManager.remakesButtons(on: FakeSystem.screen.displayID)
        reader.request(remeasure: false) { _ in false }
        let grown = reader.latest(waitingUpTo: 0.01).layouts

        XCTAssertEqual(notes.filter { $0.contains("measures") }.count, 2, "measured again at once")
        XCTAssertEqual(grown.last?.frame.height, 146)
        XCTAssertEqual(grown.last?.buttons.count, 15)
    }

    /// 16's magnified row, as the probe read it, is read where Accessibility centres it, unmoved, a caption under each
    /// thumbnail, and is a bar of thumbnails the reader follows one by one until it is known not to magnify.
    func testSixteensMagnifiedRowIsReadAsAccessibilityCentresIt() throws {
        let windowManager = FakeWindowManagerAccessibility()
        let magnified = WindowManagerBar.thumbnails(16)
        windowManager.shown.bars = [magnified]
        let system = FakeSystem(defaults: defaults)
        let environment = windowManagersEnvironment(windowManager, spaces: 16, of: system)
        let reader = FakeWindowManagerReader(environment: environment, accessibility: windowManager)
        let follows = BarMagnification(geometry: environment.source.geometry).follows

        reader.begin(windowManagersSubject)
        reader.request(remeasure: false, follows: follows)
        let layout = try XCTUnwrap(reader.latest(waitingUpTo: 0.01).layouts.first)

        XCTAssertTrue(follows(layout))
        XCTAssertEqual(layout.buttons.map(\.frame), magnified.buttonFrames.map { $0.centredOnOrigin() })
        XCTAssertEqual(layout.captions.count, 16)
        XCTAssertNil(layout.addButton)
    }

    /// The readers, their queue and the caption matching take the spaces' order, the names stored and the clock from
    /// the environment, so a test's stand in for the window server's, the store's and the uptime: nowhere in the app
    /// but where the live environment is made, and the few that keep the time of what they draw, record or sample, are
    /// they asked of the system.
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
                "MissionControlSwipeTracker.swift", "CloseStartWatch.swift",
            ]), [], "the time")
    }
}
