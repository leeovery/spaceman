//
//  TrackerCollaborators.swift
//  Spaceman
//
//  What the Mission Control labels' tracker drives: the reader of the Spaces Bars, the labels' windows, the
//  trackpad's swipes, the display's frames, and the watchers of Mission Control's own captions and of its bar on
//  screen.
//

import AppKit

/// What a reader last learned of the Spaces Bars.
struct BarReading {
    var session = 0
    /// System uptime when read; 0 before the first reading of a session.
    var time: TimeInterval = 0
    /// When the host answered, which can be long after `time` while it is busy, as the Dock is while it
    /// animates Mission Control open.
    var answered: TimeInterval = 0
    /// When the reading was asked for, for the debug recorder.
    var requested: TimeInterval = 0
    var layouts: [BarLayout] = []
    /// Counts the session's measurements, so a new one can be noticed.
    var layoutsVersion = 0
    /// The first bar's frame now, or nil when the host has no bar.
    var barFrame: CGRect?
    var mismatch: String?
    /// Each bar's selected thumbnail's place: the host's current space, which has its pill.
    var selected: [Int?] = []
}

/// Reads the Spaces Bars off the main thread, for the tracker to take the latest reading each frame.
protocol BarReader: AnyObject {
    /// Starts a Mission Control session reading `subject`, forgetting the last one's readings.
    func begin(_ subject: ReadingQueue.Subject)
    func end()
    /// The latest reading, after waiting up to `timeout` for one under way to finish.
    func latest(waitingUpTo timeout: TimeInterval) -> BarReading
    /// Asks for a fresh reading unless one is already under way; never waits. `remeasure` allows the periodic full
    /// measurement. The thumbnails of the bars `follows` picks, asked on the reader's queue, are followed as they
    /// resize.
    func request(remeasure: Bool, follows: @escaping (BarLayout) -> Bool)
    /// Measures everything at the next reading, as after desktops are reordered.
    func remeasureSoon()
}

/// Draws the labels over Mission Control.
protocol LabelDrawing: AnyObject {
    var isShowing: Bool { get }
    var debugState: String { get }
    /// Whether every frame drawn has its windows redrawn, whatever is placed, not only while a motion runs.
    var nudgesEveryFrame: Bool { get set }
    /// The windows the labels are drawn in, by window ID.
    var windowIDs: [CGWindowID] { get }
    /// Draws `labels`, the windows of the `held` screens, which a hidden motion keeps empty, kept in and on top.
    func render(
        _ labels: [MissionControlLabel], retraction: CGFloat, slide: TimedSlide?, redrawing: Bool, held: [CGRect])
    func prepare(screens: [CGRect])
    /// Takes every label off the screens, the windows kept in: whether any was showing.
    @discardableResult
    func hide() -> Bool
    func close()
    func showOnEveryDesktop(_ every: Bool)
    func layerState(for screen: CGRect) -> String
    func drawnLabels(at time: TimeInterval) -> [DrawnLabel]
}

/// Where a trackpad swipe has the Spaces Bar.
enum SwipeState: Equatable {
    case idle
    /// Fingers down, with the Spaces Bar `retraction` of the way off its screen.
    case swiping(retraction: CGFloat)
    /// Fingers lifted at `time` (system uptime), as the trackpad sent it, with the bar at `retraction`, last moving in
    /// `direction`: 1 sliding off the screen, -1 sliding on, 0 still; at `velocity` bar heights per
    /// second, positive sliding off.
    case released(time: TimeInterval, retraction: CGFloat, direction: CGFloat, velocity: Double)
    /// A swipe begun with Mission Control open that moves no bar: one up, which never does, or one not yet moved far
    /// enough to tell its way, as WindowManager's Accessibility reports the bar closed about 60ms in whichever way it
    /// goes. Fingers down while `liftedAt` is nil, else lifted then (system uptime), as the trackpad sent it.
    case leavingBar(liftedAt: TimeInterval?)

