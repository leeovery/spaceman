//
//  MissionControlTraceTests.swift
//  SpacemanTests
//
//  Golden traces of the Mission Control labels on macOS 26: scripted sessions driven through the tracker on fakes, a
//  frame at a time, with everything it draws and asks of the world written down and compared with the golden kept
//  for each script in `Traces`, as `GoldenTraces` keeps them and records them afresh.
//

import AppKit
import XCTest
@testable import Spaceman

// MARK: - Harness

/// The tracker on fakes, turned on as on macOS 26, driven through a script of what the user, the window server, the
/// trackpad and the Dock do, over fake time, with display frames 60 times a second, each a frame ahead of the screen.
/// Every moment driven, and all the tracker draws and asks then, is written to `log`. The debug recording stays off,
/// as it is but while debugging: with it on, the tracker has the Spaces Bars read by probes no fake stands in for.
final class TraceHarness {
    static let frameDuration: TimeInterval = 1.0 / 60
    /// How long the Dock takes to answer a reading.
    static let readingTime: TimeInterval = 0.001

    let system: FakeSystem
    let swipe = FakeSwipeSource()
    let clock = FakeFrameClock()
    let log: TraceLog
    private(set) var labels: MissionControlLabels!
    private let reader: TracingReader
    private var overlay: TracingOverlay!
    private var dock = DockState()
    /// The reader's session the Dock last answered in: a session's first answer is a measurement.
    private var answeredSession = 0
    /// The spaces Mission Control shows, left to right.
    private(set) var spaces: [String]
    private let start: TimeInterval
    private var nextFrame: TimeInterval
    private var lookCapturesDone = 0
    private var stripCapturesDone = 0

    /// What the Dock answers each frame: nothing while busy, else its bars as last measured and the first bar's frame
    /// now.
    private struct DockState {
        var answering = false
        var layouts: [BarLayout] = []
        var barFrame: CGRect?
        /// Whether the bars have been measured since the Dock last answered.
        var measured = false
    }

    /// Mail, Code and Music named and coloured, the rest never named; Music the current space.
    static let storedNames = [
        "101": SpaceNameInfo(spaceNum: 1, spaceName: "Mail", spaceLabel: "1", colorHex: "E5484D"),
        "102": SpaceNameInfo(spaceNum: 2, spaceName: "Code", spaceLabel: "2", colorHex: "3E63DD"),
        "103": SpaceNameInfo(spaceNum: 3, spaceName: "Music", spaceLabel: "3", colorHex: "30A46C"),
    ]

    /// `desktops` desktops, spaces 101 on, drawn in `style`, the labels turned on when the trace starts.
    init(defaults: UserDefaults, desktops: Int, style: MissionControlLabelStyle) {
        system = FakeSystem(defaults: defaults)
        system.labelStyle = style
        system.storedNames = Self.storedNames
        system.currentSpaceIDs = ["103"]
        system.backgrounds = [CaptionLooks.screenKey(FakeSystem.screen.frame): "hills"]
        start = system.now
        nextFrame = start + Self.frameDuration
        spaces = (1...desktops).map { "\(100 + $0)" }
        log = TraceLog(origin: start)
        reader = TracingReader(log: log)
        overlay = TracingOverlay(format: TraceFormat(log: log) { [unowned self] in self.labels.labelStyle })
        labels = MissionControlLabels(
            environment: tracingEnvironment(), overlay: overlay, swipe: swipe, reader: reader, clock: clock)
        step("labels on") { labels.start() }
    }

