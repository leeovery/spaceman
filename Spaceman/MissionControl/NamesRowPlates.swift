//
//  NamesRowPlates.swift
//  Spaceman
//
//  The native look on macOS 27's names row. WindowManager draws its captions inside the Spaces Bar's own window,
//  under Spaceman's, so a label can only hide one by covering it: each label is a plate, a patch of the band captured
//  at rest with its caption's ink, and its pill, filled in from the band round them, with the name drawn on it as
//  WindowManager draws its own. The label carries the plate as it carried its box, so at rest the plate is the band,
//  and in motion it moves with the row. `tools/measure/notes/native-look-27.md` holds the plan and the measurements.
//

import AppKit
import CoreText
import os

/// Plates for WindowManager's names row, made from a capture of it at rest. Numbers are points below the bar's top
/// and levels of 0-255, as measured on the owner's 2560x1440 primary at 2x (`native-look-27.md`, sections 1 and 6).
enum NamesRowPlates {

    private static let log = Logger(subsystem: Constants.AppInfo.bundleId, category: "missionControlLook")

    // MARK: Measured

    /// How far down the screen the row is captured: past the band's edge, 40.5 down.
    static let captureDepth: CGFloat = 44
    /// Where a plate is opaque from at its top, which leaves the pill, 8 down, 2 to spare. It fades in over the
    /// `edgeFade` above.
    static let plateTop: CGFloat = 6
    /// A plate's bottom, 2 below the 34 the pill needs at rest: room for the model to trail the row by 4.5 before the
    /// plate shows past the band's edge, a square of band over the desktop, and to lead it by 7.5 before the native ink
    /// shows below it. Replayed on the model alone over the owner's 2026-12-03 logs and the six watch films, 2639
    /// frames of closes and opens, it shows either in the fewest of 34-38: 239, where 38 and the swipe's old finish
    /// showed 298, 134 of them squares, now 45. Most of the 194 frames still showing ink are WindowManager holding the
    /// row at rest while the labels close, which no plate covers. Its last `edgeFade` fade out, half opaque at 35: the
    /// same replay, a square or the ink showing once past that, has 35 squares and 208 frames of ink, 243. The fade
    /// below 36 instead, half opaque at 37, has 81 squares for 178 of ink.
    static let plateBottom: CGFloat = 36
    /// How far a plate reaches either side of the wider of the native ink and the name's.
    static let plateSide: CGFloat = 14
    /// How far in from each of its edges a plate fades in from clear, so the band it was captured from meets the band
    /// live round it with no seam: the band drifts a level or two from its capture, which a straight step shows as a
    /// thin line. Less where the ink, or a pill, lies nearer the edge, for none ever lets the band through. Above
    /// `plateTop`, which leaves room; within `plateBottom` and the sides, which don't.
    static let edgeFade: CGFloat = 2
    /// The names' text, as WindowManager's: SF Pro, the system font, Regular 14, opaque white, with no shadow.
    static let fontSize: CGFloat = 14
    /// The current desktop's pill: 18 above the baseline to 6 below, 12 left of the ink and 11.75 right of it, its
    /// corners 5 round, its fill the band lifted alike in every channel, by 35 levels as filmed.
    static let pillAbove: CGFloat = 18
    static let pillBelow: CGFloat = 6
    static let pillLeft: CGFloat = 12
    static let pillRight: CGFloat = 11.75
    static let pillRadius: CGFloat = 5
    static let filmedPillLift: Double = 35
    /// How far, in levels, a fresh capture's plate must part from the one in use to replace it: kept plates held
    /// within 0.6 (p95) over six hours on one wallpaper.
    static let refreshLevels: Double = 3
    /// How far a name's ink stops short of its neighbour's, native or another name: room for both their pills, so
    /// neither plate reaches into the other's pill, whichever desktop is current. WindowManager leaves 25-26.5 between
    /// its own.
    static let nameGap: CGFloat = pillLeft + pillRight

    // MARK: Reading the capture

