//
//  NamesRowFinderTests.swift
//  SpacemanTests
//
//  The names-row finder on frames of macOS 27's own films, the top 50pt at a pixel a point as the bar watcher streams
//  it, kept in `Fixtures/NamesRow` and made by `tools/measure/analysis/watch_fixtures.py`, which says each one's film
//  and frame and what the film reads there.
//

import ImageIO
import XCTest
@testable import Spaceman

final class NamesRowFinderTests: XCTestCase {

    /// The resting captions' middles at 16 desktops on the 2560pt display, four spread across, as the tracker picks
    /// them: Desktops 1, 6, 11 and 16.
    private let spread = NamesRowFinder(captionXs: [586.5, 1034, 1491, 1970])
    /// How close the finder comes to the film's own reading at 2x: within 0.65pt over 1,229 frames of three films.
    private let accuracy: CGFloat = 0.75

    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Fixtures/NamesRow")

    /// A fixture's luma, a byte a pixel, as the PNG holds it: read raw, as drawing it would colour-manage it.
    private func frame(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> LumaImage {
        let url = Self.folder.appendingPathComponent(name + ".png")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), file: file, line: line)
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil), file: file, line: line)
        XCTAssertEqual(image.bitsPerPixel, 8, "a grey PNG", file: file, line: line)
        let data = try XCTUnwrap(image.dataProvider?.data as Data?, file: file, line: line)
        let pixels = (0..<image.height).flatMap { row in
            data[(row * image.bytesPerRow)..<(row * image.bytesPerRow + image.width)]
        }
        return LumaImage(width: image.width, height: image.height, pixels: pixels)
    }

    /// The band's grey in each caption's window, as the resting frame teaches it.
    private func restingGreys() throws -> [Double] {
        try XCTUnwrap(spread.find(in: frame("rest"), bandGreys: nil)?.bandGreys)
    }

    private func assertOffset(
        _ finding: NamesRowFinder.Finding?, _ film: CGFloat, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let offset = try XCTUnwrap(finding?.offset, "nothing found", file: file, line: line)
        XCTAssertEqual(offset, film, accuracy: accuracy, file: file, line: line)
    }

    func testTheRowAtRestReadsNoOffsetAndTeachesTheBandsGrey() throws {
        let finding = spread.find(in: try frame("rest"), bandGreys: nil)

        try assertOffset(finding, -0.02)
        let greys = try XCTUnwrap(finding?.bandGreys)
        XCTAssertEqual(greys, [92, 87, 84.5, 79], "the band under each caption, darker to the right with the wallpaper")
    }

    /// The band's grey is learned window by window: an edge counts only in a window whose grey above it is within 8
    /// of the one it learned there. At closing-31 the first and last windows find the edge, the middle two the menu
    /// bar's items: greys off in the middle two leave it read; off in the first, too few agree.
    func testTheBandsEdgeIsReadOnlyAgainstEachWindowsOwnGrey() throws {
        let greys = try restingGreys()
        let off = { (windows: Set<Int>) in greys.indices.map { windows.contains($0) ? greys[$0] + 20 : greys[$0] } }

        try assertOffset(spread.find(in: frame("closing-31"), bandGreys: off([1, 2])), -31.54)
        XCTAssertNil(spread.find(in: try frame("closing-31"), bandGreys: off([0])))
        XCTAssertNil(spread.find(in: try frame("closing-31"), bandGreys: off([0, 1, 2, 3])))
    }

    /// Greys learned for another bar's captions, as many as its windows, are no greys for these: nothing is read.
    func testGreysForAnotherCountOfCaptionsReadNothing() throws {
        XCTAssertNil(spread.find(in: try frame("closing-31"), bandGreys: Array(try restingGreys().dropLast())))
    }

    /// b2-watch2's swipe 7, an untracked close drawn as it went: the captions read where the film has them.
    func testAClosingRowIsReadByItsCaptions() throws {
        try assertOffset(spread.find(in: frame("closing-8"), bandGreys: nil), -8.17)
        try assertOffset(spread.find(in: frame("closing-15"), bandGreys: nil), -14.99)
    }

    /// With the captions off the top, the band's edge alone shows, read against the grey the resting row taught.
    func testARowWhoseCaptionsHaveGoneIsReadByTheBandsEdge() throws {
        let greys = try restingGreys()

        try assertOffset(spread.find(in: frame("closing-31"), bandGreys: greys), -31.54)
        try assertOffset(spread.find(in: frame("opening-35"), bandGreys: greys), -34.56)
    }

    /// The band's edge is never read without the band's grey: the menu bar fading in under it has edges too.
    func testWithoutTheBandsGreyTheBandsEdgeIsNotRead() throws {
        XCTAssertNil(spread.find(in: try frame("closing-31"), bandGreys: nil))
    }

    /// Mission Control closed: the menu bar's items and the windows below it, which the film's own band reading takes
    /// for a row at -10.4, read as nothing.
    func testWithTheBarOffTheScreenNothingIsFound() throws {
        let greys = try restingGreys()

        XCTAssertNil(spread.find(in: try frame("off"), bandGreys: greys))
        XCTAssertNil(spread.find(in: try frame("off"), bandGreys: nil))
    }

    /// r2, the pointer drawn into the frame over Desktop 9's caption just before the grow, among the captions looked
    /// for: the others still read the row at rest. The watcher's stream leaves the pointer out (`showsCursor` off), so
    /// this stands for anything else drawn over one caption, as the pill or a full screen app's name.
    func testThePointerOverACaptionLeavesTheRowReadAtRest() throws {
        let around = NamesRowFinder(captionXs: [1213, 1303, 1396])

        try assertOffset(around.find(in: frame("rest-cursor"), bandGreys: nil), -0.02)
    }

    /// b3-watch3's close at 15 desktops, the row 24pt up, the film's band reading -24.06: the captions' last rows
    /// show over a menu bar item fading in under the band, in the second and third windows. Taken for one caption's
    /// ink, they read the row at -16.2; two things, they are no caption, and nothing is read without the band's grey.
    func testTheCaptionsLastRowsOverAMenuBarItemAreNoCaption() throws {
        let fifteen = NamesRowFinder(captionXs: [634.5, 1082, 1444, 1922])

        XCTAssertNil(fifteen.find(in: try frame("closing-24-menu-bar"), bandGreys: nil))
    }

    /// The resting frame moved 22pt up, the captions' last 7 rows left at the top, with a menu bar item fading in
    /// under each caption, its top rows over half as bright as the captions' ink and its lower rows under: no caption
    /// is read, and the band's edge reads the row 22pt up, where captions and item read as one put it at -15.4.
    func testTheRowPastTwentyPointsUpOverMenuBarItemsIsReadByTheBandsEdge() throws {
        let rest = try frame("rest")
        var image = Self.moved(rest, up: 22)
        for middle in spread.captionXs {
            image = Self.drawing(image, brighterBy: 90, rows: 8...12, around: middle)
            image = Self.drawing(image, brighterBy: 40, rows: 13...21, around: middle)
        }

        XCTAssertNil(spread.find(in: image, bandGreys: nil))
        try assertOffset(spread.find(in: image, bandGreys: restingGreys()), -22)
    }

    /// `image` moved `points` up, its last row repeated in the rows it leaves.
    private static func moved(_ image: LumaImage, up points: Int) -> LumaImage {
        let rows = (0..<image.height).map { min($0 + points, image.height - 1) }
        let pixels = rows.flatMap { image.pixels[($0 * image.width)..<(($0 + 1) * image.width)] }
        return LumaImage(width: image.width, height: image.height, pixels: pixels)
    }

    /// `image` with `rows` `levels` brighter in the 30 columns around `middle`, as a menu bar item's ink.
    private static func drawing(
        _ image: LumaImage, brighterBy levels: Int, rows: ClosedRange<Int>, around middle: CGFloat
    ) -> LumaImage {
        var pixels = image.pixels
        let columns = Int(middle) - 15..<Int(middle) + 15
        for row in rows {
            for column in columns {
                let index = row * image.width + column
                pixels[index] = UInt8(min(Int(pixels[index]) + levels, 255))
            }
        }
        return LumaImage(width: image.width, height: image.height, pixels: pixels)
    }

    /// Captions that show but don't agree on where their ink ends, or too few of them, read as nothing.
    func testOneCaptionAloneIsNotEnough() throws {
        XCTAssertNil(NamesRowFinder(captionXs: [586.5]).find(in: try frame("rest"), bandGreys: nil))
        XCTAssertNil(NamesRowFinder(captionXs: []).find(in: try frame("rest"), bandGreys: nil))
    }

    /// Ink away from where a caption should be, as an item of the menu bar, is no caption.
    func testInkOffTheCaptionsMiddlesIsNoCaption() throws {
        let shifted = NamesRowFinder(captionXs: [586.5 + 20, 1034 + 20, 1491 + 20, 1970 + 20])

        XCTAssertNil(shifted.find(in: try frame("rest"), bandGreys: nil))
    }

    func testPercentilesAndMediansAreNumpys() {
        XCTAssertEqual(NamesRowFinder.median([3, 1, 2]), 2)
        XCTAssertEqual(NamesRowFinder.median([4, 1, 3, 2]), 2.5)
        XCTAssertEqual(NamesRowFinder.percentile([10, 20, 30, 40, 50, 60], 0.2), 20)
        XCTAssertEqual(NamesRowFinder.percentile([0, 10], 0.2), 2, accuracy: 1e-9)
    }

    /// A crossing lies between the two rows either side of the level, walked to from the start.
    func testACrossingIsBetweenTheRowsEitherSide() {
        XCTAssertEqual(NamesRowFinder.crossing([0, 0, 10, 20], level: 15, from: 0, step: 1), 2.5)
        XCTAssertEqual(NamesRowFinder.crossing([20, 10, 0], level: 15, from: 2, step: -1), 0.5)
        XCTAssertEqual(NamesRowFinder.crossing([0, 0], level: 15, from: 1, step: 1), 1)
    }
}
