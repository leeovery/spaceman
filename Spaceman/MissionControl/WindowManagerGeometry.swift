//
//  WindowManagerGeometry.swift
//  Spaceman
//
//  WindowManager's Spaces Bar's geometry on macOS 27, as far as it has been measured.
//

import AppKit

/// WindowManager's Spaces Bar on macOS 27. Its Accessibility frames have each button's centre for their origin, not a
/// corner. Only where the poll draws the labels of a bar at rest is answered yet; every other answer is not yet
/// measured, and stops the app if asked: only features off on WindowManager ask, and the step of the macOS 27 port
/// that films each turns it on and answers it here.
struct WindowManagerGeometry: BarGeometry {

    /// Where the hidden tuning key `missionControlCaptionOffset` is read, which moves the captions off `captionDrop`.
    let tuning: UserDefaults

    /// How far below a button's centre its caption sits, measured by ActiveSpace on macOS 27.0.
    static let captionDrop: CGFloat = 53

    // MARK: Captions

    /// `captionDrop` below the button's centre, or as far as the tuning key says, read each time.
    func captionCentre(below frame: CGRect, labelHeight: CGFloat) -> CGPoint {
        let offset = tuning.object(forKey: "missionControlCaptionOffset") as? Double
        return CGPoint(x: frame.minX, y: frame.minY + (offset.map { CGFloat($0) } ?? Self.captionDrop))
    }

    func plateCeiling(underThumbnailWidth thumbnailWidth: CGFloat, barHeight: CGFloat, screen: CGSize, current: Bool)
        -> CGFloat {
        Self.notYetMeasured(until: "D1, the native look")
    }

    // MARK: The bar

    func showsThumbnails(_ bar: BarLayout) -> Bool {
        Self.notYetMeasured(until: "B1, the bar at rest, per frame")
    }

    func retraction(bar: CGRect, screen: CGRect) -> CGFloat {
        Self.notYetMeasured(until: "B2, the closes")
    }

    func travel(ofBar bar: CGRect) -> CGFloat {
        Self.notYetMeasured(until: "B2, the closes")
    }

    // MARK: Hover

    func hoveredThumbnail(on bar: BarLayout, pointer: CGPoint) -> Int? {
        Self.notYetMeasured(until: "B1, the bar at rest, per frame")
    }

    func hoverBoundaries(on bar: BarLayout) -> [CGFloat] {
        Self.notYetMeasured(until: "B1, the bar at rest, per frame")
    }

    // MARK: Buttons on the thumbnails

    func closesDesktop(clickedAt point: CGPoint, thumbnail: CGRect) -> Bool {
        Self.notYetMeasured(until: "E, desktops added and removed")
    }

    // MARK: Where WindowManager puts the thumbnails

    func centred(_ bar: BarLayout) -> BarLayout {
        Self.notYetMeasured(until: "B4, the grow and slide-back at 15")
    }

    func predictedCentres(
        count: Int, shown: Int, screenMinX: CGFloat, screenWidth: CGFloat, width: CGFloat, spacing: CGFloat
    ) -> [CGFloat] {
        Self.notYetMeasured(until: "E, desktops added and removed")
    }

    // MARK: A thumbnail dragged

    func grabOffset(pointerX: CGFloat, thumbnailMidX: CGFloat) -> CGFloat {
        Self.notYetMeasured(until: "E, drags")
    }

    func dragGap(from gap: Int, centres: [CGFloat], middleX: CGFloat) -> Int {
        Self.notYetMeasured(until: "E, drags")
    }

    /// An answer no film of WindowManager has given yet, asked for by `question`: `step` films it.
    private static func notYetMeasured(_ question: String = #function, until step: String) -> Never {
        preconditionFailure("WindowManager's \(question) is not yet measured: step \(step) films it")
    }
}