    /// The fake system's world as macOS 26 has it, its captures and what it keeps written to the trace.
    private func tracingEnvironment() -> TrackerEnvironment {
        var environment = system.environment()
        environment.spacesBarIsInDock = true
        let log = log
        let captureLooks = environment.captureLooks
        environment.captureLooks = { jobs, backgrounds, done in
            log.call("capture looks of " + jobs.flatMap(\.captions).map(\.name).joined(separator: ", "))
            captureLooks(jobs, backgrounds, done)
        }
        let captureStrip = environment.captureStrip
        environment.captureStrip = { displayID, screen, hovered, background, done in
            log.call("capture strip under \(hovered.covers) over \(background)")
            captureStrip(displayID, screen, hovered, background, done)
        }
        let saveMagnification = environment.saveMagnification
        environment.saveMagnification = { kept in
            log.call("keep " + kept.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
            saveMagnification(kept)
        }
        let saveStrip = environment.saveStrip
        environment.saveStrip = { strip, key in
            log.call("keep strip \(key)")
            saveStrip(strip, key)
        }
        let saveLooks = environment.saveLooks
        environment.saveLooks = { looks, file in
            log.call("keep \(looks.entries.count) looks in \(file)")
            saveLooks(looks, file)
        }
        let spacesReordered = environment.spacesReordered
        environment.spacesReordered = {
            log.call("names keep the spaces' new places")
            spacesReordered()
        }
        return environment
    }

    // MARK: Time

    /// Runs the display's frames until `ms` into the trace, and moves the time there.
    func wait(until ms: Double) {
        let target = start + ms / 1000
        precondition(target >= system.now - 1e-9, "A script runs forwards in time")
        while nextFrame <= target + 1e-9 {
            system.now = nextFrame
            nextFrame += Self.frameDuration
            frame()
        }
        system.now = target
    }

    /// One display frame, if the tracker's clock is running: the Dock read afresh, then the tracker's frame, reaching
    /// the screen a frame from now.
    private func frame() {
        guard clock.isRunning else { return }
        if dock.answering {
            let session = reader.fake.reading.session
            reader.fake.answer(
                layouts: dock.layouts, barFrame: dock.barFrame, selected: selected, at: system.now,
                latency: Self.readingTime, measured: dock.measured || session != answeredSession)
            dock.measured = false
            answeredSession = session
        }
        step("frame") { clock.frame(target: system.now + Self.frameDuration) }
    }

    /// Each bar's selected thumbnail: the current space's, which has its pill.
    private var selected: [Int?] {
        dock.layouts.map { layout in layout.spaceIDs.firstIndex { system.currentSpaceIDs.contains($0) } }
    }

    /// A moment: written to the trace, acted, and the work it handed the queues run, as the run loop would.
    private func step(_ what: String, _ action: () -> Void) {
        log.moment(system.now, what)
        action()
        system.main.drain()
        system.background.drain()
    }

    // MARK: The window server, the pointer and the trackpad

    /// The window server posting Mission Control's start, or its end, `ms` in.
    func windowServer(_ type: Int32, at ms: Double) {
        wait(until: ms)
        let name = type == WindowServerEvents.missionControlBegan ? "began" : "ended"
        step("window server \(type), Mission Control \(name)") { system.post(type) }
    }

    /// The pointer, in Accessibility's coordinates: y down from the screen's top.
    var pointer: CGPoint {
        system.environment().axMouseLocation()
    }

    func movePointer(to point: CGPoint, at ms: Double) {
        wait(until: ms)
        step("pointer to \(TraceLog.number(point.x, 0)),\(TraceLog.number(point.y, 0))") {
            system.mouseLocation = NSPoint(x: point.x, y: FakeSystem.screen.frame.maxY - point.y)
        }
    }

    /// A press and release where the pointer is.
    func click(at ms: Double) {
        wait(until: ms)
        step("click") {
            swipe.press(at: pointer)
            swipe.release(at: pointer)
        }
    }

    func press(at ms: Double) {
        wait(until: ms)
        step("press") { swipe.press(at: pointer) }
    }

    func release(at ms: Double) {
        wait(until: ms)
        step("release") { swipe.release(at: pointer) }
    }

    func fingersDown(at ms: Double) {
        wait(until: ms)
        step("fingers down") {
            swipe.gesture += 1
            swipe.gestureStart = swipe.currentRetraction()
            swipe.isGestureActive = true
        }
    }

    /// The fingers having moved the bar to `retraction` of its height off the screen.
    func swipe(to retraction: CGFloat, at ms: Double) {
        wait(until: ms)
        step("swipe to r\(TraceLog.number(retraction, 2))") {
            swipe.state = .swiping(retraction: retraction)
            swipe.onSwipe?()
        }
    }

    /// The fingers lifting with the bar at `retraction`, last moving in `direction`: 1 off the screen, -1 onto it.
    func lift(at retraction: CGFloat, direction: CGFloat, velocity: Double, at ms: Double) {
        wait(until: ms)
        step("fingers lift at r\(TraceLog.number(retraction, 2))") {
            swipe.isGestureActive = false
            swipe.state = .released(time: system.now, retraction: retraction, direction: direction, velocity: velocity)
            swipe.onSwipe?()
        }
    }

    // MARK: The Dock

    /// The Dock measured anew: `bars`, `retraction` of their height off the screen, showing the spaces as they are.
    func dockShows(_ bars: [DockBar], retraction: CGFloat = 0, at ms: Double) {
        wait(until: ms)
        let lifted = retraction == 0 ? "" : " at r\(TraceLog.number(retraction, 2))"
        step("dock shows " + bars.map(\.description).joined(separator: ", ") + lifted) {
            dock.layouts = bars.map {
                $0.layout(spaces: spaces, retraction: retraction, labelsUnnamed: reader.labelsUnnamed,
                          storedNames: system.storedNames)
            }
            dock.barFrame = dock.layouts.first?.frame
            dock.measured = true
            dock.answering = true
        }
    }

    /// The Dock following its first bar, as measured at rest, to `retraction` of its height off the screen.
    func dockSlides(to retraction: CGFloat, at ms: Double) {
        wait(until: ms)
        step("dock has the bar at r\(TraceLog.number(retraction, 2))") {
            dock.barFrame = dock.layouts.first.map { bar in
                bar.atRest().frame.offsetBy(dx: 0, dy: -retraction * bar.frame.height)
            }
            dock.answering = true
        }
    }

    /// The Dock measured anew with Mission Control gone from it.
    func dockShowsNoMissionControl(at ms: Double) {
        wait(until: ms)
        step("dock shows no Mission Control") {
            dock.layouts = []
            dock.barFrame = nil
            dock.measured = true
            dock.answering = true
        }
    }

    /// The Dock busy, answering nothing.
    func dockBusy(at ms: Double) {
        wait(until: ms)
        step("dock busy") { dock.answering = false }
    }

    // MARK: The spaces and the screens

    func addSpace(_ id: String, at ms: Double) {
        wait(until: ms)
        step("space \(id) added") { spaces.append(id) }
    }

    func removeSpace(at place: Int, at ms: Double) {
        wait(until: ms)
        step("space \(spaces[place]) removed") { spaces.remove(at: place) }
    }

    func moveSpace(from place: Int, to newPlace: Int, at ms: Double) {
        wait(until: ms)
        step("space \(spaces[place]) moved to place \(newPlace + 1)") {
            spaces.insert(spaces.remove(at: place), at: newPlace)
        }
    }

    func switchSpace(to id: String, at ms: Double) {
        wait(until: ms)
        step("active space now \(id)") {
            system.currentSpaceIDs = [id]
            labels.activeSpaceChanged()
        }
    }

    func screensChanged(at ms: Double) {
        wait(until: ms)
        step("screens changed") { labels.reset(reason: "screens changed") }
    }

    // MARK: What was kept, and captures

    /// What earlier runs kept, read back as at launch: `looks` by name for the names row, `strip` for a bar of
    /// thumbnails, and what is known of bars magnifying.
    func readKept(
        looks: [String: NativeCaptionLook] = [:], strip: CaptionStrip? = nil,
        magnification: [String: BarMagnification.Learned] = [:], at ms: Double
    ) {
        wait(until: ms)
        let screen = FakeSystem.screen
        let display = screen.uuid ?? ""
        let height = BarKey.points(DockBar.namesHeight)
        let entries = looks.sorted { $0.key < $1.key }.compactMap { name, look -> CaptionLooks.ScreenLooks.Entry? in
            guard let place = spaces.firstIndex(where: { system.storedNames[$0]?.spaceName == name })
            else { return nil }
            return CaptionLooks.ScreenLooks.Entry(
                exact: "Desktop \(place + 1)|\(name)|\(height)", name: "\(name)|\(height)", look: look)
        }
        let background = system.backgrounds[CaptionLooks.screenKey(screen.frame)] ?? ""
        let kept = (entries.isEmpty ? [] : ["looks for " + looks.keys.sorted().joined(separator: ", ")])
            + (strip == nil ? [] : ["a strip"])
            + magnification.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
        step("kept from before: " + kept.joined(separator: ", ")) {
            if let strip {
                let key = BarKey.strip(display: display, screen: screen.frame.size, barHeight: DockBar.thumbnailsHeight)
                labels.captionStrips.adopt([key: strip])
            }
            labels.magnification.adopt(magnification)
            labels.adoptLooks([BarKey.looks(display: display, screen: screen.frame.size):
                CaptionLooks.ScreenLooks(background: background, entries: entries)])
        }
    }

    /// The oldest look capture not yet done finding `looks`, by caption name, for the captions it was asked about.
    func lookCaptureFinds(_ looks: [String: NativeCaptionLook], at ms: Double) {
        wait(until: ms)
        let capture = system.lookCaptures[lookCapturesDone]
        lookCapturesDone += 1
        step("look capture finds " + looks.keys.sorted().joined(separator: ", ")) {
            capture.finish(with: capture.jobs.map { job in
                let found = job.captions.compactMap { caption in looks[caption.name].map { (caption.key, $0) } }
                return (looks: Dictionary(found) { first, _ in first }, report: nil, taken: system.now)
            })
        }
    }

    /// The oldest strip capture not yet done bringing back `strip`, shot now.
    func stripCaptureBrings(_ strip: CaptionStrip, at ms: Double) {
        wait(until: ms)
        let capture = system.stripCaptures[stripCapturesDone]
        stripCapturesDone += 1
        step("strip capture brings a strip \(TraceLog.number(strip.top, 2)) down") {
            capture.done(MissionControlCaptionLook.StripShot(captured: .strip(strip), taken: system.now))
        }
    }
}

// MARK: - Tests

/// Mission Control's labels on macOS 26, traced frame by frame through scripted sessions: what they draw, and what
/// they ask of the overlay, the Dock reader and the world, must not change unless meant to.
final class MissionControlTraceTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!

