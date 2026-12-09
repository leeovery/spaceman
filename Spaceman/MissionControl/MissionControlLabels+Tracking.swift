//
//  MissionControlLabels+Tracking.swift
//  Spaceman
//
//  Turning the labels on and off and resetting them; the poll that looks for Mission Control while it is closed; and
//  tracking from when Mission Control appears until it is gone: each display frame's tick, and the labels drawn where
//  it puts them.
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

    /// How long a display frame waits for the reader's reading before drawing with an older one.
    private static let readingWait: TimeInterval = 0.004

    /// Fraction of interval the poll may be late.
    private static let pollToleranceFraction = 0.2

    /// Whether the labels are on: looking for Mission Control, and following it once it opens.
    var isRunning: Bool { stopPolling != nil }

    /// Turns the labels on.
    func start() {
        guard !isRunning else { return }
        if environment.source.features.contains(.windowServerEvents) { observeWindowServer() }
        // The poll is a safety net only where tracking follows the opens and the events announce every one of them.
        let eventBacked = seesMissionControlBegin && environment.source.events.announcesEveryOpen
            && environment.source.features.contains(.perFrameTracking)
        let interval = eventBacked ? Self.eventBackedPollInterval : pollInterval
        stopPolling = environment.schedulePoll(interval) { [weak self] in self?.poll() }
        readyWindows()
        readBackgroundsIfDue()
        if environment.source.features.listensToTheTrackpad { swipe.start() }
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

    /// Puts the labels' windows on the screens, empty, while the labels are on and drawn: there they stay until the
    /// labels are turned off or reset, as a window ordered in once Mission Control has begun to open shows late, and
    /// fades in (`MissionControlLabelOverlay`).
    private func readyWindows() {
        guard isRunning, environment.source.features.contains(.perFrameTracking) else { return }
        overlay.prepare(screens: environment.screens().map(\.frame))
    }

    /// Calls `poll` on the main run loop every `interval`, up to `pollToleranceFraction` of it late, until stopped.
    static func schedulePoll(every interval: TimeInterval, _ poll: @escaping () -> Void) -> () -> Void {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in poll() }
        timer.tolerance = interval * pollToleranceFraction
        RunLoop.main.add(timer, forMode: .common)
        return { timer.invalidate() }
    }

    /// Calls `work` once on the main run loop, `delay` from now.
    static func runOnce(after delay: TimeInterval, _ work: @escaping () -> Void) {
        let timer = Timer(timeInterval: max(delay, 0), repeats: false) { _ in work() }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Drops cached AX elements, measurements and label windows, so the next poll starts as fresh
    /// as an app restart.
    func reset(reason: String) {
        Self.log.log("Reset (\(reason, privacy: .public))")
        endTracking()
        overlay.close()
        readyWindows()
        apps.removeAll()
        restingLayouts = []
        namesRows = [:]
        closedBackgrounds = [:]
        closedBackgroundsReadAt = nil
        lastMismatch = nil
        lastOutcome = nil
        // An event tap can stop delivering after sleep; listen afresh.
        if isRunning, environment.source.features.listensToTheTrackpad {
            swipe.stop()
            swipe.start()
        }
        // Read now, while closed, so an opening before the next poll doesn't have to.
        readBackgroundsSoon()
    }

    // MARK: - Poll

    /// Looks for Mission Control while it is closed: the host's Mission Control starts tracking, which then runs every
    /// display frame until the bar is gone. Without per-frame tracking nothing is drawn.
    private func poll() {
        guard environment.isTrusted() else {
            logOutcome("Not trusted for Accessibility")
            endTracking()
            hideLabels()
            return
        }
        guard !isTracking else { return }
        // Listening for swipes needs Accessibility, which may have been granted since launch.
        if environment.source.features.listensToTheTrackpad { swipe.start() }

        if environment.source.features.contains(.perFrameTracking),
           let app = apps.appElement(environment.source.bundleID), environment.source.showsMissionControl(in: app) {
            pollFoundMissionControl()
        } else {
            logOutcome("Spaces Bar not found")
            readBackgroundsIfDue()
        }
    }

    // MARK: - Tracking, from Mission Control appearing until it is gone

    /// Starts following Mission Control every display frame, its open `announcedAt` the window server's event where
    /// one started it: a hidden open is hidden from then, or else from now. `foundByThePoll` with no event, its open's
    /// may yet come, on a host that reports its bar as an open starts (`openAwaitsEvent`).
    func beginTracking(announcedAt announced: TimeInterval? = nil, foundByThePoll: Bool = false) {
        let bundleID = environment.source.bundleID
        guard !isTracking, environment.source.features.contains(.perFrameTracking), let reader, environment.isTrusted(),
              apps.appElement(bundleID) != nil, let pid = apps.keptPID(of: bundleID)
        else { return }
        isTracking = true
        trackingStarted = environment.now()
        openAwaitsEvent = foundByThePoll && environment.source.events.barReportedWithin != nil
        if let span = environment.source.motion.open?.span {
            let opened = announced ?? trackingStarted
            hides.add(for: span, from: opened, on: nil)
            record(Self.noted("open", environment.source.motion.open), at: opened)
        }
        let screens = environment.screens()
        overlay.prepare(screens: screens.map(\.frame))
        beginLookSession(screens: screens)
        magnification.interrupt()
        rematchKeptLayouts()
        sawBar = false
        latestReadingTime = 0
        previousReadingTime = 0
        latestReadingTaken = 0
        previousReadingTaken = 0
        currentSpaceIDs = environment.currentSpaceIDs()
        lastMismatch = nil
        layoutsVersion = 0
        reader.begin(ReadingQueue.Subject(pid: pid, screens: screens, labelsUnnamed: labelStyle.labelsUnnamed))
        pointer = (trackingStarted, environment.axMouseLocation())
        pointerPace = PointerPace()
        hoverTrails = [:]
        clock.start()
        record(String(format: "tracking began in %.1fms", (environment.now() - trackingStarted) * 1000))
        noteWindowsOverBars(at: "tracking began", pid: pid, screens: screens)
        tick()
    }

    /// Matches the layouts kept from earlier sessions afresh, in this session's style and with the names
    /// stored now: an opening slide replays them before the host answers, and the style may have changed.
    private func rematchKeptLayouts() {
        let labelsUnnamed = labelStyle.labelsUnnamed
        let storedNames = environment.storedNames()
        let geometry = environment.source.geometry, labelHeight = environment.textMetrics.labelHeight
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
        if slide.map({ $0.to <= $0.from }) ?? true { closeBegan = environment.now() }
        slide = nil
        openAwaitsEvent = false
        closeTurnedBackAt = nil
        heldClose = nil
        stopCloseWatch()
        closingSwipeLift = nil
        hides = Hides()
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
        pointer = nil
        shownLayouts = []
        sawBar = false
        clock.stop()
        reader?.end()
        hideLabels()
        // Back on every desktop only once taken off the screen: rejoining as Mission Control closes, a window still
        // showing labels may show them on the desktop.
        if keptToThisDesktop { overlay.showOnEveryDesktop(true) }
        keptToThisDesktop = false
        recordDrawn(at: environment.now())
        retraction = 1
        swipe.settle()
        logOutcome("Spaces Bar not found")
        // A space chosen in Mission Control may show another wallpaper.
        if closedBackgroundsReadAt == nil { readBackgroundsSoon() }
    }

    /// Runs every display frame while Mission Control is open or a swipe is moving: works out how
    /// far the Spaces Bar is off its screen and draws the labels there. It only reads what the
    /// reader last learned, and asks it for more, so it never waits on the host.
    func tick() {
        guard isTracking, let reader else { return }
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
        // Re-measure only while nothing moves, so a measurement never holds up a slide, nor while the watch on the
        // host's main thread runs, as a measurement works that thread. The reader follows the policy as it is now, a
        // copy its queue asks while this thread goes on learning.
        let policy = magnification
        let remeasure = retraction <= 0 && swipe.state == .idle && slide == nil && !closeWatchRuns(at: now)
        reader.request(remeasure: remeasure) { policy.follows($0) }
        // A reading usually takes about a millisecond: wait briefly for this frame's, so the labels
        // stay in step with the host, but draw with the last one rather than wait on a busy host.
        // A replayed slide doesn't need it, so it never waits.
        let reading = reader.latest(waitingUpTo: slide == nil ? Self.readingWait : 0)
        take(reading)
        hides.prune(at: frameTime, read: latestReadingTaken)
        if let shot = shotStrip { finishStripCapture(shot, reading: reading) }
        learnMagnification(from: reading, at: now)
        watchCaptions(frameTime: frameTime)
        if let pending = pendingGrow { startGrowIfDue(pending, reading: reading, frameTime: frameTime) }
        if let running = grow, growIsOver(running, reading: reading, frameTime: frameTime) { grow = nil }
        // A predicted move waits a little for the host to report where the thumbnails went.
        if let running = reflow, frameTime >= running.timing.end(from: running.reference)
            + (running.predicted == nil ? 0 : Self.growAnswerLimit) {
            reflow = nil
        }
        if let running = grow, !restsForGrow(running.from) { grow = nil }
        if let pending = pendingGrow, !restsForGrow(pending.bar) { pendingGrow = nil }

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
        let reported: CGFloat? = reading.barFrame.flatMap { barFrame in
            layouts.first.map { environment.source.geometry.retraction(bar: barFrame, screen: $0.screen) }
        }
        if reported != nil, !sawBar {
            sawBar = true
            // A hidden open is hidden from the bar's first reading too, where its span was measured from: a session
            // begun by a stray event may already have outlasted its own hide as Mission Control really opens.
            hides.add(for: environment.source.motion.open?.span, from: readingChangedAt, on: nil)
            noteWindowsOverBars(at: "bar in")
        }
        if swipe.gesture != confirmedGesture, swipe.state.movesBar, hostTookSwipe(reported: reported) {
            confirmedGesture = swipe.gesture
            // The swipe moves the bar up and down itself; the sideways motions hidden on a bar stay hidden.
            hides.endAllScreen()
        }
        recordSwipe()
        takeCloseStartWatch()

        switch placement(reading: reading, reported: reported, now: now, frameTime: frameTime) {
        case .hidden:
            if hides.isEmpty {
                hideLabels()
            } else {
                let bars = layouts.isEmpty ? restingLayouts : layouts
                overlay.render([], retraction: retraction, slide: nil, redrawing: false,
                               held: hides.held(among: bars.map(\.screen)))
            }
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
               pendingGrow == nil, reflow == nil, drag == nil, swipe.pressedAt == nil, hides.isEmpty,
               !layouts.isEmpty {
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

    /// Draws the labels with the bar `current` of the way off its screen, or moving with `slide`, none on a screen
    /// a motion hides; the bar placed there all the same, so what it does meanwhile, a close or a grow, starts as it
    /// would.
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
