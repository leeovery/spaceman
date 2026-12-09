//
//  TraceCore.swift
//  SpacemanTests
//
//  What every golden trace of the Mission Control labels shares, whichever macOS's Spaces Bar its harness drives: the
//  trace and how it is written, the overlay, reader, trackpad and world that write to it, the run of fake time that
//  drives the tracker, and the golden files it is checked against.
//

import AppKit
import XCTest
@testable import Spaceman

// MARK: - Trace

/// A trace being written: a line for each moment driven, its time from the start in seconds, with what the tracker
/// did then. Short calls go on the moment's line; a render whose labels changed lists them under it.
final class TraceLog {
    /// The longest line short calls are gathered into.
    static let width = 116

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
        let unsigned: CGFloat = rounded == 0 ? 0 : rounded
        return String(format: "%.\(digits)f", unsigned)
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

    /// A screen by its top-left corner and its size.
    static func screen(_ screen: CGRect) -> String {
        "\(number(screen.minX, 0)),\(number(screen.minY, 0)) \(number(screen.width, 0))x\(number(screen.height, 0))"
    }

    /// What each screen shows behind its bar, by screen.
    static func backgrounds(_ backgrounds: [String: String]) -> String {
        "over " + backgrounds.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
    }

    static func color(_ color: CGColor) -> String {
        (color.components ?? []).map { number($0, 3) }.joined(separator: ",")
    }

    /// `items` as lines no longer than `width`, the first starting with `head`, the rest indented under it.
    static func wrapped(_ head: String, _ items: [String], width: Int = TraceLog.width - 6) -> [String] {
        var lines = [head]
        for item in items {
            if lines[lines.count - 1].count + 1 + item.count > width {
                lines.append("  " + item)
            } else {
                lines[lines.count - 1] += " " + item
            }
        }
        return lines
    }
}

/// How a trace writes what the overlay is asked to draw: every part of a label that changes what is on the screen,
/// and where each label is at the moment its frame reaches the screen.
struct TraceFormat {
    let log: TraceLog
    /// The style the labels are drawn in, which tells a box in its space's colour from the native look's fallback.
    let style: () -> MissionControlLabelStyle
    /// The text a strip face's name was drawn from, and in what style.
    let name: (CGImage) -> (text: String, style: CaptionStrip.TextStyle)?
    /// What a strip face was cut from: the strip whose image it is.
    let strip: (CGImage) -> CaptionStrip?

    func timing(_ timing: MotionTiming) -> String {
        let shape: String
        switch timing.curve {
        case .bezier(let curve):
            shape = "c" + [curve.x1, curve.y1, curve.x2, curve.y2].map { TraceLog.number($0, 3) }.joined(separator: ",")
        case .spring(let spring):
            shape = "spring w" + TraceLog.number(spring.omega, 2)
        }
        return "[\(TraceLog.number(timing.delay, 3))+\(TraceLog.number(timing.duration, 3)) \(shape)]"
    }

    func timing(_ timing: MoveTiming) -> String {
        switch timing {
        case .both(let both): return self.timing(both)
        case .perAxis(let x, let y): return "x" + self.timing(x) + " y" + self.timing(y)
        }
    }

    func slide(_ slide: TimedSlide) -> String {
        "\(TraceLog.number(slide.from, 4))>\(TraceLog.number(slide.to, 4)) at \(log.seconds(slide.reference)) "
            + timing(slide.timing)
    }

