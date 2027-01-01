//
//  CaptionBandTests.swift
//  SpacemanTests
//
//  The plates of the native look, cut from bands made of frames of the owner's own films at rest, kept in
//  `Fixtures/CaptionBand` at 2x. `captions.png` is b3-watch3's frame 330, the names row of 15 from 1560 to 2000pt
//  across and 0 to 50 down, with "Desktop 11" cut at its left edge, 12 to 15 whole and 14 in the pill; `band.png` is
//  380 to 580pt of it, with no caption. `thumbnails.png` is thumbs1's 15 thumbnails 15s in, from 1950 to 2560pt across
//  and 112 to 150 down: the captions of Desktops 13 to 15, under their pictures, and the ring round 14's.
//

import AppKit
import CoreText
import ImageIO
import XCTest
@testable import Spaceman

final class CaptionBandTests: XCTestCase {

    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Fixtures/CaptionBand")
    private let scale: CGFloat = 2
    /// The screens the fixtures are cut from, as if as wide as they are.
    private let namesScreen = CGRect(x: 1560, y: 0, width: 440, height: 1440)
    private let thumbnailsScreen = CGRect(x: 1950, y: 0, width: 610, height: 1440)
    /// The native ink's middles across the screen, as the fixtures show them.
    private let namesInk: [Int: CGFloat] = [12: 1634.25, 13: 1730, 14: 1826.25, 15: 1922.25]
    private let thumbnailsInk: [Int: CGFloat] = [13: 2085.25, 14: 2246.5, 15: 2408.75]

