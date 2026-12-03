//
//  MissionControlLabels+Look.swift
//  Spaceman
//
//  Labels drawn to match the captions they cover, from a capture of the bar at rest.
//

import AppKit
import os

extension MissionControlLabels {

    /// Asks, once per launch, for the Screen Recording permission the native look, or the watch on the bar, needs.
    func requestCaptureAccessIfNeeded() {
        guard !requestedCaptureAccess, environment.needsScreenRecording() else { return }
        requestedCaptureAccess = true
        Self.log.log("Asking for Screen Recording, to match Mission Control's captions")
        environment.requestScreenRecording()
    }

    /// Readies the native look for a session on `screens`: the style is decided afresh, captures start afresh, and
    /// looks captured over another background, as last read while Mission Control was closed, are dropped, so the
    /// native captions show until they are captured again. Caption strips are captured afresh too.
    func beginLookSession(screens: [ScreenInfo]) {
        labelStyle = environment.labelStyle()
        restingSignature = nil
        restingFrames = 0
        capturedSignature = nil
        captureAttempts = [:]
        // A capture from the last session may still be running: when it lands, it is kept for the sessions to come,
        // but for screens shot after the bars began to move, or the session ended, whichever came first.
        if isCapturing { lateMovedAt[captionLooks.session] = movedAt ?? environment.now() }
        isCapturing = false
        isCapturingStrip = false
        shotStrip = nil
        thumbnailsResizedAt = nil
        preparedStyles = [:]
        captionLooks.beginSession()
        let backgrounds = labelStyle != .nativeLook ? [:]
            : closedBackgrounds.isEmpty ? environment.backgrounds() : closedBackgrounds
        sessionBackgrounds = backgrounds
        magnification.know(screens)
        captionStrips.beginSession(backgrounds: backgrounds, screens: screens)
        guard labelStyle == .nativeLook else { return }
        let dropped = captionLooks.dropLooks(capturedOver: backgrounds)
        if dropped > 0 { Self.log.log("Dropped looks captured over another background on \(dropped) screens") }
    }

    typealias FoundLook = CaptionLooks.Found

    /// Identifies the bars' layout at rest, so a capture can wait for it to settle.
    private static func signature(of bars: [BarLayout]) -> String {
        bars.map { bar in
            let rest = bar.atRest()
            let names = rest.captions.map { "\($0.covers)=\($0.name)" }.joined(separator: ",")
            return "\(rest.screen)|\(rest.frame.integral)|\(Int((bar.firstButtonX ?? 0).rounded()))|\(names)"
        }.joined(separator: ";")
    }

    /// Notes that the bars moved, or may have: a capture under way may have caught them moving, and the
    /// next waits for them to rest again.
    func noteMotion() {
        restingSignature = nil
        if isCapturing, movedAt == nil { movedAt = environment.now() }
    }

    /// Once the bars have rested, fully in and unchanged, as long as the host's native look asks, captures them to
    /// match the native captions: each session, and again when they change, as when hovering expands the thumbnails.
    /// Magnifying bars are left out: their labels are drawn from their caption strips. So are bars whose labels don't
    /// take the native look.
    func captureIfSettled(_ measured: [BarLayout], now: TimeInterval) {
        guard labelStyle == .nativeLook else { return }
        // Captions measured mid-slide sit off their resting places: wait for a measurement at rest.
        guard measured.allSatisfy({ abs($0.frame.minY - $0.screen.minY) < 0.5 }) else {
            noteMotion()
            return
        }
        let bars = Self.barsCapturedByCaption(measured, magnification: magnification).filter(environment.looksNative)
        let signature = Self.signature(of: bars)
        guard signature == restingSignature else {
            noteMotion()
            restingSignature = signature
            restingSince = now
            restingFrames = 1
            return
        }
        restingFrames += 1
        let attempts = captureAttempts[signature, default: 0]
        guard !isCapturing, signature != capturedSignature, attempts < CaptionLooks.attemptLimit,
              barsSettled(now: now), bars.contains(where: { !$0.captions.isEmpty })
        else { return }
        capturedSignature = signature
        captureAttempts[signature] = attempts + 1
        isCapturing = true
        movedAt = nil
        let capture = captionLooks.capture(of: bars, attempt: attempts + 1)
        let captured = Set(bars.map { CaptionLooks.screenKey($0.screen) })
        let backgrounds = environment.backgrounds().filter { captured.contains($0.key) }
        let jobs: [LookJob] = bars.map { bar in
            let rest = bar.atRest()
            return (displayID: rest.displayID, screen: rest.screen, captions: rest.captions.map { caption in
                CaptionToMatch(
                    key: CaptionLooks.keys(bar: rest, caption: caption).exact, centre: caption.centre,
                    barTop: rest.frame.minY, barBottom: rest.frame.maxY, maxWidth: caption.maxWidth,
                    covers: caption.covers, name: caption.name)
            })
        }
        let owner = WeakOwner(self)
        environment.captureLooks(jobs, backgrounds, captionLooks.refreshable(capture.asked)) { result, reports in
            owner.labels?.finishCapture(capture, result, reports: reports)
        }
    }