    func label(_ label: MissionControlLabel) -> [String] {
        var head = "\(label.key) \"\(label.name)\""
        if label.covers != label.name { head += " over \"\(label.covers)\"" }
        head += " on \(TraceLog.screen(label.screen)) at \(TraceLog.point(label.centre))"
            + " max \(TraceLog.number(label.maxWidth, 2)) bar \(TraceLog.number(label.travel, 2))"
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
            let text = name(strip.name).map {
                " \"\($0.text)\" in \(TraceLog.number($0.style.fontSize, 2))pt \(TraceLog.color($0.style.color))"
            } ?? " drawn elsewhere"
            let source = self.strip(strip.strip).map {
                " of the strip over \($0.background) \(TraceLog.number($0.top, 2)) down"
            } ?? " of a strip made elsewhere"
            return ["strip \(TraceLog.size(strip.layout.size)) cut \(TraceLog.number(strip.layout.cut, 2))" + origin,
                    "  crop \(crop)" + source,
                    "  name at \(TraceLog.rect(strip.layout.nameFrame))" + text]
        }
        if let plate = label.plate {
            return ["plate \(TraceLog.size(plate.size)) base \(TraceLog.number(plate.baseline, 2))"
                    + " fill \(TraceLog.color(plate.fill)) text \(TraceLog.color(plate.text))" + origin]
        }
        return []
    }

    /// Where each label is in the frame reaching the screen at `time`, as the overlay draws it, with the bar
    /// `retraction` of its travel off its screen or moving with `slide`: its top-left where a look, strip or plate
    /// gives one, else its centre, moved by its own move, and by its screen's lift and sideways shift, each window
    /// taking them from its first label, as the overlay's do.
    func drawn(_ labels: [MissionControlLabel], retraction: CGFloat, slide: TimedSlide?, at time: TimeInterval)
        -> [String] {
        let places = labels.map { label -> String in
            let first = labels.first { $0.screen == label.screen } ?? label
            let travel = first.travel
            let lift = slide.flatMap { travel > 0 ? $0.retraction(at: time) : nil } ?? retraction
            let glide = first.shift?.offset(at: time) ?? 0
            let moved = label.grow?.offset(at: time) ?? .zero
            let anchor = label.lookOrigin.map { CGPoint(x: $0.x - (label.lookPadding?.width ?? 0), y: $0.y) }
                ?? label.centre
            return "\(label.key) " + TraceLog.point(
                CGPoint(x: anchor.x + glide + moved.dx, y: anchor.y - lift * travel + moved.dy))
        }
        return TraceLog.wrapped("drawn", places)
    }

    /// A look capture's jobs: each screen, and each caption asked about, by its key, its centre, the bar's top and
    /// bottom and how wide it may be.
    func lookJobs(_ jobs: [MissionControlLabels.LookJob]) -> [String] {
        jobs.flatMap { job in
            ["screen \(TraceLog.screen(job.screen)) on display \(job.displayID)"]
                + job.captions.map { "  " + caption($0) }
        }
    }

    /// A caption a capture is asked to match.
    func caption(_ caption: CaptionToMatch) -> String {
        "\(caption.key) at \(TraceLog.point(caption.centre)) bar \(TraceLog.number(caption.barTop, 2))"
            + "-\(TraceLog.number(caption.barBottom, 2)) max \(TraceLog.number(caption.maxWidth, 2))"
    }
}

// MARK: - Collaborators that write the trace

/// The fake overlay, each call written to the trace as it is made, with where the labels are as each frame reaches the
/// screen, at `frameTime`.
final class TracingOverlay: LabelDrawing {
    let fake = FakeLabelDrawing()
    private let format: TraceFormat
    private let frameTime: () -> TimeInterval
    private var lastLabels: [String]?
    private var lastSlide: TimedSlide?
    private var lastDrawn: [String]?
    /// Each render's frame time and where it drew the labels, as the trace writes them, and each hide's, for runs to
    /// be set against each other frame for frame.
    private(set) var drawnByFrame: [String] = []
    /// Each render's frame time and the bar's retraction it drew the labels for.
    private(set) var placedByFrame: [(time: TimeInterval, retraction: CGFloat)] = []

    init(format: TraceFormat, frameTime: @escaping () -> TimeInterval) {
        self.format = format
        self.frameTime = frameTime
    }

    var isShowing: Bool { fake.isShowing }
    var debugState: String { fake.debugState }
    var windowIDs: [CGWindowID] { fake.windowIDs }

