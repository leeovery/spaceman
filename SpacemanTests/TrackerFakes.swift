//
//  TrackerFakes.swift
//  SpacemanTests
//
//  The Mission Control labels' tracker's world and collaborators as a test drives them: nothing reaches the system,
//  nothing runs until the test says, and each records what the tracker asked of it.
//

import AppKit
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

/// The system as a tracker test has it: one screen, the Dock running, Accessibility granted, nothing named or kept,
/// the debug recording off, and the main and background queues and the window server's events driven by the test.
final class FakeSystem {
    static let dockPID: pid_t = 4242
    static let screen = ScreenInfo(
        frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), displayID: 1, uuid: "FAKE-SCREEN", scale: 2)

    struct Note: Equatable {
        let text: String
        let time: TimeInterval
    }

    struct LookCapture {
        let jobs: [MissionControlLabels.LookJob]
        let backgrounds: [String: String]
        let done: (CaptionLooks.Result, [MissionControlLabels.LookReport]) -> Void

        /// Hands the tracker what each job's screen brought back, nil where its capture failed, put together as a
        /// capture puts it together.
        func finish(with captured: [MissionControlCaptionLook.Captured?]) {
            let (result, reports) = MissionControlLabels.lookResult(
                of: jobs, captured: captured, backgrounds: backgrounds)
            done(result, reports)
        }
    }

    struct StripCapture {
        let displayID: CGDirectDisplayID
        let screen: CGRect
        let hovered: CaptionToMatch
        let background: String
        let done: (MissionControlCaptionLook.StripShot?) -> Void
    }

    var now: TimeInterval = 1000
    var mouseLocation = NSPoint(x: 1280, y: 720)
    var screens = [screen]
    var currentSpaceIDs: Set<String> = []
    var spaceOrder: [String: [String]] = [:]
    var labelStyle = MissionControlLabelStyle.spaceColors
    var storedNames: [String: SpaceNameInfo] = [:]
    var backgrounds: [String: String] = [:]
    var windows: [ListedWindow]? = []
    var isRecording = false
    var isDebuggingLooks = false
    /// Whether the window server takes the Mission Control events the labels listen for.
    var takesWindowServerEvents = true
    /// Whether the Dock shows Mission Control, as a poll finds it.
    var dockShowsMissionControl = false
    var textMetrics = TextMetrics.system
    var needsScreenRecording = false
    let main = FakeQueue()
    let background = FakeQueue()

    private(set) var trustAsked = 0
    private(set) var appsAsked: [String] = []
    private(set) var notes: [Note] = []
    private(set) var drawn: [(labels: [DrawnLabel], time: TimeInterval)] = []
    private(set) var lookCaptures: [LookCapture] = []
    private(set) var stripCaptures: [StripCapture] = []
    private(set) var watchers: [FakeCaptionWatcher] = []
    private(set) var savedMagnification: [[String: BarMagnification.Learned]] = []
    private(set) var savedStrips: [(strip: CaptionStrip, key: String)] = []
    private(set) var savedLooks: [(looks: CaptionLooks.ScreenLooks, file: String)] = []
    private(set) var reorders = 0
    private(set) var backgroundReads = 0
    /// Each poll scheduled, by its interval, and whether it has been stopped. Never run: a poll messages the Dock's
    /// element through Accessibility.
    private(set) var polls: [(interval: TimeInterval, stopped: Bool)] = []
    private(set) var windowServerHandler: WindowServerEvents.Handler?
    private(set) var screenRecordingRequests = 0
    private(set) var recorderStarts = 0
    private(set) var recorderStops = 0
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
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
                guard bundleID == "com.apple.dock" else { return nil }
                // No process has this pid, and nothing a test drives messages it: the timeout only bounds a stray call.
                let element = AXUIElementCreateApplication(Self.dockPID)
                AXUIElementSetMessagingTimeout(element, 0.01)
                return (Self.dockPID, element)
            },
            screens: { [unowned self] in self.screens },
            currentSpaceIDs: { [unowned self] in self.currentSpaceIDs },
            spaceOrder: { [unowned self] uuid in uuid.flatMap { self.spaceOrder[$0] } ?? [] },
            displaysShareSpaces: { false },
            spacesBarIsInDock: true,
            defaults: defaults,
            labelStyle: { [unowned self] in self.labelStyle },
            storedNames: { [unowned self] in self.storedNames },
            backgrounds: { [unowned self] in
                self.backgroundReads += 1
                return self.backgrounds
            },
            captureLooks: { [unowned self] jobs, backgrounds, done in
                self.lookCaptures.append(LookCapture(jobs: jobs, backgrounds: backgrounds, done: done))
            },
            captureStrip: { [unowned self] displayID, screen, hovered, background, done in
                self.stripCaptures.append(StripCapture(
                    displayID: displayID, screen: screen, hovered: hovered, background: background, done: done))
            },
            makeCaptionWatcher: { [unowned self] in
                let watcher = FakeCaptionWatcher(now: { [unowned self] in self.now }, main: self.main)
                self.watchers.append(watcher)
                return watcher
            },
            saveMagnification: { [unowned self] in self.savedMagnification.append($0) },
            saveStrip: { [unowned self] in self.savedStrips.append(($0, $1)) },
            saveLooks: { [unowned self] in self.savedLooks.append(($0, $1)) },
            spacesReordered: { [unowned self] in self.reorders += 1 },
            isRecording: { [unowned self] in self.isRecording },
            note: { [unowned self] in self.notes.append(Note(text: $0, time: $1)) },
            noteDrawn: { [unowned self] in self.drawn.append(($0, $1)) },
            windowsOnScreen: { [unowned self] in self.windows },
            isDebuggingLooks: { [unowned self] in self.isDebuggingLooks },
            onMain: { [unowned self] in self.main.run($0) },
            offMain: { [unowned self] in self.background.run($0) },
            schedulePoll: { [unowned self] interval, _ in
                let index = self.polls.count
                self.polls.append((interval, false))
                return { [unowned self] in self.polls[index].stopped = true }
            },
            observeWindowServer: { [unowned self] handler in
                self.windowServerHandler = handler
                return self.takesWindowServerEvents
            },
            needsScreenRecording: { [unowned self] in self.needsScreenRecording },
            requestScreenRecording: { [unowned self] in self.screenRecordingRequests += 1 },
            startRecorder: { [unowned self] in self.recorderStarts += 1 },
            stopRecorder: { [unowned self] in self.recorderStops += 1 },
            showsMissionControl: { [unowned self] _ in self.dockShowsMissionControl },
            textMetrics: textMetrics)
    }
}