    /// Caption ink: pixels this far over the band; WindowManager's white stands 150 or more over it, the pill 35.
    static let inkOverBand: Double = 60
    /// How far round the ink, and the pill, a plate is filled in: their antialiased edges, past where the threshold
    /// stops.
    static let inkMargin: CGFloat = 1.5
    /// How far above and below the baseline a caption's ink is looked for: it runs 9.91 above to 2.48 below.
    static let inkAbove: CGFloat = 12
    static let inkBelow: CGFloat = 4
    /// The band's level in each column is read from the plate's lowest rows, this deep, below the pill.
    static let bandRows: CGFloat = 4
    /// Ink columns nearer than this are one caption's: its words are 4-5 apart, captions 25 or more.
    static let captionGap: CGFloat = 10
    /// How far the ink's top may sit from where the baseline puts it, for the row to have been captured at rest.
    static let restSlack: CGFloat = 1
    /// How much brighter beside a caption's ink than above it the band is where the caption sits in the pill.
    static let pillOverBand: Double = 15

    // MARK: - Capture

    /// Captures the names row of `screen`, leaving out Spaceman's own windows, and makes each of `captions`' plates,
    /// their names' baseline `baselineBelowCentre` below each caption's centre, as the host's geometry places them.
    /// Nil when the capture fails, as it does without Screen Recording.
    static func capture(
        displayID: CGDirectDisplayID, screen: CGRect, captions: [CaptionToMatch], baselineBelowCentre: CGFloat
    ) async -> MissionControlCaptionLook.Captured? {
        guard !captions.isEmpty else { return ([:], nil, nil) }
        let region = CGRect(x: 0, y: 0, width: screen.width, height: min(captureDepth, screen.height))
        guard let shot = await MissionControlCaptionLook.shoot(displayID: displayID, screen: screen, sourceRect: region)
        else { return nil }
        let building = ContinuousClock.now
        let matches = plates(in: shot.image, origin: shot.origin, scale: shot.scale, captions: captions,
                             baselineBelowCentre: baselineBelowCentre)
        let built = (ContinuousClock.now - building) / .milliseconds(1)
        log.log("""
            Made \(matches.looks.count, privacy: .public) of \(captions.count, privacy: .public) plates \
            on display \(displayID, privacy: .public) in \(Int(built.rounded()), privacy: .public)ms
            """)
        if MissionControlCaptionLook.isDebugging { saveDebugImages(shot.image, matches: matches, display: displayID) }
        let report = MissionControlMotionRecorder.isEnabled
            ? CaptureReport(displayID: displayID, asked: shot.asked, taken: shot.taken, captions: captions,
                            matches: matches)
            : nil
        return (matches.looks, report, shot.taken)
    }