    private let began = WindowServerEvents.missionControlBegan
    private let ended = WindowServerEvents.missionControlEnded
    private let offTheBar = CGPoint(x: 1280, y: 720)

    override func setUp() {
        super.setUp()
        suiteName = "MissionControlTraceTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.set(true, forKey: MissionControlLabelStyle.namesShownKey)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func harness(desktops: Int, style: MissionControlLabelStyle = .spaceColors) -> TraceHarness {
        TraceHarness(defaults: defaults, desktops: desktops, style: style)
    }

    // MARK: Script

    /// The name at `place` in a names row of `count`, as the pointer reaches it.
    private func name(_ place: Int, of count: Int) -> CGPoint {
        CGPoint(x: DockBar.names(count).middle(of: place), y: 20)
    }

    /// The middle of the thumbnail at `place` of `count`, `dx` off the middle.
    private func thumbnail(_ place: Int, of count: Int, dx: CGFloat = 0) -> CGPoint {
        CGPoint(x: DockBar.thumbnails(count, dx: dx).middle(of: place), y: 70)
    }

    /// Mission Control opened from the keyboard `ms` in: the window server says so twice, and the Dock, busy until
    /// the bar has landed, answers with its names row 280ms on.
    private func open(_ trace: TraceHarness, desktops count: Int, at ms: Double) {
        trace.windowServer(began, at: ms)
        trace.windowServer(began, at: ms + 5)
        trace.dockShows([.names(count)], at: ms + 280)
    }