    func render(
        _ labels: [MissionControlLabel], retraction: CGFloat, slide: TimedSlide?, redrawing: Bool, held: [CGRect]
    ) {
        fake.render(labels, retraction: retraction, slide: slide, redrawing: redrawing, held: held)
        var header = "render r" + TraceLog.number(retraction, 4)
        if let slide { header += slide == lastSlide ? ", same slide" : ", slide " + format.slide(slide) }
        if redrawing { header += ", redrawing" }
        if !held.isEmpty { header += ", held " + held.map(TraceLog.rect).joined(separator: " ") }
        let lines = labels.flatMap(format.label)
        let drawn = labels.isEmpty ? [] : format.drawn(labels, retraction: retraction, slide: slide, at: frameTime())
        drawnByFrame.append(([TraceLog.number(frameTime(), 4)] + drawn).joined(separator: " "))
        placedByFrame.append((frameTime(), retraction))
        if labels.isEmpty {
            format.log.call(header + ", no labels")
        } else if lines == lastLabels {
            if drawn == lastDrawn {
                format.log.call(header + ", same labels")
            } else {
                format.log.block(header + ", same labels:", drawn)
            }
        } else {
            format.log.block(header + ":", lines + drawn)
        }
        lastLabels = lines
        lastSlide = slide
        lastDrawn = drawn
    }

    func prepare(screens: [CGRect]) {
        fake.prepare(screens: screens)
        forget()
        format.log.call("prepare " + screens.map(TraceLog.rect).joined(separator: " "))
    }

    func hide() -> Bool {
        let tookLabelsOff = fake.hide()
        forget()
        drawnByFrame.append(TraceLog.number(frameTime(), 4) + " hide")
        format.log.call("hide")
        return tookLabelsOff
    }

    func close() {
        fake.close()
        forget()
        format.log.call("close")
    }

    /// Forgets what was last drawn, as the windows do when hidden, closed or readied: the next render lists it all.
    private func forget() {
        lastLabels = nil
        lastSlide = nil
        lastDrawn = nil
    }

    func showOnEveryDesktop(_ every: Bool) {
        fake.showOnEveryDesktop(every)
        format.log.call(every ? "on every desktop" : "on this desktop only")
    }

    func layerState(for screen: CGRect) -> String { fake.layerState(for: screen) }

    func drawnLabels(at time: TimeInterval) -> [DrawnLabel] { fake.drawnLabels(at: time) }
}

/// A reader each call to which is written to the trace: how long a frame waits for the latest reading when that
/// changes, and the bars its readings show that each request has followed, when they change.
final class TracingReader: BarReader {
    let inner: BarReader
    private let log: TraceLog
    /// Whether this session's readings label spaces never named, as the tracker asked at `begin`.
    private(set) var labelsUnnamed = true
    private var lastWait: TimeInterval?
    private var lastFollowed: String?
    private var latestBars: [BarLayout] = []

    init(_ inner: BarReader, log: TraceLog) {
        self.inner = inner
        self.log = log
    }

    func begin(_ subject: ReadingQueue.Subject) {
        labelsUnnamed = subject.labelsUnnamed
        inner.begin(subject)
        latestBars = []
        log.call("reader begins" + (labelsUnnamed ? " labelling unnamed spaces" : ""))
    }

    func end() {
        inner.end()
        latestBars = []
        log.call("reader ends")
    }

    func latest(waitingUpTo timeout: TimeInterval) -> BarReading {
        if timeout != lastWait {
            lastWait = timeout
            log.call("latest waits " + (timeout == 0 ? "0" : "\(TraceLog.number(timeout * 1000, 0))ms"))
        }
        let reading = inner.latest(waitingUpTo: timeout)
        latestBars = reading.layouts
        return reading
    }

    func request(remeasure: Bool, follows: @escaping (BarLayout) -> Bool) {
        inner.request(remeasure: remeasure, follows: follows)
        log.call(remeasure ? "request remeasure" : "request")
        let followed = latestBars.filter(follows)
            .map { "display \($0.displayID)'s \($0.buttons.count)" }.joined(separator: ", ")
        if followed != lastFollowed {
            lastFollowed = followed
            log.call("following " + (followed.isEmpty ? "no thumbnails" : "the thumbnails of " + followed))
        }
    }

