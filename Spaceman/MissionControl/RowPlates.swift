//
//  RowPlates.swift
//  Spaceman
//
//  The pieces a row's plates are made with: how wide each name and its plate may be, and the pixels they are filled
//  and drawn in. `CaptionBand` reads the bar and cuts the plates.
//

import AppKit
import CoreText

/// How the plates of a row share its width. Points, as measured on the owner's 2560x1440 primary at 2x
/// (`native-look-27.md`, sections 1 and 6).
enum RowPlates {

    /// How far a plate reaches either side of the wider of the native ink and the name's.
    static let plateSide: CGFloat = 14
    /// How far in from each of its edges a plate fades in from clear, so the band it was captured from meets the band
    /// live round it with no seam: the band drifts a level or two from its capture, which a straight step shows as a
    /// thin line. Less where the ink, or a pill, lies nearer the edge, for none ever lets the band through.
    static let edgeFade: CGFloat = 2
    /// The current desktop's pill on the names row: 18 above the baseline to 6 below, 12 left of the ink and 11.75
    /// right of it, its corners 5 round, its fill the band lifted alike in every channel.
    static let pillAbove: CGFloat = 18
    static let pillBelow: CGFloat = 6
    static let pillLeft: CGFloat = 12
    static let pillRight: CGFloat = 11.75
    static let pillRadius: CGFloat = 5
    /// How far a name's ink stops short of its neighbour's, native or another name: room for both their pills, so
    /// neither plate reaches into the other's pill, whichever desktop is current. WindowManager leaves 25-26.5 between
    /// its own.
    static let nameGap: CGFloat = pillLeft + pillRight

    // MARK: - Fitting the names

    /// A caption on the row as the names are fitted to it, in points: its native ink's middle and half its width, and
    /// half the width of the ink of the name drawn over it, nil where none is and macOS's caption shows.
    struct Fitting: Equatable {
        let middle: CGFloat
        let nativeHalf: CGFloat
        let nameHalf: CGFloat?

        /// Half the width of what shows of it: the name's ink or the native ink, whichever is wider, both covered.
        var drawnHalf: CGFloat {
            max(nativeHalf, nameHalf ?? 0)
        }
    }

    /// Half the width each name on `row`, left to right, may have, nil where none is drawn: centred on its native
    /// ink, its ink stops `nameGap` short of each neighbour's, the native ink of one left native, or the share of the
    /// room between them another name takes. A name takes no more of the room between two names than half, unless the
    /// other needs less.
    static func nameRoom(_ row: [Fitting]) -> [CGFloat?] {
        row.indices.map { index in
            guard let wanted = row[index].nameHalf else { return nil }
            let middle = row[index].middle
            let sides = [index - 1, index + 1].filter(row.indices.contains).map { side -> CGFloat in
                let apart = abs(row[side].middle - middle)
                let claimed = row[side].nameHalf.map { max(row[side].nativeHalf, min($0, apart / 2 - nameGap / 2)) }
                    ?? row[side].nativeHalf
                return apart - claimed - nameGap
            }
            return min(wanted, sides.min() ?? wanted)
        }
    }

    /// Each plate's span across `row`, in points, nil where no name is drawn: what shows of its caption, and
    /// `plateSide` more either side, within the row's `edges`. Towards a neighbour it stops where the neighbour's pill
    /// would start, should the current desktop be the neighbour's, so no plate cuts a pill, ours or macOS's; the names'
    /// `nameGap` leaves its own pill the room. Nil too for one off the row's edges.
    static func plateSpans(_ row: [Fitting], within edges: ClosedRange<CGFloat>) -> [ClosedRange<CGFloat>?] {
        row.indices.map { index in
            let caption = row[index]
            guard caption.nameHalf != nil else { return nil }
            let left = caption.middle - caption.drawnHalf, right = caption.middle + caption.drawnHalf
            var lower = left - plateSide, upper = right + plateSide
            if row.indices.contains(index - 1) {
                let gap = left - (row[index - 1].middle + row[index - 1].drawnHalf)
                lower = left - min(plateSide, max(pillLeft, gap - pillRight))
            }
            if row.indices.contains(index + 1) {
                let gap = (row[index + 1].middle - row[index + 1].drawnHalf) - right
                upper = right + min(plateSide, max(pillRight, gap - pillLeft))
            }
            lower = max(lower, edges.lowerBound)
            upper = min(upper, edges.upperBound)
            return lower < upper ? lower...upper : nil
        }
    }