    /// Mission Control opened, and its names row grown into thumbnails under the pointer, the Dock reporting them 50ms
    /// after the pointer reached the middle name; the pointer then on that thumbnail.
    private func openOnThumbnails(_ trace: TraceHarness, desktops count: Int, at ms: Double) {
        open(trace, desktops: count, at: ms)
        trace.movePointer(to: name(count / 2, of: count), at: ms + 500)
        trace.dockShows([.thumbnails(count)], at: ms + 550)
        trace.movePointer(to: thumbnail(count / 2, of: count), at: ms + 800)
    }

    /// Escape `ms` in: the Dock reports the bar fully up at once, and the window server says Mission Control has gone
    /// once it has, the Dock busy until it opens again.
    private func escape(_ trace: TraceHarness, at ms: Double) {
        trace.dockSlides(to: 1, at: ms)
        trace.windowServer(ended, at: ms + 330)
        trace.dockBusy(at: ms + 330)
    }

    // MARK: Checking

    /// Checks the trace of the test calling it against its golden, kept in its file, showing where they first part.
    private func assertTrace(
        _ harness: TraceHarness, test: String = #function, file: StaticString = #filePath, line: UInt = #line
    ) {
        GoldenTraces.check(harness.log, test: test, file: file, line: line)
    }

    func testAnExcerptShowsWhereATraceFirstPartsAndInTheMomentAtWhatTime() {
        let expected = ["0.0000 labels on", "0.0167 frame: request", "  render r0.0000:", "    101 at 1,2"]
        XCTAssertNil(GoldenTraces.firstDifference(expected: expected, actual: expected))
        XCTAssertEqual(
            GoldenTraces.firstDifference(expected: expected, actual: ["0.0000 labels on", "0.0167 frame: request"]),
            "Trace differs from line 3, at 0.0167s (4 lines expected, 2 traced)\n"
                + "expected:\n  1: 0.0000 labels on\n  2: 0.0167 frame: request\n> 3:   render r0.0000:\n"
                + "  4:     101 at 1,2\n"
                + "traced:\n  1: 0.0000 labels on\n  2: 0.0167 frame: request\n> 3: (none)\n  4: (none)")
    }

