//
//  CaptionBand.swift
//  Spaceman
//
//  The native look. WindowManager draws its captions inside the Spaces Bar's own window, under Spaceman's, so a label
//  can only hide one by covering it: each label is a plate, a patch of the bar with the name drawn on it as
//  WindowManager draws its own. The plates are cut from a clean band: the stretch of the bar behind a row's captions,
//  captured at rest, with every caption, and the pill or ring of the current desktop's, filled in from the bar round
//  them. The bar is the wallpaper behind it blurred, fixed to the screen, so one band makes a plate for any name at any
//  place along it: a desktop added, moved or renamed needs no new capture. `tools/measure/notes/native-look-27.md`
//  holds the measurements.
//

import AppKit
import CoreText

/// How a host sets the captions of one of its rows, for a plate to cover one: points from their baseline, down
/// positive, as measured on the owner's 2560x1440 primary at 2x (`native-look-27.md`, sections 1 and 6).
struct PlateShape: Equatable {
    /// The size of the captions' text, and the names': SF Pro, the system font, Regular, opaque white, no shadow.
    let fontSize: CGFloat
    /// Where a plate is opaque from, fading in over the `RowPlates.edgeFade` above, and where it ends, its last
    /// `edgeFade` fading out.
    let top: CGFloat
    let bottom: CGFloat
    /// Where the current desktop's plate starts instead, opaque at once, under the ring round its picture.
    let currentTop: CGFloat?
    /// Whether the current desktop's caption sits in a pill.
    let hasPill: Bool
    /// Where the captions' ink is looked for, between.
    let inkTop: CGFloat
    let inkBottom: CGFloat
    /// The widest a name may be, where its neighbours leave it more room, and a native caption is taken to be: a
    /// full-screen space's title, longer than its picture, isn't known to show whole.
    let widest: CGFloat?

    /// The names row: text 14, its baseline 26 below the bar's top. The pill starts 18 above the baseline, which the
    /// plate's top leaves 2 to spare, and ends 6 below. The plate's bottom, 36 below the bar's top, leaves room for the
    /// model to trail the row by 4.5 before the plate shows past the band's edge at 40.5, a square of band over the
    /// desktop, and to lead it by 7.5 before the native ink shows below it. Replayed on the model alone over the
    /// owner's 2026-12-03 logs and the six watch films, 2639 frames of closes and opens, it shows either in the fewest
    /// of 34-38.
    static let names = PlateShape(
        fontSize: 14, top: -20, bottom: 10, currentTop: nil, hasPill: true, inkTop: -12, inkBottom: 4, widest: nil)
    /// The thumbnails at their full size: text 12, its baseline 124.97 below the bar's top. The pictures end 13.35
    /// above the baseline, the current one's ring 9.1 above it at the lowest, and the ink starts 8.5 above it. A name
    /// is no wider than its picture.
    static let thumbnails = PlateShape(
        fontSize: 12, top: -10.9, bottom: 15, currentTop: -9, hasPill: false, inkTop: -9, inkBottom: 4,
        widest: 134.5)
}

/// A row's captions as plates are cut for them: every one on it, named or not, left to right, as each plate stops
/// short of its neighbours'.
struct CaptionRow: Equatable {
    struct Place: Equatable {
        /// Its space's, by which its plate is kept.
        let key: String
        /// The middle of its cell across the screen's space (AX), which its text is centred on.
        let middle: CGFloat
        /// The native text.
        let covers: String
        /// The name drawn over it; nil where macOS's caption shows.
        let name: String?
    }

    let shape: PlateShape
    let screen: CGRect
    /// The labels' middle, and the captions' baseline, below the bar's top.
    let centre: CGFloat
    let baseline: CGFloat
    let places: [Place]

    /// How far, in points, a row may slide and keep the plates cut for it where it was: the bar behind them changes by
    /// a level in 5-10 points, and their edges fade.
    static let slideSlack: CGFloat = 6

    init(shape: PlateShape, screen: CGRect, centre: CGFloat, baseline: CGFloat, places: [Place]) {
        self.shape = shape
        self.screen = screen
        self.centre = centre
        self.baseline = baseline
        self.places = places
    }