    private func image(_ name: String) throws -> CGImage {
        let url = Self.folder.appendingPathComponent(name + ".png")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func pixels(_ image: CGImage?) throws -> Pixels {
        try XCTUnwrap(Pixels(XCTUnwrap(image)))
    }

    /// The fixtures' names row, the desktops in `names` named, moved `by` across.
    private func namesRow(_ names: [Int: String], by dx: CGFloat = 0) -> CaptionRow {
        row(.names, baseline: 26, screen: namesScreen, ink: namesInk, names, by: dx)
    }

    private func thumbnailsRow(_ names: [Int: String], by dx: CGFloat = 0) -> CaptionRow {
        row(.thumbnails, baseline: 124.97, screen: thumbnailsScreen, ink: thumbnailsInk, names, by: dx)
    }

    private func row(
        _ shape: PlateShape, baseline: CGFloat, screen: CGRect, ink: [Int: CGFloat], _ names: [Int: String],
        by dx: CGFloat
    ) -> CaptionRow {
        CaptionRow(
            shape: shape, screen: screen, centre: baseline - WindowManagerGeometry.labelAboveBaseline,
            baseline: baseline, places: ink.sorted { $0.key < $1.key }.map { number, middle in
                let covers = "Desktop \(number)"
                let off = CaptionText.inkOffset(of: covers, size: shape.fontSize)
                return CaptionRow.Place(
                    key: "\(number)", middle: middle - off + dx, covers: covers, name: names[number])
            })
    }

    /// Each fixture's band, made once: it takes a debug build about a second.
    private static var made: [String: CaptionBand] = [:]

    private func band(of row: CaptionRow, in name: String, top: CGFloat) throws -> CaptionBand {
        if let band = Self.made[name] { return band }
        let band = try CaptionBand(of: row, in: image(name), top: top, scale: scale)
        Self.made[name] = band
        return band
    }

    private func namesBand() throws -> CaptionBand {
        try band(of: namesRow([:]), in: "captions", top: 0)
    }

    private func thumbnailsBand() throws -> CaptionBand {
        try band(of: thumbnailsRow([:]), in: "thumbnails", top: 112)
    }

    /// How far, at most, any pixel of `band` is from its column's colour in its lowest 4 points, where no caption,
    /// pill or ring reaches: in any channel.
    private func roughness(_ band: CaptionBand) -> Double {
        let pixels = band.pixels
        var worst = 0.0
        for x in 0..<pixels.width {
            let rows = (pixels.height - 8)..<pixels.height
            let level = rows.reduce(SIMD3<Double>()) { $0 + pixels.color(x, $1) } / Double(rows.count)
            for y in 0..<pixels.height {
                let off = pixels.color(x, y) - level
                worst = max(worst, off.max(), -off.min())
            }
        }
        return worst
    }

    /// The opacity of each pixel of `image`, 0-255, row by row.
    private func alphas(_ image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
    }

    /// Where the name's white ink is on `variant`, across the screen and below the bar's top, its caption's cell's
    /// middle at `middle`.
    private func nameInk(on variant: NativeCaptionLook.Variant, middle: CGFloat) throws -> CGRect {
        let plate = try pixels(variant.image)
        var left = Int.max, right = 0, top = Int.max, bottom = 0
        for y in 0..<plate.height {
            for x in 0..<plate.width where plate.luminance(x, y) > 200 {
                (left, right, top, bottom) = (min(left, x), max(right, x + 1), min(top, y), max(bottom, y + 1))
            }
        }
        try XCTSkipIf(right == 0, "no ink")
        return CGRect(x: middle + variant.frame.minX + CGFloat(left) / scale, y: variant.top + CGFloat(top) / scale,
                      width: CGFloat(right - left) / scale, height: CGFloat(bottom - top) / scale)
    }

    private func middle(_ number: Int, of row: CaptionRow) throws -> CGFloat {
        try XCTUnwrap(row.places.first { $0.key == "\(number)" }).middle
    }

    // MARK: - The band

    /// The names row's band has every caption and the pill filled in: nowhere further off its column's own colour than
    /// the menu bar's items, 6 levels where they show faintly through it, where the captions stand 150 off and the pill
    /// 35.
    func testTheNamesRowsBandHasNoCaptionOrPill() throws {
        let band = try namesBand()
        XCTAssertEqual(band.top, 4)
        XCTAssertEqual(band.pixels.height, 64, "4 to 36 down")
        XCTAssertEqual(band.pixels.width, 880)
        XCTAssertEqual(band.top + CGFloat(band.baselineRow) / scale, 26)
        XCTAssertLessThanOrEqual(roughness(band), 6)
    }

    /// The thumbnails' has every caption and the current one's ring filled in, from the pictures' bottoms to 140 down.
    func testTheThumbnailsBandHasNoCaptionOrRing() throws {
        let band = try thumbnailsBand()
        XCTAssertEqual(band.top, 112)
        XCTAssertEqual(band.top + CGFloat(band.pixels.height) / scale, 140)
        XCTAssertEqual(band.top + CGFloat(band.baselineRow) / scale, 125)
        XCTAssertLessThanOrEqual(roughness(band), 6)
    }

    /// Where no caption is, a band is the bar as captured, pixel for pixel.
    func testClearOfTheCaptionsABandIsTheBarAsCaptured() throws {
        let band = try namesBand(), captured = try pixels(image("captions"))
        // Between Desktops 12 and 13, whose inks end at 1669.5 and start at 1695.5.
        for x in Int((1673 - 1560) * 2)..<Int((1692 - 1560) * 2) {
            for y in 0..<band.pixels.height {
                XCTAssertEqual(band.pixels.color(x, y), captured.color(x, y + 8), "at \(x),\(y)")
            }
        }
    }

    /// A caption set on bare bar, and filled in again, leaves the bar that was there within a level, 3 at the worst.
    func testFillingACaptionInGivesBackTheBarUnderIt() throws {
        let bare = try pixels(image("band"))
        var bytes = (0..<bare.height).flatMap { y in
            (0..<bare.width).flatMap { x in
                let color = bare.color(x, y)
                return [UInt8(color.x), UInt8(color.y), UInt8(color.z), 255]
            }
        }
        let line = CaptionText.line("Desktop 5", size: 14, color: CGColor(gray: 1, alpha: 1))
        let half = CTLineGetTypographicBounds(line, nil, nil, nil) / 2
        let captioned = try bytes.withUnsafeMutableBytes { buffer -> CGImage in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: bare.width, height: bare.height, bitsPerComponent: 8,
                bytesPerRow: bare.width * 4, space: bare.colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.scaleBy(x: 2, y: 2)
            context.textPosition = CGPoint(x: 100 - half, y: CGFloat(bare.height) / 2 - 26)
            CTLineDraw(line, context)
            return try XCTUnwrap(context.makeImage())
        }
        let row = CaptionRow(
            shape: .names, screen: CGRect(x: 0, y: 0, width: CGFloat(bare.width) / 2, height: 1440), centre: 20.5,
            baseline: 26, places: [CaptionRow.Place(key: "5", middle: 100, covers: "Desktop 5", name: "Kit")])

        let band = try CaptionBand(of: row, in: captioned, top: 0, scale: scale)

        var squares = 0.0, worst = 0.0, count = 0
        for y in Int((26 - 12 - 4) * 2)..<Int((26 + 4 - 4) * 2) {
            for x in Int((100 - half) * 2)..<Int((100 + half) * 2) {
                let off = band.pixels.color(x, y) - bare.color(x, y + 8)
                squares += (off * off).sum() / 3
                worst = max(worst, off.max(), -off.min())
                count += 1
            }
        }
        XCTAssertGreaterThan(count, 2000)
        XCTAssertLessThan((squares / Double(count)).squareRoot(), 1)
        XCTAssertLessThanOrEqual(worst, 3)
    }

    /// The fill reaches its rest: each pixel the mean of its four neighbours, within a few hundredths of a level.
    func testTheFillLeavesEachPixelTheMeanOfItsNeighbours() throws {
        let band = try pixels(image("band"))
        let region = PixelRect(left: 100, top: 10, right: 300, bottom: 70)
        var patch = try XCTUnwrap(Patch(band, region: region))
        var mask = Mask(region: region)
        for y in 20..<60 { for x in 120..<280 { mask.bits[region.index(x, y)] = true } }

        patch.fillRuns(mask)

        for index in mask.indices {
            let around = [index - 1, index + 1, index - region.width, index + region.width].map { patch.values[$0] }
            let apart = around.reduce(SIMD3<Float>(), +) / 4 - patch.values[index]
            XCTAssertLessThan(max(apart.max(), -apart.min()), 0.2, "at \(index % region.width),\(index / region.width)")
        }
    }

    /// The pill's lift is read where it is, round "Desktop 14": 35 levels in every channel. With none captured it is as
    /// filmed.
    func testThePillsLiftIsReadFromTheCapture() throws {
        let lift = try namesBand().lift
        for channel in [lift.x, lift.y, lift.z] { XCTAssertEqual(channel, 35, accuracy: 1.5) }
        XCTAssertEqual(try thumbnailsBand().lift, SIMD3(repeating: CaptionBand.filmedPillLift))
    }

    // MARK: - Only at rest

    /// A row caught on the move up or down, or a capture of the desktop, makes no band: it would be kept. One caught
    /// sliding along makes the same band as at rest, as the bar doesn't slide with it, and says how far along it was.
    func testACaptureOffItsRestMakesNoBand() throws {
        func why(_ row: CaptionRow, in name: String, top: CGFloat) throws -> String? {
            do {
                _ = try CaptionBand(of: row, in: image(name), top: top, scale: scale)
                return nil
            } catch let unreadable as UnreadableBand {
                return unreadable.why
            }
        }
        XCTAssertNil(try why(namesRow([:]), in: "captions", top: 0))
        XCTAssertEqual(try why(namesRow([:]), in: "captions", top: 2)?.contains("down off its rest"), true)
        let sliding = try CaptionBand(of: namesRow([:], by: 5), in: image("captions"), top: 0, scale: scale)
        XCTAssertEqual(sliding.along, -5, accuracy: 0.5)
        XCTAssertTrue(sliding.looksLike(try namesBand()))
        let bare = CaptionRow(
            shape: .names, screen: CGRect(x: 0, y: 0, width: 200, height: 1440), centre: 20.5, baseline: 26,
            places: [CaptionRow.Place(key: "5", middle: 100, covers: "Desktop 5", name: "Kit")])
        XCTAssertEqual(try why(bare, in: "band", top: 0), "0 of 1 captions seen")
    }

    /// A full-screen space's title that stands taller than "Desktop N", as an emoji or an accented capital does,
    /// doesn't keep its row from a band, however many there are; nor does macOS's own word for a desktop, which in some
    /// languages stands a little taller than it does in English.
    func testTallTitlesDontKeepTheirRowFromABand() throws {
        for (name, usual, top, title) in [("captions", namesRow([:]), 0, "😀 Music"),
                                          ("thumbnails", thumbnailsRow([:]), 112, "Écran")]
            as [(String, CaptionRow, CGFloat, String)] {
            let keys = usual.places.map(\.key)
            for plain in [Set(keys.dropFirst()), Set(keys.prefix(1))] {
                let row = titled(usual, title, but: plain)
                XCTAssertNoThrow(try CaptionBand(of: row, in: image(name), top: top, scale: scale),
                                 "\(title) on \(name), \(plain.count) plain")
            }
        }
        let russian = titled(thumbnailsRow([:]), "Рабочий стол 1", but: [])
        XCTAssertNoThrow(try CaptionBand(of: russian, in: image("thumbnails"), top: 112, scale: scale))
    }

    /// A row is judged by its captions together: one whose ink isn't where its text has it doesn't keep the row from a
    /// band, and a row of them has none. "scans" has no capital, so "Desktop N"'s ink stands 2.5 above where its own
    /// would.
    func testOneCaptionOffItsPlaceDoesntKeepTheRowFromABand() throws {
        let row = namesRow([:]), keys = row.places.map(\.key)
        let one = titled(row, "scans", but: Set(keys.dropFirst())), all = titled(row, "scans", but: [])
        XCTAssertNoThrow(try CaptionBand(of: one, in: image("captions"), top: 0, scale: scale))
        XCTAssertThrowsError(try CaptionBand(of: all, in: image("captions"), top: 0, scale: scale)) { error in
            XCTAssertEqual((error as? UnreadableBand)?.why.contains("down off its rest"), true)
        }
    }

    /// `row` with every caption's text `title`, but for those of the spaces `plain`.
    private func titled(_ row: CaptionRow, _ title: String, but plain: Set<String>) -> CaptionRow {
        CaptionRow(
            shape: row.shape, screen: row.screen, centre: row.centre, baseline: row.baseline,
            places: row.places.map { place in
                CaptionRow.Place(key: place.key, middle: place.middle,
                                 covers: plain.contains(place.key) ? place.covers : title, name: place.name)
            })
    }

    // MARK: - Plates on the names row

    /// A plate runs from 4 to 36 below the bar's top, 6 to 36 before its top fades, and 14 past the wider of the native
    /// ink and the name's: "Desktop 12"'s ink runs 1599 to 1669.5, wider than "Kit". "Desktop 13" starts 25 past it, so
    /// the plate stops 13 past it on that side, where Desktop 13's pill would start.
    func testAPlateRunsFrom4To36AndFourteenPastTheInk() throws {
        let row = namesRow([12: "Kit"])
        let look = try XCTUnwrap(try namesBand().plates(for: row)["12"]), plain = look.plain
        let middle = try middle(12, of: row)

        XCTAssertEqual(plain.top, 4)
        XCTAssertEqual(plain.frame.height, 32)
        XCTAssertEqual(middle + plain.frame.minX, 1599 - 14, accuracy: 0.75)
        XCTAssertEqual(middle + plain.frame.maxX, 1669.5 + 13, accuracy: 0.75)
        XCTAssertEqual(plain.frame.minY + row.centre, plain.top, "placed from the label's middle")
        XCTAssertEqual(look.current.frame, plain.frame)
    }

    /// At rest a plate can't be told from the bar, but for its name: composited over the capture where it goes, it
    /// leaves nothing of "Desktop 12", and every pixel clear of the name within 4 levels of the band's.
    func testAPlateAtRestLeavesOnlyItsNameOnTheBar() throws {
        try assertOnlyNamesShow(on: namesRow([12: "Kit", 13: "Mail"]), band: namesBand(), captured: "captions", top: 0,
                                numbers: [12, 13], current: false)
    }

    /// As the current desktop's, over the native pill: the bar lifted under our own pill, and nowhere else.
    func testACurrentPlateDrawsItsOwnPillOverTheNativeOne() throws {
        let row = namesRow([14: "Kit"]), band = try namesBand()
        let look = try XCTUnwrap(band.plates(for: row)["14"]), current = look.current
        let plate = try pixels(current.image), plain = try pixels(look.plain.image)
        let middle = CGFloat(plate.width) / 2
        let half = RowPlates.inkWidth(of: CaptionText.line("Kit", size: 14, color: nil)) / 2

        // 10 below the bar's top: 8 left of the name's ink, in our pill; 20 left of it, outside ours, in the native.
        let y = Int((10 - current.top) * scale)
        let centre = try self.middle(14, of: row) + current.frame.minX
        let ink = (1826.25 - centre) * scale
        for (left, lift) in [(8 as CGFloat, 35.0), (20, 0)] {
            let x = Int(ink - (half + left) * scale)
            let off = plate.color(x, y) - plain.color(x, y)
            for channel in 0..<3 { XCTAssertEqual(off[channel], lift, accuracy: 1.5, "\(left) left, of \(middle)") }
        }
        // The native pill, 12 left of the ink at 1791 to 11.75 right of it at 1861.5, lies wholly under opaque plate.
        let opacity = try alphas(current.image), line = plate.width * (plate.height / 2)
        for edge in [1779.5, 1872.5] as [CGFloat] {
            XCTAssertEqual(opacity[line + Int((edge - centre) * scale)], 255, "at \(edge)")
        }
    }

    /// The name's ink, white, sits on the captions' baseline, its middle on the native ink's.
    func testTheNameSitsWhereTheNativeCaptionDid() throws {
        let row = namesRow([15: "Kit"])
        let plain = try XCTUnwrap(try namesBand().plates(for: row)["15"]?.plain)
        let ink = try nameInk(on: plain, middle: middle(15, of: row))
        XCTAssertEqual(ink.midX, 1922.25, accuracy: 0.5)
        XCTAssertEqual(ink.maxY, 26, accuracy: 0.5)
        let kit = RowPlates.inkWidth(of: CaptionText.line("Kit", size: 14, color: nil))
        XCTAssertEqual(ink.width, kit, accuracy: 1, "SF Pro Regular 14")
    }

    /// A long name is cut short: its ink stops room for two pills, 23.75, short of each neighbour's, here left native
    /// ("Desktop 12" ends at 1669.5, "Desktop 14" starts at 1790.5), and its plate where their pills would start.
    func testALongNameIsCutShortTwoPillsFromItsNeighbours() throws {
        let row = namesRow([13: "A very long name for a desktop"])
        let plain = try XCTUnwrap(try namesBand().plates(for: row)["13"]?.plain), middle = try middle(13, of: row)
        let ink = try nameInk(on: plain, middle: middle)
        XCTAssertGreaterThanOrEqual(ink.minX, 1669.5 + 23.75 - 0.75)
        XCTAssertLessThanOrEqual(ink.maxX, 1790.5 - 23.75 + 0.75)
        XCTAssertGreaterThan(ink.width, 60)
        XCTAssertLessThanOrEqual(middle + plain.frame.maxX, 1790.5 - RowPlates.pillLeft + 0.75)
        XCTAssertGreaterThanOrEqual(middle + plain.frame.minX, 1669.5 + RowPlates.pillRight - 0.75)
    }

    /// A desktop added moves every caption half a pitch: the same band makes each a plate where it now is, the bar
    /// there, with no capture of it.
    func testARowMovedAlongIsCutFromTheSameBand() throws {
        let band = try namesBand(), moved = namesRow([12: "Kit", 13: "Mail", 14: "Code"], by: 46)
        let plates = band.plates(for: moved)
        XCTAssertEqual(Set(plates.keys), ["12", "13", "14"])
        let plain = try XCTUnwrap(plates["13"]?.plain), plate = try pixels(plain.image)
        let left = Int(((try middle(13, of: moved)) + plain.frame.minX - namesScreen.minX) * scale)
        for y in 8..<(plate.height - 8) {
            XCTAssertEqual(plate.color(6, y), band.pixels.color(left + 6, y), "at 6,\(y)")
        }
    }

    /// A caption off the screen's edge has no plate, and one across it a plate that stops there.
    func testAPlateStopsAtTheScreensEdge() throws {
        let band = try namesBand()
        let past = namesRow([15: "Kit"], by: 200), across = namesRow([15: "Kit"], by: 70)
        XCTAssertNil(band.plates(for: past)["15"])
        let plain = try XCTUnwrap(band.plates(for: across)["15"]?.plain)
        XCTAssertEqual(try middle(15, of: across) + plain.frame.maxX, namesScreen.maxX, accuracy: 0.01)
    }

    // MARK: - Plates under thumbnails

    /// Under a thumbnail a plate runs from its picture's bottom, 112 below the bar's top, to 140; the current
    /// desktop's from the bottom of its ring, 116, opaque at once, over its caption, whose ink starts there.
    func testAThumbnailsPlateRunsFromItsPictureAndTheCurrentOnesFromItsRing() throws {
        let look = try XCTUnwrap(try thumbnailsBand().plates(for: thumbnailsRow([14: "Kit"]))["14"])
        let plain = try XCTUnwrap(look.plain), current = try XCTUnwrap(look.current)
        XCTAssertEqual(plain.top, 112)
        XCTAssertEqual(plain.top + plain.frame.height, 140)
        XCTAssertEqual(current.top, 116)
        XCTAssertEqual(current.top + current.frame.height, 140)
        let opacity = try alphas(current.image)
        XCTAssertEqual(opacity[current.image.width / 2], 255, "its first row, over the caption's first")
    }

    /// Composited over the capture, the thumbnails' plates leave only their names, in text 12 on the captions'
    /// baseline, and the current desktop's leaves its ring as it is.
    func testThumbnailsPlatesAtRestLeaveOnlyTheirNamesOnTheBar() throws {
        let row = thumbnailsRow([13: "Mail", 14: "Kit", 15: "Code"]), band = try thumbnailsBand()
        for (numbers, current) in [([13, 15], false), ([14], true)] {
            try assertOnlyNamesShow(on: row, band: band, captured: "thumbnails", top: 112, numbers: numbers,
                                    current: current)
        }
        let plain = try XCTUnwrap(band.plates(for: row)["15"]?.plain)
        let ink = try nameInk(on: plain, middle: middle(15, of: row))
        XCTAssertEqual(ink.midX, 2408.75, accuracy: 0.5)
        XCTAssertEqual(ink.maxY, 125, accuracy: 0.5)
        let code = RowPlates.inkWidth(of: CaptionText.line("Code", size: 12, color: nil))
        XCTAssertEqual(ink.width, code, accuracy: 1, "SF Pro Regular 12")
    }

    /// A name under a thumbnail is no wider than its picture.
    func testANameUnderAThumbnailIsNoWiderThanItsPicture() throws {
        let row = thumbnailsRow([14: "A name that goes on for far longer than its picture"])
        let plain = try XCTUnwrap(try thumbnailsBand().plates(for: row)["14"]?.plain)
        let ink = try nameInk(on: plain, middle: middle(14, of: row))
        XCTAssertLessThanOrEqual(ink.width, 135.5)
        XCTAssertGreaterThan(ink.width, 110)
    }

    /// A full-screen space's title longer than its picture is taken to be cut to it: two side by side leave the named
    /// desktops beside them their room, and the row its band.
    func testLongFullScreenTitlesUnderThumbnailsLeaveTheirNeighboursRoom() throws {
        let long = "Google Chrome & Visual Studio Code"
        let usual = thumbnailsRow([15: "Goosemates"])
        let row = CaptionRow(
            shape: usual.shape, screen: usual.screen, centre: usual.centre, baseline: usual.baseline,
            places: usual.places.map { place in
                CaptionRow.Place(key: place.key, middle: place.middle, covers: place.key == "15" ? place.covers : long,
                                 name: place.name)
            })
        let band = try CaptionBand(of: row, in: image("thumbnails"), top: 112, scale: scale)
        let plain = try XCTUnwrap(band.plates(for: row)["15"]?.plain)
        let ink = try nameInk(on: plain, middle: middle(15, of: row))
        let whole = RowPlates.inkWidth(of: CaptionText.line("Goosemates", size: 12, color: nil))
        XCTAssertEqual(ink.width, whole, accuracy: 1)
    }

    /// Sets the plates of `numbers` over the capture where they go: each pixel under one is within 4 levels of the
    /// band's, or is its name's ink, as the plate has it.
    private func assertOnlyNamesShow(
        on row: CaptionRow, band: CaptionBand, captured name: String, top: CGFloat, numbers: [Int], current: Bool,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let captured = try pixels(image(name)), plates = band.plates(for: row)
        for number in numbers {
            let variant = try XCTUnwrap(plates["\(number)"]?.variant(current: current), file: file, line: line)
            let plate = try pixels(variant.image), opacity = try alphas(variant.image)
            let middle = try middle(number, of: row)
            let left = Int(((middle + variant.frame.minX - row.screen.minX) * scale).rounded())
            let ink = try nameInk(on: variant, middle: middle).insetBy(dx: -1, dy: -1)
            var worst = 0.0
            for y in 0..<plate.height {
                for x in 0..<plate.width {
                    let at = CGPoint(x: row.screen.minX + CGFloat(left + x) / scale,
                                     y: variant.top + CGFloat(y) / scale)
                    if ink.contains(at) { continue }
                    let under = captured.color(left + x, Int((variant.top - top) * scale) + y)
                    let shown = plate.color(x, y) + under * (1 - Double(opacity[y * plate.width + x]) / 255)
                    let bar = band.pixels.color(left + x, Int((variant.top - band.top) * scale) + y)
                    worst = max(worst, (shown - bar).max(), (bar - shown).max())
                }
            }
            XCTAssertLessThanOrEqual(worst, 4, "Desktop \(number)", file: file, line: line)
        }
    }

    // MARK: - The edges

    /// A plate fades in from clear over its outermost 2pt, 4 pixels at 2x, on every side, a quarter more opaque each
    /// pixel in, its corners as faint as the fainter of their two sides: the band it was captured from meets the band
    /// round it with no seam.
    func testAPlateFadesInOverTwoPointsFromEachEdge() {
        XCTAssertEqual(RowPlates.edgeFade, 2)
        let width = 20, height = 12
        let opacity = RowPlates.edgeOpacity(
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
        let near = RowPlates.edgeOpacity(
            width: 8, height: 1, keeping: CGRect(x: 2.5, y: 0, width: 5.5, height: 1), fade: 4)
        XCTAssertEqual(near, [0.4, 0.8, 1, 1, 1, 1, 1, 1])

        let touching = RowPlates.edgeOpacity(
            width: 8, height: 1, keeping: CGRect(x: 0, y: 0, width: 4, height: 1), fade: 4)
        XCTAssertEqual(touching, [1, 1, 1, 1, 1, 0.75, 0.5, 0.25])
    }

    // MARK: - Comparing bands

    /// A band looks like another within 3 levels across most of it, 9 across all but a hundredth and 15 across all but
    /// a thousandth: as bands of one wallpaper do, a menu bar icon or two apart, and bands of two don't, nor one with a
    /// fault however narrow.
    func testABandLooksLikeAnotherWithinThreeLevels() throws {
        let band = try namesBand()
        func changed(_ by: Int, where changes: (Int) -> Bool = { _ in true }) -> CaptionBand {
            let pixels = band.pixels
            let bytes = (0..<pixels.height).flatMap { y in
                (0..<pixels.width).flatMap { x -> [UInt8] in
                    let color = pixels.color(x, y) + SIMD3(repeating: changes(x) ? Double(by) : 0)
                    return [UInt8(color.x), UInt8(color.y), UInt8(color.z), 255]
                }
            }
            return CaptionBand(
                pixels: Pixels(width: pixels.width, height: pixels.height, colorSpace: pixels.colorSpace, bytes: bytes),
                scale: band.scale, top: band.top, baselineRow: band.baselineRow, lift: band.lift)
        }
        XCTAssertTrue(band.looksLike(band))
        XCTAssertTrue(band.looksLike(changed(3)))
        XCTAssertFalse(band.looksLike(changed(4)))
        XCTAssertTrue(band.looksLike(changed(12) { $0 < 8 }), "an icon's ghost over a hundredth")
        XCTAssertFalse(band.looksLike(changed(40) { $0 < 8 }), "a fault over a hundredth")
        XCTAssertFalse(band.looksLike(changed(40) { $0 < 30 }), "over a thirtieth")
        XCTAssertFalse(band.looksLike(try thumbnailsBand()))
    }

    // MARK: - Rows

    /// Plates cut for a row serve it while it slides up to 6pt, and no further, nor with a name or a desktop changed.
    func testPlatesServeARowUntilItSlidesOrChanges() {
        let row = namesRow([12: "Kit"])
        XCTAssertTrue(row.serves(namesRow([12: "Kit"], by: 6)))
        XCTAssertFalse(row.serves(namesRow([12: "Kit"], by: 6.5)))
        XCTAssertFalse(row.serves(namesRow([12: "Mail"])))
        XCTAssertFalse(row.serves(namesRow([12: "Kit", 13: "Mail"])))
        XCTAssertFalse(row.serves(thumbnailsRow([13: "Kit"])))
    }

    // MARK: - Room for the names

    private typealias Fitting = RowPlates.Fitting
    private let edges: ClosedRange<CGFloat> = 0...2560

    /// A caption `middle` across with native ink 70 wide, and a name over it `nameHalf` either side of its middle.
    private func fit(_ middle: CGFloat, name nameHalf: CGFloat? = nil) -> Fitting {
        Fitting(middle: middle, nativeHalf: 35, nameHalf: nameHalf)
    }

    /// A name narrower than its room keeps its width.
    func testANameWithRoomKeepsItsWidth() {
        let row = [fit(500), fit(595, name: 10), fit(690)]
        XCTAssertEqual(RowPlates.nameRoom(row), [nil, 10, nil])
    }

    /// Between captions left native, a long name stops short of each one's ink by room for both their pills, 23.75.
    func testALongNameStopsTwoPillsShortOfANativeNeighbour() {
        let row = [fit(500), fit(595, name: 90), fit(700)]
        XCTAssertEqual(RowPlates.nameGap, RowPlates.pillLeft + RowPlates.pillRight)
        XCTAssertEqual(RowPlates.nameRoom(row)[1], 95 - 35 - 23.75)
    }

    /// Two long names share the room between them, each stopping half the names' gap short of halfway.
    func testTwoLongNamesShareTheRoomBetweenThem() {
        XCTAssertEqual(RowPlates.nameRoom([fit(500, name: 90), fit(596, name: 90)]),
                       [48 - 11.875, 48 - 11.875])
    }

    /// A long name beside a short one takes the room it leaves, the short one's native ink kept clear.
    func testALongNameTakesTheRoomAShortOneLeaves() {
        XCTAssertEqual(RowPlates.nameRoom([fit(500, name: 90), fit(596, name: 10)]),
                       [96 - 35 - 23.75, 10])
    }

    /// A plate reaches 14 past what shows of its caption, but stops where a neighbour's pill would start; and at the
    /// row's edges.
    func testAPlateStopsWhereANeighboursPillWouldStart() {
        // 30 clear before, so 14; 25 after, so 25 less the next pill's 12.
        XCTAssertEqual(RowPlates.plateSpans([fit(500), fit(600, name: 10), fit(695, name: 5)], within: edges)[1],
                       551...648)
        XCTAssertEqual(RowPlates.plateSpans([fit(10, name: 5)], within: edges), [0...59])
    }

    /// However long the names, fitted to their room, no plate reaches into a neighbour's pill, should that desktop be
    /// current, and each holds its own pill.
    func testNoPlateReachesIntoANeighboursPill() {
        let wanted = [fit(500), fit(595, name: 90), fit(690, name: 90), fit(785, name: 60), fit(880)]
        let room = RowPlates.nameRoom(wanted)
        let row = zip(wanted, room).map { caption, half in
            Fitting(middle: caption.middle, nativeHalf: caption.nativeHalf, nameHalf: half)
        }
        let spans = RowPlates.plateSpans(row, within: edges)
        let pills = row.map { caption -> ClosedRange<CGFloat> in
            let left = caption.middle - caption.drawnHalf - RowPlates.pillLeft
            return left...(caption.middle + caption.drawnHalf + RowPlates.pillRight)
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
        let line = try XCTUnwrap(RowPlates.line(for: "Goosemates and friends", size: 14, inkWithin: 60, color: nil))
        XCTAssertLessThanOrEqual(RowPlates.inkWidth(of: line), 60)
        let runs = try XCTUnwrap(CTLineGetGlyphRuns(line) as? [CTRun])
        let last = try XCTUnwrap(runs.last)
        var glyph = CGGlyph()
        CTRunGetGlyphs(last, CFRange(location: CTRunGetGlyphCount(last) - 1, length: 1), &glyph)
        let font = NSFont.systemFont(ofSize: 14) as CTFont
        var ellipsis = CGGlyph()
        var character: UniChar = 0x2026
        XCTAssertTrue(CTFontGetGlyphsForCharacters(font, &character, &ellipsis, 1))
        XCTAssertEqual(glyph, ellipsis)
        let short = try XCTUnwrap(RowPlates.line(for: "Kit", size: 14, inkWithin: 60, color: nil))
        XCTAssertEqual(CTLineGetGlyphCount(short), 3)
    }
}
