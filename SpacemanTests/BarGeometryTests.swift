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
    private var screens: [CGRect] { [primary, builtIn] }

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "BarGeometryTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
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
        XCTAssertEqual(dock.captionCentres(below: row, labelHeight: 20),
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

    private func retraction(_ bar: CGRect) -> CGFloat? {
        dock.retraction(bar: bar, screens: screens)
    }

    func testBarsAtRestAreNotRetracted() {
        XCTAssertEqual(retraction(CGRect(x: 0, y: 0, width: 2560, height: 40)), 0)
        XCTAssertEqual(retraction(CGRect(x: 2560, y: 904, width: 1728, height: 72)), 0)
        // Hover-expanded
        XCTAssertEqual(retraction(CGRect(x: 0, y: 0, width: 2560, height: 146)), 0)
        XCTAssertEqual(retraction(CGRect(x: 2560, y: 904, width: 1728, height: 164)), 0)
    }

    func testBarsHalfwayThroughASwipeAreHalfRetracted() {
        XCTAssertEqual(retraction(CGRect(x: 0, y: -20, width: 2560, height: 40)), 0.5)
        XCTAssertEqual(retraction(CGRect(x: 2560, y: 868, width: 1728, height: 72)), 0.5)
    }

    func testBarsEntirelyAboveTheirScreensAreFullyRetracted() {
        XCTAssertEqual(retraction(CGRect(x: 0, y: -40, width: 2560, height: 40)), 1)
        XCTAssertEqual(retraction(CGRect(x: 2560, y: 832, width: 1728, height: 72)), 1)
        XCTAssertEqual(retraction(CGRect(x: 0, y: -146, width: 2560, height: 146)), 1)
        XCTAssertEqual(retraction(CGRect(x: 2560, y: 740, width: 1728, height: 164)), 1)
    }

    /// A retracted bar on the lower display must not be read as a bar at rest on a display above.
    func testRetractedBarBelowAnotherDisplayIsFullyRetracted() {
        let above = CGRect(x: 0, y: -1117, width: 1728, height: 1117)
        let bar = CGRect(x: 0, y: -40, width: 2560, height: 40)
        XCTAssertEqual(dock.retraction(bar: bar, screens: [primary, above]), 1)
    }

    func testBarOnNoKnownScreenHasNoRetraction() {
        XCTAssertNil(retraction(CGRect(x: 9000, y: 9000, width: 100, height: 40)))
    }

    func testEmptyBarHasNoRetraction() {
        XCTAssertNil(retraction(CGRect(x: 0, y: 0, width: 2560, height: 0)))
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

    /// The names row's buttons as measured at 15 desktops: 190x129, centred at y -32.5, as Accessibility gives them,
    /// their frames' origins their centres.
    private let namesAt15AX = [634.5, 1922].map { CGRect(x: $0, y: -32.5, width: 190, height: 129) }
    /// The thumbnails' cells at 15, measured at rest: 160.27x108.81, centred at y 77.5, as Accessibility gives them.
    private let thumbnailsAt15AX = [144, 2416].map { CGRect(x: $0, y: 77.5, width: 160.27, height: 108.81) }
    /// Both as the rects they cover on screen, as a reader hands them on.
    private var namesAt15: [CGRect] { namesAt15AX.map { $0.centredOnOrigin() } }
    private var thumbnailsAt15: [CGRect] { thumbnailsAt15AX.map { $0.centredOnOrigin() } }

    /// An Accessibility frame whose origin is its centre covers the rect of its size about that centre.
    func testAFrameWhoseOriginIsItsCentreCoversTheRectAboutIt() {
        XCTAssertEqual(namesAt15, [CGRect(x: 539.5, y: -97, width: 190, height: 129),
                                   CGRect(x: 1827, y: -97, width: 190, height: 129)])
        XCTAssertEqual(namesAt15.map(\.maxY), [32, 32])
        XCTAssertEqual(thumbnailsAt15[0].midX, 144, accuracy: 1e-9)
        XCTAssertEqual(thumbnailsAt15[0].midY, 77.5, accuracy: 1e-9)
    }

    /// The resting draw's rule: a caption 53pt below its button's centre, however tall the label and whether the
    /// button is a name or a thumbnail. The old rule, pinned as it is, not a measurement: at 15 desktops the film puts
    /// the thumbnails' captions about 120.7pt down, not 130.5.
    func testWindowManagersCaptionSits53PointsBelowItsButtonsCentre() {
        let windowManager = WindowManagerGeometry(tuning: defaults)
        for labelHeight: CGFloat in [0, 20] {
            XCTAssertEqual(windowManager.captionCentres(below: namesAt15, labelHeight: labelHeight),
                           [CGPoint(x: 634.5, y: 20.5), CGPoint(x: 1922, y: 20.5)])
            let thumbnails = windowManager.captionCentres(below: thumbnailsAt15, labelHeight: labelHeight)
            for (centre, expected) in zip(thumbnails, [CGPoint(x: 144, y: 130.5), CGPoint(x: 2416, y: 130.5)]) {
                XCTAssertEqual(centre.x, expected.x, accuracy: 1e-9)
                XCTAssertEqual(centre.y, expected.y, accuracy: 1e-9)
            }
        }
    }

    /// The hidden tuning key moves the captions, read each time a row is placed.
    func testWindowManagersCaptionDropIsTunedEachTimeItIsAsked() {
        let windowManager = WindowManagerGeometry(tuning: defaults)
        defaults.set(40.0, forKey: "missionControlCaptionOffset")
        XCTAssertEqual(windowManager.captionCentres(below: namesAt15, labelHeight: 20).first, CGPoint(x: 634.5, y: 7.5))
        defaults.removeObject(forKey: "missionControlCaptionOffset")
        XCTAssertEqual(windowManager.captionCentres(below: namesAt15, labelHeight: 20).first,
                       CGPoint(x: 634.5, y: 20.5))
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

    private var namesRow: BarLayout { bar(height: 40, frames: namesAt15) }

    func testTheRestingCaptionIsMeasuredAndReportsNothing() {
        let (centres, reports) = failSafe { $0.captionCentres(below: self.namesAt15, labelHeight: 20) }
        XCTAssertEqual(centres, [CGPoint(x: 634.5, y: 20.5), CGPoint(x: 1922, y: 20.5)])
        XCTAssertEqual(reports, [])
    }

    func testUnmeasuredThumbnailsAreTakenForTheNamesRow() {
        let (shows, reports) = failSafe { $0.showsThumbnails(self.bar(height: 146, frames: self.thumbnailsAt15)) }
        XCTAssertFalse(shows)
        XCTAssertEqual(reports, ["showsThumbnails(_:) until B1, the bar at rest, per frame"])
    }

    func testAnUnmeasuredRetractionHasTheBarGone() {
        let (retraction, reports) = failSafe { $0.retraction(bar: CGRect(x: 0, y: 0, width: 2560, height: 40),
                                                             screen: self.primary) }
        XCTAssertEqual(retraction, 1)
        XCTAssertEqual(reports, ["retraction(bar:screen:) until B1, the bar at rest, per frame"])
    }

    func testAnUnmeasuredTravelIsTheBarsHeight() {
        let (travel, reports) = failSafe { $0.travel(ofBar: CGRect(x: 0, y: 0, width: 2560, height: 146)) }
        XCTAssertEqual(travel, 146)
        XCTAssertEqual(reports, ["travel(ofBar:) until B1, the bar at rest, per frame"])
    }

    func testAnUnmeasuredHoverIsOffTheBar() {
        let (hover, reports) = failSafe { $0.hover(on: self.namesRow, pointer: CGPoint(x: 634.5, y: 20)) }
        XCTAssertEqual(hover, .off)
        XCTAssertEqual(reports, ["hover(on:pointer:) until B1, the bar at rest, per frame"])
    }

    func testUnmeasuredHoverPassesAreNone() {
        let (passes, reports) = failSafe { $0.hoverPasses(on: self.namesRow) }
        XCTAssertEqual(passes, [])
        XCTAssertEqual(reports, ["hoverPasses(on:) until B1, the bar at rest, per frame"])
    }

    func testAnUnmeasuredCloseButtonIsNeverClicked() {
        let thumbnails = bar(height: 146, frames: thumbnailsAt15)
        let corner = thumbnails.buttons[0].frame.origin
        let (closed, reports) = failSafe { $0.closeButton(on: thumbnails, clickedAt: corner) }
        XCTAssertNil(closed)
        XCTAssertEqual(reports, ["closeButton(on:clickedAt:) until E, desktops added and removed"])
    }

    func testUnmeasuredCentringLeavesTheThumbnailsWhereTheyAre() {
        let (centred, reports) = failSafe { $0.centred(self.bar(height: 146, frames: [self.thumbnailsAt15[0]])) }
        XCTAssertEqual(centred.buttons.map(\.frame), [thumbnailsAt15[0]])
        XCTAssertEqual(reports, ["centred(_:) until B1, the bar at rest, per frame"])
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
        XCTAssertTrue(asked.isFirst("showsThumbnails(_:)"))
        XCTAssertFalse(asked.isFirst("showsThumbnails(_:)"))
        XCTAssertTrue(asked.isFirst("travel(ofBar:)"))
    }

    // MARK: - Each host's

    /// Only the host makes its geometry: nowhere else in the app is the Dock's or WindowManager's made, or a static of
    /// either asked, so every question of the bar's geometry goes to the one the environment hands on.
    func testNothingInTheAppButTheHostMakesAGeometryOrAsksItsStatics() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Spaceman")
        let homes: Set = ["SpacesBarHost.swift", "DockGeometry.swift", "WindowManagerGeometry.swift"]
        let uses = ["DockGeometry", "WindowManagerGeometry"].flatMap { [$0 + "(", $0 + "."] }
        let files = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        var read = 0
        var strays: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            if homes.contains(file.lastPathComponent) { continue }
            read += 1
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (number, line) in lines.enumerated() where uses.contains(where: line.contains) {
                strays.append("\(file.lastPathComponent):\(number + 1)")
            }
        }
        XCTAssertGreaterThan(read, 50, "the app's sources weren't found at \(app.path)")
        XCTAssertEqual(strays, [])
    }

    func testEachHostHasItsOwnGeometryTunedByTheDefaultsGiven() {
        XCTAssertTrue(SpacesBarHost.dock.geometry(tunedBy: defaults) is DockGeometry)
        let windowManager = SpacesBarHost.windowManager.geometry(tunedBy: defaults)
        XCTAssertTrue(windowManager is WindowManagerGeometry)
        defaults.set(60.0, forKey: "missionControlCaptionOffset")
        XCTAssertEqual(windowManager.captionCentres(below: namesAt15, labelHeight: 20).first?.y, 27.5)
    }
}
