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
//  The Spaces Bar's host, the app that draws it, is the Dock up to macOS 26 and WindowManager
//  (com.apple.WindowManager) from macOS 27, each described to the tracker by its `BarSource`. WindowManager's:
//
//      AXApplication "WindowManager"
//        AXGroup id=mc.display              one per display
//          AXGroup "Spaces Bar" id=mc.spaces
//            AXList id=mc.spaces.list
//              AXButton "Desktop 1" desc="exit to Desktop 1"   one per space
//
//  Where the host's features track the bar per frame, the labels follow the Spaces Bar as it slides. On the Dock
//  that is the trackpad's swipe progress while the fingers are down, then the Dock's own reports of the bar's
//  position, as its reader has them. The host is read on a background queue, so drawing, once per display frame,
//  never waits on it, even when it answers slowly, as a busy Dock does.
//

import AppKit
import ApplicationServices
import os

final class MissionControlLabels {

    static let log = Logger(
        subsystem: Constants.AppInfo.bundleId, category: "missionControlLabels")

    /// Stops the poll while the labels are on; nil while they are off.
    var stopPolling: (() -> Void)?
    /// The apps whose Accessibility the labels read, found through the environment.
    var apps: AXApps
    let environment: TrackerEnvironment
    let overlay: LabelDrawing
    let swipe: SwipeSource
    /// Reads the host's bars while tracking, which never begins without one.
    let reader: BarReader?
    let clock: FrameTicking

    var lastMismatch: String?
    var lastOutcome: String?

