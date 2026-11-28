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
            axPoint: { CGPoint(x: $0.x, y: Self.screen.frame.maxY - $0.y) },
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
                let watcher = FakeCaptionWatcher { [unowned self] in self.now }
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
            stopRecorder: { [unowned self] in self.recorderStops += 1 })
    }
}

/// Reads nothing: hands back `reading`, which `begin` and `end` start afresh for their session, as `DockReader` does.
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

    var reading = BarReading()
    private var session = 0
    private(set) var begins: [Begin] = []
    private(set) var ends = 0
    private(set) var requests: [Request] = []
    private(set) var remeasuresSoon = 0
    /// How long each call for the latest reading would have waited.
    private(set) var waits: [TimeInterval] = []

    func begin(dockPID: pid_t, screens: [ScreenInfo], labelsUnnamed: Bool) {
        session += 1
        reading = BarReading(session: session)
        begins.append(Begin(dockPID: dockPID, screens: screens, labelsUnnamed: labelsUnnamed))
    }

    func end() {
        session += 1
        reading = BarReading(session: session)
        ends += 1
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
}

/// A display whose frames come when the test calls `frame(target:duration:)`, and only while running.
final class FakeFrameClock: FrameTicking {
    var onFrame: (() -> Void)?
    private(set) var targetTime: TimeInterval?
    private(set) var frameDuration: TimeInterval = 1.0 / 60
    private(set) var isRunning = false

    /// A frame reaching the screen at `target`, lasting `duration`, through the tracker's own frame callback.
    func frame(target: TimeInterval, duration: TimeInterval = 1.0 / 60) {
        guard isRunning else { return }
        targetTime = target
        frameDuration = duration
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

/// Mission Control's captions as the test shows them, each frame stamped with the fake system's time.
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
    private var newest: CaptionFrame?
    private let now: () -> TimeInterval

    init(now: @escaping () -> TimeInterval) {
        self.now = now
    }

    var isLive: Bool { newest != nil }

    /// A frame showing captions at `middles`, shown now: handed on as a change, as the watcher's stream does.
    func show(_ middles: [CGFloat]) {
        newest = (middles, now())
        onChange?()
    }

    func start(displayID: CGDirectDisplayID, screen: CGRect, band: CGRect) {
        starts.append(Start(displayID: displayID, screen: screen, band: band))
    }

    func stop() {
        stops += 1
        newest = nil
    }

    func frame(after last: TimeInterval, expecting expected: TimeInterval, waitingUpTo wait: TimeInterval)
        -> CaptionFrame? {
        guard let newest, newest.shown > last else { return nil }
        return newest
    }
}