    func remeasureSoon() {
        inner.remeasureSoon()
        log.call("remeasure soon")
    }
}

/// The fake trackpad, the tracker's calls to start, stop and settle it written to the trace.
final class TracingSwipe: SwipeSource {
    let fake = FakeSwipeSource()
    private let log: TraceLog

    init(log: TraceLog) {
        self.log = log
    }

    var state: SwipeState { fake.state }
    var gesture: Int { fake.gesture }
    var gestureStart: CGFloat { fake.gestureStart }
    var gestureBeganAt: TimeInterval { fake.gestureBeganAt }
    var isGestureActive: Bool { fake.isGestureActive }
    var reportedAt: TimeInterval? { fake.reportedAt }
    var pressedAt: CGPoint? { fake.pressedAt }

    var onSwipe: (() -> Void)? {
        get { fake.onSwipe }
        set { fake.onSwipe = newValue }
    }

    var onClick: ((CGPoint) -> Void)? {
        get { fake.onClick }
        set { fake.onClick = newValue }
    }

    var onDrop: ((CGPoint) -> Void)? {
        get { fake.onDrop }
        set { fake.onDrop = newValue }
    }

    var currentRetraction: () -> CGFloat {
        get { fake.currentRetraction }
        set { fake.currentRetraction = newValue }
    }

    func start() {
        fake.start()
        log.call("swipes start")
    }

    func stop() {
        fake.stop()
        log.call("swipes stop")
    }

    func settle() {
        fake.settle()
        log.call("swipes settle")
    }
}

extension TrackerEnvironment {

    /// This world with what the tracker asks of it written to `log` as `format` writes it: its captures, what it
    /// keeps, the poll it schedules and stops, the window server's events it listens for, the Screen Recording it
    /// asks for, the debug recorder it starts and stops, the backgrounds it reads and the caption watchers it makes.
    func tracing(to log: TraceLog, format: TraceFormat) -> TrackerEnvironment {
        var traced = self
        traced.captureLooks = { [captureLooks] jobs, backgrounds, held, done in
            log.call("capture looks of " + jobs.flatMap(\.captions).map(\.name).joined(separator: ", "))
            log.block("asked:", format.lookJobs(jobs) + [TraceLog.backgrounds(backgrounds)])
            captureLooks(jobs, backgrounds, held, done)
        }
        traced.captureStrip = { [captureStrip] displayID, screen, hovered, background, done in
            log.call("capture strip under \(hovered.covers) over \(background)")
            log.block("asked:", ["screen \(TraceLog.screen(screen)) on display \(displayID)",
                                 "  " + format.caption(hovered)])
            captureStrip(displayID, screen, hovered, background, done)
        }
        traced.kept.saveMagnification = { [saveMagnification = kept.saveMagnification] learned in
            log.call(
                "keep " + learned.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
            saveMagnification(learned)
        }
        traced.kept.saveStrip = { [saveStrip = kept.saveStrip] strip, key in
            log.call("keep strip \(key) over \(strip.background) \(TraceLog.number(strip.top, 2)) down")
            saveStrip(strip, key)
        }
        traced.kept.saveLooks = { [saveLooks = kept.saveLooks] looks, file in
            log.call("keep \(looks.entries.count) looks in \(file) over \(looks.background)")
            log.block("kept:", TraceLog.wrapped("looks", looks.entries.map(\.exact)))
            saveLooks(looks, file)
        }
        traced.spacesReordered = { [spacesReordered] in
            log.call("names keep the spaces' new places")
            spacesReordered()
        }
        traced.schedulePoll = { [schedulePoll] interval, poll in
            log.call("polls every \(TraceLog.number(interval, 3))s")
            let stop = schedulePoll(interval, poll)
            return {
                log.call("poll stops")
                stop()
            }
        }
        traced.observeWindowServer = { [observeWindowServer] types, handler in
            let taken = observeWindowServer(types, handler)
            log.call("listens to the window server" + (taken ? "" : ", which won't tell"))
            return taken
        }
        traced.requestScreenRecording = { [requestScreenRecording] in
            log.call("asks for Screen Recording")
            requestScreenRecording()
        }
        traced.startRecorder = { [startRecorder] in
            log.call("recorder starts")
            startRecorder()
        }
        traced.stopRecorder = { [stopRecorder] in
            log.call("recorder stops")
            stopRecorder()
        }
        traced.backgrounds = { [backgrounds] in
            log.call("reads backgrounds")
            return backgrounds()
        }
        traced.makeCaptionWatcher = { [makeCaptionWatcher] in
            log.call("makes a caption watcher")
            return makeCaptionWatcher()
        }
        traced.makeCloseStartWatch = { [makeCloseStartWatch] rule in
            TracingCloseStartWatch(makeCloseStartWatch(rule), log: log)
        }
        return traced
    }
}

/// A watch on the host's main thread whose watches, what they see and their ends are written to the trace; one that
/// can't read the thread writes nothing, as every trace that scripts no thread has it.
final class TracingCloseStartWatch: CloseStartWatching {
    private let inner: CloseStartWatching
    private let log: TraceLog

