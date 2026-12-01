//
//  BarLayout.swift
//  Spaceman
//
//  The Spaces Bar as measured: each bar's thumbnails and captions, its screen, and the
//  changes to its desktops the labels follow.
//

import AppKit
import ApplicationServices

/// One Spaces Bar's captions, measured once and then moved with the bar. Its frames are rects on screen whatever
/// the host: the bar's its group's, never the union of its buttons, and each thumbnail's or name's its own.
struct BarLayout {
    /// The bar and its first thumbnail; nil when carried over from an earlier session.
    let bar: AXUIElement?
    let firstButton: AXUIElement?
    /// Where the bar was when measured.
    let frame: CGRect
    /// Where Accessibility had the first thumbnail across when measured: its raw position, never its rect's, which a
    /// host's frames may have been moved to make, so a shift is told by Accessibility's positions alone.
    var firstButtonX: CGFloat?
    /// The bar's screen, in AX coordinates, and its display.
    let screen: CGRect
    let displayID: CGDirectDisplayID
    var captions: [Caption]
    /// The bar's list of thumbnails, which knows the selected one, and each thumbnail's title and frame.
    var list: AXUIElement?
    var buttons: [(element: AXUIElement, title: String, frame: CGRect)] = []
    /// Each thumbnail's space, in the thumbnails' order, labelled or not; empty when they didn't match.
    var spaceIDs: [String] = []
    /// The last thumbnail and where Accessibility had it across, raw as `firstButtonX` is, to tell the thumbnails
    /// sliding together from other changes.
    var lastButton: AXUIElement?
    var lastButtonX: CGFloat?
    /// The button that adds a desktop, in the screen's top corner.
    var addButton: CGRect?

    /// This layout with its thumbnails and captions `dx` further across.
    func offsetBy(dx: CGFloat) -> BarLayout {
        var moved = self
        moved.firstButtonX = firstButtonX.map { $0 + dx }
        moved.lastButtonX = lastButtonX.map { $0 + dx }
        moved.buttons = buttons.map { ($0.element, $0.title, $0.frame.offsetBy(dx: dx, dy: 0)) }
        moved.captions = captions.map { caption in
            var moved = caption
            moved.centre.x += dx
            return moved
        }
        return moved
    }

    /// This layout with the bar at rest, for showing before the host reports a bar.
    func atRest() -> BarLayout {
        let shift = screen.minY - frame.minY
        return BarLayout(
            bar: nil,
            firstButton: nil,
            frame: frame.offsetBy(dx: 0, dy: shift),
            firstButtonX: nil,
            screen: screen,
            displayID: displayID,
            captions: captions.map { caption in
                var moved = caption
                moved.centre.y += shift
                return moved
            },
            buttons: buttons.map { ($0.element, $0.title, $0.frame.offsetBy(dx: 0, dy: shift)) },
            spaceIDs: spaceIDs,
            addButton: addButton?.offsetBy(dx: 0, dy: shift))
    }

    /// `bar`'s labels at the places of this layout's thumbnails, for a bar with as many, placed by `geometry`, a label
    /// being `labelHeight` tall: each space's label goes to its thumbnail's place in `bar`, which may have been
    /// reordered since this was seen.
    func placing(_ bar: BarLayout, geometry: BarGeometry, labelHeight: CGFloat) -> BarLayout {
        var placed = self
        placed.spaceIDs = bar.spaceIDs
        let centres = geometry.captionCentres(below: buttons.map(\.frame), on: frame, labelHeight: labelHeight)
        placed.captions = bar.captions.compactMap { caption in
            guard centres.indices.contains(caption.index) else { return nil }
            var moved = caption
            moved.centre = centres[caption.index]
            moved.maxWidth = CaptionMatcher.labelWidth(
                at: caption.index, centres: centres, fallbackWidth: buttons.first?.frame.width ?? 0)
            return moved
        }
        return placed
    }

