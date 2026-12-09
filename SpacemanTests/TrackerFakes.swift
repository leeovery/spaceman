//
//  TrackerFakes.swift
//  SpacemanTests
//
//  The Mission Control labels' tracker's world and collaborators as a test drives them: nothing reaches the system,
//  nothing runs until the test says, and each records what the tracker asked of it.
//

import AppKit
import XCTest
@testable import Spaceman

/// Work handed to a queue, run only when the test drains it, in the order it was handed over.
final class FakeQueue {
    private(set) var pending: [() -> Void] = []

    func run(_ work: @escaping () -> Void) {
        pending.append(work)
    }

    /// Runs the work pending, and any it hands over in turn, until none is left.
    func drain() {
        while !pending.isEmpty {
            pending.removeFirst()()
        }
    }
}

/// The system as a tracker test has it: its screens, the Dock running and hosting the Spaces Bar, Accessibility
/// granted, nothing named or kept, the debug recording off, text measured by `FakeText`, and the main and background
/// queues, the poll and the window server's events driven by the test.
final class FakeSystem {
    static let dockPID: pid_t = 4242
    /// The owner's displays: a 2560x1440 primary, and a 1728x1117 built-in to its right, its top 904pt below the
    /// primary's, as `MissionControlLabelsTests` has them.
    static let screen = ScreenInfo(
        frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), displayID: 1, uuid: "FAKE-SCREEN", scale: 2)
    static let builtIn = ScreenInfo(
        frame: CGRect(x: 2560, y: 904, width: 1728, height: 1117), displayID: 2, uuid: "FAKE-BUILT-IN", scale: 2)

    struct Note: Equatable {
        let text: String
        let time: TimeInterval
    }

    struct LookCapture {
        let jobs: [MissionControlLabels.LookJob]
        let backgrounds: [String: String]
        /// The looks in use it was handed, to compare with what it finds.
        let held: [String: NativeCaptionLook]
        let done: (CaptionLooks.Result, [MissionControlLabels.LookReport]) -> Void
        /// When the tracker asked for it.
        let asked: TimeInterval

        /// Hands the tracker what each job's screen brought back, nil where its capture failed, put together as a
        /// capture puts it together.
        func finish(with captured: [MissionControlCaptionLook.Captured?]) {
            let (result, reports) = MissionControlLabels.lookResult(
                of: jobs, captured: captured, backgrounds: backgrounds, held: held)
            done(result, reports)
        }
    }

    struct StripCapture {
        let displayID: CGDirectDisplayID
        let screen: CGRect
        let hovered: CaptionToMatch
        let background: String
        let done: (MissionControlCaptionLook.StripShot?) -> Void
        /// When the tracker asked for it.
        let asked: TimeInterval
    }

    /// A poll scheduled: every `interval` from `since`, until stopped.
    struct Poll {
        let interval: TimeInterval
        let since: TimeInterval
        let poll: () -> Void
        var stopped = false
    }

    var now: TimeInterval = 1000
    /// The app drawing the Spaces Bar, whose features are on.
    var host = SpacesBarHost.dock
    /// The apps running, by bundle ID, with their processes.
    var runningApps = [SpacesBarHost.dock.bundleID: dockPID]
    var mouseLocation = NSPoint(x: 1280, y: 720)
    var screens: [ScreenInfo]
    var currentSpaceIDs: Set<String> = []
    var spaceOrder: [String: [String]] = [:]
    /// The style chosen and granted, which the host may not allow.
    var grantedStyle = MissionControlLabelStyle.spaceColors
    var storedNames: [String: SpaceNameInfo] = [:]
    var backgrounds: [String: String] = [:]
    var windows: [ListedWindow]? = []
    /// The windows the window server has, by window ID, as it answers for each one.
    var windowStates: [CGWindowID: WindowServerState] = [:]
    var isRecording = false
    var isDebuggingLooks = false
    /// Whether the window server takes the Mission Control events the labels listen for.
    var takesWindowServerEvents = true
    /// The host's main thread's bursts of CPU time, as a watch on it samples them: each from its start (the fake's
    /// time), using its CPU flat out. Nil where the thread can't be read, so no close is watched.
    var mainThreadBursts: [(start: TimeInterval, cpu: TimeInterval)]?
    let text = FakeText()
    /// Whether the labels lack the Screen Recording their style needs, which the host may not allow.
    var lacksScreenRecording = false
    let main = FakeQueue()
    let background = FakeQueue()

    private(set) var trustAsked = 0
    private(set) var appsAsked: [String] = []
    private(set) var notes: [Note] = []
    private(set) var drawn: [(labels: [DrawnLabel], time: TimeInterval)] = []
    private(set) var lookCaptures: [LookCapture] = []
    private(set) var stripCaptures: [StripCapture] = []
    private(set) var watchers: [FakeCaptionWatcher] = []
    /// What earlier runs kept, read back as it is now.
    var keptStrips: [String: CaptionStrip] = [:]
    var keptMagnification: [String: BarMagnification.Learned] = [:]
    var keptLooks: [String: CaptionLooks.ScreenLooks] = [:]
    /// What was read back of what earlier runs kept, in turn.
    private(set) var loads: [MissionControlLabels.Kept] = []
    private(set) var savedMagnification: [[String: BarMagnification.Learned]] = []
    private(set) var savedStrips: [(strip: CaptionStrip, key: String)] = []
    private(set) var savedLooks: [(looks: CaptionLooks.ScreenLooks, file: String)] = []
    private(set) var reorders = 0
    private(set) var backgroundReads = 0
    /// Each poll scheduled, run only when the test runs it.
    private(set) var polls: [Poll] = []
    /// Work to run once, scheduled `at` a moment of the fake's time, run only when the test runs it.
    private(set) var onceTimers: [(at: TimeInterval, work: () -> Void)] = []
    private(set) var windowServerHandler: WindowServerEvents.Handler?
    /// The event types the handler was handed for.
    private(set) var windowServerTypes: [Int32] = []
    private(set) var screenRecordingRequests = 0
    private(set) var recorderStarts = 0
    private(set) var recorderStops = 0
    let defaults: UserDefaults

    init(defaults: UserDefaults, screens: [ScreenInfo] = [screen]) {
        self.defaults = defaults
        self.screens = screens
    }

    /// Runs the work scheduled once that is due by `end`, in the order due, the time moved on to each, and any it
    /// schedules that is due by then too; how many ran.
    @discardableResult
    func runOnceTimers(until end: TimeInterval) -> Int {
        var ran = 0
        while let next = onceTimers.indices.filter({ onceTimers[$0].at <= end })
            .min(by: { onceTimers[$0].at < onceTimers[$1].at }) {
            let timer = onceTimers.remove(at: next)
            now = max(now, timer.at)
            timer.work()
            ran += 1
        }
        now = max(now, end)
        return ran
    }

    /// The window server posting a Mission Control event, to whoever listens.
    func post(_ type: Int32, payload: [UInt8] = []) {
        windowServerHandler?(type, now, payload)
    }

    func environment() -> TrackerEnvironment {
        TrackerEnvironment(
            now: { [unowned self] in self.now },
            mouseLocation: { [unowned self] in self.mouseLocation },
            axPoint: { [unowned self] in CGPoint(x: $0.x, y: (self.screens.first?.frame.maxY ?? 0) - $0.y) },
            isTrusted: { [unowned self] in
                self.trustAsked += 1
                return true
            },
            runningApp: { [unowned self] bundleID in
                self.appsAsked.append(bundleID)
                guard let pid = self.runningApps[bundleID] else { return nil }
                return (pid, Self.element(pid))
            },
            screens: { [unowned self] in self.screens },
            currentSpaceIDs: { [unowned self] in self.currentSpaceIDs },
            spaceOrder: { [unowned self] uuid in uuid.flatMap { self.spaceOrder[$0] } ?? [] },
            source: source,
            defaults: defaults,
            grantedStyle: { [unowned self] in self.grantedStyle },
            storedNames: { [unowned self] in self.storedNames },
            backgrounds: { [unowned self] in
                self.backgroundReads += 1
                return self.backgrounds
            },
            captureLooks: { [unowned self] jobs, backgrounds, held, done in
                self.lookCaptures.append(
                    LookCapture(jobs: jobs, backgrounds: backgrounds, held: held, done: done, asked: self.now))
            },
            captureStrip: { [unowned self] displayID, screen, hovered, background, done in
                self.stripCaptures.append(StripCapture(
                    displayID: displayID, screen: screen, hovered: hovered, background: background, done: done,
                    asked: self.now))
            },
            makeCaptionWatcher: { [unowned self] in
                let watcher = FakeCaptionWatcher(now: { [unowned self] in self.now }, main: self.main)
                self.watchers.append(watcher)
                return watcher
            },
            makeCloseStartWatch: { [unowned self] rule in FakeCloseStartWatch(rule: rule, system: self) },
            kept: kept,
            spacesReordered: { [unowned self] in self.reorders += 1 },
            isRecording: { [unowned self] in self.isRecording },
            note: { [unowned self] in self.notes.append(Note(text: $0, time: $1)) },
            noteDrawn: { [unowned self] in self.drawn.append(($0, $1)) },
            windowsOnScreen: { [unowned self] in self.windows },
            windowServerState: { [unowned self] in self.windowStates[$0] },
            isDebuggingLooks: { [unowned self] in self.isDebuggingLooks },
            onMain: { [unowned self] in self.main.run($0) },
            offMain: { [unowned self] in self.background.run($0) },
            schedulePoll: { [unowned self] interval, poll in
                let index = self.polls.count
                self.polls.append(Poll(interval: interval, since: self.now, poll: poll))
                return { [unowned self] in self.polls[index].stopped = true }
            },
            runOnce: { [unowned self] delay, work in self.onceTimers.append((self.now + delay, work)) },
            observeWindowServer: { [unowned self] types, handler in
                self.windowServerTypes = types
                self.windowServerHandler = handler
                return self.takesWindowServerEvents
            },
            lacksScreenRecording: { [unowned self] in self.lacksScreenRecording },
            requestScreenRecording: { [unowned self] in self.screenRecordingRequests += 1 },
            startRecorder: { [unowned self] in self.recorderStarts += 1 },
            stopRecorder: { [unowned self] in self.recorderStops += 1 },
            textMetrics: text.metrics)
    }

    /// What earlier runs kept, as `keptStrips`, `keptMagnification` and `keptLooks` hold it, each load noted and
    /// answered at once, and every save noted.
    private var kept: KeptStore {
        KeptStore(
            loadStrips: { [unowned self] in
                self.loads.append(.strips)
                $0(self.keptStrips)
            },
            saveStrip: { [unowned self] in self.savedStrips.append(($0, $1)) },
            loadMagnification: { [unowned self] in
                self.loads.append(.magnification)
                $0(self.keptMagnification)
            },
            saveMagnification: { [unowned self] in self.savedMagnification.append($0) },
            loadLooks: { [unowned self] in
                self.loads.append(.looks)
                $0(self.keptLooks)
            },
            saveLooks: { [unowned self] in self.savedLooks.append(($0, $1)) })
    }

    /// The host's bar source as `fakeSource` makes it, read through Accessibility that answers nothing: no bar found,
    /// and Mission Control never shown to a poll.
    private var source: BarSource {
        host.fakeSource(tunedBy: defaults)
    }

    /// An Accessibility element of the process `pid`, which nothing a test drives messages: no process has the fakes'
    /// pids, and the timeout only bounds a stray call.
    static func element(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.01)
        return element
    }
}