/// Reads nothing: hands back `reading`, which `begin` and `end` start afresh for their session and `answer` stamps,
/// as `DockReader` does.
final class FakeBarReader: BarReader {
    struct Begin {
        let dockPID: pid_t
        let screens: [ScreenInfo]
        let labelsUnnamed: Bool
    }

    struct Request {
        let remeasure: Bool
        let magnification: BarMagnification
    }

    private(set) var reading = BarReading()
    private var session = 0
    /// This session's measurements so far.
    private var version = 0
    private(set) var begins: [Begin] = []
    private(set) var ends = 0
    private(set) var requests: [Request] = []
    private(set) var remeasuresSoon = 0
    /// How long each call for the latest reading would have waited.
    private(set) var waits: [TimeInterval] = []

    func begin(dockPID: pid_t, screens: [ScreenInfo], labelsUnnamed: Bool) {
        startSession()
        begins.append(Begin(dockPID: dockPID, screens: screens, labelsUnnamed: labelsUnnamed))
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

    /// The Dock answering a reading asked for and taken at `time`, `latency` later, as `DockReader` stamps it: in this
    /// session, the first bar's frame `barFrame` now, the bars `layouts` as last measured, a new version of them when
    /// `measured` now, and each bar's selected thumbnail.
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

    func request(remeasure: Bool, magnification: BarMagnification) {
        requests.append(Request(remeasure: remeasure, magnification: magnification))
    }

    func remeasureSoon() {
        remeasuresSoon += 1
    }
}

/// Draws nothing: records what it was asked to draw, and shows from `prepare` or `render` with labels until `hide`
/// or `close`, as the overlay's windows do.
final class FakeLabelDrawing: LabelDrawing {
    struct Render {
        let labels: [MissionControlLabel]
        let retraction: CGFloat
        let slide: TimedSlide?
        let redrawing: Bool
    }