    /// `name` set `size` points high as the names are, cut short with an ellipsis where its ink is wider than
    /// `inkWidth`; nil where not even that fits.
    static func line(for name: String, size: CGFloat, inkWithin inkWidth: CGFloat, color: CGColor?) -> CTLine? {
        let line = MissionControlCaptionLook.textLine(name, size: size, color: color)
        guard self.inkWidth(of: line) > inkWidth else { return line }
        let ellipsis = MissionControlCaptionLook.textLine("…", size: size, color: color)
        var room = inkWidth
        while room > 0 {
            if let cut = CTLineCreateTruncatedLine(line, Double(room), .end, ellipsis),
               self.inkWidth(of: cut) <= inkWidth {
                return cut
            }
            room -= 0.5
        }
        return nil
    }

    static func inkWidth(of line: CTLine) -> CGFloat {
        CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).width
    }

    // MARK: - The edges

    /// How opaque each pixel of a `width` by `height` plate is, row by row from the top-left: rising from each edge
    /// over `fade` pixels, or over as many as lie between that edge and `kept`, so every pixel touching `kept` is
    /// opaque. Each pixel is as opaque as its far side is far into the fade; at the corners, the less of the two.
    static func edgeOpacity(width: Int, height: Int, keeping kept: CGRect, fade: Double) -> [Float] {
        let fades = (left: min(fade, kept.minX), right: min(fade, Double(width) - kept.maxX),
                     top: min(fade, kept.minY), bottom: min(fade, Double(height) - kept.maxY))
        func rise(_ pixelsIn: Int, over fade: Double) -> Float {
            fade < 1 ? 1 : Float(min(1, Double(pixelsIn + 1) / fade))
        }
        let across = (0..<width).map { min(rise($0, over: fades.left), rise(width - 1 - $0, over: fades.right)) }
        let down = (0..<height).map { min(rise($0, over: fades.top), rise(height - 1 - $0, over: fades.bottom)) }
        return down.flatMap { row in across.map { min(row, $0) } }
    }
}

// MARK: - Pixels of a plate

/// A rect of whole pixels of a capture, right and bottom exclusive.
struct PixelRect: Equatable {
    let left: Int
    let top: Int
    let right: Int
    let bottom: Int

    var width: Int { right - left }
    var height: Int { bottom - top }

    init(left: Int, top: Int, right: Int, bottom: Int) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    /// The index of the capture's pixel at `x`, `y` in this rect's pixels, row by row from the top-left.
    func index(_ x: Int, _ y: Int) -> Int {
        (y - top) * width + x - left
    }
}

/// Which pixels of a rect of a capture are to be filled in.
struct Mask {
    let region: PixelRect
    var bits: [Bool]

    init(region: PixelRect) {
        self.region = region
        bits = Array(repeating: false, count: region.width * region.height)
    }

    var indices: [Int] {
        bits.indices.filter { bits[$0] }
    }

    /// Marks every pixel whose middle lies in `rect`, in pixels of the capture.
    mutating func mark(_ rect: CGRect) {
        for y in region.top..<region.bottom where rect.minY <= Double(y) + 0.5 && Double(y) + 0.5 < rect.maxY {
            for x in region.left..<region.right where rect.minX <= Double(x) + 0.5 && Double(x) + 0.5 < rect.maxX {
                bits[region.index(x, y)] = true
            }
        }
    }

    /// Marks every pixel within `radius` pixels of one marked.
    mutating func dilate(by radius: Int) {
        let marked = indices, width = region.width, height = region.height
        let disc = (-radius...radius).flatMap { down in
            (-radius...radius).filter { down * down + $0 * $0 <= radius * radius }.map { (across: $0, down: down) }
        }
        for index in marked {
            let x = index % width, y = index / width
            for step in disc {
                let column = x + step.across, row = y + step.down
                guard column >= 0, column < width, row >= 0, row < height else { continue }
                bits[row * width + column] = true
            }
        }
    }
}

/// A rect of a capture's pixels as levels of 0-255, row by row from the top-left, which can be filled in.
struct Patch {
    let width: Int
    let height: Int
    var values: [SIMD3<Float>]

    /// How far each step of the fill moves a pixel past the mean of its neighbours: over-relaxation, which a hole
    /// as tall as the pill, about 50 pixels, needs to settle in hundreds of steps, not thousands.
    static let relaxation: Float = 1.85
    /// The fill stops once no step moves a pixel this many levels, or after `steps`.
    static let tolerance: Float = 0.02
    static let steps = 4000

    init?(_ pixels: Pixels, region: PixelRect) {
        guard region.width > 0, region.height > 0 else { return nil }
        width = region.width
        height = region.height
        values = (region.top..<region.bottom).flatMap { y in
            (region.left..<region.right).map { x in SIMD3<Float>(pixels.color(x, y)) }
        }
    }