extension SpacesBarHost {

    /// The host's bar source as the fakes make it: read through Accessibility that answers nothing, its geometry tuned
    /// by `defaults`, the standard ones unless given, which only its answers read, and failing the test that asks one
    /// not yet measured.
    func fakeSource(tunedBy defaults: UserDefaults = .standard) -> BarSource {
        switch self {
        case .dock: return .dock(through: SilentAccessibility())
        case .windowManager:
            return .windowManager(tunedBy: defaults, through: SilentAccessibility()) {
                XCTFail("WindowManager's \($0) is not yet measured: step \($1) films it")
            }
        }
    }
}

/// Accessibility that answers nothing, as an app showing nothing: no element has children, a title, an identifier or
/// a frame, so no host's finding finds a bar, and nothing reaches the system's Accessibility.
struct SilentAccessibility: AXClient {
    func element(ofProcess pid: pid_t) -> AXUIElement { FakeSystem.element(pid) }
    func children(of element: AXUIElement) -> [AXUIElement] { [] }
    func title(of element: AXUIElement) -> String? { nil }
    func identifier(of element: AXUIElement) -> String? { nil }
    func childCount(of element: AXUIElement) -> Int? { nil }
    func selectedChild(of list: AXUIElement) -> AXUIElement? { nil }
    func position(of element: AXUIElement) -> CGPoint? { nil }
    func frame(of element: AXUIElement) -> CGRect? { nil }
    func frames(of elements: [AXUIElement]) -> [CGRect]? { nil }
}

