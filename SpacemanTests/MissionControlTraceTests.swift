//
//  MissionControlTraceTests.swift
//  SpacemanTests
//
//  Golden traces of the Mission Control labels on macOS 26: scripted sessions driven through the tracker on fakes, a
//  frame at a time, with everything it draws and asks of the world written down and compared with the trace kept
//  under each script. With SPACEMAN_RECORD_TRACES=1 in the tests' environment (through xcodebuild,
//  TEST_RUNNER_SPACEMAN_RECORD_TRACES=1), each test writes its trace to a file instead, and says where, so a change
//  meant to move the labels can have its traces reviewed and kept.
//

import AppKit
import XCTest
@testable import Spaceman

// MARK: - Trace

/// A trace being written: a line for each moment driven, its time from the start in seconds, with what the tracker
/// did then. Short calls go on the moment's line; a render whose labels changed lists them under it.
final class TraceLog {
    /// The longest line, so a golden indented in its test stays within the 120 columns a Swift line may have.
    static let width = 110

    private(set) var lines: [String] = []
    private let origin: TimeInterval
    /// The line short calls go on, and whether it has any yet.
    private var open: Int?
    private var openHasCalls = false

    init(origin: TimeInterval) {
        self.origin = origin
    }

    var text: String { lines.joined(separator: "\n") }

    func moment(_ time: TimeInterval, _ what: String) {
        lines.append("\(seconds(time)) \(what)")
        open = lines.count - 1
        openHasCalls = false
    }

    func call(_ text: String) {
        if let open, lines[open].count + 2 + text.count <= Self.width {
            lines[open] += (openHasCalls ? ", " : ": ") + text
        } else {
            lines.append("  " + text)
            open = lines.count - 1
        }
        openHasCalls = true
    }

    func block(_ header: String, _ body: [String]) {
        lines.append("  " + header)
        lines += body.map { "    " + $0 }
        open = nil
    }

    /// A moment in the trace, in seconds from its start.
    func seconds(_ time: TimeInterval) -> String {
        Self.number(time - origin, 4)
    }

    /// `value` to `digits` decimals, never as -0.
    static func number(_ value: CGFloat, _ digits: Int) -> String {
        let scale = pow(10, CGFloat(digits))
        let rounded = (value * scale).rounded() / scale
        return String(format: "%.\(digits)f", rounded == 0 ? 0 : rounded)
    }

    static func number(_ value: Double, _ digits: Int) -> String {
        number(CGFloat(value), digits)
    }

    static func point(_ point: CGPoint) -> String {
        "\(number(point.x, 2)),\(number(point.y, 2))"
    }

    static func size(_ size: CGSize) -> String {
        "\(number(size.width, 2))x\(number(size.height, 2))"
    }

    static func rect(_ rect: CGRect) -> String {
        "\(point(rect.origin)) \(size(rect.size))"
    }

    static func color(_ color: CGColor) -> String {
        (color.components ?? []).map { number($0, 3) }.joined(separator: ",")
    }
}

/// How a trace writes what the overlay is asked to draw: every part of a label that changes what is on the screen.
struct TraceFormat {
    let log: TraceLog
    /// The style the labels are drawn in, which tells a box in its space's colour from the native look's fallback.
    let style: () -> MissionControlLabelStyle

    func timing(_ timing: MotionTiming) -> String {
        let curve = timing.curve
        let points = [curve.x1, curve.y1, curve.x2, curve.y2].map { TraceLog.number($0, 3) }.joined(separator: ",")
        return "[\(TraceLog.number(timing.delay, 3))+\(TraceLog.number(timing.duration, 3)) c\(points)]"
    }

    func slide(_ slide: TimedSlide) -> String {
        "\(TraceLog.number(slide.from, 4))>\(TraceLog.number(slide.to, 4)) at \(log.seconds(slide.reference)) "
            + timing(slide.timing)
    }

    func label(_ label: MissionControlLabel) -> [String] {
        var head = "\(label.key) \"\(label.name)\""
        if label.covers != label.name { head += " over \"\(label.covers)\"" }
        head += " at \(TraceLog.point(label.centre)) max \(TraceLog.number(label.maxWidth, 2))"
            + " bar \(TraceLog.number(label.barHeight, 0))"
        var lines: [String] = []
        let face = look(of: label)
        if !face.isEmpty {
            lines = [head] + face.map { "  " + $0 }
        } else {
            let kind = style() == .nativeLook ? "fallback" : "colour"
            lines = [head + " \(kind) \(label.colorHex ?? "none")"]
        }
        if let padding = label.lookPadding {
            lines.append("  padded \(TraceLog.number(padding.width, 2)) in \(TraceLog.color(padding.fill))")
        }
        if let shift = label.shift {
            lines.append("  shift \(TraceLog.number(shift.from, 2)) at \(log.seconds(shift.reference)) "
                         + timing(shift.timing))
        }
        if let grow = label.grow {
            lines.append("  move \(TraceLog.number(grow.from.dx, 2)),\(TraceLog.number(grow.from.dy, 2))"
                         + " at \(log.seconds(grow.reference)) " + timing(grow.timing))
        }
        return lines
    }

    /// A label drawn to match a native caption: its look, its strip face or its plate, and where its top-left goes.
    private func look(of label: MissionControlLabel) -> [String] {
        let origin = label.lookOrigin.map { " from \(TraceLog.point($0))" } ?? ""
        if let look = label.look {
            return ["look \(TraceLog.rect(look.frame)) top \(TraceLog.number(look.top, 2))"
                    + " base \(TraceLog.number(look.baseline, 2))" + origin]
        }
        if let strip = label.strip {
            let crop = [strip.crop.minX, strip.crop.minY, strip.crop.width, strip.crop.height]
                .map { TraceLog.number($0, 4) }.joined(separator: ",")
            return ["strip \(TraceLog.size(strip.layout.size)) cut \(TraceLog.number(strip.layout.cut, 2))" + origin,
                    "  crop \(crop), name at \(TraceLog.rect(strip.layout.nameFrame))"]
        }
        if let plate = label.plate {
            return ["plate \(TraceLog.size(plate.size)) base \(TraceLog.number(plate.baseline, 2))"
                    + " fill \(TraceLog.color(plate.fill)) text \(TraceLog.color(plate.text))" + origin]
        }
        return []
    }
}

// MARK: - Collaborators that write the trace

/// The fake overlay, each call written to the trace as it is made.
final class TracingOverlay: LabelDrawing {
    let fake = FakeLabelDrawing()
    private let format: TraceFormat
    private var lastLabels: [String]?
    private var lastSlide: TimedSlide?

    init(format: TraceFormat) {
        self.format = format
    }

    var isShowing: Bool { fake.isShowing }
    var debugState: String { fake.debugState }

    func render(_ labels: [MissionControlLabel], retraction: CGFloat, slide: TimedSlide?, redrawing: Bool) {
        fake.render(labels, retraction: retraction, slide: slide, redrawing: redrawing)
        var header = "render r" + TraceLog.number(retraction, 4)
        if let slide { header += slide == lastSlide ? ", same slide" : ", slide " + format.slide(slide) }
        if redrawing { header += ", redrawing" }
        let lines = labels.flatMap(format.label)
        if labels.isEmpty {
            format.log.call(header + ", no labels")
        } else if lines == lastLabels {
            format.log.call(header + ", same labels")
        } else {
            format.log.block(header + ":", lines)
        }
        lastLabels = lines
        lastSlide = slide
    }

    func prepare(screens: [CGRect]) {
        fake.prepare(screens: screens)
        format.log.call("prepare " + screens.map(TraceLog.rect).joined(separator: " "))
    }

    func hide() {
        fake.hide()
        format.log.call("hide")
    }

    func close() {
        fake.close()
        format.log.call("close")
    }

    func showOnEveryDesktop(_ every: Bool) {
        fake.showOnEveryDesktop(every)
        format.log.call(every ? "on every desktop" : "on this desktop only")
    }

    func layerState(for screen: CGRect) -> String { fake.layerState(for: screen) }

    func drawnLabels(at time: TimeInterval) -> [DrawnLabel] { fake.drawnLabels(at: time) }
}

/// The fake reader, each call but the frame's look at its latest reading written to the trace.
final class TracingReader: BarReader {
    let fake = FakeBarReader()
    private let log: TraceLog
    /// Whether this session's readings label spaces never named, as the tracker asked at `begin`.
    private(set) var labelsUnnamed = true

    init(log: TraceLog) {
        self.log = log
    }

    func begin(dockPID: pid_t, screens: [ScreenInfo], labelsUnnamed: Bool) {
        self.labelsUnnamed = labelsUnnamed
        fake.begin(dockPID: dockPID, screens: screens, labelsUnnamed: labelsUnnamed)
        log.call("reader begins" + (labelsUnnamed ? " labelling unnamed spaces" : ""))
    }

    func end() {
        fake.end()
        log.call("reader ends")
    }

    func latest(waitingUpTo timeout: TimeInterval) -> BarReading {
        fake.latest(waitingUpTo: timeout)
    }

    func request(remeasure: Bool, magnification: BarMagnification) {
        fake.request(remeasure: remeasure, magnification: magnification)
        log.call(remeasure ? "request remeasure" : "request")
    }

