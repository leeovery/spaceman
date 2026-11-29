//
//  MissionControlLabels+Tracking.swift
//  Spaceman
//
//  Turning the labels on and off, the poll that looks for Mission Control while it is closed, and tracking it
//  from when it appears until it is gone: each display frame, the bar's place taken from the latest reading
//  and the labels drawn there.
//

import AppKit

extension MissionControlLabels {

    /// How often to look for Mission Control while it is closed (default 50ms). A trackpad swipe
    /// is noticed at once without it; this catches the keyboard, hot corners and the Dock. Once
    /// Mission Control is open the labels follow the display's refresh instead.
    private var pollInterval: TimeInterval {
        let pollMs = environment.defaults.object(forKey: "missionControlPollMs") as? Int ?? 50
        return TimeInterval(max(16, pollMs)) / 1000
    }

    /// How often to look for Mission Control when the window server announces it: a safety net.
    private static let eventBackedPollInterval: TimeInterval = 1

    /// How long a display frame waits for the Dock reader before drawing with an older reading.
    private static let readingWait: TimeInterval = 0.004

    /// Fraction of interval the poll may be late.
    private static let pollToleranceFraction = 0.2

    /// How often to read what the screens show behind their bars while Mission Control is closed.
    private static let backgroundsInterval: TimeInterval = 1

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
        apps.removeAll()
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
        if !tracksPerFrame, let app = apps.appElement(environment.host.bundleID), drawRestingBars(in: app) { return }
        if showingRestingLabels {
            showingRestingLabels = false
            overlay.hide()
        }

        if tracksPerFrame, let app = apps.appElement(environment.host.bundleID), environment.showsMissionControl(app) {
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
    func readBackgroundsSoon() {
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
              apps.appElement(bundleID) != nil, let pid = apps.keptPID(of: bundleID)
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
        guard environment.isRecording(), let pid = dockPID ?? apps.keptPID(of: environment.host.bundleID)
        else { return }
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
        let geometry = environment.geometry, labelHeight = environment.textMetrics.labelHeight
        let rematch = { (layout: BarLayout) in
            layout.rematched(
                labelsUnnamed: labelsUnnamed, storedNames: storedNames, geometry: geometry, labelHeight: labelHeight)
        }
        restingLayouts = Self.openingLayouts(kept: restingLayouts, namesRows: namesRows, geometry: geometry)
            .map(rematch)
    }

    /// The bars Mission Control opens on: those `kept` from the last session, each grown into thumbnails as
    /// it ended back to its bar of names, as `namesRows` last had it, where that is known; `geometry` tells which grew.
    static func openingLayouts(
        kept: [BarLayout], namesRows: [CGDirectDisplayID: BarLayout], geometry: BarGeometry
    ) -> [BarLayout] {
        kept.map { layout in
            geometry.showsThumbnails(layout) ? namesRows[layout.displayID] ?? layout : layout
        }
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
            guard frameTime < running.timing.end(from: running.reference) else {
                endTracking()
                return
            }
            let progress = running.timing.progress(at: frameTime, from: running.reference)
            zoomCover = Self.interpolate(running.from, running.screen, progress)
            place(at: 0, slide: nil, reading: reading, frameTime: frameTime)
            return
        }
        let dock: CGFloat? = reading.barFrame.flatMap { barFrame in
            layouts.first.map { environment.geometry.retraction(bar: barFrame, screen: $0.screen) }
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

    private static func interpolate(_ from: CGRect, _ to: CGRect, _ progress: CGFloat) -> CGRect {
        let minX = from.minX + (to.minX - from.minX) * progress
        let minY = from.minY + (to.minY - from.minY) * progress
        let maxX = from.maxX + (to.maxX - from.maxX) * progress
        let maxY = from.maxY + (to.maxY - from.maxY) * progress
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
