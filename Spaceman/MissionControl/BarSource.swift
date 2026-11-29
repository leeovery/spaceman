//
//  BarSource.swift
//  Spaceman
//
//  Every fact about the app that draws the Spaces Bar that the Mission Control labels' tracker asks, in one value.
//

import ApplicationServices
import Foundation

/// The host's facts, made from its `SpacesBarHost`, as the tracker's environment carries them: the tracker and its
/// reader ask these alone, and a test changes any of them.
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
    /// Makes the host's reader of its bars every frame, in the environment handed it; nil while the host has none.
    var makeReader: ((TrackerEnvironment) -> BarReader)?
    /// Makes how the host's bars are known to magnify, bars of thumbnails told by the geometry handed it.
    var makeMagnification: (BarGeometry) -> MagnificationPolicy
    /// How often the reader measures the bars afresh while they rest.
    var measureInterval: TimeInterval
    /// The folders what earlier runs kept is filed in.
    var keptFolders: KeptFolders
}

extension BarSource {

    /// `host`'s, its geometry tuned by `defaults`, each of its answers not yet measured told to `report` if given, its
    /// bars and its Mission Control found through `ax`.
    init(
        host: SpacesBarHost, tunedBy defaults: UserDefaults, through ax: AXClient = AX(),
        reportingUnmeasured report: (@Sendable (_ answer: String, _ step: String) -> Void)? = nil
    ) {
        self.init(
            bundleID: host.bundleID,
            features: host.features,
            geometry: report.map { host.geometry(tunedBy: defaults, reportingUnmeasured: $0) }
                ?? host.geometry(tunedBy: defaults),
            motion: host.motion,
            bars: { host.bars(in: $0, through: ax) },
            showsMissionControl: { host.showsMissionControl(in: $0, through: ax) },
            makeReader: host.readerFactory,
            makeMagnification: host.magnification(tellingBarsBy:),
            measureInterval: host.measureInterval,
            keptFolders: host.keptFolders)
    }
}