/// Reads nothing: hands back `reading`, which `begin` and `end` start afresh for their session and `answer` stamps,
/// as `SpacesBarReader` does.
final class FakeBarReader: BarReader {
    /// A request: whether it allowed a remeasure, and which bars' thumbnails it has followed, as the reader's queue
    /// would ask.
    struct Request {
        let remeasure: Bool
        let follows: (BarLayout) -> Bool
    }

    private(set) var reading = BarReading()
    private var session = 0
    /// This session's measurements so far.
    private var version = 0
    private(set) var begins: [ReadingQueue.Subject] = []
    private(set) var ends = 0
    private(set) var requests: [Request] = []
    private(set) var remeasuresSoon = 0
    /// How long each call for the latest reading would have waited.
    private(set) var waits: [TimeInterval] = []

    func begin(_ subject: ReadingQueue.Subject) {
        startSession()
        begins.append(subject)
    }

    func end() {
        startSession()
        ends += 1
    }

    private func startSession() {
        session += 1
        version = 0
        reading = BarReading(session: session)
    }

    /// The host answering a reading asked for and taken at `time`, `latency` later, as `SpacesBarReader` stamps it: in
    /// this session, the first bar's frame `barFrame` now, the bars `layouts` as last measured, a new version of them
    /// when `measured` now, and each bar's selected thumbnail.
    func answer(
        layouts: [BarLayout], barFrame: CGRect?, selected: [Int?], at time: TimeInterval, latency: TimeInterval = 0,
        measured: Bool, mismatch: String? = nil
    ) {
        if measured { version += 1 }
        reading = BarReading(
            session: session, time: time, answered: time + latency, requested: time, layouts: layouts,
            layoutsVersion: version, barFrame: barFrame, mismatch: mismatch, selected: selected)
    }