    func remeasureSoon() {
        fake.remeasureSoon()
        log.call("remeasure soon")
    }
}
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

    /// Checks `harness`'s trace against `expected`, showing where they first part; or, recording, writes it to a file.
    private func assertTrace(
        _ harness: TraceHarness, _ expected: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertFalse(harness.system.isRecording, "Traces run with the debug recording off", file: file, line: line)
        let actual = harness.log.lines
        for (index, text) in actual.enumerated() where text.count > TraceLog.width {
            XCTFail("Trace line \(index + 1) is \(text.count) long, past \(TraceLog.width): \(text)",
                    file: file, line: line)
        }
        if ProcessInfo.processInfo.environment["SPACEMAN_RECORD_TRACES"] == "1" {
            record(harness.log.text, file: file, line: line)
            return
        }
        if let difference = Self.firstDifference(expected: expected.components(separatedBy: "\n"), actual: actual) {
            XCTFail(difference, file: file, line: line)
        }
    }

    private func record(_ trace: String, file: StaticString, line: UInt) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SpacemanTraces")
        let test = name.components(separatedBy: " ").last?.trimmingCharacters(in: CharacterSet(charactersIn: "]"))
            ?? "trace"
        let url = folder.appendingPathComponent("\(test).trace")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try (trace + "\n").write(to: url, atomically: true, encoding: .utf8)
            print("Recorded trace: \(url.path)")
        } catch {
            XCTFail("Couldn't record the trace at \(url.path): \(error)", file: file, line: line)
        }
    }

    /// Where `actual` first parts from `expected`, with the lines around it in each; nil when they agree.
    static func firstDifference(expected: [String], actual: [String]) -> String? {
        let count = max(expected.count, actual.count)
        guard let first = (0..<count).first(where: { line($0, of: expected) != line($0, of: actual) }) else {
            return nil
        }
        let shown = max(0, first - 2)..<min(count, first + 6)
        let excerpt = { (lines: [String]) in
            shown.map { index in
                (index == first ? "> " : "  ") + "\(index + 1): " + (line(index, of: lines) ?? "(none)")
            }.joined(separator: "\n")
        }
        return "Trace differs from line \(first + 1) (\(expected.count) lines expected, \(actual.count) traced)\n"
            + "expected:\n\(excerpt(expected))\ntraced:\n\(excerpt(actual))"
    }

    private static func line(_ index: Int, of lines: [String]) -> String? {
        lines.indices.contains(index) ? lines[index] : nil
    }

    func testAnExcerptShowsWhereATraceFirstParts() {
        XCTAssertNil(Self.firstDifference(expected: ["a", "b"], actual: ["a", "b"]))
        XCTAssertEqual(
            Self.firstDifference(expected: ["a", "b", "c"], actual: ["a", "x"]),
            "Trace differs from line 2 (3 lines expected, 2 traced)\n"
                + "expected:\n  1: a\n> 2: b\n  3: c\ntraced:\n  1: a\n> 2: x\n  3: (none)")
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 15
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure, render r0.0000, same labels
        0.6000 frame: request remeasure, render r0.0000, same labels
        0.6000 dock has the bar at r1.00
        0.6167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 0.6010 [0.060+0.240 c0.411,0.457,0.337,1.132], same labels
        0.6333 frame: request, render r0.0000, same slide, same labels
        0.6500 frame: request, render r0.0000, same slide, same labels
        0.6667 frame: request, render r0.0703, same slide, same labels
        0.6833 frame: request, render r0.1700, same slide, same labels
        0.7000 frame: request, render r0.2904, same slide, same labels
        0.7167 frame: request, render r0.4311, same slide, same labels
        0.7333 frame: request, render r0.5821, same slide, same labels
        0.7500 frame: request, render r0.7210, same slide, same labels
        0.7667 frame: request, render r0.8301, same slide, same labels
        0.7833 frame: request, render r0.9075, same slide, same labels
        0.8000 frame: request, render r0.9591, same slide, same labels
        0.8167 frame: request, render r0.9914, same slide, same labels
        0.8333 frame: request, render r1.0094, same slide, same labels
        0.8500 frame: request, render r1.0164, same slide, same labels
        0.8667 frame: request, render r1.0150, same slide, same labels
        0.8833 frame: request, render r1.0070, same slide, same labels
        0.9000 frame: request, on every desktop, reader ends, hide
        0.9300 window server 1328, Mission Control ended
        0.9300 dock busy
        1.5000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request
          render r1.0000, slide 1.0000>0.0000 at 1.4917 [0.008+0.265 c0.488,0.040,0.587,1.003], same labels
        1.5050 window server 1327, Mission Control began
        1.5167 frame: request, render r0.9792, same slide, same labels
        1.5333 frame: request, render r0.9499, same slide, same labels
        1.5500 frame: request, render r0.9066, same slide, same labels
        1.5667 frame: request, render r0.8481, same slide, same labels
        1.5833 frame: request, render r0.7737, same slide, same labels
        1.6000 frame: request, render r0.6838, same slide, same labels
        1.6167 frame: request, render r0.5809, same slide, same labels
        1.6333 frame: request, render r0.4701, same slide, same labels
        1.6500 frame: request, render r0.3587, same slide, same labels
        1.6667 frame: request, render r0.2552, same slide, same labels
        1.6833 frame: request, render r0.1662, same slide, same labels
        1.7000 frame: request, render r0.0959, same slide, same labels
        1.7167 frame: request, render r0.0456, same slide, same labels
        1.7333 frame: request, render r0.0144, same slide, same labels
        1.7500 frame: request, render r0.0009, same slide, same labels
        1.7667 frame: request, render r0.0000, same labels, on this desktop only
        1.7800 dock shows names row of 15
        1.7833 frame: request, render r0.0000, same labels
        1.8000 frame: request remeasure, render r0.0000, same labels
        1.8167 frame: request remeasure, render r0.0000, same labels
        1.8333 frame: request remeasure, render r0.0000, same labels
        1.8500 frame: request remeasure, render r0.0000, same labels
        1.8667 frame: request remeasure, render r0.0000, same labels
        1.8833 frame: request remeasure, render r0.0000, same labels
        1.9000 frame: request remeasure, render r0.0000, same labels
        1.9167 frame: request remeasure, render r0.0000, same labels
        1.9333 frame: request remeasure, render r0.0000, same labels
        1.9500 frame: request remeasure, render r0.0000, same labels
        1.9667 frame: request remeasure, render r0.0000, same labels
        1.9833 frame: request remeasure, render r0.0000, same labels
        2.0000 frame: request remeasure, render r0.0000, same labels
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 15
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure, render r0.0000, same labels
        0.6000 frame: request remeasure, render r0.0000, same labels
        0.6000 dock shows no Mission Control
        0.6167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 0.6010 [0.060+0.240 c0.411,0.457,0.337,1.132], same labels
        0.6333 frame: request, render r0.0000, same slide, same labels
        0.6500 frame: request, render r0.0000, same slide, same labels
        0.6667 frame: request, render r0.0703, same slide, same labels
        0.6833 frame: request, render r0.1700, same slide, same labels
        0.7000 frame: request, render r0.2904, same slide, same labels
        0.7167 frame: request, render r0.4311, same slide, same labels
        0.7333 frame: request, render r0.5821, same slide, same labels
        0.7500 frame: request, render r0.7210, same slide, same labels
        0.7667 frame: request, render r0.8301, same slide, same labels
        0.7833 frame: request, render r0.9075, same slide, same labels
        0.8000 frame: request, render r0.9591, same slide, same labels
        0.8167 frame: request, render r0.9914, same slide, same labels
        0.8333 frame: request, render r1.0094, same slide, same labels
        0.8500 frame: request, render r1.0164, same slide, same labels
        0.8667 frame: request, render r1.0150, same slide, same labels
        0.8800 window server 1328, Mission Control ended
        0.8800 dock busy
        0.8833 frame: request, render r1.0070, same slide, same labels
        0.8900 window server 1327, Mission Control began: on every desktop, reader ends, hide
          prepare 0.00,0.00 2560.00x1440.00, reader begins labelling unnamed spaces, request
          render r1.0000, slide 1.0000>0.0000 at 0.8817 [0.008+0.265 c0.488,0.040,0.587,1.003], same labels
        0.9000 frame: request, render r0.9873, same slide, same labels
        0.9167 frame: request, render r0.9632, same slide, same labels
        0.9333 frame: request, render r0.9257, same slide, same labels
        0.9500 frame: request, render r0.8734, same slide, same labels
        0.9667 frame: request, render r0.8054, same slide, same labels
        0.9833 frame: request, render r0.7215, same slide, same labels
        1.0000 frame: request, render r0.6234, same slide, same labels
        1.0167 frame: request, render r0.5149, same slide, same labels
        1.0333 frame: request, render r0.4028, same slide, same labels
        1.0500 frame: request, render r0.2952, same slide, same labels
        1.0667 frame: request, render r0.1997, same slide, same labels
        1.0833 frame: request, render r0.1217, same slide, same labels
        1.1000 frame: request, render r0.0633, same slide, same labels
        1.1167 frame: request, render r0.0247, same slide, same labels
        1.1333 frame: request, render r0.0043, same slide, same labels
        1.1500 frame: request, render r0.0000, same labels, on this desktop only
        1.1667 frame: request, render r0.0000, same labels
        1.1700 dock shows names row of 15
        1.1833 frame: request, render r0.0000, same labels
        1.2000 frame: request remeasure, render r0.0000, same labels
        1.2167 frame: request remeasure, render r0.0000, same labels
        1.2333 frame: request remeasure, render r0.0000, same labels
        1.2500 frame: request remeasure, render r0.0000, same labels
        1.2667 frame: request remeasure, render r0.0000, same labels
        1.2833 frame: request remeasure, render r0.0000, same labels
        1.3000 frame: request remeasure, render r0.0000, same labels
        1.3167 frame: request remeasure, render r0.0000, same labels
        1.3333 frame: request remeasure, render r0.0000, same labels
        1.3500 frame: request remeasure, render r0.0000, same labels
        1.3667 frame: request remeasure, render r0.0000, same labels
        1.3833 frame: request remeasure, render r0.0000, same labels
        1.4000 frame: request remeasure, render r0.0000, same labels
        1.4167 frame: request remeasure, render r0.0000, same labels
        1.4333 frame: request remeasure, render r0.0000, same labels
        1.4500 frame: request remeasure, render r0.0000, same labels
        1.4667 frame: request remeasure, render r0.0000, same labels
        1.4833 frame: request remeasure, render r0.0000, same labels
        1.5000 frame: request remeasure, render r0.0000, same labels
        1.5000 dock has the bar at r1.00
        1.5167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 1.5010 [0.060+0.240 c0.411,0.457,0.337,1.132], same labels
        1.5333 frame: request, render r0.0000, same slide, same labels
        1.5500 frame: request, render r0.0000, same slide, same labels
        1.5667 frame: request, render r0.0703, same slide, same labels
        1.5833 frame: request, render r0.1700, same slide, same labels
        1.6000 frame: request, render r0.2904, same slide, same labels
        1.6000 window server 1327, Mission Control began
        1.6167 frame: request
          render r0.1670, slide 0.1700>0.0000 at 1.5917 [0.010+0.245 c0.420,0.000,0.580,1.000], same labels
        1.6333 frame: request, render r0.1609, same slide, same labels
        1.6500 frame: request, render r0.1513, same slide, same labels
        1.6667 frame: request, render r0.1383, same slide, same labels
        1.6833 frame: request, render r0.1222, same slide, same labels
        1.7000 frame: request, render r0.1038, same slide, same labels
        1.7000 dock has the bar at r0.60
        1.7167 frame: request, render r0.0840, same slide, same labels
        1.7333 frame: request, render r0.0644, same slide, same labels
        1.7500 frame: request, render r0.0461, same slide, same labels
        1.7667 frame: request, render r0.0303, same slide, same labels
        1.7800 dock has the bar at r0.20
        1.7833 frame: request, render r0.0176, same slide, same labels
        1.8000 frame: request, render r0.0084, same slide, same labels
        1.8167 frame: request, render r0.0026, same slide, same labels
        1.8333 frame: request, render r0.0001, same slide, same labels
        1.8400 dock has the bar at r0.00
        1.8500 frame: request, render r0.0000, same labels
        1.8667 frame: request remeasure, render r0.0000, same labels
        1.8833 frame: request remeasure, render r0.0000, same labels
        1.9000 frame: request remeasure, render r0.0000, same labels
        1.9167 frame: request remeasure, render r0.0000, same labels
        1.9333 frame: request remeasure, render r0.0000, same labels
        1.9500 frame: request remeasure, render r0.0000, same labels
        1.9667 frame: request remeasure, render r0.0000, same labels
        1.9833 frame: request remeasure, render r0.0000, same labels
        2.0000 frame: request remeasure, render r0.0000, same labels
        2.0167 frame: request remeasure, render r0.0000, same labels
        2.0333 frame: request remeasure, render r0.0000, same labels
        2.0500 frame: request remeasure, render r0.0000, same labels
        2.0667 frame: request remeasure, render r0.0000, same labels
        2.0833 frame: request remeasure, render r0.0000, same labels
        2.1000 frame: request remeasure, render r0.0000, same labels
        2.1167 frame: request remeasure, render r0.0000, same labels
        2.1333 frame: request remeasure, render r0.0000, same labels
        2.1500 frame: request remeasure, render r0.0000, same labels
        2.1667 frame: request remeasure, render r0.0000, same labels
        2.1833 frame: request remeasure, render r0.0000, same labels
        2.2000 frame: request remeasure, render r0.0000, same labels
        2.2000 dock shows no Mission Control
        2.2167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 2.2010 [0.060+0.240 c0.411,0.457,0.337,1.132], same labels
        2.2333 frame: request, render r0.0000, same slide, same labels
        2.2500 frame: request, render r0.0000, same slide, same labels
        2.2667 frame: request, render r0.0703, same slide, same labels
        2.2833 frame: request, render r0.1700, same slide, same labels
        2.3000 frame: request, render r0.2904, same slide, same labels
        2.3167 frame: request, render r0.4311, same slide, same labels
        2.3333 frame: request, render r0.5821, same slide, same labels
        2.3500 frame: request, render r0.7210, same slide, same labels
        2.3667 frame: request, render r0.8301, same slide, same labels
        2.3833 frame: request, render r0.9075, same slide, same labels
        2.4000 frame: request, render r0.9591, same slide, same labels
        2.4167 frame: request, render r0.9914, same slide, same labels
        2.4333 frame: request, render r1.0094, same slide, same labels
        2.4500 frame: request, render r1.0164, same slide, same labels
        2.4667 frame: request, render r1.0150, same slide, same labels
        2.4833 frame: request, render r1.0070, same slide, same labels
        2.5000 frame: request, on every desktop, reader ends, hide
        2.5000 window server 1328, Mission Control ended
        2.5000 dock busy
        3.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request
          render r1.0000, slide 1.0000>0.0000 at 2.9917 [0.008+0.265 c0.488,0.040,0.587,1.003], same labels
        3.0167 frame: request, render r0.9792, same slide, same labels
        3.0333 frame: request, render r0.9499, same slide, same labels
        3.0400 dock shows no Mission Control
        3.0500 frame: request, reader ends, hide
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 fingers down
        0.0080 swipe to r0.98: prepare 0.00,0.00 2560.00x1440.00, reader begins labelling unnamed spaces, request
          hide
        0.0140 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0240 swipe to r0.93
        0.0333 frame: request, hide
        0.0400 swipe to r0.89
        0.0500 frame: request, hide
        0.0560 swipe to r0.84
        0.0667 frame: request, hide
        0.0720 swipe to r0.80
        0.0833 frame: request, hide
        0.0880 swipe to r0.76
        0.1000 frame: request, hide
        0.1040 swipe to r0.71
        0.1167 frame: request, hide
        0.1200 swipe to r0.67
        0.1333 frame: request, hide
        0.1360 swipe to r0.62
        0.1500 frame: request, hide
        0.1520 swipe to r0.58
        0.1667 frame: request, hide
        0.1680 swipe to r0.53
        0.1833 frame: request, hide
        0.1840 swipe to r0.49
        0.2000 frame: request, hide
        0.2000 swipe to r0.44
        0.2040 dock shows names row of 15 at r0.48
        0.2160 swipe to r0.40
        0.2167 frame: request
          render r0.3990:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
        0.2200 dock has the bar at r0.43
        0.2320 swipe to r0.35
        0.2333 frame: request, render r0.3545, same labels
        0.2360 dock has the bar at r0.39
        0.2480 swipe to r0.31
        0.2500 frame: request, render r0.3100, same labels
        0.2520 dock has the bar at r0.34
        0.2560 fingers lift at r0.31
        0.2640 dock has the bar at r0.33
        0.2667 frame: request, render r0.3100, same labels
        0.2800 dock has the bar at r0.22
        0.2833 frame: request, render r0.2200, same labels
        0.2960 dock has the bar at r0.13
        0.3000 frame: request, render r0.1300, same labels
        0.3120 dock has the bar at r0.06
        0.3167 frame: request, render r0.0600, same labels
        0.3280 dock has the bar at r0.02
        0.3333 frame: request, render r0.0200, same labels
        0.3440 dock has the bar at r0.00
        0.3500 frame: request, render r0.0000, same labels, on this desktop only
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3800 dock shows names row of 15
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 fingers down
        0.0080 swipe to r0.98: prepare 0.00,0.00 2560.00x1440.00, reader begins labelling unnamed spaces, request
          hide
        0.0167 frame: request, hide
        0.0240 swipe to r0.93
        0.0333 frame: request, hide
        0.0400 swipe to r0.89
        0.0500 frame: request, hide
        0.0560 swipe to r0.84
        0.0667 frame: request, hide
        0.0720 swipe to r0.80
        0.0833 frame: request, hide
        0.0880 swipe to r0.76
        0.1000 frame: request, hide
        0.1040 swipe to r0.71
        0.1167 frame: request, hide
        0.1200 swipe to r0.67
        0.1333 frame: request, hide
        0.1360 swipe to r0.62
        0.1400 dock shows names row of 15 at r0.64
        0.1500 frame: request
          render r0.6216:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
        0.1520 swipe to r0.58
        0.1560 dock has the bar at r0.61
        0.1667 frame: request, render r0.5771, same labels
        0.1680 swipe to r0.53
        0.1720 dock has the bar at r0.57
        0.1833 frame: request, render r0.5326, same labels
        0.1840 swipe to r0.55
        0.1880 dock has the bar at r0.51
        0.2000 frame: request, render r0.5500, same labels
        0.2000 swipe to r0.62
        0.2040 dock has the bar at r0.58
        0.2160 swipe to r0.70
        0.2167 frame: request, render r0.7000, same labels
        0.2200 dock has the bar at r0.66
        0.2320 swipe to r0.77
        0.2333 frame: request, render r0.7700, same labels
        0.2360 dock has the bar at r0.73
        0.2400 fingers lift at r0.77
        0.2480 dock has the bar at r0.76
        0.2500 frame: request, render r0.7700, same labels
        0.2640 dock has the bar at r0.85
        0.2667 frame: request, render r0.8500, same labels
        0.2800 dock has the bar at r0.93
        0.2833 frame: request, render r0.9300, same labels
        0.2960 dock has the bar at r0.98
        0.3000 frame: request, render r0.9800, same labels
        0.3120 dock has the bar at r1.00
        0.3167 frame: request, render r1.0000, same labels
        0.3333 frame: request, render r1.0000, same labels
        0.3400 dock shows no Mission Control
        0.3500 frame: request, reader ends, hide
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 16
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 590.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 682.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 774.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 866.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 958.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1050.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1142.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1234.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1326.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1418.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1510.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1602.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1694.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1786.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1878.00,60.00 max 88.00 bar 40 colour none
            116 "Desktop 16" at 1970.00,60.00 max 88.00 bar 40 colour none
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5000 pointer to 1326,20
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure, render r0.0000, same labels
        0.6000 frame: request remeasure, render r0.0000, same labels
        0.6000 dock shows 16 thumbnails, 9 magnified
        0.6167 frame: request remeasure, keep FAKE-SCREEN|2560|16 magnifies
          render r0.0000:
            109 "Desktop 9" at 1356.00,129.00 max 148.00 bar 146 colour none
        0.6333 frame: request remeasure, render r0.0000, same labels
        0.6500 frame: request remeasure, render r0.0000, same labels
        0.6667 frame: request remeasure, render r0.0000, same labels
        0.6833 frame: request remeasure, render r0.0000, same labels
        0.7000 frame: request remeasure, render r0.0000, same labels
        0.7000 pointer to 1356,70
        0.7167 frame: request remeasure, render r0.0000, same labels
        0.7333 frame: request remeasure, render r0.0000, same labels
        0.7500 frame: request remeasure, render r0.0000, same labels
        0.7667 frame: request remeasure, render r0.0000, same labels
        0.7833 frame: request remeasure, render r0.0000, same labels
        0.8000 frame: request remeasure, render r0.0000, same labels
        0.8167 frame: request remeasure, render r0.0000, same labels
        0.8333 frame: request remeasure, render r0.0000, same labels
        0.8500 frame: request remeasure, render r0.0000, same labels
        0.8667 frame: request remeasure, render r0.0000, same labels
        0.8833 frame: request remeasure, render r0.0000, same labels
        0.9000 frame: request remeasure, render r0.0000, same labels
        0.9167 frame: request remeasure, render r0.0000, same labels
        0.9333 frame: request remeasure, render r0.0000, same labels
        0.9500 frame: request remeasure, render r0.0000, same labels
        0.9667 frame: request remeasure, render r0.0000, same labels
        0.9833 frame: request remeasure, render r0.0000, same labels
        1.0000 frame: request remeasure, render r0.0000, same labels
        1.0000 pointer to 1280,720
        1.0167 frame: request remeasure, render r0.0000, no labels
        1.0333 frame: request remeasure, render r0.0000, no labels
        1.0500 frame: request remeasure, render r0.0000, no labels
        1.0500 dock shows 16 thumbnails
        1.0667 frame: request remeasure, render r0.0000, no labels
        1.0833 frame: request remeasure, render r0.0000, no labels
        1.1000 frame: request remeasure, render r0.0000, no labels
        1.1167 frame: request remeasure, render r0.0000, no labels
        1.1333 frame: request remeasure, render r0.0000, no labels
        1.1500 frame: request remeasure, render r0.0000, no labels
        1.1667 frame: request remeasure, render r0.0000, no labels
        1.1833 frame: request remeasure, render r0.0000, no labels
        1.2000 frame: request remeasure, render r0.0000, no labels
        1.2167 frame: request remeasure, render r0.0000, no labels
        1.2333 frame: request remeasure, render r0.0000, no labels
        1.2500 frame: request remeasure, render r0.0000, no labels
        1.2667 frame: request remeasure, render r0.0000, no labels
        1.2833 frame: request remeasure, render r0.0000, no labels
        1.3000 frame: request remeasure, render r0.0000, no labels
        1.3000 dock has the bar at r1.00
        1.3167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 1.3010 [0.060+0.236 c0.436,0.241,0.514,1.046], no labels
        1.3333 frame: request, render r0.0000, same slide, no labels
        1.3500 frame: request, render r0.0000, same slide, no labels
        1.3667 frame: request, render r0.0377, same slide, no labels
        1.3833 frame: request, render r0.0963, same slide, no labels
        1.4000 frame: request, render r0.1713, same slide, no labels
        1.4167 frame: request, render r0.2635, same slide, no labels
        1.4333 frame: request, render r0.3713, same slide, no labels
        1.4500 frame: request, render r0.4900, same slide, no labels
        1.4667 frame: request, render r0.6106, same slide, no labels
        1.4833 frame: request, render r0.7227, same slide, no labels
        1.5000 frame: request, render r0.8180, same slide, no labels
        1.5167 frame: request, render r0.8925, same slide, no labels
        1.5333 frame: request, render r0.9460, same slide, no labels
        1.5500 frame: request, render r0.9804, same slide, no labels
        1.5667 frame: request, render r0.9981, same slide, no labels
        1.5833 frame: request, render r1.0015, same slide, no labels
        1.6000 frame: request, on every desktop, reader ends, hide
        1.6300 window server 1328, Mission Control ended
        1.6300 dock busy
        2.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request
          render r1.0000, slide 1.0000>0.0000 at 1.9917 [0.008+0.265 c0.488,0.040,0.587,1.003]:
            101 "Mail" over "Desktop 1" at 590.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 682.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 774.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 866.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 958.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1050.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1142.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1234.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1326.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1418.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1510.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1602.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1694.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1786.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1878.00,60.00 max 88.00 bar 40 colour none
            116 "Desktop 16" at 1970.00,60.00 max 88.00 bar 40 colour none
        2.0050 window server 1327, Mission Control began
        2.0167 frame: request, render r0.9792, same slide, same labels
        2.0333 frame: request, render r0.9499, same slide, same labels
        2.0500 frame: request, render r0.9066, same slide, same labels
        2.0667 frame: request, render r0.8481, same slide, same labels
        2.0833 frame: request, render r0.7737, same slide, same labels
        2.1000 frame: request, render r0.6838, same slide, same labels
        2.1167 frame: request, render r0.5809, same slide, same labels
        2.1333 frame: request, render r0.4701, same slide, same labels
        2.1500 frame: request, render r0.3587, same slide, same labels
        2.1667 frame: request, render r0.2552, same slide, same labels
        2.1833 frame: request, render r0.1662, same slide, same labels
        2.2000 frame: request, render r0.0959, same slide, same labels
        2.2167 frame: request, render r0.0456, same slide, same labels
        2.2333 frame: request, render r0.0144, same slide, same labels
        2.2500 frame: request, render r0.0009, same slide, same labels
        2.2667 frame: request, render r0.0000, same labels, on this desktop only
        2.2800 dock shows names row of 16
        2.2833 frame: request, render r0.0000, same labels
        2.3000 frame: request remeasure, render r0.0000, same labels
        2.3167 frame: request remeasure, render r0.0000, same labels
        2.3333 frame: request remeasure, render r0.0000, same labels
        2.3500 frame: request remeasure, render r0.0000, same labels
        2.3667 frame: request remeasure, render r0.0000, same labels
        2.3833 frame: request remeasure, render r0.0000, same labels
        2.4000 frame: request remeasure, render r0.0000, same labels
        2.4167 frame: request remeasure, render r0.0000, same labels
        2.4333 frame: request remeasure, render r0.0000, same labels
        2.4500 frame: request remeasure, render r0.0000, same labels
        2.4667 frame: request remeasure, render r0.0000, same labels
        2.4833 frame: request remeasure, render r0.0000, same labels
        2.5000 frame: request remeasure, render r0.0000, same labels
        2.5000 pointer to 1326,20
        2.5167 frame: request remeasure, render r0.0000, same labels
        2.5333 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 110.00,129.00 max 148.00 bar 146 colour E5484D
              move 480.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            102 "Code" over "Desktop 2" at 262.00,129.00 max 148.00 bar 146 colour 3E63DD
              move 420.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            103 "Music" over "Desktop 3" at 414.00,129.00 max 148.00 bar 146 colour 30A46C
              move 360.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            104 "Desktop 4" at 566.00,129.00 max 148.00 bar 146 colour none
              move 300.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            105 "Desktop 5" at 718.00,129.00 max 148.00 bar 146 colour none
              move 240.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            106 "Desktop 6" at 870.00,129.00 max 148.00 bar 146 colour none
              move 180.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            107 "Desktop 7" at 1022.00,129.00 max 148.00 bar 146 colour none
              move 120.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            108 "Desktop 8" at 1174.00,129.00 max 148.00 bar 146 colour none
              move 60.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            109 "Desktop 9" at 1326.00,129.00 max 148.00 bar 146 colour none
              move 0.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            110 "Desktop 10" at 1478.00,129.00 max 148.00 bar 146 colour none
              move -60.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            111 "Desktop 11" at 1630.00,129.00 max 148.00 bar 146 colour none
              move -120.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            112 "Desktop 12" at 1782.00,129.00 max 148.00 bar 146 colour none
              move -180.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            113 "Desktop 13" at 1934.00,129.00 max 148.00 bar 146 colour none
              move -240.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            114 "Desktop 14" at 2086.00,129.00 max 148.00 bar 146 colour none
              move -300.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            115 "Desktop 15" at 2238.00,129.00 max 148.00 bar 146 colour none
              move -360.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            116 "Desktop 16" at 2390.00,129.00 max 148.00 bar 146 colour none
              move -420.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
        2.5500 frame: request remeasure, render r0.0000, same labels
        2.5667 frame: request remeasure, render r0.0000, same labels
        2.5833 frame: request remeasure, render r0.0000, same labels
        2.6000 frame: request remeasure, render r0.0000, same labels
        2.6000 dock shows 16 thumbnails, 9 magnified
        2.6167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 140.00,129.00 max 148.00 bar 146 colour E5484D
              move 450.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            102 "Code" over "Desktop 2" at 292.00,129.00 max 148.00 bar 146 colour 3E63DD
              move 390.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            103 "Music" over "Desktop 3" at 444.00,129.00 max 148.00 bar 146 colour 30A46C
              move 330.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            104 "Desktop 4" at 596.00,129.00 max 148.00 bar 146 colour none
              move 270.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            105 "Desktop 5" at 748.00,129.00 max 148.00 bar 146 colour none
              move 210.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            106 "Desktop 6" at 900.00,129.00 max 148.00 bar 146 colour none
              move 150.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            107 "Desktop 7" at 1052.00,129.00 max 148.00 bar 146 colour none
              move 90.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            108 "Desktop 8" at 1204.00,129.00 max 148.00 bar 146 colour none
              move 30.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            109 "Desktop 9" at 1356.00,129.00 max 148.00 bar 146 colour none
              move -30.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            110 "Desktop 10" at 1508.00,129.00 max 148.00 bar 146 colour none
              move -90.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            111 "Desktop 11" at 1660.00,129.00 max 148.00 bar 146 colour none
              move -150.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            112 "Desktop 12" at 1812.00,129.00 max 148.00 bar 146 colour none
              move -210.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            113 "Desktop 13" at 1964.00,129.00 max 148.00 bar 146 colour none
              move -270.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            114 "Desktop 14" at 2116.00,129.00 max 148.00 bar 146 colour none
              move -330.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            115 "Desktop 15" at 2268.00,129.00 max 148.00 bar 146 colour none
              move -390.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            116 "Desktop 16" at 2420.00,129.00 max 148.00 bar 146 colour none
              move -450.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
        2.6333 frame: request remeasure, render r0.0000, same labels
        2.6500 frame: request remeasure, render r0.0000, same labels
        2.6667 frame: request remeasure, render r0.0000, same labels
        2.6833 frame: request remeasure, render r0.0000, same labels
        2.7000 frame: request remeasure, render r0.0000, same labels
        2.7167 frame: request remeasure, render r0.0000, same labels
        2.7333 frame: request remeasure, render r0.0000, same labels
        2.7500 frame: request remeasure, render r0.0000, same labels
        2.7667 frame: request remeasure
          render r0.0000:
            109 "Desktop 9" at 1356.00,129.00 max 148.00 bar 146 colour none
              move -30.00,-69.00 at 2.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
        2.7833 frame: request remeasure, render r0.0000, same labels
        2.8000 frame: request remeasure
          render r0.0000:
            109 "Desktop 9" at 1356.00,129.00 max 148.00 bar 146 colour none
        2.8167 frame: request remeasure, render r0.0000, same labels
        2.8333 frame: request remeasure, render r0.0000, same labels
        2.8500 frame: request remeasure, render r0.0000, same labels
        2.8667 frame: request remeasure, render r0.0000, same labels
        2.8833 frame: request remeasure, render r0.0000, same labels
        2.9000 frame: request remeasure, render r0.0000, same labels
        2.9000 dock has the bar at r1.00
        2.9167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 2.9010 [0.060+0.236 c0.436,0.241,0.514,1.046], same labels
        2.9333 frame: request, render r0.0000, same slide, same labels
        2.9500 frame: request, render r0.0000, same slide, same labels
        2.9667 frame: request, render r0.0377, same slide, same labels
        2.9833 frame: request, render r0.0963, same slide, same labels
        3.0000 frame: request, render r0.1713, same slide, same labels
        3.0167 frame: request, render r0.2635, same slide, same labels
        3.0333 frame: request, render r0.3713, same slide, same labels
        3.0500 frame: request, render r0.4900, same slide, same labels
        3.0667 frame: request, render r0.6106, same slide, same labels
        3.0833 frame: request, render r0.7227, same slide, same labels
        3.1000 frame: request, render r0.8180, same slide, same labels
        3.1167 frame: request, render r0.8925, same slide, same labels
        3.1333 frame: request, render r0.9460, same slide, same labels
        3.1500 frame: request, render r0.9804, same slide, same labels
        3.1667 frame: request, render r0.9981, same slide, same labels
        3.1833 frame: request, render r1.0015, same slide, same labels
        3.2000 frame: request, on every desktop, reader ends, hide
        3.2300 window server 1328, Mission Control ended
        3.2300 dock busy
        3.3000 pointer to 1280,720
        3.6000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request
          render r1.0000, slide 1.0000>0.0000 at 3.5917 [0.008+0.265 c0.488,0.040,0.587,1.003]:
            101 "Mail" over "Desktop 1" at 590.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 682.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 774.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 866.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 958.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1050.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1142.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1234.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1326.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1418.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1510.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1602.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1694.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1786.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1878.00,60.00 max 88.00 bar 40 colour none
            116 "Desktop 16" at 1970.00,60.00 max 88.00 bar 40 colour none
        3.6050 window server 1327, Mission Control began
        3.6167 frame: request, render r0.9792, same slide, same labels
        3.6333 frame: request, render r0.9499, same slide, same labels
        3.6500 frame: request, render r0.9066, same slide, same labels
        3.6667 frame: request, render r0.8481, same slide, same labels
        3.6833 frame: request, render r0.7737, same slide, same labels
        3.7000 frame: request, render r0.6838, same slide, same labels
        3.7167 frame: request, render r0.5809, same slide, same labels
        3.7333 frame: request, render r0.4701, same slide, same labels
        3.7500 frame: request, render r0.3587, same slide, same labels
        3.7667 frame: request, render r0.2552, same slide, same labels
        3.7833 frame: request, render r0.1662, same slide, same labels
        3.8000 frame: request, render r0.0959, same slide, same labels
        3.8167 frame: request, render r0.0456, same slide, same labels
        3.8333 frame: request, render r0.0144, same slide, same labels
        3.8500 frame: request, render r0.0009, same slide, same labels
        3.8667 frame: request, render r0.0000, same labels, on this desktop only
        3.8800 dock shows names row of 16
        3.8833 frame: request, render r0.0000, same labels
        3.9000 frame: request remeasure, render r0.0000, same labels
        3.9167 frame: request remeasure, render r0.0000, same labels
        3.9333 frame: request remeasure, render r0.0000, same labels
        3.9500 frame: request remeasure, render r0.0000, same labels
        3.9667 frame: request remeasure, render r0.0000, same labels
        3.9833 frame: request remeasure, render r0.0000, same labels
        4.0000 frame: request remeasure, render r0.0000, same labels
        4.0167 frame: request remeasure, render r0.0000, same labels
        4.0333 frame: request remeasure, render r0.0000, same labels
        4.0500 frame: request remeasure, render r0.0000, same labels
        4.0667 frame: request remeasure, render r0.0000, same labels
        4.0833 frame: request remeasure, render r0.0000, same labels
        4.1000 frame: request remeasure, render r0.0000, same labels
        4.1000 pointer to 1326,20
        4.1150 dock shows 16 thumbnails, 9 magnified
        4.1167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 140.00,129.00 max 148.00 bar 146 colour E5484D
              move 450.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            102 "Code" over "Desktop 2" at 292.00,129.00 max 148.00 bar 146 colour 3E63DD
              move 390.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            103 "Music" over "Desktop 3" at 444.00,129.00 max 148.00 bar 146 colour 30A46C
              move 330.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            104 "Desktop 4" at 596.00,129.00 max 148.00 bar 146 colour none
              move 270.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            105 "Desktop 5" at 748.00,129.00 max 148.00 bar 146 colour none
              move 210.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            106 "Desktop 6" at 900.00,129.00 max 148.00 bar 146 colour none
              move 150.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            107 "Desktop 7" at 1052.00,129.00 max 148.00 bar 146 colour none
              move 90.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            108 "Desktop 8" at 1204.00,129.00 max 148.00 bar 146 colour none
              move 30.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            109 "Desktop 9" at 1356.00,129.00 max 148.00 bar 146 colour none
              move -30.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            110 "Desktop 10" at 1508.00,129.00 max 148.00 bar 146 colour none
              move -90.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            111 "Desktop 11" at 1660.00,129.00 max 148.00 bar 146 colour none
              move -150.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            112 "Desktop 12" at 1812.00,129.00 max 148.00 bar 146 colour none
              move -210.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            113 "Desktop 13" at 1964.00,129.00 max 148.00 bar 146 colour none
              move -270.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            114 "Desktop 14" at 2116.00,129.00 max 148.00 bar 146 colour none
              move -330.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            115 "Desktop 15" at 2268.00,129.00 max 148.00 bar 146 colour none
              move -390.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            116 "Desktop 16" at 2420.00,129.00 max 148.00 bar 146 colour none
              move -450.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
        4.1333 frame: request remeasure, render r0.0000, same labels
        4.1500 frame: request remeasure, render r0.0000, same labels
        4.1667 frame: request remeasure, render r0.0000, same labels
        4.1833 frame: request remeasure, render r0.0000, same labels
        4.2000 frame: request remeasure, render r0.0000, same labels
        4.2167 frame: request remeasure, render r0.0000, same labels
        4.2333 frame: request remeasure, render r0.0000, same labels
        4.2500 frame: request remeasure, render r0.0000, same labels
        4.2667 frame: request remeasure, render r0.0000, same labels
        4.2833 frame: request remeasure, render r0.0000, same labels
        4.3000 frame: request remeasure, render r0.0000, same labels
        4.3167 frame: request remeasure, render r0.0000, same labels
        4.3333 frame: request remeasure, render r0.0000, same labels
        4.3500 frame: request remeasure, render r0.0000, same labels
        4.3667 frame: request remeasure
          render r0.0000:
            109 "Desktop 9" at 1356.00,129.00 max 148.00 bar 146 colour none
              move -30.00,-69.00 at 4.1167 [0.044+0.197 c0.778,0.857,0.590,0.898]
        4.3833 frame: request remeasure, render r0.0000, same labels
        4.4000 frame: request remeasure
          render r0.0000:
            109 "Desktop 9" at 1356.00,129.00 max 148.00 bar 146 colour none
        4.4167 frame: request remeasure, render r0.0000, same labels
        4.4333 frame: request remeasure, render r0.0000, same labels
        4.4500 frame: request remeasure, render r0.0000, same labels
        4.4667 frame: request remeasure, render r0.0000, same labels
        4.4833 frame: request remeasure, render r0.0000, same labels
        4.5000 frame: request remeasure, render r0.0000, same labels
        4.5000 dock has the bar at r1.00
        4.5167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 4.5010 [0.060+0.236 c0.436,0.241,0.514,1.046], same labels
        4.5333 frame: request, render r0.0000, same slide, same labels
        4.5500 frame: request, render r0.0000, same slide, same labels
        4.5667 frame: request, render r0.0377, same slide, same labels
        4.5833 frame: request, render r0.0963, same slide, same labels
        4.6000 frame: request, render r0.1713, same slide, same labels
        4.6167 frame: request, render r0.2635, same slide, same labels
        4.6333 frame: request, render r0.3713, same slide, same labels
        4.6500 frame: request, render r0.4900, same slide, same labels
        4.6667 frame: request, render r0.6106, same slide, same labels
        4.6833 frame: request, render r0.7227, same slide, same labels
        4.7000 frame: request, render r0.8180, same slide, same labels
        4.7167 frame: request, render r0.8925, same slide, same labels
        4.7333 frame: request, render r0.9460, same slide, same labels
        4.7500 frame: request, render r0.9804, same slide, same labels
        4.7667 frame: request, render r0.9981, same slide, same labels
        4.7833 frame: request, render r1.0015, same slide, same labels
        4.8000 frame: request, on every desktop, reader ends, hide
        4.8300 window server 1328, Mission Control ended
        4.8300 dock busy
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 15
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5000 pointer to 1280,20
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure, render r0.0000, same labels
        0.6000 frame: request remeasure, render r0.0000, same labels
        0.6000 dock shows 15 thumbnails
        0.6167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        0.6333 frame: request remeasure, render r0.0000, same labels
        0.6500 frame: request remeasure, render r0.0000, same labels
        0.6667 frame: request remeasure, render r0.0000, same labels
        0.6833 frame: request remeasure, render r0.0000, same labels
        0.7000 frame: request remeasure, render r0.0000, same labels
        0.7000 pointer to 1280,70
        0.7167 frame: request remeasure, render r0.0000, same labels
        0.7333 frame: request remeasure, render r0.0000, same labels
        0.7500 frame: request remeasure, render r0.0000, same labels
        0.7667 frame: request remeasure, render r0.0000, same labels
        0.7833 frame: request remeasure, render r0.0000, same labels
        0.8000 frame: request remeasure, render r0.0000, same labels
        0.8167 frame: request remeasure, render r0.0000, same labels
        0.8333 frame: request remeasure, render r0.0000, same labels
        0.8500 frame: request remeasure, render r0.0000, same labels
        0.8667 frame: request remeasure, render r0.0000, same labels
        0.8833 frame: request remeasure, render r0.0000, same labels
        0.9000 frame: request remeasure, render r0.0000, same labels
        0.9167 frame: request remeasure, render r0.0000, same labels
        0.9333 frame: request remeasure, render r0.0000, same labels
        0.9500 frame: request remeasure, render r0.0000, same labels
        0.9667 frame: request remeasure, render r0.0000, same labels
        0.9833 frame: request remeasure, render r0.0000, same labels
        1.0000 frame: request remeasure, render r0.0000, same labels
        1.0167 frame: request remeasure, render r0.0000, same labels
        1.0333 frame: request remeasure, keep FAKE-SCREEN|2560|15 doesNotMagnify, render r0.0000, same labels
        1.0500 frame: request remeasure, render r0.0000, same labels
        1.0667 frame: request remeasure, render r0.0000, same labels
        1.0833 frame: request remeasure, render r0.0000, same labels
        1.1000 frame: request remeasure, render r0.0000, same labels
        1.1000 pointer to 1280,720
        1.1167 frame: request remeasure, render r0.0000, same labels
        1.1333 frame: request remeasure, render r0.0000, same labels
        1.1500 frame: request remeasure, render r0.0000, same labels
        1.1667 frame: request remeasure, render r0.0000, same labels
        1.1833 frame: request remeasure, render r0.0000, same labels
        1.2000 frame: request remeasure, render r0.0000, same labels
        1.2167 frame: request remeasure, render r0.0000, same labels
        1.2333 frame: request remeasure, render r0.0000, same labels
        1.2500 frame: request remeasure, render r0.0000, same labels
        1.2667 frame: request remeasure, render r0.0000, same labels
        1.2833 frame: request remeasure, render r0.0000, same labels
        1.3000 frame: request remeasure, render r0.0000, same labels
        1.3000 dock has the bar at r1.00
        1.3167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 1.3010 [0.060+0.236 c0.436,0.241,0.514,1.046], same labels
        1.3333 frame: request, render r0.0000, same slide, same labels
        1.3500 frame: request, render r0.0000, same slide, same labels
        1.3667 frame: request, render r0.0377, same slide, same labels
        1.3833 frame: request, render r0.0963, same slide, same labels
        1.4000 frame: request, render r0.1713, same slide, same labels
        1.4167 frame: request, render r0.2635, same slide, same labels
        1.4333 frame: request, render r0.3713, same slide, same labels
        1.4500 frame: request, render r0.4900, same slide, same labels
        1.4667 frame: request, render r0.6106, same slide, same labels
        1.4833 frame: request, render r0.7227, same slide, same labels
        1.5000 frame: request, render r0.8180, same slide, same labels
        1.5167 frame: request, render r0.8925, same slide, same labels
        1.5333 frame: request, render r0.9460, same slide, same labels
        1.5500 frame: request, render r0.9804, same slide, same labels
        1.5667 frame: request, render r0.9981, same slide, same labels
        1.5833 frame: request, render r1.0015, same slide, same labels
        1.6000 frame: request, on every desktop, reader ends, hide
        1.6300 window server 1328, Mission Control ended
        1.6300 dock busy
        2.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request
          render r1.0000, slide 1.0000>0.0000 at 1.9917 [0.008+0.265 c0.488,0.040,0.587,1.003]:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
        2.0050 window server 1327, Mission Control began
        2.0167 frame: request, render r0.9792, same slide, same labels
        2.0333 frame: request, render r0.9499, same slide, same labels
        2.0500 frame: request, render r0.9066, same slide, same labels
        2.0667 frame: request, render r0.8481, same slide, same labels
        2.0833 frame: request, render r0.7737, same slide, same labels
        2.1000 frame: request, render r0.6838, same slide, same labels
        2.1167 frame: request, render r0.5809, same slide, same labels
        2.1333 frame: request, render r0.4701, same slide, same labels
        2.1500 frame: request, render r0.3587, same slide, same labels
        2.1667 frame: request, render r0.2552, same slide, same labels
        2.1833 frame: request, render r0.1662, same slide, same labels
        2.2000 frame: request, render r0.0959, same slide, same labels
        2.2167 frame: request, render r0.0456, same slide, same labels
        2.2333 frame: request, render r0.0144, same slide, same labels
        2.2500 frame: request, render r0.0009, same slide, same labels
        2.2667 frame: request, render r0.0000, same labels, on this desktop only
        2.2800 dock shows names row of 15
        2.2833 frame: request, render r0.0000, same labels
        2.3000 frame: request remeasure, render r0.0000, same labels
        2.3167 frame: request remeasure, render r0.0000, same labels
        2.3333 frame: request remeasure, render r0.0000, same labels
        2.3500 frame: request remeasure, render r0.0000, same labels
        2.3667 frame: request remeasure, render r0.0000, same labels
        2.3833 frame: request remeasure, render r0.0000, same labels
        2.4000 frame: request remeasure, render r0.0000, same labels
        2.4167 frame: request remeasure, render r0.0000, same labels
        2.4333 frame: request remeasure, render r0.0000, same labels
        2.4500 frame: request remeasure, render r0.0000, same labels
        2.4667 frame: request remeasure, render r0.0000, same labels
        2.4833 frame: request remeasure, render r0.0000, same labels
        2.5000 frame: request remeasure, render r0.0000, same labels
        2.5000 pointer to 1280,20
        2.5167 frame: request remeasure, render r0.0000, same labels
        2.5333 frame: request remeasure, render r0.0000, same labels
        2.5500 frame: request remeasure, render r0.0000, same labels
        2.5667 frame: request remeasure, render r0.0000, same labels
        2.5833 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
              move 490.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
              move 420.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
              move 350.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
              move 280.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
              move 210.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
              move 140.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
              move 70.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
              move 0.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
              move -70.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
              move -140.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
              move -210.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
              move -280.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
              move -350.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
              move -420.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
              move -490.00,-69.00 at 2.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
        2.6000 frame: request remeasure, render r0.0000, same labels
        2.6000 dock shows 15 thumbnails
        2.6167 frame: request remeasure, render r0.0000, same labels
        2.6333 frame: request remeasure, render r0.0000, same labels
        2.6500 frame: request remeasure, render r0.0000, same labels
        2.6667 frame: request remeasure, render r0.0000, same labels
        2.6833 frame: request remeasure, render r0.0000, same labels
        2.7000 frame: request remeasure, render r0.0000, same labels
        2.7167 frame: request remeasure, render r0.0000, same labels
        2.7333 frame: request remeasure, render r0.0000, same labels
        2.7500 frame: request remeasure, render r0.0000, same labels
        2.7667 frame: request remeasure, render r0.0000, same labels
        2.7833 frame: request remeasure, render r0.0000, same labels
        2.8000 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        2.8167 frame: request remeasure, render r0.0000, same labels
        2.8333 frame: request remeasure, render r0.0000, same labels
        2.8500 frame: request remeasure, render r0.0000, same labels
        2.8667 frame: request remeasure, render r0.0000, same labels
        2.8833 frame: request remeasure, render r0.0000, same labels
        2.9000 frame: request remeasure, render r0.0000, same labels
        2.9000 dock has the bar at r1.00
        2.9167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 2.9010 [0.060+0.236 c0.436,0.241,0.514,1.046], same labels
        2.9333 frame: request, render r0.0000, same slide, same labels
        2.9500 frame: request, render r0.0000, same slide, same labels
        2.9667 frame: request, render r0.0377, same slide, same labels
        2.9833 frame: request, render r0.0963, same slide, same labels
        3.0000 frame: request, render r0.1713, same slide, same labels
        3.0167 frame: request, render r0.2635, same slide, same labels
        3.0333 frame: request, render r0.3713, same slide, same labels
        3.0500 frame: request, render r0.4900, same slide, same labels
        3.0667 frame: request, render r0.6106, same slide, same labels
        3.0833 frame: request, render r0.7227, same slide, same labels
        3.1000 frame: request, render r0.8180, same slide, same labels
        3.1167 frame: request, render r0.8925, same slide, same labels
        3.1333 frame: request, render r0.9460, same slide, same labels
        3.1500 frame: request, render r0.9804, same slide, same labels
        3.1667 frame: request, render r0.9981, same slide, same labels
        3.1833 frame: request, render r1.0015, same slide, same labels
        3.2000 frame: request, on every desktop, reader ends, hide
        3.2300 window server 1328, Mission Control ended
        3.2300 dock busy
        3.3000 pointer to 1280,720
        3.6000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request
          render r1.0000, slide 1.0000>0.0000 at 3.5917 [0.008+0.265 c0.488,0.040,0.587,1.003]:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
        3.6050 window server 1327, Mission Control began
        3.6167 frame: request, render r0.9792, same slide, same labels
        3.6333 frame: request, render r0.9499, same slide, same labels
        3.6500 frame: request, render r0.9066, same slide, same labels
        3.6667 frame: request, render r0.8481, same slide, same labels
        3.6833 frame: request, render r0.7737, same slide, same labels
        3.7000 frame: request, render r0.6838, same slide, same labels
        3.7167 frame: request, render r0.5809, same slide, same labels
        3.7333 frame: request, render r0.4701, same slide, same labels
        3.7500 frame: request, render r0.3587, same slide, same labels
        3.7667 frame: request, render r0.2552, same slide, same labels
        3.7833 frame: request, render r0.1662, same slide, same labels
        3.8000 frame: request, render r0.0959, same slide, same labels
        3.8167 frame: request, render r0.0456, same slide, same labels
        3.8333 frame: request, render r0.0144, same slide, same labels
        3.8500 frame: request, render r0.0009, same slide, same labels
        3.8667 frame: request, render r0.0000, same labels, on this desktop only
        3.8800 dock shows names row of 15
        3.8833 frame: request, render r0.0000, same labels
        3.9000 frame: request remeasure, render r0.0000, same labels
        3.9167 frame: request remeasure, render r0.0000, same labels
        3.9333 frame: request remeasure, render r0.0000, same labels
        3.9500 frame: request remeasure, render r0.0000, same labels
        3.9667 frame: request remeasure, render r0.0000, same labels
        3.9833 frame: request remeasure, render r0.0000, same labels
        4.0000 frame: request remeasure, render r0.0000, same labels
        4.0167 frame: request remeasure, render r0.0000, same labels
        4.0333 frame: request remeasure, render r0.0000, same labels
        4.0500 frame: request remeasure, render r0.0000, same labels
        4.0667 frame: request remeasure, render r0.0000, same labels
        4.0833 frame: request remeasure, render r0.0000, same labels
        4.1000 frame: request remeasure, render r0.0000, same labels
        4.1000 pointer to 300,20
        4.1167 frame: request remeasure, render r0.0000, same labels
        4.1333 frame: request remeasure, render r0.0000, same labels
        4.1500 frame: request remeasure, render r0.0000, same labels
        4.1667 frame: request remeasure, render r0.0000, same labels
        4.1833 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
              move 490.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
              move 420.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
              move 350.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
              move 280.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
              move 210.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
              move 140.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
              move 70.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
              move 0.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
              move -70.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
              move -140.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
              move -210.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
              move -280.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
              move -350.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
              move -420.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
              move -490.00,-69.00 at 4.1083 [0.092+0.200 c0.100,0.400,0.600,1.050]
        4.2000 frame: request remeasure, render r0.0000, same labels
        4.2000 dock shows 15 thumbnails
        4.2167 frame: request remeasure, render r0.0000, same labels
        4.2333 frame: request remeasure, render r0.0000, same labels
        4.2500 frame: request remeasure, render r0.0000, same labels
        4.2667 frame: request remeasure, render r0.0000, same labels
        4.2833 frame: request remeasure, render r0.0000, same labels
        4.3000 frame: request remeasure, render r0.0000, same labels
        4.3167 frame: request remeasure, render r0.0000, same labels
        4.3333 frame: request remeasure, render r0.0000, same labels
        4.3500 frame: request remeasure, render r0.0000, same labels
        4.3667 frame: request remeasure, render r0.0000, same labels
        4.3833 frame: request remeasure, render r0.0000, same labels
        4.4000 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        4.4167 frame: request remeasure, render r0.0000, same labels
        4.4333 frame: request remeasure, render r0.0000, same labels
        4.4500 frame: request remeasure, render r0.0000, same labels
        4.4667 frame: request remeasure, render r0.0000, same labels
        4.4833 frame: request remeasure, render r0.0000, same labels
        4.5000 frame: request remeasure, render r0.0000, same labels
        4.5000 dock has the bar at r1.00
        4.5167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 4.5010 [0.060+0.236 c0.436,0.241,0.514,1.046], same labels
        4.5333 frame: request, render r0.0000, same slide, same labels
        4.5500 frame: request, render r0.0000, same slide, same labels
        4.5667 frame: request, render r0.0377, same slide, same labels
        4.5833 frame: request, render r0.0963, same slide, same labels
        4.6000 frame: request, render r0.1713, same slide, same labels
        4.6167 frame: request, render r0.2635, same slide, same labels
        4.6333 frame: request, render r0.3713, same slide, same labels
        4.6500 frame: request, render r0.4900, same slide, same labels
        4.6667 frame: request, render r0.6106, same slide, same labels
        4.6833 frame: request, render r0.7227, same slide, same labels
        4.7000 frame: request, render r0.8180, same slide, same labels
        4.7167 frame: request, render r0.8925, same slide, same labels
        4.7333 frame: request, render r0.9460, same slide, same labels
        4.7500 frame: request, render r0.9804, same slide, same labels
        4.7667 frame: request, render r0.9981, same slide, same labels
        4.7833 frame: request, render r1.0015, same slide, same labels
        4.8000 frame: request, on every desktop, reader ends, hide
        4.8300 window server 1328, Mission Control ended
        4.8300 dock busy
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 kept from before: FAKE-SCREEN|2560|16 magnifies
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 16
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 590.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 682.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 774.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 866.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 958.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1050.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1142.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1234.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1326.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1418.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1510.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1602.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1694.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1786.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1878.00,60.00 max 88.00 bar 40 colour none
            116 "Desktop 16" at 1970.00,60.00 max 88.00 bar 40 colour none
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5000 pointer to 1052,20
        0.5150 dock shows 16 thumbnails, 7 magnified
        0.5167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 140.00,129.00 max 148.00 bar 146 colour E5484D
              move 450.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            102 "Code" over "Desktop 2" at 292.00,129.00 max 148.00 bar 146 colour 3E63DD
              move 390.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            103 "Music" over "Desktop 3" at 444.00,129.00 max 148.00 bar 146 colour 30A46C
              move 330.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            104 "Desktop 4" at 596.00,129.00 max 148.00 bar 146 colour none
              move 270.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            105 "Desktop 5" at 748.00,129.00 max 148.00 bar 146 colour none
              move 210.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            106 "Desktop 6" at 900.00,129.00 max 148.00 bar 146 colour none
              move 150.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            107 "Desktop 7" at 1052.00,129.00 max 148.00 bar 146 colour none
              move 90.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            108 "Desktop 8" at 1204.00,129.00 max 148.00 bar 146 colour none
              move 30.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            109 "Desktop 9" at 1356.00,129.00 max 148.00 bar 146 colour none
              move -30.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            110 "Desktop 10" at 1508.00,129.00 max 148.00 bar 146 colour none
              move -90.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            111 "Desktop 11" at 1660.00,129.00 max 148.00 bar 146 colour none
              move -150.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            112 "Desktop 12" at 1812.00,129.00 max 148.00 bar 146 colour none
              move -210.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            113 "Desktop 13" at 1964.00,129.00 max 148.00 bar 146 colour none
              move -270.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            114 "Desktop 14" at 2116.00,129.00 max 148.00 bar 146 colour none
              move -330.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            115 "Desktop 15" at 2268.00,129.00 max 148.00 bar 146 colour none
              move -390.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            116 "Desktop 16" at 2420.00,129.00 max 148.00 bar 146 colour none
              move -450.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure, render r0.0000, same labels
        0.6000 frame: request remeasure, render r0.0000, same labels
        0.6167 frame: request remeasure, render r0.0000, same labels
        0.6333 frame: request remeasure, render r0.0000, same labels
        0.6500 frame: request remeasure, render r0.0000, same labels
        0.6667 frame: request remeasure, render r0.0000, same labels
        0.6833 frame: request remeasure, render r0.0000, same labels
        0.7000 frame: request remeasure, render r0.0000, same labels
        0.7167 frame: request remeasure, render r0.0000, same labels
        0.7333 frame: request remeasure, render r0.0000, same labels
        0.7500 frame: request remeasure, render r0.0000, same labels
        0.7667 frame: request remeasure
          render r0.0000:
            107 "Desktop 7" at 1052.00,129.00 max 148.00 bar 146 colour none
              move 90.00,-69.00 at 0.5167 [0.044+0.197 c0.778,0.857,0.590,0.898]
        0.7833 frame: request remeasure, render r0.0000, same labels
        0.8000 frame: request remeasure
          render r0.0000:
            107 "Desktop 7" at 1052.00,129.00 max 148.00 bar 146 colour none
        0.8000 pointer to 1052,70
        0.8167 frame: request remeasure, render r0.0000, same labels
        0.8333 frame: request remeasure, render r0.0000, same labels
        0.8500 frame: request remeasure, render r0.0000, same labels
        0.8667 frame: request remeasure, render r0.0000, same labels
        0.8833 frame: request remeasure, render r0.0000, same labels
        0.9000 frame: request remeasure, render r0.0000, same labels
        0.9167 frame: request remeasure, render r0.0000, same labels
        0.9333 frame: request remeasure, render r0.0000, same labels
        0.9500 frame: request remeasure, render r0.0000, same labels
        0.9667 frame: request remeasure, render r0.0000, same labels
        0.9833 frame: request remeasure, render r0.0000, same labels
        1.0000 frame: request remeasure, render r0.0000, same labels
        1.0080 dock shows 16 thumbnails, 7 magnified
        1.0090 pointer to 1082,70
        1.0167 frame: request remeasure, render r0.0000, same labels
        1.0247 dock shows 16 thumbnails, 7 magnified
        1.0257 pointer to 1112,70
        1.0333 frame: request remeasure
          render r0.0000:
            107 "Desktop 7" at 1052.00,129.00 max 148.00 bar 146 colour none
            108 "Desktop 8" at 1204.00,129.00 max 148.00 bar 146 colour none
        1.0413 dock shows 16 thumbnails, 7 magnified
        1.0423 pointer to 1142,70
        1.0500 frame: request remeasure, render r0.0000, same labels
        1.0580 dock shows 16 thumbnails, 8 magnified
        1.0590 pointer to 1172,70
        1.0667 frame: request remeasure, render r0.0000, same labels
        1.0747 dock shows 16 thumbnails, 8 magnified
        1.0757 pointer to 1202,70
        1.0833 frame: request remeasure, render r0.0000, same labels
        1.0913 dock shows 16 thumbnails, 8 magnified
        1.0923 pointer to 1232,70
        1.1000 frame: request remeasure, render r0.0000, same labels
        1.1080 dock shows 16 thumbnails, 8 magnified
        1.1090 pointer to 1262,70
        1.1167 frame: request remeasure
          render r0.0000:
            108 "Desktop 8" at 1204.00,129.00 max 148.00 bar 146 colour none
            109 "Desktop 9" at 1356.00,129.00 max 148.00 bar 146 colour none
        1.1247 dock shows 16 thumbnails, 8 magnified
        1.1257 pointer to 1292,70
        1.1333 frame: request remeasure, render r0.0000, same labels
        1.1413 dock shows 16 thumbnails, 9 magnified
        1.1423 pointer to 1322,70
        1.1500 frame: request remeasure, render r0.0000, same labels
        1.1580 dock shows 16 thumbnails, 9 magnified
        1.1590 pointer to 1352,70
        1.1667 frame: request remeasure, render r0.0000, same labels
        1.1747 dock shows 16 thumbnails, 9 magnified
        1.1757 pointer to 1382,70
        1.1833 frame: request remeasure, render r0.0000, same labels
        1.1913 dock shows 16 thumbnails, 9 magnified
        1.1923 pointer to 1412,70
        1.2000 frame: request remeasure
          render r0.0000:
            109 "Desktop 9" at 1356.00,129.00 max 148.00 bar 146 colour none
            110 "Desktop 10" at 1508.00,129.00 max 148.00 bar 146 colour none
        1.2080 dock shows 16 thumbnails, 9 magnified
        1.2090 pointer to 1442,70
        1.2167 frame: request remeasure, render r0.0000, same labels
        1.2247 dock shows 16 thumbnails, 10 magnified
        1.2257 pointer to 1472,70
        1.2333 frame: request remeasure, render r0.0000, same labels
        1.2413 dock shows 16 thumbnails, 10 magnified
        1.2423 pointer to 1502,70
        1.2500 frame: request remeasure, render r0.0000, same labels
        1.2580 dock shows 16 thumbnails, 10 magnified
        1.2590 pointer to 1532,70
        1.2667 frame: request remeasure, render r0.0000, same labels
        1.2833 frame: request remeasure
          render r0.0000:
            110 "Desktop 10" at 1508.00,129.00 max 148.00 bar 146 colour none
        1.2900 dock shows 16 thumbnails, 10 magnified
        1.3000 frame: request remeasure, render r0.0000, same labels
        1.3167 frame: request remeasure, render r0.0000, same labels
        1.3333 frame: request remeasure, render r0.0000, same labels
        1.3500 frame: request remeasure, render r0.0000, same labels
        1.3667 frame: request remeasure, render r0.0000, same labels
        1.3833 frame: request remeasure, render r0.0000, same labels
        1.4000 frame: request remeasure, render r0.0000, same labels
        1.4167 frame: request remeasure, render r0.0000, same labels
        1.4333 frame: request remeasure, render r0.0000, same labels
        1.4500 frame: request remeasure, render r0.0000, same labels
        1.4667 frame: request remeasure, render r0.0000, same labels
        1.4833 frame: request remeasure, render r0.0000, same labels
        1.5000 frame: request remeasure, render r0.0000, same labels
        1.5000 pointer to 2420,70
        1.5167 frame: request remeasure
          render r0.0000:
            110 "Desktop 10" at 1508.00,129.00 max 148.00 bar 146 colour none
            112 "Desktop 12" at 1812.00,129.00 max 148.00 bar 146 colour none
            113 "Desktop 13" at 1964.00,129.00 max 148.00 bar 146 colour none
            114 "Desktop 14" at 2116.00,129.00 max 148.00 bar 146 colour none
            115 "Desktop 15" at 2268.00,129.00 max 148.00 bar 146 colour none
            116 "Desktop 16" at 2420.00,129.00 max 148.00 bar 146 colour none
        1.5200 dock shows 16 thumbnails, 16 magnified
        1.5333 frame: request remeasure, render r0.0000, same labels
        1.5500 frame: request remeasure, render r0.0000, same labels
        1.5667 frame: request remeasure
          render r0.0000:
            116 "Desktop 16" at 2420.00,129.00 max 148.00 bar 146 colour none
        1.5833 frame: request remeasure, render r0.0000, same labels
        1.6000 frame: request remeasure, render r0.0000, same labels
        1.6000 dock shows 16 thumbnails -20 off the middle, 16 magnified
        1.6167 frame: request remeasure
          render r0.0000:
            116 "Desktop 16" at 2400.00,129.00 max 148.00 bar 146 colour none
              shift 20.00 at 1.6005 [0.040+0.220 c0.000,0.600,0.600,1.050]
        1.6333 frame: request remeasure, render r0.0000, same labels
        1.6500 frame: request remeasure, render r0.0000, same labels
        1.6667 frame: request remeasure, render r0.0000, same labels
        1.6833 frame: request remeasure, render r0.0000, same labels
        1.7000 frame: request remeasure, render r0.0000, same labels
        1.7167 frame: request remeasure, render r0.0000, same labels
        1.7333 frame: request remeasure, render r0.0000, same labels
        1.7500 frame: request remeasure, render r0.0000, same labels
        1.7667 frame: request remeasure, render r0.0000, same labels
        1.7833 frame: request remeasure, render r0.0000, same labels
        1.8000 frame: request remeasure, render r0.0000, same labels
        1.8167 frame: request remeasure, render r0.0000, same labels
        1.8333 frame: request remeasure, render r0.0000, same labels
        1.8500 frame: request remeasure, render r0.0000, same labels
        1.8667 frame: request remeasure
          render r0.0000:
            116 "Desktop 16" at 2400.00,129.00 max 148.00 bar 146 colour none
        1.8833 frame: request remeasure, render r0.0000, same labels
        1.9000 frame: request remeasure, render r0.0000, same labels
        1.9167 frame: request remeasure, render r0.0000, same labels
        1.9333 frame: request remeasure, render r0.0000, same labels
        1.9500 frame: request remeasure, render r0.0000, same labels
        1.9667 frame: request remeasure, render r0.0000, same labels
        1.9833 frame: request remeasure, render r0.0000, same labels
        2.0000 frame: request remeasure, render r0.0000, same labels
        2.0000 pointer to 1280,720
        2.0167 frame: request remeasure, render r0.0000, no labels
        2.0333 frame: request remeasure, render r0.0000, no labels
        2.0500 frame: request remeasure, render r0.0000, no labels
        2.0500 dock shows 16 thumbnails -20 off the middle
        2.0667 frame: request remeasure, render r0.0000, no labels
        2.0833 frame: request remeasure, render r0.0000, no labels
        2.1000 frame: request remeasure, render r0.0000, no labels
        2.1000 dock shows 16 thumbnails
        2.1167 frame: request remeasure, render r0.0000, no labels
        2.1333 frame: request remeasure, render r0.0000, no labels
        2.1500 frame: request remeasure, render r0.0000, no labels
        2.1667 frame: request remeasure, render r0.0000, no labels
        2.1833 frame: request remeasure, render r0.0000, no labels
        2.2000 frame: request remeasure, render r0.0000, no labels
        2.2167 frame: request remeasure, render r0.0000, no labels
        2.2333 frame: request remeasure, render r0.0000, no labels
        2.2500 frame: request remeasure, render r0.0000, no labels
        2.2667 frame: request remeasure, render r0.0000, no labels
        2.2833 frame: request remeasure, render r0.0000, no labels
        2.3000 frame: request remeasure, render r0.0000, no labels
        2.3167 frame: request remeasure, render r0.0000, no labels
        2.3333 frame: request remeasure, render r0.0000, no labels
        2.3500 frame: request remeasure, render r0.0000, no labels
        2.3667 frame: request remeasure, render r0.0000, no labels
        2.3833 frame: request remeasure, render r0.0000, no labels
        2.4000 frame: request remeasure, render r0.0000, no labels
        2.4000 dock has the bar at r1.00
        2.4167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 2.4010 [0.060+0.236 c0.436,0.241,0.514,1.046], no labels
        2.4333 frame: request, render r0.0000, same slide, no labels
        2.4500 frame: request, render r0.0000, same slide, no labels
        2.4667 frame: request, render r0.0377, same slide, no labels
        2.4833 frame: request, render r0.0963, same slide, no labels
        2.5000 frame: request, render r0.1713, same slide, no labels
        2.5167 frame: request, render r0.2635, same slide, no labels
        2.5333 frame: request, render r0.3713, same slide, no labels
        2.5500 frame: request, render r0.4900, same slide, no labels
        2.5667 frame: request, render r0.6106, same slide, no labels
        2.5833 frame: request, render r0.7227, same slide, no labels
        2.6000 frame: request, render r0.8180, same slide, no labels
        2.6167 frame: request, render r0.8925, same slide, no labels
        2.6333 frame: request, render r0.9460, same slide, no labels
        2.6500 frame: request, render r0.9804, same slide, no labels
        2.6667 frame: request, render r0.9981, same slide, no labels
        2.6833 frame: request, render r1.0015, same slide, no labels
        2.7000 frame: request, on every desktop, reader ends, hide
        2.7300 window server 1328, Mission Control ended
        2.7300 dock busy
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 15
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5000 pointer to 636,20
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5500 dock shows 15 thumbnails 300 off the middle
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 446.00,129.00 max 158.00 bar 146 colour E5484D
              move 190.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            102 "Code" over "Desktop 2" at 608.00,129.00 max 158.00 bar 146 colour 3E63DD
              move 120.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            103 "Music" over "Desktop 3" at 770.00,129.00 max 158.00 bar 146 colour 30A46C
              move 50.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            104 "Desktop 4" at 932.00,129.00 max 158.00 bar 146 colour none
              move -20.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            105 "Desktop 5" at 1094.00,129.00 max 158.00 bar 146 colour none
              move -90.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            106 "Desktop 6" at 1256.00,129.00 max 158.00 bar 146 colour none
              move -160.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            107 "Desktop 7" at 1418.00,129.00 max 158.00 bar 146 colour none
              move -230.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            108 "Desktop 8" at 1580.00,129.00 max 158.00 bar 146 colour none
              move -300.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            109 "Desktop 9" at 1742.00,129.00 max 158.00 bar 146 colour none
              move -370.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            110 "Desktop 10" at 1904.00,129.00 max 158.00 bar 146 colour none
              move -440.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            111 "Desktop 11" at 2066.00,129.00 max 158.00 bar 146 colour none
              move -510.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            112 "Desktop 12" at 2228.00,129.00 max 158.00 bar 146 colour none
              move -580.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            113 "Desktop 13" at 2390.00,129.00 max 158.00 bar 146 colour none
              move -650.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            114 "Desktop 14" at 2552.00,129.00 max 158.00 bar 146 colour none
              move -720.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            115 "Desktop 15" at 2714.00,129.00 max 158.00 bar 146 colour none
              move -790.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
        0.6000 frame: request remeasure, render r0.0000, same labels
        0.6167 frame: request remeasure, render r0.0000, same labels
        0.6333 frame: request remeasure, render r0.0000, same labels
        0.6500 frame: request remeasure, render r0.0000, same labels
        0.6667 frame: request remeasure, render r0.0000, same labels
        0.6833 frame: request remeasure, render r0.0000, same labels
        0.7000 frame: request remeasure, render r0.0000, same labels
        0.7167 frame: request remeasure, render r0.0000, same labels
        0.7333 frame: request remeasure, render r0.0000, same labels
        0.7500 frame: request remeasure, render r0.0000, same labels
        0.7667 frame: request remeasure, render r0.0000, same labels
        0.7833 frame: request remeasure, render r0.0000, same labels
        0.8000 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 446.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 608.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 770.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 932.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 1094.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 1256.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1418.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1580.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1742.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1904.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 2066.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 2228.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2390.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2552.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2714.00,129.00 max 158.00 bar 146 colour none
        0.8000 pointer to 608,70
        0.8167 frame: request remeasure, render r0.0000, same labels
        0.8333 frame: request remeasure, render r0.0000, same labels
        0.8500 frame: request remeasure, render r0.0000, same labels
        0.8667 frame: request remeasure, render r0.0000, same labels
        0.8833 frame: request remeasure, render r0.0000, same labels
        0.9000 frame: request remeasure, render r0.0000, same labels
        0.9167 frame: request remeasure, render r0.0000, same labels
        0.9333 frame: request remeasure, render r0.0000, same labels
        0.9500 frame: request remeasure, render r0.0000, same labels
        0.9667 frame: request remeasure, render r0.0000, same labels
        0.9833 frame: request remeasure, render r0.0000, same labels
        1.0000 frame: request remeasure, render r0.0000, same labels
        1.0000 pointer to 1280,720
        1.0167 frame: request remeasure, render r0.0000, same labels
        1.0333 frame: request remeasure, render r0.0000, same labels
        1.0500 frame: request remeasure, render r0.0000, same labels
        1.0667 frame: request remeasure, render r0.0000, same labels
        1.0833 frame: request remeasure, render r0.0000, same labels
        1.1000 frame: request remeasure, render r0.0000, same labels
        1.1000 dock shows 15 thumbnails
        1.1167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
              shift 300.00 at 1.1005 [0.040+0.220 c0.000,0.600,0.600,1.050]
        1.1333 frame: request remeasure, render r0.0000, same labels
        1.1500 frame: request remeasure, render r0.0000, same labels
        1.1667 frame: request remeasure, render r0.0000, same labels
        1.1833 frame: request remeasure, render r0.0000, same labels
        1.2000 frame: request remeasure, render r0.0000, same labels
        1.2167 frame: request remeasure, render r0.0000, same labels
        1.2333 frame: request remeasure, render r0.0000, same labels
        1.2500 frame: request remeasure, render r0.0000, same labels
        1.2667 frame: request remeasure, render r0.0000, same labels
        1.2833 frame: request remeasure, render r0.0000, same labels
        1.3000 frame: request remeasure, render r0.0000, same labels
        1.3167 frame: request remeasure, render r0.0000, same labels
        1.3333 frame: request remeasure, render r0.0000, same labels
        1.3500 frame: request remeasure, render r0.0000, same labels
        1.3667 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.3833 frame: request remeasure, render r0.0000, same labels
        1.4000 frame: request remeasure, render r0.0000, same labels
        1.4167 frame: request remeasure, render r0.0000, same labels
        1.4333 frame: request remeasure, render r0.0000, same labels
        1.4500 frame: request remeasure, render r0.0000, same labels
        1.4667 frame: request remeasure, render r0.0000, same labels
        1.4833 frame: request remeasure, render r0.0000, same labels
        1.5000 frame: request remeasure, render r0.0000, same labels
        1.5000 dock has the bar at r1.00
        1.5167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 1.5010 [0.060+0.236 c0.436,0.241,0.514,1.046], same labels
        1.5333 frame: request, render r0.0000, same slide, same labels
        1.5500 frame: request, render r0.0000, same slide, same labels
        1.5667 frame: request, render r0.0377, same slide, same labels
        1.5833 frame: request, render r0.0963, same slide, same labels
        1.6000 frame: request, render r0.1713, same slide, same labels
        1.6167 frame: request, render r0.2635, same slide, same labels
        1.6333 frame: request, render r0.3713, same slide, same labels
        1.6500 frame: request, render r0.4900, same slide, same labels
        1.6667 frame: request, render r0.6106, same slide, same labels
        1.6833 frame: request, render r0.7227, same slide, same labels
        1.7000 frame: request, render r0.8180, same slide, same labels
        1.7167 frame: request, render r0.8925, same slide, same labels
        1.7333 frame: request, render r0.9460, same slide, same labels
        1.7500 frame: request, render r0.9804, same slide, same labels
        1.7667 frame: request, render r0.9981, same slide, same labels
        1.7833 frame: request, render r1.0015, same slide, same labels
        1.8000 frame: request, on every desktop, reader ends, hide
        1.8300 window server 1328, Mission Control ended
        1.8300 dock busy
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 15
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5000 pointer to 1280,20
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5500 dock shows 15 thumbnails
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
              move 490.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
              move 420.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
              move 350.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
              move 280.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
              move 210.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
              move 140.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
              move 70.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
              move 0.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
              move -70.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
              move -140.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
              move -210.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
              move -280.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
              move -350.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
              move -420.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
              move -490.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
        0.6000 frame: request remeasure, render r0.0000, same labels
        0.6167 frame: request remeasure, render r0.0000, same labels
        0.6333 frame: request remeasure, render r0.0000, same labels
        0.6500 frame: request remeasure, render r0.0000, same labels
        0.6667 frame: request remeasure, render r0.0000, same labels
        0.6833 frame: request remeasure, render r0.0000, same labels
        0.7000 frame: request remeasure, render r0.0000, same labels
        0.7167 frame: request remeasure, render r0.0000, same labels
        0.7333 frame: request remeasure, render r0.0000, same labels
        0.7500 frame: request remeasure, render r0.0000, same labels
        0.7667 frame: request remeasure, render r0.0000, same labels
        0.7833 frame: request remeasure, render r0.0000, same labels
        0.8000 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        0.8000 pointer to 1280,70
        0.8167 frame: request remeasure, render r0.0000, same labels
        0.8333 frame: request remeasure, render r0.0000, same labels
        0.8500 frame: request remeasure, render r0.0000, same labels
        0.8667 frame: request remeasure, render r0.0000, same labels
        0.8833 frame: request remeasure, render r0.0000, same labels
        0.9000 frame: request remeasure, render r0.0000, same labels
        0.9167 frame: request remeasure, render r0.0000, same labels
        0.9333 frame: request remeasure, render r0.0000, same labels
        0.9500 frame: request remeasure, render r0.0000, same labels
        0.9667 frame: request remeasure, render r0.0000, same labels
        0.9833 frame: request remeasure, render r0.0000, same labels
        1.0000 frame: request remeasure, render r0.0000, same labels
        1.0000 pointer to 1280,720
        1.0167 frame: request remeasure, render r0.0000, same labels
        1.0333 frame: request remeasure, render r0.0000, same labels
        1.0500 frame: request remeasure, render r0.0000, same labels
        1.0667 frame: request remeasure, render r0.0000, same labels
        1.0833 frame: request remeasure, render r0.0000, same labels
        1.1000 frame: request remeasure, render r0.0000, same labels
        1.1000 click
        1.1000 dock busy
        1.1167 frame: request
          render r0.0000, slide 0.0000>1.0000 at 1.0917 [0.064+0.236 c0.814,0.835,0.185,0.884], same labels
        1.1333 frame: request, render r0.0000, same slide, same labels
        1.1500 frame: request, render r0.0116, same slide, same labels
        1.1667 frame: request, render r0.0866, same slide, same labels
        1.1833 frame: request, render r0.1662, same slide, same labels
        1.2000 frame: request, render r0.2521, same slide, same labels
        1.2100 dock has the bar at r0.00
        1.2167 frame: request, render r0.3469, same slide, same labels
        1.2333 frame: request, render r0.4560, same slide, same labels
        1.2500 frame: request, render r0.5933, same slide, same labels
        1.2667 frame: request, render r0.7861, same slide, same labels
        1.2833 frame: request, render r0.8891, same slide, same labels
        1.3000 frame: request, render r0.9264, same slide, same labels
        1.3000 dock has the bar at r0.60
        1.3167 frame: request, render r0.9485, same slide, same labels
        1.3333 frame: request, render r0.9648, same slide, same labels
        1.3500 frame: request, render r0.9780, same slide, same labels
        1.3667 frame: request, render r0.9895, same slide, same labels
        1.3800 dock shows no Mission Control
        1.3833 frame: request, render r1.0000, same slide, same labels
        1.4000 frame: request, on every desktop, reader ends, hide
        1.4200 window server 1328, Mission Control ended
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 15
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5000 pointer to 1280,20
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5500 dock shows 15 thumbnails
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
              move 490.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
              move 420.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
              move 350.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
              move 280.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
              move 210.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
              move 140.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
              move 70.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
              move 0.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
              move -70.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
              move -140.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
              move -210.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
              move -280.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
              move -350.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
              move -420.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
              move -490.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
        0.6000 frame: request remeasure, render r0.0000, same labels
        0.6167 frame: request remeasure, render r0.0000, same labels
        0.6333 frame: request remeasure, render r0.0000, same labels
        0.6500 frame: request remeasure, render r0.0000, same labels
        0.6667 frame: request remeasure, render r0.0000, same labels
        0.6833 frame: request remeasure, render r0.0000, same labels
        0.7000 frame: request remeasure, render r0.0000, same labels
        0.7167 frame: request remeasure, render r0.0000, same labels
        0.7333 frame: request remeasure, render r0.0000, same labels
        0.7500 frame: request remeasure, render r0.0000, same labels
        0.7667 frame: request remeasure, render r0.0000, same labels
        0.7833 frame: request remeasure, render r0.0000, same labels
        0.8000 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        0.8000 pointer to 1280,70
        0.8167 frame: request remeasure, render r0.0000, same labels
        0.8333 frame: request remeasure, render r0.0000, same labels
        0.8500 frame: request remeasure, render r0.0000, same labels
        0.8667 frame: request remeasure, render r0.0000, same labels
        0.8833 frame: request remeasure, render r0.0000, same labels
        0.9000 frame: request remeasure, render r0.0000, same labels
        0.9167 frame: request remeasure, render r0.0000, same labels
        0.9333 frame: request remeasure, render r0.0000, same labels
        0.9500 frame: request remeasure, render r0.0000, same labels
        0.9667 frame: request remeasure, render r0.0000, same labels
        0.9833 frame: request remeasure, render r0.0000, same labels
        1.0000 frame: request remeasure, render r0.0000, same labels
        1.0000 pointer to 470,70
        1.0167 frame: request remeasure, render r0.0000, same labels
        1.0333 frame: request remeasure, render r0.0000, same labels
        1.0500 frame: request remeasure, render r0.0000, same labels
        1.0667 frame: request remeasure, render r0.0000, same labels
        1.0833 frame: request remeasure, render r0.0000, same labels
        1.1000 frame: request remeasure, render r0.0000, same labels
        1.1000 click
        1.1000 dock busy
        1.1167 frame: request
          render r0.0406, slide 0.0000>1.0000 at 1.0917 [0.014+0.305 c0.436,0.241,0.514,1.046], same labels
        1.1333 frame: request, render r0.0853, same slide, same labels
        1.1500 frame: request, render r0.1396, same slide, same labels
        1.1667 frame: request, render r0.2042, same slide, same labels
        1.1833 frame: request, render r0.2790, same slide, same labels
        1.2000 frame: request, render r0.3630, same slide, same labels
        1.2167 frame: request, render r0.4538, same slide, same labels
        1.2333 frame: request, render r0.5476, same slide, same labels
        1.2500 frame: request, render r0.6396, same slide, same labels
        1.2667 frame: request, render r0.7250, same slide, same labels
        1.2833 frame: request, render r0.8001, same slide, same labels
        1.3000 frame: request, render r0.8630, same slide, same labels
        1.3167 frame: request, render r0.9131, same slide, same labels
        1.3333 frame: request, render r0.9510, same slide, same labels
        1.3500 frame: request, render r0.9775, same slide, same labels
        1.3667 frame: request, render r0.9939, same slide, same labels
        1.3833 frame: request, render r1.0012, same slide, same labels
        1.4000 frame: request, render r1.0007, same slide, same labels
        1.4000 dock shows no Mission Control
        1.4167 frame: request, on every desktop, reader ends, hide
        1.4500 window server 1328, Mission Control ended
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 15
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5000 pointer to 1280,20
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5500 dock shows 15 thumbnails
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
              move 490.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
              move 420.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
              move 350.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
              move 280.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
              move 210.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
              move 140.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
              move 70.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
              move 0.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
              move -70.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
              move -140.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
              move -210.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
              move -280.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
              move -350.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
              move -420.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
              move -490.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
        0.6000 frame: request remeasure, render r0.0000, same labels
        0.6167 frame: request remeasure, render r0.0000, same labels
        0.6333 frame: request remeasure, render r0.0000, same labels
        0.6500 frame: request remeasure, render r0.0000, same labels
        0.6667 frame: request remeasure, render r0.0000, same labels
        0.6833 frame: request remeasure, render r0.0000, same labels
        0.7000 frame: request remeasure, render r0.0000, same labels
        0.7167 frame: request remeasure, render r0.0000, same labels
        0.7333 frame: request remeasure, render r0.0000, same labels
        0.7500 frame: request remeasure, render r0.0000, same labels
        0.7667 frame: request remeasure, render r0.0000, same labels
        0.7833 frame: request remeasure, render r0.0000, same labels
        0.8000 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        0.8000 pointer to 1280,70
        0.8167 frame: request remeasure, render r0.0000, same labels
        0.8333 frame: request remeasure, render r0.0000, same labels
        0.8500 frame: request remeasure, render r0.0000, same labels
        0.8667 frame: request remeasure, render r0.0000, same labels
        0.8833 frame: request remeasure, render r0.0000, same labels
        0.9000 frame: request remeasure, render r0.0000, same labels
        0.9167 frame: request remeasure, render r0.0000, same labels
        0.9333 frame: request remeasure, render r0.0000, same labels
        0.9500 frame: request remeasure, render r0.0000, same labels
        0.9667 frame: request remeasure, render r0.0000, same labels
        0.9833 frame: request remeasure, render r0.0000, same labels
        1.0000 frame: request remeasure, render r0.0000, same labels
        1.0000 pointer to 956,70
        1.0167 frame: request remeasure, render r0.0000, same labels
        1.0333 frame: request remeasure, render r0.0000, same labels
        1.0500 frame: request remeasure, render r0.0000, same labels
        1.0667 frame: request remeasure, render r0.0000, same labels
        1.0833 frame: request remeasure, render r0.0000, same labels
        1.1000 frame: request remeasure, render r0.0000, same labels
        1.1000 click
        1.1000 dock busy
        1.1167 frame: request remeasure, render r0.0000, same labels
        1.1333 frame: request remeasure, render r0.0000, same labels
        1.1500 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.1667 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.1833 frame: request remeasure, render r0.0000, same labels
        1.2000 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.2167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.2333 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.2500 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.2667 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.2833 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.3000 frame: request remeasure
          render r0.0000:
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.3167 frame: request remeasure, render r0.0000, no labels
        1.3333 frame: request remeasure, on every desktop, reader ends, hide
        1.4000 active space now 106
        1.4500 window server 1328, Mission Control ended
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 14
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 682.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 774.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 866.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 958.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1050.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1142.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1234.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1326.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1418.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1510.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1602.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1694.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1786.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1878.00,60.00 max 88.00 bar 40 colour none
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5000 pointer to 1326,20
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5500 dock shows 14 thumbnails
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 227.00,129.00 max 158.00 bar 146 colour E5484D
              move 455.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            102 "Code" over "Desktop 2" at 389.00,129.00 max 158.00 bar 146 colour 3E63DD
              move 385.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            103 "Music" over "Desktop 3" at 551.00,129.00 max 158.00 bar 146 colour 30A46C
              move 315.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            104 "Desktop 4" at 713.00,129.00 max 158.00 bar 146 colour none
              move 245.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            105 "Desktop 5" at 875.00,129.00 max 158.00 bar 146 colour none
              move 175.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            106 "Desktop 6" at 1037.00,129.00 max 158.00 bar 146 colour none
              move 105.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            107 "Desktop 7" at 1199.00,129.00 max 158.00 bar 146 colour none
              move 35.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            108 "Desktop 8" at 1361.00,129.00 max 158.00 bar 146 colour none
              move -35.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            109 "Desktop 9" at 1523.00,129.00 max 158.00 bar 146 colour none
              move -105.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            110 "Desktop 10" at 1685.00,129.00 max 158.00 bar 146 colour none
              move -175.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            111 "Desktop 11" at 1847.00,129.00 max 158.00 bar 146 colour none
              move -245.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            112 "Desktop 12" at 2009.00,129.00 max 158.00 bar 146 colour none
              move -315.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            113 "Desktop 13" at 2171.00,129.00 max 158.00 bar 146 colour none
              move -385.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            114 "Desktop 14" at 2333.00,129.00 max 158.00 bar 146 colour none
              move -455.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
        0.6000 frame: request remeasure, render r0.0000, same labels
        0.6167 frame: request remeasure, render r0.0000, same labels
        0.6333 frame: request remeasure, render r0.0000, same labels
        0.6500 frame: request remeasure, render r0.0000, same labels
        0.6667 frame: request remeasure, render r0.0000, same labels
        0.6833 frame: request remeasure, render r0.0000, same labels
        0.7000 frame: request remeasure, render r0.0000, same labels
        0.7167 frame: request remeasure, render r0.0000, same labels
        0.7333 frame: request remeasure, render r0.0000, same labels
        0.7500 frame: request remeasure, render r0.0000, same labels
        0.7667 frame: request remeasure, render r0.0000, same labels
        0.7833 frame: request remeasure, render r0.0000, same labels
        0.8000 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 227.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 389.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 551.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 713.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 875.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 1037.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1199.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1361.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1523.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1685.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1847.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 2009.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2171.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2333.00,129.00 max 158.00 bar 146 colour none
        0.8000 pointer to 1361,70
        0.8167 frame: request remeasure, render r0.0000, same labels
        0.8333 frame: request remeasure, render r0.0000, same labels
        0.8500 frame: request remeasure, render r0.0000, same labels
        0.8667 frame: request remeasure, render r0.0000, same labels
        0.8833 frame: request remeasure, render r0.0000, same labels
        0.9000 frame: request remeasure, render r0.0000, same labels
        0.9167 frame: request remeasure, render r0.0000, same labels
        0.9333 frame: request remeasure, render r0.0000, same labels
        0.9500 frame: request remeasure, render r0.0000, same labels
        0.9667 frame: request remeasure, render r0.0000, same labels
        0.9833 frame: request remeasure, render r0.0000, same labels
        1.0000 frame: request remeasure, render r0.0000, same labels
        1.0000 pointer to 2522,72
        1.0167 frame: request remeasure, render r0.0000, same labels
        1.0333 frame: request remeasure, render r0.0000, same labels
        1.0500 frame: request remeasure, render r0.0000, same labels
        1.0667 frame: request remeasure, render r0.0000, same labels
        1.0833 frame: request remeasure, render r0.0000, same labels
        1.1000 frame: request remeasure, render r0.0000, same labels
        1.1000 click
        1.1167 frame: request remeasure, render r0.0000, same labels
        1.1200 window server 1327, Mission Control began
        1.1200 space 115 added
        1.1333 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 152.61,129.00 max 157.06 bar 146 colour E5484D
              move 74.39,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            102 "Code" over "Desktop 2" at 313.66,129.00 max 157.06 bar 146 colour 3E63DD
              move 75.34,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            103 "Music" over "Desktop 3" at 474.72,129.00 max 157.06 bar 146 colour 30A46C
              move 76.28,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            104 "Desktop 4" at 635.78,129.00 max 157.06 bar 146 colour none
              move 77.22,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            105 "Desktop 5" at 796.83,129.00 max 157.06 bar 146 colour none
              move 78.17,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            106 "Desktop 6" at 957.89,129.00 max 157.06 bar 146 colour none
              move 79.11,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            107 "Desktop 7" at 1118.94,129.00 max 157.06 bar 146 colour none
              move 80.06,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            108 "Desktop 8" at 1280.00,129.00 max 157.06 bar 146 colour none
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            109 "Desktop 9" at 1441.06,129.00 max 157.06 bar 146 colour none
              move 81.94,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            110 "Desktop 10" at 1602.11,129.00 max 157.06 bar 146 colour none
              move 82.89,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            111 "Desktop 11" at 1763.17,129.00 max 157.06 bar 146 colour none
              move 83.83,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            112 "Desktop 12" at 1924.22,129.00 max 157.06 bar 146 colour none
              move 84.78,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            113 "Desktop 13" at 2085.28,129.00 max 157.06 bar 146 colour none
              move 85.72,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            114 "Desktop 14" at 2246.34,129.00 max 157.06 bar 146 colour none
              move 86.66,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
        1.1500 frame: request remeasure, render r0.0000, same labels
        1.1667 frame: request remeasure, render r0.0000, same labels
        1.1833 frame: request remeasure, render r0.0000, same labels
        1.2000 frame: request remeasure, render r0.0000, same labels
        1.2167 frame: request remeasure, render r0.0000, same labels
        1.2333 frame: request remeasure, render r0.0000, same labels
        1.2500 frame: request remeasure, render r0.0000, same labels
        1.2667 frame: request remeasure, render r0.0000, same labels
        1.2833 frame: request remeasure, render r0.0000, same labels
        1.3000 frame: request remeasure, render r0.0000, same labels
        1.3167 frame: request remeasure, render r0.0000, same labels
        1.3333 frame: request remeasure, render r0.0000, same labels
        1.3500 frame: request remeasure, render r0.0000, same labels
        1.3667 frame: request remeasure, render r0.0000, same labels
        1.3833 frame: request remeasure, render r0.0000, same labels
        1.4000 frame: request remeasure, render r0.0000, same labels
        1.4000 dock shows 15 thumbnails
        1.4167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 1.1117 [0.023+1.000 c0.400,0.000,0.600,1.050]
        1.4333 frame: request remeasure, render r0.0000, same labels
        1.4500 frame: request remeasure, render r0.0000, same labels
        1.4667 frame: request remeasure, render r0.0000, same labels
        1.4833 frame: request remeasure, render r0.0000, same labels
        1.5000 frame: request remeasure, render r0.0000, same labels
        1.5167 frame: request remeasure, render r0.0000, same labels
        1.5333 frame: request remeasure, render r0.0000, same labels
        1.5500 frame: request remeasure, render r0.0000, same labels
        1.5667 frame: request remeasure, render r0.0000, same labels
        1.5833 frame: request remeasure, render r0.0000, same labels
        1.6000 frame: request remeasure, render r0.0000, same labels
        1.6167 frame: request remeasure, render r0.0000, same labels
        1.6333 frame: request remeasure, render r0.0000, same labels
        1.6500 frame: request remeasure, render r0.0000, same labels
        1.6667 frame: request remeasure, render r0.0000, same labels
        1.6833 frame: request remeasure, render r0.0000, same labels
        1.7000 frame: request remeasure, render r0.0000, same labels
        1.7167 frame: request remeasure, render r0.0000, same labels
        1.7333 frame: request remeasure, render r0.0000, same labels
        1.7500 frame: request remeasure, render r0.0000, same labels
        1.7667 frame: request remeasure, render r0.0000, same labels
        1.7833 frame: request remeasure, render r0.0000, same labels
        1.8000 frame: request remeasure, render r0.0000, same labels
        1.8167 frame: request remeasure, render r0.0000, same labels
        1.8333 frame: request remeasure, render r0.0000, same labels
        1.8500 frame: request remeasure, render r0.0000, same labels
        1.8667 frame: request remeasure, render r0.0000, same labels
        1.8833 frame: request remeasure, render r0.0000, same labels
        1.9000 frame: request remeasure, render r0.0000, same labels
        1.9167 frame: request remeasure, render r0.0000, same labels
        1.9333 frame: request remeasure, render r0.0000, same labels
        1.9500 frame: request remeasure, render r0.0000, same labels
        1.9667 frame: request remeasure, render r0.0000, same labels
        1.9833 frame: request remeasure, render r0.0000, same labels
        2.0000 frame: request remeasure, render r0.0000, same labels
        2.0167 frame: request remeasure, render r0.0000, same labels
        2.0333 frame: request remeasure, render r0.0000, same labels
        2.0500 frame: request remeasure, render r0.0000, same labels
        2.0667 frame: request remeasure, render r0.0000, same labels
        2.0833 frame: request remeasure, render r0.0000, same labels
        2.1000 frame: request remeasure, render r0.0000, same labels
        2.1167 frame: request remeasure, render r0.0000, same labels
        2.1333 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        2.1500 frame: request remeasure, render r0.0000, same labels
        2.1667 frame: request remeasure, render r0.0000, same labels
        2.1833 frame: request remeasure, render r0.0000, same labels
        2.2000 frame: request remeasure, render r0.0000, same labels
        2.2167 frame: request remeasure, render r0.0000, same labels
        2.2333 frame: request remeasure, render r0.0000, same labels
        2.2500 frame: request remeasure, render r0.0000, same labels
        2.2667 frame: request remeasure, render r0.0000, same labels
        2.2833 frame: request remeasure, render r0.0000, same labels
        2.3000 frame: request remeasure, render r0.0000, same labels
        2.3000 pointer to 569,38
        2.3167 frame: request remeasure, render r0.0000, same labels
        2.3333 frame: request remeasure, render r0.0000, same labels
        2.3500 frame: request remeasure, render r0.0000, same labels
        2.3667 frame: request remeasure, render r0.0000, same labels
        2.3833 frame: request remeasure, render r0.0000, same labels
        2.4000 frame: request remeasure, render r0.0000, same labels
        2.4000 click
        2.4150 window server 1327, Mission Control began
        2.4150 space 104 removed
        2.4167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 227.00,129.00 max 158.00 bar 146 colour E5484D
              move -81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            102 "Code" over "Desktop 2" at 389.00,129.00 max 158.00 bar 146 colour 3E63DD
              move -81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            103 "Music" over "Desktop 3" at 551.00,129.00 max 158.00 bar 146 colour 30A46C
              move -81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            105 "Desktop 5" at 713.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            106 "Desktop 6" at 875.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            107 "Desktop 7" at 1037.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            108 "Desktop 8" at 1199.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            109 "Desktop 9" at 1361.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            110 "Desktop 10" at 1523.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            111 "Desktop 11" at 1685.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            112 "Desktop 12" at 1847.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            113 "Desktop 13" at 2009.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            114 "Desktop 14" at 2171.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            115 "Desktop 15" at 2333.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
        2.4333 frame: request remeasure, render r0.0000, same labels
        2.4500 frame: request remeasure, render r0.0000, same labels
        2.4667 frame: request remeasure, render r0.0000, same labels
        2.4833 frame: request remeasure, render r0.0000, same labels
        2.5000 frame: request remeasure, render r0.0000, same labels
        2.5167 frame: request remeasure, render r0.0000, same labels
        2.5333 frame: request remeasure, render r0.0000, same labels
        2.5500 frame: request remeasure, render r0.0000, same labels
        2.5500 dock shows 14 thumbnails
        2.5667 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 227.00,129.00 max 158.00 bar 146 colour E5484D
              move -81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            102 "Code" over "Desktop 2" at 389.00,129.00 max 158.00 bar 146 colour 3E63DD
              move -81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            103 "Music" over "Desktop 3" at 551.00,129.00 max 158.00 bar 146 colour 30A46C
              move -81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            105 "Desktop 4" at 713.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            106 "Desktop 5" at 875.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            107 "Desktop 6" at 1037.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            108 "Desktop 7" at 1199.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            109 "Desktop 8" at 1361.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            110 "Desktop 9" at 1523.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            111 "Desktop 10" at 1685.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            112 "Desktop 11" at 1847.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            113 "Desktop 12" at 2009.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            114 "Desktop 13" at 2171.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
            115 "Desktop 14" at 2333.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.4067 [0.093+0.200 c0.100,0.500,0.300,0.900]
        2.5833 frame: request remeasure, render r0.0000, same labels
        2.6000 frame: request remeasure, render r0.0000, same labels
        2.6167 frame: request remeasure, render r0.0000, same labels
        2.6333 frame: request remeasure, render r0.0000, same labels
        2.6500 frame: request remeasure, render r0.0000, same labels
        2.6667 frame: request remeasure, render r0.0000, same labels
        2.6833 frame: request remeasure, render r0.0000, same labels
        2.7000 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 227.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 389.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 551.00,129.00 max 158.00 bar 146 colour 30A46C
            105 "Desktop 4" at 713.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 5" at 875.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 6" at 1037.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 7" at 1199.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 8" at 1361.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 9" at 1523.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 10" at 1685.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 11" at 1847.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 12" at 2009.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 13" at 2171.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 14" at 2333.00,129.00 max 158.00 bar 146 colour none
        2.7167 frame: request remeasure, render r0.0000, same labels
        2.7333 frame: request remeasure, render r0.0000, same labels
        2.7500 frame: request remeasure, render r0.0000, same labels
        2.7667 frame: request remeasure, render r0.0000, same labels
        2.7833 frame: request remeasure, render r0.0000, same labels
        2.8000 frame: request remeasure, render r0.0000, same labels
        2.8167 frame: request remeasure, render r0.0000, same labels
        2.8333 frame: request remeasure, render r0.0000, same labels
        2.8500 frame: request remeasure, render r0.0000, same labels
        2.8667 frame: request remeasure, render r0.0000, same labels
        2.8833 frame: request remeasure, render r0.0000, same labels
        2.9000 frame: request remeasure, render r0.0000, same labels
        2.9167 frame: request remeasure, render r0.0000, same labels
        2.9333 frame: request remeasure, render r0.0000, same labels
        2.9500 frame: request remeasure, render r0.0000, same labels
        2.9667 frame: request remeasure, render r0.0000, same labels
        2.9833 frame: request remeasure, render r0.0000, same labels
        3.0000 frame: request remeasure, render r0.0000, same labels
        3.0000 window server 1327, Mission Control began
        3.0000 space 116 added
        3.0167 frame: request remeasure, render r0.0000, same labels
        3.0333 frame: request remeasure, keep FAKE-SCREEN|2560|14 doesNotMagnify, render r0.0000, same labels
        3.0500 frame: request remeasure, render r0.0000, same labels
        3.0667 frame: request remeasure, render r0.0000, same labels
        3.0833 frame: request remeasure, render r0.0000, same labels
        3.1000 frame: request remeasure, render r0.0000, same labels
        3.1167 frame: request remeasure, render r0.0000, same labels
        3.1333 frame: request remeasure, render r0.0000, same labels
        3.1500 frame: request remeasure, render r0.0000, same labels
        3.1667 frame: request remeasure, render r0.0000, same labels
        3.1833 frame: request remeasure, render r0.0000, same labels
        3.2000 frame: request remeasure, render r0.0000, same labels
        3.2167 frame: request remeasure, render r0.0000, same labels
        3.2333 frame: request remeasure, render r0.0000, same labels
        3.2500 frame: request remeasure, render r0.0000, same labels
        3.2667 frame: request remeasure, render r0.0000, same labels
        3.2833 frame: request remeasure, render r0.0000, same labels
        3.3000 frame: request remeasure, render r0.0000, same labels
        3.3000 dock shows 15 thumbnails
        3.3167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            105 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            106 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            107 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            108 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            109 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            110 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            111 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            112 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            113 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            114 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
            115 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
              move 81.00,0.00 at 2.9917 [0.023+1.000 c0.400,0.000,0.600,1.050]
        3.3333 frame: request remeasure, render r0.0000, same labels
        3.3500 frame: request remeasure, render r0.0000, same labels
        3.3667 frame: request remeasure, render r0.0000, same labels
        3.3833 frame: request remeasure, render r0.0000, same labels
        3.4000 frame: request remeasure, render r0.0000, same labels
        3.4167 frame: request remeasure, render r0.0000, same labels
        3.4333 frame: request remeasure, render r0.0000, same labels
        3.4500 frame: request remeasure, render r0.0000, same labels
        3.4667 frame: request remeasure, render r0.0000, same labels
        3.4833 frame: request remeasure, render r0.0000, same labels
        3.5000 frame: request remeasure, render r0.0000, same labels
        3.5167 frame: request remeasure, render r0.0000, same labels
        3.5333 frame: request remeasure, render r0.0000, same labels
        3.5500 frame: request remeasure, render r0.0000, same labels
        3.5667 frame: request remeasure, render r0.0000, same labels
        3.5833 frame: request remeasure, render r0.0000, same labels
        3.6000 frame: request remeasure, render r0.0000, same labels
        3.6167 frame: request remeasure, render r0.0000, same labels
        3.6333 frame: request remeasure, render r0.0000, same labels
        3.6500 frame: request remeasure, render r0.0000, same labels
        3.6667 frame: request remeasure, render r0.0000, same labels
        3.6833 frame: request remeasure, render r0.0000, same labels
        3.7000 frame: request remeasure, render r0.0000, same labels
        3.7167 frame: request remeasure, render r0.0000, same labels
        3.7333 frame: request remeasure, render r0.0000, same labels
        3.7500 frame: request remeasure, render r0.0000, same labels
        3.7667 frame: request remeasure, render r0.0000, same labels
        3.7833 frame: request remeasure, render r0.0000, same labels
        3.8000 frame: request remeasure, render r0.0000, same labels
        3.8167 frame: request remeasure, render r0.0000, same labels
        3.8333 frame: request remeasure, render r0.0000, same labels
        3.8500 frame: request remeasure, render r0.0000, same labels
        3.8667 frame: request remeasure, render r0.0000, same labels
        3.8833 frame: request remeasure, render r0.0000, same labels
        3.9000 frame: request remeasure, render r0.0000, same labels
        3.9167 frame: request remeasure, render r0.0000, same labels
        3.9333 frame: request remeasure, render r0.0000, same labels
        3.9500 frame: request remeasure, render r0.0000, same labels
        3.9667 frame: request remeasure, render r0.0000, same labels
        3.9833 frame: request remeasure, render r0.0000, same labels
        4.0000 frame: request remeasure, render r0.0000, same labels
        4.0167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            105 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            116 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        4.0333 frame: request remeasure, render r0.0000, same labels
        4.0500 frame: request remeasure, render r0.0000, same labels
        4.0667 frame: request remeasure, render r0.0000, same labels
        4.0833 frame: request remeasure, render r0.0000, same labels
        4.1000 frame: request remeasure, render r0.0000, same labels
        4.1167 frame: request remeasure, render r0.0000, same labels
        4.1333 frame: request remeasure, render r0.0000, same labels
        4.1500 frame: request remeasure, render r0.0000, same labels
        4.1667 frame: request remeasure, render r0.0000, same labels
        4.1833 frame: request remeasure, render r0.0000, same labels
        4.2000 frame: request remeasure, render r0.0000, same labels
        4.2000 dock has the bar at r1.00
        4.2167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 4.2010 [0.060+0.236 c0.436,0.241,0.514,1.046], same labels
        4.2333 frame: request, render r0.0000, same slide, same labels
        4.2500 frame: request, render r0.0000, same slide, same labels
        4.2667 frame: request, render r0.0377, same slide, same labels
        4.2833 frame: request, render r0.0963, same slide, same labels
        4.3000 frame: request, render r0.1713, same slide, same labels
        4.3167 frame: request, render r0.2635, same slide, same labels
        4.3333 frame: request, render r0.3713, same slide, same labels
        4.3500 frame: request, render r0.4900, same slide, same labels
        4.3667 frame: request, render r0.6106, same slide, same labels
        4.3833 frame: request, render r0.7227, same slide, same labels
        4.4000 frame: request, render r0.8180, same slide, same labels
        4.4167 frame: request, render r0.8925, same slide, same labels
        4.4333 frame: request, render r0.9460, same slide, same labels
        4.4500 frame: request, render r0.9804, same slide, same labels
        4.4667 frame: request, render r0.9981, same slide, same labels
        4.4833 frame: request, render r1.0015, same slide, same labels
        4.5000 frame: request, on every desktop, reader ends, hide
        4.5300 window server 1328, Mission Control ended
        4.5300 dock busy
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 15
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5000 pointer to 1280,20
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5500 dock shows 15 thumbnails
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
              move 490.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
              move 420.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
              move 350.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
              move 280.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
              move 210.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
              move 140.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
              move 70.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
              move 0.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
              move -70.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
              move -140.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
              move -210.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
              move -280.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
              move -350.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
              move -420.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
              move -490.00,-69.00 at 0.5083 [0.092+0.200 c0.100,0.400,0.600,1.050]
        0.6000 frame: request remeasure, render r0.0000, same labels
        0.6167 frame: request remeasure, render r0.0000, same labels
        0.6333 frame: request remeasure, render r0.0000, same labels
        0.6500 frame: request remeasure, render r0.0000, same labels
        0.6667 frame: request remeasure, render r0.0000, same labels
        0.6833 frame: request remeasure, render r0.0000, same labels
        0.7000 frame: request remeasure, render r0.0000, same labels
        0.7167 frame: request remeasure, render r0.0000, same labels
        0.7333 frame: request remeasure, render r0.0000, same labels
        0.7500 frame: request remeasure, render r0.0000, same labels
        0.7667 frame: request remeasure, render r0.0000, same labels
        0.7833 frame: request remeasure, render r0.0000, same labels
        0.8000 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            102 "Code" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 3E63DD
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        0.8000 pointer to 1280,70
        0.8167 frame: request remeasure, render r0.0000, same labels
        0.8333 frame: request remeasure, render r0.0000, same labels
        0.8500 frame: request remeasure, render r0.0000, same labels
        0.8667 frame: request remeasure, render r0.0000, same labels
        0.8833 frame: request remeasure, render r0.0000, same labels
        0.9000 frame: request remeasure, render r0.0000, same labels
        0.9167 frame: request remeasure, render r0.0000, same labels
        0.9333 frame: request remeasure, render r0.0000, same labels
        0.9500 frame: request remeasure, render r0.0000, same labels
        0.9667 frame: request remeasure, render r0.0000, same labels
        0.9833 frame: request remeasure, render r0.0000, same labels
        1.0000 frame: request remeasure, render r0.0000, same labels
        1.0000 pointer to 308,70
        1.0167 frame: request remeasure, render r0.0000, same labels
        1.0333 frame: request remeasure, render r0.0000, same labels
        1.0500 frame: request remeasure, render r0.0000, same labels
        1.0667 frame: request remeasure, render r0.0000, same labels
        1.0833 frame: request remeasure, render r0.0000, same labels
        1.1000 frame: request remeasure, render r0.0000, same labels
        1.1000 press
        1.1167 frame: request remeasure, render r0.0000, same labels
        1.1333 frame: request remeasure, render r0.0000, same labels
        1.1500 frame: request remeasure, render r0.0000, same labels
        1.1667 frame: request remeasure, render r0.0000, same labels
        1.1800 window server 1327, Mission Control began
        1.1833 frame: request remeasure
          render r0.0000, redrawing:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            103 "Music" over "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.2000 frame: request remeasure, render r0.0000, redrawing, same labels
        1.2000 pointer to 332,70
        1.2167 frame: request remeasure, render r0.0000, redrawing, same labels
        1.2167 pointer to 356,70
        1.2333 frame: request remeasure, render r0.0000, redrawing, same labels
        1.2333 pointer to 380,70
        1.2500 frame: request remeasure, render r0.0000, redrawing, same labels
        1.2500 pointer to 404,70
        1.2667 frame: request remeasure, render r0.0000, redrawing, same labels
        1.2667 pointer to 428,70
        1.2833 frame: request remeasure, render r0.0000, redrawing, same labels
        1.2833 pointer to 452,70
        1.3000 frame: request remeasure, render r0.0000, redrawing, same labels
        1.3000 pointer to 476,70
        1.3167 frame: request remeasure, render r0.0000, redrawing, same labels
        1.3167 pointer to 500,70
        1.3333 frame: request remeasure
          render r0.0000, redrawing:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            103 "Music" over "Desktop 3" at 308.00,129.00 max 158.00 bar 146 colour 30A46C
              move 162.00,0.00 at 1.3250 [0.000+0.215 c0.244,0.674,0.621,1.000]
            104 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.3333 pointer to 524,70
        1.3500 frame: request remeasure, render r0.0000, redrawing, same labels
        1.3500 pointer to 548,70
        1.3667 frame: request remeasure, render r0.0000, redrawing, same labels
        1.3667 pointer to 572,70
        1.3833 frame: request remeasure, render r0.0000, redrawing, same labels
        1.3833 pointer to 596,70
        1.4000 frame: request remeasure, render r0.0000, redrawing, same labels
        1.4000 pointer to 620,70
        1.4167 frame: request remeasure, render r0.0000, redrawing, same labels
        1.4167 pointer to 644,70
        1.4333 frame: request remeasure, render r0.0000, redrawing, same labels
        1.4333 pointer to 668,70
        1.4500 frame: request remeasure
          render r0.0000, redrawing:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            103 "Music" over "Desktop 3" at 308.00,129.00 max 158.00 bar 146 colour 30A46C
              move 162.00,0.00 at 1.3250 [0.000+0.215 c0.244,0.674,0.621,1.000]
            104 "Desktop 4" at 470.00,129.00 max 158.00 bar 146 colour none
              move 162.00,0.00 at 1.4417 [0.000+0.215 c0.244,0.674,0.621,1.000]
            105 "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour none
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.4500 pointer to 692,70
        1.4667 frame: request remeasure, render r0.0000, redrawing, same labels
        1.4667 pointer to 716,70
        1.4833 frame: request remeasure, render r0.0000, redrawing, same labels
        1.4833 pointer to 740,70
        1.5000 frame: request remeasure, render r0.0000, redrawing, same labels
        1.5000 pointer to 764,70
        1.5167 frame: request remeasure, render r0.0000, redrawing, same labels
        1.5167 pointer to 788,70
        1.5333 frame: request remeasure, render r0.0000, redrawing, same labels
        1.5333 pointer to 812,70
        1.5500 frame: request remeasure, render r0.0000, redrawing, same labels
        1.5500 pointer to 836,70
        1.5667 frame: request remeasure
          render r0.0000, redrawing:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            103 "Music" over "Desktop 3" at 308.00,129.00 max 158.00 bar 146 colour 30A46C
              move 162.00,0.00 at 1.3250 [0.000+0.215 c0.244,0.674,0.621,1.000]
            104 "Desktop 4" at 470.00,129.00 max 158.00 bar 146 colour none
              move 162.00,0.00 at 1.4417 [0.000+0.215 c0.244,0.674,0.621,1.000]
            105 "Desktop 5" at 632.00,129.00 max 158.00 bar 146 colour none
              move 162.00,0.00 at 1.5583 [0.000+0.215 c0.244,0.674,0.621,1.000]
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.5667 pointer to 860,70
        1.5833 frame: request remeasure, render r0.0000, redrawing, same labels
        1.5900 release: remeasure soon
        1.6000 frame: request remeasure, render r0.0000, redrawing, same labels
        1.6000 space 102 moved to place 5
        1.6167 frame: request remeasure, render r0.0000, redrawing, same labels
        1.6333 frame: request remeasure, render r0.0000, redrawing, same labels
        1.6400 dock shows 15 thumbnails
        1.6500 frame: request remeasure, remeasure soon
          render r0.0000, redrawing:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            103 "Music" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 30A46C
              move 162.00,0.00 at 1.3250 [0.000+0.215 c0.244,0.674,0.621,1.000]
            104 "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour none
              move 162.00,0.00 at 1.4417 [0.000+0.215 c0.244,0.674,0.621,1.000]
            105 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
              move 162.00,0.00 at 1.5583 [0.000+0.215 c0.244,0.674,0.621,1.000]
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.6667 frame: request remeasure, render r0.0000, redrawing, same labels
        1.6833 frame: request remeasure, render r0.0000, redrawing, same labels
        1.7000 frame: request remeasure, render r0.0000, redrawing, same labels
        1.7167 frame: request remeasure, render r0.0000, redrawing, same labels
        1.7333 frame: request remeasure, render r0.0000, redrawing, same labels
        1.7400 dock shows 15 thumbnails
        1.7500 frame: request remeasure, render r0.0000, redrawing, same labels
        1.7667 frame: request remeasure, render r0.0000, redrawing, same labels
        1.7833 frame: request remeasure, render r0.0000, redrawing, same labels
        1.8000 frame: request remeasure, render r0.0000, redrawing, same labels
        1.8167 frame: request remeasure
          render r0.0000, redrawing:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            103 "Music" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 30A46C
              move 162.00,0.00 at 1.3250 [0.000+0.215 c0.244,0.674,0.621,1.000]
            104 "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour none
              move 162.00,0.00 at 1.4417 [0.000+0.215 c0.244,0.674,0.621,1.000]
            105 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
              move 162.00,0.00 at 1.5583 [0.000+0.215 c0.244,0.674,0.621,1.000]
            102 "Code" over "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour 3E63DD
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.8333 frame: request remeasure, render r0.0000, redrawing, same labels
        1.8500 frame: request remeasure, render r0.0000, redrawing, same labels
        1.8500 window server 1328, Mission Control ended: remeasure soon, names keep the spaces' new places
        1.8667 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 146.00,129.00 max 158.00 bar 146 colour E5484D
            103 "Music" over "Desktop 2" at 308.00,129.00 max 158.00 bar 146 colour 30A46C
            104 "Desktop 3" at 470.00,129.00 max 158.00 bar 146 colour none
            105 "Desktop 4" at 632.00,129.00 max 158.00 bar 146 colour none
            102 "Code" over "Desktop 5" at 794.00,129.00 max 158.00 bar 146 colour 3E63DD
            106 "Desktop 6" at 956.00,129.00 max 158.00 bar 146 colour none
            107 "Desktop 7" at 1118.00,129.00 max 158.00 bar 146 colour none
            108 "Desktop 8" at 1280.00,129.00 max 158.00 bar 146 colour none
            109 "Desktop 9" at 1442.00,129.00 max 158.00 bar 146 colour none
            110 "Desktop 10" at 1604.00,129.00 max 158.00 bar 146 colour none
            111 "Desktop 11" at 1766.00,129.00 max 158.00 bar 146 colour none
            112 "Desktop 12" at 1928.00,129.00 max 158.00 bar 146 colour none
            113 "Desktop 13" at 2090.00,129.00 max 158.00 bar 146 colour none
            114 "Desktop 14" at 2252.00,129.00 max 158.00 bar 146 colour none
            115 "Desktop 15" at 2414.00,129.00 max 158.00 bar 146 colour none
        1.8833 frame: request remeasure, render r0.0000, same labels
        1.9000 frame: request remeasure, render r0.0000, same labels
        1.9167 frame: request remeasure, render r0.0000, same labels
        1.9333 frame: request remeasure, render r0.0000, same labels
        1.9500 frame: request remeasure, render r0.0000, same labels
        1.9667 frame: request remeasure, render r0.0000, same labels
        1.9833 frame: request remeasure, render r0.0000, same labels
        2.0000 frame: request remeasure, render r0.0000, same labels
        2.0000 dock has the bar at r1.00
        2.0167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 2.0010 [0.060+0.236 c0.436,0.241,0.514,1.046], same labels
        2.0333 frame: request, render r0.0000, same slide, same labels
        2.0500 frame: request, render r0.0000, same slide, same labels
        2.0667 frame: request, render r0.0377, same slide, same labels
        2.0833 frame: request, render r0.0963, same slide, same labels
        2.1000 frame: request, render r0.1713, same slide, same labels
        2.1167 frame: request, render r0.2635, same slide, same labels
        2.1333 frame: request, render r0.3713, same slide, same labels
        2.1500 frame: request, render r0.4900, same slide, same labels
        2.1667 frame: request, render r0.6106, same slide, same labels
        2.1833 frame: request, render r0.7227, same slide, same labels
        2.2000 frame: request, render r0.8180, same slide, same labels
        2.2167 frame: request, render r0.8925, same slide, same labels
        2.2333 frame: request, render r0.9460, same slide, same labels
        2.2500 frame: request, render r0.9804, same slide, same labels
        2.2667 frame: request, render r0.9981, same slide, same labels
        2.2833 frame: request, render r1.0015, same slide, same labels
        2.3000 frame: request, on every desktop, reader ends, hide
        2.3300 window server 1328, Mission Control ended
        2.3300 dock busy
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 kept from before: looks for Code, Mail, a strip, FAKE-SCREEN|2560|16 magnifies
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00, reader begins, request
          hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 16
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 590.00,60.00 max 88.00 bar 40
              look -30.00,-12.50 60.00x25.00 top 7.50 base 17.50 from 560.00,7.50
            102 "Code" over "Desktop 2" at 682.00,60.00 max 88.00 bar 40
              look -32.00,-12.50 64.00x25.00 top 7.50 base 17.50 from 650.00,7.50
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure, render r0.0000, same labels
        0.6000 frame: request remeasure, render r0.0000, same labels, capture looks of Mail, Code, Music
        0.6167 frame: request remeasure, render r0.0000, same labels
        0.6333 frame: request remeasure, render r0.0000, same labels
        0.6500 frame: request remeasure, render r0.0000, same labels
        0.6667 frame: request remeasure, render r0.0000, same labels
        0.6833 frame: request remeasure, render r0.0000, same labels
        0.7000 frame: request remeasure, render r0.0000, same labels
        0.7167 frame: request remeasure, render r0.0000, same labels
        0.7333 frame: request remeasure, render r0.0000, same labels
        0.7500 frame: request remeasure, render r0.0000, same labels
        0.7667 frame: request remeasure, render r0.0000, same labels
        0.7833 frame: request remeasure, render r0.0000, same labels
        0.8000 frame: request remeasure, render r0.0000, same labels
        0.8167 frame: request remeasure, render r0.0000, same labels
        0.8333 frame: request remeasure, render r0.0000, same labels
        0.8500 frame: request remeasure, render r0.0000, same labels
        0.8667 frame: request remeasure, render r0.0000, same labels
        0.8833 frame: request remeasure, render r0.0000, same labels
        0.9000 frame: request remeasure, render r0.0000, same labels
        0.9000 look capture finds Code, Mail, Music: keep 3 looks in FAKE-SCREEN-2560x1440
        0.9167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 590.00,60.00 max 88.00 bar 40
              look -30.00,-12.50 60.00x25.00 top 7.50 base 17.50 from 560.00,7.50
            102 "Code" over "Desktop 2" at 682.00,60.00 max 88.00 bar 40
              look -32.00,-12.50 64.00x25.00 top 7.50 base 17.50 from 650.00,7.50
            103 "Music" over "Desktop 3" at 774.00,60.00 max 88.00 bar 40
              look -46.00,-12.50 92.00x25.00 top 7.50 base 17.50 from 728.00,7.50
        0.9333 frame: request remeasure, render r0.0000, same labels
        0.9500 frame: request remeasure, render r0.0000, same labels
        0.9667 frame: request remeasure, render r0.0000, same labels
        0.9833 frame: request remeasure, render r0.0000, same labels
        1.0000 frame: request remeasure, render r0.0000, same labels
        1.0167 frame: request remeasure, render r0.0000, same labels
        1.0333 frame: request remeasure, render r0.0000, same labels
        1.0500 frame: request remeasure, render r0.0000, same labels
        1.0667 frame: request remeasure, render r0.0000, same labels
        1.0833 frame: request remeasure, render r0.0000, same labels
        1.1000 frame: request remeasure, render r0.0000, same labels
        1.1167 frame: request remeasure, render r0.0000, same labels
        1.1333 frame: request remeasure, render r0.0000, same labels
        1.1500 frame: request remeasure, render r0.0000, same labels
        1.1667 frame: request remeasure, render r0.0000, same labels
        1.1833 frame: request remeasure, render r0.0000, same labels
        1.2000 frame: request remeasure, render r0.0000, same labels
        1.2000 pointer to 292,20
        1.2150 dock shows 16 thumbnails, 2 magnified
        1.2167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 140.00,129.00 max 148.00 bar 146
              look -30.00,-12.50 60.00x25.00 top 7.50 base 17.50 from 110.29,113.50
              padded 9.00 in 0.110,0.080,0.570,1.000
              move 449.71,-106.00 at 1.2167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            102 "Code" over "Desktop 2" at 292.00,129.00 max 148.00 bar 146
              look -32.00,-12.50 64.00x25.00 top 7.50 base 17.50 from 260.63,113.50
              padded 8.00 in 0.110,0.080,0.570,1.000
              move 389.37,-106.00 at 1.2167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            103 "Music" over "Desktop 3" at 444.00,129.00 max 148.00 bar 146
              look -46.00,-12.50 92.00x25.00 top 7.50 base 17.50 from 398.66,113.50
              padded 7.00 in 0.110,0.080,0.570,1.000
              move 329.34,-106.00 at 1.2167 [0.044+0.197 c0.778,0.857,0.590,0.898]
        1.2333 frame: request remeasure, render r0.0000, same labels
        1.2500 frame: request remeasure, render r0.0000, same labels
        1.2667 frame: request remeasure, render r0.0000, same labels
        1.2833 frame: request remeasure, render r0.0000, same labels
        1.3000 frame: request remeasure, render r0.0000, same labels
        1.3167 frame: request remeasure, render r0.0000, same labels
        1.3333 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 140.00,129.00 max 148.00 bar 146
              look -30.00,-12.50 60.00x25.00 top 7.50 base 17.50 from 110.29,113.50
              padded 9.00 in 0.110,0.080,0.570,1.000
              move 449.71,-106.00 at 1.2167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            102 "Code" over "Desktop 2" at 292.00,129.00 max 148.00 bar 146
              look -32.00,-12.50 64.00x25.00 top 7.50 base 17.50 from 260.63,113.50
              padded 8.00 in 0.110,0.080,0.570,1.000
              move 389.37,-106.00 at 1.2167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            103 "Music" over "Desktop 3" at 444.00,129.00 max 148.00 bar 146
              look -34.00,-12.50 68.00x25.00 top 7.50 base 17.50 from 410.66,113.50
              padded 7.00 in 0.110,0.080,0.570,1.000
              move 329.34,-106.00 at 1.2167 [0.044+0.197 c0.778,0.857,0.590,0.898]
        1.3500 frame: request remeasure, render r0.0000, same labels
        1.3667 frame: request remeasure, render r0.0000, same labels
        1.3833 frame: request remeasure, render r0.0000, same labels
        1.4000 frame: request remeasure, render r0.0000, same labels
        1.4167 frame: request remeasure, render r0.0000, same labels
        1.4333 frame: request remeasure, render r0.0000, same labels
        1.4500 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 140.00,129.00 max 148.00 bar 146
              strip 79.00x30.00 cut 0.00 from 101.00,112.00
                crop 0.0395,0.0000,0.0309,1.0000, name at 28.00,8.50 23.50x11.50
              move 450.00,-69.00 at 1.2167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            102 "Code" over "Desktop 2" at 292.00,129.00 max 148.00 bar 146
              strip 81.50x22.50 cut 7.50 from 252.00,119.50
                crop 0.0984,0.2500,0.0318,0.7500, name at 25.50,1.00 31.00x11.50
              move 390.00,-69.00 at 1.2167 [0.044+0.197 c0.778,0.857,0.590,0.898]
            103 "Music" over "Desktop 3" at 444.00,129.00 max 148.00 bar 146
              strip 82.00x30.00 cut 0.00 from 403.50,112.00
                crop 0.1576,0.0000,0.0320,1.0000, name at 24.00,8.50 34.00x11.50
              move 330.00,-69.00 at 1.2167 [0.044+0.197 c0.778,0.857,0.590,0.898]
        1.4667 frame: request remeasure
          render r0.0000:
            102 "Code" over "Desktop 2" at 292.00,129.00 max 148.00 bar 146
              strip 81.50x22.50 cut 7.50 from 252.00,119.50
                crop 0.0984,0.2500,0.0318,0.7500, name at 25.50,1.00 31.00x11.50
              move 390.00,-69.00 at 1.2167 [0.044+0.197 c0.778,0.857,0.590,0.898]
        1.4833 frame: request remeasure, render r0.0000, same labels
        1.5000 frame: request remeasure
          render r0.0000:
            102 "Code" over "Desktop 2" at 292.00,129.00 max 148.00 bar 146
              strip 81.50x22.50 cut 7.50 from 252.00,119.50
                crop 0.0984,0.2500,0.0318,0.7500, name at 25.50,1.00 31.00x11.50
        1.5000 pointer to 292,70
        1.5167 frame: request remeasure, render r0.0000, same labels
        1.5333 frame: request remeasure, render r0.0000, same labels
        1.5500 frame: request remeasure, render r0.0000, same labels
        1.5667 frame: request remeasure, render r0.0000, same labels
        1.5833 frame: request remeasure, render r0.0000, same labels
        1.6000 frame: request remeasure, render r0.0000, same labels
        1.6167 frame: request remeasure, render r0.0000, same labels
        1.6333 frame: request remeasure, render r0.0000, same labels
        1.6500 frame: request remeasure, render r0.0000, same labels
        1.6667 frame: request remeasure, render r0.0000, same labels, capture strip under Desktop 2 over hills
        1.6833 frame: request remeasure, render r0.0000, same labels
        1.7000 frame: request remeasure, render r0.0000, same labels
        1.7167 frame: request remeasure, render r0.0000, same labels
        1.7333 frame: request remeasure, render r0.0000, same labels
        1.7500 frame: request remeasure, render r0.0000, same labels
        1.7667 frame: request remeasure, render r0.0000, same labels
        1.7833 frame: request remeasure, render r0.0000, same labels
        1.8000 frame: request remeasure, render r0.0000, same labels
        1.8167 frame: request remeasure, render r0.0000, same labels
        1.8333 frame: request remeasure, render r0.0000, same labels
        1.8500 frame: request remeasure, render r0.0000, same labels
        1.8667 frame: request remeasure, render r0.0000, same labels
        1.8833 frame: request remeasure, render r0.0000, same labels
        1.9000 frame: request remeasure, render r0.0000, same labels
        1.9000 pointer to 1280,720
        1.9167 frame: request remeasure, render r0.0000, no labels
        1.9333 frame: request remeasure, render r0.0000, no labels
        1.9500 frame: request remeasure, render r0.0000, no labels
        1.9667 frame: request remeasure, render r0.0000, no labels
        1.9833 frame: request remeasure, render r0.0000, no labels
        2.0000 frame: request remeasure, render r0.0000, no labels
        2.0167 frame: request remeasure, render r0.0000, no labels
        2.0333 frame: request remeasure, render r0.0000, no labels
        2.0500 frame: request remeasure, render r0.0000, no labels
        2.0667 frame: request remeasure, render r0.0000, no labels
        2.0833 frame: request remeasure, render r0.0000, no labels
        2.1000 frame: request remeasure, render r0.0000, no labels
        2.1000 dock has the bar at r1.00
        2.1167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 2.1010 [0.060+0.236 c0.436,0.241,0.514,1.046], no labels
        2.1333 frame: request, render r0.0000, same slide, no labels
        2.1500 frame: request, render r0.0000, same slide, no labels
        2.1667 frame: request, render r0.0377, same slide, no labels
        2.1833 frame: request, render r0.0963, same slide, no labels
        2.2000 frame: request, render r0.1713, same slide, no labels
        2.2167 frame: request, render r0.2635, same slide, no labels
        2.2333 frame: request, render r0.3713, same slide, no labels
        2.2500 frame: request, render r0.4900, same slide, no labels
        2.2667 frame: request, render r0.6106, same slide, no labels
        2.2833 frame: request, render r0.7227, same slide, no labels
        2.3000 frame: request, render r0.8180, same slide, no labels
        2.3167 frame: request, render r0.8925, same slide, no labels
        2.3333 frame: request, render r0.9460, same slide, no labels
        2.3500 frame: request, render r0.9804, same slide, no labels
        2.3667 frame: request, render r0.9981, same slide, no labels
        2.3833 frame: request, render r1.0015, same slide, no labels
        2.4000 frame: request, on every desktop, reader ends, hide
        2.4300 window server 1328, Mission Control ended
        2.4300 dock busy
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 kept from before: looks for Code, Mail, Music
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00, reader begins, request
          hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 15
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40
              look -30.00,-12.50 60.00x25.00 top 7.50 base 17.50 from 606.00,7.50
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40
              look -32.00,-12.50 64.00x25.00 top 7.50 base 17.50 from 696.00,7.50
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40
              look -46.00,-12.50 92.00x25.00 top 7.50 base 17.50 from 774.00,7.50
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure, render r0.0000, same labels
        0.6000 frame: request remeasure, render r0.0000, same labels, capture looks of Mail, Code, Music
        0.6167 frame: request remeasure, render r0.0000, same labels
        0.6333 frame: request remeasure, render r0.0000, same labels
        0.6500 frame: request remeasure, render r0.0000, same labels
        0.6667 frame: request remeasure, render r0.0000, same labels
        0.6833 frame: request remeasure, render r0.0000, same labels
        0.7000 frame: request remeasure, render r0.0000, same labels
        0.7000 active space now 101: on every desktop
        0.7167 frame: request remeasure
          render r0.0000:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40
              look -42.00,-12.50 84.00x25.00 top 7.50 base 17.50 from 594.00,7.50
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40
              look -32.00,-12.50 64.00x25.00 top 7.50 base 17.50 from 696.00,7.50
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40
              look -34.00,-12.50 68.00x25.00 top 7.50 base 17.50 from 786.00,7.50
          on this desktop only
        0.7333 frame: request remeasure, render r0.0000, same labels
        0.7500 frame: request remeasure, render r0.0000, same labels
        0.7667 frame: request remeasure, render r0.0000, same labels
        0.7833 frame: request remeasure, render r0.0000, same labels
        0.8000 frame: request remeasure, render r0.0000, same labels
        0.8167 frame: request remeasure, render r0.0000, same labels
        0.8333 frame: request remeasure, render r0.0000, same labels
        0.8500 frame: request remeasure, render r0.0000, same labels
        0.8667 frame: request remeasure, render r0.0000, same labels
        0.8833 frame: request remeasure, render r0.0000, same labels
        0.9000 frame: request remeasure, render r0.0000, same labels
        0.9000 dock has the bar at r1.00
        0.9167 frame: request remeasure
          render r0.0000, slide 0.0000>1.0000 at 0.9010 [0.060+0.240 c0.411,0.457,0.337,1.132], same labels
        0.9333 frame: request, render r0.0000, same slide, same labels
        0.9500 frame: request, render r0.0000, same slide, same labels
        0.9667 frame: request, render r0.0703, same slide, same labels
        0.9833 frame: request, render r0.1700, same slide, same labels
        1.0000 frame: request, render r0.2904, same slide, same labels
        1.0167 frame: request, render r0.4311, same slide, same labels
        1.0333 frame: request, render r0.5821, same slide, same labels
        1.0500 frame: request, render r0.7210, same slide, same labels
        1.0667 frame: request, render r0.8301, same slide, same labels
        1.0833 frame: request, render r0.9075, same slide, same labels
        1.1000 frame: request, render r0.9591, same slide, same labels
        1.1167 frame: request, render r0.9914, same slide, same labels
        1.1333 frame: request, render r1.0094, same slide, same labels
        1.1500 frame: request, render r1.0164, same slide, same labels
        1.1667 frame: request, render r1.0150, same slide, same labels
        1.1833 frame: request, render r1.0070, same slide, same labels
        1.2000 frame: request, on every desktop, reader ends, hide
        1.2300 window server 1328, Mission Control ended
        1.2300 dock busy
        """)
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
        assertTrace(trace, """
        0.0000 labels on
        0.0000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        0.0050 window server 1327, Mission Control began
        0.0167 frame: request, hide
        0.0333 frame: request, hide
        0.0500 frame: request, hide
        0.0667 frame: request, hide
        0.0833 frame: request, hide
        0.1000 frame: request, hide
        0.1167 frame: request, hide
        0.1333 frame: request, hide
        0.1500 frame: request, hide
        0.1667 frame: request, hide
        0.1833 frame: request, hide
        0.2000 frame: request, hide
        0.2167 frame: request, hide
        0.2333 frame: request, hide
        0.2500 frame: request, hide
        0.2667 frame: request, hide
        0.2800 dock shows names row of 15
        0.2833 frame: request
          render r0.0000:
            101 "Mail" over "Desktop 1" at 636.00,60.00 max 88.00 bar 40 colour E5484D
            102 "Code" over "Desktop 2" at 728.00,60.00 max 88.00 bar 40 colour 3E63DD
            103 "Music" over "Desktop 3" at 820.00,60.00 max 88.00 bar 40 colour 30A46C
            104 "Desktop 4" at 912.00,60.00 max 88.00 bar 40 colour none
            105 "Desktop 5" at 1004.00,60.00 max 88.00 bar 40 colour none
            106 "Desktop 6" at 1096.00,60.00 max 88.00 bar 40 colour none
            107 "Desktop 7" at 1188.00,60.00 max 88.00 bar 40 colour none
            108 "Desktop 8" at 1280.00,60.00 max 88.00 bar 40 colour none
            109 "Desktop 9" at 1372.00,60.00 max 88.00 bar 40 colour none
            110 "Desktop 10" at 1464.00,60.00 max 88.00 bar 40 colour none
            111 "Desktop 11" at 1556.00,60.00 max 88.00 bar 40 colour none
            112 "Desktop 12" at 1648.00,60.00 max 88.00 bar 40 colour none
            113 "Desktop 13" at 1740.00,60.00 max 88.00 bar 40 colour none
            114 "Desktop 14" at 1832.00,60.00 max 88.00 bar 40 colour none
            115 "Desktop 15" at 1924.00,60.00 max 88.00 bar 40 colour none
          on this desktop only
        0.3000 frame: request remeasure, render r0.0000, same labels
        0.3167 frame: request remeasure, render r0.0000, same labels
        0.3333 frame: request remeasure, render r0.0000, same labels
        0.3500 frame: request remeasure, render r0.0000, same labels
        0.3667 frame: request remeasure, render r0.0000, same labels
        0.3833 frame: request remeasure, render r0.0000, same labels
        0.4000 frame: request remeasure, render r0.0000, same labels
        0.4167 frame: request remeasure, render r0.0000, same labels
        0.4333 frame: request remeasure, render r0.0000, same labels
        0.4500 frame: request remeasure, render r0.0000, same labels
        0.4667 frame: request remeasure, render r0.0000, same labels
        0.4833 frame: request remeasure, render r0.0000, same labels
        0.5000 frame: request remeasure, render r0.0000, same labels
        0.5167 frame: request remeasure, render r0.0000, same labels
        0.5333 frame: request remeasure, render r0.0000, same labels
        0.5500 frame: request remeasure, render r0.0000, same labels
        0.5667 frame: request remeasure, render r0.0000, same labels
        0.5833 frame: request remeasure, render r0.0000, same labels
        0.6000 frame: request remeasure, render r0.0000, same labels
        0.6000 screens changed: on every desktop, reader ends, hide, close
        0.9000 window server 1328, Mission Control ended
        0.9000 dock busy
        1.5000 window server 1327, Mission Control began: prepare 0.00,0.00 2560.00x1440.00
          reader begins labelling unnamed spaces, request, hide
        1.5050 window server 1327, Mission Control began
        1.5167 frame: request, hide
        1.5333 frame: request, hide
        1.5500 frame: request, hide
        1.5667 frame: request, hide
        1.5833 frame: request, hide
        1.6000 frame: request, hide
        1.6167 frame: request, hide
        1.6333 frame: request, hide
        1.6500 frame: request, hide
        1.6667 frame: request, hide
        1.6833 frame: request, hide
        1.7000 frame: request, hide
        1.7167 frame: request, hide
        1.7333 frame: request, hide
        1.7500 frame: request, hide
        1.7667 frame: request, hide
        1.7800 dock shows names row of 15
        1.7833 frame: request, render r0.0000, same labels, on this desktop only
        1.8000 frame: request remeasure, render r0.0000, same labels
        1.8167 frame: request remeasure, render r0.0000, same labels
        1.8333 frame: request remeasure, render r0.0000, same labels
        1.8500 frame: request remeasure, render r0.0000, same labels
        1.8667 frame: request remeasure, render r0.0000, same labels
        1.8833 frame: request remeasure, render r0.0000, same labels
        1.9000 frame: request remeasure, render r0.0000, same labels
        """)
    }
}