    /// Whether the fingers move the bar, or have just let go of a swipe that did.
    var movesBar: Bool {
        switch self {
        case .swiping, .released: true
        case .idle, .leavingBar: false
        }
    }
}

/// Follows the trackpad's swipes that open and close Mission Control, and the clicks and drops in it.
protocol SwipeSource: AnyObject {
    var state: SwipeState { get }
    var gesture: Int { get }
    var gestureStart: CGFloat { get }
    /// When the current swipe began (system uptime), by its event's own time.
    var gestureBeganAt: TimeInterval { get }
    var isGestureActive: Bool { get }
    /// When the trackpad sent the swipe's latest report (system uptime), by the event's own time; nil where the event
    /// carries none, as a synthetic one may not.
    var reportedAt: TimeInterval? { get }
    var pressedAt: CGPoint? { get }
    var onSwipe: (() -> Void)? { get set }
    var onClick: ((CGPoint) -> Void)? { get set }
    var onDrop: ((CGPoint) -> Void)? { get set }
    var currentRetraction: () -> CGFloat { get set }
    func start()
    func stop()
    func settle()
}

/// Calls back once per display frame while running.
protocol FrameTicking: AnyObject {
    var targetTime: TimeInterval? { get }
    var frameDuration: TimeInterval { get }
    var onFrame: (() -> Void)? { get set }
    func start()
    func stop()
}

/// A frame of Mission Control's captions: their middles, in Accessibility's x, left to right, and when it was shown
/// (system uptime).
typealias CaptionFrame = (middles: [CGFloat], shown: TimeInterval)

/// Watches Mission Control's own captions across a strip of a screen while a thumbnail is dragged.
protocol CaptionWatching: AnyObject {
    var onNote: ((String) -> Void)? { get set }
    var onChange: (() -> Void)? { get set }
    var isLive: Bool { get }
    func start(displayID: CGDirectDisplayID, screen: CGRect, band: CGRect)
    func stop()
    func frame(after last: TimeInterval, expecting expected: TimeInterval, waitingUpTo wait: TimeInterval)
        -> CaptionFrame?
}

/// What the screen showed of the names row in one frame: its offset from rest in points, negative above it, nil where
/// the frame couldn't tell; when the frame was shown, and when it reached Spaceman (system uptime); and whether the
/// frame was idle, the screen unchanged, the offset the last frame's.
struct BarSighting: Equatable {
    let offset: CGFloat?
    let shown: TimeInterval
    let delivered: TimeInterval
    var idle = false
}

/// Watches where the host has really drawn its Spaces Bar's names row, frame by frame, off the main thread.
protocol BarWatching: AnyObject {
    /// Called on the main thread with each frame's sighting.
    var onSighting: ((BarSighting) -> Void)? { get set }
    /// Called on the main thread with what happened to the stream, for the debug recording.
    var onNote: ((String) -> Void)? { get set }
    /// Whether it is streaming, or starting to: started, not stopped, and no error since.
    var isWatching: Bool { get }
    /// Starts streaming the top of `screen`, in Accessibility's coordinates, from the display `displayID`, its names
    /// row's captions `captionXs` across from the screen's left edge, as `options` has it. Main thread.
    func start(displayID: CGDirectDisplayID, screen: CGRect, captionXs: [CGFloat], options: BarStreamOptions)
    /// Looks for the names row's captions at `captionXs` from the next frame on, the stream running on: the row's
    /// captions moved, as a desktop added or removed or an app entering or leaving full screen moves them. Main thread.
    func retarget(captionXs: [CGFloat])
    /// Hands `onSighting` the sightings sent and not yet handed on, oldest first, having waited up to `wait` for one
    /// shown at `expected` or later where none has come. Main thread.
    func handOnSightings(shownFrom expected: TimeInterval, waitingUpTo wait: TimeInterval)
    /// Main thread.
    func stop()
}

