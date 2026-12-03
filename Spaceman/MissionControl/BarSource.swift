//
//  BarSource.swift
//  Spaceman
//
//  Every fact about the app that draws the Spaces Bar that the Mission Control labels' tracker asks, in one value,
//  each host's written once.
//

import ApplicationServices
import Foundation

/// The host's facts as the tracker's environment carries them, made by `dock(through:)` or
/// `windowManager(tunedBy:through:reportingUnmeasured:)`. The tracker and its reader ask these alone: the reader takes
/// its Accessibility, its bar finding, its normaliser, its geometry and its cadence from them, as the poll takes the
/// same Accessibility and finding, and the tracker the window server's events it listens for. A test changes any of
/// them before it makes the tracker and its reader, which take them as they are made: changed after, they change
/// nothing.
struct BarSource {
    /// The host's app's bundle ID.
    var bundleID: String
    /// Which of the tracker's features are on.
    var features: BarFeatures
    /// The window server's events that announce the host's Mission Control, listened for with `windowServerEvents`.
    var events: MissionControlEvents
    /// Where the host puts the bar's captions, thumbnails and buttons. It reads its tuning live from the defaults it
    /// was made with; give it other defaults by making it again.
    var geometry: BarGeometry
    /// How the host moves the bar where it reports only where the bar ends up, for the labels to replay.
    var motion: BarMotion
    /// How the host moves the bar under a trackpad swipe, and as it finishes one, for the labels to follow.
    var swipe: SwipeMotion
    /// The Accessibility the host's bars are read through: by the poll's look for Mission Control and by the reader
    /// alike.
    var ax: AXClient
    /// Where the host keeps its bars in its Accessibility, and how they are read there.
    var finding: BarFinding
    /// How the host's Accessibility frames of a bar's buttons become the rects the reader's layouts hold.
    var normaliser: RowNormaliser
    /// Makes the host's reader of its bars every frame, in the environment handed it; nil while the host has none.
    var makeReader: ((TrackerEnvironment) -> BarReader)?
    /// Makes how the host's bars are known to magnify, bars of thumbnails told by the geometry handed it.
    var makeMagnification: (BarGeometry) -> MagnificationPolicy
    /// How often the reader measures the bars afresh while they rest, for reorders and renames.
    var measureInterval: TimeInterval
    /// How the host's names row is watched on screen, for the labels to correct the motions they replay by; nil where
    /// it isn't.
    var screenWatch: ScreenWatch?
    /// The folders what the tracker keeps of the host's bars, from one run to the next, is filed in.
    var keptFolders: KeptFolders
    /// How the host's labels take the native look, where `nativeLook` is on.
    var nativeLook: NativeLookTuning
}

extension BarSource {

    /// Whether the host, by its app's element, shows Mission Control, for the poll to start tracking it.
    func showsMissionControl(in app: AXUIElement) -> Bool {
        finding.showsMissionControl(app, ax)
    }
}

extension BarSource {

    /// The Dock's, up to macOS 26: every feature on, its Mission Control's start and end announced, its geometry and
    /// motion as measured on 26.7, its bars read through `ax` where it keeps them, their frames taken as they are,
    /// every frame by a `SpacesBarReader`, measured afresh twice a second, and which bars magnify learned, and kept
    /// across runs in the folders every run used. Its bar isn't watched on screen: its reports follow it.
    static func dock(through ax: AXClient = AX()) -> BarSource {
        let dock = SpacesBarHost.dock
        return BarSource(
            bundleID: dock.bundleID,
            features: .all,
            events: .dock,
            geometry: DockGeometry(),
            motion: DockMotion.motion,
            swipe: DockMotion.swipe,
            ax: ax,
            finding: dock.finding,
            normaliser: .identity,
            makeReader: { SpacesBarReader(environment: $0) },
            makeMagnification: { BarMagnification(geometry: $0) },
            measureInterval: 0.5,
            screenWatch: nil,
            keptFolders: .dock,
            nativeLook: .dock)
    }