    /// `bar`'s, of the shape given, their baseline `baselineBelowCentre` below each label's middle, as the host's
    /// geometry places them. Nil for a bar with no label.
    init?(_ bar: BarLayout, shape: PlateShape, baselineBelowCentre: CGFloat) {
        guard let any = bar.captions.first else { return nil }
        let labelled = Dictionary(bar.captions.map { ($0.index, $0) }, uniquingKeysWith: { first, _ in first })
        let centre = any.centre.y - bar.frame.minY
        self.init(
            shape: shape, screen: bar.screen, centre: centre, baseline: centre + baselineBelowCentre,
            places: bar.buttons.enumerated().map { index, button in
                let caption = labelled[index]
                return Place(key: caption?.spaceID ?? "", middle: caption?.centre.x ?? button.frame.midX,
                             covers: button.title, name: caption?.name)
            })
    }

    /// Whether plates cut for this row serve `other`: the same captions and names, each within `slideSlack`.
    func serves(_ other: CaptionRow) -> Bool {
        shape == other.shape && screen == other.screen && baseline == other.baseline && centre == other.centre
            && places.count == other.places.count && zip(places, other.places).allSatisfy { mine, theirs in
                mine.key == theirs.key && mine.covers == theirs.covers && mine.name == theirs.name
                    && abs(mine.middle - theirs.middle) <= Self.slideSlack
            }
    }
}

/// The bar behind a row's captions, right across its screen, with each of them filled in, and how far the current
/// desktop's pill lifts it.
struct CaptionBand {
    /// Its pixels, `scale` to the point, the first column at the screen's left edge.
    let pixels: Pixels
    let scale: CGFloat
    /// How far its first row is below the bar's top, in points, and the captions' baseline down its rows.
    let top: CGFloat
    let baselineRow: Int
    /// How many levels the pill adds in each channel.
    let lift: SIMD3<Double>
    /// How far along the captions it was read from sat from where they were laid out, in points, for the recording.
    var along: CGFloat = 0

    /// How far, in levels, a fresh capture's pixels must part from this band's for it to be replaced: across most of
    /// them; `faultLevels` across all but a hundredth, which a fault over a sliver of it, as a menu bar icon caught
    /// mid-fade, is too small for the first to see; and `foreignLevels` across all but a thousandth, more than the bar
    /// itself ever parts. Bands captured over six hours on one wallpaper held within 0.6.
    static let refreshLevels = 3
    static let faultLevels = 9

    /// Whether `other` looks the same. Compares their pixels: off the main thread.
    func looksLike(_ other: CaptionBand) -> Bool {
        guard top == other.top, baselineRow == other.baselineRow, scale == other.scale,
              (lift - other.lift).max() <= Double(Self.refreshLevels),
              (other.lift - lift).max() <= Double(Self.refreshLevels),
              let apart = PixelDifferences(pixels, other.pixels)
        else { return false }
        return apart.percentile(0.95) <= Self.refreshLevels && apart.percentile(0.99) <= Self.faultLevels
            && apart.percentile(0.999) <= Int(Self.foreignLevels)
    }
}

// MARK: - Cutting plates

extension CaptionBand {

    /// A plate for each named place of `row`, by its key: the band across the name and the native caption, and in the
    /// current desktop's pill, where the row has one, the band lifted. None for a name with no room, or a place off
    /// the screen.
    func plates(for row: CaptionRow) -> [String: NativeCaptionLook] {
        let size = row.shape.fontSize
        let white = CGColor(colorSpace: pixels.colorSpace, components: [1, 1, 1, 1])
        func half(_ text: String) -> CGFloat {
            let ink = CaptionText.inkBounds(of: text, size: size).width
            return min(ink, row.shape.widest ?? ink) / 2
        }
        let fitting = row.places.map { place in
            RowPlates.Fitting(
                middle: place.middle + CaptionText.inkOffset(of: place.covers, size: size)
                    - row.screen.minX,
                nativeHalf: half(place.covers), nameHalf: place.name.map(half))
        }
        let edges = 0...(CGFloat(pixels.width) / scale)
        let room = RowPlates.nameRoom(fitting)
        let lines = zip(row.places, room).map { place, half -> CTLine? in
            guard let name = place.name, let half else { return nil }
            return RowPlates.line(for: name, size: size, inkWithin: 2 * half, color: white)
        }
        let drawn = zip(fitting, lines).map { fit, line in
            RowPlates.Fitting(middle: fit.middle, nativeHalf: fit.nativeHalf,
                              nameHalf: line.map { RowPlates.inkWidth(of: $0) / 2 })
        }
        let spans = RowPlates.plateSpans(drawn, within: edges)
        var plates: [String: NativeCaptionLook] = [:]
        for (index, place) in row.places.enumerated() {
            guard let line = lines[index], let span = spans[index] else { continue }
            plates[place.key] = plate(line, across: span, over: drawn[index], of: row, at: place)
        }
        return plates
    }

