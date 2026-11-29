//
//  MissionControlLabels.swift
//  Spaceman
//
//  Draws the user's space names over Mission Control's "Desktop 1", "Desktop 2"
//  captions.
//
//  Adapted from ActiveSpace (github.com/PerpetualBeta/ActiveSpace) with permission.
//  ActiveSpace itself credits MacSpaceLabeler (github.com/JohnSparham/MacSpaceLabeler)
//  for showing this approach on macOS 26.
//
//  On macOS 27+ the Spaces Bar lives in WindowManager (com.apple.WindowManager):
//
//      AXApplication "WindowManager"
//        AXGroup id=mc.display              one per display
//          AXGroup "Spaces Bar" id=mc.spaces
//            AXList id=mc.spaces.list
//              AXButton "Desktop 1" desc="exit to Desktop 1"   one per space
//
//  The Dock path is kept for macOS 26 and earlier. There the labels follow the Spaces Bar as it
//  slides: the trackpad's swipe progress while the fingers are down, then the Dock's own reports
//  of the bar's position. The Dock is read on a background queue, so drawing, once per display
//  frame, never waits on it, even when a busy Dock answers slowly.
//

import AppKit
import ApplicationServices
import os

final class MissionControlLabels {

    static let log = Logger(
        subsystem: Constants.AppInfo.bundleId, category: "missionControlLabels")

    /// Stops the poll while the labels are on; nil while they are off.
    private var stopPolling: (() -> Void)?
    private var apps: [String: (pid: pid_t, element: AXUIElement)] = [:]
    let environment: TrackerEnvironment
    let overlay: LabelDrawing
    let swipe: SwipeSource
    let reader: BarReader
    let clock: FrameTicking

    private var lastMismatch: String?
    private var lastOutcome: String?
    /// Whether the poll has the bars' labels drawn at rest.
    private var showingRestingLabels = false

    // Dock tracking: from when Mission Control appears until it is gone, the labels are drawn every
    // display frame, moved with the Spaces Bar.
    var isTracking = false
    private var trackingStarted: TimeInterval = 0
    /// The last session's bars, moved to rest, for a swipe that starts before the Dock reports
    /// the bar.
    var restingLayouts: [BarLayout] = []
    /// Each display's bar of names as the Dock last reported it, moved to rest: Mission Control opens on these,
    /// though a session may have ended with a bar grown into thumbnails.
    private var namesRows: [CGDirectDisplayID: BarLayout] = [:]
    /// The Dock reader's measurement last seen, to notice a new one.
    var layoutsVersion = 0
    /// The bar's retraction as last drawn.
    var retraction: CGFloat = 1
    /// The last swipe the Dock was seen to act on.
    var confirmedGesture: Int?
    /// A motion of the bar the Dock reports only the end of, being replayed: opening and closing from
    /// the keyboard, a hot corner or a click.
    var slide: TimedSlide?
    /// When the window server last said Mission Control was starting (system uptime).
    var missionControlBeganAt: TimeInterval?
    /// Whether the window server's Mission Control events reach Spaceman.
    var seesMissionControlBegin = false
    var registeredWindowServerEvents = false
    /// Whether the Dock has reported a bar this session.
    private var sawBar = false
    /// When the Dock reader's latest reading, and the one before it, were taken.
    private var latestReadingTime: TimeInterval = 0
    private var previousReadingTime: TimeInterval = 0
    var lastSwipeRecord: String?
    var lastPointerRecord: CGPoint?
    /// The layouts last drawn from the Dock, to notice the hover-expanded thumbnails sliding sideways.
    private var shownLayouts: [BarLayout] = []
    /// The first bar's thumbnails sliding sideways, which the Dock reports only the end of.
    var shift: (screen: CGRect, slide: TimedShift)?
    /// The bar of names growing into thumbnails, which the Dock reports only once it is well under way:
    /// replayed from the pointer entering the bar, `from` its names `to` the thumbnails' places.
    var grow: (screen: CGRect, reference: TimeInterval, from: BarLayout, to: BarLayout)?
    /// The pointer has entered a bar of names, and the Dock is about to grow it.
    var pendingGrow: (time: TimeInterval, bar: BarLayout)?
    /// Each display's thumbnails as the Dock last laid them out, moved to the middle of the screen, by
    /// display and number of thumbnails: where they go as the bar grows, or as a desktop comes or goes.
    var expandedLayoutsByCount: [BarKey.Layout: BarLayout] = [:]
    /// The expanded bars found to magnify the hovered thumbnail, whose other thumbnails have no caption.
    var magnification = BarMagnification()
    /// When the window server last said Mission Control was starting while it was already open, as it
    /// does as a desktop is added or removed.
    var spaceChangeBeganAt: TimeInterval?
    /// A click that adds or removes a desktop, which the window server's event then confirms.
    var pendingChange: (change: DesktopChange, time: TimeInterval)?
    /// A thumbnail being dragged to another place.
    var drag: ThumbnailDrag?
    /// Mission Control's own captions, watched while a thumbnail is dragged.
    var captionWatcher: CaptionWatching?
    /// When the last frame of them taken in was shown.
    var lastWatchedFrame: TimeInterval = 0
    /// For the debug recording: the space whose thumbnail was last dropped, and when it settled.
    var droppedSpace: (spaceID: String, time: TimeInterval)?
    /// For the debug recording: what was last noted of a drag's label.
    var lastDragTrace: String?
    /// Whether the labels have been kept to the desktop Mission Control opened on. macOS draws the
    /// windows of every desktop into the zoom to a desktop chosen by its thumbnail, at the click: a tap
    /// gives no warning, so they are kept to this one from when the bar is in.
    private var keptToThisDesktop = false
    /// Another desktop chosen by clicking its thumbnail, `from` where it zooms out to fill the screen.
    var zoom: (screen: CGRect, from: CGRect, reference: TimeInterval)?
    /// How far that desktop has zoomed over its screen, for this frame.
    var zoomCover: CGRect?
    /// A desktop added or removed: the labels move from where each space's thumbnail was, on the Dock's
    /// timing, to where the Dock puts it.
    var reflow: Reflow?
    /// The pointer's last place, in Accessibility coordinates, and when it moved there.
    private(set) var pointer: (time: TimeInterval, point: CGPoint)?
    /// How fast the pointer moves across the bars, noted each frame.
    private(set) var pointerPace = PointerPace()
    /// Each magnifying bar's hover as last drawn, for the label the hover just left.
    var hoverTrails: [BarKey.Hover: HoverTrail] = [:]
    /// When the window server last said Mission Control had finished closing (system uptime).
    var missionControlEndedAt: TimeInterval?