    private(set) var renders: [Render] = []
    private(set) var prepared: [[CGRect]] = []
    private(set) var hides = 0
    private(set) var closes = 0
    private(set) var everyDesktop: [Bool] = []
    private(set) var isShowing = false

    var debugState: String { "" }

    func render(_ labels: [MissionControlLabel], retraction: CGFloat, slide: TimedSlide?, redrawing: Bool) {
        renders.append(Render(labels: labels, retraction: retraction, slide: slide, redrawing: redrawing))
        if !labels.isEmpty { isShowing = true }
    }

    func prepare(screens: [CGRect]) {
        prepared.append(screens)
        if !screens.isEmpty { isShowing = true }
    }

    func hide() {
        hides += 1
        isShowing = false
    }

    func close() {
        closes += 1
        isShowing = false
    }

    func showOnEveryDesktop(_ every: Bool) {
        everyDesktop.append(every)
    }

    func layerState(for screen: CGRect) -> String { "" }

    func drawnLabels(at time: TimeInterval) -> [DrawnLabel] { [] }
}

/// A trackpad the test moves by setting its state and calling its callbacks.
final class FakeSwipeSource: SwipeSource {
    var state = SwipeState.idle
    var gesture = 0
    var gestureStart: CGFloat = 1
    var isGestureActive = false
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

/// What a capture finds, made up: looks and strips of plain images, measured as given.
enum FakeCaptures {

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

    /// A magnifying bar's caption strip across the fake screen, `top` below its top, captured over `background`.
    static func strip(top: CGFloat = 112, background: String) -> CaptionStrip? {
        let screen = FakeSystem.screen
        guard let image = image(width: Int(screen.frame.width * screen.scale), height: Int(30 * screen.scale))
        else { return nil }
        return CaptionStrip(
            image: image, scale: screen.scale, top: top, baseline: 19, lineOffset: 0.5,
            text: CaptionStrip.TextStyle(fontSize: 12, color: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)),
            background: background)
    }
}

/// A Spaces Bar on the fake system's 2560x1440pt screen as the Dock lays it out on macOS 26: a 40pt row of names
/// 92pt apart in the middle, or 146pt of thumbnails across the screen with the margins measured, magnified about the
/// hovered one where there are 16, as measured.
struct DockBar: CustomStringConvertible {
    let count: Int
    let expanded: Bool
    /// How far right of the middle the thumbnails sit, as when the bar grew under a pointer off it.
    var dx: CGFloat = 0
    /// The thumbnail magnified under the pointer, by place, its neighbours shrunk.
    var magnified: Int?

    static let screen = FakeSystem.screen.frame
    static let namesHeight: CGFloat = 40
    static let thumbnailsHeight: CGFloat = 146
    static let namesPitch: CGFloat = 92
    static let nameSize = CGSize(width: 80, height: 24)
    static let nameTop: CGFloat = 8
    /// The thumbnails' gap for their width, and the margin at each end of a strip filling the screen.
    static let gapRatio: CGFloat = 25 / 127
    static let fullMargin: CGFloat = 77.5
    static let widestThumbnail: CGFloat = 135
    static let thumbnailTop: CGFloat = 34
    static let thumbnailHeight: CGFloat = 77
    static let magnifiedWidth: CGFloat = 164
    static let besideMagnifiedWidth: CGFloat = 104