    /// The plate `line` is drawn on, across `span` points of the band, over the native caption as `fit` has it.
    private func plate(
        _ line: CTLine, across span: ClosedRange<CGFloat>, over fit: RowPlates.Fitting, of row: CaptionRow,
        at place: CaptionRow.Place
    ) -> NativeCaptionLook? {
        let shape = row.shape
        let native = CGRect(x: fit.middle - fit.nativeHalf, y: 0, width: 2 * fit.nativeHalf, height: 0)
        func variant(from top: CGFloat, pill: Bool) -> NativeCaptionLook.Variant? {
            let rect = PixelRect(
                left: max(Int((span.lowerBound * scale).rounded(.down)), 0),
                top: max(baselineRow + Int((top * scale).rounded()), 0),
                right: min(Int((span.upperBound * scale).rounded(.up)), pixels.width), bottom: pixels.height)
            guard let fill = Patch(pixels, region: rect) else { return nil }
            // In the plate's pixels: the name, what the plate must cover, and the pills, ours and the native one.
            let down = CGFloat(baselineRow - rect.top)
            let name = NameOnPlate(line: line, middle: Double(fit.middle * scale) - Double(rect.left),
                                   baseline: Double(down), scale: scale)
            func placed(_ ink: CGRect, above: CGFloat, below: CGFloat) -> CGRect {
                CGRect(x: ink.minX * scale - CGFloat(rect.left), y: down - above * scale, width: ink.width * scale,
                       height: (above + below) * scale)
            }
            let inkHeight = CaptionText.inkBounds(of: place.covers, size: shape.fontSize)
            var kept = placed(native, above: inkHeight.maxY, below: -inkHeight.minY)
            var lit: (rect: CGRect, lift: SIMD3<Double>)?
            if pill {
                func pilled(_ half: CGFloat) -> CGRect {
                    placed(CGRect(x: fit.middle - half - RowPlates.pillLeft, y: 0,
                                  width: 2 * half + RowPlates.pillLeft + RowPlates.pillRight, height: 0),
                           above: RowPlates.pillAbove, below: RowPlates.pillBelow)
                }
                kept = kept.union(pilled(fit.nativeHalf))
                lit = (pilled(RowPlates.inkWidth(of: line) / 2), lift)
            }
            guard let image = name.image(on: fill, pill: lit, keeping: kept, space: pixels.colorSpace)
            else { return nil }
            let below = self.top + CGFloat(rect.top) / scale
            return NativeCaptionLook.Variant(
                frame: CGRect(x: row.screen.minX + CGFloat(rect.left) / scale - place.middle, y: below - row.centre,
                              width: CGFloat(rect.width) / scale, height: CGFloat(rect.height) / scale),
                top: below, image: image)
        }
        guard let plain = variant(from: shape.top - RowPlates.edgeFade, pill: false),
              let current = variant(from: shape.currentTop ?? shape.top - RowPlates.edgeFade, pill: shape.hasPill)
        else { return nil }
        return NativeCaptionLook(plain: plain, current: current)
    }
}

// MARK: - Reading the capture

/// Why a capture made no band.
struct UnreadableBand: Error, Equatable {
    let why: String
}

extension CaptionBand {

