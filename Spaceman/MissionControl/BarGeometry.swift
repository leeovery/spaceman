//
//  BarGeometry.swift
//  Spaceman
//
//  Where the host of Mission Control's Spaces Bar puts what the labels follow: captions, thumbnails and the buttons
//  on them.
//

import AppKit

/// The Spaces Bar's geometry as its host lays it out, in AX coordinates: origin at the top-left of the primary display,
/// y down. Where captions sit, which bar shows thumbnails, how far the labels lift with the bar, which thumbnail the
/// pointer hovers, where a thumbnail's close button is, and where the host puts its thumbnails. The tracker asks these
/// of the environment's geometry and of nothing else, and so does the reader of the host's bars; each host answers as
/// it was measured on it, and an answer not yet measured on a host is said so in its own.
///
/// Every frame it is given is a rect on screen, as a `BarLayout` holds it on every host: a thumbnail's or a name's
/// frame its own, the bar's its group's. Whether a host's Accessibility frames are corners or centres is its reader's
/// business, which turns them into rects before anything else sees them, so the shared middles, hit tests and
/// containment are right everywhere. So is any correction of where a host's Accessibility puts its thumbnails against
/// where they show, such as WindowManager's at 15 desktops: there the film has them at AX − (0.25 + 0.5·n) for Desktop
/// n, which its reader corrects in step B1.
protocol BarGeometry: Sendable {

    // MARK: Captions

    /// Where the captions sit under a row of buttons with frames `frames`, left to right, one each, for a label
    /// `labelHeight` tall: the whole row, as a host can place a caption by the others.
    func captionCentres(below frames: [CGRect], labelHeight: CGFloat) -> [CGPoint]

    /// How far below a magnifying bar's top, the bar `barHeight` tall on a screen of `screen`'s size, a label's plate
    /// may start under a thumbnail `thumbnailWidth` wide without cutting into it, its space `current` or not.
    func plateCeiling(underThumbnailWidth thumbnailWidth: CGFloat, barHeight: CGFloat, screen: CGSize, current: Bool)
        -> CGFloat

    // MARK: The bar

    /// Whether `bar` shows thumbnails, not the row of names.
    func showsThumbnails(_ bar: BarLayout) -> Bool

    /// How far a bar with frame `bar` has slid up off `screen`, as a fraction of its travel: 0 at rest, 1 gone.
    func retraction(bar: CGRect, screen: CGRect) -> CGFloat

    /// How far the labels of a bar with frame `bar` rise as it slides from rest to gone.
    func travel(ofBar bar: CGRect) -> CGFloat

    // MARK: Hover

    /// Whether the pointer at `pointer` is over `bar`, and on which thumbnail there, if any: the one whose caption
    /// shows on a bar that magnifies.
    func hover(on bar: BarLayout, pointer: CGPoint) -> BarHover

    /// Every point across `bar` where the hover passes on, one entry each, left to right, with the places either side.
    func hoverPasses(on bar: BarLayout) -> [HoverPass]

    // MARK: Buttons on the thumbnails

    /// The place of the thumbnail of `bar`'s whose close button a click at `point` is on; nil for none.
    func closeButton(on bar: BarLayout, clickedAt point: CGPoint) -> Int?

    // MARK: Where the host puts the thumbnails

    /// `bar` with its thumbnails where the host settles them.
    func centred(_ bar: BarLayout) -> BarLayout

    /// Where the host puts the middles of `count` thumbnails on a screen, from a strip of `shown` thumbnails `width`
    /// wide and `spacing` apart.
    func predictedCentres(
        count: Int, shown: Int, screenMinX: CGFloat, screenWidth: CGFloat, width: CGFloat, spacing: CGFloat
    ) -> [CGFloat]

    // MARK: A thumbnail dragged

    /// How far the pointer at `pointerX` is across from where the host reckons the middle of the thumbnail it picks up,
    /// whose middle is at `thumbnailMidX`.
    func grabOffset(pointerX: CGFloat, thumbnailMidX: CGFloat) -> CGFloat

    /// Where a dragged thumbnail goes, its place having been `gap`, with its middle reckoned at `middleX` over
    /// thumbnails with middles at `centres`, left to right.
    func dragGap(from gap: Int, centres: [CGFloat], middleX: CGFloat) -> Int
}

/// Where the pointer is against a bar, as its host's hover rule has it.
enum BarHover: Equatable {
    /// Off the bar: no thumbnail's caption shows, nor any beside where the hover passes on.
    case off
    /// Over the bar, on the thumbnail at the place given, or on none, as between two pictures.
    case over(Int?)
}

/// A point `x` across a bar where the hover passes from the thumbnail at the place `from`, on its left, to the one at
/// `to`, on its right; either nil where the hover passes to or from no thumbnail, as at the edge of a picture with a
/// gap beside it in which none is hovered.
struct HoverPass: Equatable {
    let x: CGFloat
    let from: Int?
    let to: Int?
}
