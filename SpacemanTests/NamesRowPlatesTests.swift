//
//  NamesRowPlatesTests.swift
//  SpacemanTests
//
//  The plates of the native look on macOS 27's names row, made from frames of the owner's own film at rest, kept in
//  `Fixtures/NamesRowPlates`: b3-watch3's frame 330 at 2x, 15 desktops, Desktop 14 current. `captions.png` is the row
//  from 1560 to 2000pt across, with "Desktop 11" cut at its left edge, 12 to 15 whole and 14 in the pill; `band.png`
//  is 380 to 580pt, band with no caption. Both span the top 50pt.
//

import AppKit
import CoreText
import ImageIO
import XCTest
@testable import Spaceman

final class NamesRowPlatesTests: XCTestCase {

    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Fixtures/NamesRowPlates")
    private let scale: CGFloat = 2
    /// Where `captions.png` starts across the screen.
    private let captionsLeft: CGFloat = 1560
    /// The native ink's middles of Desktops 12-15 across the screen, as the fixture shows them.
    private let inkMiddles: [CGFloat] = [1634.25, 1730, 1826.25, 1922.25]
    /// Where WindowManager's Accessibility has each caption's middle: 0.2 left of its ink's, as filmed.
    private let axOffInk: CGFloat = -0.2
    /// The names row's baseline, below the screen's top.
    private let baseline: CGFloat = 26