    /// This layout with its thumbnails where Accessibility now has them, `raw`, re-read as magnified thumbnails
    /// resize, made rects by `normaliser`, and their captions, placed by `geometry` for a label `labelHeight` tall,
    /// moved under them, each as wide as its neighbours now leave room for. Nil, to measure everything, when the frames
    /// couldn't be read or the bar's list now holds `count` thumbnails, other than it did.
    func following(
        count: Int?, frames raw: [CGRect]?, normalisedBy normaliser: RowNormaliser, geometry: BarGeometry,
        labelHeight: CGFloat
    ) -> BarLayout? {
        guard count == buttons.count, let raw, raw.count == buttons.count else { return nil }
        let frames = normaliser.rects(of: raw, on: frame)
        var followed = self
        followed.buttons = zip(buttons, frames).map { ($0.element, $0.title, $1) }
        followed.firstButtonX = raw.first?.minX
        followed.lastButtonX = raw.last?.minX
        let centres = geometry.captionCentres(below: frames, on: frame, labelHeight: labelHeight)
        followed.captions = captions.map { caption in
            guard centres.indices.contains(caption.index) else { return caption }
            var moved = caption
            moved.centre = centres[caption.index]
            moved.maxWidth = CaptionMatcher.labelWidth(
                at: caption.index, centres: centres, fallbackWidth: frames.first?.width ?? 0)
            return moved
        }
        return followed
    }

    /// Whether the bar, now at `barFrame`, is where it was measured, within half a point.
    func isWhereMeasured(now barFrame: CGRect) -> Bool {
        barFrame.isWithin(0.5, of: frame)
    }

    /// Whether the bar, now at `barFrame`, is another size than it was measured at, by more than half a point.
    func isReshaped(now barFrame: CGRect) -> Bool {
        abs(barFrame.width - frame.width) > 0.5 || abs(barFrame.height - frame.height) > 0.5
    }

    /// Whether the bar, now at `barFrame` and at `previous` a reading before, has come to rest away from where
    /// it was measured, as when measured still landing: then it is measured again.
    func restsOffItsPlace(now barFrame: CGRect, before previous: CGRect?) -> Bool {
        guard let previous, !isWhereMeasured(now: barFrame) else { return false }
        return barFrame.isWithin(0.5, of: previous)
    }

    /// How far every thumbnail slid sideways together since `old`, the same bar measured before, or nil when
    /// they didn't all move by the same amount, within half a point, at the same widths.
    func thumbnailShift(since old: BarLayout) -> CGFloat? {
        guard frame == old.frame, let first = buttons.first, let firstBefore = old.buttons.first,
              buttons.count == old.buttons.count
        else { return nil }
        let dx = first.frame.minX - firstBefore.frame.minX
        let together = zip(old.buttons, buttons).allSatisfy { before, now in
            abs((now.frame.minX - before.frame.minX) - dx) <= 0.5 && abs(now.frame.width - before.frame.width) <= 0.5
        }
        return together ? dx : nil
    }

    /// Whether any thumbnail moved or resized by more than half a point since `old`, the same bar before.
    func thumbnailsMoved(since old: BarLayout) -> Bool {
        guard buttons.count == old.buttons.count else { return true }
        return zip(old.buttons, buttons).contains { before, now in !now.frame.isWithin(0.5, of: before.frame) }
    }

    /// This layout with its captions matched afresh from its thumbnails, with the names stored now and
    /// unnamed spaces labelled or not, as a session's style has it, placed by `geometry` for a label `labelHeight`
    /// tall.
    func rematched(
        labelsUnnamed: Bool, storedNames: [String: SpaceNameInfo], geometry: BarGeometry, labelHeight: CGFloat
    ) -> BarLayout {
        var layout = self
        layout.captions = CaptionMatcher.captions(
            buttons.map { ($0.element, $0.frame, $0.title) }, in: frame, spaceIDs: spaceIDs,
            labelsUnnamed: labelsUnnamed, storedNames: storedNames, geometry: geometry, labelHeight: labelHeight
        ).captions
        return layout
    }
}

/// The keys a bar is kept by, each made of those of its parts that decide what is kept: its display, its screen's size
/// in whole points, its height and its number of thumbnails. On disk a display goes by its UUID, which, unlike its ID,
/// stays the same from one launch to the next. The looks key is the screen's part, which the strip key builds on. The
/// string forms name what is on disk letter for letter: one changed loses all that was kept by it.
enum BarKey {

    /// A magnifying bar's hover, kept for the run by display, screen width and number of thumbnails.
    struct Hover: Hashable {
        let display: CGDirectDisplayID
        let width: Int
        let count: Int

        init(_ bar: BarLayout) {
            display = bar.displayID
            width = points(bar.screen.width)
            count = bar.buttons.count
        }
    }

    /// Thumbnails laid out on a display, by their number, for the run.
    struct Layout: Hashable {
        let display: CGDirectDisplayID
        let count: Int
    }

