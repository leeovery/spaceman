//
//  BarGeometryTests.swift
//  SpacemanTests
//

import AppKit
import XCTest
@testable import Spaceman

/// Each host's Spaces Bar geometry on frames measured on its macOS. The Dock's: macOS 26.7, with a 2560x1440 primary
/// display and a 1728x1117 built-in to its right, its top 904pt below the primary's top. WindowManager's: macOS 27, on
/// the 2560x1440 primary, from `tools/measure/notes/macos27-bar.md`. All frames are in AX coordinates.
final class BarGeometryTests: XCTestCase {

    private let dock = DockGeometry()
    private let primary = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    private let builtIn = CGRect(x: 2560, y: 904, width: 1728, height: 1117)

    private var throwaway: ThrowawayDefaults!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        throwaway = ThrowawayDefaults(prefix: "BarGeometryTests")
        defaults = throwaway.defaults
    }

    override func tearDown() {
        throwaway.discard()
        super.tearDown()
    }

    /// A bar `height` tall across `screen`, at rest, with a thumbnail or name at each of `frames`.
    private func bar(height: CGFloat, on screen: CGRect? = nil, frames: [CGRect] = []) -> BarLayout {
        let screen = screen ?? primary
        let element = AXUIElementCreateApplication(getpid())
        return BarLayout(
            bar: nil, firstButton: nil, frame: CGRect(x: screen.minX, y: screen.minY, width: screen.width,
                                                      height: height),
            firstButtonX: nil, screen: screen, displayID: 1, captions: [],
            buttons: frames.enumerated().map { (element, "Desktop \($0.offset + 1)", $0.element) })
    }

    /// 16 thumbnails as the Dock lays them out on the primary: 127pt wide at a 152pt pitch, 77pt tall from 8pt down.
    private let sixteen = (0..<16).map { CGRect(x: 100 + CGFloat($0) * 152 - 63.5, y: 8, width: 127, height: 77) }

    // MARK: - The Dock: captions

    /// A name's caption sits 18pt below it and a thumbnail's 8pt, a button under 40pt tall being a name; each at its
    /// button's middle, a label's half-height further down, whatever the rest of the row.
    func testTheDocksCaptionSitsUnderItsButtonsMiddleFurtherBelowANameThanAThumbnail() {
        let row = [CGRect(x: 600, y: 4, width: 80, height: 24), sixteen[0]]
        XCTAssertEqual(dock.captionCentres(below: row, on: primary, labelHeight: 20),
                       row.map { dock.captionCentre(below: $0, labelHeight: 20) })
        let name = CGRect(x: 600, y: 4, width: 80, height: 24)
        XCTAssertEqual(dock.captionCentre(below: name, labelHeight: 20), CGPoint(x: 640, y: 28 + 18 + 10))
        let thumbnail = sixteen[0]
        XCTAssertEqual(dock.captionCentre(below: thumbnail, labelHeight: 20), CGPoint(x: 100, y: 85 + 8 + 10))
        XCTAssertEqual(dock.captionCentre(below: CGRect(x: 0, y: 0, width: 80, height: 39.5), labelHeight: 0).y,
                       39.5 + 18)
        XCTAssertEqual(dock.captionCentre(below: CGRect(x: 0, y: 0, width: 80, height: 40), labelHeight: 0).y, 40 + 8)
    }

    /// As filmed: the smallest thumbnails ended 109pt down the 146pt bar; the current space's at its largest 118, its
    /// border 122. A plate keeps a point clear of the border.
    func testTheDocksPlatesStartBelowTheThumbnailAboveThemAndTheCurrentSpacesBorder() {
        let screen = CGSize(width: 2560, height: 1440)
        func ceiling(_ width: CGFloat, current: Bool) -> CGFloat {
            dock.plateCeiling(underThumbnailWidth: width, barHeight: 146, screen: screen, current: current)
        }
        XCTAssertEqual(ceiling(126.7, current: false), 108.6, accuracy: 0.1)
        XCTAssertEqual(ceiling(160, current: false), 118, accuracy: 0.001)
        XCTAssertEqual(ceiling(160, current: true), 123, accuracy: 0.001)
        XCTAssertEqual(dock.plateCeiling(underThumbnailWidth: 160, barHeight: 146, screen: .zero, current: true), 0)
    }

    // MARK: - The Dock: names row or thumbnails

    /// Bars over 60pt tall show thumbnails. Known macOS 26 behaviour, pinned as it is: the built-in's names row,
    /// measured 72pt tall, counts as thumbnails too.
    func testTheDocksBarsOver60PointsTallShowThumbnailsTheBuiltInsNamesRowAmongThem() {
        XCTAssertFalse(dock.showsThumbnails(bar(height: 40)))
        XCTAssertFalse(dock.showsThumbnails(bar(height: 60)))
        XCTAssertTrue(dock.showsThumbnails(bar(height: 146)))
        XCTAssertTrue(dock.showsThumbnails(bar(height: 164, on: builtIn)))
        XCTAssertTrue(dock.showsThumbnails(bar(height: 72, on: builtIn)))
    }

    // MARK: - The Dock: retraction

    func testBarsAtRestAreNotRetracted() {
        XCTAssertEqual(dock.retraction(bar: CGRect(x: 0, y: 0, width: 2560, height: 40), screen: primary), 0)
        XCTAssertEqual(dock.retraction(bar: CGRect(x: 2560, y: 904, width: 1728, height: 72), screen: builtIn), 0)
        // Hover-expanded
        XCTAssertEqual(dock.retraction(bar: CGRect(x: 0, y: 0, width: 2560, height: 146), screen: primary), 0)
        XCTAssertEqual(dock.retraction(bar: CGRect(x: 2560, y: 904, width: 1728, height: 164), screen: builtIn), 0)
    }

    func testBarsHalfwayThroughASwipeAreHalfRetracted() {
        XCTAssertEqual(dock.retraction(bar: CGRect(x: 0, y: -20, width: 2560, height: 40), screen: primary), 0.5)
        XCTAssertEqual(dock.retraction(bar: CGRect(x: 2560, y: 868, width: 1728, height: 72), screen: builtIn), 0.5)
    }

    func testBarsEntirelyAboveTheirScreensAreFullyRetracted() {
        XCTAssertEqual(dock.retraction(bar: CGRect(x: 0, y: -40, width: 2560, height: 40), screen: primary), 1)
        XCTAssertEqual(dock.retraction(bar: CGRect(x: 2560, y: 832, width: 1728, height: 72), screen: builtIn), 1)
        XCTAssertEqual(dock.retraction(bar: CGRect(x: 0, y: -146, width: 2560, height: 146), screen: primary), 1)
        XCTAssertEqual(dock.retraction(bar: CGRect(x: 2560, y: 740, width: 1728, height: 164), screen: builtIn), 1)
    }

    func testRetractionOnAKnownScreenIsClamped() {
        let bar = CGRect(x: 0, y: 10, width: 2560, height: 40)
        XCTAssertEqual(dock.retraction(bar: bar, screen: primary), 0)
        let gone = CGRect(x: 0, y: -60, width: 2560, height: 40)
        XCTAssertEqual(dock.retraction(bar: gone, screen: primary), 1)
        XCTAssertEqual(dock.retraction(bar: CGRect(x: 0, y: -20, width: 2560, height: 0), screen: primary), 0)
    }

    /// The labels rise as far as the bar is tall: a retraction of 1 has its bottom edge at its screen's top.
    func testTheDocksLabelsRiseByTheBarsHeight() {
        XCTAssertEqual(dock.travel(ofBar: CGRect(x: 0, y: -12, width: 2560, height: 40)), 40)
        XCTAssertEqual(dock.travel(ofBar: CGRect(x: 2560, y: 904, width: 1728, height: 164)), 164)
    }

    // MARK: - The Dock: hover

    /// The hover is told across the thumbnails only while the pointer is within the bar's height, and always on one
    /// there: the Dock has no gap in which none is hovered, only beyond the end thumbnails' spans, off the bar.
    func testTheDocksHoverIsToldOnlyWithinTheBarsHeight() {
        let thumbnails = bar(height: 146, frames: sixteen)
        XCTAssertEqual(dock.hover(on: thumbnails, pointer: CGPoint(x: 100, y: 0)), .over(0))
        XCTAssertEqual(dock.hover(on: thumbnails, pointer: CGPoint(x: 100, y: 146)), .over(0))
        XCTAssertEqual(dock.hover(on: thumbnails, pointer: CGPoint(x: 100, y: 146.5)), .off)
        XCTAssertEqual(dock.hover(on: thumbnails, pointer: CGPoint(x: 100, y: -0.5)), .off)
        XCTAssertEqual(dock.hover(on: thumbnails, pointer: CGPoint(x: 176, y: 60)), .over(1))
        XCTAssertEqual(dock.hover(on: thumbnails, pointer: CGPoint(x: 175.5, y: 60)), .over(0))
        XCTAssertEqual(dock.hover(on: thumbnails, pointer: CGPoint(x: sixteen[15].maxX + 13, y: 60)), .off)
    }

    /// The hover passes on at the middle of each gap, from the thumbnail before it to the one after: 25pt gaps every
    /// 152pt, the first's middle 76pt along.
    func testTheDocksHoverPassesOnAtTheMiddleOfEachGap() {
        let passes = dock.hoverPasses(on: bar(height: 146, frames: sixteen))
        XCTAssertEqual(passes, (0..<15).map { HoverPass(x: 176 + CGFloat($0) * 152, from: $0, to: $0 + 1) })
        XCTAssertEqual(dock.hoverPasses(on: bar(height: 146, frames: [sixteen[0]])), [])
    }

    // MARK: - The Dock: buttons on the thumbnails

    /// A click within 14pt of a thumbnail's top-left corner, either way along each axis, is on its close button. A bar
    /// of names has none.
    func testTheDocksCloseButtonIsAtAThumbnailsTopLeftCorner() {
        let thumbnails = bar(height: 146, frames: sixteen)
        let corner = sixteen[3].origin
        func closed(_ dx: CGFloat, _ dy: CGFloat) -> Int? {
            dock.closeButton(on: thumbnails, clickedAt: CGPoint(x: corner.x + dx, y: corner.y + dy))
        }
        XCTAssertEqual(closed(0, 0), 3)
        XCTAssertEqual(closed(-14, 14), 3)
        XCTAssertNil(closed(14.5, 0))
        XCTAssertNil(closed(0, -14.5))
        XCTAssertNil(closed(sixteen[3].width / 2, 32))
        XCTAssertNil(dock.closeButton(on: bar(height: 40, frames: sixteen), clickedAt: corner))
    }

    // MARK: - The Dock: where it puts the thumbnails

    /// Thumbnails off the middle settle with as much room each side; a bar with none stays as it is.
    func testTheDockSettlesTheThumbnailsInTheMiddleOfTheirScreen() throws {
        let off = bar(height: 146, on: builtIn, frames: sixteen.prefix(3).map { $0.offsetBy(dx: 2860, dy: 904) })
        let centred = dock.centred(off)
        let first = try XCTUnwrap(centred.buttons.first?.frame), last = try XCTUnwrap(centred.buttons.last?.frame)
        XCTAssertEqual(first.minX - builtIn.minX, 648.5)
        XCTAssertEqual(builtIn.maxX - last.maxX, 648.5)
        XCTAssertEqual(centred.buttons.map(\.frame.width), [127, 127, 127])
        XCTAssertEqual(dock.centred(bar(height: 146)).buttons.count, 0)
    }

    /// Measured on a 2560-point screen: 14 thumbnails 145 wide every 174 from 149; 15 every 162 from 146.
    func testAddingADesktopNarrowsAStripThatFillsTheScreen() {
        let centres = dock.predictedCentres(
            count: 15, shown: 14, screenMinX: 0, screenWidth: 2560, width: 145, spacing: 174)
        XCTAssertEqual(centres.count, 15)
        XCTAssertEqual(centres[0], 146, accuracy: 3)
        XCTAssertEqual(centres[1] - centres[0], 162, accuracy: 1)
        XCTAssertEqual(centres[14], 2414, accuracy: 3)
    }

    func testRemovingADesktopWidensAStripThatFillsTheScreen() {
        let centres = dock.predictedCentres(
            count: 14, shown: 15, screenMinX: 0, screenWidth: 2560, width: 135, spacing: 162)
        XCTAssertEqual(centres.count, 14)
        XCTAssertEqual(centres[0], 149, accuracy: 3)
        XCTAssertEqual(centres[1] - centres[0], 174, accuracy: 1)
    }

    func testAFewThumbnailsKeepTheirSizeAndStayCentred() {
        let centres = dock.predictedCentres(
            count: 4, shown: 3, screenMinX: 2560, screenWidth: 1728, width: 140, spacing: 170)
        XCTAssertEqual(centres.count, 4)
        XCTAssertEqual(centres[1] - centres[0], 170, accuracy: 0.01)
        XCTAssertEqual((centres[0] + centres[3]) / 2, 2560 + 864, accuracy: 0.01)
    }

    // MARK: - The Dock: a thumbnail dragged

    // Filmed on macOS 26.7. Each middle is the pointer, less the Dock's hold on the distance from the
    // picked-up thumbnail's middle as the drag started.

    /// 14 thumbnails 174 points apart; held 2 points off the middle.
    private let fourteen: [CGFloat] = (0..<14).map { 149 + 174 * CGFloat($0) }
    private var heldClose: CGFloat { dock.grabOffset(pointerX: 151, thumbnailMidX: 149) }

    /// 15 thumbnails 162 points apart; held 52 points off the middle.
    private let fifteen: [CGFloat] = (0..<15).map { 146 + 162 * CGFloat($0) }
    private var heldFar: CGFloat { dock.grabOffset(pointerX: 198, thumbnailMidX: 146) }

    /// The Dock keeps 0.82 of the pointer's distance from the thumbnail's middle, either side of it.
    func testTheDockHoldsMostOfThePointersDistanceFromTheThumbnailsMiddle() {
        XCTAssertEqual(heldClose, 2 * 0.82, accuracy: 0.0001)
        XCTAssertEqual(heldFar, 52 * 0.82, accuracy: 0.0001)
        XCTAssertEqual(dock.grabOffset(pointerX: 100, thumbnailMidX: 110), -10 * 0.82, accuracy: 0.0001)
    }

    func testDraggedRightTakesTheNextPlaceOnlyOncePastTheCrossing() {
        XCTAssertEqual(dock.dragGap(from: 2, centres: fourteen, middleX: 698.5 - heldClose), 2)
        XCTAssertEqual(dock.dragGap(from: 2, centres: fourteen, middleX: 700.5 - heldClose), 3)
        XCTAssertEqual(dock.dragGap(from: 2, centres: fifteen, middleX: 700 - heldFar), 2)
        XCTAssertEqual(dock.dragGap(from: 2, centres: fifteen, middleX: 701 - heldFar), 3)
    }

    func testDraggedLeftTakesThePlaceBeforeOnlyOnceBackPastTheCrossing() {
        XCTAssertEqual(dock.dragGap(from: 3, centres: fourteen, middleX: 526.5 - heldClose), 3)
        XCTAssertEqual(dock.dragGap(from: 3, centres: fourteen, middleX: 523.5 - heldClose), 2)
        XCTAssertEqual(dock.dragGap(from: 3, centres: fifteen, middleX: 541 - heldFar), 3)
        XCTAssertEqual(dock.dragGap(from: 3, centres: fifteen, middleX: 538 - heldFar), 2)
    }

    func testBarCentringAsADragStartsCarriesThePlaceAlong() {
        // Picked up from the fourth place with the bar hover-shifted: centred under the still pointer,
        // the dragged thumbnail is past the fifth, which the Dock moves aside at once.
        XCTAssertEqual(dock.dragGap(from: 3, centres: fifteen, middleX: 926 - heldFar), 4)
    }

    func testDraggedThumbnailPassesSeveralPlacesInOneMove() {
        XCTAssertEqual(dock.dragGap(from: 2, centres: fourteen, middleX: 1400), 7)
        XCTAssertEqual(dock.dragGap(from: 4, centres: fourteen, middleX: 100), 0)
    }

    // MARK: - WindowManager

    /// WindowManager's bars on the primary as its Accessibility gives them, from `WindowManagerBar`: the names row at
    /// 15 and at 16, its buttons 190x129 centred at y -32.5; the thumbnails at 15 at rest, 160.27x108.81 centred at
    /// y 77.5; and at 16 as B0's probe read them, Desktops 8 and 9 magnified to 178 about the pointer between them.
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

    /// WindowManager's geometry tuned by the test's defaults, failing the test that asks it an answer not yet measured.
    private var windowManager: WindowManagerGeometry {
        WindowManagerGeometry(tuning: defaults) {
            XCTFail("WindowManager's \($0) is not yet measured: step \($1) films it")
        }
    }

    private func assertEqual(_ points: [CGPoint], _ expected: [CGPoint], accuracy: CGFloat,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(points.count, expected.count, file: file, line: line)
        for (point, want) in zip(points, expected) {
            XCTAssertEqual(point.x, want.x, accuracy: accuracy, file: file, line: line)
            XCTAssertEqual(point.y, want.y, accuracy: accuracy, file: file, line: line)
        }
    }

    // MARK: WindowManager: the row normaliser

    /// A name's Accessibility frame, its origin its centre, covers the rect of its size about that centre, moved
    /// nowhere: the film has the names' captions within 0.2pt of AX's centres.
    func testANamesFrameBecomesTheRectAboutItsCentre() {
        XCTAssertEqual(namesAt16.first, CGRect(x: 491.5, y: -97, width: 190, height: 129))
        XCTAssertEqual(namesAt16.map(\.midX), namesAt16AX.map(\.minX))
        XCTAssertEqual(Set(namesAt15.map(\.maxY)), [32])
    }

    /// At 15 each thumbnail moves to where the film has its picture, AX − (0.25 + 0.5·n) for Desktop n: within 0.5pt
    /// of every one filmed, 7.5pt left at Desktop 15. Its size and height stay Accessibility's.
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

    /// A lone button's frame becomes the rect about its centre too.
    func testALoneButtonsFrameBecomesTheRectAboutItsCentre() {
        XCTAssertEqual(RowNormaliser.windowManager.button(CGRect(x: 2534, y: 21, width: 20, height: 12), namesFrame),
                       CGRect(x: 2524, y: 15, width: 20, height: 12))
    }

    // MARK: WindowManager: which row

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

    // MARK: WindowManager: captions

    /// A name's label sits at its cell's middle across, 5.5pt above the caption's baseline, which the film has 6.0pt
    /// above the cell's bottom: 53pt below its centre, however tall the label, at 15 and 16 alike.
    func testANamesCaptionSitsAboveItsBaselineAtItsMiddle() {
        for labelHeight: CGFloat in [0, 20] {
            for (row, ax) in [(namesAt15, namesAt15AX), (namesAt16, namesAt16AX)] {
                let centres = windowManager.captionCentres(below: row, on: namesFrame, labelHeight: labelHeight)
                assertEqual(centres, ax.map { CGPoint(x: $0.minX, y: 20.5) }, accuracy: 1e-9)
                XCTAssertEqual(centres.map { $0.y + WindowManagerGeometry.labelAboveBaseline }, row.map { _ in 26 })
            }
        }
    }

    /// At 15 a thumbnail's caption sits under its picture as the per-place rule has it, within 0.75pt of the film's,
    /// AX − 0.49 at Desktop 1 to AX − 7.14 at Desktop 15: the rule is up to 0.5pt off the pictures, the captions up to
    /// 0.5pt off theirs. Its baseline is at the film's 124.97, 6.94 above the cell's bottom.
    func testFifteensCaptionsSitUnderTheirPicturesAsFilmed() {
        let centres = windowManager.captionCentres(below: thumbnailsAt15, on: thumbnailsFrame, labelHeight: 20)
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
        let centres = windowManager.captionCentres(below: thumbnailsAt16, on: thumbnailsFrame, labelHeight: 20)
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

    /// The hidden tuning key moves every row's captions as far off their places as it is off 53, read each time a
    /// row is placed.
    func testWindowManagersCaptionsAreTunedEachTimeTheyAreAsked() {
        let geometry = windowManager
        let names = geometry.captionCentres(below: namesAt15, on: namesFrame, labelHeight: 20)
        let thumbnails = geometry.captionCentres(below: thumbnailsAt15, on: thumbnailsFrame, labelHeight: 20)
        defaults.set(40.0, forKey: "missionControlCaptionOffset")
        XCTAssertEqual(geometry.captionCentres(below: namesAt15, on: namesFrame, labelHeight: 20).first,
                       CGPoint(x: 634.5, y: 7.5))
        assertEqual(geometry.captionCentres(below: thumbnailsAt15, on: thumbnailsFrame, labelHeight: 20),
                    thumbnails.map { CGPoint(x: $0.x, y: $0.y - 13) }, accuracy: 1e-9)
        defaults.removeObject(forKey: "missionControlCaptionOffset")
        XCTAssertEqual(geometry.captionCentres(below: namesAt15, on: namesFrame, labelHeight: 20), names)
    }

    // MARK: WindowManager: the bar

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

    // MARK: WindowManager: hover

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

    /// A picture's span is 0.840 of its cell's width and 1.47pt at 16, about its cell's middle: 151 wide in Desktop
    /// 8's 178pt cell, as the film shows a 178 cell's picture 150 wide. Above the pictures, where it alone is hovered.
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

    /// The hover passes at each picture's edges, from the gap onto it and off it again, left to right.
    func testTheHoverPassesAtEachPicturesEdges() {
        let passes = windowManager.hoverPasses(on: magnifiedAt16)
        XCTAssertEqual(passes.count, 32)
        XCTAssertEqual(passes.map(\.x), passes.map(\.x).sorted())
        XCTAssertEqual(passes[14], HoverPass(x: passes[14].x, from: nil, to: 7))
        XCTAssertEqual(passes[15], HoverPass(x: passes[15].x, from: 7, to: nil))
        XCTAssertEqual(passes[15].x - passes[14].x, 0.840 * 178.00000000000003 + 1.47, accuracy: 1e-9)
        XCTAssertLessThan(passes[15].x, WindowManagerBar.probePointer.x)
        XCTAssertGreaterThan(passes[16].x, WindowManagerBar.probePointer.x)
    }

    /// A names row has no picture: the pointer over it hovers none, and the hover never passes on.
    func testANamesRowHasNoHover() {
        let names = bar(height: 40, frames: namesAt15)
        XCTAssertEqual(windowManager.hover(on: names, pointer: CGPoint(x: 634.5, y: 20)), .over(nil))
        XCTAssertEqual(windowManager.hoverPasses(on: names), [])
    }

    // MARK: WindowManager: where it puts the thumbnails

    /// At 15 the row settles centred as Accessibility has it, the film's 4pt left of that: entered at x 600, Desktop
    /// 1's AX centre there, it slides back to the film's 143.2. Centred already, it stays.
    func testFifteensRowSettlesCentredAsAccessibilityHasIt() {
        let entered = thumbnailsAt15AX.map { $0.offsetBy(dx: 600 - 144, dy: 0) }
        let off = bar(height: 146, frames: RowNormaliser.windowManager.rects(of: entered, on: thumbnailsFrame))
        let centred = windowManager.centred(off)
        XCTAssertEqual(centred.buttons.first?.frame.midX ?? 0, 143.2, accuracy: 0.1)
        for (rect, expected) in zip(centred.buttons.map(\.frame), thumbnailsAt15) {
            XCTAssertEqual(rect.minX, expected.minX, accuracy: 1e-9)
        }
        let atRest = windowManager.centred(bar(height: 146, frames: thumbnailsAt15))
        XCTAssertEqual(atRest.buttons.first?.frame.minX ?? 0, thumbnailsAt15[0].minX, accuracy: 1e-9)
    }

    /// At 16 the strip never slides, so it settles where it is, magnified or not; the names row too.
    func testSixteensRowAndTheNamesSettleWhereTheyAre() {
        XCTAssertEqual(windowManager.centred(magnifiedAt16).buttons.map(\.frame), thumbnailsAt16)
        XCTAssertEqual(windowManager.centred(bar(height: 40, frames: namesAt16)).buttons.map(\.frame), namesAt16)
    }

    // MARK: - WindowManager: answers not yet measured

    /// What WindowManager's geometry reports, from whichever thread asks.
    private final class Reports: @unchecked Sendable {
        private let lock = NSLock()
        private var reports: [String] = []

        var all: [String] {
            lock.lock()
            defer { lock.unlock() }
            return reports
        }

        func note(_ answer: String, step: String) {
            lock.lock()
            reports.append("\(answer) until \(step)")
            lock.unlock()
        }
    }

    /// `answer` from WindowManager's geometry, and what was reported asking it, in place of the assertion that would
    /// stop the test: each answer once, with its step.
    private func failSafe<Answer>(_ answer: (WindowManagerGeometry) -> Answer) -> (Answer, [String]) {
        let reports = Reports()
        let value = answer(WindowManagerGeometry(tuning: defaults) { reports.note($0, step: $1) })
        return (value, reports.all)
    }

    /// Every answer measured, and every one tracking asks, reports nothing.
    func testTheAnswersTrackingAsksReportNothing() {
        let thumbnails = bar(height: 146, frames: thumbnailsAt15)
        let (_, reports) = failSafe { geometry in
            _ = geometry.captionCentres(below: self.namesAt15, on: self.namesFrame, labelHeight: 20)
            _ = geometry.showsThumbnails(thumbnails)
            _ = geometry.retraction(bar: self.namesFrame, screen: self.primary)
            _ = geometry.travel(ofBar: self.thumbnailsFrame)
            _ = geometry.hover(on: thumbnails, pointer: CGPoint(x: 144, y: 78))
            _ = geometry.hoverPasses(on: thumbnails)
            _ = geometry.hoverCaptionDelay
            _ = geometry.centred(thumbnails)
        }
        XCTAssertEqual(reports, [])
    }

    /// Until the hover's edges are filmed, no label is kept beside the hovered one, which tracking at 16 asks every
    /// frame: the films so far show the caption change desktop in one frame.
    func testNoLabelIsKeptBesideTheHoveredOneUntilTheHoversEdgesAreFilmed() {
        XCTAssertNil(windowManager.hoverCaptionDelay)
        XCTAssertEqual(HoverLag.over(captionDelay: windowManager.hoverCaptionDelay), .none)
    }

    func testAnUnmeasuredCloseButtonIsNeverClicked() {
        let thumbnails = bar(height: 146, frames: thumbnailsAt15)
        let corner = thumbnails.buttons[0].frame.origin
        let (closed, reports) = failSafe { $0.closeButton(on: thumbnails, clickedAt: corner) }
        XCTAssertNil(closed)
        XCTAssertEqual(reports, ["closeButton(on:clickedAt:) until E, desktops added and removed"])
    }

    func testUnmeasuredPredictedCentresPredictNothing() {
        let (centres, reports) = failSafe {
            $0.predictedCentres(count: 16, shown: 15, screenMinX: 0, screenWidth: 2560, width: 160, spacing: 162)
        }
        XCTAssertEqual(centres, [])
        XCTAssertEqual(
            reports,
            ["predictedCentres(count:shown:screenMinX:screenWidth:width:spacing:) until E, desktops added and removed"])
    }

    func testAnUnmeasuredGrabHoldsNothing() {
        let (offset, reports) = failSafe { $0.grabOffset(pointerX: 200, thumbnailMidX: 144) }
        XCTAssertEqual(offset, 0)
        XCTAssertEqual(reports, ["grabOffset(pointerX:thumbnailMidX:) until E, drags"])
    }

    func testAnUnmeasuredDragKeepsItsPlace() {
        let (gap, reports) = failSafe { $0.dragGap(from: 3, centres: [144, 306.5, 468.5, 630.5, 792.5], middleX: 2000) }
        XCTAssertEqual(gap, 3)
        XCTAssertEqual(reports, ["dragGap(from:centres:middleX:) until E, drags"])
    }

    func testAnUnmeasuredPlateHasNoCeiling() {
        let (ceiling, reports) = failSafe {
            $0.plateCeiling(underThumbnailWidth: 134.5, barHeight: 146, screen: self.primary.size, current: true)
        }
        XCTAssertEqual(ceiling, 0)
        XCTAssertEqual(
            reports, ["plateCeiling(underThumbnailWidth:barHeight:screen:current:) until D1, the native look"])
    }

    /// The log notes each answer not yet measured the first time it is asked for in a run, not every time.
    func testEachUnmeasuredAnswerIsLoggedOnlyTheFirstTimeItIsAsked() {
        let asked = WindowManagerGeometry.AskedOnce()
        XCTAssertTrue(asked.isFirst("grabOffset(pointerX:thumbnailMidX:)"))
        XCTAssertFalse(asked.isFirst("grabOffset(pointerX:thumbnailMidX:)"))
        XCTAssertTrue(asked.isFirst("dragGap(from:centres:middleX:)"))
    }

    // MARK: - Each host's

    /// Only the host's bar source makes its geometry: nowhere else in the app is the Dock's or WindowManager's made,
    /// or a static of either asked, so every question of the bar's geometry goes to the one the environment hands on,
    /// which a test may change.
    func testNothingInTheAppButTheBarSourceMakesAGeometryOrAsksItsStatics() throws {
        XCTAssertEqual(try AppSources.lines(
            using: ["DockGeometry", "WindowManagerGeometry"],
            outside: ["BarSource.swift", "DockGeometry.swift", "WindowManagerGeometry.swift"]), [])
    }

    func testEachHostHasItsOwnGeometryTunedByTheDefaultsGiven() {
        XCTAssertTrue(BarSource.dock().geometry is DockGeometry)
        let windowManager = SpacesBarHost.windowManager.source(tunedBy: defaults).geometry
        XCTAssertTrue(windowManager is WindowManagerGeometry)
        defaults.set(60.0, forKey: "missionControlCaptionOffset")
        XCTAssertEqual(windowManager.captionCentres(below: namesAt15, on: namesFrame, labelHeight: 20).first?.y, 27.5)
    }
}