    private init(width: Int, height: Int, values: [SIMD3<Float>]) {
        self.width = width
        self.height = height
        self.values = values
    }

    /// Fills in the pixels `mask` marks, each from the pixels round it, as the smoothest surface the unmarked
    /// pixels on its border allow: Laplace's equation, each pixel the mean of its neighbours, solved by
    /// over-relaxation from a start interpolated along each row. On an empty stretch of the band it lands within a
    /// level of the pixels it fills (stage 0: rms 0.27).
    mutating func fill(_ mask: Mask) {
        let holes = mask.indices
        guard !holes.isEmpty else { return }
        startAlongRows(mask.bits)
        let neighbours = holes.map { index in
            let x = index % width, y = index / width
            return [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                .filter { $0.0 >= 0 && $0.0 < width && $0.1 >= 0 && $0.1 < height }
                .map { $0.1 * width + $0.0 }
        }
        for _ in 0..<Self.steps {
            var largest: Float = 0
            for (hole, index) in holes.enumerated() {
                let around = neighbours[hole]
                let mean = around.reduce(SIMD3<Float>()) { $0 + values[$1] } / Float(around.count)
                let step = Self.relaxation * (mean - values[index])
                values[index] += step
                largest = max(largest, step.max(), -step.min())
            }
            if largest < Self.tolerance { break }
        }
    }

    /// Fills in the pixels `mask` marks, as `fill` does, each run of columns with any marked on its own: what fills
    /// one caption in never waits on another's, and a run lying further from the rest is solved no slower.
    mutating func fillRuns(_ mask: Mask) {
        let marked = (0..<width).map { x in (0..<height).contains { mask.bits[$0 * width + x] } }
        var x = 0
        while x < width {
            guard marked[x] else {
                x += 1
                continue
            }
            let start = x
            while x < width, marked[x] { x += 1 }
            let columns = max(start - 1, 0)..<min(x + 1, width)
            let region = PixelRect(left: 0, top: 0, right: columns.count, bottom: height)
            let rows = (0..<height).map { ($0 * width + columns.lowerBound)..<($0 * width + columns.upperBound) }
            var run = Patch(width: columns.count, height: height, values: rows.flatMap { values[$0] })
            var runMask = Mask(region: region)
            runMask.bits = rows.flatMap { mask.bits[$0] }
            run.fill(runMask)
            for index in runMask.indices {
                values[index / region.width * width + columns.lowerBound + index % region.width] = run.values[index]
            }
        }
    }

    /// These pixels, opaque, in `space`.
    func pixels(in space: CGColorSpace) -> Pixels {
        Pixels(width: width, height: height, colorSpace: space,
               bytes: bytes(lifting: .zero, by: nil, opacity: Array(repeating: 1, count: values.count)))
    }

    /// Starts each marked pixel between the unmarked ones nearest it along its row, or from the one there is.
    private mutating func startAlongRows(_ marked: [Bool]) {
        for y in 0..<height {
            let row = y * width
            var x = 0
            while x < width {
                guard marked[row + x] else {
                    x += 1
                    continue
                }
                let start = x
                while x < width, marked[row + x] { x += 1 }
                let before = start > 0 ? values[row + start - 1] : nil
                let after = x < width ? values[row + x] : nil
                for fill in start..<x {
                    let fraction = Float(fill - start + 1) / Float(x - start + 1)
                    switch (before, after) {
                    case let (before?, after?): values[row + fill] = before + (after - before) * fraction
                    case let (before?, nil): values[row + fill] = before
                    case let (nil, after?): values[row + fill] = after
                    case (nil, nil): break
                    }
                }
            }
        }
    }

    /// These pixels as premultiplied RGBA bytes, lifted by `lift` levels in each channel as far as `coverage`
    /// covers each, and as opaque as `opacity` has each.
    func bytes(lifting lift: SIMD3<Float>, by coverage: [Float]?, opacity: [Float]) -> [UInt8] {
        var bytes = [UInt8](repeating: 255, count: values.count * 4)
        for (index, value) in values.enumerated() {
            let lifted = value + lift * (coverage?[index] ?? 0)
            let clamped = lifted.clamped(lowerBound: SIMD3(repeating: 0), upperBound: SIMD3(repeating: 255))
            let alpha = opacity[index], shown = clamped * alpha
            bytes[index * 4] = UInt8(shown.x.rounded())
            bytes[index * 4 + 1] = UInt8(shown.y.rounded())
            bytes[index * 4 + 2] = UInt8(shown.z.rounded())
            bytes[index * 4 + 3] = UInt8((alpha * 255).rounded())
        }
        return bytes
    }
}

/// A name set on a plate: its line, its ink's middle across and its baseline down the plate, in the plate's
/// pixels, `scale` to the point.
struct NameOnPlate {
    let line: CTLine
    let middle: Double
    let baseline: Double
    let scale: CGFloat