    func latest(waitingUpTo timeout: TimeInterval) -> BarReading {
        waits.append(timeout)
        return reading
    }

    func request(remeasure: Bool, follows: @escaping (BarLayout) -> Bool) {
        requests.append(Request(remeasure: remeasure, follows: follows))
    }

    func remeasureSoon() {
        remeasuresSoon += 1
    }
}

/// A clock a second further on each time it is read, from 1; safe from any thread, as a reading queue reads it on its
/// own.
final class TickingClock {
    private let lock = NSLock()
    private var last: TimeInterval = 0

    /// The time it last read, without moving it on.
    var time: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return last
    }

    func now() -> TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        last += 1
        return last
    }
}

/// Draws nothing: records what it was asked to draw, and shows from `prepare` or `render` with labels until `close`,
/// a `hide` leaving it showing, empty, as the overlay's windows stay in. A `hide` took labels off where the last render
/// before it drew some.
final class FakeLabelDrawing: LabelDrawing {
    /// A call that changes where the labels show, in the order made.
    enum Call: Equatable {
        case hide
        case everyDesktop(Bool)
    }

    struct Render {
        let labels: [MissionControlLabel]
        let retraction: CGFloat
        let slide: TimedSlide?
        let redrawing: Bool
        /// The screens a hidden motion keeps empty, their windows kept in.
        let held: [CGRect]
    }

    private(set) var renders: [Render] = []
    var windowIDs: [CGWindowID] = [7001, 7002]
    private(set) var prepared: [[CGRect]] = []
    private(set) var hides = 0
    private(set) var closes = 0
    private(set) var everyDesktop: [Bool] = []
    private(set) var calls: [Call] = []
    private(set) var isShowing = false
    private var showsLabels = false

    var debugState: String { "" }

    func render(
        _ labels: [MissionControlLabel], retraction: CGFloat, slide: TimedSlide?, redrawing: Bool, held: [CGRect]
    ) {
        renders.append(Render(labels: labels, retraction: retraction, slide: slide, redrawing: redrawing, held: held))
        if !labels.isEmpty || !held.isEmpty { isShowing = true }
        showsLabels = !labels.isEmpty
    }