    // Tracking: from when Mission Control appears until it is gone, the labels are drawn every
    // display frame, moved with the Spaces Bar.
    var isTracking = false
    var trackingStarted: TimeInterval = 0
    /// When the last close began: as its replay starts, or as tracking ends where the close ending it wasn't
    /// replayed. An event announcing Mission Control's start and end alike is told apart by it.
    var closeBegan: TimeInterval?
    /// Whether the session, which the poll found open with no event, may yet have its open's event: on a host that
    /// reports its bar as an open starts, the poll can find the bar just before the event comes.
    var openAwaitsEvent = false
    /// When such an event, taken for a close's, came after tracking had ended: it may yet have been an open's.
    var closeEventAfterTracking: TimeInterval?
    /// The last session's bars, moved to rest, for a swipe that starts before the reader reports
    /// the bar.
    var restingLayouts: [BarLayout] = []
    /// Each display's bar of names as the host last reported it, moved to rest: Mission Control opens on these,
    /// though a session may have ended with a bar grown into thumbnails.
    var namesRows: [CGDirectDisplayID: BarLayout] = [:]
    /// The reader's measurement last seen, to notice a new one.
    var layoutsVersion = 0
    /// The bar's retraction as last drawn, or placed while a motion hides the labels.
    var retraction: CGFloat = 1
    /// The last swipe the host was seen to act on.
    var confirmedGesture: Int?
    /// A motion of the bar the host reports only the end of, being replayed: opening and closing from
    /// the keyboard, a hot corner or a click, and finishing a swipe. Moving every bar, one starting under a hide holds
    /// it until it ends; a close starts the window its own event may still come in.
    var slide: TimedSlide? {
        didSet {
            guard let slide, slide != oldValue else { return }
            hides.hold(until: slide.timing.end(from: slide.reference))
            if slide.to > slide.from { closeBegan = slide.reference }
        }
    }
    /// When a replayed close was turned back with nothing replayed in its place, until the reader has the bar in
    /// again: no close starts meanwhile, as the reader may report the bar gone or up while it returns.
    var closeTurnedBackAt: TimeInterval?
    /// The swipe that left the bar during which the reader has had no bar, as WindowManager's has from 59-66ms in.
    var barGoneInGesture: Int?
    /// A swipe springing back, let go too slowly to close, while the reader has yet to have the bar back.
    var swipeSpringBack: TimedSlide?
    /// When the latest closing swipe's fingers lifted, taken or not.
    var closingSwipeLift: TimeInterval?
    /// A close the host holds, the bar where it was, after a swipe.
    var heldClose: HeldClose?
    /// Where the fingers of the swipe under way have had the bar, for the labels to draw it as the host shows it.
    var swipeTrail = SwipeTrail()
    /// The motions the host hides, running: the labels on their screens are drawn nowhere, the bar placed where the
    /// reader has it.
    var hides = Hides()
    /// When the window server last said Mission Control was starting (system uptime).
    var missionControlBeganAt: TimeInterval?
    /// Whether the window server's Mission Control events reach Spaceman.
    var seesMissionControlBegin = false
    var registeredWindowServerEvents = false
    /// Whether the host has reported a bar this session.
    var sawBar = false
    /// When the reader's latest reading, and the one before it, were answered.
    var latestReadingTime: TimeInterval = 0
    var previousReadingTime: TimeInterval = 0
    /// When the latest reading was taken, which a hide waits to pass its trigger.
    var latestReadingTaken: TimeInterval = 0
    /// When the reading before the latest was taken, which a close's event comes after.
    var previousReadingTaken: TimeInterval = 0
    var lastSwipeRecord: String?
    var lastPointerRecord: CGPoint?
    /// The layouts last drawn, as the reader last reported them, to notice the hover-expanded thumbnails sliding
    /// sideways.
    var shownLayouts: [BarLayout] = []
    /// A bar's thumbnails sliding sideways on its screen, which the host reports only the end of.
    var shift: (screen: CGRect, slide: TimedShift)?
    /// The bar of names growing into thumbnails, which the Dock reports only once it is well under way:
    /// replayed from the pointer entering the bar, `from` its names `to` the thumbnails' places, on `motion`.
    var grow: (screen: CGRect, reference: TimeInterval, from: BarLayout, to: BarLayout, motion: GrowMotion)?
    /// The pointer has entered a bar of names, and the host is about to grow it, on `motion`.
    var pendingGrow: (time: TimeInterval, bar: BarLayout, motion: GrowMotion)?
    /// Each display's thumbnails as the host last laid them out, moved to the middle of the screen, by
    /// display and number of thumbnails: where they go as the bar grows.
    var expandedLayoutsByCount: [BarKey.Layout: BarLayout] = [:]
    /// The expanded bars found to magnify the hovered thumbnail, whose other thumbnails have no caption.
    var magnification: MagnificationPolicy
    /// For the debug recording: how many hides have been probed, the latest probe's samples the only ones still taken.
    var hideProbes = 0
    /// Whether the labels have been kept to the desktop Mission Control opened on. macOS draws the windows of
    /// every desktop into the zoom to a desktop chosen by its thumbnail, with no warning, so they are kept to
    /// this one from when the bar is in.
    var keptToThisDesktop = false
    /// The pointer's last place, in Accessibility coordinates, and when it moved there.
    var pointer: (time: TimeInterval, point: CGPoint)?
    /// How fast the pointer moves across the bars, noted each frame.
    var pointerPace = PointerPace()
    /// Each magnifying bar's hover as last drawn, for the label the hover just left.
    var hoverTrails: [BarKey.Hover: HoverTrail] = [:]
    /// When the window server last said Mission Control had finished closing (system uptime).
    var missionControlEndedAt: TimeInterval?