    /// The name drawn white on `fill`, in `space`, within a pill lifting the band, where one is given: the plate
    /// fading in from its edges by `edgeFade`, opaque across what it `covered`, the name's ink and the pill.
    func image(
        on fill: Patch, pill: (rect: CGRect, lift: SIMD3<Double>)?, keeping covered: CGRect?,
        space: CGColorSpace
    ) -> CGImage? {
        let kept = [covered, pill?.rect].compactMap { $0 }.reduce(inkBounds) { $0.union($1) }
        let opacity = RowPlates.edgeOpacity(width: fill.width, height: fill.height, keeping: kept,
                                                 fade: Double(RowPlates.edgeFade * scale))
        let coverage = pill.map { pill in
            Self.coverage(width: fill.width, height: fill.height) { context in
                let flipped = CGRect(x: pill.rect.minX, y: Double(fill.height) - pill.rect.maxY,
                                     width: pill.rect.width, height: pill.rect.height)
                let radius = RowPlates.pillRadius * scale
                context.addPath(CGPath(roundedRect: flipped, cornerWidth: radius, cornerHeight: radius,
                                       transform: nil))
                context.fillPath()
            }
        }
        var bytes = fill.bytes(lifting: SIMD3<Float>(pill?.lift ?? .zero), by: coverage, opacity: opacity)
        return bytes.withUnsafeMutableBytes { buffer -> CGImage? in
            guard let context = CGContext(
                data: buffer.baseAddress, width: fill.width, height: fill.height, bitsPerComponent: 8,
                bytesPerRow: fill.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            draw(in: context, height: fill.height)
            return context.makeImage()
        }
    }

    /// The name's ink, in the plate's pixels from its top-left.
    var inkBounds: CGRect {
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let scale = Double(scale)
        return CGRect(x: middle - Double(ink.width) * scale / 2, y: baseline - Double(ink.maxY) * scale,
                      width: Double(ink.width) * scale, height: Double(ink.height) * scale)
    }

    /// How much of each pixel of a `width` by `height` plate the name's glyphs cover, row by row from the top.
    func coverage(width: Int, height: Int) -> [Float] {
        Self.coverage(width: width, height: height) { draw(in: $0, height: height) }
    }

    /// Draws the name in `context`, `height` pixels tall, in its line's colour, or white where it has none.
    private func draw(in context: CGContext, height: Int) {
        context.setAllowsFontSmoothing(false)
        context.setShouldSmoothFonts(false)
        context.scaleBy(x: scale, y: scale)
        context.textMatrix = .identity
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: CGFloat(middle) / scale - ink.midX,
                                       y: CGFloat(Double(height) - baseline) / scale)
        CTLineDraw(line, context)
    }

    /// How much of each pixel of a `width` by `height` plate what `draw` fills, in white, covers, row by row from
    /// the top.
    private static func coverage(width: Int, height: Int, _ draw: (CGContext) -> Void) -> [Float] {
        var levels = [UInt8](repeating: 0, count: width * height)
        levels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return }
            context.setFillColor(gray: 1, alpha: 1)
            draw(context)
        }
        return levels.map { Float($0) / 255 }
    }
}

// MARK: - Comparing bands

/// How many pixels of two images part by each level, 0-255: by the largest difference in any channel.
struct PixelDifferences {
    let counts: [Int]
    let total: Int

    /// `mine`'s and `theirs`'; nil where they differ in size.
    init?(_ mine: Pixels, _ theirs: Pixels) {
        guard mine.width == theirs.width, mine.height == theirs.height, mine.width * mine.height > 0 else { return nil }
        var counts = [Int](repeating: 0, count: 256)
        for y in 0..<mine.height {
            for x in 0..<mine.width {
                let apart = mine.color(x, y) - theirs.color(x, y)
                counts[Int(max(apart.max(), -apart.min()))] += 1
            }
        }
        self.counts = counts
        total = mine.width * mine.height
    }

    /// The least level that `fraction` of the pixels part by no more than.
    func percentile(_ fraction: Double) -> Int {
        let wanted = min(Int(Double(total) * fraction) + 1, total)
        var reached = 0
        for (level, count) in counts.enumerated() {
            reached += count
            if reached >= wanted { return level }
        }
        return counts.count - 1
    }
}