    static func names(_ count: Int) -> DockBar {
        DockBar(count: count, expanded: false)
    }

    static func thumbnails(_ count: Int, dx: CGFloat = 0, magnified: Int? = nil) -> DockBar {
        DockBar(count: count, expanded: true, dx: dx, magnified: magnified)
    }

    var description: String {
        guard expanded else { return "names row of \(count)" }
        return "\(count) thumbnails" + (dx == 0 ? "" : String(format: " %.0f off the middle", dx))
            + (magnified.map { ", \($0 + 1) magnified" } ?? "")
    }

    var height: CGFloat { expanded ? Self.thumbnailsHeight : Self.namesHeight }

    /// The thumbnails' width, filling the screen, but no wider than they grow.
    var thumbnailWidth: CGFloat {
        let filling = (Self.screen.width - 2 * Self.fullMargin) / (CGFloat(count) + CGFloat(count - 1) * Self.gapRatio)
        return min(Self.widestThumbnail, filling.rounded())
    }

    var pitch: CGFloat { expanded ? (thumbnailWidth * (1 + Self.gapRatio)).rounded() : Self.namesPitch }

    /// The middle of the thumbnail or name at `place`.
    func middle(of place: Int) -> CGFloat {
        Self.screen.midX + dx + (CGFloat(place) - CGFloat(count - 1) / 2) * pitch
    }

    /// Each thumbnail's or name's frame, with the bar at rest.
    var frames: [CGRect] {
        (0..<count).map { place in
            guard expanded else {
                return CGRect(origin: CGPoint(x: middle(of: place) - Self.nameSize.width / 2, y: Self.nameTop),
                              size: Self.nameSize)
            }
            var width = thumbnailWidth
            if let magnified {
                if place == magnified { width = Self.magnifiedWidth }
                if abs(place - magnified) == 1 { width = Self.besideMagnifiedWidth }
            }
            return CGRect(x: middle(of: place) - width / 2, y: Self.thumbnailTop, width: width,
                          height: Self.thumbnailHeight)
        }
    }

    /// The button that adds a desktop, in the bar's top right corner.
    var addButton: CGRect {
        expanded ? CGRect(x: 2500, y: 50, width: 44, height: 44) : CGRect(x: 2520, y: 8, width: 24, height: 24)
    }

    /// The bar as the Dock reader measures it with the bar `retraction` of its height off the screen, showing the
    /// first of `spaces`, its captions matched as a session labelling unnamed spaces or not matches them.
    func layout(
        spaces: [String], retraction: CGFloat = 0, labelsUnnamed: Bool, storedNames: [String: SpaceNameInfo]
    ) -> BarLayout {
        let lift = retraction * height
        let element = AXUIElementCreateApplication(getpid())
        let found: [AX.Button] = frames.enumerated().map { place, frame in
            (element, frame.offsetBy(dx: 0, dy: -lift), "Desktop \(place + 1)")
        }
        let shown = Array(spaces.prefix(count))
        return BarLayout(
            bar: nil, firstButton: nil,
            frame: CGRect(x: Self.screen.minX, y: Self.screen.minY - lift, width: Self.screen.width, height: height),
            firstButtonX: found.first?.frame.minX, screen: Self.screen, displayID: FakeSystem.screen.displayID,
            captions: MissionControlLabels.dockCaptions(
                found, spaceIDs: shown, labelsUnnamed: labelsUnnamed, storedNames: storedNames,
                labelHeight: MissionControlLabelOverlay.labelHeight).captions,
            buttons: found.map { ($0.element, $0.title, $0.frame) }, spaceIDs: shown,
            lastButtonX: found.last?.frame.minX, addButton: addButton.offsetBy(dx: 0, dy: -lift))
    }
}