    func testAGoldenTraceIsKeptInAFileNamedForItsTest() {
        XCTAssertEqual(GoldenTraces.url(of: "testKeyboardOpenThenEscapeClose()").lastPathComponent,
                       "testKeyboardOpenThenEscapeClose.trace")
        XCTAssertEqual(GoldenTraces.folder.lastPathComponent, "Traces")
        XCTAssertEqual(GoldenTraces.folder.deletingLastPathComponent().lastPathComponent, "SpacemanTests")
    }

    // MARK: Opening and closing

    /// The first open has no bar from before to slide in: the labels wait for the Dock's answer once the bar has
    /// landed. Escape has the Dock report the bar fully up at once, and the close is replayed from then. The next open
    /// slides the last session's bar in on the Dock's timing from the window server's event.
    func testKeyboardOpenThenEscapeClose() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        escape(trace, at: 600)
        open(trace, desktops: 15, at: 1500)
        trace.wait(until: 2000)
        assertTrace(trace)
    }

    /// Ctrl+Up drops Mission Control from the Dock's Accessibility as the bar starts up: the close is replayed from
    /// then. The window server says Mission Control has ended while the labels are still on their way out, and is
    /// asked to open again: a fresh open. Escape, then asked back before the window server says it has ended: the bar
    /// turns around where it is. The window server's start with no bar coming is App Exposé.
    func testOpensAndClosesByTheWindowServersEvents() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.dockShowsNoMissionControl(at: 600)
        trace.windowServer(ended, at: 880)
        trace.dockBusy(at: 880)
        trace.windowServer(began, at: 890)
        trace.dockShows([.names(15)], at: 1170)
        trace.dockSlides(to: 1, at: 1500)
        trace.windowServer(began, at: 1600)
        trace.dockSlides(to: 0.6, at: 1700)
        trace.dockSlides(to: 0.2, at: 1780)
        trace.dockSlides(to: 0, at: 1840)
        trace.dockShowsNoMissionControl(at: 2200)
        trace.windowServer(ended, at: 2500)
        trace.dockBusy(at: 2500)
        trace.windowServer(began, at: 3000)
        trace.dockShowsNoMissionControl(at: 3040)
        trace.wait(until: 3200)
        assertTrace(trace)
    }

    // MARK: Swipes

    /// Where the fingers have the bar `ms` into a swipe that drags it in evenly over a quarter of a second.
    private func swipingIn(at ms: Double) -> CGFloat {
        1 - 0.69 * CGFloat(ms / 248)
    }

    /// The fingers move the bar, and the Dock, busy for the first 200ms, then reports it, measured mid-slide, a few
    /// milliseconds behind them. Once they lift, the labels hold where they were let go until the Dock's reports
    /// pass them, then follow the Dock as it lands the bar, measuring it again at rest.
    func testASwipeOpensAndHandsOffToTheDock() {
        let trace = harness(desktops: 15)
        trace.fingersDown(at: 0)
        for ms in stride(from: 8.0, through: 248, by: 16) {
            trace.swipe(to: swipingIn(at: ms), at: ms)
            if ms == 8 { trace.windowServer(began, at: 14) }
            if ms == 200 { trace.dockShows([.names(15)], retraction: swipingIn(at: 188), at: 204) }
            if ms > 200 { trace.dockSlides(to: swipingIn(at: ms - 12), at: ms + 4) }
        }
        trace.lift(at: swipingIn(at: 248), direction: -1, velocity: -2.8, at: 256)
        for (ms, retraction) in [(264.0, 0.33), (280, 0.22), (296, 0.13), (312, 0.06), (328, 0.02), (344, 0)] {
            trace.dockSlides(to: CGFloat(retraction), at: ms)
        }
        trace.dockShows([.names(15)], at: 380)
        trace.wait(until: 500)
        assertTrace(trace)
    }

    /// A swipe dragging the bar in turns back and lifts moving it off: the Dock finishes the close, and the labels
    /// follow it out.
    func testASwipeTurnedBackClosesAgain() {
        let trace = harness(desktops: 15)
        trace.fingersDown(at: 0)
        for ms in stride(from: 8.0, through: 168, by: 16) {
            trace.swipe(to: swipingIn(at: ms), at: ms)
            if ms == 136 { trace.dockShows([.names(15)], retraction: swipingIn(at: 128), at: 140) }
            if ms > 136 { trace.dockSlides(to: swipingIn(at: ms - 12), at: ms + 4) }
        }
        for (ms, retraction) in [(184.0, 0.55), (200, 0.62), (216, 0.70), (232, 0.77)] {
            trace.swipe(to: CGFloat(retraction), at: ms)
            trace.dockSlides(to: CGFloat(retraction) - 0.04, at: ms + 4)
        }
        trace.lift(at: 0.77, direction: 1, velocity: 4.5, at: 240)
        for (ms, retraction) in [(248.0, 0.76), (264, 0.85), (280, 0.93), (296, 0.98), (312, 1)] {
            trace.dockSlides(to: CGFloat(retraction), at: ms)
        }
        trace.dockShowsNoMissionControl(at: 340)
        trace.wait(until: 420)
        assertTrace(trace)
    }

    // MARK: Growing into thumbnails

    /// Three grows from the names row onto 16 desktops, the pointer reaching the ninth name. The run's first, where
    /// the thumbnails go and whether they magnify unknown: the Dock reports them too late to replay the grow, and the
    /// labels go to them as reported, the bar learnt to magnify there. The next, onto thumbnails known, and known to
    /// magnify, the Dock reporting them late: the ride is replayed onto where they went before. The last, the Dock
    /// reporting them early: replayed onto them, two frames before macOS's captions start riding down.
    func testGrowsOntoAMagnifyingBar() {
        let trace = harness(desktops: 16)
        open(trace, desktops: 16, at: 0)
        trace.movePointer(to: name(8, of: 16), at: 500)
        trace.dockShows([.thumbnails(16, magnified: 8)], at: 600)
        trace.movePointer(to: thumbnail(8, of: 16), at: 700)
        trace.movePointer(to: offTheBar, at: 1000)
        trace.dockShows([.thumbnails(16)], at: 1050)
        escape(trace, at: 1300)

        open(trace, desktops: 16, at: 2000)
        trace.movePointer(to: name(8, of: 16), at: 2500)
        trace.dockShows([.thumbnails(16, magnified: 8)], at: 2600)
        trace.wait(until: 2850)
        escape(trace, at: 2900)
        trace.movePointer(to: offTheBar, at: 3300)

        open(trace, desktops: 16, at: 3600)
        trace.movePointer(to: name(8, of: 16), at: 4100)
        trace.dockShows([.thumbnails(16, magnified: 8)], at: 4115)
        trace.wait(until: 4450)
        escape(trace, at: 4500)
        assertTrace(trace)
    }

    /// Three grows from the names row onto 15 desktops, which don't magnify. The run's first, where the thumbnails go
    /// unknown: the Dock reports them too late to replay the grow, and the pointer resting on one teaches that the
    /// bar doesn't magnify. The next, the pointer reaching the middle name: the grow is replayed onto where the
    /// thumbnails went before, the hovered one under the pointer. The last, the pointer reaching the row past the
    /// names: onto the thumbnails in the middle.
    func testGrowsOntoABarThatDoesNotMagnify() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.movePointer(to: name(7, of: 15), at: 500)
        trace.dockShows([.thumbnails(15)], at: 600)
        trace.movePointer(to: thumbnail(7, of: 15), at: 700)
        trace.wait(until: 1100)
        trace.movePointer(to: offTheBar, at: 1100)
        escape(trace, at: 1300)

        open(trace, desktops: 15, at: 2000)
        trace.movePointer(to: name(7, of: 15), at: 2500)
        trace.dockShows([.thumbnails(15)], at: 2600)
        trace.wait(until: 2850)
        escape(trace, at: 2900)
        trace.movePointer(to: offTheBar, at: 3300)

        open(trace, desktops: 15, at: 3600)
        trace.movePointer(to: CGPoint(x: 300, y: 20), at: 4100)
        trace.dockShows([.thumbnails(15)], at: 4200)
        trace.wait(until: 4450)
        escape(trace, at: 4500)
        assertTrace(trace)
    }

    // MARK: Hovering

    /// Where the Dock magnifies 16 thumbnails, `dx` off the middle, with the pointer at `x`.
    private func magnified(at x: CGFloat, dx: CGFloat = 0) -> DockBar {
        .thumbnails(16, dx: dx, magnified: ShownLabels.hoveredThumbnail(DockBar.thumbnails(16, dx: dx).frames, at: x))
    }

    /// The pointer sweeping across a bar known to magnify, the Dock magnifying the thumbnail under it a frame later:
    /// the hovered label, with those beside each gap it is about to cross and the one it has just left. At the last
    /// thumbnail the Dock slides the thumbnails along; once the pointer leaves the bar, it lets the magnification go
    /// and slides them back to the middle.
    func testHoverOnAMagnifyingBar() {
        let trace = harness(desktops: 16)
        trace.readKept(magnification: ["FAKE-SCREEN|2560|16": .magnifies], at: 0)
        open(trace, desktops: 16, at: 0)
        trace.movePointer(to: CGPoint(x: thumbnail(6, of: 16).x, y: 20), at: 500)
        trace.dockShows([.thumbnails(16, magnified: 6)], at: 515)
        trace.movePointer(to: thumbnail(6, of: 16), at: 800)
        var x = thumbnail(6, of: 16).x
        for frame in 0..<16 {
            let ms = 1008 + Double(frame) * 1000 / 60
            trace.dockShows([magnified(at: x)], at: ms)
            x += 30
            trace.movePointer(to: CGPoint(x: x, y: 70), at: ms + 1)
        }
        trace.dockShows([magnified(at: x)], at: 1290)
        trace.movePointer(to: thumbnail(15, of: 16), at: 1500)
        trace.dockShows([.thumbnails(16, magnified: 15)], at: 1520)
        trace.dockShows([.thumbnails(16, dx: -20, magnified: 15)], at: 1600)
        trace.movePointer(to: offTheBar, at: 2000)
        trace.dockShows([.thumbnails(16, dx: -20)], at: 2050)
        trace.dockShows([.thumbnails(16)], at: 2100)
        trace.wait(until: 2400)
        escape(trace, at: 2400)
        assertTrace(trace)
    }

    /// Thumbnails grown off the middle, under the pointer near the bar's left end, slide back to the middle once the
    /// pointer leaves them: the Dock reports them there as they start, and the labels slide on its timing.
    func testThumbnailsSlideBackToTheMiddle() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.movePointer(to: name(0, of: 15), at: 500)
        trace.dockShows([.thumbnails(15, dx: 300)], at: 550)
        trace.movePointer(to: thumbnail(1, of: 15, dx: 300), at: 800)
        trace.movePointer(to: offTheBar, at: 1000)
        trace.dockShows([.thumbnails(15)], at: 1100)
        trace.wait(until: 1500)
        escape(trace, at: 1500)
        assertTrace(trace)
    }

    // MARK: Clicks

    /// A click off the bars with thumbnails showing closes Mission Control: the bar slides up from the click, the
    /// Dock answering nothing for a while, then still reporting the bar at rest, which never turns the close back.
    func testAClickOffTheThumbnailsClosesMissionControl() {
        let trace = harness(desktops: 15)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.movePointer(to: offTheBar, at: 1000)
        trace.click(at: 1100)
        trace.dockBusy(at: 1100)
        trace.dockSlides(to: 0, at: 1210)
        trace.dockSlides(to: 0.6, at: 1300)
        trace.dockShowsNoMissionControl(at: 1380)
        trace.windowServer(ended, at: 1420)
        assertTrace(trace)
    }

    /// A click on the current desktop's thumbnail closes Mission Control into it, the bar sliding up from the click.
    func testAClickChoosesTheCurrentDesktop() {
        let trace = harness(desktops: 15)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.movePointer(to: thumbnail(2, of: 15), at: 1000)
        trace.click(at: 1100)
        trace.dockBusy(at: 1100)
        trace.dockShowsNoMissionControl(at: 1400)
        trace.windowServer(ended, at: 1450)
        assertTrace(trace)
    }

    /// A click on another desktop's thumbnail zooms it out over the bar, which stays put, covering the labels as it
    /// goes; once it fills the screen Mission Control has gone, and that desktop is the current one.
    func testAClickZoomsIntoAnotherDesktop() {
        let trace = harness(desktops: 15)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.movePointer(to: thumbnail(5, of: 15), at: 1000)
        trace.click(at: 1100)
        trace.dockBusy(at: 1100)
        trace.wait(until: 1400)
        trace.switchSpace(to: "106", at: 1400)
        trace.windowServer(ended, at: 1450)
        assertTrace(trace)
    }

    // MARK: Desktops added, removed and reordered

    /// A desktop added by the add button, the window server's event confirming the click: the labels move to where
    /// the Dock will put the thumbnails, on its timing, until it reports them. One removed by its thumbnail's close
    /// button, the same way. One added with no click seen: timed from the window server's event once the Dock
    /// reports the thumbnails.
    func testDesktopsAddedAndRemoved() {
        let trace = harness(desktops: 14)
        openOnThumbnails(trace, desktops: 14, at: 0)
        trace.movePointer(to: CGPoint(x: 2522, y: 72), at: 1000)
        trace.click(at: 1100)
        trace.windowServer(began, at: 1120)
        trace.addSpace("115", at: 1120)
        trace.dockShows([.thumbnails(15)], at: 1400)
        let closeButton = DockBar.thumbnails(15).frames[3].origin
        trace.movePointer(to: CGPoint(x: closeButton.x + 4, y: closeButton.y + 4), at: 2300)
        trace.click(at: 2400)
        trace.windowServer(began, at: 2415)
        trace.removeSpace(at: 3, at: 2415)
        trace.dockShows([.thumbnails(14)], at: 2550)
        trace.windowServer(began, at: 3000)
        trace.addSpace("116", at: 3000)
        trace.dockShows([.thumbnails(15)], at: 3300)
        trace.wait(until: 4200)
        escape(trace, at: 4200)
        assertTrace(trace)
    }

    /// A thumbnail picked up, the window server announcing the drag as it announces Mission Control starting, and
    /// dragged three places right: the others move aside as the Dock's reckoning of it crosses them, and once it is
    /// let go and has settled, the Dock reports the desktops reordered and the names keep the spaces' new places.
    func testADragReordersTheDesktops() {
        let trace = harness(desktops: 15)
        openOnThumbnails(trace, desktops: 15, at: 0)
        trace.movePointer(to: thumbnail(1, of: 15), at: 1000)
        trace.press(at: 1100)
        trace.windowServer(began, at: 1180)
        var x = thumbnail(1, of: 15).x
        for frame in 0..<23 {
            x += 24
            trace.movePointer(to: CGPoint(x: x, y: 70), at: 1200 + Double(frame) * 1000 / 60)
        }
        trace.release(at: 1590)
        trace.moveSpace(from: 1, to: 4, at: 1600)
        trace.dockShows([.thumbnails(15)], at: 1640)
        trace.dockShows([.thumbnails(15)], at: 1740)
        trace.windowServer(ended, at: 1850)
        trace.wait(until: 2000)
        escape(trace, at: 2000)
        assertTrace(trace)
    }

    // MARK: The native look

    /// Looks kept from before for Mail and Code on the names row, a strip for the 16 thumbnails' bar and the bar
    /// known to magnify. Opened, Mail and Code wear their looks, and Music, the current space, waits for its own: the
    /// capture of the names row at rest brings it, in its pill. Grown under the pointer onto Code's thumbnail, the
    /// labels ride down in their looks and land on the strip; its capture, once the hover settles, never comes back.
    func testTheNativeLook() throws {
        let trace = harness(desktops: 16, style: .nativeLook)
        let looks = try lookedUp(["Mail", "Code", "Music"])
        trace.readKept(
            looks: looks.filter { $0.key != "Music" }, strip: try XCTUnwrap(FakeCaptures.strip(background: "hills")),
            magnification: ["FAKE-SCREEN|2560|16": .magnifies], at: 0)
        open(trace, desktops: 16, at: 0)
        trace.lookCaptureFinds(looks, at: 900)
        trace.movePointer(to: CGPoint(x: thumbnail(1, of: 16).x, y: 20), at: 1200)
        trace.dockShows([.thumbnails(16, magnified: 1)], at: 1215)
        trace.movePointer(to: thumbnail(1, of: 16), at: 1500)
        trace.wait(until: 1900)
        trace.movePointer(to: offTheBar, at: 1900)
        escape(trace, at: 2100)
        assertTrace(trace)
    }

    /// A switch of space with Mission Control open: the pill, and the label wearing it, move to the new space, and the
    /// labels may show on every desktop again.
    func testASwitchOfSpaceWhileOpen() throws {
        let trace = harness(desktops: 15, style: .nativeLook)
        trace.readKept(looks: try lookedUp(["Mail", "Code", "Music"]), at: 0)
        open(trace, desktops: 15, at: 0)
        trace.switchSpace(to: "101", at: 700)
        trace.wait(until: 900)
        escape(trace, at: 900)
        assertTrace(trace)
    }

    /// Each name's look, told apart by width.
    private func lookedUp(_ names: [String]) throws -> [String: NativeCaptionLook] {
        var looks: [String: NativeCaptionLook] = [:]
        for (index, name) in names.enumerated() {
            let width = 60 + 4 * CGFloat(index)
            looks[name] = try XCTUnwrap(FakeCaptures.look(width: width, pillWidth: width + 24))
        }
        return looks
    }

    // MARK: Resets

    /// The screens changing with Mission Control open: everything measured is dropped and the labels' windows closed.
    /// The next open has no bar from before to slide in.
    func testTheScreensChangingMidSession() {
        let trace = harness(desktops: 15)
        open(trace, desktops: 15, at: 0)
        trace.screensChanged(at: 600)
        trace.windowServer(ended, at: 900)
        trace.dockBusy(at: 900)
        open(trace, desktops: 15, at: 1500)
        trace.wait(until: 1900)
        assertTrace(trace)
    }
}