    // Native look: labels drawn to match the captions they cover, on plates cut from a capture of the bar at rest.
    /// The bands kept of the host's rows, kept across sessions so a label slides in matched from its first frame, and a
    /// capture of them under way.
    var plates = PlateLooks()
    var bandCapture: BandCapture?
    /// The bars as last seen at rest, and since when, so a capture waits for them to settle.
    var restingSignature: String?
    var restingSince: TimeInterval = 0
    /// The style this session's labels are drawn in, fixed at its start so a session never mixes them.
    var labelStyle = MissionControlLabelStyle.spaceColors
    /// What each screen shows behind its bar, as `ScreenBackgrounds.current()` says, read while Mission
    /// Control is closed, and when.
    var closedBackgrounds: [String: String] = [:]
    var closedBackgroundsReadAt: TimeInterval?
    var requestedCaptureAccess = false
    /// Each display's current space, whose caption Mission Control puts in a pill.
    var currentSpaceIDs: Set<String> = []
    /// While debugging, the last trace of where the labels went, to log only changes.
    var lastTrace: String?
    /// For the debug recording: which labels each bar last showed, to note only changes.
    var lastShownRecord: String?
    /// For the debug recording: what WindowManager and the Dock report of their Spaces Bars' buttons.
    lazy var windowManagerProbe = SpacesBarProbe.windowManager()
    lazy var dockProbe = SpacesBarProbe.dock()

    var isEnabled: Bool {
        environment.defaults.bool(forKey: MissionControlLabelStyle.namesShownKey)
    }

    /// How far off rest, as a fraction of the bar's travel, still counts as at rest.
    static let restSlack: CGFloat = 0.05

    /// Labels following Mission Control in `environment`, drawn by `overlay`, moved by `swipe`'s swipes and `reader`'s
    /// readings, once a frame of `clock`; never tracked without a reader. Starts nothing and listens for nothing, and
    /// reads nothing kept: `init()` does all three, so a test drives the events and frames itself, and seeds what was
    /// kept through `magnification.adopt` and `adoptBands`.
    init(
        environment: TrackerEnvironment, overlay: LabelDrawing, swipe: SwipeSource, reader: BarReader?,
        clock: FrameTicking
    ) {
        self.environment = environment
        apps = AXApps(finding: environment.runningApp)
        self.overlay = overlay
        self.swipe = swipe
        self.reader = reader
        self.clock = clock
        magnification = environment.source.makeMagnification(environment.source.geometry)

        clock.onFrame = { [weak self] in self?.tick() }
        swipe.currentRetraction = { [weak self] in
            guard let self, self.isTracking else { return 1 }
            return self.retraction
        }
        swipe.onSwipe = { [weak self] in self?.swipeMoved() }
        swipe.onClick = { [weak self] point in self?.handleClick(at: point) }
    }

    convenience init() {
        let environment = TrackerEnvironment.live
        self.init(
            environment: environment, overlay: MissionControlLabelOverlay(), swipe: MissionControlSwipeTracker(),
            reader: environment.source.makeReader?(environment), clock: FrameClock())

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

    /// Reads back what earlier runs kept, from the environment's store.
    func readKept() {
        environment.kept.loadMagnification { [weak self] stored in self?.magnification.adopt(stored) }
        environment.kept.loadBands { [weak self] stored in self?.adoptBands(stored) }
    }

    /// Forgets the cached Accessibility element of the app whose process `pid` has ended.
    func appTerminated(_ pid: pid_t) {
        apps.appTerminated(pid)
    }

    /// Takes in a switch of space: the current spaces, and with them where the pill goes and what the screens show.
    func activeSpaceChanged() {
        currentSpaceIDs = environment.currentSpaceIDs()
        closedBackgroundsReadAt = nil
        readBackgroundsSoon()
        readBackgroundsWhileOpen()
        if isTracking, keptToThisDesktop {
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

    /// Logs the outcome only when it changes, to avoid flooding the log on every frame.
    func logOutcome(_ outcome: String) {
        guard outcome != lastOutcome else { return }
        lastOutcome = outcome
        Self.log.log("\(outcome, privacy: .public)")
    }

    func logMismatch(_ message: String?) {
        guard let message, message != lastMismatch else { return }
        lastMismatch = message
        Self.log.log("Mismatch: \(message, privacy: .public)")
    }

    static func axPoint(_ point: NSPoint) -> CGPoint {
        CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
    }
}