    init(_ inner: CloseStartWatching, log: TraceLog) {
        self.inner = inner
        self.log = log
    }

    func start(watching pid: pid_t, from time: TimeInterval) -> Bool {
        let watching = inner.start(watching: pid, from: time)
        if watching { log.call("watches process \(pid)'s main thread from \(log.seconds(time))") }
        return watching
    }

    func take() -> [CloseStartEvent] {
        let seen = inner.take()
        for event in seen {
            switch event {
            case let .burst(start, cpu, span, running):
                log.call("main thread burst at \(log.seconds(start)), \(TraceLog.number(cpu * 1000, 2))ms CPU over "
                         + "\(TraceLog.number(span * 1000, 0))ms" + (running ? ", running as the watch began" : ""))
            case .fired(let time):
                log.call("the watch sees the close start at \(log.seconds(time))")
            }
        }
        return seen
    }

    func stop() {
        inner.stop()
        log.call("watch stops")
    }
}

// MARK: - Driving the tracker

/// The tracker on fakes, driven over fake time whichever macOS's Spaces Bar a harness fakes: display frames `frameRate`
/// times a second, each a frame ahead of the screen, and the polls run on their schedule. Every moment driven, and all
/// the tracker draws and asks then, is written to `log`, through the tracing overlay, trackpad and world it is given.
/// A harness sets `system.host`, and the rest of its fake system, before `super.init`, which builds `environment` from
/// it; adjusts `environment`; then makes the tracker with its reader (`attach(reader:)`). The tracker keeps the world
/// it was made with: changes to `environment` after `attach(reader:)` never reach it.
///
/// A step scripted at a frame's instant runs before that frame.
class TraceRun {

    let system: FakeSystem
    let swipe: TracingSwipe
    let clock = FakeFrameClock()
    let log: TraceLog
    let frameDuration: TimeInterval
    /// When the trace starts.
    let start: TimeInterval
    /// The world the tracker is given, what it asks of it traced.
    var environment: TrackerEnvironment!
    private(set) var labels: MissionControlLabels!
    private var overlay: TracingOverlay!
    /// Each frame rendered, at its time, with where the labels were drawn.
    var drawnByFrame: [String] { overlay.drawnByFrame }
    /// Each frame rendered, at its time, with the bar's retraction the labels were drawn for.
    var placedByFrame: [(time: TimeInterval, retraction: CGFloat)] { overlay.placedByFrame }
    /// How many frames have come, and when each poll scheduled next runs, by its place among the polls.
    private var frames = 0
    private var nextPolls: [Int: TimeInterval] = [:]