    /// Whether the bars have rested long enough to be captured, as the host's native look asks: where the watch
    /// streams, as long as it asks of a watched row, the watch's latest sightings showing the row still at rest; where
    /// nothing watches the row, as long as it asks of a row only Accessibility reports, which says where each motion
    /// ends as it starts.
    private func barsSettled(now: TimeInterval) -> Bool {
        let tuning = environment.source.nativeLook
        let time = now - restingSince
        guard let atRest = watchShowsTheRowAtRest() else {
            return tuning.settle.isSettled(restingFor: time, frames: restingFrames)
        }
        return atRest && tuning.watchedSettle.isSettled(restingFor: time, frames: restingFrames)
    }

    /// A screen whose captions a capture matches: its display, its frame and the captions on it.
    typealias LookJob = (displayID: CGDirectDisplayID, screen: CGRect, captions: [CaptionToMatch])
    /// What a capture reports of a screen, by `CaptionLooks.Keys.screen`, for the debug recording.
    typealias LookReport = (screen: String, report: CaptureReport)
    /// Captures each job's screen and matches its captions, off the main thread, then hands what was found, over the
    /// backgrounds given, and which of the looks held, by `CaptionLooks.Keys.exact`, outlast it, to the completion on
    /// the main thread.
    typealias LookCapturing = (
        [LookJob], [String: String], [String: NativeCaptionLook],
        @escaping @Sendable (CaptionLooks.Result, [LookReport]) -> Void
    ) -> Void
    /// Captures one job's screen and matches its captions: nil where the capture failed.
    typealias ScreenCapturing = @Sendable (CGDirectDisplayID, CGRect, [CaptionToMatch]) async
        -> MissionControlCaptionLook.Captured?

    /// Captures each of `jobs`' screens off the main thread and finds each caption's look in it, as the Dock's are
    /// found, then hands what was found, over `backgrounds`, to `done` on the main thread.
    static func captureLooks(
        _ jobs: [LookJob], backgrounds: [String: String], held: [String: NativeCaptionLook],
        then done: @escaping @Sendable (CaptionLooks.Result, [LookReport]) -> Void
    ) {
        capture(jobs, backgrounds: backgrounds, held: held, by: {
            await MissionControlCaptionLook.capture(displayID: $0, screen: $1, captions: $2)
        }, then: done)
    }

    /// Captures each job's screen off the main thread and makes each caption's plate on its names row, as
    /// WindowManager's are made, its name's baseline `baselineBelowCentre` below the caption's centre, as the host's
    /// geometry places it; then hands what was made, over the backgrounds given, and which of the plates held outlast
    /// it, to the completion on the main thread.
    static func capturePlates(baselineBelowCentre: CGFloat) -> LookCapturing {
        { jobs, backgrounds, held, done in
            capture(jobs, backgrounds: backgrounds, held: held, by: {
                await NamesRowPlates.capture(
                    displayID: $0, screen: $1, captions: $2, baselineBelowCentre: baselineBelowCentre)
            }, then: done)
        }
    }

    private static func capture(
        _ jobs: [LookJob], backgrounds: [String: String], held: [String: NativeCaptionLook],
        by screenCapture: @escaping ScreenCapturing,
        then done: @escaping @Sendable (CaptionLooks.Result, [LookReport]) -> Void
    ) {
        Task.detached(priority: .userInitiated) {
            var captured: [MissionControlCaptionLook.Captured?] = []
            for job in jobs {
                captured.append(await screenCapture(job.displayID, job.screen, job.captions))
            }
            let (result, reports) = MissionControlLabels.lookResult(
                of: jobs, captured: captured, backgrounds: backgrounds, held: held)
            DispatchQueue.main.async {
                done(result, reports)
            }
        }
    }