    func prepare(screens: [CGRect]) {
        prepared.append(screens)
        if !screens.isEmpty { isShowing = true }
    }

    func hide() -> Bool {
        hides += 1
        calls.append(.hide)
        defer { showsLabels = false }
        return showsLabels
    }

    func close() {
        closes += 1
        isShowing = false
        showsLabels = false
    }

    func showOnEveryDesktop(_ every: Bool) {
        everyDesktop.append(every)
        calls.append(.everyDesktop(every))
    }

    func layerState(for screen: CGRect) -> String { "" }

    func drawnLabels(at time: TimeInterval) -> [DrawnLabel] { [] }
}

/// A trackpad the test moves by setting its state and calling its callbacks.
final class FakeSwipeSource: SwipeSource {
    var state = SwipeState.idle
    var gesture = 0
    var gestureStart: CGFloat = 1
    var gestureBeganAt: TimeInterval = 0
    var isGestureActive = false
    var reportedAt: TimeInterval?
    var pressedAt: CGPoint?
    var onSwipe: (() -> Void)?
    var onClick: ((CGPoint) -> Void)?
    var onDrop: ((CGPoint) -> Void)?
    var currentRetraction: () -> CGFloat = { 1 }
    private(set) var starts = 0
    private(set) var stops = 0

    func start() {
        starts += 1
    }

    /// Settles, as `MissionControlSwipeTracker` does once its tap is gone.
    func stop() {
        stops += 1
        settle()
    }

    func settle() {
        state = .idle
        isGestureActive = false
    }

    /// The fingers down at `time`, as `MissionControlSwipeTracker` begins a swipe: begun with Mission Control open, it
    /// leaves the bar until it is seen to move it.
    func fingersDown(at time: TimeInterval) {
        gesture += 1
        gestureStart = currentRetraction()
        gestureBeganAt = time
        isGestureActive = true
        if gestureStart < 0.5, !state.movesBar { state = .leavingBar(liftedAt: nil) }
    }

    /// The button going down at `point`, in Accessibility's coordinates.
    func press(at point: CGPoint) {
        pressedAt = point
    }

    /// The button let go at `point`: a click where it went down, a drop once it moved further, the press kept until
    /// either has been handed on, as `MissionControlSwipeTracker` hands them on.
    func release(at point: CGPoint) {
        if let pressed = pressedAt {
            if hypot(point.x - pressed.x, point.y - pressed.y) <= MissionControlSwipeTracker.clickSlop {
                onClick?(point)
            } else {
                onDrop?(point)
            }
        }
        pressedAt = nil
    }
}

/// A display whose frames come when the test calls `frame(target:duration:)`, and only while running.
final class FakeFrameClock: FrameTicking {
    var onFrame: (() -> Void)?
    private(set) var targetTime: TimeInterval?
    private(set) var frameDuration: TimeInterval = 1.0 / 60
    private(set) var isRunning = false

    /// A frame reaching the screen at `target`, through the tracker's own frame callback: lasting `duration`, or, as
    /// the display link keeps it when it measures none, as long as the last.
    func frame(target: TimeInterval, duration: TimeInterval? = nil) {
        guard isRunning else { return }
        targetTime = target
        if let duration { frameDuration = duration }
        onFrame?()
    }

    func start() {
        isRunning = true
    }

    func stop() {
        isRunning = false
        targetTime = nil
    }
}

/// Mission Control's captions as the test delivers them, each frame stamped with the fake system's time, while
/// streaming: from `start` until `stop`, as `MissionControlCaptionWatcher` streams them.
final class FakeCaptionWatcher: CaptionWatching {
    struct Start {
        let displayID: CGDirectDisplayID
        let screen: CGRect
        let band: CGRect
    }

    var onNote: ((String) -> Void)?
    var onChange: (() -> Void)?
    private(set) var starts: [Start] = []
    private(set) var stops = 0
    private(set) var isStreaming = false
    private var newest: CaptionFrame?
    /// The last frame's middles this stream, for frames that show no change.
    private var lastMiddles: [CGFloat]?
    private let now: () -> TimeInterval
    private let main: FakeQueue