    /// Caption ink: pixels this far off the bar's level; WindowManager's white stands 150 or more over it, the pill 35.
    static let inkLevels: Double = 60
    /// Anything that isn't the bar: any channel this far off the bar's in its column. The pill is 35 off, and the menu
    /// bar's items, seen faintly through the names row, at most 6.
    static let foreignLevels: Double = 15
    /// How far round what isn't the bar is filled in with it: its antialiased edges, past where the threshold stops.
    static let foreignMargin: CGFloat = 1.5
    /// The bar's colour in each column is read from the band's lowest rows, this deep, below the pill.
    static let levelRows: CGFloat = 4
    /// Ink columns nearer than this are one caption's: its words are 4-5 apart, captions 25 or more.
    static let captionGap: CGFloat = 10
    /// How far up or down a caption's ink may sit from where its row at rest has it. How far along doesn't matter: the
    /// bar doesn't move with its row, so one sliding along makes as good a band.
    static let restSlack: CGFloat = 1
    /// How much brighter beside a caption's ink than above it the bar is where the caption sits in the pill, and the
    /// pill's lift where none is seen, as filmed.
    static let pillOverBand: Double = 15
    static let filmedPillLift: Double = 35

    /// A caption's ink in a capture, in its pixels: its columns, the right one exclusive, and its top row.
    struct Ink: Equatable {
        let left: Int
        let right: Int
        let top: Int

        var middle: Double { Double(left + right) / 2 }
    }

    /// The band of `row` in `image`, which spans its screen, its first row `top` points below the bar's top and `scale`
    /// pixels to the point. Throws where the capture can't be read, or doesn't show the row's captions at rest: a band
    /// is kept for every opening to come, so one caught on the move, or of the desktop, is never made.
    init(of row: CaptionRow, in image: CGImage, top: CGFloat, scale: CGFloat) throws {
        guard let captured = Pixels(image) else { throw UnreadableBand(why: "the capture can't be read") }
        let shape = row.shape
        func line(_ fromBaseline: CGFloat) -> Int {
            Int(((row.baseline - top) * scale).rounded()) + Int((fromBaseline * scale).rounded())
        }
        let rows = max(line(shape.top - RowPlates.edgeFade), 0)..<min(line(shape.bottom), captured.height)
        let inkRows = max(line(shape.inkTop), rows.lowerBound)..<min(line(shape.inkBottom), rows.upperBound)
        guard !rows.isEmpty, !inkRows.isEmpty else { throw UnreadableBand(why: "the capture misses the row") }
        let levels = Self.levels(of: captured, rows: max(rows.upperBound - Int(Self.levelRows * scale), rows.lowerBound)
            ..< rows.upperBound)
        let inks = Self.inks(in: captured, levels: levels, rows: inkRows, gap: Int(Self.captionGap * scale))
        let along = try Self.checkAtRest(row, inks: inks, baselineRow: line(0), width: captured.width, scale: scale)

        let region = PixelRect(left: 0, top: rows.lowerBound, right: captured.width, bottom: rows.upperBound)
        guard var patch = Patch(captured, region: region) else { throw UnreadableBand(why: "the capture is empty") }
        var foreign = Mask(region: region)
        for (index, value) in patch.values.enumerated() {
            let off = SIMD3<Double>(value) - levels[index % region.width]
            foreign.bits[index] = max(off.max(), -off.min()) > Self.foreignLevels
        }
        foreign.dilate(by: Int((Self.foreignMargin * scale).rounded()))
        let original = patch
        patch.fillRuns(foreign)

        let lift = !shape.hasPill ? nil : inks.lazy.compactMap { ink in
            Self.pillLift(round: ink, original: original, filled: patch, levels: levels,
                          baselineRow: line(0) - rows.lowerBound, scale: scale)
        }.first
        self.init(pixels: patch.pixels(in: captured.colorSpace), scale: scale,
                  top: top + CGFloat(rows.lowerBound) / scale, baselineRow: line(0) - rows.lowerBound,
                  lift: lift ?? SIMD3(repeating: Self.filmedPillLift), along: along)
    }

    /// The bar's colour in each column of `pixels`: the middle of each channel over `rows`.
    private static func levels(of pixels: Pixels, rows: Range<Int>) -> [SIMD3<Double>] {
        (0..<pixels.width).map { x in
            let colours = rows.map { pixels.color(x, $0) }
            func middle(_ channel: Int) -> Double { colours.map { $0[channel] }.sorted()[colours.count / 2] }
            return SIMD3(middle(0), middle(1), middle(2))
        }
    }