    // Native look: labels drawn to match the captions they cover, from a capture of the bar at rest.
    /// Looks by caption, kept across sessions so a label slides in matched from its first frame.
    var captionLooks = CaptionLooks()
    /// The bars as last seen at rest, and since when, so a capture waits for them to settle.
    var restingSignature: String?
    var restingSince: TimeInterval = 0
    /// The bars this session last captured, and whether a capture is under way.
    var capturedSignature: String?
    var isCapturing = false
    /// When a frame first found the bars moving, or not fully in, while a capture ran, if one did: screens shot
    /// after then may have caught them moving.
    var movedAt: TimeInterval?
    /// Captures this session by the bars' signature, so captures that never agree stop retrying.
    var captureAttempts: [String: Int] = [:]
    /// Magnifying bars' caption strips, which their labels are drawn from, whether a capture of one is under way, and
    /// one whose shot is back, waiting on the next reading to tell whether its thumbnail moved meanwhile.
    var captionStrips = CaptionStrips()
    var isCapturingStrip = false
    var shotStrip: ShotStrip?
    /// The names drawn over strips, rendered ahead of their thumbnails' hover, and the style each strip's names were
    /// last rendered in this session.
    var stripNames: StripNames
    var preparedStyles: [String: CaptionStrip.TextStyle] = [:]
    /// Counts frames that found the bars moving, or off their places, so a strip's capture can tell whether they
    /// moved while it ran; and since when they have been still. Thumbnails resizing don't count.
    var barMotionCount = 0
    var stillSince: TimeInterval?
    /// When followed thumbnails were last found resizing under the pointer.
    var thumbnailsResizedAt: TimeInterval?
    /// The style this session's labels are drawn in, fixed at its start so a session never mixes them.
    var labelStyle = MissionControlLabelStyle.spaceColors
    /// What each screen shows behind its bar, as `CaptionLooks.currentBackgrounds()` says, read while Mission
    /// Control is closed, and when.
    var closedBackgrounds: [String: String] = [:]
    private var closedBackgroundsReadAt: TimeInterval?
    var requestedCaptureAccess = false
    /// Each display's current space, whose caption Mission Control puts in a pill.
    var currentSpaceIDs: Set<String> = []
    /// While debugging, the last trace of where the labels went, to log only changes.
    var lastTrace: String?
    /// For the debug recording: which labels each bar last showed, to note only changes.
    var lastShownRecord: String?
    /// For the debug recording: what WindowManager and the Dock report of their Spaces Bars' buttons.
    lazy var windowManagerProbe = SpacesBarProbe(tag: "wm", findBars: SpacesBarHost.windowManager.bars(in:))
    lazy var dockProbe = SpacesBarProbe(tag: "dockbuttons", findBars: SpacesBarHost.dock.bars(in:))

    var isEnabled: Bool {
        environment.defaults.bool(forKey: MissionControlLabelStyle.namesShownKey)
    }

    /// How often to look for Mission Control while it is closed (default 50ms). A trackpad swipe
    /// is noticed at once without it; this catches the keyboard, hot corners and the Dock. Once
    /// Mission Control is open the labels follow the display's refresh instead.
    private var pollInterval: TimeInterval {
        let pollMs = environment.defaults.object(forKey: "missionControlPollMs") as? Int ?? 50
        return TimeInterval(max(16, pollMs)) / 1000
    }

    /// Re-measure the bars this often while the bar rests, for reorders and renames.
    static let measureInterval: TimeInterval = 0.5

    /// For this long after the fingers lift, the labels do not move back against the swipe while
    /// the Dock's reports, a few milliseconds behind the trackpad, catch up.
    static let handOffWindow: TimeInterval = 0.06

    /// How long after the fingers lift to keep waiting for the Dock to report the bar.
    private static let releaseGrace: TimeInterval = 0.4

    /// How long to wait for the Dock to report a bar once Mission Control has appeared.
    private static let appearGrace: TimeInterval = 0.3

    /// How often to look for Mission Control when the window server announces it: a safety net.
    private static let eventBackedPollInterval: TimeInterval = 1

    /// How long after a replayed open ends to hold the labels in place for the Dock's first answer.
    private static let openAnswerLimit: TimeInterval = 0.3

    /// How far off rest, as a fraction of the bar's height, still counts as at rest.
    static let restSlack: CGFloat = 0.05

    /// Bars taller than this show thumbnails.
    static let expandedBarHeight: CGFloat = 60
    /// How long a replayed growth waits for the Dock to report the thumbnails before giving up on it.
    private static let growAnswerLimit: TimeInterval = 1.0

    /// How long a display frame waits for the Dock reader before drawing with an older reading.
    private static let readingWait: TimeInterval = 0.004

    /// Fraction of interval the poll may be late.
    private static let pollToleranceFraction = 0.2

    /// How often to read what the screens show behind their bars while Mission Control is closed.
    private static let backgroundsInterval: TimeInterval = 1

    /// Timeout for AX calls, so a busy or hung process cannot stall Spaceman for long.
    static let axMessagingTimeout: Float = 0.1

    /// Gap between neighbouring labels.
    static let labelGap: CGFloat = 4

    /// Labels following Mission Control in `environment`, drawn by `overlay`, moved by `swipe`'s swipes and `reader`'s
    /// readings, once a frame of `clock`. Starts nothing and listens for nothing, and reads nothing kept: `init()`
    /// does all three, so a test drives the events and frames itself, and seeds what was kept through
    /// `captionStrips.adopt`, `magnification.adopt` and `adoptLooks`.
    init(
        environment: TrackerEnvironment, overlay: LabelDrawing, swipe: SwipeSource, reader: BarReader,
        clock: FrameTicking
    ) {
        self.environment = environment
        self.overlay = overlay
        self.swipe = swipe
        self.reader = reader
        self.clock = clock
        stripNames = StripNames(metrics: environment.textMetrics)

        clock.onFrame = { [weak self] in self?.tick() }
        swipe.currentRetraction = { [weak self] in
            guard let self, self.isTracking else { return 1 }
            return self.retraction
        }
        swipe.onSwipe = { [weak self] in self?.beginTracking() }
        swipe.onClick = { [weak self] point in self?.handleClick(at: point) }
        swipe.onDrop = { [weak self] point in self?.handleDrop(at: point) }
    }

    convenience init() {
        let environment = TrackerEnvironment.live
        self.init(
            environment: environment, overlay: MissionControlLabelOverlay(), swipe: MissionControlSwipeTracker(),
            reader: DockReader(labelHeight: environment.textMetrics.labelHeight), clock: FrameClock())

        // Listen for app terminations to clear cached AX elements
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[
                NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            self?.appTerminated(app.processIdentifier)
        }

        // Listen for preference changes (only .standard, not other suites). Not on queue .main: that makes
        // the posting thread wait for the main thread, and the name store writes defaults from a background
        // thread inside a barrier that the main thread can be waiting on, which deadlocked the app.
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: environment.defaults,
            queue: nil
        ) { [weak self] _ in
            DispatchQueue.main.async { self?.handlePreferenceChange() }
        }

