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
/// `windowManager(tunedBy:through:reportingUnmeasured:)`. The tracker asks these alone. Its reader takes the geometry
/// and the cadence from them, but finds the bars as the Dock keeps them (R45). A test changes any of them before it
/// makes the tracker: `makeReader`, `makeMagnification` and `measureInterval` are read only as the tracker and its
/// reader are made, so changed after, they change nothing.
struct BarSource {
    /// The host's app's bundle ID.
    var bundleID: String
    /// Which of the tracker's features are on.
    var features: BarFeatures
    /// Where the host puts the bar's captions, thumbnails and buttons. It reads its tuning live from the defaults it
    /// was made with; give it other defaults by making it again.
    var geometry: BarGeometry
    /// How the host moves the bar where it reports only where the bar ends up, for the labels to replay.
    var motion: BarMotion
    /// The host's Spaces Bars, by its app's element, as the poll draws them at rest.
    var bars: (AXUIElement) -> [AXUIElement]
    /// Whether the host, by its app's element, shows Mission Control, for the poll to start tracking it.
    var showsMissionControl: (AXUIElement) -> Bool
    /// How the host's Accessibility frames of a bar's buttons become the rects the reader's layouts hold.
    var normaliser: RowNormaliser
    /// Makes the host's reader of its bars every frame, in the environment handed it; nil while the host has none.
    var makeReader: ((TrackerEnvironment) -> BarReader)?
    /// Makes how the host's bars are known to magnify, bars of thumbnails told by the geometry handed it.
    var makeMagnification: (BarGeometry) -> MagnificationPolicy
    /// How often the reader measures the bars afresh while they rest, for reorders and renames.
    var measureInterval: TimeInterval
}

extension BarSource {

    /// The Dock's, up to macOS 26: every feature on, its geometry and motion as measured on 26.7, its bars and its
    /// Mission Control found through `ax`, read every frame by `DockReader`, measured afresh twice a second, and which
    /// bars magnify learned, and kept across runs.
    static func dock(through ax: AXClient = AX()) -> BarSource {
        let dock = SpacesBarHost.dock
        return BarSource(
            bundleID: dock.bundleID,
            features: .all,
            geometry: DockGeometry(),
            motion: DockMotion.motion,
            bars: { dock.bars(in: $0, through: ax) },
            showsMissionControl: { dock.showsMissionControl(in: $0, through: ax) },
            normaliser: .identity,
            makeReader: { DockReader(environment: $0) },
            makeMagnification: { BarMagnification(geometry: $0) },
            measureInterval: 0.5)
    }

    /// WindowManager's, from macOS 27: no feature on yet; its geometry tuned by `defaults`, each of its answers asked
    /// that isn't yet measured told to `report` with the step that films it; its bars and its Mission Control found
    /// through `ax`. Its frames are taken as they are until its reader is made: they are to be turned from centres
    /// into rects, the bar's own frame apart, and its thumbnails at 15 desktops moved to where the film has them. No
    /// reader yet (R44). Which bars magnify is learned as on the Dock, never asked on 27 without per-frame tracking,
    /// and undecided (R3). Its cadence is the Dock's, unmeasured (R51).
    static func windowManager(
        tunedBy defaults: UserDefaults, through ax: AXClient = AX(),
        reportingUnmeasured report: @escaping @Sendable (_ answer: String, _ step: String) -> Void = {
            WindowManagerGeometry.flagUnmeasured($0, step: $1)
        }
    ) -> BarSource {
        let windowManager = SpacesBarHost.windowManager
        return BarSource(
            bundleID: windowManager.bundleID,
            features: [],
            geometry: WindowManagerGeometry(tuning: defaults, reportUnmeasured: report),
            motion: WindowManagerMotion.motion,
            bars: { windowManager.bars(in: $0, through: ax) },
            showsMissionControl: { windowManager.showsMissionControl(in: $0, through: ax) },
            normaliser: .identity,
            makeReader: nil,
            makeMagnification: { BarMagnification(geometry: $0) },
            measureInterval: 0.5)
    }
}

extension SpacesBarHost {

    /// The host's bar source, its geometry tuned by `defaults` where it has tuning, its bars found through `ax`.
    func source(tunedBy defaults: UserDefaults, through ax: AXClient = AX()) -> BarSource {
        switch self {
        case .dock: return .dock(through: ax)
        case .windowManager: return .windowManager(tunedBy: defaults, through: ax)
        }
    }
}