    /// Mail, Code and Music named and coloured on the primary, Notes, Photos and Chat on the built-in, the rest never
    /// named; Music and Notes the current spaces.
    static let storedNames = [
        "101": SpaceNameInfo(spaceNum: 1, spaceName: "Mail", spaceLabel: "1", colorHex: "E5484D"),
        "102": SpaceNameInfo(spaceNum: 2, spaceName: "Code", spaceLabel: "2", colorHex: "3E63DD"),
        "103": SpaceNameInfo(spaceNum: 3, spaceName: "Music", spaceLabel: "3", colorHex: "30A46C"),
        "201": SpaceNameInfo(spaceNum: 1, spaceName: "Notes", spaceLabel: "1", colorHex: "8E4EC6"),
        "203": SpaceNameInfo(spaceNum: 3, spaceName: "Photos", spaceLabel: "3", colorHex: "F76B15"),
        "206": SpaceNameInfo(spaceNum: 6, spaceName: "Chat", spaceLabel: "6", colorHex: "12A594"),
    ]

    /// Each display's spaces, left to right: `desktops` on the first of `screens`, spaces 101 on, and `otherDesktops`
    /// on each other, 201 on, 301 on and so on.
    static func spaces(desktops: Int, on screens: [ScreenInfo], otherDesktops: Int) -> [CGDirectDisplayID: [String]] {
        var spaces: [CGDirectDisplayID: [String]] = [:]
        for (index, screen) in screens.enumerated() {
            let count = index == 0 ? desktops : otherDesktops
            spaces[screen.displayID] = (1...count).map { "\(100 * (index + 1) + $0)" }
        }
        return spaces
    }

    /// The current spaces of those shown, as `storedNames` has them.
    static func currentSpaces(among spaces: [CGDirectDisplayID: [String]]) -> Set<String> {
        Set(["103", "201"].filter { id in spaces.values.contains { $0.contains(id) } })
    }

    init(system: FakeSystem, frameRate: Double) {
        self.system = system
        frameDuration = 1 / frameRate
        start = system.now
        log = TraceLog(origin: start)
        swipe = TracingSwipe(log: log)
        let format = TraceFormat(
            log: log, style: { [unowned self] in self.labels.labelStyle }, name: system.text.name(of:),
            strip: FakeCaptures.strip(of:))
        overlay = TracingOverlay(format: format) { [unowned self] in self.clock.targetTime ?? self.system.now }
        environment = system.environment().tracing(to: log, format: format)
    }

    /// Makes the tracker, in `environment` as it is now, reading the bars through `reader`.
    func attach(reader: BarReader) {
        labels = MissionControlLabels(
            environment: environment, overlay: overlay, swipe: swipe, reader: reader, clock: clock)
    }

    /// Until when the main thread is blocked, as while a frame waits on the reader: no step may run before then.
    var blockedUntil: TimeInterval { -.infinity }

    // MARK: Time

    /// Runs the display's frames and the polls due until `ms` into the trace, in turn, and moves the time there.
    func wait(until ms: Double) {
        let target = start + ms / 1000
        guard target >= system.now - 1e-9 else {
            return XCTFail("A script runs forwards in time: \(ms)ms is before \(log.seconds(system.now))s")
        }
        while true {
            let frameAt = start + Double(frames + 1) * frameDuration
            let poll = nextPoll()
            // What a script does at a frame's or a poll's instant comes first, as an event handled before the
            // display link fires.
            if let poll, poll.time < frameAt - 1e-9, poll.time < target - 1e-9 {
                system.now = poll.time
                nextPolls[poll.index] = poll.time + system.polls[poll.index].interval
                step("poll", scripted: false) { system.polls[poll.index].poll() }
            } else if frameAt < target - 1e-9 {
                system.now = frameAt
                frames += 1
                frame()
            } else {
                break
            }
        }
        system.now = target
    }

    /// The poll due soonest, and when, of those scheduled and not stopped.
    private func nextPoll() -> (index: Int, time: TimeInterval)? {
        system.polls.indices.filter { !system.polls[$0].stopped }.map { index in
            (index, nextPolls[index] ?? system.polls[index].since + system.polls[index].interval + Self.pollLate)
        }.min { $0.time < $1.time }
    }

    /// How late each poll runs, within its timer's tolerance, so none falls on a display frame (invented).
    private static let pollLate: TimeInterval = 0.003

