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
                              captions: captions)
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

    /// A plate runs from 6 to 38 below the bar's top, and across, 14 past the wider of the native ink and the name's:
    /// "Desktop 12"'s ink runs 1599 to 1669.5, wider than "Kit". "Desktop 13" starts 25 past it, so the plate stops 13
    /// past it on that side, where Desktop 13's pill would start.
    func testAPlateRunsFrom6To38AndFourteenPastTheInk() throws {
        let caption = caption(12, named: "Kit")
        let look = try XCTUnwrap(try plates([caption]).looks[caption.key])
        let plain = try XCTUnwrap(look.plain)

        XCTAssertEqual(plain.top, NamesRowPlates.plateTop)
        XCTAssertEqual(plain.frame.height, NamesRowPlates.plateBottom - NamesRowPlates.plateTop)
        XCTAssertEqual(NamesRowPlates.plateBottom, 38)
        XCTAssertEqual(caption.centre.x + plain.frame.minX, 1599 - 14, accuracy: 0.5)
        XCTAssertEqual(caption.centre.x + plain.frame.maxX, 1669.5 + 13, accuracy: 0.5)
        XCTAssertEqual(plain.frame.minY + caption.centre.y, plain.top, "placed from the caption's middle")
        XCTAssertEqual(look.current?.frame, plain.frame)
    }

    /// Outside the ink a plate is the band as captured, pixel for pixel: at rest it can't be told from it.
    func testOutsideTheInkAPlateIsTheBandAsCaptured() throws {
        let caption = caption(13, named: "Kit")
        let plain = try XCTUnwrap(try plates([caption]).looks[caption.key]?.plain)
        let plate = try pixels(plain.image), fixture = try pixels(image("captions"))

        for y in 0..<plate.height {
            for x in [0, 1, 2, plate.width - 3, plate.width - 2, plate.width - 1] {
                XCTAssertEqual(plate.color(x, y), fixturePixel(under: x, y, of: plain, middle: caption.centre.x,
                                                               in: fixture), "at \(x),\(y)")
            }
        }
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
        let row = try XCTUnwrap(NamesRowPlates.CapturedRow(
            image("captions"), origin: CGPoint(x: captionsLeft, y: 0), scale: scale, along: caption(12, named: "Kit")))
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
        let plateLeft = try XCTUnwrap(look.plain).frame.minX + caption.centre.x
        let x = Int(((inkMiddles[2] - kitHalf - 8 - plateLeft) * scale).rounded())
        let y = Int(((10 - NamesRowPlates.plateTop) * scale).rounded())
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
        let x = plain.width / 2 - Int((12 * scale).rounded()), y = Int(((10 - NamesRowPlates.plateTop) * scale))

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

    /// A long name is cut short: its ink stops 12 short of each neighbour's, here left native ("Desktop 12" ends at
    /// 1669.5, "Desktop 14" starts at 1790.5), and its plate short of the neighbour's ink.
    func testALongNameIsCutShortTwelveFromItsNeighbours() throws {
        let caption = caption(13, named: "A very long name for a desktop")
        let plain = try XCTUnwrap(try plates([caption]).looks[caption.key]?.plain)

        let ink = try nameInk(on: plain, middle: caption.centre.x)
        XCTAssertGreaterThanOrEqual(ink.lowerBound, 1669.5 + 12 - 0.5)
        XCTAssertLessThanOrEqual(ink.upperBound, 1790.5 - 12 + 0.5)
        XCTAssertGreaterThan(ink.upperBound - ink.lowerBound, 90)
        XCTAssertLessThanOrEqual(caption.centre.x + plain.frame.maxX, 1790.5)
        XCTAssertGreaterThanOrEqual(caption.centre.x + plain.frame.minX, 1669.5)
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

    /// Between captions left native, a long name stops 12 short of each one's ink.
    func testALongNameStopsTwelveShortOfANativeNeighbour() {
        let row = [fit(500), fit(595, name: 90), fit(700)]
        XCTAssertEqual(NamesRowPlates.nameRoom(row, within: edges)[1], 95 - 35 - 12)
    }

    /// Two long names share the room between them, each stopping 6 short of halfway.
    func testTwoLongNamesShareTheRoomBetweenThem() {
        XCTAssertEqual(NamesRowPlates.nameRoom([fit(500, name: 90), fit(596, name: 90)], within: edges), [42, 42])
    }

    /// A long name beside a short one takes the room it leaves, the short one's native ink kept clear.
    func testALongNameTakesTheRoomAShortOneLeaves() {
        XCTAssertEqual(NamesRowPlates.nameRoom([fit(500, name: 90), fit(596, name: 10)], within: edges),
                       [96 - 35 - 12, 10])
    }

    /// A name at the row's end has room to its edge, less a plate's side.
    func testANameAtTheRowsEndHasRoomToItsEdge() {
        XCTAssertEqual(NamesRowPlates.nameRoom([fit(60, name: 90), fit(155)], within: edges), [60 - 14, nil])
    }

    /// A plate reaches 14 past what shows of its caption, but stops where a neighbour's pill would start, unless its
    /// own pill needs the room; and at the row's edges.
    func testAPlateStopsWhereANeighboursPillWouldStart() {
        // 30 clear before, so 14; 25 after, so 25 less the next pill's 12.
        XCTAssertEqual(NamesRowPlates.plateSpans([fit(500), fit(600, name: 10), fit(695, name: 5)], within: edges)[1],
                       551...648)
        let spans = NamesRowPlates.plateSpans([fit(500), fit(595, name: 48), fit(690, name: 5)], within: edges)

        // The long name's ink 547-643, 12 from what shows either side: its own pill's room, 12 and 11.75.
        XCTAssertNil(spans[0])
        XCTAssertEqual(spans[1], 535...654.75)
        XCTAssertEqual(spans[2], 643...739)
        XCTAssertEqual(NamesRowPlates.plateSpans([fit(10, name: 5)], within: edges), [0...59])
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

    /// Two plates' pixels are as far apart as most of them differ: the same none, one lifted 5 levels 5.
    func testPlatesAreAsFarApartAsMostOfTheirPixels() throws {
        let caption = caption(12, named: "Kit")
        let plain = try XCTUnwrap(try plates([caption]).looks[caption.key]?.plain?.image)
        XCTAssertEqual(PlatePixels.levelsApart(plain, plain), 0)
        XCTAssertEqual(try XCTUnwrap(PlatePixels.levelsApart(plain, lifted(plain, by: 5))), 5, accuracy: 0.5)
        XCTAssertNil(PlatePixels.levelsApart(plain, try XCTUnwrap(FakeCaptures.image(width: 4, height: 4))))
    }

    /// A fresh plate within 3 levels of the one in use leaves it in use; one further apart replaces it. A look with no
    /// refresh levels, the Dock's, gives way to each capture that agrees with it.
    func testAFreshPlateReplacesTheOneInUseOnlyPastThreeLevels() throws {
        let caption = caption(12, named: "Kit")
        let held = try XCTUnwrap(try plates([caption]).looks[caption.key])
        let near = try relit(held, by: 2), far = try relit(held, by: 6)

        XCTAssertTrue(NativeCaptionLook.settle(captured: near, held: held, waiting: nil).use?.plain?.image
                      === held.plain?.image)
        XCTAssertTrue(NativeCaptionLook.settle(captured: far, held: held, waiting: nil).use?.plain?.image
                      === far.plain?.image)
        var dock = held
        dock.refreshLevels = nil
        XCTAssertTrue(NativeCaptionLook.settle(captured: near, held: dock, waiting: nil).use?.plain?.image
                      === near.plain?.image)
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

    private func lifted(_ image: CGImage, by levels: Int) throws -> CGImage {
        let source = try pixels(image)
        var bytes = [UInt8](repeating: 255, count: source.width * source.height * 4)
        for y in 0..<source.height {
            for x in 0..<source.width {
                let color = source.color(x, y)
                for channel in 0..<3 {
                    bytes[(y * source.width + x) * 4 + channel] = UInt8(min(color[channel] + Double(levels), 255))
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