    /// A watcher stamping frames with `now`, which hands its changes to the main thread through `main`.
    init(now: @escaping () -> TimeInterval, main: FakeQueue) {
        self.now = now
        self.main = main
    }

    var isLive: Bool { newest != nil }

    /// A frame showing captions at `middles`, shown now: delivered, and, when they moved, a change handed to the main
    /// thread, as the watcher's stream does.
    func deliver(_ middles: [CGFloat]) {
        guard isStreaming else { return }
        let changed = middles != lastMiddles
        lastMiddles = middles
        newest = (middles, now())
        if changed { main.run { [weak self] in self?.onChange?() } }
    }

    /// A frame in which nothing changed on screen, shown now: the last middles delivered again, with no change.
    func deliverIdle() {
        guard isStreaming, let lastMiddles else { return }
        newest = (lastMiddles, now())
    }

    /// Starts streaming, unless streaming already.
    func start(displayID: CGDirectDisplayID, screen: CGRect, band: CGRect) {
        guard !isStreaming else { return }
        isStreaming = true
        lastMiddles = nil
        starts.append(Start(displayID: displayID, screen: screen, band: band))
    }

    func stop() {
        stops += 1
        isStreaming = false
        newest = nil
    }

    func frame(after last: TimeInterval, expecting expected: TimeInterval, waitingUpTo wait: TimeInterval)
        -> CaptionFrame? {
        guard let newest, newest.shown > last else { return nil }
        return newest
    }
}

/// What a capture finds, made up: looks and strips of plain images, measured as given, each strip remembered, so a
/// trace can tell which it is drawn from.
enum FakeCaptures {

    private(set) static var strips: [CaptionStrip] = []

    /// The strip made here whose image is `image`.
    static func strip(of image: CGImage) -> CaptionStrip? {
        strips.first { $0.image === image }
    }

    /// Fails the test unless `look`, handed back for `caption`, takes in the caption's centre, as a capture's would.
    static func checkLook(_ look: NativeCaptionLook, for caption: CaptionToMatch) {
        for variant in [look.plain, look.current].compactMap({ $0 }) {
            let top = caption.barTop + variant.top
            guard top <= caption.centre.y, caption.centre.y <= top + variant.frame.height else {
                return XCTFail("A look \(variant.top) down doesn't take in \(caption.key)'s caption at "
                               + "\(caption.centre.y): give it the top its screen's captions have")
            }
        }
    }

    /// Fails the test unless `strip`, handed back for the hovered, magnified `caption` on `screen`, takes in that
    /// caption's centre. The others, beside it or further, sit higher, under thumbnails less tall.
    static func checkStrip(_ strip: CaptionStrip, for caption: CaptionToMatch, on screen: CGRect) {
        checkTakesIn(caption, top: screen.minY + strip.top, height: strip.height, what: "A strip \(strip.top) down")
    }

    /// Fails the test unless a strip with `seen`'s baseline, which a capture's strip has 19pt down its 30pt, would
    /// take in the hovered `caption` on `screen`.
    static func checkSighting(_ seen: CaptionSighting, for caption: CaptionToMatch, on screen: CGRect) {
        checkTakesIn(caption, top: screen.minY + seen.baseline - 19, height: 30,
                     what: "A sighting of a baseline \(seen.baseline) down")
    }

    private static func checkTakesIn(_ caption: CaptionToMatch, top: CGFloat, height: CGFloat, what: String) {
        guard top <= caption.centre.y, caption.centre.y <= top + height else {
            return XCTFail("\(what) doesn't take in the hovered caption at \(caption.centre.y): give it the top its "
                           + "screen's captions have")
        }
    }