/// How a watcher streams the bar.
struct BarStreamOptions: Equatable {
    /// The windows left out of the stream, by window ID; nil leaves out the whole of Spaceman.
    var excludedWindows: [CGWindowID]?
    /// The most frames it sends a second.
    var frameRate: Int
}

/// The switches the watch on the bar is filmed by, set in the defaults and read as a session's watch starts, so its
/// variants can be filmed without a build: whether the labels' windows are redrawn every frame while it streams,
/// whether it leaves out only their windows rather than the whole app, and its stream's frame rate. All on, 60 a
/// second, unless set.
struct BarWatchSwitches: Equatable {
    static let nudgeAlwaysKey = "missionControlWatchNudgeAlways"
    static let excludeWindowsKey = "missionControlWatchExcludeWindows"
    static let frameRateKey = "missionControlWatchFrameRate"

    var nudgeAlways = true
    var excludeWindows = true
    var frameRate = 60

    init(nudgeAlways: Bool = true, excludeWindows: Bool = true, frameRate: Int = 60) {
        self.nudgeAlways = nudgeAlways
        self.excludeWindows = excludeWindows
        self.frameRate = frameRate
    }

    init(in defaults: UserDefaults) {
        nudgeAlways = defaults.object(forKey: Self.nudgeAlwaysKey) as? Bool ?? true
        excludeWindows = defaults.object(forKey: Self.excludeWindowsKey) as? Bool ?? true
        frameRate = (defaults.object(forKey: Self.frameRateKey) as? Int).flatMap { $0 > 0 ? $0 : nil } ?? 60
    }

    /// The switches as the debug recording notes them.
    var noted: String {
        "nudge always \(nudgeAlways ? "on" : "off"), exclude windows \(excludeWindows ? "on" : "off"), "
            + "\(frameRate) frames a second"
    }

    /// How the stream goes with these switches, the labels drawn in the windows `windowIDs`.
    func options(labelWindows windowIDs: [CGWindowID]) -> BarStreamOptions {
        BarStreamOptions(excludedWindows: excludeWindows ? windowIDs : nil, frameRate: frameRate)
    }
}

/// Where the fingers of the swipe under way have had the bar, as the trackpad reported it, for the moments the host's
/// bar trails them by on screen.
struct SwipeTrail {
    /// How long back the trail is kept: past any host's lag.
    static let span: TimeInterval = 0.25

    /// The swipe it follows.
    private(set) var gesture: Int?
    /// The bar's place before the first report kept.
    private var before: CGFloat = 1
    /// Each report kept: when it came (system uptime) and the bar's retraction then.
    private var reports: [(time: TimeInterval, retraction: CGFloat)] = []

    /// Notes where the fingers have the bar at `time` in `gesture`, started with the bar at `start`, while `state`
    /// has them down; a new gesture starts a new trail.
    mutating func note(_ state: SwipeState, of gesture: Int, startingAt start: CGFloat, at time: TimeInterval) {
        guard case .swiping(let retraction) = state else { return }
        if gesture != self.gesture {
            self.gesture = gesture
            before = start
            reports = []
        }
        reports.append((time, retraction))
        while let first = reports.first, time - first.time > Self.span {
            before = first.retraction
            reports.removeFirst()
        }
    }

    /// Where the fingers had the bar at `time` in `gesture`: between two reports, on the line between them; before the
    /// first kept, where the swipe started, or the last report dropped. Nil for another gesture, or from the latest
    /// report on, where the swipe's own latest place is the answer.
    func retraction(at time: TimeInterval, of gesture: Int) -> CGFloat? {
        guard gesture == self.gesture, let latest = reports.last, time < latest.time else { return nil }
        guard let next = reports.firstIndex(where: { $0.time > time }) else { return nil }
        guard next > 0 else { return before }
        let from = reports[next - 1], to = reports[next]
        let share = CGFloat((time - from.time) / (to.time - from.time))
        return from.retraction + (to.retraction - from.retraction) * share
    }
}