    /// A bar as its strip is found for a session: by display, screen size and bar height.
    struct Strip: Hashable {
        let display: CGDirectDisplayID
        let width: Int
        let height: Int
        let barHeight: Int

        init(_ bar: BarLayout) {
            display = bar.displayID
            width = points(bar.screen.width)
            height = points(bar.screen.height)
            barHeight = points(bar.frame.height)
        }
    }

    /// What is learned of whether `bar` magnifies, kept on disk: by its display's `uuid`, or where that isn't known by
    /// `#` and its ID, for the run only; its screen's width; and its number of thumbnails. "UUID|2560|16".
    static func magnification(of bar: BarLayout, display uuid: String?) -> String {
        "\(uuid ?? "#\(bar.displayID)")|\(points(bar.screen.width))|\(bar.buttons.count)"
    }

    /// The file a screen's looks are kept in: by its display's UUID and its size. "UUID-2560x1440".
    static func looks(display: String, screen: CGSize) -> String {
        "\(display)-\(points(screen.width))x\(points(screen.height))"
    }

    /// The file a bar's strip is kept in: by its screen, as its looks are, and the bar's height. Those decide how deep
    /// in the bar the captions sit and what lies behind them; the number of thumbnails doesn't, so 16 desktops and 17
    /// share a strip. "UUID-2560x1440-146".
    static func strip(display: String, screen: CGSize, barHeight: CGFloat) -> String {
        "\(looks(display: display, screen: screen))-\(points(barHeight))"
    }

    /// A length as every key holds it, caption keys included: to the nearest whole point, a half away from zero.
    static func points(_ length: CGFloat) -> Int {
        Int(length.rounded())
    }
}

/// One name label's place over a "Desktop N" caption, in AX coordinates, and its space.
struct Caption {
    var centre: CGPoint
    var maxWidth: CGFloat
    /// Its thumbnail's place among the bar's: titles can repeat, as for two full-screen windows of one app.
    var index: Int
    let covers: String
    let name: String
    let colorHex: String?
    let spaceID: String
}

/// A screen's frame in AX coordinates, its display, the display's UUID and its pixels to the point, read on the
/// main thread for use on any.
struct ScreenInfo {
    let frame: CGRect
    let displayID: CGDirectDisplayID
    let uuid: String?
    let scale: CGFloat

    static func current() -> [ScreenInfo] {
        NSScreen.screens.map { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return ScreenInfo(
                frame: axFrame(of: screen), displayID: number?.uint32Value ?? 0,
                uuid: SpaceOrder.displayUUID(of: screen), scale: screen.backingScaleFactor)
        }
    }

    static func axFrame(of screen: NSScreen) -> CGRect {
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        let appKit = screen.frame
        return CGRect(x: appKit.minX, y: primaryTop - appKit.maxY, width: appKit.width, height: appKit.height)
    }
}

/// A click that adds a desktop, or removes the one at `index` among a bar's thumbnails.
enum DesktopChange: CustomStringConvertible {
    case add(screen: CGRect)
    case remove(screen: CGRect, index: Int)

    var screen: CGRect {
        switch self {
        case .add(let screen), .remove(let screen, _): return screen
        }
    }

    var description: String {
        switch self {
        case .add: return "add"
        case .remove(_, let index): return "remove \(index + 1)"
        }
    }
}

/// Labels moving as a desktop comes or goes, from where each space's thumbnail was.
struct Reflow {
    let screen: CGRect
    let timing: MotionTiming
    let reference: TimeInterval
    let from: [String: CGPoint]
    /// The spaces the bar showed before, by its thumbnails; empty when they weren't known.
    let spacesBefore: [String]
    /// How many thumbnails the bar will have.
    let count: Int
    /// Where the labels go until the host reports the thumbnails.
    var predicted: BarLayout?

    /// Whether `caption`'s label waits for the move to end, its space being new to the bar: shown at once,
    /// it would sit still while the others move. Without the spaces from before, none waits.
    func holds(_ caption: Caption) -> Bool {
        !spacesBefore.isEmpty && !spacesBefore.contains(caption.spaceID)
    }

    /// Where `caption`'s label moves from, or nil if it had none before.
    func move(of caption: Caption) -> TimedMove? {
        from[caption.spaceID].map {
            TimedMove(timing: timing, reference: reference, from: CGVector(dx: $0.x - caption.centre.x, dy: 0))
        }
    }
}