    /// Each run of columns holding ink in `rows`, joined across gaps up to `gap` columns, with its top row.
    private static func inks(in pixels: Pixels, levels: [SIMD3<Double>], rows: Range<Int>, gap: Int) -> [Ink] {
        var inks: [Ink] = []
        for x in 0..<pixels.width {
            let level = Pixels.luminance(levels[x])
            guard let top = rows.first(where: { abs(pixels.luminance(x, $0) - level) > inkLevels }) else { continue }
            if let last = inks.last, x - last.right <= gap {
                inks[inks.count - 1] = Ink(left: last.left, right: x + 1, top: min(last.top, top))
            } else {
                inks.append(Ink(left: x, right: x + 1, top: top))
            }
        }
        return inks
    }

    /// Throws unless the captions of `row` wholly on the screen, `width` pixels across, are seen at rest: at least half
    /// are found, and in the middle they sit on their baseline, as a row moves as one and one title may be drawn in a
    /// font of its own. One whose text may be cut short, or that stands over `restSlack` taller than ink is looked for,
    /// as an emoji or an accented capital does, is left out, for its ink isn't known. How far along, in the middle,
    /// they sit from where they were laid out.
    private static func checkAtRest(
        _ row: CaptionRow, inks: [Ink], baselineRow: Int, width: Int, scale: CGFloat
    ) throws -> CGFloat {
        let size = row.shape.fontSize
        var wanted = 0, along: [CGFloat] = [], down: [CGFloat] = []
        for place in row.places {
            let bounds = CaptionText.inkBounds(of: place.covers, size: size)
            let middle = Double((place.middle + CaptionText.inkOffset(of: place.covers, size: size)
                - row.screen.minX) * scale)
            let half = Double(bounds.width / 2 * scale)
            guard bounds.width > 0, bounds.width <= row.shape.widest ?? .infinity,
                  bounds.maxY <= restSlack - row.shape.inkTop, middle - half > 0, middle + half < Double(width)
            else { continue }
            wanted += 1
            let under = inks.filter { Double($0.left) < middle + half && middle - half < Double($0.right) }
            guard let ink = under.min(by: { abs($0.middle - middle) < abs($1.middle - middle) }) else { continue }
            down.append(CGFloat(ink.top - baselineRow) / scale + bounds.maxY)
            along.append(CGFloat(ink.middle - middle) / scale)
        }
        guard wanted > 0, along.count * 2 >= wanted else {
            throw UnreadableBand(why: "\(along.count) of \(wanted) captions seen")
        }
        let middleDown = down.sorted()[down.count / 2]
        guard abs(middleDown) <= restSlack else {
            throw UnreadableBand(why: String(format: "the row is %.1f down off its rest", middleDown))
        }
        return along.sorted()[along.count / 2]
    }

    /// How far the pill lifts the bar in each channel, read round `ink`, nil where it sits in none: the capture's
    /// pixels against the band filled in under them, clear of the pill's edges and the text.
    private static func pillLift(
        round ink: Ink, original: Patch, filled: Patch, levels: [SIMD3<Double>], baselineRow: Int, scale: CGFloat
    ) -> SIMD3<Double>? {
        func px(_ points: CGFloat) -> Int { Int((points * scale).rounded()) }
        let rows = max(baselineRow - px(RowPlates.pillAbove) + 2, 0)
            ..< min(baselineRow + px(RowPlates.pillBelow) - 2, original.height)
        // Left of the text, inside the pill.
        let columns = max(ink.left - px(8), 0)..<max(ink.left - px(4), 0)
        let lifts = rows.flatMap { y in
            columns.map { x in original.values[y * original.width + x] - filled.values[y * filled.width + x] }
        }
        guard !lifts.isEmpty else { return nil }
        func middle(_ channel: Int) -> Double { Double(lifts.map { $0[channel] }.sorted()[lifts.count / 2]) }
        let lift = SIMD3(middle(0), middle(1), middle(2))
        return Pixels.luminance(lift) > pillOverBand ? lift : nil
    }
}