    /// WindowManager's, from macOS 27: tracked every frame, every motion of its bar answered, with the window
    /// server's one event for Mission Control opening and closing and the trackpad's swipes, filmed in `runs/swipe1`;
    /// the native look on its names row, as stage 0 of `tools/measure/notes/native-look-27.md` measured it; the clicks,
    /// drags and the native look under thumbnails off until each is filmed; its geometry tuned by `defaults`, each of
    /// its answers asked that isn't yet measured told to `report` with the step that films it; its bars read through
    /// `ax` where it keeps them, its buttons' frames turned from centres into rects and its thumbnails at 15 desktops
    /// moved to where the film has them, every frame by a `SpacesBarReader`. Which bars magnify is learned as on the
    /// Dock: AX at 16 reports even widths once the pointer leaves, so no reading alone tells. Its cadence is the
    /// Dock's, unmeasured on 27; what is kept is filed apart from the Dock's. Its names row is watched on screen by
    /// what `makeWatcher` makes, where it makes one, as its Accessibility reports only where each motion ends.
    static func windowManager(
        tunedBy defaults: UserDefaults, through ax: AXClient = AX(),
        watchedBy makeWatcher: (() -> BarWatching)? = { BarWatcher() },
        reportingUnmeasured report: @escaping @Sendable (_ answer: String, _ step: String) -> Void = {
            WindowManagerGeometry.flagUnmeasured($0, step: $1)
        }
    ) -> BarSource {
        let windowManager = SpacesBarHost.windowManager
        return BarSource(
            bundleID: windowManager.bundleID,
            features: [.perFrameTracking, .swipes, .windowServerEvents, .nativeLook],
            events: .windowManager,
            geometry: WindowManagerGeometry(tuning: defaults, reportUnmeasured: report),
            motion: WindowManagerMotion.motion,
            swipe: WindowManagerMotion.swipe,
            ax: ax,
            finding: windowManager.finding,
            normaliser: .windowManager,
            makeReader: { SpacesBarReader(environment: $0) },
            makeMagnification: { BarMagnification(geometry: $0) },
            measureInterval: 0.5,
            screenWatch: makeWatcher.map(ScreenWatch.init),
            keptFolders: .windowManager,
            nativeLook: .windowManager)
    }
}

/// How a host's names row is watched on screen, for the labels to correct their motion model by where it really is.
struct ScreenWatch {
    /// Makes the watcher.
    var makeWatcher: () -> BarWatching
}

/// How a host's labels take the native look: how its bars are captured and their captions matched, how long they rest
/// first, and what a caption with no look yet shows.
struct NativeLookTuning {

    /// How long the bars rest, fully in and unchanged, before they are captured.
    enum Settle: Equatable {
        /// For this long.
        case resting(TimeInterval)
        /// For this many display frames.
        case frames(Int)

        /// Whether bars resting for `time`, over `frames` display frames, have rested long enough.
        func isSettled(restingFor time: TimeInterval, frames: Int) -> Bool {
            switch self {
            case .resting(let least): return time >= least
            case .frames(let least): return frames >= least
            }
        }
    }

    /// Captures each job's screen and matches its captions, off the main thread: the live environment's
    /// `captureLooks`.
    var capture: MissionControlLabels.LookCapturing
    /// How long the bars rest where only the host's Accessibility reports them, and where the watch on the screen also
    /// streams the row, its sightings showing it still at rest throughout.
    var settle: Settle
    var watchedSettle: Settle
    /// Whether a caption with no look yet leaves its native caption showing while one may still arrive, for
    /// `CaptionLooks.lookWait` of the bars at rest. Otherwise it is drawn as a box until the session ends, so no label
    /// turns from a box into a look before the eye, and no "Desktop N" shows waiting for a capture.
    var awaitsLooks: Bool

    /// The Dock's on macOS 26: each caption found and matched in the pixels once the bars have rested 0.3s, as the
    /// Dock reports where its timed animations end as they start, and they run up to about 0.27s (opening, thumbnails
    /// growing under the pointer), so a bar it reports at rest can still be moving.
    static let dock = NativeLookTuning(
        capture: MissionControlLabels.captureLooks, settle: .resting(0.3), watchedSettle: .resting(0.3),
        awaitsLooks: true)
    /// WindowManager's on macOS 27: a plate for each caption on the names row, once the row is at rest. Its
    /// Accessibility reports only where each motion ends, as it starts: where the watch streams, the watch has the row
    /// where it really is, and two frames of it at rest do; where nothing watches, 0.35s, past the 298-329ms the
    /// keyboard's open takes to rest after Accessibility reports it (`macos27-bar.md`). Each name sits on the baseline
    /// its geometry places the caption by.
    static let windowManager = NativeLookTuning(
        capture: MissionControlLabels.capturePlates(baselineBelowCentre: WindowManagerGeometry.labelAboveBaseline),
        settle: .resting(0.35), watchedSettle: .frames(2), awaitsLooks: false)
}

extension SpacesBarHost {

    /// The host's bar source, its geometry tuned by `defaults` where it has tuning, its bars read through the system's
    /// Accessibility.
    func source(tunedBy defaults: UserDefaults) -> BarSource {
        switch self {
        case .dock: return .dock()
        case .windowManager: return .windowManager(tunedBy: defaults)
        }
    }
}