    /// Each of `captions`' looks, a plate, made from `image` of the names row at rest, whose top-left pixel sits at
    /// `origin` (AX coordinates) with `scale` pixels to the point, with why each caption it made none for missed; the
    /// names' baseline `baselineBelowCentre` below each caption's centre. The image must span the row's screen, for
    /// each name to know its neighbours.
    static func plates(
        in image: CGImage, origin: CGPoint, scale: CGFloat, captions: [CaptionToMatch], baselineBelowCentre: CGFloat
    ) -> MissionControlCaptionLook.Matches {
        var matches = MissionControlCaptionLook.Matches()
        guard let any = captions.first, let row = CapturedRow(
            image, origin: origin, scale: scale, along: any, baselineBelowCentre: baselineBelowCentre)
        else {
            for caption in captions { matches.misses[caption.key] = "capture unreadable" }
            return matches
        }
        var found: [(caption: CaptionToMatch, ink: Int)] = []
        for caption in captions {
            switch row.ink(of: caption) {
            case .found(let ink): found.append((caption, ink))
            case .missed(let reason): matches.misses[caption.key] = reason
            }
        }
        let lift = row.pillLift() ?? SIMD3(repeating: filmedPillLift)
        let named = Dictionary(found.map { ($0.ink, $0.caption.name) }, uniquingKeysWith: { kept, _ in kept })
        let fitted = row.fitNames(named)
        for (caption, ink) in found {
            guard let fit = fitted[ink], let look = row.look(for: caption, ink: ink, fit: fit, lift: lift) else {
                matches.misses[caption.key] = "no plate could be made"
                continue
            }
            matches.looks[caption.key] = look
        }
        return matches
    }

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
    /// room between them another name takes; and a plate short of the row's `edges`. A name takes no more of the room
    /// between two names than half, unless the other needs less.
    static func nameRoom(_ row: [Fitting], within edges: ClosedRange<CGFloat>) -> [CGFloat?] {
        row.indices.map { index in
            guard let wanted = row[index].nameHalf else { return nil }
            let middle = row[index].middle
            let sides = [index - 1, index + 1].map { side -> CGFloat in
                guard row.indices.contains(side) else {
                    return side < index ? middle - edges.lowerBound - plateSide : edges.upperBound - plateSide - middle
                }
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
    /// `nameGap` leaves its own pill the room.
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
            return max(lower, edges.lowerBound)...min(upper, edges.upperBound)
        }
    }

    /// `name` set as the names are, cut short with an ellipsis where its ink is wider than `inkWidth`; nil where not
    /// even that fits.
    static func line(for name: String, inkWithin inkWidth: CGFloat, color: CGColor?) -> CTLine? {
        let line = MissionControlCaptionLook.textLine(name, size: fontSize, color: color)
        guard self.inkWidth(of: line) > inkWidth else { return line }
        let ellipsis = MissionControlCaptionLook.textLine("…", size: fontSize, color: color)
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

    // MARK: - Debugging

    /// Writes the capture and each plate made from it to Spaceman's caches folder.
    private static func saveDebugImages(
        _ image: CGImage, matches: MissionControlCaptionLook.Matches, display: CGDirectDisplayID
    ) {
        guard let folder = MissionControlCaptionLook.debugFolder() else { return }
        MissionControlCaptionLook.write(image, to: folder.appendingPathComponent("display-\(display)-names-row.png"))
        for (index, key) in matches.looks.keys.sorted().enumerated() {
            guard let look = matches.looks[key] else { continue }
            for (kind, variant) in [("plain", look.plain), ("current", look.current)] {
                guard let variant else { continue }
                MissionControlCaptionLook.write(
                    variant.image, to: folder.appendingPathComponent("display-\(display)-plate-\(index)-\(kind).png"))
            }
        }
    }
}

// MARK: - The row as captured

extension NamesRowPlates {

    /// What finding a caption's ink in the capture found: its place among the row's inks, or why there was none.
    enum InkFinding: Equatable {
        case found(Int)
        case missed(String)
    }

    /// A caption's ink in the capture, in its pixels: its columns, the right one exclusive, and its top row.
    struct Ink: Equatable {
        let left: Int
        let right: Int
        let top: Int

        var middle: Double { Double(left + right) / 2 }
        var halfWidth: Double { Double(right - left) / 2 }
    }

    /// The names row as captured at rest: its pixels, the band's level in each column, and each caption's ink, left
    /// to right, on the baseline the row's captions share.
    struct CapturedRow {
        let pixels: Pixels
        let origin: CGPoint
        let scale: CGFloat
        let baseline: CGFloat
        let band: [Double]
        let inks: [Ink]

        /// The row in `image`, whose top-left pixel sits at `origin` with `scale` pixels to the point, as it lies
        /// along `caption`, one of its captions, its baseline `baselineBelowCentre` below the caption's centre.
        init?(
            _ image: CGImage, origin: CGPoint, scale: CGFloat, along caption: CaptionToMatch,
            baselineBelowCentre: CGFloat
        ) {
            guard let pixels = Pixels(image) else { return nil }
            self.pixels = pixels
            self.origin = origin
            self.scale = scale
            baseline = caption.centre.y + baselineBelowCentre
            let bottom = min(Self.pixel(caption.barTop + plateBottom, from: origin.y, scale: scale), pixels.height)
            let bandTop = max(bottom - Int((bandRows * scale).rounded()), 0)
            guard bottom > bandTop else { return nil }
            band = (0..<pixels.width).map { x in
                let levels = (bandTop..<bottom).map { pixels.luminance(x, $0) }.sorted()
                return levels[levels.count / 2]
            }
            let inkTop = max(Self.pixel(baseline - inkAbove, from: origin.y, scale: scale), 0)
            let inkBottom = min(Self.pixel(baseline + inkBelow, from: origin.y, scale: scale), pixels.height)
            guard inkBottom > inkTop else { return nil }
            inks = Self.inks(in: pixels, band: band, rows: inkTop..<inkBottom, gap: Int((captionGap * scale).rounded()))
        }

        /// The pixel row or column of `points` (AX coordinates), the capture's first at `start`.
        static func pixel(_ points: CGFloat, from start: CGFloat, scale: CGFloat) -> Int {
            Int(((points - start) * scale).rounded())
        }

        /// Each run of columns holding ink in `rows`, joined across gaps up to `gap` columns, with its top row.
        private static func inks(in pixels: Pixels, band: [Double], rows: Range<Int>, gap: Int) -> [Ink] {
            var inks: [Ink] = []
            var run: (left: Int, right: Int, top: Int)?
            for x in 0..<pixels.width {
                guard let top = rows.first(where: { pixels.luminance(x, $0) > band[x] + inkOverBand }) else { continue }
                if let open = run, x - open.right <= gap {
                    run = (open.left, x + 1, min(open.top, top))
                } else {
                    if let open = run { inks.append(Ink(left: open.left, right: open.right, top: open.top)) }
                    run = (x, x + 1, top)
                }
            }
            if let open = run { inks.append(Ink(left: open.left, right: open.right, top: open.top)) }
            return inks
        }

        /// `points` across, in the capture's pixels, unrounded.
        func column(_ points: CGFloat) -> Double {
            Double((points - origin.x) * scale)
        }

        /// The baseline's pixel row.
        var baselineRow: Int {
            Self.pixel(baseline, from: origin.y, scale: scale)
        }

        /// The place among `inks` of `caption`'s ink: the one under its middle, a point either side allowed, whose top
        /// sits where the baseline puts the top of the text it covers, as it does with the row at rest.
        func ink(of caption: CaptionToMatch) -> InkFinding {
            let middle = column(caption.centre.x), slack = Double(scale)
            guard let place = inks.firstIndex(where: {
                Double($0.left) - slack <= middle && middle < Double($0.right) + slack
            }) else { return .missed("no ink under the caption") }
            let ink = inks[place]
            guard ink.left > 0, ink.right < pixels.width else { return .missed("cut off at the screen's edge") }
            let textTop = MissionControlCaptionLook.inkBounds(of: caption.covers, size: fontSize).maxY
            let expected = Double(baselineRow) - Double(textTop * scale)
            let off = (Double(ink.top) - expected) / Double(scale)
            guard abs(off) <= Double(restSlack) else {
                return .missed(String(format: "ink %.1fpt off the row at rest", off))
            }
            return .found(place)
        }

        /// Whether the caption whose ink is `ink` sits in the pill: the band beside its ink, 10 down at rest, brighter
        /// than above it, 5 down, by `pillOverBand`.
        func sitsInPill(_ ink: Ink) -> Bool {
            let columns = max(ink.left - px(8), 0)..<max(ink.left - px(4), 0)
            let inside = medianLevel(columns: columns, rows: (baselineRow - px(16))..<(baselineRow - px(13)))
            let above = medianLevel(columns: columns, rows: (baselineRow - px(22))..<(baselineRow - px(20)))
            guard let inside, let above else { return false }
            return inside - above > pillOverBand
        }

        /// How far the pill lifts the band in each channel, read under the pill on the row, nil where none is: its
        /// pixels against the band filled in under it, clear of its edges and its text.
        func pillLift() -> SIMD3<Double>? {
            guard let ink = inks.first(where: sitsInPill) else { return nil }
            let pill = pillRect(round: ink.middle, inkHalf: ink.halfWidth)
            guard let region = PixelRect(enclosing: pill, margin: px(inkMargin) + 2, in: pixels),
                  var patch = Patch(pixels, region: region)
            else { return nil }
            var mask = Mask(region: region)
            mask.mark(pill)
            let text = textMask(of: ink, covering: nil, in: region)
            mask.add(text)
            mask.dilate(by: px(inkMargin))
            let original = patch
            patch.fill(mask)
            var clear = Mask(region: region)
            clear.mark(pill.insetBy(dx: Double(px(2)), dy: Double(px(2))))
            var near = text
            near.dilate(by: px(2))
            let lifts = clear.indices.filter { !near.bits[$0] }.map { original.values[$0] - patch.values[$0] }
            guard !lifts.isEmpty else { return nil }
            func median(_ values: [Float]) -> Double { Double(values.sorted()[values.count / 2]) }
            return SIMD3(median(lifts.map(\.x)), median(lifts.map(\.y)), median(lifts.map(\.z)))
        }

        /// The names fitted to the row, by the place of each named caption's ink: the name's line, cut short to its
        /// room, and the plate's span, in pixels.
        func fitNames(_ named: [Int: String]) -> [Int: (line: CTLine, span: ClosedRange<Double>)] {
            let white = CGColor(colorSpace: pixels.colorSpace, components: [1, 1, 1, 1])
            let fitting = { (place: Int, nameHalf: CGFloat?) in
                Fitting(middle: CGFloat(inks[place].middle) / scale, nativeHalf: CGFloat(inks[place].halfWidth) / scale,
                        nameHalf: nameHalf)
            }
            let wanted = inks.indices.map { place in
                fitting(place, named[place].map {
                    NamesRowPlates.inkWidth(of: MissionControlCaptionLook.textLine($0, size: fontSize, color: nil)) / 2
                })
            }
            let edges = 0...(CGFloat(pixels.width) / scale)
            let room = nameRoom(wanted, within: edges)
            var lines: [Int: CTLine] = [:]
            for (place, name) in named {
                guard let half = room[place], let line = line(for: name, inkWithin: 2 * half, color: white)
                else { continue }
                lines[place] = line
            }
            let drawn = inks.indices.map { place in
                fitting(place, lines[place].map { NamesRowPlates.inkWidth(of: $0) / 2 })
            }
            let spans = plateSpans(drawn, within: edges)
            return lines.reduce(into: [:]) { fitted, entry in
                guard let span = spans[entry.key] else { return }
                fitted[entry.key] = (entry.value, Double(span.lowerBound * scale)...Double(span.upperBound * scale))
            }
        }

        /// `caption`'s look: its plate across `fit`'s span, its ink, at `place` among the row's, and the pill if it
        /// sits in one filled in, with its name on it, and in the current desktop's pill lifting the band by `lift`.
        /// The current one stays opaque across the native pill, which shows round the native ink while its desktop is
        /// current, wider than ours round a shorter name.
        func look(
            for caption: CaptionToMatch, ink place: Int, fit: (line: CTLine, span: ClosedRange<Double>),
            lift: SIMD3<Double>
        ) -> NativeCaptionLook? {
            let ink = inks[place]
            let inPill = sitsInPill(ink)
            let top = Self.pixel(caption.barTop + plateTop - edgeFade, from: origin.y, scale: scale)
            let bottom = min(Self.pixel(caption.barTop + plateBottom, from: origin.y, scale: scale), pixels.height)
            let plate = PixelRect(left: max(Int(fit.span.lowerBound.rounded(.down)), 0), top: max(top, 0),
                                  right: min(Int(fit.span.upperBound.rounded(.up)), pixels.width), bottom: bottom)
            guard plate.width > 0, plate.height > 0,
                  let fill = filled(ink, covering: caption.covers, inPill: inPill, plate: plate)
            else { return nil }
            let name = NameOnPlate(line: fit.line, middle: ink.middle - Double(plate.left),
                                   baseline: Double(baselineRow - plate.top), scale: scale)
            let nativePill = pillRect(round: ink.middle, inkHalf: ink.halfWidth)
                .offsetBy(dx: -Double(plate.left), dy: -Double(plate.top))
            guard let plain = name.image(on: fill.patch, pill: nil, keeping: fill.covered, space: pixels.colorSpace),
                  let current = name.image(on: fill.patch, pill: (pillRect(for: name, on: plate), lift),
                                           keeping: fill.covered.map { $0.union(nativePill) } ?? nativePill,
                                           space: pixels.colorSpace)
            else { return nil }
            let variant = { (image: CGImage) in
                NativeCaptionLook.Variant(
                    frame: CGRect(x: origin.x + CGFloat(plate.left) / scale - caption.centre.x,
                                  y: origin.y + CGFloat(plate.top) / scale - caption.centre.y,
                                  width: CGFloat(plate.width) / scale, height: CGFloat(plate.height) / scale),
                    top: origin.y + CGFloat(plate.top) / scale - caption.barTop, image: image,
                    baseline: CGFloat(baselineRow - plate.top) / scale)
            }
            let summary = String(format: "plate %dx%dpx, ink %d-%d, %@", plate.width, plate.height, ink.left,
                                 ink.right, inPill ? "in the pill" : "plain")
            var look = NativeCaptionLook(plain: variant(plain), current: variant(current), wasCurrent: inPill,
                                         summary: summary)
            look.textColor = CGColor(colorSpace: pixels.colorSpace, components: [1, 1, 1, 1])
            look.capturedX = caption.centre.x
            look.refreshLevels = refreshLevels
            return look
        }

        /// The band across `plate`, with `ink`, the caption reading `covers`, and, `inPill`, its pill filled in from
        /// round them, and the bounds, in the plate's pixels, of what they cover: the ink and the pills, short of the
        /// antialiased edges filled in round them. So is any of another caption's pill that reaches the plate: the
        /// plates stop short of the pills, but one caught in a plate would be worn, lit, whichever desktop is current.
        func filled(
            _ ink: Ink, covering covers: String, inPill: Bool, plate: PixelRect
        ) -> (patch: Patch, covered: CGRect?)? {
            let pill = inPill ? pillRect(round: ink.middle, inkHalf: ink.halfWidth) : nil
            let text = CGRect(x: Double(ink.left), y: Double(baselineRow - px(inkAbove)),
                              width: Double(ink.right - ink.left), height: Double(px(inkAbove + inkBelow)))
            let reach = pill.map { text.union($0) } ?? text
            guard let region = PixelRect(enclosing: reach, margin: px(inkMargin) + 2, in: pixels)?.union(plate),
                  var patch = Patch(pixels, region: region)
            else { return nil }
            var mask = Mask(region: region)
            if let pill { mask.mark(pill) }
            for other in inks where other != ink && sitsInPill(other) {
                mask.mark(pillRect(round: other.middle, inkHalf: other.halfWidth))
            }
            mask.add(textMask(of: ink, covering: covers, in: region))
            let covered = mask.bounds(within: plate)
            mask.dilate(by: px(inkMargin))
            patch.fill(mask)
            return (patch.cropped(to: plate, from: region), covered)
        }

        /// The ink of the caption whose ink is `ink`, in `region`: its pixels over the band, and where the text it
        /// `covers`, if known, is set on its ink's middle and the baseline, for the antialiased edges the threshold
        /// leaves.
        private func textMask(of ink: Ink, covering covers: String?, in region: PixelRect) -> Mask {
            var mask = Mask(region: region)
            let rows = max(baselineRow - px(inkAbove), region.top)..<min(baselineRow + px(inkBelow), region.bottom)
            for y in rows {
                for x in max(ink.left, region.left)..<min(ink.right, region.right)
                where pixels.luminance(x, y) > band[x] + inkOverBand {
                    mask.bits[region.index(x, y)] = true
                }
            }
            guard let covers else { return mask }
            let white = CGColor(gray: 1, alpha: 1)
            let set = NameOnPlate(line: MissionControlCaptionLook.textLine(covers, size: fontSize, color: white),
                                  middle: ink.middle - Double(region.left), baseline: Double(baselineRow - region.top),
                                  scale: scale)
            for (index, covered) in set.coverage(width: region.width, height: region.height).enumerated()
            where covered > 0 {
                mask.bits[index] = true
            }
            return mask
        }

        /// The pill round ink `inkHalf` pixels either side of `middle`, in pixels of the capture.
        private func pillRect(round middle: Double, inkHalf: Double) -> CGRect {
            let left = middle - inkHalf - Double(pillLeft * scale), right = middle + inkHalf + Double(pillRight * scale)
            let top = Double(baselineRow) - Double(pillAbove * scale)
            return CGRect(x: left, y: top, width: right - left, height: Double((pillAbove + pillBelow) * scale))
        }

        /// Our own pill round `name`, in pixels of `plate`.
        private func pillRect(for name: NameOnPlate, on plate: PixelRect) -> CGRect {
            let half = Double(NamesRowPlates.inkWidth(of: name.line) * scale) / 2
            return pillRect(round: name.middle + Double(plate.left), inkHalf: half)
                .offsetBy(dx: -Double(plate.left), dy: -Double(plate.top))
        }

        private func medianLevel(columns: Range<Int>, rows: Range<Int>) -> Double? {
            let rows = max(rows.lowerBound, 0)..<min(max(rows.upperBound, 0), pixels.height)
            let levels = rows.flatMap { y in columns.map { pixels.luminance($0, y) } }.sorted()
            return levels.isEmpty ? nil : levels[levels.count / 2]
        }

        private func px(_ points: CGFloat) -> Int {
            Int((points * scale).rounded())
        }
    }
}

// MARK: - Pixels of a plate

extension NamesRowPlates {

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

    /// A rect of whole pixels of a capture, right and bottom exclusive.
    struct PixelRect: Equatable {
        let left: Int
        let top: Int
        let right: Int
        let bottom: Int

        var width: Int { right - left }
        var height: Int { bottom - top }

        /// The pixels `rect` touches, and `margin` more round it, within `pixels`; nil where none is.
        init?(enclosing rect: CGRect, margin: Int, in pixels: Pixels) {
            left = max(Int(rect.minX.rounded(.down)) - margin, 0)
            top = max(Int(rect.minY.rounded(.down)) - margin, 0)
            right = min(Int(rect.maxX.rounded(.up)) + margin, pixels.width)
            bottom = min(Int(rect.maxY.rounded(.up)) + margin, pixels.height)
            guard right > left, bottom > top else { return nil }
        }

        init(left: Int, top: Int, right: Int, bottom: Int) {
            self.left = left
            self.top = top
            self.right = right
            self.bottom = bottom
        }

        func union(_ other: Self) -> Self {
            PixelRect(left: min(left, other.left), top: min(top, other.top), right: max(right, other.right),
                      bottom: max(bottom, other.bottom))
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

        /// The pixels marked within `rect`, which lies within this mask's, as a rect of `rect`'s pixels from its
        /// top-left; nil where none is.
        func bounds(within rect: PixelRect) -> CGRect? {
            let marked = indices.map { (x: $0 % region.width + region.left, y: $0 / region.width + region.top) }
                .filter { rect.left <= $0.x && $0.x < rect.right && rect.top <= $0.y && $0.y < rect.bottom }
            guard let left = marked.map(\.x).min(), let right = marked.map(\.x).max(),
                  let top = marked.map(\.y).min(), let bottom = marked.map(\.y).max()
            else { return nil }
            return CGRect(x: left - rect.left, y: top - rect.top, width: right + 1 - left, height: bottom + 1 - top)
        }

        /// Marks every pixel `other`, of the same rect, marks.
        mutating func add(_ other: Mask) {
            for index in other.indices { bits[index] = true }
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

        /// The pixels of `rect`, which lies within the rect these came from, `from`.
        func cropped(to rect: PixelRect, from region: PixelRect) -> Patch {
            let values = (rect.top..<rect.bottom).flatMap { y in
                (rect.left..<rect.right).map { x in self.values[region.index(x, y)] }
            }
            return Patch(width: rect.width, height: rect.height, values: values)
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
            let opacity = NamesRowPlates.edgeOpacity(width: fill.width, height: fill.height, keeping: kept,
                                                     fade: Double(edgeFade * scale))
            let coverage = pill.map { pill in
                Self.coverage(width: fill.width, height: fill.height) { context in
                    let flipped = CGRect(x: pill.rect.minX, y: Double(fill.height) - pill.rect.maxY,
                                         width: pill.rect.width, height: pill.rect.height)
                    let radius = pillRadius * scale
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
}

// MARK: - Comparing plates

/// How far apart two plates' pixels are.
enum PlatePixels {

    /// How many of two plates' pixels part by each level, 0-255: by the largest difference in any channel.
    struct Differences {
        let counts: [Int]
        let total: Int

        /// `first`'s and `second`'s; nil where they differ in size or can't be read.
        init?(_ first: CGImage, _ second: CGImage) {
            guard first.width == second.width, first.height == second.height, first.width * first.height > 0,
                  let mine = Pixels(first), let theirs = Pixels(second)
            else { return nil }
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
}