    /// One display frame, if the tracker's clock is running, reaching the screen a frame from now.
    private func frame() {
        guard clock.isRunning else { return }
        step("frame", scripted: false) { clock.frame(target: system.now + frameDuration, duration: frameDuration) }
    }

    /// A moment: written to the trace, acted, and the work it handed the queues run, and what that work hands on,
    /// until neither has any left, as the run loop would.
    func step(_ what: String, scripted: Bool = true, _ action: () -> Void) {
        if system.now <= blockedUntil + 1e-9 {
            let fix = scripted ? "move it off the wait" : "the harness runs it while the main thread is still blocked"
            XCTFail("\(what) at \(log.seconds(system.now)) falls inside a frame's wait, which landed a read answered "
                    + "at \(log.seconds(blockedUntil)): " + fix)
        }
        log.moment(system.now, what)
        action()
        repeat {
            system.main.drain()
            system.background.drain()
        } while !system.main.pending.isEmpty || !system.background.pending.isEmpty
    }

    // MARK: The pointer

    /// The pointer, in Accessibility's coordinates: y down from the first screen's top.
    var pointer: CGPoint {
        environment.axMouseLocation()
    }

    func movePointer(to point: CGPoint, at ms: Double) {
        wait(until: ms)
        step("pointer to \(TraceLog.number(point.x, 0)),\(TraceLog.number(point.y, 0))") {
            system.mouseLocation = NSPoint(x: point.x, y: (system.screens.first?.frame.maxY ?? 0) - point.y)
        }
    }

    /// A press and release where the pointer is.
    func click(at ms: Double) {
        wait(until: ms)
        step("click") {
            swipe.fake.press(at: pointer)
            swipe.fake.release(at: pointer)
        }
    }

    // MARK: The trackpad

    func fingersDown(at ms: Double) {
        wait(until: ms)
        step("fingers down") {
            swipe.fake.reportedAt = system.now
            swipe.fake.fingersDown(at: system.now)
        }
    }

    /// The fingers having moved the bar to `retraction` of its height off the screen.
    func swipe(to retraction: CGFloat, at ms: Double) {
        wait(until: ms)
        step("swipe to r\(TraceLog.number(retraction, 2))") {
            swipe.fake.reportedAt = system.now
            swipe.fake.state = .swiping(retraction: retraction)
            swipe.fake.onSwipe?()
        }
    }

    /// The fingers lifting with the bar at `retraction`, last moving in `direction`: 1 off the screen, -1 onto it.
    func lift(at retraction: CGFloat, direction: CGFloat, velocity: Double, at ms: Double) {
        wait(until: ms)
        step("fingers lift at r\(TraceLog.number(retraction, 2))") {
            swipe.fake.isGestureActive = false
            swipe.fake.reportedAt = system.now
            swipe.fake.state = .released(
                time: system.now, retraction: retraction, direction: direction, velocity: velocity)
            swipe.fake.onSwipe?()
        }
    }

    /// The fingers' first move up with Mission Control open, a swipe that leaves the bar where it is.
    func swipeLeavesBar(at ms: Double) {
        wait(until: ms)
        step("swipe leaves the bar") {
            swipe.fake.reportedAt = system.now
            swipe.fake.state = .leavingBar(liftedAt: nil)
            swipe.fake.onSwipe?()
        }
    }

    /// The fingers lifting from a swipe that left the bar where it was.
    func liftLeavingBar(at ms: Double) {
        wait(until: ms)
        step("fingers lift, the bar left") {
            swipe.fake.isGestureActive = false
            swipe.fake.reportedAt = system.now
            swipe.fake.state = .leavingBar(liftedAt: system.now)
            swipe.fake.onSwipe?()
        }
    }

    // MARK: The labels

    // The preference's own observer answers on the real main queue, which a script never runs: each turn of it is
    // done here as the observer would do it.

    func labelsOn(at ms: Double) {
        wait(until: ms)
        step("labels on") {
            system.defaults.set(true, forKey: MissionControlLabelStyle.namesShownKey)
            labels.start()
        }
    }

