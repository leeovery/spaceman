//
//  DockGeometry.swift
//  Spaceman
//
//  The Dock's Spaces Bar's geometry, as measured on macOS 26.
//

import AppKit

/// The Dock's Spaces Bar, as measured on macOS 26.7. Its Accessibility frames are each thumbnail's or name's own, from
/// their top-left corners, and the bar's frame slides up with it as it goes.
struct DockGeometry: BarGeometry {

    // MARK: Captions

    /// Each caption under its own button, whatever the rest of the row.
    func captionCentres(below frames: [CGRect], labelHeight: CGFloat) -> [CGPoint] {
        frames.map { captionCentre(below: $0, labelHeight: labelHeight) }
    }

    /// Where the Dock's caption sits under a thumbnail with frame `frame`, for a label `labelHeight` tall: 18pt below
    /// a name (~24pt high), 8pt below a thumbnail (~77pt high), a button under 40pt tall being a name.
    func captionCentre(below frame: CGRect, labelHeight: CGFloat) -> CGPoint {
        let gapToCaption: CGFloat = frame.height < 40 ? 18 : 8
        return CGPoint(x: frame.midX, y: frame.maxY + gapToCaption + labelHeight / 2)
    }

    /// macOS draws the thumbnails centred down the bar and as tall for their width as their screen, the current
    /// space's in a border `currentBorder` outside it, which a plate keeps a point clear of. Filmed on macOS 26.7: at
    /// their smallest, 126.7pt wide, the thumbnails ran 37-109pt below the 146pt bar's top; the current space's at its
    /// largest, 160pt wide, ran 28-118pt, its border to 122pt, and macOS's caption's ink below 127pt.
    func plateCeiling(underThumbnailWidth thumbnailWidth: CGFloat, barHeight: CGFloat, screen: CGSize, current: Bool)
        -> CGFloat {
        guard screen.width > 0 else { return 0 }
        let bottom = (barHeight + thumbnailWidth * screen.height / screen.width) / 2
        return current ? bottom + Self.currentBorder + 1 : bottom
    }

    static let currentBorder: CGFloat = 4

    // MARK: The bar

    /// Bars taller than this show thumbnails. A names row 72pt tall, as on a built-in display, counts as thumbnails.
    static let expandedBarHeight: CGFloat = 60

    func showsThumbnails(_ bar: BarLayout) -> Bool {
        bar.frame.height > Self.expandedBarHeight
    }

    /// How far a Dock Spaces Bar has slid up off its screen, as a fraction of its height:
    /// 0 at rest, 1 entirely above the screen's top edge.
    ///
    /// While a trackpad swipe opens or closes Mission Control, the Dock reports the bar's position
    /// as it slides, in step with the fingers and through the Dock's own finishing animation.
    /// Keyboard opens and closes report only the end position. Measured on macOS 26.7 on two
    /// displays.
    func retraction(bar: CGRect, screen: CGRect) -> CGFloat {
        guard bar.height > 0 else { return 0 }
        return min(max((screen.minY - bar.minY) / bar.height, 0), 1)
    }

    /// The bar's own height: the Dock slides it up until its bottom edge reaches its screen's top.
    func travel(ofBar bar: CGRect) -> CGFloat {
        bar.height
    }

    // MARK: Hover

    /// Over the bar while the pointer is within its height and the span of a thumbnail `hoveredThumbnail(_:at:)`
    /// finds under it, always on one: the Dock has no gap in which none is hovered.
    func hover(on bar: BarLayout, pointer: CGPoint) -> BarHover {
        let top = bar.screen.minY
        guard (top...(top + bar.frame.height)).contains(pointer.y),
              let place = Self.hoveredThumbnail(bar.buttons.map(\.frame), at: pointer.x)
        else { return .off }
        return .over(place)
    }

    /// The middle of each gap, from the thumbnail before it to the one after.
    func hoverPasses(on bar: BarLayout) -> [HoverPass] {
        let frames = bar.buttons.map(\.frame)
        return frames.indices.dropLast().map {
            HoverPass(x: Self.gapMiddle(after: $0, in: frames), from: $0, to: $0 + 1)
        }
    }

    /// macOS moves its caption the instant the pointer crosses where the hover passes on, and a label drawn from the
    /// pointer reaches the screen up to two frames later: so the pointer is two frames ahead, a moving one shows both
    /// thumbnails' labels at least 3 points either side, and the label the hover left stays two frames more.
    var hoverLag: HoverLag {
        HoverLag(framesBehind: 2, leastReach: 3, keptFrames: 2)
    }

    /// The thumbnail of `frames`, left to right, whose span out to the middle of the gap on each side
    /// holds `x`. macOS moves the caption on as the pointer crosses the middle of a gap: from there on it
    /// is the next thumbnail's. The end thumbnails' spans reach as far outwards, half the bar's gap past their
    /// outer edges; past those, none.
    static func hoveredThumbnail(_ frames: [CGRect], at x: CGFloat) -> Int? {
        guard let first = frames.first, let last = frames.last,
              first.minX - gap(frames.prefix(2)) / 2 <= x, x < last.maxX + gap(frames.suffix(2)) / 2
        else { return nil }
        return frames.indices.dropLast().first { x < gapMiddle(after: $0, in: frames) } ?? frames.endIndex - 1
    }