    private func image(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> CGImage {
        let url = Self.folder.appendingPathComponent(name + ".png")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), file: file, line: line)
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil), file: file, line: line)
    }

    /// Desktop `number`'s caption on the fixture's row, named `name`, its middle where Accessibility has it unless
    /// `middle` says, `drop` below its place at rest.
    private func caption(
        _ number: Int, named name: String, middle: CGFloat? = nil, drop: CGFloat = 0
    ) -> CaptionToMatch {
        CaptionToMatch(
            key: "Desktop \(number)", centre: CGPoint(x: middle ?? inkMiddles[number - 12] + axOffInk,
                                                      y: baseline - WindowManagerGeometry.labelAboveBaseline + drop),
            barTop: 0, barBottom: 40, maxWidth: 90, covers: "Desktop \(number)", name: name)
    }

    private func plates(_ captions: [CaptionToMatch]) throws -> MissionControlCaptionLook.Matches {
        NamesRowPlates.plates(in: try image("captions"), origin: CGPoint(x: captionsLeft, y: 0), scale: scale,
                              captions: captions, baselineBelowCentre: WindowManagerGeometry.labelAboveBaseline)
    }

    /// The fixture's row, as it lies along `caption`.
    private func capturedRow(along caption: CaptionToMatch) throws -> NamesRowPlates.CapturedRow {
        try XCTUnwrap(NamesRowPlates.CapturedRow(
            image("captions"), origin: CGPoint(x: captionsLeft, y: 0), scale: scale, along: caption,
            baselineBelowCentre: WindowManagerGeometry.labelAboveBaseline))
    }

    /// The native pill round `ink`, a caption's in the fixture, in the pixels of `variant`, the plate of the caption at
    /// `middle`: its left and top inclusive, its right and bottom exclusive.
    private func nativePill(
        round ink: NamesRowPlates.Ink, on variant: NativeCaptionLook.Variant, middle: CGFloat
    ) -> (left: Int, right: Int, top: Int, bottom: Int) {
        let plateLeft = Int(((middle + variant.frame.minX - captionsLeft) * scale).rounded())
        return (left: ink.left - plateLeft - Int(NamesRowPlates.pillLeft * scale),
                right: ink.right - plateLeft + Int((NamesRowPlates.pillRight * scale).rounded(.down)),
                top: Int(((baseline - NamesRowPlates.pillAbove - variant.top) * scale).rounded()),
                bottom: Int(((baseline + NamesRowPlates.pillBelow - variant.top) * scale).rounded()))
    }

    /// The opacities of `image`'s pixels across `rect`, as much of it as lies on the image.
    private func opacity(across rect: (left: Int, right: Int, top: Int, bottom: Int), of image: CGImage) throws
        -> Set<UInt8> {
        let opacity = try alphas(image), width = image.width
        return Set((max(rect.top, 0)..<min(rect.bottom, image.height)).flatMap { y in
            (max(rect.left, 0)..<min(rect.right, width)).map { opacity[y * width + $0] }
        })
    }

    /// How opaque each pixel of `image` is, 0-255, row by row from the top-left.
    private func alphas(_ image: CGImage?, file: StaticString = #filePath, line: UInt = #line) throws -> [UInt8] {
        let image = try XCTUnwrap(image, file: file, line: line)
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), file: file, line: line)
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
    }

    /// The pixels of `image`, as `Pixels` reads a capture.
    private func pixels(_ image: CGImage?, file: StaticString = #filePath, line: UInt = #line) throws -> Pixels {
        try XCTUnwrap(image.flatMap(Pixels.init), file: file, line: line)
    }

    /// The fixture's pixel under the plate's pixel at `x`, `y`, the plate `variant` of the caption at `middle`.
    private func fixturePixel(
        under x: Int, _ y: Int, of variant: NativeCaptionLook.Variant, middle: CGFloat, in fixture: Pixels
    ) -> SIMD3<Double> {
        let left = Int(((middle + variant.frame.minX - captionsLeft) * scale).rounded())
        let top = Int((variant.top * scale).rounded())
        return fixture.color(left + x, top + y)
    }

    private func luma(_ color: SIMD3<Double>) -> Double {
        0.299 * color.x + 0.587 * color.y + 0.114 * color.z
    }

    // MARK: - The plate

    /// A plate runs from 4 to 36 below the bar's top, opaque from 6, its fade above it, and across, 14 past the wider
    /// of the native ink and the name's: "Desktop 12"'s ink runs 1599 to 1669.5, wider than "Kit". "Desktop 13" starts
    /// 25 past it, so the plate stops 13 past it on that side, where Desktop 13's pill would start.
    func testAPlateRunsFrom4To36AndFourteenPastTheInk() throws {
        let caption = caption(12, named: "Kit")
        let look = try XCTUnwrap(try plates([caption]).looks[caption.key])
        let plain = try XCTUnwrap(look.plain)

        XCTAssertEqual(NamesRowPlates.plateTop, 6)
        XCTAssertEqual(NamesRowPlates.plateBottom, 36)
        XCTAssertEqual(plain.top, NamesRowPlates.plateTop - NamesRowPlates.edgeFade)
        XCTAssertEqual(plain.frame.height, NamesRowPlates.plateBottom - plain.top)
        XCTAssertEqual(caption.centre.x + plain.frame.minX, 1599 - 14, accuracy: 0.5)
        XCTAssertEqual(caption.centre.x + plain.frame.maxX, 1669.5 + 13, accuracy: 0.5)
        XCTAssertEqual(plain.frame.minY + caption.centre.y, plain.top, "placed from the caption's middle")
        XCTAssertEqual(look.current?.frame, plain.frame)
    }

    /// Outside the ink a plate is the band as captured, pixel for pixel, and in its fading edges the band as captured
    /// as far as it is opaque: at rest it can't be told from it.
    func testOutsideTheInkAPlateIsTheBandAsCaptured() throws {
        let caption = caption(13, named: "Kit")
        let plain = try XCTUnwrap(try plates([caption]).looks[caption.key]?.plain)
        let plate = try pixels(plain.image), fixture = try pixels(image("captions"))
        let opacity = try alphas(plain.image)

        for y in 0..<plate.height {
            for x in [0, 1, 2, 3, 4, 5, plate.width - 6, plate.width - 5, plate.width - 4, plate.width - 3,
                      plate.width - 2, plate.width - 1] {
                let band = fixturePixel(under: x, y, of: plain, middle: caption.centre.x, in: fixture)
                let shown = band * Double(opacity[y * plate.width + x]) / 255
                for channel in 0..<3 {
                    XCTAssertEqual(plate.color(x, y)[channel], shown[channel], accuracy: 1, "at \(x),\(y)")
                }
            }
        }
    }

    // MARK: - The edges

    /// A plate fades in from clear over its outermost 2pt, 4 pixels at 2x, on every side, a quarter more opaque each
    /// pixel in, its corners as faint as the fainter of their two sides: the band it was captured from meets the band
    /// round it with no seam.
    func testAPlateFadesInOverTwoPointsFromEachEdge() {
        XCTAssertEqual(NamesRowPlates.edgeFade, 2)
        let width = 20, height = 12
        let opacity = NamesRowPlates.edgeOpacity(
            width: width, height: height, keeping: CGRect(x: 8, y: 5, width: 4, height: 2), fade: 4)
        let ramp: [Float] = [0.25, 0.5, 0.75]

        XCTAssertEqual(Array(opacity[6 * width..<7 * width]),
                       ramp + Array(repeating: 1, count: width - 6) + ramp.reversed())
        XCTAssertEqual((0..<height).map { opacity[$0 * width + 10] },
                       ramp + Array(repeating: 1, count: height - 6) + ramp.reversed())
        XCTAssertEqual([opacity[0], opacity[width], opacity[width + 1], opacity[width * height - 1]],
                       [0.25, 0.25, 0.5, 0.25])
    }

    /// Where the ink or the pill lies nearer an edge than the fade, the fade there is shortened to end on it: opaque
    /// from the first pixel touching it, and where it reaches the edge, no fade at all.
    func testAFadeIsShortenedWhereTheInkOrPillLiesNearerTheEdge() {
        let near = NamesRowPlates.edgeOpacity(
            width: 8, height: 1, keeping: CGRect(x: 2.5, y: 0, width: 5.5, height: 1), fade: 4)
        XCTAssertEqual(near, [0.4, 0.8, 1, 1, 1, 1, 1, 1])

        let touching = NamesRowPlates.edgeOpacity(
            width: 8, height: 1, keeping: CGRect(x: 0, y: 0, width: 4, height: 1), fade: 4)
        XCTAssertEqual(touching, [1, 1, 1, 1, 1, 0.75, 0.5, 0.25])
    }

    /// "Desktop 12"'s plain plate fades in from every side over 2pt, its ink and middle opaque: opaque from 6 below the
    /// bar's top, as before it faded, and to 34, its ink 10 below its top and 14 in from its left.
    func testAPlatesEdgesFadeAndItsMiddleStaysOpaque() throws {
        let caption = caption(12, named: "Kit")
        let image = try XCTUnwrap(try plates([caption]).looks[caption.key]?.plain?.image)
        let opacity = try alphas(image), width = image.width, height = image.height
        let ramp: [UInt8] = [64, 128, 191, 255]

        let middle = height / 2
        XCTAssertEqual(Array(opacity[middle * width..<middle * width + 4]), ramp)
        XCTAssertEqual(Array(opacity[(middle + 1) * width - 4..<(middle + 1) * width]), ramp.reversed())
        XCTAssertEqual((0..<4).map { opacity[$0 * width + width / 2] }, ramp)
        XCTAssertEqual((height - 4..<height).map { opacity[$0 * width + width / 2] }, ramp.reversed())
        let inside = (4..<height - 4).flatMap { y in (4..<width - 4).map { opacity[y * width + $0] } }
        XCTAssertEqual(Set(inside), [255])
    }

    /// The current plate of a caption captured plain stays opaque across the native pill, which shows round its ink
    /// while its desktop is current: "Kit" over "Desktop 12", its pill narrower than the native one, on a plate whose
    /// sides lie on the native pill's edges, as `plateSpans` puts them where the neighbours' names come as near as
    /// they may. The plain plate, under which no pill shows, still fades there.
    func testACurrentPlateStaysOpaqueAcrossTheNativePillRoundAShorterName() throws {
        let kit = caption(12, named: "Kit")
        let row = try capturedRow(along: kit)
        guard case .found(let place) = row.ink(of: kit) else { return XCTFail("no ink under Desktop 12") }
        let ink = row.inks[place]
        let line = try XCTUnwrap(NamesRowPlates.line(for: "Kit", inkWithin: 100, color: CGColor(gray: 1, alpha: 1)))
        let span = Double(ink.left) - Double(NamesRowPlates.pillLeft * scale)
            ... Double(ink.right) + Double(NamesRowPlates.pillRight * scale)
        let lift = SIMD3<Double>(repeating: NamesRowPlates.filmedPillLift)
        let look = try XCTUnwrap(row.look(for: kit, ink: place, fit: (line, span), lift: lift))
        XCTAssertFalse(look.wasCurrent)
        let current = try XCTUnwrap(look.current), plain = try XCTUnwrap(look.plain)
        let pill = nativePill(round: ink, on: current, middle: kit.centre.x)
        XCTAssertEqual(pill.left, 0)
        XCTAssertGreaterThanOrEqual(pill.right, current.image.width - 1)

        XCTAssertEqual(try opacity(across: pill, of: current.image), [255])
        let middle = (pill.top + pill.bottom) / 2
        XCTAssertEqual(try alphas(plain.image)[middle * plain.image.width], 64)
    }

    /// "Desktop 14", in the pill when captured, has the pill under its plain plate filled in, and the plate stops
    /// short of its neighbour's pill, under 2pt past its own: the fade there ends on the pill, all of which is opaque.
    func testAPillNearerAPlatesSideThanTheFadeStaysOpaque() throws {
        let caption = caption(14, named: "Kit")
        let plain = try XCTUnwrap(try plates([caption]).looks[caption.key]?.plain)
        let row = try capturedRow(along: caption)
        let ink = try XCTUnwrap(row.inks.first(where: row.sitsInPill))
        let pill = nativePill(round: ink, on: plain, middle: caption.centre.x)
        let opacity = try alphas(plain.image), width = plain.image.width
        XCTAssertGreaterThan(pill.left, 0)
        XCTAssertLessThan(pill.left, 4, "the pill nearer the plate's side than the fade")

        XCTAssertEqual(try self.opacity(across: pill, of: plain.image), [255])
        let middle = (pill.top + pill.bottom) / 2
        XCTAssertEqual((0..<pill.left).map { opacity[middle * width + $0] },
                       (1...pill.left).map { UInt8((Double($0) / Double(pill.left) * 255).rounded()) },
                       "rising over the \(pill.left) pixels to the pill")
    }

    /// Under "Desktop 13" the plate is the band filled in from round it: no native ink left, within 3 levels of the
    /// band's own level in each column, measured below the text.
    func testTheNativeInkIsFilledInFromTheBandRoundIt() throws {
        let caption = caption(13, named: "F")
        let plain = try XCTUnwrap(try plates([caption]).looks[caption.key]?.plain)
        let plate = try pixels(plain.image), fixture = try pixels(image("captions"))
        // "Desktop", left of the name drawn at the ink's middle, 10 to 0 above the baseline.
        let columns = Int((14 * scale).rounded())..<Int(((14 + 25) * scale).rounded())
        let rows = Int(((baseline - 10 - plain.top) * scale).rounded())
            ..< Int(((baseline - plain.top) * scale).rounded())
        let bandRow = Int((36 - plain.top) * scale)

        var worst = 0.0
        for y in rows {
            for x in columns {
                let filled = luma(plate.color(x, y))
                let band = luma(fixturePixel(under: x, bandRow, of: plain, middle: caption.centre.x, in: fixture))
                worst = max(worst, abs(filled - band))
            }
        }
        XCTAssertLessThan(worst, 3)
    }

    /// The fill, on band no caption crosses, comes within a level of the pixels it fills: "Desktop 5" set on it, its
    /// pixels and 1.5pt round them filled in from the band round, and set against the band they replace.
    func testTheFillOnEmptyBandComesWithinALevelOfIt() throws {
        let band = try pixels(image("band"))
        let region = NamesRowPlates.PixelRect(left: 40, top: 8, right: band.width - 40, bottom: 76)
        let original = try XCTUnwrap(NamesRowPlates.Patch(band, region: region))
        var patch = original
        var mask = NamesRowPlates.Mask(region: region)
        let text = NamesRowPlates.NameOnPlate(
            line: MissionControlCaptionLook.textLine("Desktop 5", size: 14, color: CGColor(gray: 1, alpha: 1)),
            middle: Double(region.width) / 2, baseline: Double(52 - region.top), scale: scale)
        for (index, covered) in text.coverage(width: region.width, height: region.height).enumerated()
        where covered > 0 {
            mask.bits[index] = true
        }
        mask.dilate(by: 3)

        patch.fill(mask)

        let errors = mask.indices.map { index -> Double in
            let apart = SIMD3<Double>(patch.values[index] - original.values[index])
            return (apart * apart).sum() / 3
        }
        XCTAssertGreaterThan(errors.count, 2000)
        let rms = (errors.reduce(0, +) / Double(errors.count)).squareRoot()
        XCTAssertLessThan(rms, 1, "rms \(rms) levels")
        XCTAssertLessThan(errors.max()?.squareRoot() ?? 0, 3)
    }

    /// The fill reaches its rest: each pixel the mean of its four neighbours, within a few hundredths of a level.
    func testTheFillLeavesEachPixelTheMeanOfItsNeighbours() throws {
        let band = try pixels(image("band"))
        let region = NamesRowPlates.PixelRect(left: 100, top: 10, right: 300, bottom: 70)
        var patch = try XCTUnwrap(NamesRowPlates.Patch(band, region: region))
        var mask = NamesRowPlates.Mask(region: region)
        mask.mark(CGRect(x: 120, y: 20, width: 160, height: 40))

        patch.fill(mask)

        for index in mask.indices {
            let x = index % region.width, y = index / region.width
            let around = [index - 1, index + 1, index - region.width, index + region.width].map { patch.values[$0] }
            let mean = around.reduce(SIMD3<Float>(), +) / 4
            let apart = mean - patch.values[index]
            XCTAssertLessThan(max(apart.max(), -apart.min()), 0.2, "at \(x),\(y)")
        }
    }

    // MARK: - The pill

    /// The pill is read where it is, round "Desktop 14": the band under it lifted by 35 levels in every channel.
    func testThePillsLiftIsReadFromTheCapture() throws {
        let row = try capturedRow(along: caption(12, named: "Kit"))
        let lift = try XCTUnwrap(row.pillLift())

        for channel in [lift.x, lift.y, lift.z] { XCTAssertEqual(channel, 35, accuracy: 1.5) }
        XCTAssertEqual(row.inks.filter(row.sitsInPill).map { CGFloat($0.middle) / scale + captionsLeft },
                       [inkMiddles[2]])
    }

    /// "Desktop 14"'s plain plate has the pill filled in with the band; its current one has our own pill round the
    /// name, the band lifted by the pill's 35.
    func testTheCurrentCaptionsPillIsFilledInAndRedrawnRoundTheName() throws {
        let caption = caption(14, named: "Kit")
        let look = try XCTUnwrap(try plates([caption]).looks[caption.key])
        XCTAssertTrue(look.wasCurrent)
        let plain = try pixels(look.plain?.image), current = try pixels(look.current?.image)
        let fixture = try pixels(image("captions"))
        // 10 below the bar's top, 8 left of the name's ink: in the native pill and in ours.
        let kitHalf = NamesRowPlates.inkWidth(of: MissionControlCaptionLook.textLine("Kit", size: 14, color: nil)) / 2
        let plate = try XCTUnwrap(look.plain), plateLeft = plate.frame.minX + caption.centre.x
        let x = Int(((inkMiddles[2] - kitHalf - 8 - plateLeft) * scale).rounded())
        let y = Int(((10 - plate.top) * scale).rounded())
        let band = luma(fixture.color(Int((inkMiddles[2] - captionsLeft) * scale), Int(5 * scale)))
        let pill = luma(fixture.color(Int((inkMiddles[2] - 30 - captionsLeft) * scale), Int(10 * scale)))
        XCTAssertGreaterThan(pill - band, 30, "the fixture's pill")

        XCTAssertEqual(luma(plain.color(x, y)), band, accuracy: 3)
        XCTAssertEqual(luma(current.color(x, y)), band + 35, accuracy: 3)
    }

    /// A caption not in the pill when captured still has a current look, with our pill lifting its band as the
    /// capture's pill does.
    func testACaptionOutOfThePillGetsAPillAsTheCapturesLifts() throws {
        let caption = caption(12, named: "Kit")
        let look = try XCTUnwrap(try plates([caption]).looks[caption.key])
        XCTAssertFalse(look.wasCurrent)
        let plain = try pixels(look.plain?.image), current = try pixels(look.current?.image)
        let top = try XCTUnwrap(look.plain).top
        let x = plain.width / 2 - Int((12 * scale).rounded()), y = Int(((10 - top) * scale))

        let apart = current.color(x, y) - plain.color(x, y)
        for channel in [apart.x, apart.y, apart.z] { XCTAssertEqual(channel, 35, accuracy: 1.5) }
    }

    // MARK: - The name

    /// The name's ink, white, sits on the baseline 6 above the button's bottom, its middle on the native ink's
    /// middle, though Accessibility's is 0.7 off it.
    func testTheNameSitsOnTheBaselineCentredOnTheNativeInk() throws {
        let caption = caption(15, named: "Kit", middle: inkMiddles[3] - 0.7)
        let plain = try XCTUnwrap(try plates([caption]).looks[caption.key]?.plain)
        let plate = try pixels(plain.image)

        var ink: (left: Int, right: Int, bottom: Int)?
        for y in 0..<plate.height {
            for x in 0..<plate.width where luma(plate.color(x, y)) > 200 {
                ink = (min(ink?.left ?? x, x), max(ink?.right ?? x, x + 1), max(ink?.bottom ?? y, y + 1))
            }
        }
        let found = try XCTUnwrap(ink)
        let brightest = (0..<plate.height).flatMap { y in (0..<plate.width).map { plate.color($0, y) } }
            .max { luma($0) < luma($1) }
        XCTAssertEqual(brightest, SIMD3(255, 255, 255), "opaque white")
        let middle = caption.centre.x + plain.frame.minX + CGFloat(found.left + found.right) / 2 / scale
        XCTAssertEqual(middle, inkMiddles[3], accuracy: 0.5)
        XCTAssertEqual(plain.top + CGFloat(found.bottom) / scale, baseline, accuracy: 0.5)
        XCTAssertEqual(plain.baseline + plain.top, baseline)
        let kit = NamesRowPlates.inkWidth(of: MissionControlCaptionLook.textLine("Kit", size: 14, color: nil))
        XCTAssertEqual(CGFloat(found.right - found.left) / scale, kit, accuracy: 1, "SF Pro Regular 14")
    }

    /// The white ink of the name on `variant`, across the screen.
    private func nameInk(on variant: NativeCaptionLook.Variant, middle: CGFloat) throws -> ClosedRange<CGFloat> {
        let plate = try pixels(variant.image)
        let columns = (0..<plate.width).filter { x in (0..<plate.height).contains { luma(plate.color(x, $0)) > 200 } }
        let left = try XCTUnwrap(columns.first), right = try XCTUnwrap(columns.last) + 1
        let plateLeft = middle + variant.frame.minX
        return (plateLeft + CGFloat(left) / scale)...(plateLeft + CGFloat(right) / scale)
    }

    /// A long name is cut short: its ink stops room for two pills, 23.75, short of each neighbour's, here left native
    /// ("Desktop 12" ends at 1669.5, "Desktop 14" starts at 1790.5), and its plate where their pills would start.
    func testALongNameIsCutShortTwoPillsFromItsNeighbours() throws {
        let caption = caption(13, named: "A very long name for a desktop")
        let plain = try XCTUnwrap(try plates([caption]).looks[caption.key]?.plain)

        let ink = try nameInk(on: plain, middle: caption.centre.x)
        XCTAssertGreaterThanOrEqual(ink.lowerBound, 1669.5 + 23.75 - 0.5)
        XCTAssertLessThanOrEqual(ink.upperBound, 1790.5 - 23.75 + 0.5)
        XCTAssertGreaterThan(ink.upperBound - ink.lowerBound, 60)
        XCTAssertLessThanOrEqual(caption.centre.x + plain.frame.maxX, 1790.5 - NamesRowPlates.pillLeft + 0.5)
        XCTAssertGreaterThanOrEqual(caption.centre.x + plain.frame.minX, 1669.5 + NamesRowPlates.pillRight - 0.5)
    }

    /// Beside the current desktop, a plate carries none of its pill: "Desktop 15", named long, stops where Desktop
    /// 14's pill ends, and its plain plate, nearest the pill where it's opaque, is the band unlifted.
    func testAPlateBesideTheCurrentDesktopCarriesNoneOfItsPill() throws {
        let caption = caption(15, named: "A very long name for a desktop")
        let plain = try XCTUnwrap(try plates([caption]).looks[caption.key]?.plain)
        let plate = try pixels(plain.image), fixture = try pixels(image("captions"))
        let bandRow = Int((36 - plain.top) * scale)

        let opaque = Int(NamesRowPlates.edgeFade * scale)
        for y in Int((10 - plain.top) * scale)..<Int((30 - plain.top) * scale) {
            for x in opaque..<opaque + 2 {
                let band = luma(fixturePixel(under: x, bandRow, of: plain, middle: caption.centre.x, in: fixture))
                XCTAssertEqual(luma(plate.color(x, y)), band, accuracy: 6, "at \(x),\(y)")
            }
        }
    }

    /// Any of a neighbour's pill that reaches a plate is filled in with the band, defensively: a plate cut across
    /// Desktop 14's pill, right of its ink, carries none of the pill's lift.
    func testAnyOfANeighboursPillInAPlateIsFilledIn() throws {
        let row = try capturedRow(along: caption(15, named: "Kit"))
        let current = try XCTUnwrap(row.inks.first(where: row.sitsInPill))
        let next = try XCTUnwrap(row.inks.first { $0.left > current.right })
        let plate = NamesRowPlates.PixelRect(
            left: current.right + Int(2 * scale), top: Int(NamesRowPlates.plateTop * scale), right: next.left,
            bottom: Int(NamesRowPlates.plateBottom * scale))

        let filled = try XCTUnwrap(row.filled(next, covering: "Desktop 15", inPill: false, plate: plate)?.patch)

        // Inside the pill, 2 short of its right edge, 10 to 30 below the bar's top.
        let pillRight = current.right + Int((NamesRowPlates.pillRight - 2) * scale)
        for y in Int(10 * scale)..<Int(30 * scale) {
            for x in plate.left..<pillRight {
                let value = SIMD3<Double>(filled.values[plate.index(x, y)])
                XCTAssertEqual(luma(value), row.band[x], accuracy: 6, "at \(x),\(y)")
            }
        }
    }

    // MARK: - At rest

    /// A row captured off its rest, its ink 3 below where the baseline puts it, makes no plate.
    func testARowCapturedOffItsRestMakesNoPlate() throws {
        let caption = caption(12, named: "Kit", drop: -3)
        let matches = try plates([caption])

        XCTAssertNil(matches.looks[caption.key])
        XCTAssertEqual(matches.misses[caption.key]?.hasSuffix("off the row at rest"), true)
    }

    func testACaptionWithNoInkUnderItMakesNoPlate() throws {
        let caption = caption(12, named: "Kit", middle: inkMiddles[0] + 48)
        XCTAssertEqual(try plates([caption]).misses[caption.key], "no ink under the caption")
    }

    /// Each plate is filed with where it was captured, and how far a fresh one must part from it to replace it.
    func testAPlateKnowsWhereItWasCapturedAndWhenItIsReplaced() throws {
        let caption = caption(12, named: "Kit")
        let look = try XCTUnwrap(try plates([caption]).looks[caption.key])

        XCTAssertEqual(look.capturedX, caption.centre.x)
        XCTAssertEqual(look.refreshLevels, 3)
        XCTAssertEqual(look.textColor?.components?.prefix(3).map { $0 }, [1, 1, 1])
    }

    // MARK: - Room for the names

    private typealias Fitting = NamesRowPlates.Fitting
    private let edges: ClosedRange<CGFloat> = 0...2560

    /// A caption `middle` across with native ink 70 wide, and a name over it `nameHalf` either side of its middle.
    private func fit(_ middle: CGFloat, name nameHalf: CGFloat? = nil) -> Fitting {
        Fitting(middle: middle, nativeHalf: 35, nameHalf: nameHalf)
    }

    /// A name narrower than its room keeps its width.
    func testANameWithRoomKeepsItsWidth() {
        let row = [fit(500), fit(595, name: 10), fit(690)]
        XCTAssertEqual(NamesRowPlates.nameRoom(row, within: edges), [nil, 10, nil])
    }

    /// Between captions left native, a long name stops short of each one's ink by room for both their pills, 23.75.
    func testALongNameStopsTwoPillsShortOfANativeNeighbour() {
        let row = [fit(500), fit(595, name: 90), fit(700)]
        XCTAssertEqual(NamesRowPlates.nameGap, NamesRowPlates.pillLeft + NamesRowPlates.pillRight)
        XCTAssertEqual(NamesRowPlates.nameRoom(row, within: edges)[1], 95 - 35 - 23.75)
    }

    /// Two long names share the room between them, each stopping half the names' gap short of halfway.
    func testTwoLongNamesShareTheRoomBetweenThem() {
        XCTAssertEqual(NamesRowPlates.nameRoom([fit(500, name: 90), fit(596, name: 90)], within: edges),
                       [48 - 11.875, 48 - 11.875])
    }

    /// A long name beside a short one takes the room it leaves, the short one's native ink kept clear.
    func testALongNameTakesTheRoomAShortOneLeaves() {
        XCTAssertEqual(NamesRowPlates.nameRoom([fit(500, name: 90), fit(596, name: 10)], within: edges),
                       [96 - 35 - 23.75, 10])
    }

    /// A name at the row's end has room to its edge, less a plate's side.
    func testANameAtTheRowsEndHasRoomToItsEdge() {
        XCTAssertEqual(NamesRowPlates.nameRoom([fit(60, name: 90), fit(175)], within: edges), [60 - 14, nil])
    }

    /// A plate reaches 14 past what shows of its caption, but stops where a neighbour's pill would start; and at the
    /// row's edges.
    func testAPlateStopsWhereANeighboursPillWouldStart() {
        // 30 clear before, so 14; 25 after, so 25 less the next pill's 12.
        XCTAssertEqual(NamesRowPlates.plateSpans([fit(500), fit(600, name: 10), fit(695, name: 5)], within: edges)[1],
                       551...648)
        XCTAssertEqual(NamesRowPlates.plateSpans([fit(10, name: 5)], within: edges), [0...59])
    }

    /// However long the names, fitted to their room, no plate reaches into a neighbour's pill, should that desktop be
    /// current, and each holds its own pill.
    func testNoPlateReachesIntoANeighboursPill() {
        let wanted = [fit(500), fit(595, name: 90), fit(690, name: 90), fit(785, name: 60), fit(880)]
        let room = NamesRowPlates.nameRoom(wanted, within: edges)
        let row = zip(wanted, room).map { caption, half in
            Fitting(middle: caption.middle, nativeHalf: caption.nativeHalf, nameHalf: half)
        }
        let spans = NamesRowPlates.plateSpans(row, within: edges)
        let pills = row.map { caption -> ClosedRange<CGFloat> in
            let left = caption.middle - caption.drawnHalf - NamesRowPlates.pillLeft
            return left...(caption.middle + caption.drawnHalf + NamesRowPlates.pillRight)
        }

        XCTAssertEqual(spans.compactMap { $0 }.count, 3)
        for (index, span) in spans.enumerated() {
            guard let span else { continue }
            XCTAssertTrue(span.contains(pills[index].lowerBound) && span.contains(pills[index].upperBound),
                          "\(index) holds its own pill")
            XCTAssertLessThanOrEqual(pills[index - 1].upperBound, span.lowerBound, "\(index) clear of the left")
            XCTAssertLessThanOrEqual(span.upperBound, pills[index + 1].lowerBound, "\(index) clear of the right")
        }
    }

    /// A name cut short ends in an ellipsis, its ink within the room; one that fits is set whole.
    func testANameCutShortEndsInAnEllipsis() throws {
        let line = try XCTUnwrap(NamesRowPlates.line(for: "Goosemates and friends", inkWithin: 60, color: nil))
        XCTAssertLessThanOrEqual(NamesRowPlates.inkWidth(of: line), 60)
        let runs = try XCTUnwrap(CTLineGetGlyphRuns(line) as? [CTRun])
        let last = try XCTUnwrap(runs.last)
        var glyph = CGGlyph()
        CTRunGetGlyphs(last, CFRange(location: CTRunGetGlyphCount(last) - 1, length: 1), &glyph)
        let font = NSFont.systemFont(ofSize: 14) as CTFont
        var ellipsis = CGGlyph()
        var character: UniChar = 0x2026
        XCTAssertTrue(CTFontGetGlyphsForCharacters(font, &character, &ellipsis, 1))
        XCTAssertEqual(glyph, ellipsis)
        let short = try XCTUnwrap(NamesRowPlates.line(for: "Kit", inkWithin: 60, color: nil))
        XCTAssertEqual(CTLineGetGlyphCount(short), 3)
    }

    // MARK: - Keeping plates

    /// Two plates' pixels part by levels as counted: the same by none, one lifted 5 levels by 5 throughout, one with a
    /// sliver lit by none at the 95th percentile and by the sliver's lift at the 99th.
    func testPlatesPartByTheirPixelsLevels() throws {
        let caption = caption(12, named: "Kit")
        let plain = try XCTUnwrap(try plates([caption]).looks[caption.key]?.plain?.image)
        let same = try XCTUnwrap(PlatePixels.Differences(plain, plain))
        XCTAssertEqual([same.percentile(0.95), same.percentile(0.99)], [0, 0])
        let lifted = try XCTUnwrap(PlatePixels.Differences(plain, try lifted(plain, by: 5)))
        XCTAssertEqual([lifted.percentile(0.95), lifted.percentile(0.99)], [5, 5])
        let spotted = try XCTUnwrap(PlatePixels.Differences(plain, try spotted(plain, by: 40)))
        XCTAssertEqual([spotted.percentile(0.95), spotted.percentile(0.99)], [0, 40])
        XCTAssertNil(PlatePixels.Differences(plain, try XCTUnwrap(FakeCaptures.image(width: 4, height: 4))))
    }

    /// A plate in use outlasts a fresh one within 3 levels of it, not one further apart. A look with no refresh
    /// levels, the Dock's, outlasts none.
    func testAPlateInUseOutlastsAFreshOneOnlyWithinThreeLevels() throws {
        let caption = caption(12, named: "Kit")
        let held = try XCTUnwrap(try plates([caption]).looks[caption.key])

        XCTAssertTrue(held.outlasts(try relit(held, by: 2)))
        XCTAssertFalse(held.outlasts(try relit(held, by: 6)))
        var dock = held
        dock.refreshLevels = nil
        XCTAssertFalse(dock.outlasts(try relit(held, by: 2)))
    }

    /// A plate in use with a small bright fault, as a sliver of pill or a menu bar icon caught mid-fade, too small for
    /// the 95th percentile to see, gives way to a clean capture.
    func testAPlateInUseWithASmallBrightFaultGivesWayToACleanOne() throws {
        let caption = caption(12, named: "Kit")
        let clean = try XCTUnwrap(try plates([caption]).looks[caption.key])
        let plain = try XCTUnwrap(clean.plain)
        var faulty = NativeCaptionLook(
            plain: NativeCaptionLook.Variant(frame: plain.frame, top: plain.top,
                                             image: try spotted(plain.image, by: 40), baseline: plain.baseline),
            current: clean.current, wasCurrent: clean.wasCurrent, summary: clean.summary)
        faulty.capturedX = clean.capturedX
        faulty.refreshLevels = clean.refreshLevels

        XCTAssertFalse(faulty.outlasts(clean))
    }

    /// A capture that agrees with the look in use replaces it, unless the look in use outlasts it.
    func testACaptureAgreeingWithAPlateItDoesntOutlastReplacesIt() throws {
        let caption = caption(12, named: "Kit")
        let held = try XCTUnwrap(try plates([caption]).looks[caption.key])
        let fresh = try relit(held, by: 2)

        XCTAssertTrue(NativeCaptionLook.settle(captured: fresh, held: held, outlasting: true, waiting: nil).use?.plain?
            .image === held.plain?.image)
        XCTAssertTrue(NativeCaptionLook.settle(captured: fresh, held: held, outlasting: false, waiting: nil).use?.plain?
            .image === fresh.plain?.image)
    }

    /// The looks a capture is handed to compare are those in use that can outlast it, the plates; it hands back each
    /// one's plain image that does outlast what it found.
    func testACaptureComparesThePlatesInUseWithWhatItFinds() throws {
        let caption = caption(12, named: "Kit")
        let plate = try XCTUnwrap(try plates([caption]).looks[caption.key])
        var looks = CaptionLooks()
        let keys = ["Kit", "Mail"].map { name in
            CaptionLooks.Keys(screen: "0,0", exact: "0,0|Desktop 12|\(name)|40", name: "0,0|\(name)|40")
        }
        var dock = plate
        dock.refreshLevels = nil
        let result = CaptionLooks.Result(found: [keys[0].exact: plate, keys[1].exact: dock])
        _ = looks.finish(CaptionLooks.Capture(session: 0, attempt: 1, asked: keys), result, movedOn: [])

        XCTAssertEqual(Array(looks.refreshable(keys).keys), [keys[0].exact])
        let outlasting = CaptionLooks.outlasting(looks.refreshable(keys), by: [keys[0].exact: try relit(plate, by: 1)])
        XCTAssertTrue(outlasting[keys[0].exact] === plate.plain?.image)
        XCTAssertTrue(CaptionLooks.outlasting(looks.refreshable(keys), by: [keys[0].exact: try relit(plate, by: 9)])
            .isEmpty)
    }

    /// A plate captured where the row has since moved its caption, as after a desktop is added, doesn't agree with
    /// one captured there now, however alike their pixels: it waits for a second capture there to agree.
    func testAPlateCapturedElsewhereOnTheRowDoesntAgreeWithOneCapturedHere() throws {
        let caption = caption(12, named: "Kit")
        let here = try XCTUnwrap(try plates([caption]).looks[caption.key])
        var elsewhere = here
        elsewhere.capturedX = here.capturedX.map { $0 + 46 }

        XCTAssertFalse(elsewhere.agrees(with: here))
        let settled = NativeCaptionLook.settle(captured: here, held: elsewhere, outlasting: true, waiting: nil)
        XCTAssertNil(settled.use)
        XCTAssertTrue(settled.waiting?.plain?.image === here.plain?.image)
    }

    /// A plate is worn only by a caption where it was captured: a point either side.
    func testAPlateIsWornOnlyWhereItWasCaptured() throws {
        var look = try XCTUnwrap(FakeCaptures.look())
        look.capturedX = 100
        let at = { (x: CGFloat) in
            Caption(centre: CGPoint(x: x, y: 20), maxWidth: 90, index: 0, covers: "Desktop 1", name: "Kit",
                    colorHex: nil, spaceID: "1")
        }
        XCTAssertTrue(look.fits(at(101)))
        XCTAssertFalse(look.fits(at(101.5)))
        look.capturedX = nil
        XCTAssertTrue(look.fits(at(400)))
    }

    /// `look` with its plain plate's pixels lifted by `levels`.
    private func relit(_ look: NativeCaptionLook, by levels: Int) throws -> NativeCaptionLook {
        let plain = try XCTUnwrap(look.plain)
        var relit = NativeCaptionLook(
            plain: NativeCaptionLook.Variant(frame: plain.frame, top: plain.top,
                                             image: try lifted(plain.image, by: levels), baseline: plain.baseline),
            current: look.current, wasCurrent: look.wasCurrent, summary: look.summary)
        relit.capturedX = look.capturedX
        relit.refreshLevels = look.refreshLevels
        return relit
    }

    /// `image` with a sliver of it, its leftmost 2% of columns, lifted by `levels`.
    private func spotted(_ image: CGImage, by levels: Int) throws -> CGImage {
        let sliver = Int((Double(image.width) * 0.02).rounded(.up))
        return try lifted(image, by: levels) { x in x < sliver }
    }

    /// `image` with the columns `lifting` says lifted by `levels`, all of them unless it says.
    private func lifted(_ image: CGImage, by levels: Int, columns lifting: (Int) -> Bool = { _ in true }) throws
        -> CGImage {
        let source = try pixels(image)
        var bytes = [UInt8](repeating: 255, count: source.width * source.height * 4)
        for y in 0..<source.height {
            for x in 0..<source.width {
                let color = source.color(x, y)
                let lift = lifting(x) ? Double(levels) : 0
                for channel in 0..<3 {
                    bytes[(y * source.width + x) * 4 + channel] = UInt8(min(color[channel] + lift, 255))
                }
            }
        }
        let space = try XCTUnwrap(image.colorSpace)
        return try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: source.width, height: source.height, bitsPerComponent: 8,
                bytesPerRow: source.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            return try XCTUnwrap(context.makeImage())
        }
    }
}