    /// A plain image `width` by `height` pixels.
    static func image(width: Int = 1, height: Int = 1) -> CGImage? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage()
    }

    /// A caption's look: `width` across plain, `pillWidth` in the current space's pill, `top` below the bar's top.
    static func look(width: CGFloat = 86, pillWidth: CGFloat = 94, top: CGFloat = 7.5) -> NativeCaptionLook? {
        guard let image = image() else { return nil }
        let variant = { (width: CGFloat) in
            NativeCaptionLook.Variant(
                frame: CGRect(x: -width / 2, y: -12.5, width: width, height: 25), top: top, image: image,
                baseline: 17.5)
        }
        var look = NativeCaptionLook(plain: variant(width), current: variant(pillWidth), wasCurrent: false, summary: "")
        look.textColor = CGColor(srgbRed: 0.96, green: 0.96, blue: 0.99, alpha: 1)
        look.barColor = CGColor(srgbRed: 0.11, green: 0.08, blue: 0.57, alpha: 1)
        return look
    }

    /// A magnifying bar's caption strip across `screen`, `top` below its top, else about the magnified caption, as
    /// `DockBar.stripTop(on:)` has it, captured over `background`, its text `color`.
    static func strip(
        top: CGFloat? = nil, background: String, on screen: ScreenInfo = FakeSystem.screen,
        color: CGColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    ) -> CaptionStrip? {
        let top = top ?? DockBar.stripTop(on: screen)
        guard let image = image(width: Int(screen.frame.width * screen.scale), height: Int(30 * screen.scale))
        else { return nil }
        let strip = CaptionStrip(
            image: image, scale: screen.scale, top: top, baseline: 19, lineOffset: 0.5,
            text: CaptionStrip.TextStyle(fontSize: 12, color: color), background: background)
        strips.append(strip)
        return strip
    }
}

/// A watch on the host's main thread, whose CPU time `FakeSystem.mainThreadBursts` scripts: sampled every period of
/// its rule from when it started up to the fake's time, as each `take` asks, through the rule's own detector, until
/// the rule fires or its cap passes, as the live watch samples it on a thread of its own.
final class FakeCloseStartWatch: CloseStartWatching {
    let rule: CloseStartRule
    private unowned let system: FakeSystem
    private var detector: CloseStartDetector?
    private var started: TimeInterval = 0
    private var deadline: TimeInterval = 0
    private var samples = 0

    init(rule: CloseStartRule, system: FakeSystem) {
        self.rule = rule
        self.system = system
    }

    func start(watching pid: pid_t, from time: TimeInterval) -> Bool {
        guard system.mainThreadBursts != nil else { return false }
        detector = CloseStartDetector(rule: rule)
        started = system.now
        deadline = time + rule.cap
        samples = 0
        return true
    }

    func take() -> [CloseStartEvent] {
        guard var watching = detector, let bursts = system.mainThreadBursts else { return [] }
        var seen: [CloseStartEvent] = []
        while true {
            let time = started + Double(samples) * rule.period
            guard time <= system.now + 1e-9 else { break }
            guard time < deadline else {
                detector = nil
                return seen + watching.finish()
            }
            samples += 1
            seen += watching.feed(at: time, cpu: Self.cpu(of: bursts, at: time))
            if watching.fired != nil {
                detector = nil
                return seen
            }
        }
        detector = watching
        return seen
    }

    func stop() {
        detector = nil
    }

    /// The CPU time `bursts` have used by `time`, each using its own flat out from its start: a burst starting at a
    /// sample's very time is first seen at the next, whichever way the sums round.
    static func cpu(of bursts: [(start: TimeInterval, cpu: TimeInterval)], at time: TimeInterval) -> TimeInterval {
        bursts.reduce(0) { used, burst in
            let since = time - burst.start
            return used + (since < 1e-9 ? 0 : min(since, burst.cpu))
        }
    }
}

/// Text measured with fixed metrics, invented, so a revision of macOS's fonts moves nothing a test checks: a label
/// as tall as the system's 13pt semibold measured when the traces were first recorded, and ink half as wide a
/// character as its text is tall, its middle a 56th of the size right of its advance's. Names drawn are plain images,
/// each remembered with the style it was drawn in.
final class FakeText {
    static let labelHeight: CGFloat = 20

    private var drawn: [(image: CGImage, text: String, style: CaptionStrip.TextStyle)] = []

    var metrics: TextMetrics {
        TextMetrics(labelHeight: Self.labelHeight, ink: Self.ink(of:size:)) { [unowned self] in
            self.name($0, $1, $2)
        }
    }

    /// The text a name drawn here was drawn from, and in what style.
    func name(of image: CGImage) -> (text: String, style: CaptionStrip.TextStyle)? {
        drawn.first { $0.image === image }.map { ($0.text, $0.style) }
    }

    static func ink(of text: String, size: CGFloat) -> StripNames.Ink {
        StripNames.Ink(width: CGFloat(text.count) * size / 2, offset: size / 56)
    }