    /// The middle of the gap between the thumbnail at `index` of `frames` and the next.
    private static func gapMiddle(after index: Int, in frames: [CGRect]) -> CGFloat {
        (frames[index].maxX + frames[index + 1].minX) / 2
    }

    /// The gap between the two thumbnails of `pair`: none for a lone thumbnail.
    private static func gap(_ pair: ArraySlice<CGRect>) -> CGFloat {
        guard pair.count == 2, let left = pair.first, let right = pair.last else { return 0 }
        return max(0, right.minX - left.maxX)
    }

    // MARK: Buttons on the thumbnails

    /// How far from a thumbnail's top-left corner a click counts as on its close button.
    static let closeCornerReach: CGFloat = 14

    /// The close button the Dock shows at a hovered thumbnail's top-left corner, the first thumbnail's whose corner
    /// is within `closeCornerReach`; none on a bar of names.
    func closeButton(on bar: BarLayout, clickedAt point: CGPoint) -> Int? {
        guard showsThumbnails(bar) else { return nil }
        let reach = Self.closeCornerReach
        return bar.buttons.firstIndex { abs(point.x - $0.frame.minX) <= reach && abs(point.y - $0.frame.minY) <= reach }
    }

    // MARK: Where the Dock puts the thumbnails

    /// In the middle of the screen, as the Dock settles them.
    func centred(_ bar: BarLayout) -> BarLayout {
        guard let first = bar.buttons.first?.frame, let last = bar.buttons.last?.frame else { return bar }
        return bar.offsetBy(dx: ((bar.screen.maxX - last.maxX) - (first.minX - bar.screen.minX)) / 2)
    }

    /// Filling the screen, they keep the gaps between them in proportion and the same margin at each end, narrowing
    /// as desktops are added; with room to spare they keep their size. Measured on macOS 26.7 with 14 and 15 desktops
    /// on a 2560-point screen.
    func predictedCentres(
        count: Int, shown: Int, screenMinX: CGFloat, screenWidth: CGFloat, width: CGFloat, spacing: CGFloat
    ) -> [CGFloat] {
        guard count > 0, shown > 0, width > 0 else { return [] }
        let gapRatio = max(spacing - width, 0) / width
        // The margin at each end of the strip it came from, if it filled the screen.
        let margin = (screenWidth - (CGFloat(shown - 1) * spacing + width)) / 2
        let fills = margin <= Self.fullStripMargin + Self.fullStripSlack
        let fitted = (screenWidth - 2 * min(margin, Self.fullStripMargin + Self.fullStripSlack))
            / (CGFloat(count) + CGFloat(count - 1) * gapRatio)
        let newWidth = fills ? fitted : min(width, fitted)
        let newSpacing = newWidth * (1 + gapRatio)
        let first = screenMinX + screenWidth / 2 - CGFloat(count - 1) * newSpacing / 2
        return (0..<count).map { first + CGFloat($0) * newSpacing }
    }

    /// The margin at each end of a strip of thumbnails that fills the screen, as measured.
    private static let fullStripMargin: CGFloat = 77.5
    private static let fullStripSlack: CGFloat = 8

    // MARK: A thumbnail dragged

    /// The Dock reckons the dragged thumbnail from where the pointer is as the drag starts, a few points on from the
    /// press, keeping `dragHold` of the pointer's distance from its middle.
    func grabOffset(pointerX: CGFloat, thumbnailMidX: CGFloat) -> CGFloat {
        (pointerX - thumbnailMidX) * Self.dragHold
    }

    /// The Dock moves a thumbnail aside once the dragged one's reckoned middle crosses `makeRoomLead` right of its
    /// middle, whichever way the drag goes.
    func dragGap(from gap: Int, centres: [CGFloat], middleX: CGFloat) -> Int {
        guard centres.count > 1 else { return gap }
        let crossing = middleX - Self.makeRoomLead
        var gap = min(max(gap, 0), centres.count - 1)
        while gap + 1 < centres.count, crossing > centres[gap + 1] { gap += 1 }
        while gap > 0, crossing < centres[gap - 1] { gap -= 1 }
        return gap
    }

    /// How far right of a thumbnail's middle, in points, the Dock's reckoning of another dragged over it
    /// comes for the Dock to move it aside, whichever way the drag goes: 25-28 on macOS 26.7, over nine
    /// filmed moves with the thumbnails 162 and 174 apart.
    static let makeRoomLead: CGFloat = 26

    /// How much of the pointer's distance from a picked-up thumbnail's middle, as the drag starts, the
    /// Dock keeps between the pointer and its reckoning of the thumbnail's middle: fitted on macOS 26.7 to
    /// drags held 2 to 52 points off the middle, to within about 2 points.
    static let dragHold: CGFloat = 0.82
}