    /// What capturing `jobs`' screens found, over `backgrounds`, each job's capture `captured` in order, nil where it
    /// failed: every look found, the screens that failed, when each shot came back, which of the looks `held` outlast
    /// what was found, and each screen's report. Compares plates: off the main thread.
    static func lookResult(
        of jobs: [LookJob], captured: [MissionControlCaptionLook.Captured?], backgrounds: [String: String],
        held: [String: NativeCaptionLook] = [:]
    ) -> (CaptionLooks.Result, [LookReport]) {
        precondition(captured.count == jobs.count, "A capture brings back one screen for each job")
        var result = CaptionLooks.Result(backgrounds: backgrounds)
        var reports: [LookReport] = []
        for (job, captured) in zip(jobs, captured) {
            let screen = CaptionLooks.screenKey(job.screen)
            guard let captured else {
                result.failed.insert(screen)
                continue
            }
            result.found.merge(captured.looks) { $1 }
            result.taken[screen] = captured.taken
            if let report = captured.report { reports.append((screen, report)) }
        }
        result.outlasting = CaptionLooks.outlasting(held, by: result.found)
        return (result, reports)
    }

    /// Writes the looks in use on `screens` (`CaptionLooks.Keys.screen`) to disk, each with its background.
    private func keepLooks(on screens: Set<String>) {
        for info in environment.screens() {
            let screen = CaptionLooks.screenKey(info.frame)
            guard screens.contains(screen), let uuid = info.uuid, let looks = captionLooks.screenLooks(screen)
            else { continue }
            environment.kept.saveLooks(looks, BarKey.looks(display: uuid, screen: info.frame.size))
        }
    }

    /// Takes the looks read from disk at launch, for the screens as they are, over what they show now.
    func adoptLooks(_ stored: [String: CaptionLooks.ScreenLooks]) {
        let taken = captionLooks.adopt(
            stored, screens: environment.screens(), current: environment.backgrounds())
        record("caption looks kept from before: \(taken) taken")
        guard taken > 0 else { return }
        captionStrips.looksChanged()
        Self.log.log("Took \(taken) caption looks kept from before")
    }

    /// The bars whose captions are captured one by one: all but those known to magnify.
    static func barsCapturedByCaption(_ bars: [BarLayout], magnification: MagnificationPolicy) -> [BarLayout] {
        bars.filter { !magnification.magnifies($0) }
    }

    /// Keeps a capture's looks, but for the screens shot after the bars began to move. The bars are captured again
    /// after another rest when a screen was shot moving or failed, or a caption wasn't matched. A capture from an
    /// earlier session, landing after it ended, is kept for the screens shot before its session's bars moved, or it
    /// ended, that still show what they were shot over; never retried: its looks are for the sessions to come.
    fileprivate func finishCapture(
        _ capture: CaptionLooks.Capture, _ result: CaptionLooks.Result,
        reports: [(screen: String, report: CaptureReport)]
    ) {
        let late = capture.session != captionLooks.session
        let moved = CaptionLooks.screensShotMoving(
            result, movedAt: late ? lateMovedAt.removeValue(forKey: capture.session) : movedAt)
        let outcome = captionLooks.finish(capture, result, movedOn: moved)
        for (screen, report) in reports {
            record(report.line(attempt: capture.attempt, outcome: outcome, moved: moved.contains(screen)),
                   at: report.taken)
        }
        guard outcome != .stale else {
            let kept = captionLooks.finishLate(capture, result, movedOn: moved, showing: sessionBackgrounds)
            guard !kept.isEmpty else { return }
            captionStrips.looksChanged()
            keepLooks(on: kept)
            return
        }
        isCapturing = false
        if outcome == .kept || outcome == .retry {
            captionStrips.looksChanged()
            keepLooks(on: Set(capture.asked.map(\.screen)).subtracting(result.failed).subtracting(moved))
        }
        guard outcome != .kept else { return }
        capturedSignature = nil
        restingSince = environment.now()
        restingFrames = 1
        if environment.isDebuggingLooks() {
            let why = outcome == .moved ? "the bars moved while it ran" : "a screen failed or a caption moved"
            let next = capture.attempt < CaptionLooks.attemptLimit ? "capturing again after another rest"
                : "no attempts left for these bars"
            Self.log.log("Capture not all kept: \(why, privacy: .public); \(next, privacy: .public)")
        }
    }

    // MARK: - What the screens show behind the bars

    /// How often to read what the screens show behind their bars while Mission Control is closed.
    private static let backgroundsInterval: TimeInterval = 1

    /// Reads what the screens show behind their bars, at most every `backgroundsInterval`, for the native look.
    /// Never as Mission Control opens: each read asks another process, 1.5-5ms at rest and maybe much longer while
    /// the system is busy opening it, and nothing should hold up the labels' first frame.
    func readBackgroundsIfDue() {
        let now = environment.now()
        guard Self.backgroundsDue(at: now, readAt: closedBackgroundsReadAt, tracking: isTracking),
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
}

/// Lets a capture running off the main thread hand its looks back to the labels, which it only
/// touches on the main thread.
final class WeakOwner: @unchecked Sendable {
    weak var labels: MissionControlLabels?

    init(_ labels: MissionControlLabels) {
        self.labels = labels
    }
}
