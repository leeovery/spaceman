//
//  BarSource.swift
//  Spaceman
//
//  Every fact about the app that draws the Spaces Bar that the Mission Control labels' tracker asks, in one value.
//

import ApplicationServices
import Foundation

/// The host's facts as the tracker's environment carries them, made by `windowManager(tunedBy:through:)`. The tracker
/// and its reader ask these alone: the reader takes its Accessibility, its bar finding, its normaliser, its geometry
/// and its cadence from them, as the poll takes the same Accessibility and finding. A test changes any of them before
/// it makes the tracker and its reader, which take them as they are made: changed after, they change nothing.
struct BarSource {
    /// The host's app's bundle ID.
    var bundleID: String
    /// Where the host puts the bar's captions, thumbnails and buttons. It reads its tuning live from the defaults it
    /// was made with; give it other defaults by making it again.
    var geometry: WindowManagerGeometry
    /// How the host moves the bar where it reports only where the bar ends up, for the labels to replay.
    var motion: BarMotion
    /// The names row's close, started by a key or a click, as the labels of each style replay it; a style with none
    /// here replays `motion.close`.
    var keyedClose: [MissionControlLabelStyle: MotionTiming] = [:]
    /// How the host moves the bar under a trackpad swipe, and as it finishes one, for the labels to follow.
    var swipe: SwipeMotion
    /// The Accessibility the host's bars are read through: by the poll's look for Mission Control and by the reader
    /// alike.
    var ax: AXClient
    /// Where the host keeps its bars in its Accessibility, and how they are read there.
    var finding: BarFinding
    /// How the host's Accessibility frames of a bar's buttons become the rects the reader's layouts hold.
    var normaliser: RowNormaliser
    /// How often the reader measures the bars afresh while they rest, for reorders and renames.
    var measureInterval: TimeInterval
    /// The folders what the tracker keeps of the host's bars, from one run to the next, is filed in.
    var keptFolders: KeptFolders
    /// How the labels take the native look.
    var nativeLook: NativeLookTuning
}

extension BarSource {

    /// Whether the host, by its app's element, shows Mission Control, for the poll to start tracking it.
    func showsMissionControl(in app: AXUIElement) -> Bool {
        finding.showsMissionControl(app, ax)
    }
}

extension BarSource {

    /// WindowManager's: every motion of its bar answered, and the trackpad's swipes, filmed in `runs/swipe1`; its
    /// geometry tuned by `defaults`; its bars read through `ax` where it keeps them, its buttons' frames turned from
    /// centres into rects and its thumbnails at 15 desktops moved to where the film has them.
    static func windowManager(tunedBy defaults: UserDefaults, through ax: AXClient = AX()) -> BarSource {
        BarSource(
            bundleID: "com.apple.WindowManager",
            geometry: WindowManagerGeometry(tuning: defaults),
            motion: WindowManagerMotion.motion,
            keyedClose: [.nativeLook: WindowManagerMotion.closeInPlates,
                         .spaceColors: WindowManagerMotion.closeInColours],
            swipe: WindowManagerMotion.swipe,
            ax: ax,
            finding: .windowManager,
            normaliser: .windowManager,
            measureInterval: 0.5,
            keptFolders: .windowManager,
            nativeLook: .windowManager)
    }
}

/// How the labels take the native look: plates cut from a capture of each row, over its own captions.
struct NativeLookTuning {
    /// How long the bars rest, fully in and unchanged, before they are captured.
    var settle: TimeInterval
    /// How plates cover the captions of a bar, by its row; nil for a row whose labels are boxes.
    var shape: (BarLayout) -> PlateShape?
    /// How far below a label's middle the host's geometry puts the captions' baseline.
    var baselineBelowCentre: CGFloat

    /// WindowManager's: plates on the names row and under thumbnails at their full size, each row captured once it has
    /// rested 0.35s. Its Accessibility reports only where each motion ends, as it starts, and 0.35s is past the
    /// 298-329ms the keyboard's open takes to rest after Accessibility reports it (`macos27-bar.md`).
    static let windowManager = NativeLookTuning(
        settle: 0.35, shape: WindowManagerRow.plateShape, baselineBelowCentre: WindowManagerGeometry.labelAboveBaseline)
}