    func labelsOff(at ms: Double) {
        wait(until: ms)
        step("labels off") {
            system.defaults.set(false, forKey: MissionControlLabelStyle.namesShownKey)
            labels.stop()
        }
    }

    /// The screens changing, to `screens` where given, as macOS announces it.
    func screensChanged(to screens: [ScreenInfo]? = nil, at ms: Double) {
        wait(until: ms)
        step("screens changed") {
            if let screens { system.screens = screens }
            labels.reset(reason: "screens changed")
        }
    }
}

// MARK: - Golden traces

/// One harness's golden traces, kept as files in a folder of `Traces`, beside this one, of the harness's own, each
/// named for its test. With SPACEMAN_RECORD_TRACES=1 in the tests' environment (through xcodebuild,
/// TEST_RUNNER_SPACEMAN_RECORD_TRACES=1), each test writes its trace over its golden instead, and fails, so a
/// recording never passes for a check: the files' diff is the review.
struct GoldenTraces {

    static let recordKey = "SPACEMAN_RECORD_TRACES"

    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Traces")

    /// The folder of `root` the harness keeps its goldens in.
    let folder: URL

    init(folder name: String) {
        folder = Self.root.appendingPathComponent(name)
    }

    /// Where `test`'s golden trace is kept: `test` is its function, as `#function` names it.
    func url(of test: String) -> URL {
        folder.appendingPathComponent(test.replacingOccurrences(of: "()", with: "") + ".trace")
    }

    /// The goldens kept here with no test among `tests`, named as `#function` names them, to check them.
    func orphans(among tests: [String]) -> [String] {
        let kept = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        XCTAssertFalse(kept.isEmpty, "No goldens in \(folder.path)")
        let checked = Set(tests.map { url(of: $0).lastPathComponent })
        return kept.filter { $0.hasSuffix(".trace") && !checked.contains($0) }.sorted()
    }

    /// Checks `trace` against `test`'s golden, failing with where they first part; or, recording, writes it there and
    /// fails.
    func check(_ trace: TraceLog, test: String, file: StaticString, line: UInt) {
        let url = url(of: test)
        if ProcessInfo.processInfo.environment[Self.recordKey] == "1" {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try (trace.text + "\n").write(to: url, atomically: true, encoding: .utf8)
                XCTFail("Recorded \(url.lastPathComponent): review its diff", file: file, line: line)
            } catch {
                XCTFail("Couldn't record \(url.path): \(error)", file: file, line: line)
            }
            return
        }
        guard let expected = golden(of: test) else {
            XCTFail("No golden trace at \(url.path): record it with \(Self.recordKey)=1", file: file, line: line)
            return
        }
        if let difference = Self.firstDifference(expected: expected, actual: trace.lines) {
            XCTFail(difference, file: file, line: line)
        }
    }

    /// `test`'s golden trace, line by line, or nil when there is none.
    func golden(of test: String) -> [String]? {
        guard let golden = try? String(contentsOf: url(of: test), encoding: .utf8) else { return nil }
        return (golden.hasSuffix("\n") ? String(golden.dropLast()) : golden).components(separatedBy: "\n")
    }

    /// Where `actual` first parts from `expected`, and in the moment at what time, with the lines around it in each;
    /// nil when they agree.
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
        let at = (moment(of: first, in: actual) ?? moment(of: first, in: expected)).map { ", at \($0)s" } ?? ""
        return "Trace differs from line \(first + 1)\(at) (\(expected.count) lines expected, \(actual.count) traced)\n"
            + "expected:\n\(excerpt(expected))\ntraced:\n\(excerpt(actual))"
    }

    private static func line(_ index: Int, of lines: [String]) -> String? {
        lines.indices.contains(index) ? lines[index] : nil
    }

    /// The time of the moment that line `index` of `lines` is in: the first word of the last line at or before it
    /// that isn't indented.
    private static func moment(of index: Int, in lines: [String]) -> String? {
        lines.prefix(index + 1).last { !$0.hasPrefix(" ") }?.split(separator: " ").first.map(String.init)
    }
}
