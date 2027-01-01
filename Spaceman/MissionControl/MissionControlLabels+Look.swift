//
//  MissionControlLabels+Look.swift
//  Spaceman
//
//  When the bar has rested long enough to be captured for the native look, and what the screens show behind it.
//

import AppKit
import os

extension MissionControlLabels {

    /// Asks, once per launch, for the Screen Recording permission the native look needs.
    func requestCaptureAccessIfNeeded() {
        guard !requestedCaptureAccess, environment.needsScreenRecording() else { return }
        requestedCaptureAccess = true
        Self.log.log("Asking for Screen Recording, to match Mission Control's captions")
        environment.requestScreenRecording()
    }

    /// Readies the native look for a session on `screens`: the style is decided afresh, and each row is captured
    /// afresh.
    func beginLookSession(screens: [ScreenInfo]) {
        labelStyle = environment.labelStyle()
        restingSignature = nil
        let backgrounds = labelStyle != .nativeLook ? [:]
            : closedBackgrounds.isEmpty ? environment.backgrounds() : closedBackgrounds
        magnification.know(screens)
        guard labelStyle == .nativeLook else { return }
        bandCapture?.noteMotion(at: environment.now())
        recordBackgrounds(backgrounds, on: screens)
        plates.beginSession(on: screens, showing: backgrounds)
    }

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
        bandCapture?.noteMotion(at: environment.now())
    }

    /// Once the bars have rested, fully in and unchanged, as long as the host's native look asks, captures the rows
    /// whose labels take the native look: each session, and again when they change, as when hovering expands the
    /// thumbnails.
    func captureIfSettled(_ measured: [BarLayout], now: TimeInterval) {
        guard labelStyle == .nativeLook else { return }
        // Captions measured mid-slide sit off their resting places: wait for a measurement at rest.
        guard measured.allSatisfy({ abs($0.frame.minY - $0.screen.minY) < 0.5 }) else {
            noteMotion()
            return
        }
        let bars = measured.filter { !magnification.magnifies($0) && environment.looksNative($0) }
        let signature = Self.signature(of: bars)
        guard signature == restingSignature else {
            noteMotion()
            restingSignature = signature
            restingSince = now
            return
        }
        if let switched = backgroundSwitchedAt, now - switched < Self.switchSettle { return }
        if now - restingSince >= environment.source.nativeLook.settle { captureBandsIfDue(bars) }
    }

    /// How long after a switch to a space with another background the bars are left before they are captured, for the
    /// one to give way to the other. No film shows how long that takes, so it is longer than a switch.
    private static let switchSettle: TimeInterval = 1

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