        // After sleep/wake or lock/unlock the cached AX elements and label windows can stop
        // working while the processes are still alive. Only a fresh start recovered them, so
        // discard them and let the next poll recreate everything.
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.reset(reason: "wake")
        }
        workspaceCenter.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.reset(reason: "session active")
        }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            self?.reset(reason: "screen unlocked")
        }
        // Label windows and measured positions belong to the screens as they were.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.reset(reason: "screens changed")
        }

        // Switching spaces with Mission Control open moves the pill to the new space's caption, and the
        // labels, kept to the desktop they opened on, move to the new one. The new space may show another
        // wallpaper: what the screens show is read again as soon as Mission Control is closed.
        workspaceCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.activeSpaceChanged()
        }

        readKept()

        // Start if already enabled
        if isEnabled {
            start()
        }
    }

    /// What earlier runs kept, in the order it is read back.
    enum Kept: CaseIterable {
        case strips, magnification, looks

        /// The feature that uses it: the native look's strips and looks; which bars magnify, learned while tracking.
        var feature: BarFeatures {
            switch self {
            case .strips, .looks: return .nativeLook
            case .magnification: return .perFrameTracking
            }
        }
    }

    /// What earlier runs kept that a tracker with `features` on reads back, in order.
    static func kept(toReadWith features: BarFeatures) -> [Kept] {
        Kept.allCases.filter { features.contains($0.feature) }
    }

    private func readKept() {
        for kept in Self.kept(toReadWith: environment.features) {
            switch kept {
            case .strips: CaptionStripStore.load { [weak self] stored in self?.captionStrips.adopt(stored) }
            case .magnification: BarMagnificationStore.load { [weak self] stored in self?.magnification.adopt(stored) }
            case .looks: CaptionLookStore.load { [weak self] stored in self?.adoptLooks(stored) }
            }
        }
    }

    /// Forgets the cached Accessibility element of the app whose process `pid` has ended.
    func appTerminated(_ pid: pid_t) {
        apps = apps.filter { $0.value.pid != pid }
    }

    /// Takes in a switch of space: the current spaces, and with them where the pill goes and what the screens show.
    func activeSpaceChanged() {
        currentSpaceIDs = environment.currentSpaceIDs()
        closedBackgroundsReadAt = nil
        readBackgroundsSoon()
        if isTracking, keptToThisDesktop, zoom == nil {
            overlay.showOnEveryDesktop(true)
            keptToThisDesktop = false
        }
    }

    private func handlePreferenceChange() {
        if isEnabled {
            start()
        } else {
            stop()
        }
    }

    /// Whether the labels are on: looking for Mission Control, and following it once it opens.
    var isRunning: Bool { stopPolling != nil }

    /// Turns the labels on.
    func start() {
        guard !isRunning else { return }
        if environment.features.contains(.windowServerEvents) { observeWindowServer() }
        // The events catch only the opens that tracking follows: a poll drawing the bars at rest keeps its pace.
        let eventBacked = seesMissionControlBegin && environment.features.contains(.perFrameTracking)
        let interval = eventBacked ? Self.eventBackedPollInterval : pollInterval
        stopPolling = environment.schedulePoll(interval) { [weak self] in self?.poll() }
        readBackgroundsIfDue()
        if environment.features.contains(.swipes) { swipe.start() }
        requestCaptureAccessIfNeeded()
        environment.startRecorder()
    }

    /// Turns the labels off.
    func stop() {
        stopPolling?()
        stopPolling = nil
        swipe.stop()
        environment.stopRecorder()
        reset(reason: "disabled")
    }

    /// Calls `poll` on the main run loop every `interval`, up to `pollToleranceFraction` of it late, until stopped.
    static func schedulePoll(every interval: TimeInterval, _ poll: @escaping () -> Void) -> () -> Void {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in poll() }
        timer.tolerance = interval * pollToleranceFraction
        RunLoop.main.add(timer, forMode: .common)
        return { timer.invalidate() }
    }

    /// Drops cached AX elements, measurements and label windows, so the next poll starts as fresh
    /// as an app restart.
    func reset(reason: String) {
        Self.log.log("Reset (\(reason, privacy: .public))")
        endTracking()
        overlay.close()
        apps = [:]
        restingLayouts = []
        namesRows = [:]
        closedBackgrounds = [:]
        closedBackgroundsReadAt = nil
        showingRestingLabels = false
        lastMismatch = nil
        lastOutcome = nil
        // An event tap can stop delivering after sleep; listen afresh.
        if isRunning, environment.features.contains(.swipes) {
            swipe.stop()
            swipe.start()
        }
        // Read now, while closed, so an opening before the next poll doesn't have to.
        readBackgroundsSoon()
    }

    /// Logs the outcome only when it changes, to avoid flooding the log on every frame.
    private func logOutcome(_ outcome: String) {
        guard outcome != lastOutcome else { return }
        lastOutcome = outcome
        Self.log.log("\(outcome, privacy: .public)")
    }

    func logMismatch(_ message: String?) {
        guard let message, message != lastMismatch else { return }
        lastMismatch = message
        Self.log.log("Mismatch: \(message, privacy: .public)")
    }

    // MARK: - Poll

    /// Looks for Mission Control while it is closed. With per-frame tracking, the host's Mission Control starts
    /// tracking, which then runs every display frame until the bar is gone; without it, the bars are drawn here.
    private func poll() {
        guard environment.isTrusted() else {
            logOutcome("Not trusted for Accessibility")
            endTracking()
            overlay.hide()
            return
        }
        guard !isTracking else { return }
        // Listening for swipes needs Accessibility, which may have been granted since launch.
        if environment.features.contains(.swipes) { swipe.start() }

        let tracksPerFrame = environment.features.contains(.perFrameTracking)
        if !tracksPerFrame, let app = appElement(environment.host.bundleID), drawRestingBars(in: app) { return }
        if showingRestingLabels {
            showingRestingLabels = false
            overlay.hide()
        }

        if tracksPerFrame, let app = appElement(environment.host.bundleID), environment.showsMissionControl(app) {
            beginTracking()
        } else {
            logOutcome("Spaces Bar not found")
            readBackgroundsIfDue()
        }
    }

    /// Draws the labels of the host's Spaces Bars where they rest, the bars found in its app's element `app`; whether
    /// there were any.
    private func drawRestingBars(in app: AXUIElement) -> Bool {
        let bars = environment.spacesBars(app)
        guard !bars.isEmpty else { return false }
        if !showingRestingLabels { lastMismatch = nil }
        let screens = environment.screens()
        let mirror = bars.count == 1 && screens.count > 1 && environment.displaysShareSpaces()
        var labels: [MissionControlLabel] = []
        for bar in bars {
            for caption in windowManagerCaptions(in: bar, mirrorToOtherScreens: mirror, screens: screens) {
                guard let screen = screens.first(where: { $0.frame.contains(caption.centre) }) ?? screens.first
                else { continue }
                labels.append(Self.label(for: caption, centre: caption.centre, screen: screen.frame, look: nil))
            }
        }
        logOutcome("Spaces Bar found, \(labels.count) labels shown")
        overlay.render(labels, retraction: 0, slide: nil, redrawing: false)
        showingRestingLabels = true
        return true
    }

    // MARK: - Dock tracking

    /// Reads what the screens show behind their bars, at most every `backgroundsInterval`, for the native look.
    /// Never as Mission Control opens: each read asks another process, 1.5-5ms at rest and maybe much longer while
    /// the system is busy opening it, and nothing should hold up the labels' first frame.
    private func readBackgroundsIfDue() {
        let now = environment.now()
        guard environment.features.contains(.nativeLook),
              Self.backgroundsDue(at: now, readAt: closedBackgroundsReadAt, tracking: isTracking),
              environment.labelStyle() == .nativeLook
        else { return }
        closedBackgroundsReadAt = now
        closedBackgrounds = environment.backgrounds()
    }

    /// Reads what the screens show once this turn of the run loop is done, if it is due then and the labels are on: a
    /// turn that ends tracking can begin it again straight away, as a fresh open does.
    private func readBackgroundsSoon() {
        environment.onMain { [weak self] in
            guard let self, self.isRunning else { return }
            self.readBackgroundsIfDue()
        }
    }

    /// Whether what the screens show is due to be read at `now`, last read at `readAt`, or not since a Space switch,
    /// nor ever (nil): every `backgroundsInterval`, and never while Mission Control is being tracked.
    static func backgroundsDue(at now: TimeInterval, readAt: TimeInterval?, tracking: Bool) -> Bool {
        !tracking && now - (readAt ?? -.infinity) >= backgroundsInterval
    }

    func beginTracking() {
        let bundleID = environment.host.bundleID
        guard !isTracking, environment.features.contains(.perFrameTracking), environment.isTrusted(),
              appElement(bundleID) != nil, let pid = apps[bundleID]?.pid
        else { return }
        isTracking = true
        trackingStarted = environment.now()
        let screens = environment.screens()
        overlay.prepare(screens: screens.map(\.frame))
        beginLookSession(screens: screens)
        magnification.interrupt()
        rematchKeptLayouts()
        sawBar = false
        latestReadingTime = 0
        previousReadingTime = 0
        currentSpaceIDs = environment.currentSpaceIDs()
        lastMismatch = nil
        layoutsVersion = 0
        reader.begin(dockPID: pid, screens: screens, labelsUnnamed: labelStyle.labelsUnnamed)
        pointer = (trackingStarted, environment.axMouseLocation())
        pointerPace = PointerPace()
        hoverTrails = [:]
        clock.start()
        record(String(format: "tracking began in %.1fms", (environment.now() - trackingStarted) * 1000))
        noteWindowsOverBars(at: "tracking began", dockPID: pid, screens: screens)
        tick()
    }

    /// Lists the windows over the bars off the main thread and notes them in the recording, as at `moment`, with the
    /// level they would give the label windows. Only noted: under the menu bar's level macOS moves a window below
    /// the menu bar, and the list at tracking start lacks Mission Control's windows, so applying it put the labels
    /// 30pt low and under Mission Control (filmed 2026-11-27). Skipped without the recording: the list asks the
    /// window server.
    func noteWindowsOverBars(at moment: String, dockPID: pid_t? = nil, screens: [ScreenInfo]? = nil) {
        guard environment.isRecording(), let pid = dockPID ?? apps[environment.host.bundleID]?.pid else { return }
        let areas = (screens ?? environment.screens()).map { screen in
            CGRect(origin: screen.frame.origin, size: CGSize(
                width: screen.frame.width, height: min(MissionControlLabelOverlay.stripHeight, screen.frame.height)))
        }
        let windowsOnScreen = environment.windowsOnScreen, onMain = environment.onMain
        environment.offMain { [weak self] in
            let windows = windowsOnScreen()
            let chosen = MissionControlLabelOverlay.level(windows: windows, over: areas, dockPID: pid)
            onMain {
                guard let self else { return }
                self.record("windows over the bar (\(moment)): "
                            + (windows.map { MissionControlLabelOverlay.describe($0, over: areas) } ?? "no list"))
                self.record("overlay level \(chosen.level) would be: \(chosen.reason)")
            }
        }
    }

    /// Matches the layouts kept from earlier sessions afresh, in this session's style and with the names
    /// stored now: an opening slide replays them before the Dock answers, and the style may have changed.
    private func rematchKeptLayouts() {
        let labelsUnnamed = labelStyle.labelsUnnamed
        let storedNames = environment.storedNames()
        let labelHeight = environment.textMetrics.labelHeight
        let rematch = { (layout: BarLayout) in
            layout.rematched(labelsUnnamed: labelsUnnamed, storedNames: storedNames, labelHeight: labelHeight)
        }
        restingLayouts = Self.openingLayouts(kept: restingLayouts, namesRows: namesRows).map(rematch)
    }

    /// The bars Mission Control opens on: those `kept` from the last session, each grown into thumbnails as
    /// it ended back to its bar of names, as `namesRows` last had it, where that is known.
    static func openingLayouts(kept: [BarLayout], namesRows: [CGDirectDisplayID: BarLayout]) -> [BarLayout] {
        kept.map { layout in
            layout.frame.height > expandedBarHeight ? namesRows[layout.displayID] ?? layout : layout
        }
    }

    static func axPoint(_ point: NSPoint) -> CGPoint {
        CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
    }

    /// Where the pointer is, each frame: global event monitors hear nothing while Mission Control is up.
    private func followPointer(at time: TimeInterval) {
        let point = environment.axMouseLocation()
        guard point != pointer?.point else { return }
        if drag != nil, swipe.pressedAt != nil {
            dragMoved(to: point, at: time)
            pointer = (time, point)
        } else {
            pointerMoved(to: point, at: time)
        }
    }

    /// The pointer entering a bar of names at rest: the Dock grows it into thumbnails a moment later.
    private func pointerMoved(to point: CGPoint, at time: TimeInterval) {
        guard isTracking else { return }
        let wasIn = pointer.map { last in restingLayouts.contains { $0.frame.contains(last.point) } } ?? true
        pointer = (time, point)
        guard !wasIn, grow == nil, pendingGrow == nil, retraction <= Self.restSlack, slide == nil,
              swipe.state == .idle,
              let bar = restingLayouts.first(where: { $0.frame.contains(point) }),
              bar.frame.height <= Self.expandedBarHeight
        else { return }
        pendingGrow = (time, bar)
        record(String(format: "pointer into the bar at x %.0f", point.x), at: time)
    }

    /// Replays the bar growing if the pointer is still in the bar, from as early as `growStart` allows: where the
    /// Dock reports the thumbnails going, or failing that where an earlier expansion showed them, the hovered
    /// desktop's under the pointer, or all of them in the middle when the pointer is past the names.
    private func startGrowIfDue(_ pending: (time: TimeInterval, bar: BarLayout), reading: BarReading,
                                frameTime: TimeInterval) {
        let bar = pending.bar
        let reported = reading.layouts.first {
            $0.screen == bar.screen && $0.frame.height > Self.expandedBarHeight
        }
        let known = Self.knownLayout(of: bar.buttons.count, on: bar, in: expandedLayoutsByCount)
        let start = Self.growStart(at: frameTime, frameDuration: clock.frameDuration, entered: pending.time,
                                   reported: reported != nil, known: known != nil,
                                   magnifies: Self.growMagnifies(onto: reported, known: known, by: magnification))
        guard start != .wait else { return }
        pendingGrow = nil
        guard start == .start, let point = pointer?.point, bar.frame.contains(point), slide == nil else { return }
        var to: BarLayout
        if let reported {
            to = reported.atRest()
        } else if let layout = known {
            // Where as many thumbnails went last time: the places, not the spaces, which may since have moved.
            let hovered = bar.buttons.firstIndex { $0.frame.minX <= point.x && point.x <= $0.frame.maxX }
            let dx = hovered.map { point.x - layout.buttons[$0].frame.midX } ?? 0
            to = layout.offsetBy(dx: dx).placing(bar, labelHeight: environment.textMetrics.labelHeight)
        } else {
            return
        }
        // The names as they are now.
        to.captions = to.captions.map { caption in
            guard var now = bar.captions.first(where: { $0.spaceID == caption.spaceID }) else { return caption }
            now.centre = caption.centre
            now.maxWidth = caption.maxWidth
            now.index = caption.index
            return now
        }
        grow = (bar.screen, pending.time, bar, to)
        record("grow", at: pending.time + DockMotion.expand.delay)
    }

    /// Whether a bar of names grows into thumbnails known to magnify, by `magnification`, whatever the labels' style:
    /// as the Dock has `reported` them, or failing that as an earlier expansion laid them out (`known`).
    static func growMagnifies(onto reported: BarLayout?, known: BarLayout?, by magnification: BarMagnification)
        -> Bool {
        (reported ?? known).map(magnification.magnifies) ?? false
    }

    /// Where `count` thumbnails went when the Dock last laid them out on `bar`'s display, of `layouts`
    /// (`expandedLayoutsByCount`): only while its screen is where it was then, their frames being on it.
    static func knownLayout(of count: Int, on bar: BarLayout, in layouts: [BarKey.Layout: BarLayout]) -> BarLayout? {
        layouts[BarKey.Layout(display: bar.displayID, count: count)].flatMap { $0.screen == bar.screen ? $0 : nil }
    }

    enum GrowStart { case wait, start, giveUp }

    /// Whether to start replaying the grow of a bar of names the pointer entered at `entered`, in the frame reaching
    /// the screen at `frameTime`, the Dock having `reported` where the thumbnails go or an earlier expansion having
    /// shown it (`known`). Onto thumbnails known to magnify, two frames before macOS's captions start riding down,
    /// with the Dock's report, so the labels' move is on the screen before it starts: the first frame of a ride
    /// started later has been filmed reaching the screen a frame late, the captions already moving. Without the
    /// report, a frame later on what is known; with neither, the report is awaited until the thumbnails start
    /// growing. Onto any other bar, whose labels stay on the names until the thumbnails grow, the frame before they
    /// do: the ride's timing was fitted on magnifying bars only.
    static func growStart(
        at frameTime: TimeInterval, frameDuration: TimeInterval, entered: TimeInterval, reported: Bool, known: Bool,
        magnifies: Bool
    ) -> GrowStart {
        guard magnifies else {
            guard frameTime + frameDuration >= entered + DockMotion.expand.delay else { return .wait }
            return reported || known ? .start : .giveUp
        }
        let rides = entered + DockMotion.growCaptions.delay
        guard frameTime + 2 * frameDuration >= rides else { return .wait }
        if reported { return .start }
        guard frameTime + frameDuration >= rides else { return .wait }
        if known { return .start }
        return frameTime + frameDuration < entered + DockMotion.expand.delay ? .wait : .giveUp
    }

    /// A replayed growth is over once it has run and the Dock reports the thumbnails, or once the
    /// Dock has taken too long to.
    private func growIsOver(_ running: (screen: CGRect, reference: TimeInterval, from: BarLayout, to: BarLayout),
                            reading: BarReading, frameTime: TimeInterval) -> Bool {
        let reported = reading.layouts.contains {
            $0.screen == running.screen && $0.frame.height > Self.expandedBarHeight
        }
        if reported, frameTime >= DockMotion.expand.end(from: running.reference) { return true }
        return frameTime >= running.reference + Self.growAnswerLimit
    }

    func endTracking() {
        guard isTracking else { return }
        isTracking = false
        slide = nil
        shift = nil
        grow = nil
        pendingGrow = nil
        reflow = nil
        spaceChangeBeganAt = nil
        pendingChange = nil
        drag = nil
        stopWatching()
        zoom = nil
        zoomCover = nil
        droppedSpace = nil
        if keptToThisDesktop { overlay.showOnEveryDesktop(true) }
        keptToThisDesktop = false
        pointer = nil
        shownLayouts = []
        sawBar = false
        clock.stop()
        reader.end()
        overlay.hide()
        recordDrawn(at: environment.now())
        retraction = 1
        swipe.settle()
        logOutcome("Spaces Bar not found")
        // A space chosen in Mission Control may show another wallpaper.
        if closedBackgroundsReadAt == nil { readBackgroundsSoon() }
    }

    /// Where the labels go on a frame.
    private enum Placement {
        case at(CGFloat)
        /// Replaying a slide on the Dock's timing, which the render server runs.
        case slide(TimedSlide)
        /// Nowhere for now, while tracking carries on.
        case hidden
        /// Mission Control has gone.
        case gone
    }

    /// Runs every display frame while Mission Control is open or a swipe is moving: works out how
    /// far the Spaces Bar is off its screen and draws the labels there. It only reads what the
    /// Dock reader last learned, and asks it for more, so it never waits on the Dock.
    func tick() {
        guard isTracking else { return }
        // A frame that doesn't find the bars fully in and still counts as motion for the capture. One that finds them
        // within `restSlack` of fully in, with nothing moving them, counts as still for a strip's.
        var resting = false
        var still = false
        let now = environment.now()
        defer {
            if !resting { noteMotion() }
            if !still {
                barMotionCount &+= 1
                stillSince = nil
            }
            captionLooks.noteBars(resting: resting, at: now)
        }
        // Replayed slides are worked out for when this frame reaches the screen.
        let frameTime = max(clock.targetTime ?? now, now)
        if let running = shift, running.slide.isFinished(at: frameTime) { shift = nil }
        recordPointer()
        recordBars()
        followPointer(at: now)
        pointerPace.note(pointer?.point, at: now)
        // Re-measure only while nothing moves, so a measurement never holds up a slide.
        reader.request(
            remeasure: retraction <= 0 && swipe.state == .idle && slide == nil, magnification: magnification)
        // A reading usually takes about a millisecond: wait briefly for this frame's, so the labels
        // stay in step with the Dock, but draw with the last one rather than wait on a busy Dock.
        // A replayed slide doesn't need it, so it never waits.
        let reading = reader.latest(waitingUpTo: slide == nil ? Self.readingWait : 0)
        take(reading)
        if let shot = shotStrip { finishStripCapture(shot, reading: reading) }
        learnMagnification(from: reading, at: now)
        watchCaptions(frameTime: frameTime)
        if let pending = pendingGrow { startGrowIfDue(pending, reading: reading, frameTime: frameTime) }
        if let running = grow, growIsOver(running, reading: reading, frameTime: frameTime) { grow = nil }
        // A predicted move waits a little for the Dock to report where the thumbnails went.
        if let running = reflow, frameTime >= running.timing.end(from: running.reference)
            + (running.predicted == nil ? 0 : Self.growAnswerLimit) {
            reflow = nil
        }
        if slide != nil {
            grow = nil
            pendingGrow = nil
        }

        let layouts = reading.layouts
        if let running = zoom {
            // Gone once the chosen desktop fills the screen; until then the bar stays where it is.
            guard frameTime < DockMotion.zoom.end(from: running.reference) else {
                endTracking()
                return
            }
            let progress = DockMotion.zoom.progress(at: frameTime, from: running.reference)
            zoomCover = Self.interpolate(running.from, running.screen, progress)
            place(at: 0, slide: nil, reading: reading, frameTime: frameTime)
            return
        }
        let dock: CGFloat? = reading.barFrame.flatMap { barFrame in
            layouts.first.map { Self.retraction(bar: barFrame, screen: $0.screen) }
        }
        if dock != nil, !sawBar {
            sawBar = true
            noteWindowsOverBars(at: "bar in")
        }
        if swipe.gesture != confirmedGesture, swipe.state != .idle, dockTookSwipe(dock: dock) {
            confirmedGesture = swipe.gesture
        }
        recordSwipe()

        switch placement(reading: reading, dock: dock, now: now, frameTime: frameTime) {
        case .hidden:
            overlay.hide()
            recordDrawn(at: frameTime)
        case .gone:
            endTracking()
        case .slide(let timed):
            // The window server shows the slide as at the frame's time or one frame before: started half a
            // frame early, it is never more than half a frame off.
            place(at: timed.retraction(at: frameTime), slide: timed.earlier(by: clock.frameDuration / 2),
                  reading: reading, frameTime: frameTime)
        case .at(let current):
            place(at: current, slide: nil, reading: reading, frameTime: frameTime)
            if current <= 0, !keptToThisDesktop, overlay.isShowing {
                keptToThisDesktop = true
                overlay.showOnEveryDesktop(false)
            }
            if current <= Self.restSlack, swipe.state == .idle, slide == nil, shift == nil, grow == nil,
               pendingGrow == nil, reflow == nil, drag == nil, swipe.pressedAt == nil, !layouts.isEmpty {
                still = true
                if stillSince == nil { stillSince = now }
                if current <= 0 {
                    resting = true
                    captureIfSettled(layouts, now: now)
                }
                captureStripsIfDue(layouts, now: now)
            }
        }
    }

    func place(at current: CGFloat, slide: TimedSlide?, reading: BarReading, frameTime: TimeInterval) {
        retraction = current
        if reading.layouts.isEmpty {
            draw(restingLayouts, retraction: current, selected: [], slide: slide, at: frameTime)
        } else {
            draw(reading.layouts, retraction: current, selected: reading.selected, slide: slide, at: frameTime)
        }
        record(String(format: "drawn %.4f", current), at: frameTime)
    }

    /// Takes in what the Dock reader last learned: a new measurement of the bars, and when it read.
    private func take(_ reading: BarReading) {
        if reading.layoutsVersion != layoutsVersion {
            layoutsVersion = reading.layoutsVersion
            logMismatch(reading.mismatch)
            if !reading.layouts.isEmpty {
                record("layout v\(reading.layoutsVersion): " + reading.layouts.map { bar in
                    String(format: "%d thumbnails h %.0f, first at %.0f, labels ", bar.buttons.count, bar.frame.height,
                           bar.buttons.first?.frame.midX ?? -1)
                        + bar.captions.map { "\($0.spaceID)@\(Int($0.centre.x.rounded()))" }.joined(separator: " ")
                }.joined(separator: " | "), at: reading.answered)
                restingLayouts = reading.layouts.map { $0.atRest() }
                settleDrop(reading.layouts, answered: reading.answered)
                logOutcome("Spaces Bar found, \(reading.layouts.reduce(0) { $0 + $1.captions.count }) labels shown")
                for layout in reading.layouts {
                    if layout.frame.height > Self.expandedBarHeight {
                        let centred = layout.atRest().centred()
                        let key = BarKey.Layout(display: layout.displayID, count: layout.buttons.count)
                        expandedLayoutsByCount[key] = centred
                    } else {
                        namesRows[layout.displayID] = layout.atRest()
                    }
                }
                if let running = grow, let reported = reading.layouts.first(where: {
                    $0.screen == running.screen && $0.frame.height > Self.expandedBarHeight
                }) {
                    // The Dock reports the thumbnails it is growing: take their places from it.
                    var to = reported.atRest()
                    to.captions = running.to.captions.count == to.captions.count ? to.captions : running.to.captions
                    grow?.to = to
                } else {
                    // The reader noticed the change as it began this reading.
                    let changedAt = latestReadingTime > 0 ? (latestReadingTime + reading.time) / 2 : reading.time
                    if !noticeDesktopsChange(from: shownLayouts, to: reading.layouts, at: changedAt) {
                        noticeShift(from: shownLayouts, to: reading.layouts, at: changedAt)
                    }
                }
                noteThumbnailsResizing(from: shownLayouts, to: reading.layouts)
                noteBarsMoving(from: shownLayouts, to: reading.layouts)
                shownLayouts = reading.layouts
            }
        }
        guard reading.answered != latestReadingTime else { return }
        previousReadingTime = latestReadingTime
        latestReadingTime = reading.answered
        record((reading.barFrame.map { String(format: "dock bar y %.1f h %.0f", $0.minY, $0.height) } ?? "dock no bar")
               + String(format: ", asked %.4f, requested %.4f", reading.time, reading.requested)
               + reading.layouts.filter(magnification.follows).map { ", " + Self.thumbnailFrames(of: $0) }.joined(),
               at: reading.answered)
    }

    /// Thumbnails still resizing under the pointer, as followed: a capture waits for them to settle, or the
    /// plate it takes lands off the caption, and a strip's capture, or the line it measures does.
    private func noteThumbnailsResizing(from old: [BarLayout], to new: [BarLayout]) {
        let resizing = new.contains { bar in
            magnification.follows(bar)
                && old.first { $0.screen == bar.screen }.map { bar.thumbnailsMoved(since: $0) } == true
        }
        guard resizing else { return }
        noteMotion()
        thumbnailsResizedAt = environment.now()
    }

    /// Bars reported away from where they were last, as when the Dock moves one a little within `restSlack` of fully
    /// in: a strip's capture under way may have caught them moving, and the next waits for them to be still again.
    private func noteBarsMoving(from old: [BarLayout], to new: [BarLayout]) {
        let moving = new.contains { bar in
            old.first { $0.screen == bar.screen }.map { !$0.isWhereMeasured(now: bar.frame) } == true
        }
        guard moving else { return }
        barMotionCount &+= 1
        stillSince = nil
    }

    /// Learns, each frame, which expanded bars magnify from the Dock's latest report of them, while nothing
    /// but the pointer moves their thumbnails: no grow, slide, zoom, drag, desktop coming or going, swipe,
    /// press, as for a window dragged onto the bar, or bar off its place.
    private func learnMagnification(from reading: BarReading, at time: TimeInterval) {
        guard grow == nil, pendingGrow == nil, slide == nil, zoom == nil, drag == nil, reflow == nil,
              pendingChange == nil, swipe.state == .idle, swipe.pressedAt == nil, retraction <= 0
        else {
            magnification.interrupt()
            return
        }
        for layout in reading.layouts {
            guard let learned = magnification.learn(
                from: layout, read: reading.time, pointer: pointer?.point, at: time)
            else { continue }
            let found = "Spaces Bar on display \(layout.displayID) with \(layout.buttons.count) thumbnails "
                + (learned == .magnifies ? "magnifies" : "doesn't magnify")
            let labelling = learned == .magnifies ? "only the hovered one" : "every thumbnail"
            Self.log.log("\(found, privacy: .public): labelling \(labelling, privacy: .public)")
            record(found, at: time)
            environment.saveMagnification(magnification.kept)
        }
    }

    /// The Dock reports the hover-expanded thumbnails at their new places as they start sliding
    /// sideways: slide the labels there on its timing, from where they are now.
    private func noticeShift(from old: [BarLayout], to new: [BarLayout], at time: TimeInterval) {
        guard let before = old.first, let after = new.first,
              let dx = Self.sidewaysShift(from: before, to: after, byThumbnails: magnification.follows(after)),
              abs(dx) > 0.5
        else {
            if let before = old.first, let after = new.first, before.frame != after.frame { shift = nil }
            return
        }
        // A slide still running leaves the labels short of the places it was taking them to.
        let left = shift.map { $0.slide.offset(at: time) } ?? 0
        shift = (after.screen, TimedShift(timing: DockMotion.shift, reference: time, from: left - dx))
        record(String(format: "shift %.1f", dx), at: time)
    }

    /// How far every caption of a bar moved sideways between two measurements of the same bar, or nil
    /// if they didn't all move together.
    static func uniformShift(from old: [CGPoint], to new: [CGPoint]) -> CGFloat? {
        guard !old.isEmpty, old.count == new.count else { return nil }
        let dx = new[0].x - old[0].x
        let together = zip(old, new).allSatisfy { abs(($1.x - $0.x) - dx) <= 1 && abs($1.y - $0.y) <= 1 }
        return together ? dx : nil
    }

    /// How far a bar's thumbnails slid sideways together between two measurements of it, or nil. Judged on
    /// the thumbnails themselves `byThumbnails`, for a bar whose thumbnails resize under the pointer: there a
    /// lone caption moving tells nothing. Otherwise on the captions.
    static func sidewaysShift(from old: BarLayout, to new: BarLayout, byThumbnails: Bool) -> CGFloat? {
        if byThumbnails { return new.thumbnailShift(since: old) }
        guard old.frame == new.frame else { return nil }
        return uniformShift(from: old.captions.map(\.centre), to: new.captions.map(\.centre))
    }

    /// About when the Dock made the change its latest reading shows: between that answer and the one before.
    private var readingChangedAt: TimeInterval {
        previousReadingTime > 0 ? (previousReadingTime + latestReadingTime) / 2 : latestReadingTime
    }

    /// Whether the Dock is moving the bar with the current swipe. It doesn't with some: pulling down
    /// after pushing the open Mission Control up arrives as a fresh closing swipe, which it ignores.
    /// Closing shows within a point of travel. Opening shows once the Dock reports the bar: for the
    /// first 140-300ms of an opening swipe the Dock is busy setting Mission Control up, and the bar on
    /// screen doesn't follow the fingers, so neither do the labels.
    private func dockTookSwipe(dock: CGFloat?) -> Bool {
        swipe.gestureStart < 0.5 ? (dock ?? 0) > 0.001 : dock != nil
    }

    private func placement(
        reading: BarReading, dock: CGFloat?, now: TimeInterval, frameTime: TimeInterval
    ) -> Placement {
        let confirmed = swipe.gesture == confirmedGesture
        switch swipe.state {
        case .swiping(let swipeRetraction):
            // The swipe moves the bar, not a replayed open.
            slide = nil
            if confirmed {
                // Fingers down: the trackpad's progress is finer and more frequent than the Dock's.
                return .at(swipeRetraction)
            }
            return swipe.gestureStart < 0.5 ? .at(dock ?? retraction) : .hidden
        case .released where !confirmed:
            // The Dock never acted on this swipe: carry on as before it.
            swipe.settle()
            return restingPlacement(reading: reading, dock: dock, now: now, frameTime: frameTime)
        case let .released(time, released, direction, _):
            return releasedPlacement(
                SwipeRelease(time: time, retraction: released, direction: direction),
                reading: reading, dock: dock, now: now, frameTime: frameTime)
        case .idle:
            return restingPlacement(reading: reading, dock: dock, now: now, frameTime: frameTime)
        }
    }

    private struct SwipeRelease {
        let time: TimeInterval
        let retraction: CGFloat
        let direction: CGFloat
    }

    /// Once the fingers lift, the Dock finishes the swipe and reports the bar as it goes, within about
    /// a frame of the bar on screen: follow its reports.
    private func releasedPlacement(
        _ release: SwipeRelease, reading: BarReading, dock: CGFloat?, now: TimeInterval,
        frameTime: TimeInterval
    ) -> Placement {
        if now - release.time < Self.handOffWindow {
            return .at(dock.map {
                Self.handOff(dockRetraction: $0, released: release.retraction, direction: release.direction)
            } ?? release.retraction)
        }
        if let dock {
            swipe.settle()
            return .at(dock)
        }
        // Still waiting for the Dock's report: hidden, as the bar may already be elsewhere.
        if now - release.time < Self.releaseGrace { return .hidden }
        swipe.settle()
        return restingPlacement(reading: reading, dock: dock, now: now, frameTime: frameTime)
    }

    /// No fingers on the trackpad: replay a slide the Dock reports only the end of, or follow the Dock.
    private func restingPlacement(
        reading: BarReading, dock: CGFloat?, now: TimeInterval, frameTime: TimeInterval
    ) -> Placement {
        if let timed = slide,
           let placement = timedPlacement(timed, reading: reading, dock: dock, frameTime: frameTime) {
            return placement
        }
        if let dock {
            // A close from the keyboard or a click: the Dock reports the bar fully up at once.
            if retraction <= Self.restSlack, dock >= 0.9 {
                return startClose(reference: readingChangedAt, frameTime: frameTime)
            }
            return .at(dock)
        }
        // Before the reader's first answer, or while Mission Control is still appearing, keep waiting.
        if reading.time == 0 || now - trackingStarted < Self.appearGrace { return .hidden }
        // The bar has gone. From rest, a close is starting: Ctrl+Up drops Mission Control from the
        // Dock's Accessibility as the bar starts up. From off the screen, one has ended.
        if sawBar, retraction <= Self.restSlack, !restingLayouts.isEmpty {
            return startClose(reference: readingChangedAt, frameTime: frameTime)
        }
        return .gone
    }

    /// Where a replayed slide puts the labels, or nil once it is over and the Dock has the bar.
    private func timedPlacement(
        _ timed: TimedSlide, reading: BarReading, dock: CGFloat?, frameTime: TimeInterval
    ) -> Placement? {
        let closing = timed.to > timed.from
        // The Dock answers an open only once the bar is in, so an answer with no bar means it wasn't
        // Mission Control, such as App Exposé, which the window server announces the same way.
        if !closing, reading.time > timed.reference, dock == nil, reading.layouts.isEmpty {
            slide = nil
            record("not Mission Control")
            return .gone
        }
        if !timed.isFinished(at: frameTime) {
            // A close turned back: the Dock reports the bar coming back in.
            if closing, !Self.clickTimings.contains(timed.timing), let dock, dock <= Self.restSlack,
               reading.time > timed.reference {
                let reverse = TimedSlide(timing: DockMotion.reverse, reference: readingChangedAt,
                                         from: timed.retraction(at: readingChangedAt), to: 0)
                slide = reverse
                record("reverse", at: readingChangedAt)
                return .slide(reverse)
            }
            return .slide(timed)
        }
        if closing {
            slide = nil
            return .gone
        }
        // Open. The Dock answers about when the bar lands: hold the labels in place until it does.
        if dock != nil {
            slide = nil
            return nil
        }
        if frameTime < timed.timing.end(from: timed.reference) + Self.openAnswerLimit { return .at(timed.to) }
        slide = nil
        return .gone
    }

    /// Closes timed from a click, which the Dock may still report at rest just after: never turned back.
    static let clickTimings = [DockMotion.choose, DockMotion.clickClose]

    /// Starts replaying the close the Dock has just begun, timed from `reference`.
    private func startClose(reference: TimeInterval, frameTime: TimeInterval) -> Placement {
        let expanded = (restingLayouts.first?.frame.height ?? 0) > Self.expandedBarHeight
        let close = TimedSlide(timing: expanded ? DockMotion.closeExpanded : DockMotion.close,
                               reference: reference, from: retraction, to: 1)
        slide = close
        record(expanded ? "close expanded" : "close", at: reference)
        noteWindowsOverBars(at: "closing")
        return .slide(close)
    }

    private static func interpolate(_ from: CGRect, _ to: CGRect, _ progress: CGFloat) -> CGRect {
        let minX = from.minX + (to.minX - from.minX) * progress
        let minY = from.minY + (to.minY - from.minY) * progress
        let maxX = from.maxX + (to.maxX - from.maxX) * progress
        let maxY = from.maxY + (to.maxY - from.maxY) * progress
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// How far a Dock Spaces Bar has slid up off its screen, as a fraction of its height:
    /// 0 at rest, 1 entirely above the screen's top edge.
    ///
    /// While a trackpad swipe opens or closes Mission Control, the Dock reports the bar's position
    /// as it slides, in step with the fingers and through the Dock's own finishing animation.
    /// Keyboard opens and closes report only the end position. Measured on macOS 26.7 on two
    /// displays. Frames are in AX coordinates: origin at the top-left of the primary display, y down.
    static func retraction(bar: CGRect, screen: CGRect) -> CGFloat {
        guard bar.height > 0 else { return 0 }
        return min(max((screen.minY - bar.minY) / bar.height, 0), 1)
    }

    /// `retraction(bar:screen:)` on the screen that holds the middle of the bar's bottom edge.
    static func retraction(bar: CGRect, screens: [CGRect]) -> CGFloat? {
        let foot = CGPoint(x: bar.midX, y: bar.maxY)
        guard bar.height > 0, let screen = screens.first(where: { $0.contains(foot) }) else { return nil }
        return retraction(bar: bar, screen: screen)
    }

    /// After the fingers lift, the Dock's reports can trail the bar on screen; holding the labels where
    /// they are (`released`) until a report passes them stops them stepping back against the swipe.
    static func handOff(dockRetraction: CGFloat, released: CGFloat, direction: CGFloat) -> CGFloat {
        if direction > 0 { return max(dockRetraction, released) }
        if direction < 0 { return min(dockRetraction, released) }
        return dockRetraction
    }

    /// The running app's process, cached as `appElement` caches its element.
    func pid(of bundleID: String) -> pid_t? {
        appElement(bundleID).flatMap { _ in apps[bundleID]?.pid }
    }

    private func appElement(_ bundleID: String) -> AXUIElement? {
        if let cached = apps[bundleID] { return cached.element }
        let app = environment.runningApp(bundleID)
        apps[bundleID] = app
        return app?.element
    }
}
