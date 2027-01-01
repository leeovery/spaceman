//
//  WindowManagerGeometryTests.swift
//  SpacemanTests
//

import AppKit
import XCTest
@testable import Spaceman

/// WindowManager's Spaces Bar's geometry on frames measured on a 2560x1440 primary, from
/// `tools/measure/notes/macos27-bar.md`. All frames are in AX coordinates.
final class WindowManagerGeometryTests: XCTestCase {

    private let primary = CGRect(x: 0, y: 0, width: 2560, height: 1440)

    private var throwaway: ThrowawayDefaults!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        throwaway = ThrowawayDefaults(prefix: "WindowManagerGeometryTests")
        defaults = throwaway.defaults
    }

    override func tearDown() {
        throwaway.discard()
        super.tearDown()
    }

    /// A bar `height` tall across the primary, at rest, with a thumbnail or name at each of `frames`.
    private func bar(height: CGFloat, frames: [CGRect] = []) -> BarLayout {
        let element = AXUIElementCreateApplication(getpid())
        return BarLayout(
            bar: nil, firstButton: nil, frame: CGRect(x: 0, y: 0, width: primary.width, height: height),
            firstButtonX: nil, screen: primary, displayID: 1, captions: [],
            buttons: frames.enumerated().map { (element, "Desktop \($0.offset + 1)", $0.element) })
    }

    /// WindowManager's bars on the primary as its Accessibility gives them, from `WindowManagerBar`: the names row at
    /// 15 and at 16, its buttons 190x129 centred at y -32.5; the thumbnails at 15 at rest, 160.27x108.81 centred at y
    /// 77.5; and at 16 as B0's probe read them, Desktops 8 and 9 magnified to 178 about the pointer between them.
    private let namesAt15AX = WindowManagerBar.names(15).buttonFrames
    private let namesAt16AX = WindowManagerBar.names(16).buttonFrames
    private let thumbnailsAt15AX = WindowManagerBar.thumbnails(15).buttonFrames
    private let thumbnailsAt16AX = WindowManagerBar.thumbnails(16).buttonFrames
    private let namesFrame = WindowManagerBar.names(15).frame
    private let thumbnailsFrame = WindowManagerBar.thumbnails(15).frame

    /// Each row as the rects its normaliser makes, as a reader hands them on.
    private var namesAt15: [CGRect] { RowNormaliser.windowManager.rects(of: namesAt15AX, on: namesFrame) }
    private var namesAt16: [CGRect] { RowNormaliser.windowManager.rects(of: namesAt16AX, on: namesFrame) }
    private var thumbnailsAt15: [CGRect] {
        RowNormaliser.windowManager.rects(of: thumbnailsAt15AX, on: thumbnailsFrame)
    }
    private var thumbnailsAt16: [CGRect] {
        RowNormaliser.windowManager.rects(of: thumbnailsAt16AX, on: thumbnailsFrame)
    }

    /// The film's picture centre against its AX centre at 15, Desktop 1 to 15 (`macos27-bar.md`, section 1).
    private let filmedShiftsAt15: [CGFloat] = [
        -0.75, -1.0, -1.25, -2.0, -2.5, -3.25, -3.75, -4.25, -4.75, -5.25, -5.75, -6.25, -6.75, -7.25, -7.5,
    ]

    /// The geometry tuned by the test's defaults.
    private var windowManager: WindowManagerGeometry {
        WindowManagerGeometry(tuning: defaults)
    }

    private func assertEqual(_ points: [CGPoint], _ expected: [CGPoint], accuracy: CGFloat,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(points.count, expected.count, file: file, line: line)
        for (point, want) in zip(points, expected) {
            XCTAssertEqual(point.x, want.x, accuracy: accuracy, file: file, line: line)
            XCTAssertEqual(point.y, want.y, accuracy: accuracy, file: file, line: line)
        }
    }

    // MARK: - The row normaliser

    /// A name's Accessibility frame, its origin its centre, covers the rect of its size about that centre, moved
    /// nowhere: the film has the names' captions within 0.2pt of AX's centres.
    func testANamesFrameBecomesTheRectAboutItsCentre() {
        XCTAssertEqual(namesAt16.first, CGRect(x: 491.5, y: -97, width: 190, height: 129))
        XCTAssertEqual(namesAt16.map(\.midX), namesAt16AX.map(\.minX))
        XCTAssertEqual(Set(namesAt15.map(\.maxY)), [32])
    }

    /// At 15 each thumbnail moves to where the film has its picture, AX − (0.25 + 0.5·n) for Desktop n: within 0.5pt of
    /// every one filmed, 7.5pt left at Desktop 15. Its size and height stay Accessibility's.
    func testFifteensThumbnailsMoveToWhereTheFilmHasThem() {
        for (place, rect) in thumbnailsAt15.enumerated() {
            let ax = thumbnailsAt15AX[place]
            XCTAssertEqual(rect.midX, ax.minX - (0.25 + 0.5 * CGFloat(place + 1)), accuracy: 1e-9)
            XCTAssertEqual(rect.midX - ax.minX, filmedShiftsAt15[place], accuracy: 0.5, "Desktop \(place + 1)")
            XCTAssertEqual(rect.midY, 77.5, accuracy: 1e-9)
            XCTAssertEqual(rect.size, ax.size)
        }
    }

    /// At 16 the thumbnails, magnified or not, stay where Accessibility centres them: within 0.25pt at rest.
    func testSixteensThumbnailsStayWhereAccessibilityCentresThem() {
        XCTAssertEqual(thumbnailsAt16, thumbnailsAt16AX.map { $0.centredOnOrigin() })
    }

    /// The rects move as their frames do when the row slides across, as the follower moves a shifted layout's rects:
    /// the shift hangs on the place, not where the row sits.
    func testARowsRectsMoveWithItsFramesAcross() {
        for (raw, bar) in [(thumbnailsAt15AX, thumbnailsFrame), (thumbnailsAt16AX, thumbnailsFrame),
                           (namesAt15AX, namesFrame)] {
            let slid = RowNormaliser.windowManager.rects(of: raw.map { $0.offsetBy(dx: 456, dy: 0) }, on: bar)
            let moved = RowNormaliser.windowManager.rects(of: raw, on: bar).map { $0.offsetBy(dx: 456, dy: 0) }
            for (rect, expected) in zip(slid, moved) {
                XCTAssertEqual(rect.minX, expected.minX, accuracy: 1e-9)
                XCTAssertEqual(rect.minY, expected.minY, accuracy: 1e-9)
            }
        }
    }

    // MARK: - Which row

    /// A bar 40 tall shows names; 146 tall, thumbnails: at their full size at 15, each 160.27 wide; at 16 narrower,
    /// magnified about the pointer or not.
    func testEachRowIsToldFromItsBarAndItsCellsWidths() {
        XCTAssertEqual(WindowManagerRow(cells: namesAt16AX, bar: namesFrame), .names)
        XCTAssertEqual(WindowManagerRow(cells: thumbnailsAt15AX, bar: thumbnailsFrame), .thumbnails)
        XCTAssertEqual(WindowManagerRow(cells: thumbnailsAt16AX, bar: thumbnailsFrame), .magnifying)
        let atRest = (0..<16).map { CGRect(x: 111 + CGFloat($0) * 155.8, y: 77.5, width: 150, height: 101.84) }
        XCTAssertEqual(WindowManagerRow(cells: atRest, bar: thumbnailsFrame), .magnifying)
        XCTAssertFalse(windowManager.showsThumbnails(bar(height: 40)))
        XCTAssertTrue(windowManager.showsThumbnails(bar(height: 146)))
    }

    // MARK: - Captions

    /// A name's label sits at its cell's middle across, 5.5pt above the caption's baseline, which the film has 6.0pt
    /// above the cell's bottom: 53pt below its centre, at 15 and 16 alike.
    func testANamesCaptionSitsAboveItsBaselineAtItsMiddle() {
        for (row, ax) in [(namesAt15, namesAt15AX), (namesAt16, namesAt16AX)] {
            let centres = windowManager.captionCentres(below: row, on: namesFrame)
            assertEqual(centres, ax.map { CGPoint(x: $0.minX, y: 20.5) }, accuracy: 1e-9)
            XCTAssertEqual(centres.map { $0.y + WindowManagerGeometry.labelAboveBaseline }, row.map { _ in 26 })
        }
    }

    /// At 15 a thumbnail's caption sits under its picture as the per-place rule has it, within 0.75pt of the film's, AX
    /// − 0.49 at Desktop 1 to AX − 7.14 at Desktop 15: the rule is up to 0.5pt off the pictures, the captions up to
    /// 0.5pt off theirs. Its baseline is at the film's 124.97, 6.94 above the cell's bottom.
    func testFifteensCaptionsSitUnderTheirPicturesAsFilmed() {
        let centres = windowManager.captionCentres(below: thumbnailsAt15, on: thumbnailsFrame)
        XCTAssertEqual(centres.first?.x ?? 0, 144 - 0.49, accuracy: 0.75)
        XCTAssertEqual(centres.last?.x ?? 0, 2416 - 7.14, accuracy: 0.75)
        for (centre, rect) in zip(centres, thumbnailsAt15) {
            XCTAssertEqual(centre.x, rect.midX, accuracy: 1e-9)
            XCTAssertEqual(centre.y + WindowManagerGeometry.labelAboveBaseline, 124.97, accuracy: 0.01)
        }
    }

    /// At 16 the hovered caption follows its picture's width down as it magnifies, its baseline 0.267 × width + 91.65,
    /// the picture 0.840 of its cell's width and 1.47pt: about 131.7 under a picture 145-152 wide, as Desktop 8's 178pt
    /// cell shows one 151 wide, and lower under a wider.
    func testSixteensHoveredCaptionFollowsItsPicturesWidth() {
        let centres = windowManager.captionCentres(below: thumbnailsAt16, on: thumbnailsFrame)
        let baselines = centres.map { $0.y + WindowManagerGeometry.labelAboveBaseline }
        for (baseline, cell) in zip(baselines, thumbnailsAt16) {
            XCTAssertEqual(baseline, 0.267 * (0.840 * cell.width + 1.47) + 91.65, accuracy: 1e-9)
        }
        XCTAssertEqual(baselines[7], 131.70, accuracy: 0.5)
        XCTAssertGreaterThan(baselines[7], baselines[0])
        for (centre, ax) in zip(centres, thumbnailsAt16AX) {
            XCTAssertEqual(centre.x, ax.minX, accuracy: 1e-9)
        }
    }

    /// The hidden tuning key moves every row's captions as far off their places as it is off 53, read each time a row
    /// is placed.
    func testWindowManagersCaptionsAreTunedEachTimeTheyAreAsked() {
        let geometry = windowManager
        let names = geometry.captionCentres(below: namesAt15, on: namesFrame)
        let thumbnails = geometry.captionCentres(below: thumbnailsAt15, on: thumbnailsFrame)
        defaults.set(40.0, forKey: "missionControlCaptionOffset")
        XCTAssertEqual(geometry.captionCentres(below: namesAt15, on: namesFrame).first,
                       CGPoint(x: 634.5, y: 7.5))
        assertEqual(geometry.captionCentres(below: thumbnailsAt15, on: thumbnailsFrame),
                    thumbnails.map { CGPoint(x: $0.x, y: $0.y - 13) }, accuracy: 1e-9)
        defaults.removeObject(forKey: "missionControlCaptionOffset")
        XCTAssertEqual(geometry.captionCentres(below: namesAt15, on: namesFrame), names)
    }

    // MARK: - The bar

    /// At rest the group's top is the screen's; risen by its travel it is gone, clamped either side.
    func testWindowManagersRetractionIsHowFarTheGroupHasRisenOfItsTravel() {
        XCTAssertEqual(windowManager.retraction(bar: namesFrame, screen: primary), 0)
        XCTAssertEqual(windowManager.retraction(bar: thumbnailsFrame, screen: primary), 0)
        XCTAssertEqual(windowManager.retraction(bar: namesFrame.offsetBy(dx: 0, dy: -22), screen: primary), 0.5)
        XCTAssertEqual(windowManager.retraction(bar: namesFrame.offsetBy(dx: 0, dy: -44), screen: primary), 1)
        XCTAssertEqual(windowManager.retraction(bar: thumbnailsFrame.offsetBy(dx: 0, dy: -73), screen: primary), 0.5)
        XCTAssertEqual(windowManager.retraction(bar: thumbnailsFrame.offsetBy(dx: 0, dy: -300), screen: primary), 1)
        XCTAssertEqual(windowManager.retraction(bar: thumbnailsFrame.offsetBy(dx: 0, dy: 20), screen: primary), 0)
    }

    /// The names row's labels rise 44pt as it closes, the travel its closes fitted to; the thumbnails' the bar's
    /// height.
    func testWindowManagersTravelIsTheNamesRowsFittedCloseOrTheThumbnailsHeight() {
        XCTAssertEqual(windowManager.travel(ofBar: namesFrame), 44)
        XCTAssertEqual(windowManager.travel(ofBar: thumbnailsFrame), 146)
    }

    // MARK: - Hover

    private var magnifiedAt16: BarLayout { bar(height: 146, frames: thumbnailsAt16) }

    /// At 16 the pointer hovers the thumbnail whose picture it is over, on the pictures' row and above it; none between
    /// Desktop 8's and 9's frames, where the probe's pointer was, nor left of Desktop 1's picture above it at x 40,
    /// where the film shows Desktop 1 magnified and uncaptioned; off below the bar or past its sides.
    func testSixteensHoverIsOnThePictureUnderThePointer() {
        let geometry = windowManager
        XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: CGPoint(x: 1190, y: 78)), .over(7))
        XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: CGPoint(x: 1190, y: 15)), .over(7))
        XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: CGPoint(x: 1370, y: 78)), .over(8))
        XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: WindowManagerBar.probePointer), .over(nil))
        XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: CGPoint(x: 40, y: 15)), .over(nil))
        XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: CGPoint(x: 1190, y: 146.5)), .off)
        XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: CGPoint(x: -1, y: 78)), .off)
    }

    /// On the thumbnails' row the hover is by button frame, as the person sees macOS caption it: in the gap between
    /// Desktop 7's and 8's pictures, left of its middle on 7, right of it on 8, and none in the sliver between their
    /// frames, 1099 to 1101. Above the pictures, at the film's y 15, the same points hover none.
    func testSixteensHoverOnTheRowIsByButtonFrame() {
        let geometry = windowManager
        let pictures = WindowManagerRow.magnifying.pictures(in: thumbnailsAt16)
        XCTAssertEqual(pictures[6].upperBound, 1087.7, accuracy: 0.1)
        XCTAssertEqual(pictures[7].lowerBound, 1114.5, accuracy: 0.1)
        for (x, hovered) in [(1088.0, 6), (1098.5, 6), (1101.5, 7), (1114.0, 7)] {
            XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: CGPoint(x: x, y: 78)), .over(hovered), "x \(x)")
            XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: CGPoint(x: x, y: 15)), .over(nil), "x \(x)")
        }
        XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: CGPoint(x: 1100, y: 78)), .over(nil))
        XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: CGPoint(x: 40, y: 78)), .over(0))
    }

    /// A picture's span is 0.840 of its cell's width and 1.47pt at 16, about its cell's middle: 151 wide in Desktop 8's
    /// 178pt cell, as the film shows a 178 cell's picture 150 wide. Above the pictures, where it alone is hovered.
    func testAHoveredPictureIsAsWideAsTheFilmHasIt() {
        let geometry = windowManager
        let left = 1190 - (0.840 * 178.00000000000003 + 1.47) / 2
        XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: CGPoint(x: left, y: 15)), .over(7))
        XCTAssertEqual(geometry.hover(on: magnifiedAt16, pointer: CGPoint(x: left - 0.01, y: 15)), .over(nil))
    }

    /// At 15 the hover is on the picture above the row, 0.839 of its cell's width, across from where the film has it,
    /// and on the button's frame on the row.
    func testFifteensHoverIsOnThePictureAboveTheRowAndTheFrameOnIt() {
        let fifteen = bar(height: 146, frames: thumbnailsAt15)
        let pastPicture = thumbnailsAt15[0].maxX - 1
        XCTAssertEqual(windowManager.hover(on: fifteen, pointer: CGPoint(x: thumbnailsAt15[14].midX, y: 78)), .over(14))
        XCTAssertEqual(windowManager.hover(on: fifteen, pointer: CGPoint(x: pastPicture, y: 15)), .over(nil))
        XCTAssertEqual(windowManager.hover(on: fifteen, pointer: CGPoint(x: pastPicture, y: 78)), .over(0))
    }

    /// A names row has no picture: the pointer over it hovers none.
    func testANamesRowHasNoHover() {
        let names = bar(height: 40, frames: namesAt15)
        XCTAssertEqual(windowManager.hover(on: names, pointer: CGPoint(x: 634.5, y: 20)), .over(nil))
    }

    // MARK: - Where the app asks

    /// Only the host's bar source makes its geometry: nowhere else in the app is one made, or a static of it asked, so
    /// every question of the bar's geometry goes to the one the environment hands on, which a test may change.
    func testNothingInTheAppButTheBarSourceMakesAGeometryOrAsksItsStatics() throws {
        XCTAssertEqual(try AppSources.lines(
            using: ["WindowManagerGeometry"],
            outside: ["BarSource.swift", "WindowManagerGeometry.swift"]), [])
    }

    func testTheBarSourcesGeometryIsTunedByTheDefaultsGiven() {
        let geometry = BarSource.fake(tunedBy: defaults).geometry
        defaults.set(60.0, forKey: "missionControlCaptionOffset")
        XCTAssertEqual(geometry.captionCentres(below: namesAt15, on: namesFrame).first?.y, 27.5)
    }
}