    private func name(_ text: String, _ style: CaptionStrip.TextStyle, _ scale: CGFloat) -> NameImage? {
        let inkWidth = Self.ink(of: text, size: style.fontSize).width
        let size = CGSize(width: ((inkWidth + 2) * scale).rounded(.up) / scale,
                          height: ((style.fontSize * 1.25 + 2) * scale).rounded(.up) / scale)
        guard let image = FakeCaptures.image(width: Int(size.width * scale), height: Int(size.height * scale))
        else { return nil }
        drawn.append((image, text, style))
        return NameImage(image: image, size: size, inkWidth: inkWidth, inkMidX: 1 + inkWidth / 2,
                         baseline: size.height - 1 - style.fontSize / 4)
    }
}

/// A test of the tracker on fakes, on the Dock but for its motion, answered as each test has it: a tracker, the
/// frames it is drawn on, the reader answering each with the bars given, and the pointer, all as the test drives them,
/// with the debug recording on.
class MotionOnFakesTestCase: XCTestCase {

    private var throwaway: ThrowawayDefaults!
    private var defaults: UserDefaults!
    var system: FakeSystem!
    let overlay = FakeLabelDrawing()
    let swipe = FakeSwipeSource()
    let reader = FakeBarReader()
    let clock = FakeFrameClock()

    override func setUp() {
        super.setUp()
        throwaway = ThrowawayDefaults(prefix: "\(type(of: self))")
        defaults = throwaway.defaults
        defaults.set(true, forKey: MissionControlLabelStyle.namesShownKey)
        system = FakeSystem(defaults: defaults)
        system.isRecording = true
    }

    override func tearDown() {
        throwaway.discard()
        super.tearDown()
    }

    /// Whether the debug recording noted `text`.
    func noted(_ text: String) -> Bool {
        system.notes.contains { $0.text == text }
    }

    /// A tracker on the Dock, its motion as `adjust` leaves it.
    func makeLabels(_ adjust: (inout BarMotion) -> Void) -> MissionControlLabels {
        var environment = system.environment()
        adjust(&environment.source.motion)
        return MissionControlLabels(
            environment: environment, overlay: overlay, swipe: swipe, reader: reader, clock: clock)
    }

    /// `bar` showing spaces 1 on, `retraction` of the way off its screen.
    func layout(_ bar: DockBar, retraction: CGFloat = 0) throws -> BarLayout {
        try bar.layout(
            spaces: (1...bar.count).map(String.init), retraction: retraction, labelsUnnamed: true, storedNames: [:])
    }

    /// A frame, the reader answering with `bars`, the first thumbnail of each selected, or with no bar; a new
    /// measurement of them if `measured`.
    func frame(showing bars: [BarLayout], measured: Bool = false) {
        system.now += clock.frameDuration
        reader.answer(layouts: bars, barFrame: bars.first?.frame, selected: bars.map { _ in 0 }, at: system.now,
                      measured: measured)
        clock.frame(target: system.now + clock.frameDuration)
    }

    /// Mission Control opened onto `bar`, at rest for long enough that the labels have settled on it.
    func open(
        _ labels: MissionControlLabels, onto bar: BarLayout, file: StaticString = #filePath, line: UInt = #line
    ) {
        labels.missionControlBegan(at: system.now)
        frame(showing: [bar], measured: true)
        for _ in 0..<20 { frame(showing: [bar]) }
        XCTAssertEqual(overlay.renders.last?.retraction, 0, file: file, line: line)
    }

    /// The pointer at `point`, in Accessibility's coordinates.
    func movePointer(to point: CGPoint) {
        system.mouseLocation = NSPoint(x: point.x, y: (system.screens.first?.frame.maxY ?? 0) - point.y)
    }

    /// Where the labels drawn last sit.
    var drawnCentres: [CGPoint]? {
        overlay.renders.last?.labels.map(\.centre)
    }
}

extension Disposition {
    /// The same answer, a replay's timing as `transform` makes it, for a test to change a host's.
    func map<Other>(_ transform: (Timing) -> Other) -> Disposition<Other> {
        switch self {
        case .replay(let timing): return .replay(transform(timing))
        case .follow(let why): return .follow(why)
        case .hide(let span, let why): return .hide(for: span, why)
        }
    }
}
