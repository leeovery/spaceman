//
//  MissionControlLabelsTests.swift
//  SpacemanTests
//

import AppKit
import CoreText
import XCTest
@testable import Spaceman

/// Frames measured on macOS 26.7 with a 2560x1440 primary display and a 1728x1117 built-in display
/// to its right, its top 904pt below the primary's top. All frames are in AX coordinates.
final class MissionControlLabelsTests: XCTestCase {

    private let primary = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    private let labelHeight = MissionControlLabelOverlay.labelHeight

    private let geometry = DockGeometry()
    /// The Dock's grow, on one timing across and down alike.
    private let dockGrow = BarSource.dock().motion.grow!.timing!

    private func captionCentre(_ frame: CGRect) -> CGPoint {
        geometry.captionCentre(below: frame, labelHeight: labelHeight)
    }
    private let builtIn = CGRect(x: 2560, y: 904, width: 1728, height: 1117)

    // MARK: - Swipe progress

    func testSwipeUpFromClosedSlidesTheBarOn() {
        // Measured: progress -0.489 with the 40pt bar at y = -20.
        XCTAssertEqual(MissionControlSwipeTracker.retraction(start: 1, progress: -0.5), 0.5)
        XCTAssertEqual(MissionControlSwipeTracker.retraction(start: 1, progress: -1.08), 0)
    }

    func testSwipeDownFromOpenSlidesTheBarOff() {
        XCTAssertEqual(MissionControlSwipeTracker.retraction(start: 0, progress: 0.25), 0.25)
        XCTAssertEqual(MissionControlSwipeTracker.retraction(start: 0, progress: 1.08), 1)
    }

    func testSwipesThatMoveNoBarAreClamped() {
        // Swipe down while closed (App Exposé), or up while open.
        XCTAssertEqual(MissionControlSwipeTracker.retraction(start: 1, progress: 0.4), 1)
        XCTAssertEqual(MissionControlSwipeTracker.retraction(start: 0, progress: -0.4), 0)
    }

    func testSwipesFirstMovingTheWayNoBarCanGoMoveNoBar() {
        // Open, swiping up only pushes the windows back; closed, swiping down is App Exposé.
        XCTAssertFalse(MissionControlSwipeTracker.drivesBar(start: 0, progress: -0.05))
        XCTAssertFalse(MissionControlSwipeTracker.drivesBar(start: 1, progress: 0.05))
        XCTAssertTrue(MissionControlSwipeTracker.drivesBar(start: 0, progress: 0.05))
        XCTAssertTrue(MissionControlSwipeTracker.drivesBar(start: 1, progress: -0.05))
    }

    /// A swipe begun with Mission Control open leaves the bar from the fingers down, whichever way it then goes, until
    /// it is seen to close it; one up goes on leaving it to its lift, noted at the event's time, telling the labels.
    func testTheTrackerTellsASwipeUpWithMissionControlOpenFromItsStartToItsLift() {
        let tracker = MissionControlSwipeTracker()
        tracker.currentRetraction = { 0 }
        var told = 0
        tracker.onSwipe = { told += 1 }

        tracker.follow(phase: MissionControlSwipeTracker.phaseBegan, progress: -0.004, at: 10)
        XCTAssertEqual(tracker.state, .leavingBar(liftedAt: nil))
        tracker.follow(phase: MissionControlSwipeTracker.phaseChanged, progress: -0.008, at: 10.01)
        tracker.follow(phase: MissionControlSwipeTracker.phaseChanged, progress: -0.2, at: 10.15)
        XCTAssertEqual(tracker.state, .leavingBar(liftedAt: nil))
        XCTAssertTrue(tracker.isGestureActive)
        XCTAssertEqual(told, 0)

        tracker.follow(phase: MissionControlSwipeTracker.phaseEnded, progress: -0.33, at: 10.2)
        XCTAssertEqual(tracker.state, .leavingBar(liftedAt: 10.2))
        XCTAssertFalse(tracker.isGestureActive)
        XCTAssertEqual(told, 1)
        XCTAssertEqual(tracker.gestureBeganAt, 10)
    }

    /// A swipe down begun with Mission Control open leaves the bar until its first move past the threshold, which
    /// closes it; one let go before that has left the bar, lifted at the event's time.
    func testTheTrackerLeavesTheBarUntilASwipeDownIsSeenToCloseIt() {
        let tracker = MissionControlSwipeTracker()
        tracker.currentRetraction = { 0 }
        tracker.follow(phase: MissionControlSwipeTracker.phaseBegan, progress: 0.002, at: 10)
        tracker.follow(phase: MissionControlSwipeTracker.phaseChanged, progress: 0.008, at: 10.1)
        XCTAssertEqual(tracker.state, .leavingBar(liftedAt: nil))
        tracker.follow(phase: MissionControlSwipeTracker.phaseChanged, progress: 0.021, at: 10.16)
        guard case .swiping(let retraction) = tracker.state else { return XCTFail("\(tracker.state)") }
        XCTAssertEqual(retraction, 0.021, accuracy: 1e-9)

        tracker.settle()
        tracker.follow(phase: MissionControlSwipeTracker.phaseBegan, progress: 0.002, at: 11)
        tracker.follow(phase: MissionControlSwipeTracker.phaseChanged, progress: 0.008, at: 11.1)
        tracker.follow(phase: MissionControlSwipeTracker.phaseEnded, progress: 0.009, at: 11.2)
        XCTAssertEqual(tracker.state, .leavingBar(liftedAt: 11.2))
    }

    /// A swipe up begun with Mission Control closed opens it: it moves the bar and never leaves it.
    func testTheTrackerTakesASwipeUpWithMissionControlClosedForAnOpen() {
        let tracker = MissionControlSwipeTracker()
        tracker.follow(phase: MissionControlSwipeTracker.phaseBegan, progress: -0.004, at: 10)
        tracker.follow(phase: MissionControlSwipeTracker.phaseChanged, progress: -0.021, at: 10.02)
        guard case .swiping(let retraction) = tracker.state else { return XCTFail("\(tracker.state)") }
        XCTAssertEqual(retraction, 0.979, accuracy: 1e-9)
    }

    /// A swipe's events are timed by their own timestamps, the host's absolute time, which the system uptime counts:
    /// not by when the main thread hands them on.
    func testASwipeEventIsTimedByItsOwnTimestamp() throws {
        let sent = mach_absolute_time()
        let now = ProcessInfo.processInfo.systemUptime + 0.02
        let uptime = try XCTUnwrap(MissionControlSwipeTracker.uptime(ofTimestamp: sent, now: now))
        XCTAssertEqual(uptime, now - 0.02, accuracy: 0.005)
    }

    /// An event with no timestamp, as a synthetic one may have, or one not on the uptime's clock, gives no time.
    func testASwipeEventsTimestampNotItsOwnTimeGivesNone() {
        let ticksPerSecond = Double(mach_absolute_time()) / ProcessInfo.processInfo.systemUptime
        let now = ProcessInfo.processInfo.systemUptime
        XCTAssertNil(MissionControlSwipeTracker.uptime(ofTimestamp: 0, now: now))
        XCTAssertNil(MissionControlSwipeTracker.uptime(ofTimestamp: UInt64((now + 0.5) * ticksPerSecond), now: now))
        XCTAssertNil(MissionControlSwipeTracker.uptime(ofTimestamp: UInt64((now - 1.5) * ticksPerSecond), now: now))
    }

    // MARK: - Hand-off from trackpad to Dock

    func testHandOffHoldsTheReleasedPositionAgainstTheSwipe() {
        // Released closing at 0.5; the Dock still reports 0.45.
        XCTAssertEqual(MissionControlLabels.handOff(reportedRetraction: 0.45, released: 0.5, direction: 1), 0.5)
        XCTAssertEqual(MissionControlLabels.handOff(reportedRetraction: 0.6, released: 0.5, direction: 1), 0.6)
        // Released opening at 0.3; the Dock still reports 0.35.
        XCTAssertEqual(MissionControlLabels.handOff(reportedRetraction: 0.35, released: 0.3, direction: -1), 0.3)
        XCTAssertEqual(MissionControlLabels.handOff(reportedRetraction: 0.1, released: 0.3, direction: -1), 0.1)
    }

    func testHandOffWithoutDirectionFollowsTheDock() {
        XCTAssertEqual(MissionControlLabels.handOff(reportedRetraction: 0.2, released: 0.5, direction: 0), 0.2)
    }

    // MARK: - Native look

    private let barColor = (29, 20, 146)
    private let pillColor = (63, 56, 184)
    private let textColor = (245, 245, 252)

    private func cgColor(_ rgb: (Int, Int, Int)) -> CGColor {
        CGColor(srgbRed: CGFloat(rgb.0) / 255, green: CGFloat(rgb.1) / 255, blue: CGFloat(rgb.2) / 255, alpha: 1)
    }

    /// A 2x capture of a 400x40pt bar drawn like macOS 26.7's: "Desktop 1" in the current-space pill
    /// centred at x = 100, "Desktop 2" on the bar at x = 300, both on a baseline 25pt down.
    private func syntheticBar() throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 800, height: 80, bitsPerComponent: 8, bytesPerRow: 800 * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: 2, y: 2)
        context.setFillColor(cgColor(barColor))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 40))
        let baseline: CGFloat = 15  // 25pt down from the top, measured from the bottom
        for (text, centreX, inPill) in [("Desktop 1", CGFloat(100), true), ("Desktop 2", CGFloat(300), false)] {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 14),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(textColor),
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            if inPill {
                let pill = CGRect(x: centreX - ink.width / 2 - 11.5, y: baseline - 7, width: ink.width + 23, height: 24)
                context.setFillColor(cgColor(pillColor))
                context.addPath(CGPath(roundedRect: pill, cornerWidth: 6, cornerHeight: 6, transform: nil))
                context.fillPath()
            }
            context.textPosition = CGPoint(x: centreX - ink.midX, y: baseline)
            CTLineDraw(line, context)
        }
        return try XCTUnwrap(context.makeImage())
    }

    /// `image`'s pixels as sRGB, read from the top-left.
    private func pixels(_ image: CGImage) throws -> [[(Int, Int, Int)]] {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return (0..<image.height).map { y in
            (0..<image.width).map { x in
                let index = (y * image.width + x) * 4
                return (Int(bytes[index]), Int(bytes[index + 1]), Int(bytes[index + 2]))
            }
        }
    }

    private func assertColor(_ actual: (Int, Int, Int), _ expected: (Int, Int, Int), file: StaticString = #filePath,
                             line: UInt = #line) {
        let close = abs(actual.0 - expected.0) <= 3 && abs(actual.1 - expected.1) <= 3
            && abs(actual.2 - expected.2) <= 3
        XCTAssertTrue(close, "\(actual) is not \(expected)", file: file, line: line)
    }

    private var syntheticCaptions: [CaptionToMatch] {
        [
            CaptionToMatch(key: "current", centre: CGPoint(x: 100, y: 20),
                           barTop: 0, barBottom: 40, maxWidth: 96, covers: "Desktop 1",
                           name: "Personal"),
            CaptionToMatch(key: "other", centre: CGPoint(x: 300, y: 20),
                           barTop: 0, barBottom: 40, maxWidth: 96, covers: "Desktop 2",
                           name: "Fabric"),
            CaptionToMatch(key: "empty", centre: CGPoint(x: 200, y: 20),
                           barTop: 0, barBottom: 40, maxWidth: 96, covers: "Desktop 3",
                           name: "Nothing here"),
        ]
    }

    private func matchSyntheticBar() throws -> [String: NativeCaptionLook] {
        MissionControlCaptionLook.matches(
            in: try syntheticBar(), origin: .zero, scale: 2, captions: syntheticCaptions).looks
    }

    func testTheCurrentSpaceGetsAPillOverTheNativeOne() throws {
        let looks = try matchSyntheticBar()
        XCTAssertEqual(looks["current"]?.wasCurrent, true)
        let look = try XCTUnwrap(looks["current"]?.current)
        // The native pill, 24pt tall from 8pt down, in an image a pixel larger all round.
        XCTAssertEqual(look.frame.minY, -12.5, accuracy: 0.01)
        XCTAssertEqual(look.top, 7.5, accuracy: 0.01)
        XCTAssertEqual(look.frame.height, 25, accuracy: 0.01)
        // As wide as the native pill, though "Personal" is shorter than "Desktop 1".
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: "Desktop 1", attributes: [.font: NSFont.systemFont(ofSize: 14)]))
        let nativePill = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).width + 23
        XCTAssertGreaterThanOrEqual(look.frame.width, nativePill)
        XCTAssertLessThanOrEqual(look.frame.width, nativePill + 2.5)
        let image = try pixels(look.image)
        // Inside the pill, left of the name: the pill's colour.
        assertColor(image[25][8], pillColor)
        // The corner outside the pill's rounding stays clear, so the bar shows through.
        XCTAssertEqual(image[0][0].0, 0)
    }

    func testOtherSpacesGetThePatchOfBarBehindTheirCaption() throws {
        let look = try XCTUnwrap(try matchSyntheticBar()["other"]?.plain)
        // As large as the bar's pill, 24pt from 8pt down, and a pixel more all round, so it hides the
        // pill too if Mission Control moves it here before Spaceman follows.
        XCTAssertEqual(look.frame.minY, -12.5, accuracy: 0.01)
        XCTAssertEqual(look.top, 7.5, accuracy: 0.01)
        XCTAssertEqual(look.frame.height, 25, accuracy: 0.01)
        let inPill = try XCTUnwrap(try matchSyntheticBar()["other"]?.current)
        XCTAssertGreaterThanOrEqual(look.frame.width, inPill.frame.width - 0.5)
        let image = try pixels(look.image)
        // Where the native "D" was, left of the shorter name: bar, with the native text erased.
        assertColor(image[30][1], barColor)
        assertColor(image[30][12], barColor)
        // The name is drawn in the native text's colour.
        let brightest = image.joined().max { $0.0 + $0.1 + $0.2 < $1.0 + $1.1 + $1.2 }
        assertColor(try XCTUnwrap(brightest), textColor)
    }

    /// On the built-in display the captions sit well below where the Dock's thumbnails put them, and
    /// hover-expanded thumbnails sit just above them: the caption is the lowest text in the bar.
    /// Switching spaces with Mission Control open moves the pill: every caption can be drawn either way.
    func testEveryCaptionCanBeDrawnPlainOrInThePill() throws {
        let looks = try matchSyntheticBar()
        // "Desktop 2" in the pill: the current space's pill colour, as tall as the native pill.
        let inPill = try XCTUnwrap(looks["other"]?.current)
        XCTAssertEqual(inPill.top, 7.5, accuracy: 0.01)
        XCTAssertEqual(inPill.frame.height, 25, accuracy: 0.01)
        assertColor(try pixels(inPill.image)[25][8], pillColor)
        // "Desktop 1" plain: bar, read from beside the pill it was captured in.
        let plain = try XCTUnwrap(looks["current"]?.plain)
        XCTAssertEqual(plain.top, 7.5, accuracy: 0.01)
        let image = try pixels(plain.image)
        assertColor(image[2][1], barColor)
        assertColor(image[45][1], barColor)
    }

    func testTheCaptionIsTheLowestTextAboveTheBarsBottom() throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 800, height: 120, bitsPerComponent: 8, bytesPerRow: 800 * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: 2, y: 2)
        context.setFillColor(cgColor(barColor))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 60))
        // A bright thumbnail's bottom edge, 10 to 20pt down, above the caption.
        context.setFillColor(cgColor(textColor))
        context.fill(CGRect(x: 250, y: 40, width: 100, height: 10))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(textColor),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Desktop 2", attributes: attributes))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: 300 - ink.midX, y: 10)  // baseline 50pt down
        CTLineDraw(line, context)
        let image = try XCTUnwrap(context.makeImage())

        // The Dock's thumbnails put the caption's centre 25pt down; it is 45pt down.
        let looks = MissionControlCaptionLook.matches(in: image, origin: .zero, scale: 2, captions: [
            CaptionToMatch(key: "other", centre: CGPoint(x: 300, y: 25), barTop: 0, barBottom: 58,
                           maxWidth: 96, covers: "Desktop 2", name: "Fabric"),
        ]).looks
        let look = try XCTUnwrap(looks["other"]?.plain)
        XCTAssertEqual(look.top, 33, accuracy: 0.01)
        XCTAssertEqual(look.frame.height, 24, accuracy: 0.01)
    }

    func testLinesTooThinForTextAreNotTakenForTheCaption() throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 800, height: 120, bitsPerComponent: 8, bytesPerRow: 800 * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: 2, y: 2)
        context.setFillColor(cgColor(barColor))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 60))
        // The bar's lit bottom edge: one pixel, 56pt down, below the caption.
        context.setFillColor(cgColor(textColor))
        context.fill(CGRect(x: 0, y: 3.5, width: 400, height: 0.5))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(textColor),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Desktop 2", attributes: attributes))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: 300 - ink.midX, y: 10)  // baseline 50pt down
        CTLineDraw(line, context)
        let image = try XCTUnwrap(context.makeImage())

        let looks = MissionControlCaptionLook.matches(in: image, origin: .zero, scale: 2, captions: [
            CaptionToMatch(key: "edge", centre: CGPoint(x: 300, y: 45), barTop: 0, barBottom: 58,
                           maxWidth: 96, covers: "Desktop 2", name: "Fabric"),
        ]).looks
        let look = try XCTUnwrap(looks["edge"]?.plain)
        XCTAssertEqual(look.top, 33, accuracy: 0.01)
        XCTAssertEqual(look.frame.height, 24, accuracy: 0.01)
    }

    /// A 2x capture of a 400x80pt bar with a bright sliver 7pt tall, 62 to 69pt down, as a capture taken while
    /// magnified thumbnails resize can find where a caption should be; and, with `text`, "Desktop 2" above it
    /// on a baseline 50pt down.
    private func barWithSliver(text: Bool) throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 800, height: 160, bitsPerComponent: 8, bytesPerRow: 800 * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: 2, y: 2)
        context.setFillColor(cgColor(barColor))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 80))
        context.setFillColor(cgColor(textColor))
        context.fill(CGRect(x: 270, y: 11, width: 60, height: 7))
        if text {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 14),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(textColor),
            ]
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(string: "Desktop 2", attributes: attributes))
            let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            context.textPosition = CGPoint(x: 300 - ink.midX, y: 30)
            CTLineDraw(line, context)
        }
        return try XCTUnwrap(context.makeImage())
    }

    private let sliverCaption = CaptionToMatch(
        key: "sliver", centre: CGPoint(x: 300, y: 45), barTop: 0, barBottom: 78, maxWidth: 96, covers: "Desktop 2",
        name: "Fabric")

    func testASliverShorterThanTheCaptionsTextCouldBeIsNoLook() throws {
        let matches = MissionControlCaptionLook.matches(
            in: try barWithSliver(text: false), origin: .zero, scale: 2, captions: [sliverCaption])
        XCTAssertNil(matches.looks["sliver"])
        XCTAssertTrue(try XCTUnwrap(matches.misses["sliver"]).hasPrefix("no text"))
    }

    /// A caption macOS truncates can lose the descenders its full title has.
    func testACaptionWithoutItsDescendersIsStillMatched() throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 800, height: 120, bitsPerComponent: 8, bytesPerRow: 800 * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: 2, y: 2)
        context.setFillColor(cgColor(barColor))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 60))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(textColor),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Desktop 2", attributes: attributes))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: 300 - ink.midX, y: 10)  // baseline 50pt down
        CTLineDraw(line, context)
        context.setFillColor(cgColor(barColor))
        context.fill(CGRect(x: 200, y: 0, width: 200, height: 10))
        let image = try XCTUnwrap(context.makeImage())
        let looks = MissionControlCaptionLook.matches(in: image, origin: .zero, scale: 2, captions: [
            CaptionToMatch(key: "cut", centre: CGPoint(x: 300, y: 45), barTop: 0, barBottom: 58, maxWidth: 96,
                           covers: "Desktop 2", name: "Fabric"),
        ]).looks
        XCTAssertNotNil(looks["cut"])
    }

    func testASliverBelowTheCaptionIsPassedOver() throws {
        let looks = MissionControlCaptionLook.matches(
            in: try barWithSliver(text: true), origin: .zero, scale: 2, captions: [sliverCaption]).looks
        let look = try XCTUnwrap(looks["sliver"]?.plain)
        XCTAssertEqual(look.top, 33, accuracy: 0.01)
        XCTAssertEqual(look.frame.height, 24, accuracy: 0.01)
    }

    func testCaptionsWithNoTextAreNotMatched() throws {
        XCTAssertNil(try matchSyntheticBar()["empty"])
    }

    func testAMissedCaptionSaysWhyAndAMatchedOneHasNoMiss() throws {
        let matches = MissionControlCaptionLook.matches(
            in: try syntheticBar(), origin: .zero, scale: 2, captions: syntheticCaptions)
        XCTAssertEqual(Set(matches.looks.keys), ["current", "other"])
        XCTAssertEqual(Array(matches.misses.keys), ["empty"])
        XCTAssertEqual(matches.misses["empty"], "contrast 0, not over 40")
    }

    // MARK: - Capture agreement

    /// A look whose caption image sits `top` points below the bar's top.
    private func look(top: CGFloat) throws -> NativeCaptionLook {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let variant = NativeCaptionLook.Variant(
            frame: CGRect(x: -43, y: top - 20, width: 86, height: 25), top: top, image: image, baseline: 17.5)
        return NativeCaptionLook(plain: variant, current: variant, wasCurrent: false, summary: "")
    }

    func testACaptionsFirstCaptureIsUsedAtOnce() throws {
        let settled = NativeCaptionLook.settle(captured: try look(top: 7.5), held: nil, waiting: nil)
        XCTAssertEqual(settled.use?.plain?.top, 7.5)
        XCTAssertNil(settled.waiting)
    }

    func testACaptureAgreeingWithTheLookInUseReplacesIt() throws {
        let settled = NativeCaptionLook.settle(
            captured: try look(top: 8), held: try look(top: 7.5), waiting: try look(top: -1.5))
        XCTAssertEqual(settled.use?.plain?.top, 8)
        XCTAssertNil(settled.waiting)
    }

    /// One capture, taken as the bar began sliding up, put the captions 9pt high.
    func testACaptureMovingACaptionWaitsForASecondToAgree() throws {
        let held = try look(top: 7.5)
        let first = NativeCaptionLook.settle(captured: try look(top: -1.5), held: held, waiting: nil)
        XCTAssertNil(first.use)
        XCTAssertEqual(first.waiting?.plain?.top, -1.5)
        let second = NativeCaptionLook.settle(captured: try look(top: -1.25), held: held, waiting: first.waiting)
        XCTAssertEqual(second.use?.plain?.top, -1.25)
        XCTAssertNil(second.waiting)
    }

    func testCapturesThatAgreeWithNothingKeepWaiting() throws {
        let settled = NativeCaptionLook.settle(
            captured: try look(top: 3), held: try look(top: 7.5), waiting: try look(top: -1.5))
        XCTAssertNil(settled.use)
        XCTAssertEqual(settled.waiting?.plain?.top, 3)
    }

    // MARK: - Caption looks

    private func caption(_ number: Int, _ name: String) -> Caption {
        Caption(
            centre: CGPoint(x: CGFloat(number) * 200, y: 30), maxWidth: 180, index: number - 1,
            covers: "Desktop \(number)", name: name, colorHex: nil, spaceID: "\(number)")
    }

    /// A bar on `screen`, `retraction` of its height above its place at rest.
    private func bar(_ screen: CGRect, height: CGFloat = 40, retraction: CGFloat = 0, _ captions: [Caption])
        -> BarLayout {
        let lift = retraction * height
        return BarLayout(
            bar: nil, firstButton: nil,
            frame: CGRect(x: screen.minX, y: screen.minY - lift, width: screen.width, height: height),
            firstButtonX: nil, screen: screen, displayID: 1,
            captions: captions.map { caption in
                var lifted = caption
                lifted.centre.y -= lift
                return lifted
            })
    }

    private var mail: Caption { caption(1, "Mail") }
    private var code: Caption { caption(2, "Code") }
    private var mainBar: BarLayout { bar(primary, [mail, code]) }
    private var builtInBar: BarLayout { bar(builtIn, height: 72, [caption(1, "Notes")]) }
    private var primaryKey: String { CaptionLooks.screenKey(primary) }
    private var builtInKey: String { CaptionLooks.screenKey(builtIn) }

    private func found(_ captions: [Caption], on bar: BarLayout) throws -> [String: NativeCaptionLook] {
        var found: [String: NativeCaptionLook] = [:]
        for caption in captions { found[CaptionLooks.keys(bar: bar, caption: caption).exact] = try look(top: 7.5) }
        return found
    }

    func testAKeptCaptureIsFoundEveryWayALabelLooksForIt() throws {
        var looks = CaptionLooks()
        let capture = looks.capture(of: [mainBar], attempt: 1)
        let result = CaptionLooks.Result(found: try found([mail, code], on: mainBar))
        XCTAssertEqual(looks.finish(capture, result, movedOn: []), .kept)
        XCTAssertEqual(looks.look(for: mail, on: bar(primary, retraction: 0.5, [mail]))?.exact, true)
        let moved = try XCTUnwrap(looks.look(for: caption(3, "Mail"), on: mainBar))
        XCTAssertFalse(moved.exact)
    }

    /// A names-row look drawn over a thumbnail's caption showed larger text on a darker plate.
    func testALookCapturedWithTheBarAtAnotherHeightIsNeverUsed() throws {
        var looks = CaptionLooks()
        _ = looks.finish(looks.capture(of: [mainBar], attempt: 1),
                         CaptionLooks.Result(found: try found([mail, code], on: mainBar)), movedOn: [])
        let expanded = bar(primary, height: 146, [mail, caption(3, "Mail")])
        XCTAssertNil(looks.look(for: mail, on: expanded))
        XCTAssertNil(looks.look(for: caption(3, "Mail"), on: expanded))
        XCTAssertTrue(looks.lookMayArrive(for: mail, on: expanded))
    }

    func testAKeptCaptureRecordsTheBackgroundItWasCapturedOver() throws {
        var looks = CaptionLooks()
        let capture = looks.capture(of: [mainBar], attempt: 1)
        let result = CaptionLooks.Result(
            found: try found([mail, code], on: mainBar), backgrounds: [primaryKey: "hills"])
        _ = looks.finish(capture, result, movedOn: [])
        XCTAssertEqual(looks.backgrounds, [primaryKey: "hills"])
    }

    func testACaptureTheBarsMovedUnderTakesNothing() throws {
        var looks = CaptionLooks()
        let capture = looks.capture(of: [mainBar], attempt: 1)
        let result = CaptionLooks.Result(found: try found([mail], on: mainBar), backgrounds: [primaryKey: "hills"])
        XCTAssertEqual(looks.finish(capture, result, movedOn: [primaryKey]), .moved)
        XCTAssertEqual(looks.backgrounds, [:])
        XCTAssertNil(looks.look(for: mail, on: mainBar))
        XCTAssertTrue(looks.lookMayArrive(for: code, on: mainBar))
    }

    /// The bar of names is shot moments before the pointer enters it and the Dock grows it: the bars move while the
    /// capture goes on to the next screen. Every names-row capture of the run filmed came to nothing that way, so
    /// none was ever kept on disk, and the first session after a launch showed macOS's captions.
    func testOnlyScreensShotAfterTheBarsBeganToMoveAreCaughtMoving() {
        let result = CaptionLooks.Result(taken: [primaryKey: 10.0, builtInKey: 10.2])
        XCTAssertEqual(CaptionLooks.screensShotMoving(result, movedAt: 10.1), [builtInKey])
        XCTAssertEqual(CaptionLooks.screensShotMoving(result, movedAt: 9.9), [primaryKey, builtInKey])
        XCTAssertEqual(CaptionLooks.screensShotMoving(result, movedAt: nil), [])
    }

    func testAScreenShotBeforeTheBarsMovedIsKeptAndTheOtherAskedAboutAgain() throws {
        var looks = CaptionLooks()
        let capture = looks.capture(of: [mainBar, builtInBar], attempt: 1)
        var found = try found([mail, code], on: mainBar)
        found.merge(try self.found([caption(1, "Notes")], on: builtInBar)) { $1 }
        let result = CaptionLooks.Result(found: found, backgrounds: [primaryKey: "hills", builtInKey: "sea"])
        XCTAssertEqual(looks.finish(capture, result, movedOn: [builtInKey]), .retry)
        XCTAssertNotNil(looks.look(for: mail, on: mainBar))
        XCTAssertNil(looks.look(for: caption(1, "Notes"), on: builtInBar))
        XCTAssertTrue(looks.lookMayArrive(for: caption(1, "Notes"), on: builtInBar))
        XCTAssertEqual(looks.backgrounds, [primaryKey: "hills"])
        XCTAssertNotNil(looks.screenLooks(primaryKey))
        XCTAssertNil(looks.screenLooks(builtInKey))
        var again = CaptionLooks()
        XCTAssertEqual(again.finish(again.capture(of: [mainBar, builtInBar], attempt: 1), result,
                                    movedOn: [primaryKey, builtInKey]), .moved)
    }

    func testTheLastAttemptTheBarsMovedUnderSpendsEveryCaption() {
        var looks = CaptionLooks()
        let capture = looks.capture(of: [mainBar], attempt: CaptionLooks.attemptLimit)
        _ = looks.finish(capture, CaptionLooks.Result(), movedOn: [primaryKey])
        XCTAssertFalse(looks.lookMayArrive(for: mail, on: mainBar))
        XCTAssertFalse(looks.lookMayArrive(for: code, on: mainBar))
    }

    /// The draw looks a caption up on the bar as it is, perhaps still sliding in; the capture asked
    /// about it on the bar at rest. A capture of the bar at one height says nothing of it at another.
    func testACaptionACaptureFoundNoLookForIsSpentWhereverTheBarIsAtThatHeight() throws {
        var looks = CaptionLooks()
        let capture = looks.capture(of: [bar(primary, retraction: 0.2, [mail, code])], attempt: 1)
        XCTAssertEqual(looks.finish(capture, CaptionLooks.Result(found: try found([mail], on: mainBar)), movedOn: []),
                       .kept)
        XCTAssertFalse(looks.lookMayArrive(for: code, on: bar(primary, retraction: 0.7, [mail, code])))
        XCTAssertTrue(looks.lookMayArrive(for: code, on: bar(primary, height: 146, [mail, code])))
        XCTAssertTrue(looks.lookMayArrive(for: caption(3, "Docs"), on: mainBar))
    }

    /// A capture taken as the bar began to slide away put the captions 9pt high.
    func testACaptureMovingACaptionKeepsTheLookInUseUntilAnotherAgrees() throws {
        var looks = CaptionLooks()
        _ = looks.finish(looks.capture(of: [mainBar], attempt: 1),
                         CaptionLooks.Result(found: try found([mail, code], on: mainBar)), movedOn: [])
        let mailKey = CaptionLooks.keys(bar: mainBar, caption: mail).exact
        let moved = CaptionLooks.Result(found: [mailKey: try look(top: -1.5)])
        XCTAssertEqual(looks.finish(looks.capture(of: [bar(primary, [mail])], attempt: 2), moved, movedOn: []),
                       .retry)
        XCTAssertEqual(looks.look(for: mail, on: mainBar)?.look.plain?.top, 7.5)
        XCTAssertEqual(looks.look(for: caption(3, "Mail"), on: mainBar)?.look.plain?.top, 7.5)
        let agreeing = CaptionLooks.Result(found: [mailKey: try look(top: -1.25)])
        XCTAssertEqual(looks.finish(looks.capture(of: [bar(primary, [mail])], attempt: 3), agreeing, movedOn: []),
                       .kept)
        XCTAssertEqual(looks.look(for: mail, on: mainBar)?.look.plain?.top, -1.25)
    }

    func testAScreenACaptureFailedOnIsAskedAboutAgain() throws {
        var looks = CaptionLooks()
        let capture = looks.capture(of: [mainBar, builtInBar], attempt: 1)
        let result = CaptionLooks.Result(
            found: try found([mail, code], on: mainBar), failed: [builtInKey],
            backgrounds: [primaryKey: "hills", builtInKey: "sea"])
        XCTAssertEqual(looks.finish(capture, result, movedOn: []), .retry)
        XCTAssertTrue(looks.lookMayArrive(for: caption(1, "Notes"), on: builtInBar))
        XCTAssertEqual(looks.backgrounds, [primaryKey: "hills"])
    }

    func testAScreenTheLastAttemptFailedOnIsSpent() {
        var looks = CaptionLooks()
        let capture = looks.capture(of: [builtInBar], attempt: CaptionLooks.attemptLimit)
        XCTAssertEqual(looks.finish(capture, CaptionLooks.Result(failed: [builtInKey]), movedOn: []), .kept)
        XCTAssertFalse(looks.lookMayArrive(for: caption(1, "Notes"), on: builtInBar))
    }

    func testACaptureFromAnEarlierSessionIsIgnored() throws {
        var looks = CaptionLooks()
        let capture = looks.capture(of: [mainBar], attempt: CaptionLooks.attemptLimit)
        looks.beginSession()
        let result = CaptionLooks.Result(found: try found([mail], on: mainBar), backgrounds: [primaryKey: "hills"])
        XCTAssertEqual(looks.finish(capture, result, movedOn: []), .stale)
        XCTAssertNil(looks.look(for: mail, on: mainBar))
        XCTAssertTrue(looks.lookMayArrive(for: code, on: mainBar))
        XCTAssertEqual(looks.backgrounds, [:])
    }

    func testANewSessionWaitsForLooksAgain() {
        var looks = CaptionLooks()
        _ = looks.finish(looks.capture(of: [mainBar], attempt: 1), CaptionLooks.Result(), movedOn: [])
        XCTAssertFalse(looks.lookMayArrive(for: mail, on: mainBar))
        looks.beginSession()
        XCTAssertTrue(looks.lookMayArrive(for: mail, on: mainBar))
    }

    func testACaptionWaitsForItsLookOnlySoLongAtRest() {
        var looks = CaptionLooks()
        looks.noteBars(resting: true, at: 5)
        XCTAssertTrue(looks.lookMayArrive(for: mail, on: mainBar))
        looks.noteBars(resting: true, at: 6.25)
        XCTAssertTrue(looks.lookMayArrive(for: mail, on: mainBar))
        XCTAssertTrue(looks.lookMayArrive(for: code, on: mainBar))
        looks.noteBars(resting: true, at: 5 + CaptionLooks.lookWait)
        XCTAssertFalse(looks.lookMayArrive(for: mail, on: mainBar))
        XCTAssertTrue(looks.lookMayArrive(for: code, on: mainBar))
    }

    /// A swipe held part way, or Mission Control closing, moves the captions: the fallback must not
    /// switch in over them as they go.
    func testACaptionWaitsForItsLookOnlyWhileTheBarsRest() {
        var looks = CaptionLooks()
        looks.noteBars(resting: true, at: 0)
        looks.noteBars(resting: true, at: 1)
        XCTAssertTrue(looks.lookMayArrive(for: mail, on: mainBar))
        looks.noteBars(resting: false, at: 1.1)
        looks.noteBars(resting: false, at: 9)
        XCTAssertTrue(looks.lookMayArrive(for: mail, on: mainBar))
        looks.noteBars(resting: true, at: 10)
        looks.noteBars(resting: true, at: 11.25)
        XCTAssertTrue(looks.lookMayArrive(for: mail, on: mainBar))
        looks.noteBars(resting: true, at: 11.5)
        XCTAssertFalse(looks.lookMayArrive(for: mail, on: mainBar))
    }

    // MARK: - Looks over another background

    private let captured = ["0.0,0.0": "A|2560.0x1440.0@2.0|NSAppearanceNameDarkAqua|false|hills.heic|",
                            "2560.0,904.0": "B|1728.0x1117.0@2.0|NSAppearanceNameDarkAqua|false|sea.heic|"]

    func testTheSameBackgroundsKeepEveryScreensLooks() {
        XCTAssertEqual(CaptionLooks.staleScreens(captured: captured, current: captured), [])
    }

    func testAChangedBackgroundMakesOnlyThatScreensLooksStale() {
        var current = captured
        current["2560.0,904.0"] = "B|1728.0x1117.0@2.0|NSAppearanceNameDarkAqua|false|desert.heic|"
        XCTAssertEqual(CaptionLooks.staleScreens(captured: captured, current: current), ["2560.0,904.0"])
    }

    func testADisconnectedScreenKeepsItsLooks() {
        let current = ["0.0,0.0": captured["0.0,0.0"] ?? ""]
        XCTAssertEqual(CaptionLooks.staleScreens(captured: captured, current: current), [])
    }

    func testDroppingAScreensLooksKeepsTheOtherScreens() {
        let mainKeys = CaptionLooks.keys(bar: mainBar, caption: mail)
        let builtInKeys = CaptionLooks.keys(bar: builtInBar, caption: caption(1, "Notes"))
        let entries = [mainKeys.exact: 1, mainKeys.name: 2, builtInKeys.exact: 3, builtInKeys.name: 4]
        XCTAssertEqual(Set(CaptionLooks.dropping(entries, on: [builtInKeys.screen]).values), [1, 2])
    }

    func testLooksCapturedOverAnotherBackgroundAreDropped() throws {
        var looks = CaptionLooks()
        let capture = looks.capture(of: [mainBar, builtInBar], attempt: 1)
        let result = CaptionLooks.Result(
            found: try found([mail, code], on: mainBar)
                .merging(try found([caption(1, "Notes")], on: builtInBar)) { $1 },
            backgrounds: [primaryKey: "hills", builtInKey: "sea"])
        _ = looks.finish(capture, result, movedOn: [])
        looks.beginSession()
        let current = [primaryKey: "hills", builtInKey: "desert"]
        XCTAssertEqual(looks.dropLooks(capturedOver: current), 1)
        XCTAssertNotNil(looks.look(for: mail, on: mainBar))
        XCTAssertNil(looks.look(for: caption(1, "Notes"), on: builtInBar))
        XCTAssertEqual(looks.backgrounds, [primaryKey: "hills"])
    }

    /// A pattern wallpaper's fill colour describes itself with its address, different each time it is read.
    func testAFillColourIsDescribedTheSameEachTime() {
        let first = CaptionLooks.describe(NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        XCTAssertEqual(first, CaptionLooks.describe(NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1)))
        XCTAssertEqual(first, "0.200 0.400 0.600 1.000")
    }

    // MARK: - Dock motion

    /// Each motion runs from 0 to 1 without turning back on the way, though some overshoot a little
    /// and settle back, as the Dock's do.
    func testTimedMotionsRunFromStartToEnd() {
        for timing in [DockMotion.open, DockMotion.close, DockMotion.closeExpanded, DockMotion.clickClose,
                       DockMotion.reverse] {
            XCTAssertEqual(timing.progress(at: 10, from: 10), 0)
            XCTAssertEqual(timing.progress(at: timing.end(from: 10) + 0.001, from: 10), 1)
            var last: CGFloat = 0
            for step in 0...100 {
                let progress = timing.progress(at: 10 + timing.end(from: 0) * Double(step) / 100, from: 10)
                if last < 1 {
                    XCTAssertGreaterThanOrEqual(progress, last - 0.001, "\(timing) goes back at step \(step)")
                }
                XCTAssertLessThan(progress, 1.02, "\(timing) overshoots at step \(step)")
                last = progress
            }
        }
    }

    /// Closed by a click on a window, macOS's bar of thumbnails was gone 10 frames before the labels, replayed as a
    /// keyboard close from the Dock's late report. Its captions' rise, filmed in two such closes, in points of the
    /// 146pt bar, by milliseconds after the click: the labels rise with it from the click.
    func testABarOfThumbnailsClosedByAClickRisesAsFilmedFromTheClick() {
        let filmed: [(ms: Double, rise: CGFloat)] = [
            (95, 16), (145, 57), (178, 105), (195, 130), (77, 12), (127, 49), (160, 82), (194, 125), (227, 135),
        ]
        for (ms, rise) in filmed {
            let risen = 146 * DockMotion.clickClose.progress(at: ms / 1000, from: 0)
            XCTAssertEqual(risen, rise, accuracy: 5, "at \(ms)ms")
        }
        // Still in place 27ms after the click; past the screen's top, the captions gone, by 260ms.
        XCTAssertEqual(DockMotion.clickClose.progress(at: 0.027, from: 0), 0)
        XCTAssertGreaterThan(146 * DockMotion.clickClose.progress(at: 0.26, from: 0), 139)
    }

    /// A click on a window or the desktop closes Mission Control; on a bar it doesn't, and a bar of names closes as
    /// the Dock reports it.
    func testAClickOffTheBarsClosesABarOfThumbnailsFromTheClick() {
        let thumbnails = thumbnailBar(), names = thumbnailBar(height: 40)
        let window = CGPoint(x: 1259, y: 623)
        XCTAssertTrue(MissionControlLabels.closesThumbnails(clickedAt: window, bars: [thumbnails], geometry: geometry))
        XCTAssertFalse(MissionControlLabels.closesThumbnails(
            clickedAt: CGPoint(x: 600, y: 140), bars: [thumbnails], geometry: geometry))
        XCTAssertFalse(MissionControlLabels.closesThumbnails(clickedAt: window, bars: [names], geometry: geometry))
        XCTAssertFalse(MissionControlLabels.closesThumbnails(clickedAt: window, bars: [], geometry: geometry))
    }

    /// As Mission Control closes, macOS brings the menu bar back over its captions: the label windows sit just above
    /// the Dock's windows over the bar, below the menu bar's, so it covers them too.
    func testTheLabelWindowsSitAboveTheDocksWindowsAndBelowTheMenuBar() {
        let area = CGRect(x: 0, y: 0, width: 2560, height: 400)
        func window(_ layer: Int, _ pid: pid_t, _ bounds: CGRect, owner: String = "App") -> ListedWindow {
            ListedWindow(layer: layer, owner: owner, pid: pid, bounds: bounds, name: nil)
        }
        let dock: pid_t = 50
        let bar = window(20, dock, CGRect(x: 0, y: 0, width: 2560, height: 146), owner: "Dock")
        let wallpaper = window(-2147483624, dock, CGRect(x: 0, y: 0, width: 2560, height: 1440), owner: "Dock")
        let dockAtBottom = window(30, dock, CGRect(x: 0, y: 1360, width: 2560, height: 80), owner: "Dock")
        let menuBar = window(24, 70, CGRect(x: 0, y: 0, width: 2560, height: 33), owner: "Window Server")
        let status = window(25, 80, CGRect(x: 2400, y: 0, width: 40, height: 33))
        let labels = window(MissionControlLabelOverlay.defaultLevel, 60, area, owner: "Spaceman")
        let app = window(0, 90, CGRect(x: 300, y: 200, width: 900, height: 700))
        func level(_ windows: [ListedWindow]?) -> Int {
            MissionControlLabelOverlay.level(windows: windows, over: [area], pid: dock).level
        }
        XCTAssertEqual(level([labels, status, menuBar, bar, app, wallpaper, dockAtBottom]), 21)
        // With the menu bar hidden while Mission Control is open, below the main menu's level.
        XCTAssertEqual(level([labels, bar, wallpaper]), 21)
        XCTAssertEqual(level([window(22, 70, CGRect(x: 0, y: 0, width: 2560, height: 33)), bar]), 21)
        // No room between them, no Dock window over the bar, or no list: over everything, as before.
        let defaultLevel = MissionControlLabelOverlay.defaultLevel
        XCTAssertEqual(level([window(23, dock, bar.bounds), menuBar]), defaultLevel)
        XCTAssertEqual(level([window(23, dock, bar.bounds)]), defaultLevel)
        XCTAssertEqual(level([window(1000, dock, bar.bounds), menuBar]), defaultLevel)
        XCTAssertEqual(level([menuBar, app, dockAtBottom]), defaultLevel)
        XCTAssertEqual(level(nil), defaultLevel)
        // Each window off the normal layer, and a count of the rest.
        XCTAssertEqual(MissionControlLabelOverlay.describe([menuBar, bar, app, dockAtBottom], over: [area]),
                       "24 Window Server 0,0,2560,33; 20 Dock 0,0,2560,146; +1 at layer 0")
    }

    // MARK: - Labels never fade

    /// A screen off every display, so the overlay's windows show nothing while they are tested.
    private let offscreen = CGRect(x: -20000, y: -20000, width: 600, height: 300)

    /// A label in its space's colour on the off-screen screen.
    private var boxLabel: MissionControlLabel {
        var label = MissionControlLabel(
            name: "Mail", covers: "Desktop 1", maxWidth: 120, colorHex: "E5484D",
            centre: CGPoint(x: offscreen.minX + 100, y: offscreen.minY + 20), screen: offscreen, look: nil)
        label.travel = 44
        return label
    }

    /// Every layer the labels are drawn with takes no implicit action, for any change Core Animation would otherwise
    /// animate: a label is added, shown and hidden, moved and given new contents in one frame, never faded in.
    func testNoLayerTheLabelsAreDrawnWithTakesAnImplicitAction() {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        overlay.render([boxLabel], retraction: 0, slide: nil, redrawing: false, held: [])
        overlay.render([], retraction: 0, slide: nil, redrawing: false, held: [])
        overlay.render([boxLabel, boxLabel], retraction: 0.5, slide: nil, redrawing: true, held: [])

        func tree(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(tree) }
        let layers = overlay.rootLayers.flatMap(tree)
        XCTAssertGreaterThanOrEqual(layers.count, 6)
        let keys = [kCAOnOrderIn, kCAOnOrderOut, kCATransition, "hidden", "opacity", "contents", "position",
                    "bounds", "backgroundColor", "sublayers", "string", "foregroundColor", "contentsRect"]
        for layer in layers {
            for key in keys {
                XCTAssertNil(layer.action(forKey: key), "\(type(of: layer)) takes an action for \(key)")
            }
        }
    }

    /// The current desktop's label, raised, is drawn above its neighbours, so no neighbour's plate cuts its pill; once
    /// another desktop is current, that one is.
    func testTheCurrentDesktopsLabelIsDrawnAboveItsNeighbours() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        let labels = { (raised: String) in
            ["1", "2", "3"].map { key -> MissionControlLabel in
                var label = self.boxLabel
                label.key = key
                label.raised = key == raised
                return label
            }
        }
        // Each label's layer, in the labels' order, on the layer that slides them.
        func heights() throws -> [CGFloat] {
            try XCTUnwrap(overlay.rootLayers.first?.sublayers?.first?.sublayers).map(\.zPosition)
        }

        overlay.render(labels("2"), retraction: 0, slide: nil, redrawing: false, held: [])
        XCTAssertEqual(try heights(), [0, 1, 0])
        overlay.render(labels("3"), retraction: 0, slide: nil, redrawing: false, held: [])
        XCTAssertEqual(try heights(), [0, 0, 1])
    }

    /// Asked to, the windows are redrawn every frame though nothing in them moves: the corner layer changes shade each
    /// frame. Not asked, with nothing running, it is left as it was.
    func testTheWindowsAreNudgedEveryFrameOnlyWhenAsked() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        overlay.render([boxLabel], retraction: 0, slide: nil, redrawing: false, held: [])
        let corner = try XCTUnwrap(overlay.rootLayers.first?.sublayers?.last)
        func shade() -> CGFloat? { corner.backgroundColor?.alpha }
        let still = shade()
        overlay.render([boxLabel], retraction: 0, slide: nil, redrawing: false, held: [])
        XCTAssertEqual(shade(), still, "nothing running, not asked")

        overlay.nudgesEveryFrame = true
        var shades: [CGFloat?] = []
        for _ in 0..<3 {
            overlay.render([boxLabel], retraction: 0, slide: nil, redrawing: false, held: [])
            shades.append(shade())
        }
        XCTAssertNotEqual(shades[0], still)
        XCTAssertNotEqual(shades[1], shades[0])
        XCTAssertNotEqual(shades[2], shades[1])
    }

    /// Moved up by a retraction, as the fingers hold or move the bar, the labels are lifted by exactly the retraction
    /// of their travel, between pixels as macOS's names are, not snapped to the nearest one.
    func testTheLabelsAreLiftedByTheExactFractionalRetraction() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        var label = boxLabel
        label.travel = 10
        overlay.render([label], retraction: 0, slide: nil, redrawing: false, held: [])
        let rest = try XCTUnwrap(overlay.drawnLabels(at: 0).first).frame.minY
        for retraction: CGFloat in [0.03, 0.47, 0.81] {
            overlay.render([label], retraction: retraction, slide: nil, redrawing: false, held: [])
            let lifted = try XCTUnwrap(overlay.drawnLabels(at: 0).first).frame.minY
            XCTAssertEqual(rest - lifted, retraction * 10, accuracy: 1e-9, "retraction \(retraction)")
        }
    }

    /// A slide leaves the labels at exactly its end's share of the travel, where its keyframes end, not snapped to a
    /// pixel: they would jump by the difference as the slide is taken off.
    func testASlideLeavesTheLabelsAtItsExactEnd() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        var label = boxLabel
        label.travel = 10.3
        let slide = TimedSlide(timing: DockMotion.close, reference: 50, from: 0, to: 0.5)
        overlay.render([label], retraction: 0, slide: slide, redrawing: false, held: [])
        let slider = try XCTUnwrap(overlay.rootLayers.first?.sublayers?.first)
        XCTAssertEqual(slider.position.y, 5.15, accuracy: 1e-9)
    }

    /// At rest, a label placed between pixels is drawn on whole ones, so its text stays crisp.
    func testAtRestTheLabelsSitOnWholePixels() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        let label = MissionControlLabel(
            name: "Mail", covers: "Desktop 1", maxWidth: 120, colorHex: "E5484D",
            centre: CGPoint(x: offscreen.minX + 100.3, y: offscreen.minY + 20.3), screen: offscreen, look: nil)
        overlay.render([label], retraction: 0, slide: nil, redrawing: false, held: [])
        let frame = try XCTUnwrap(overlay.drawnLabels(at: 0).first).frame
        // Whole device pixels at 1x or 2x: on half points at least.
        XCTAssertEqual(frame.minX * 2, (frame.minX * 2).rounded(), accuracy: 1e-9)
        XCTAssertEqual(frame.minY * 2, (frame.minY * 2).rounded(), accuracy: 1e-9)
    }

    /// Hiding the labels leaves their windows in, empty: a window ordered back in as Mission Control opens on macOS 27
    /// shows late and fades in. Only closing them takes them out.
    func testHidingTheLabelsKeepsTheirWindowsInUntilClosed() {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        overlay.prepare(screens: [offscreen])
        XCTAssertTrue(overlay.isShowing)
        overlay.render([boxLabel], retraction: 0, slide: nil, redrawing: false, held: [])
        overlay.hide()
        XCTAssertTrue(overlay.isShowing)
        XCTAssertEqual(overlay.drawnLabels(at: 0), [])
        overlay.close()
        XCTAssertFalse(overlay.isShowing)
    }

    /// Hidden, the windows are clear as well as empty, an empty window drawn meanwhile too; the first labels shown give
    /// them back their all-but-transparent shade.
    func testHiddenTheWindowsAreClearUntilLabelsShowAgain() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        overlay.render([boxLabel], retraction: 0, slide: nil, redrawing: false, held: [])
        let root = try XCTUnwrap(overlay.rootLayers.first)
        func shade() -> CGFloat { root.backgroundColor?.alpha ?? 0 }
        XCTAssertGreaterThan(shade(), 0)

        overlay.hide()
        XCTAssertEqual(shade(), 0)
        overlay.render([], retraction: 0, slide: nil, redrawing: true, held: [offscreen])
        XCTAssertEqual(shade(), 0)

        overlay.render([boxLabel], retraction: 0, slide: nil, redrawing: false, held: [])
        XCTAssertGreaterThan(shade(), 0)
        XCTAssertLessThanOrEqual(shade(), 2 / 255 + 1e-6)
    }

    /// The label window's opacity as the window server has it now, the run loop not turned since the overlay set it.
    private func serverAlpha(of overlay: MissionControlLabelOverlay) throws -> Double {
        let id = try XCTUnwrap(overlay.windowIDs.first)
        return try XCTUnwrap(WindowServerState.of(id), "window \(id) not listed").alpha
    }

    /// Hidden, the windows are made clear at the window server at once, not only emptied, and kept in: on macOS 27 the
    /// window server was seen to show emptied labels on the desktop for up to 0.4s as Mission Control closed. A hide
    /// says whether it took labels off.
    func testHidingMakesTheWindowsClearAtTheWindowServerAtOnce() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        overlay.render([boxLabel], retraction: 0, slide: nil, redrawing: false, held: [])
        XCTAssertEqual(try serverAlpha(of: overlay), 1)

        XCTAssertTrue(overlay.hide())
        XCTAssertEqual(try serverAlpha(of: overlay), 0)
        XCTAssertTrue(overlay.isShowing)
        XCTAssertFalse(overlay.hide(), "nothing left to take off")
        XCTAssertEqual(try serverAlpha(of: overlay), 0)
    }

    /// A window with no label to show is clear at the window server: made for a screen, prepared, held empty by a
    /// hidden motion, or left with none; given labels, it is opaque again.
    func testAWindowIsClearWhileItHasNoLabelAndOpaqueWithLabels() throws {
        let overlay = MissionControlLabelOverlay()
        defer { overlay.close() }
        overlay.prepare(screens: [offscreen])
        XCTAssertEqual(try serverAlpha(of: overlay), 0, "prepared")

        overlay.render([boxLabel], retraction: 0, slide: nil, redrawing: false, held: [])
        XCTAssertEqual(try serverAlpha(of: overlay), 1, "labelled")
        overlay.render([], retraction: 0, slide: nil, redrawing: false, held: [offscreen])
        XCTAssertEqual(try serverAlpha(of: overlay), 0, "held")
        overlay.render([boxLabel], retraction: 0, slide: nil, redrawing: false, held: [])
        XCTAssertEqual(try serverAlpha(of: overlay), 1, "labelled again")
        overlay.render([], retraction: 0, slide: nil, redrawing: false, held: [])
        XCTAssertEqual(try serverAlpha(of: overlay), 0, "left with none")
    }

    /// Prepared again, as each session starts, a window already in is left where it is: ordered again, macOS 27 may
    /// fade it in afresh.
    func testPreparingAgainLeavesAWindowAlreadyInWhereItIs() {
        var ordered = 0
        let overlay = MissionControlLabelOverlay { window in
            ordered += 1
            window.orderFrontRegardless()
        }
        defer { overlay.close() }
        overlay.prepare(screens: [offscreen])
        XCTAssertEqual(ordered, 1)
        XCTAssertTrue(overlay.isShowing)

        overlay.prepare(screens: [offscreen])
        XCTAssertEqual(ordered, 1)
    }

    func testASlidesKeyframesFollowItsCurve() {
        let slide = TimedSlide(timing: DockMotion.close, reference: 50, from: 0.2, to: 1)
        let frames = slide.keyframes(steps: 60)
        XCTAssertEqual(frames.count, 61)
        XCTAssertEqual(frames[0], 0.2, accuracy: 1e-9)
        XCTAssertEqual(frames[60], 1, accuracy: 1e-9)
        for step in 0...60 {
            let time = slide.start + slide.timing.duration * Double(step) / 60
            XCTAssertEqual(frames[step], slide.retraction(at: time), accuracy: 1e-6)
        }
    }

    func testThumbnailsMovingTogetherCountAsASidewaysShift() {
        let old = [CGPoint(x: 100, y: 130), CGPoint(x: 274, y: 130), CGPoint(x: 448, y: 130)]
        XCTAssertEqual(MissionControlLabels.uniformShift(from: old, to: old.map { CGPoint(x: $0.x - 8, y: $0.y) }), -8)
        XCTAssertEqual(MissionControlLabels.uniformShift(from: old, to: old), 0)
        // Growing thumbnails spread out instead.
        let spread = [CGPoint(x: 100, y: 130), CGPoint(x: 290, y: 130), CGPoint(x: 480, y: 130)]
        XCTAssertNil(MissionControlLabels.uniformShift(from: old, to: spread))
        XCTAssertNil(MissionControlLabels.uniformShift(from: old, to: Array(old.prefix(2))))
    }

    func testASidewaysShiftSlidesFromWhereTheLabelsWereToTheirNewPlaces() {
        let shift = TimedShift(timing: DockMotion.shift, reference: 10, from: 8)
        XCTAssertEqual(shift.offset(at: 10), 8)
        XCTAssertEqual(shift.offset(at: DockMotion.shift.end(from: 10)), 0, accuracy: 1e-9)
        let frames = shift.keyframes(steps: 20)
        XCTAssertEqual(frames.first, 8)
        XCTAssertEqual(frames.last ?? 1, 0, accuracy: 1e-9)
        // The Dock's slide overshoots a little and settles back.
        XCTAssertGreaterThan(frames.min() ?? 0, -8 * 0.06)
    }

    func testALabelsMoveRunsFromItsOffsetToWhereItIsPlaced() {
        let move = TimedMove(timing: DockMotion.expand, reference: 10, from: CGVector(dx: -40, dy: -112))
        let frames = move.keyframes(steps: 20)
        XCTAssertEqual(frames.first, CGVector(dx: -40, dy: -112))
        XCTAssertEqual(frames.last?.dx ?? 1, 0, accuracy: 1e-9)
        XCTAssertEqual(frames.last?.dy ?? 1, 0, accuracy: 1e-9)
        XCTAssertEqual(move.start, 10 + DockMotion.expand.delay, accuracy: 1e-9)
        XCTAssertFalse(move.isFinished(at: move.start))
        XCTAssertTrue(move.isFinished(at: DockMotion.expand.end(from: 10)))
    }

    func testCubicBezierMatchesKnownCurves() {
        // cubic-bezier(0, 0, 1, 1) is a straight line; ease-in-out is symmetric about the middle.
        XCTAssertEqual(CubicBezier(0, 0, 1, 1).value(at: 0.3), 0.3, accuracy: 0.0001)
        XCTAssertEqual(CubicBezier(0.42, 0, 0.58, 1).value(at: 0.5), 0.5, accuracy: 0.0001)
        XCTAssertEqual(CubicBezier(0.42, 0, 0.58, 1).value(at: 0.2) + CubicBezier(0.42, 0, 0.58, 1).value(at: 0.8),
                       1, accuracy: 0.0001)
        XCTAssertEqual(CubicBezier(0.42, 0, 0.58, 1).value(at: -1), 0)
        XCTAssertEqual(CubicBezier(0.42, 0, 0.58, 1).value(at: 2), 1)
    }

    func testAReplayedOpenSlidesTheBarIn() {
        let open = TimedSlide(timing: DockMotion.open, reference: 100, from: 1, to: 0)
        XCTAssertEqual(open.retraction(at: 100), 1)
        XCTAssertEqual(open.retraction(at: DockMotion.open.end(from: 100)), 0, accuracy: 1e-9)
        XCTAssertFalse(open.isFinished(at: 100.1))
        XCTAssertTrue(open.isFinished(at: DockMotion.open.end(from: 100)))
        let halfway = open.retraction(at: 100 + DockMotion.open.delay + DockMotion.open.duration / 2)
        XCTAssertGreaterThan(halfway, 0.1)
        XCTAssertLessThan(halfway, 0.9)
    }

    func testTheLiftingSpeedIsMeasuredOverTheLastFewFrames() {
        let samples: [(time: TimeInterval, retraction: CGFloat)] = [(0, 1), (0.02, 0.9), (0.04, 0.8), (0.06, 0.7)]
        XCTAssertEqual(MissionControlSwipeTracker.velocity(of: samples), -5, accuracy: 0.0001)
        XCTAssertEqual(MissionControlSwipeTracker.velocity(of: [(0, 1)]), 0)
    }

    /// The lifting speed is measured from the earliest report within 50ms of the last, as `swipe_follow.py` measures
    /// it: one older than that, however close, plays no part.
    func testTheLiftingSpeedCountsOnlyTheReportsWithinTheLast50ms() {
        let samples: [(time: TimeInterval, retraction: CGFloat)] = [(0, 1), (0.015, 0.98), (0.035, 0.9), (0.07, 0.7)]
        XCTAssertEqual(MissionControlSwipeTracker.velocity(of: samples), -0.2 / 0.035, accuracy: 0.0001)
    }

    // MARK: - Watching the captions during a drag

    /// 15 thumbnails 162 points apart, as filmed on macOS 26.7.
    private let fifteen: [CGFloat] = (0..<15).map { 146 + 162 * CGFloat($0) }

    /// Picked up from the fourth place of 15, with the place it would go now the fifth.
    private func watched(_ middles: [CGFloat], gap: Int = 4, moving: Set<Int> = []) -> (gap: Int, gone: CGFloat?)? {
        MissionControlLabels.watchedGap(middles: middles, slots: fifteen, origin: 3, gap: gap, moving: moving)
    }

    /// The captions where the thumbnails rest, the dragged one's place empty.
    private func resting(gap: Int = 4) -> [CGFloat] {
        fifteen.indices.filter { $0 != gap }.map { fifteen[$0] }
    }

    func testCaptionsAtRestLeaveThePlaceAsItWas() {
        XCTAssertEqual(watched(resting())?.gap, 4)
        XCTAssertNil(watched(resting())?.gone ?? nil)
    }

    func testACaptionLeavingItsPlaceMovesThePlaceThere() throws {
        var middles = resting()
        middles[4] -= 20 // the sixth place's caption, on its way to the fifth
        let seen = try XCTUnwrap(watched(middles))
        XCTAssertEqual(seen.gap, 5)
        XCTAssertEqual(try XCTUnwrap(seen.gone), 20 / 162, accuracy: 0.001)
    }

    func testCaptionsLeavingSeveralPlacesMoveThePlacePastThemAll() {
        var middles = resting()
        for index in 4...6 { middles[index] -= 10 }
        XCTAssertEqual(watched(middles)?.gap, 7)
    }

    func testCaptionsLeavingTowardsTheStartMoveThePlaceBack() {
        var middles = resting()
        middles[3] += 30 // the fourth place's caption, on its way to the fifth
        XCTAssertEqual(watched(middles)?.gap, 3)
    }

    func testACaptionAlreadyMovingIsNotTakenForANewMove() {
        // The place was just moved to the fifth: the caption first at the fifth is still on its way to
        // the fourth, and the one from the fourth place, picked up, is the dragged one.
        var middles = resting()
        middles.remove(at: 3)
        middles.append(fifteen[4] - 40)
        XCTAssertEqual(watched(middles.sorted(), moving: [4])?.gap, 4)
    }

    func testASlidingBarTellsNothing() {
        XCTAssertNil(watched(resting().map { $0 + 30 }))
    }

    func testCaptionsGoneBothWaysTellNothing() {
        var middles = resting()
        middles.remove(at: 8)
        middles.remove(at: 1)
        XCTAssertNil(watched(middles))
    }

    func testPlacesAreFittedPastAThumbnailOffItsPlace() throws {
        var middles = fifteen
        middles[3] = 700
        let slots = try XCTUnwrap(MissionControlLabels.slotCentres(middles))
        for (fitted, place) in zip(slots, fifteen) { XCTAssertEqual(fitted, place, accuracy: 0.001) }
    }

    func testMakingRoomIsReckonedFromHowFarItHasGone() {
        let timing = DockMotion.makeRoom
        let time = timing.time(toReach: 0.5)
        XCTAssertEqual(timing.progress(at: time, from: 0), 0.5, accuracy: 0.001)
    }

    // MARK: - Which spaces get a label

    func testOnlySpaceColorsLabelsUnnamedSpaces() {
        XCTAssertTrue(MissionControlLabelStyle.spaceColors.labelsUnnamed)
        XCTAssertFalse(MissionControlLabelStyle.nativeLook.labelsUnnamed)
    }

    /// Mail, named in red; a space with only a colour; and one with no stored entry.
    private let storedNames = [
        "11": SpaceNameInfo(spaceNum: 1, spaceName: "Mail", spaceLabel: "1", colorHex: "FF0000"),
        "12": SpaceNameInfo(spaceNum: 2, spaceName: SpaceObserver.unnamedSpaceName, spaceLabel: "2",
                            colorHex: "00FF00"),
    ]

    private func thumbnails(_ titles: [String], spacing: CGFloat = 100) -> [AXButton] {
        let element = AXUIElementCreateApplication(getpid())
        return titles.indices.map { index in
            (element, CGRect(x: CGFloat(index + 1) * spacing, y: 0, width: 80, height: 24), titles[index])
        }
    }

    /// The bar `thumbnails` sit in: a names row across the primary.
    private let namesBar = CGRect(x: 0, y: 0, width: 2560, height: 40)

    private func matchedCaptions(
        labelsUnnamed: Bool, titles: [String] = ["Desktop 1", "Desktop 2", "Desktop 3"]
    ) -> [Caption] {
        CaptionMatcher.captions(
            thumbnails(titles), in: namesBar, spaceIDs: ["11", "12", "13"], labelsUnnamed: labelsUnnamed,
            storedNames: storedNames, geometry: geometry, labelHeight: labelHeight
        ).captions
    }

    func testInSpaceColorsAnUnnamedSpaceIsLabelledWithItsCaptionAndColour() throws {
        let caption = try XCTUnwrap(matchedCaptions(labelsUnnamed: true).first { $0.spaceID == "12" })
        XCTAssertEqual(caption.name, "Desktop 2")
        XCTAssertEqual(caption.covers, "Desktop 2")
        XCTAssertEqual(caption.colorHex, "00FF00")
    }

    func testInSpaceColorsASpaceWithNoEntryIsLabelledWithItsCaptionAndNoColour() throws {
        let caption = try XCTUnwrap(matchedCaptions(labelsUnnamed: true).first { $0.spaceID == "13" })
        XCTAssertEqual(caption.name, "Desktop 3")
        XCTAssertNil(caption.colorHex)
    }

    func testAnUnnamedSpaceWithNoCaptionTitleGetsNoLabel() {
        let captions = matchedCaptions(labelsUnnamed: true, titles: ["Desktop 1", "", "Desktop 3"])
        XCTAssertEqual(captions.map(\.spaceID), ["11", "13"])
    }

    func testAnEmptyNameCountsAsUnnamed() {
        let named = ["1": SpaceNameInfo(spaceNum: 1, spaceName: "", spaceLabel: "1")]
        let match = { (labelsUnnamed: Bool) in
            CaptionMatcher.captions(
                self.thumbnails(["Desktop 1"]), in: self.namesBar, spaceIDs: ["1"], labelsUnnamed: labelsUnnamed,
                storedNames: named, geometry: self.geometry, labelHeight: self.labelHeight
            ).captions
        }
        XCTAssertEqual(match(true).map(\.name), ["Desktop 1"])
        XCTAssertTrue(match(false).isEmpty)
    }

    func testInTheNativeLookUnnamedSpacesKeepTheirNativeCaptions() {
        XCTAssertEqual(matchedCaptions(labelsUnnamed: false).map(\.spaceID), ["11"])
    }

    func testANamedSpaceShowsItsNameInEitherStyle() throws {
        for labelsUnnamed in [true, false] {
            let caption = try XCTUnwrap(matchedCaptions(labelsUnnamed: labelsUnnamed).first { $0.spaceID == "11" })
            XCTAssertEqual(caption.name, "Mail")
            XCTAssertEqual(caption.covers, "Desktop 1")
            XCTAssertEqual(caption.colorHex, "FF0000")
        }
    }

    /// A reader matches a bar with the spaces of its screen's display, asked for by its UUID, and then the names
    /// stored, both from its world; it keeps the spaces only as many as the thumbnails.
    func testAReaderMatchesABarWithItsDisplaysSpacesThenTheNamesStored() {
        var asked: [String] = []
        let matcher = CaptionMatcher(
            geometry: geometry, labelHeight: labelHeight,
            spaceOrder: { uuid in
                asked.append("spaces of \(uuid ?? "none")")
                return ["11", "12", "13"]
            },
            storedNames: {
                asked.append("names")
                return self.storedNames
            })
        let screen = ScreenInfo(frame: primary, displayID: 1, uuid: "PRIMARY", scale: 2)

        let matched = matcher.captions(thumbnails(["Desktop 1", "Desktop 2", "Desktop 3"]), in: namesBar, on: screen,
                                       labelsUnnamed: false)
        XCTAssertEqual(asked, ["spaces of PRIMARY", "names"])
        XCTAssertEqual(matched.spaceIDs, ["11", "12", "13"])
        XCTAssertEqual(matched.captions.map(\.name), ["Mail"])
        XCTAssertNil(matched.mismatch)

        let fewer = matcher.captions(
            thumbnails(["Desktop 1", "Desktop 2"]), in: namesBar, on: screen, labelsUnnamed: false)
        XCTAssertEqual(fewer.spaceIDs, [])
        XCTAssertEqual(fewer.mismatch, "2 thumbnails but 3 spaces")
    }

    /// Two full-screen windows of one app share a title: each caption knows its own thumbnail.
    func testCaptionsKnowTheirThumbnailsWhenTitlesRepeat() {
        let captions = matchedCaptions(labelsUnnamed: true, titles: ["Safari", "Safari", "Desktop 3"])
        XCTAssertEqual(captions.map(\.index), [0, 1, 2])
        XCTAssertEqual(captions.map(\.spaceID), ["11", "12", "13"])
    }

    /// A Dock bar of `titles` showing `spaceIDs`, its captions matched in the native look.
    private func dockBar(
        _ titles: [String], spaceIDs: [String], labelsUnnamed: Bool = false, spacing: CGFloat = 100
    ) -> BarLayout {
        let found = thumbnails(titles, spacing: spacing)
        return BarLayout(
            bar: nil, firstButton: nil, frame: namesBar, firstButtonX: nil,
            screen: primary, displayID: 1,
            captions: CaptionMatcher.captions(
                found, in: namesBar, spaceIDs: spaceIDs, labelsUnnamed: labelsUnnamed, storedNames: storedNames,
                geometry: geometry, labelHeight: labelHeight).captions,
            buttons: found.map { ($0.element, $0.title, $0.frame) }, spaceIDs: spaceIDs)
    }

    func testAKeptLayoutIsRematchedInTheNewSessionsStyle() {
        let native = dockBar(["Desktop 1", "Desktop 2", "Desktop 3"], spaceIDs: ["11", "12", "13"])
        XCTAssertEqual(native.captions.map(\.spaceID), ["11"])
        let colours = native.rematched(
            labelsUnnamed: true, storedNames: storedNames, geometry: geometry, labelHeight: labelHeight)
        XCTAssertEqual(colours.captions.map(\.name), ["Mail", "Desktop 2", "Desktop 3"])
        XCTAssertEqual(colours.captions.map(\.centre), matchedCaptions(labelsUnnamed: true).map(\.centre))
        XCTAssertEqual(
            colours.rematched(
                labelsUnnamed: false, storedNames: storedNames, geometry: geometry, labelHeight: labelHeight
            ).captions.map(\.spaceID),
            ["11"])
    }

    func testADraggedThumbnailIsKnownByItsPlaceNotItsTitle() {
        let bar = dockBar(["Safari", "Safari", "Desktop 3"], spaceIDs: ["11", "12", "13"])
        let drag = ThumbnailDrag(bar: bar, origin: 1, grabOffset: 0, at: 0)
        XCTAssertEqual(drag.spaceID, "12")
        XCTAssertEqual(drag.places, ["11": 0, "12": 1, "13": 2])
    }

    /// Dragging the unnamed first thumbnail to the end leaves the named ones in their order, but the
    /// thumbnails are reordered: the labels follow the Dock, not the places reckoned for the drag.
    func testADropReordersByEveryThumbnailNotOnlyTheLabelledOnes() {
        let titles = ["Desktop 1", "Desktop 2", "Desktop 3"]
        let picked = dockBar(titles, spaceIDs: ["13", "11", "12"])
        let drag = ThumbnailDrag(bar: picked, origin: 0, grabOffset: 0, at: 0)
        let dropped = dockBar(titles, spaceIDs: ["11", "12", "13"])
        XCTAssertEqual(dropped.captions.map(\.spaceID), picked.captions.map(\.spaceID))
        XCTAssertTrue(drag.keepsOrder(of: picked))
        XCTAssertFalse(drag.keepsOrder(of: dropped))
        XCTAssertNil(drag.place(of: "11", in: dropped))
    }

    private func addReflow(spacesBefore: [String]) -> Reflow {
        Reflow(screen: primary, timing: DockMotion.add, reference: 5, from: ["1": CGPoint(x: 300, y: 30)],
               spacesBefore: spacesBefore, count: 2)
    }

    func testADesktopAddedHasNoLabelUntilTheOthersAreInPlace() throws {
        let reflow = addReflow(spacesBefore: ["1"])
        XCTAssertTrue(reflow.holds(caption(2, "Code")))
        XCTAssertFalse(reflow.holds(caption(1, "Mail")))
        let move = try XCTUnwrap(reflow.move(of: caption(1, "Mail")))
        XCTAssertEqual(move, TimedMove(timing: DockMotion.add, reference: 5, from: CGVector(dx: 100, dy: 0)))
    }

    /// A bar read while macOS and the Dock disagreed on its spaces: no label is new, so none waits.
    func testNoLabelWaitsWhenTheSpacesBeforeWereUnknown() {
        let reflow = addReflow(spacesBefore: [])
        XCTAssertFalse(reflow.holds(caption(2, "Code")))
        XCTAssertNil(reflow.move(of: caption(2, "Code")))
    }

    func testAPredictedRemovalMovesTheLabelsAfterItAPlaceAlong() throws {
        let before = bar(primary, [caption(1, "Mail"), caption(2, "Code"), caption(3, "Notes")])
        let predicted = try XCTUnwrap(MissionControlLabels.predictedLayout(before, centres: [500, 700], removing: 0))
        XCTAssertEqual(predicted.captions.map(\.spaceID), ["2", "3"])
        XCTAssertEqual(predicted.captions.map(\.index), [0, 1])
        XCTAssertEqual(predicted.captions.map(\.centre.x), [500, 700])
        XCTAssertTrue(predicted.spaceIDs.isEmpty)
    }

    /// The last thumbnail removed from a bar measured without it already: its labels' places don't fit.
    func testAPredictedRemovalThatDoesNotFitIsDropped() {
        let before = bar(primary, [caption(1, "Mail"), caption(2, "Code")])
        XCTAssertNil(MissionControlLabels.predictedLayout(before, centres: [500], removing: 2))
    }

    // MARK: - The current desktop's pill

    /// The Dock selects the third thumbnail; drawn as the first is removed, its label is renumbered second.
    func testTheCurrentDesktopIsToldBySpaceNotPlace() {
        let measured = dockBar(["Desktop 1", "Desktop 2", "Desktop 3"], spaceIDs: ["1", "2", "3"])
        var third = caption(3, "Notes")
        third.index = 1
        var second = caption(2, "Code")
        second.index = 0
        let current = { (caption: Caption) in
            MissionControlLabels.isCurrent(caption, selected: 2, on: measured, currentSpaceIDs: ["2"])
        }
        XCTAssertTrue(current(third))
        XCTAssertFalse(current(second))
    }

    func testASelectionWhoseSpaceIsUnknownHasNoPill() {
        let unknown = dockBar(["Desktop 1", "Desktop 2"], spaceIDs: [])
        XCTAssertFalse(MissionControlLabels.isCurrent(caption(1, "Mail"), selected: 0, on: unknown,
                                                      currentSpaceIDs: ["1"]))
    }

    func testWithoutASelectionMacOSsCurrentSpaceHasThePill() {
        let measured = dockBar(["Desktop 1", "Desktop 2"], spaceIDs: ["1", "2"])
        XCTAssertTrue(MissionControlLabels.isCurrent(caption(2, "Code"), selected: nil, on: measured,
                                                     currentSpaceIDs: ["2"]))
        XCTAssertFalse(MissionControlLabels.isCurrent(caption(1, "Mail"), selected: nil, on: measured,
                                                      currentSpaceIDs: ["2"]))
    }

    // MARK: - Growing into thumbnails

    /// Thumbnails grown last time with other spaces in their places: each label goes to its space's
    /// place now, at the grown thumbnails' spacing.
    func testAGrowthPlacesEachLabelAtItsThumbnailsPlaceNow() {
        let titles = ["Desktop 1", "Desktop 2", "Desktop 3"]
        let grown = dockBar(titles, spaceIDs: ["12", "13", "11"], spacing: 300)
        let now = dockBar(titles, spaceIDs: ["13", "11", "12"], labelsUnnamed: true)
        let placed = grown.placing(now, geometry: geometry, labelHeight: labelHeight)
        XCTAssertEqual(placed.spaceIDs, now.spaceIDs)
        XCTAssertEqual(placed.captions.map(\.spaceID), ["13", "11", "12"])
        XCTAssertEqual(placed.captions.map(\.name), ["Desktop 1", "Mail", "Desktop 3"])
        XCTAssertEqual(placed.captions.map(\.centre), grown.buttons.map {
            captionCentre($0.frame)
        })
        XCTAssertEqual(placed.captions.map(\.maxWidth), [300, 300, 300].map { $0 - CaptionMatcher.labelGap })
    }

    // MARK: - Magnification

    /// An expanded bar of `count` thumbnails as the Dock reports 16 desktops on a 2560-point screen: 127pt
    /// wide at a 152pt pitch, those in `widths` resized about their middles, each labelled.
    private func thumbnailBar(
        count: Int = 16, height: CGFloat = 146, widths: [Int: CGFloat] = [:], on screen: CGRect? = nil
    ) -> BarLayout {
        let screen = screen ?? primary
        let element = AXUIElementCreateApplication(getpid())
        let buttons = (0..<count).map { index -> (element: AXUIElement, title: String, frame: CGRect) in
            let width = widths[index] ?? 127
            let midX = screen.minX + 100 + CGFloat(index) * 152
            let thumbnailHeight: CGFloat = height > DockGeometry.expandedBarHeight ? 77 : 24
            return (element, "Desktop \(index + 1)",
                    CGRect(x: midX - width / 2, y: screen.minY + 8, width: width, height: thumbnailHeight))
        }
        let captions = buttons.indices.map { index in
            Caption(centre: captionCentre(buttons[index].frame), maxWidth: 148,
                    index: index, covers: buttons[index].title, name: "Space \(index + 1)", colorHex: nil,
                    spaceID: "\(index + 1)")
        }
        return BarLayout(
            bar: nil, firstButton: nil, frame: CGRect(x: screen.minX, y: screen.minY, width: screen.width,
                                                      height: height),
            firstButtonX: nil, screen: screen, displayID: screen == primary ? 1 : 2, captions: captions,
            buttons: buttons, spaceIDs: captions.map(\.spaceID))
    }

    /// Where the thumbnails went before is in their screen's frame as it was: once the screens are rearranged, or a
    /// display's resolution changes, it would replay a grow, or a desktop coming or going, off the thumbnails.
    func testThumbnailsPlacesSeenBeforeAreTakenOnlyWhileTheirScreenIsWhereItWas() {
        let seen = thumbnailBar(on: builtIn)
        let layouts = [BarKey.Layout(display: seen.displayID, count: 16): geometry.centred(seen.atRest())]
        func known(_ count: Int, on screen: CGRect) -> BarLayout? {
            MissionControlLabels.knownLayout(of: count, on: thumbnailBar(height: 40, on: screen), in: layouts)
        }
        XCTAssertEqual(known(16, on: builtIn)?.buttons.count, 16)
        XCTAssertNil(known(15, on: builtIn))
        XCTAssertNil(known(16, on: builtIn.offsetBy(dx: -builtIn.width - primary.width, dy: 0)))
        XCTAssertNil(known(16, on: CGRect(x: builtIn.minX, y: builtIn.minY, width: 1512, height: 982)))
    }

    /// The sixth thumbnail hovered and grown, its neighbours shrunk, as measured.
    private let magnifiedWidths: [Int: CGFloat] = [4: 104, 5: 164, 6: 104]
    private var magnifiedBar: BarLayout { thumbnailBar(widths: magnifiedWidths) }
    private func middle(of place: Int, on bar: BarLayout) -> CGFloat { bar.buttons[place].frame.midX }

    /// `bar`'s labels shown, as `ShownLabels.on` has them on the Dock.
    private func shownLabels(
        on bar: BarLayout, magnifies: Bool, pointer: CGPoint?, reach: CGFloat = 0, keeping kept: Int? = nil
    ) -> ShownLabels {
        ShownLabels.on(bar, geometry: geometry, magnifies: magnifies, pointer: pointer, reach: reach, keeping: kept)
    }

    /// A session that ended with a bar grown into thumbnails, as when one is clicked, opens the next on its bar of
    /// names, as macOS does: the slide in shows every name, not the none a magnifying bar shows unhovered.
    func testMissionControlOpensOnEachBarsNamesThoughTheLastSessionEndedGrown() {
        let names = thumbnailBar(height: 40)
        let grownElsewhere = thumbnailBar(on: builtIn)
        let opening = MissionControlLabels.openingLayouts(
            kept: [thumbnailBar(), grownElsewhere, thumbnailBar(count: 3, height: 40, on: builtIn)],
            namesRows: [names.displayID: names], geometry: geometry)
        XCTAssertEqual(opening.map(\.frame.height), [40, 146, 40])
        XCTAssertEqual(opening.map(\.buttons.count), [16, 16, 3])
    }

    /// Whether `bar` shows thumbnails differing in width, as `BarMagnification` tells it on the Dock.
    private func showsMagnification(_ bar: BarLayout) -> Bool {
        BarMagnification(geometry: geometry).showsMagnification(bar)
    }

    func testThumbnailsOfOneWidthDoNotMagnify() {
        XCTAssertFalse(showsMagnification(thumbnailBar()))
        let withinTolerance = thumbnailBar(widths: [5: 127 + BarMagnification.widthTolerance])
        XCTAssertFalse(showsMagnification(withinTolerance))
    }

    func testThumbnailsDifferingInWidthBeyondTheToleranceMagnify() {
        XCTAssertTrue(showsMagnification(magnifiedBar))
        let justBeyond = thumbnailBar(widths: [5: 127 + BarMagnification.widthTolerance + 0.5])
        XCTAssertTrue(showsMagnification(justBeyond))
    }

    func testABarOfNamesNeverMagnifies() {
        XCTAssertFalse(showsMagnification(thumbnailBar(height: 40, widths: magnifiedWidths)))
    }

    /// Over the sixth thumbnail, the one `magnifiedBar` has grown.
    private var overSixth: CGPoint { CGPoint(x: middle(of: 5, on: magnifiedBar), y: 60) }

    /// Learning that magnifies from `magnifiedBar`, hovered, at time 10.
    private func learnedToMagnify() -> BarMagnification {
        var magnification = BarMagnification(geometry: geometry)
        _ = magnification.learn(from: magnifiedBar, read: 10, pointer: overSixth, at: 10)
        return magnification
    }

    /// A later session's bar, with no thumbnail yet magnified, is known to magnify from its first report.
    func testABarFoundToMagnifyIsRememberedByScreenAndCount() {
        var magnification = BarMagnification(geometry: geometry)
        XCTAssertNil(magnification.learn(from: thumbnailBar(), read: 10, pointer: overSixth, at: 10))
        XCTAssertFalse(magnification.magnifies(thumbnailBar()))
        XCTAssertEqual(magnification.learn(from: magnifiedBar, read: 10.02, pointer: overSixth, at: 10.02), .magnifies)
        XCTAssertNil(magnification.learn(from: magnifiedBar, read: 10.04, pointer: overSixth, at: 10.04))
        XCTAssertTrue(magnification.magnifies(thumbnailBar()))
        XCTAssertFalse(magnification.magnifies(thumbnailBar(count: 15)))
        XCTAssertFalse(magnification.magnifies(thumbnailBar(count: 11, on: builtIn)))
    }

    /// A thumbnail grown for some other reason, such as a window dragged onto it, tells nothing with the
    /// pointer off the bar.
    func testWidthsTellNothingWithThePointerOffTheBar() {
        var magnification = BarMagnification(geometry: geometry)
        let below = CGPoint(x: overSixth.x, y: 400)
        XCTAssertNil(magnification.learn(from: magnifiedBar, read: 10, pointer: below, at: 10))
        XCTAssertNil(magnification.learn(from: magnifiedBar, read: 10, pointer: nil, at: 10))
        XCTAssertFalse(magnification.magnifies(magnifiedBar))
    }

    /// The bar's top margin and caption row may not magnify: only the pointer on a thumbnail itself tells.
    func testEvenWidthsTellNothingWithThePointerOffTheThumbnailsThemselves() {
        var magnification = BarMagnification(geometry: geometry)
        let even = thumbnailBar()
        let thumbnail = even.buttons[5].frame
        for pointer in [CGPoint(x: thumbnail.midX, y: thumbnail.maxY + 5), CGPoint(x: thumbnail.midX, y: 2)] {
            XCTAssertNil(magnification.learn(from: even, read: 10, pointer: pointer, at: 10))
            XCTAssertNil(magnification.learn(from: even, read: 11, pointer: pointer, at: 11))
        }
        XCTAssertTrue(magnification.follows(even))
    }

    /// A Dock slow to answer leaves a reading from before the pointer came onto the thumbnail: only a
    /// reading taken long enough after tells.
    func testEvenWidthsCountOnlyInReadingsTakenAfterThePointerArrived() {
        var magnification = BarMagnification(geometry: geometry)
        let even = thumbnailBar()
        XCTAssertNil(magnification.learn(from: even, read: 9.9, pointer: overSixth, at: 10))
        XCTAssertNil(magnification.learn(from: even, read: 9.9, pointer: overSixth, at: 10.5))
        XCTAssertNil(magnification.learn(from: even, read: 10.25, pointer: overSixth, at: 10.6))
        XCTAssertEqual(magnification.learn(from: even, read: 10.3, pointer: overSixth, at: 10.62), .doesNotMagnify)
    }

    /// Measured still landing, the bar never matches its measurement once at rest: measured again then, but
    /// not while it moves.
    func testABarAtRestOffWhereItWasMeasuredIsMeasuredAgain() {
        let bar = thumbnailBar()
        let landed = bar.frame.offsetBy(dx: 0, dy: 3)
        XCTAssertTrue(bar.restsOffItsPlace(now: landed, before: landed.offsetBy(dx: 0, dy: 0.3)))
        XCTAssertFalse(bar.restsOffItsPlace(now: landed, before: landed.offsetBy(dx: 0, dy: -4)))
        XCTAssertFalse(bar.restsOffItsPlace(now: landed, before: nil))
        XCTAssertFalse(bar.restsOffItsPlace(now: bar.frame, before: bar.frame))
    }

    func testThumbnailsOfOneWidthUnderThePointerForAWhileDoNotMagnify() {
        var magnification = BarMagnification(geometry: geometry)
        let even = thumbnailBar()
        let settled = 10 + BarMagnification.evenWidthsTime
        XCTAssertNil(magnification.learn(from: even, read: 10, pointer: overSixth, at: 10))
        let justShort = settled - 0.01
        XCTAssertNil(magnification.learn(from: even, read: justShort, pointer: overSixth, at: justShort))
        XCTAssertEqual(magnification.learn(from: even, read: settled, pointer: overSixth, at: settled),
                       .doesNotMagnify)
        XCTAssertFalse(magnification.magnifies(even))
        XCTAssertFalse(magnification.follows(even))
    }

    /// A run of even widths counts only unbroken, with the pointer over a thumbnail and nothing else moving
    /// them.
    func testARunOfEvenWidthsStartsAgainWhenBroken() {
        var magnification = BarMagnification(geometry: geometry)
        let even = thumbnailBar()
        let frames = even.buttons.map(\.frame)
        let inGap = CGPoint(x: (frames[5].maxX + frames[6].minX) / 2, y: 60)
        _ = magnification.learn(from: even, read: 10, pointer: overSixth, at: 10)
        XCTAssertNil(magnification.learn(from: even, read: 10.2, pointer: inGap, at: 10.2))
        XCTAssertNil(magnification.learn(from: even, read: 10.35, pointer: overSixth, at: 10.35))
        magnification.interrupt()
        XCTAssertNil(magnification.learn(from: even, read: 10.6, pointer: overSixth, at: 10.6))
        XCTAssertNil(magnification.learn(from: even, read: 10.8, pointer: overSixth, at: 10.8))
        XCTAssertEqual(magnification.learn(from: even, read: 10.9, pointer: overSixth, at: 10.9), .doesNotMagnify)
    }

    func testEvenWidthsUndoAWrongGuessThatABarMagnifies() {
        var magnification = learnedToMagnify()
        let even = thumbnailBar()
        _ = magnification.learn(from: even, read: 11, pointer: overSixth, at: 11)
        XCTAssertEqual(magnification.learn(from: even, read: 11.3, pointer: overSixth, at: 11.3), .doesNotMagnify)
        XCTAssertFalse(magnification.magnifies(magnifiedBar))
    }

    /// Thumbnails not yet known are followed one by one, so one reading tells; those known not to magnify,
    /// and bars of names, never are.
    func testOnlyThumbnailsThatMagnifyOrAreNotYetKnownAreFollowed() {
        var magnification = BarMagnification(geometry: geometry)
        XCTAssertTrue(magnification.follows(thumbnailBar()))
        XCTAssertFalse(magnification.follows(thumbnailBar(height: 40)))
        _ = magnification.learn(from: magnifiedBar, read: 10, pointer: overSixth, at: 10)
        XCTAssertTrue(magnification.follows(thumbnailBar()))
        let fifteen = thumbnailBar(count: 15)
        _ = magnification.learn(from: fifteen, read: 10, pointer: overSixth, at: 10)
        _ = magnification.learn(from: fifteen, read: 10.3, pointer: overSixth, at: 10.3)
        XCTAssertFalse(magnification.follows(fifteen))
    }

    func testFifteenDesktopsShowEveryLabelWhereverThePointerIs() {
        var magnification = learnedToMagnify()
        let fifteen = thumbnailBar(count: 15)
        XCTAssertNil(magnification.learn(from: fifteen, read: 10, pointer: overSixth, at: 10))
        for pointer in [CGPoint(x: middle(of: 5, on: fifteen), y: 60), CGPoint(x: 5, y: 60), CGPoint(x: 900, y: 700)] {
            let shown = shownLabels(on: fifteen, magnifies: magnification.magnifies(fifteen), pointer: pointer)
            XCTAssertEqual(shown, .all)
            XCTAssertEqual(fifteen.captions.filter(shown.shows).count, 15)
        }
    }

    func testABarOfNamesShowsEveryLabelThoughItsThumbnailsMagnify() {
        let magnification = learnedToMagnify()
        let names = thumbnailBar(height: 40)
        XCTAssertFalse(magnification.magnifies(names))
        XCTAssertEqual(shownLabels(on: names, magnifies: magnification.magnifies(names),
                                   pointer: CGPoint(x: 400, y: 20)), .all)
    }

    /// The sixth thumbnail hovered, re-read as it grows and its neighbours shrink.
    func testReReadThumbnailsMoveTheirCaptionsUnderThemAtTheWidthsLeft() throws {
        let bar = thumbnailBar()
        let frames = magnifiedBar.buttons.map(\.frame)
        let followed = try XCTUnwrap(
            bar.following(count: 16, frames: frames))
        XCTAssertEqual(followed.buttons.map(\.frame), frames)
        XCTAssertEqual(followed.captions.map(\.centre), frames.map(captionCentre))
        XCTAssertEqual(followed.captions.map(\.spaceID), bar.captions.map(\.spaceID))
        let centres = frames.map(\.midX)
        XCTAssertEqual(followed.captions[5].maxWidth, min(centres[5] - centres[4], centres[6] - centres[5])
                       - CaptionMatcher.labelGap)
        XCTAssertEqual(followed.captions[0].maxWidth, centres[1] - centres[0] - CaptionMatcher.labelGap)
    }

    /// Only the labelled thumbnails have captions: each keeps its own thumbnail's place.
    func testReReadThumbnailsMoveOnlyTheCaptionsThereAre() throws {
        var bar = thumbnailBar()
        bar.captions = [bar.captions[2], bar.captions[9]]
        let frames = magnifiedBar.buttons.map(\.frame)
        let followed = try XCTUnwrap(
            bar.following(count: 16, frames: frames))
        XCTAssertEqual(followed.captions.map(\.centre),
                       [frames[2], frames[9]].map(captionCentre))
    }

    func testThumbnailsThatCannotBeReReadOrChangedInNumberAreMeasuredAgain() {
        let bar = thumbnailBar()
        let frames = magnifiedBar.buttons.map(\.frame)
        XCTAssertNil(bar.following(count: 16, frames: nil))
        XCTAssertNil(bar.following(count: nil, frames: frames))
        XCTAssertNil(bar.following(count: 17, frames: frames))
        XCTAssertNil(bar.following(count: 16, frames: Array(frames.dropLast())))
    }

    /// So the reader's test for the strip sliding compares with the thumbnails as last read.
    func testReReadThumbnailsMoveTheFirstAndLastMarkers() throws {
        let frames = magnifiedBar.buttons.map(\.frame)
        let followed = try XCTUnwrap(thumbnailBar().following(count: 16, frames: frames))
        XCTAssertEqual(followed.firstButtonX, frames[0].minX)
        XCTAssertEqual(followed.lastButtonX, frames[15].minX)
    }

    /// Re-read thumbnails are made rects by the host's normaliser, given the bar's frame, but their markers stay
    /// where Accessibility has them, which the reader's test for the strip sliding reads again.
    func testReReadThumbnailsAreTheNormalisersRectsTheirMarkersAccessibilitys() throws {
        let bar = thumbnailBar()
        let raw = magnifiedBar.buttons.map(\.frame)
        var given: CGRect?
        let normaliser = RowNormaliser(row: { frames, barFrame in
            given = barFrame
            return frames.map { $0.offsetBy(dx: -$0.width / 2, dy: -$0.height / 2) }
        }, button: { frame, _ in frame })
        let followed = try XCTUnwrap(bar.following(
            count: 16, frames: raw, normalisedBy: normaliser, geometry: geometry, labelHeight: labelHeight))
        let rects = raw.map { $0.offsetBy(dx: -$0.width / 2, dy: -$0.height / 2) }
        XCTAssertEqual(given, bar.frame)
        XCTAssertEqual(followed.buttons.map(\.frame), rects)
        XCTAssertEqual(followed.captions.map(\.centre), rects.map(captionCentre))
        XCTAssertEqual(followed.firstButtonX, raw[0].minX)
        XCTAssertEqual(followed.lastButtonX, raw[15].minX)
    }

    /// Sliding in or out, the bar carries its thumbnails: they are followed only with the bar where it was
    /// measured, or the labels would move twice.
    func testThumbnailsAreFollowedOnlyWithTheBarWhereItWasMeasured() {
        let bar = thumbnailBar()
        XCTAssertTrue(bar.isWhereMeasured(now: bar.frame))
        XCTAssertTrue(bar.isWhereMeasured(now: bar.frame.offsetBy(dx: 0.4, dy: -0.4)))
        XCTAssertFalse(bar.isWhereMeasured(now: bar.frame.offsetBy(dx: 0, dy: -20)))
        XCTAssertFalse(bar.isWhereMeasured(now: bar.frame.insetBy(dx: 0, dy: 10)))
    }

    func testThumbnailsSlidingTogetherAtTheirWidthsAreAShift() {
        let before = magnifiedBar
        XCTAssertEqual(before.offsetBy(dx: 76).thumbnailShift(since: before), 76)
        XCTAssertNil(magnifiedBar.thumbnailShift(since: thumbnailBar()))
        var oneResized = thumbnailBar().offsetBy(dx: 76)
        oneResized.buttons[0].frame = oneResized.buttons[0].frame.insetBy(dx: 10, dy: 0)
        XCTAssertNil(oneResized.thumbnailShift(since: thumbnailBar()))
    }

    /// With one labelled space, its caption moving as its thumbnail grows looked like the whole strip sliding.
    func testOnAResizingBarALoneCaptionMovingIsNoShift() throws {
        var before = thumbnailBar()
        before.captions = [before.captions[5]]
        // The sixth grows 30pt to the right, pushing the rest along.
        let frames = before.buttons.map(\.frame).enumerated().map { index, frame in
            index == 5 ? CGRect(x: frame.minX, y: frame.minY, width: frame.width + 30, height: frame.height)
                : index > 5 ? frame.offsetBy(dx: 30, dy: 0) : frame
        }
        let after = try XCTUnwrap(
            before.following(count: 16, frames: frames))
        XCTAssertEqual(MissionControlLabels.sidewaysShift(from: before, to: after, byThumbnails: false), 15)
        XCTAssertNil(MissionControlLabels.sidewaysShift(from: before, to: after, byThumbnails: true))
        let slid = before.offsetBy(dx: -40)
        XCTAssertEqual(MissionControlLabels.sidewaysShift(from: before, to: slid, byThumbnails: true), -40)
    }

    func testThumbnailsMovingOverHalfAPointCountAsMotion() {
        let bar = thumbnailBar()
        XCTAssertFalse(bar.thumbnailsMoved(since: bar))
        XCTAssertFalse(bar.offsetBy(dx: 0.4).thumbnailsMoved(since: bar))
        XCTAssertTrue(bar.offsetBy(dx: 0.6).thumbnailsMoved(since: bar))
        XCTAssertTrue(magnifiedBar.thumbnailsMoved(since: bar))
        XCTAssertTrue(thumbnailBar(count: 15).thumbnailsMoved(since: bar))
    }

    /// A frame is another to within a tolerance when its least x and y, its width and its height each are, the bound
    /// included, either way.
    func testAFrameIsAnotherWithinATolerance() {
        let frame = CGRect(x: 10, y: 20, width: 30, height: 40)
        func nudged(_ field: WritableKeyPath<CGRect, CGFloat>, by distance: CGFloat) -> CGRect {
            var nudged = frame
            nudged[keyPath: field] += distance
            return nudged
        }
        XCTAssertTrue(frame.isWithin(0, of: frame))
        for field in [\CGRect.origin.x, \.origin.y, \.size.width, \.size.height] {
            for distance in [0.5, -0.5] as [CGFloat] {
                XCTAssertTrue(nudged(field, by: distance).isWithin(0.5, of: frame))
                XCTAssertTrue(frame.isWithin(0.5, of: nudged(field, by: distance)))
                XCTAssertFalse(nudged(field, by: distance * 1.5).isWithin(0.5, of: frame))
                XCTAssertFalse(frame.isWithin(0.5, of: nudged(field, by: distance * 1.5)))
            }
        }
    }

    func testAMagnifyingBarsReadingLogsEachThumbnailsLeftEdgeAndWidth() {
        let bar = thumbnailBar(count: 2, widths: [1: 163])
        XCTAssertEqual(MissionControlLabels.thumbnailFrames(of: bar), "display 1 thumbnails 36.5,127.0 170.5,163.0")
    }

    func testOnlyTheHoveredThumbnailsLabelShows() {
        let pointer = CGPoint(x: middle(of: 5, on: magnifiedBar), y: 60)
        let shown = shownLabels(on: magnifiedBar, magnifies: true, pointer: pointer)
        XCTAssertEqual(shown, .only(5))
        XCTAssertEqual(magnifiedBar.captions.filter(shown.shows).map(\.spaceID), ["6"])
    }

    func testTheHoveredThumbnailChangesExactlyAtTheMiddleOfTheGap() {
        let frames = magnifiedBar.buttons.map(\.frame)
        let gapMiddle = (frames[5].maxX + frames[6].minX) / 2
        XCTAssertEqual(DockGeometry.hoveredThumbnail(frames, at: gapMiddle - 0.5), 5)
        XCTAssertEqual(DockGeometry.hoveredThumbnail(frames, at: gapMiddle), 6)
        let before = (frames[4].maxX + frames[5].minX) / 2
        XCTAssertEqual(DockGeometry.hoveredThumbnail(frames, at: before), 5)
        XCTAssertEqual(DockGeometry.hoveredThumbnail(frames, at: before - 0.5), 4)
    }

    /// The strip slides in from the screen's edge, leaving the pointer beyond its end thumbnail: macOS
    /// draws no caption more than half the bar's 25pt gap past it.
    func testPastEitherEndOfTheStripNoThumbnailIsHovered() {
        let frames = magnifiedBar.buttons.map(\.frame)
        XCTAssertNil(DockGeometry.hoveredThumbnail(frames, at: frames[0].minX - 12.5 - 0.5))
        XCTAssertEqual(DockGeometry.hoveredThumbnail(frames, at: frames[0].minX - 12.5), 0)
        XCTAssertEqual(DockGeometry.hoveredThumbnail(frames, at: frames[15].maxX + 12.5 - 0.5), 15)
        XCTAssertNil(DockGeometry.hoveredThumbnail(frames, at: frames[15].maxX + 12.5))
        XCTAssertEqual(shownLabels(on: magnifiedBar, magnifies: true, pointer: CGPoint(x: 10, y: 60)), .none)
    }

    /// 16 thumbnails 127pt wide, 24pt apart, the first at x 73.
    private var barGappedBy24: BarLayout {
        var bar = thumbnailBar()
        for index in bar.buttons.indices {
            bar.buttons[index].frame.origin.x = 73 + CGFloat(index) * (127 + 24)
        }
        return bar
    }

    /// Recorded: the pointer resting at x 70, left of the first thumbnail's edge at 73, had macOS caption it.
    func testTheFirstThumbnailsSpanReachesHalfTheGapPastItsLeftEdge() {
        let bar = barGappedBy24
        let frames = bar.buttons.map(\.frame)
        XCTAssertEqual(shownLabels(on: bar, magnifies: true, pointer: CGPoint(x: 70, y: 60)), .only(0))
        XCTAssertEqual(shownLabels(on: bar, magnifies: true, pointer: CGPoint(x: 40, y: 60)), .none)
        XCTAssertEqual(DockGeometry.hoveredThumbnail(frames, at: 61), 0)
        XCTAssertNil(DockGeometry.hoveredThumbnail(frames, at: 60.5))
    }

    func testTheLastThumbnailsSpanReachesHalfTheGapPastItsRightEdge() {
        let bar = barGappedBy24
        let edge = bar.buttons[15].frame.maxX
        XCTAssertEqual(shownLabels(on: bar, magnifies: true, pointer: CGPoint(x: edge + 3, y: 60)), .only(15))
        XCTAssertEqual(shownLabels(on: bar, magnifies: true, pointer: CGPoint(x: edge + 33, y: 60)), .none)
        let frames = bar.buttons.map(\.frame)
        XCTAssertEqual(DockGeometry.hoveredThumbnail(frames, at: edge + 11.5), 15)
        XCTAssertNil(DockGeometry.hoveredThumbnail(frames, at: edge + 12))
    }

    func testALoneThumbnailsSpanStopsAtItsEdges() {
        let frame = CGRect(x: 73, y: 8, width: 127, height: 77)
        XCTAssertEqual(DockGeometry.hoveredThumbnail([frame], at: 73), 0)
        XCTAssertNil(DockGeometry.hoveredThumbnail([frame], at: 72.5))
        XCTAssertNil(DockGeometry.hoveredThumbnail([frame], at: 200))
    }

    private let frameDuration: TimeInterval = 1.0 / 60
    /// How far the Dock's caption runs ahead of the labels as the hover passes on.
    private let lag = HoverLag.over(captionDelay: DockGeometry().hoverCaptionDelay)
    private var gapMiddleAfterSixth: CGFloat {
        let frames = magnifiedBar.buttons.map(\.frame)
        return (frames[5].maxX + frames[6].minX) / 2
    }

    /// The label `trail` keeps in the frame reaching the screen at `time`, for as many frames as the Dock keeps it.
    private func kept(by trail: HoverTrail, at time: TimeInterval) -> Int? {
        trail.kept(at: time, frameDuration: frameDuration, keptFrames: lag.keptFrames)
    }

    /// The Dock moves its caption at the crossing, so the caption runs ahead of the labels by Spaceman's whole
    /// drawing, two frames, and the labels reach at least three points either side of where the hover passes on.
    func testTheDocksHoverRunsTwoFramesAheadOfTheLabels() {
        XCTAssertEqual(DockGeometry().hoverCaptionDelay, 0)
        XCTAssertEqual(lag, HoverLag(framesBehind: 2, leastReach: 3, keptFrames: 2))
    }

    /// The caption is ahead of the labels by Spaceman's drawing less the host's own delay, never by less than none;
    /// with the host's delay unknown, no label is drawn beside the hovered one.
    func testTheLagIsSpacemansDrawingLessTheHostsCaptionDelay() {
        XCTAssertEqual(HoverLag.drawFrames, 2)
        XCTAssertEqual(HoverLag.over(captionDelay: 1), HoverLag(framesBehind: 1, leastReach: 3, keptFrames: 1))
        XCTAssertEqual(HoverLag.over(captionDelay: 3), HoverLag(framesBehind: 0, leastReach: 3, keptFrames: 0))
        XCTAssertEqual(HoverLag.over(captionDelay: nil), .none)
    }

    /// The least lag shows no label but the hovered one's however fast the pointer, and keeps the one the hover left
    /// only in the frame it left in.
    func testNoLagReachesNoNeighbourAndKeepsTheLeftLabelOnlyInItsFrame() {
        XCTAssertEqual(HoverLag.none.reach(speed: 3000, frameDuration: frameDuration), 0)
        var trail = HoverTrail()
        trail.note(5, overBar: true, at: 0)
        trail.note(6, overBar: true, at: frameDuration)
        XCTAssertEqual(trail.kept(at: frameDuration, frameDuration: frameDuration, keptFrames: 0), 5)
        XCTAssertNil(trail.kept(at: 2 * frameDuration, frameDuration: frameDuration, keptFrames: 0))
    }

    private func shown(at x: CGFloat, speed: CGFloat, keeping kept: Int? = nil) -> ShownLabels {
        shownLabels(on: magnifiedBar, magnifies: true, pointer: CGPoint(x: x, y: 60),
                    reach: lag.reach(speed: speed, frameDuration: frameDuration), keeping: kept)
    }

    /// At 1200pt a second the pointer covers 40pt in two frames: within that of a gap's middle, macOS may caption
    /// either thumbnail by the time the labels reach the screen.
    func testAFastPointerNearAGapsMiddleShowsBothThumbnailsLabels() {
        let gap = gapMiddleAfterSixth
        XCTAssertEqual(shown(at: gap - 10, speed: 1200), .only(5, also: [6]))
        XCTAssertEqual(shown(at: gap + 10, speed: 1200), .only(6, also: [5]))
        XCTAssertEqual(magnifiedBar.captions.filter(shown(at: gap - 10, speed: 1200).shows).map(\.spaceID),
                       ["6", "7"])
        XCTAssertEqual(shown(at: gap - 40.5, speed: 1200), .only(5))
        XCTAssertEqual(shown(at: middle(of: 5, on: magnifiedBar), speed: 1200), .only(5))
    }

    func testAStillPointerShowsOnlyTheHoveredLabelHoweverNearTheGap() {
        XCTAssertEqual(shown(at: gapMiddleAfterSixth - 0.5, speed: 0), .only(5))
        XCTAssertEqual(shown(at: gapMiddleAfterSixth, speed: 0), .only(6))
    }

    func testTheReachScalesWithSpeedAndIsAtLeastThreePoints() {
        XCTAssertEqual(lag.reach(speed: 0, frameDuration: frameDuration), 0)
        XCTAssertEqual(lag.reach(speed: 30, frameDuration: frameDuration), 3)
        XCTAssertEqual(lag.reach(speed: 600, frameDuration: frameDuration), 20, accuracy: 0.001)
        XCTAssertEqual(lag.reach(speed: 1200, frameDuration: frameDuration), 40, accuracy: 0.001)
        XCTAssertEqual(lag.reach(speed: 600, frameDuration: 1.0 / 120), 10, accuracy: 0.001)
        let gap = gapMiddleAfterSixth
        XCTAssertEqual(shown(at: gap - 2.5, speed: 30), .only(5, also: [6]))
        XCTAssertEqual(shown(at: gap - 3, speed: 30), .only(5))
        XCTAssertEqual(shown(at: gap - 19.5, speed: 600), .only(5, also: [6]))
        XCTAssertEqual(shown(at: gap - 20.5, speed: 600), .only(5))
    }

    /// A pointer so fast its reach spans a whole thumbnail covers the gaps either side of it.
    func testAReachOverBothGapsShowsTheThumbnailsBesideEach() {
        XCTAssertEqual(shown(at: middle(of: 5, on: magnifiedBar), speed: 3000), .only(5, also: [4, 6]))
    }

    /// The hover moving from the sixth thumbnail to the seventh, then the pointer far past the gap: the sixth's label
    /// stays in the frame of the crossing and the two after, then goes.
    func testTheLabelTheHoverLeftIsKeptForExactlyTwoFramesAfterTheCrossing() {
        var trail = HoverTrail()
        trail.note(5, overBar: true, at: 0)
        XCTAssertNil(kept(by: trail, at: 0))
        trail.note(6, overBar: true, at: frameDuration)
        let farPast = middle(of: 6, on: magnifiedBar)
        let shownByFrame = (1...5).map { frame in
            shown(at: farPast, speed: 0,
                  keeping: kept(by: trail, at: Double(frame) * frameDuration))
        }
        XCTAssertEqual(shownByFrame, [.only(6, also: [5]), .only(6, also: [5]), .only(6, also: [5]), .only(6),
                                      .only(6)])
    }

    func testTheHoverLeavingTheBarKeepsNoLabel() {
        var trail = HoverTrail()
        trail.note(5, overBar: true, at: 0)
        trail.note(nil, overBar: false, at: frameDuration)
        XCTAssertNil(kept(by: trail, at: frameDuration))
        trail.note(nil, overBar: false, at: 2 * frameDuration)
        trail.note(6, overBar: true, at: 3 * frameDuration)
        XCTAssertNil(kept(by: trail, at: 3 * frameDuration))
    }

    /// On a host whose bar has gaps in which none is hovered, the hover leaving a thumbnail for one keeps its label
    /// as it would moving on to the next thumbnail, then lets it go.
    func testTheHoverLeavingAThumbnailForAGapOfTheBarKeepsItsLabel() {
        var trail = HoverTrail()
        trail.note(5, overBar: true, at: 0)
        trail.note(nil, overBar: true, at: frameDuration)
        XCTAssertEqual(kept(by: trail, at: 3 * frameDuration), 5)
        XCTAssertNil(kept(by: trail, at: 4 * frameDuration))
    }

    /// The hover crossing a gap from the sixth thumbnail onto the seventh keeps the sixth's label for the frames
    /// after it left the sixth, not only while in the gap.
    func testTheHoverCrossingAGapOntoTheNextThumbnailKeepsTheOneItLeft() {
        var trail = HoverTrail()
        trail.note(5, overBar: true, at: 0)
        trail.note(nil, overBar: true, at: frameDuration)
        trail.note(6, overBar: true, at: 2 * frameDuration)
        XCTAssertEqual(kept(by: trail, at: 3 * frameDuration), 5)
        XCTAssertNil(kept(by: trail, at: 4 * frameDuration))
    }

    /// On a host whose bar has gaps in which none is hovered, the pointer in one shows no thumbnail's label but those
    /// beside a point within reach where the hover passes on, and the one just left; off the bar, none.
    func testThePointerBetweenPicturesShowsOnlyTheLabelsNearOrJustLeft() {
        let gapped = SpyGeometry()
        gapped.hover = { _, pointer in pointer.y > 200 ? .off : .over(nil) }
        gapped.hoverPasses = { _ in [HoverPass(x: 100, from: 5, to: nil), HoverPass(x: 140, from: nil, to: 6)] }
        func shown(at x: CGFloat, y: CGFloat = 60, keeping kept: Int? = nil) -> ShownLabels {
            ShownLabels.on(magnifiedBar, geometry: gapped, magnifies: true, pointer: CGPoint(x: x, y: y), reach: 10,
                           keeping: kept)
        }
        XCTAssertEqual(shown(at: 105), .only(nil, also: [5]))
        XCTAssertEqual(shown(at: 120), .only(nil))
        XCTAssertEqual(shown(at: 120, keeping: 5), .only(nil, also: [5]))
        XCTAssertEqual(shown(at: 135), .only(nil, also: [6]))
        XCTAssertEqual(shown(at: 105, y: 300, keeping: 5), .none)
        XCTAssertTrue(shown(at: 120).isOverBar)
        XCTAssertFalse(shown(at: 120, y: 300).isOverBar)
        XCTAssertNil(shown(at: 105).hovered)
        XCTAssertEqual(magnifiedBar.captions.filter(shown(at: 105).shows).map(\.spaceID), ["6"])
    }

    func testThePointersSpeedComesFromItsLastFewFramesAndFallsToNoneAtRest() {
        var pace = PointerPace()
        XCTAssertEqual(pace.speed, 0)
        for (frame, x) in [100, 110, 120].enumerated() {
            pace.note(CGPoint(x: CGFloat(x), y: 60), at: Double(frame) * frameDuration)
        }
        XCTAssertEqual(pace.speed, 600, accuracy: 0.001)
        for frame in 3...6 { pace.note(CGPoint(x: 120, y: 60), at: Double(frame) * frameDuration) }
        XCTAssertEqual(pace.speed, 0)
        pace.note(CGPoint(x: 200, y: 60), at: 7 * frameDuration)
        pace.note(nil, at: 8 * frameDuration)
        XCTAssertEqual(pace.speed, 0)
    }

    func testTheRecordingListsEveryLabelShown() {
        let bar = magnifiedBar
        XCTAssertEqual(MissionControlLabels.shownRecord(bar: bar, shown: .only(9, also: [8])), "display 1 hovered 9+10")
        XCTAssertEqual(MissionControlLabels.shownRecord(bar: bar, shown: .only(4)), "display 1 hovered 5")
        XCTAssertEqual(MissionControlLabels.shownRecord(bar: bar, shown: .all), "display 1 all")
        XCTAssertEqual(MissionControlLabels.shownRecord(bar: bar, shown: .none), "display 1 none")
        XCTAssertEqual(MissionControlLabels.shownRecord(bar: bar, shown: .only(nil)), "display 1 between")
        XCTAssertEqual(MissionControlLabels.shownRecord(bar: bar, shown: .only(nil, also: [8])), "display 1 between 9")
    }

    func testWithThePointerOffAMagnifyingBarNoLabelShows() {
        let x = middle(of: 5, on: magnifiedBar)
        XCTAssertEqual(shownLabels(on: magnifiedBar, magnifies: true, pointer: CGPoint(x: x, y: 146)), .only(5))
        XCTAssertEqual(shownLabels(on: magnifiedBar, magnifies: true, pointer: CGPoint(x: x, y: 146.5)), .none)
        XCTAssertEqual(shownLabels(on: magnifiedBar, magnifies: true, pointer: nil), .none)
        XCTAssertTrue(magnifiedBar.captions.filter(ShownLabels.none.shows).isEmpty)
    }


    // MARK: - Caption strips

    private let rowLeft = (20, 30, 90)
    private let rowRight = (80, 60, 170)

    /// The bar's colour `x` points across the 400pt row, blending from `rowLeft` to `rowRight`.
    private func rowColor(at x: CGFloat) -> (Int, Int, Int) {
        func mix(_ left: Int, _ right: Int) -> Int { Int((CGFloat(left) + CGFloat(right - left) * x / 400).rounded()) }
        return (mix(rowLeft.0, rowRight.0), mix(rowLeft.1, rowRight.1), mix(rowLeft.2, rowRight.2))
    }

    private func textAttributes(alpha: CGFloat = 1) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: 14),
         NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(textColor).copy(alpha: alpha) ?? 0]
    }

    /// A 2x capture of a magnifying bar's caption row, 400x60pt: bar blending across the screen and, unless
    /// `caption` is false, "Desktop 9" on a baseline 50pt down, its ink centred at x = 300 or its advance at
    /// `advanceCentre`; in a pill when `inPill`. With `ghostAt`, "Desktop 8" fading out there.
    private func magnifyingRow(
        caption: Bool = true, inPill: Bool = false, advanceCentre: CGFloat? = nil, ghostAt: CGFloat? = nil
    ) throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 800, height: 120, bitsPerComponent: 8, bytesPerRow: 800 * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: 2, y: 2)
        for x in 0..<800 {
            context.setFillColor(cgColor(rowColor(at: (CGFloat(x) + 0.5) / 2)))
            context.fill(CGRect(x: CGFloat(x) / 2, y: 0, width: 0.5, height: 60))
        }
        let baseline: CGFloat = 10  // 50pt down from the top, measured from the bottom
        if let ghostAt {
            let ghost = CTLineCreateWithAttributedString(
                NSAttributedString(string: "Desktop 8", attributes: textAttributes(alpha: 0.7)))
            context.textPosition = CGPoint(x: ghostAt - CTLineGetBoundsWithOptions(ghost, .useGlyphPathBounds).midX,
                                           y: baseline)
            CTLineDraw(ghost, context)
        }
        guard caption else { return try XCTUnwrap(context.makeImage()) }
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: "Desktop 9", attributes: textAttributes()))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let left = advanceCentre.map { $0 - CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) / 2 }
            ?? 300 - ink.midX
        if inPill {
            let pill = CGRect(x: left + ink.minX - 11.5, y: baseline - 7, width: ink.width + 23,
                              height: 24)
            context.setFillColor(cgColor(pillColor))
            context.addPath(CGPath(roundedRect: pill, cornerWidth: 6, cornerHeight: 6, transform: nil))
            context.fillPath()
        }
        context.textPosition = CGPoint(x: left, y: baseline)
        CTLineDraw(line, context)
        return try XCTUnwrap(context.makeImage())
    }

    /// The Dock puts the hovered caption's centre 45pt down, under the middle of its thumbnail at x = 300, two
    /// thumbnails `maxWidth` wide; its text sits on a baseline 50pt down. The bar's top is at `barTop`.
    private func hoveredInRow(barTop: CGFloat = 0, maxWidth: CGFloat = 260) -> CaptionToMatch {
        CaptionToMatch(key: "row", centre: CGPoint(x: 300, y: 45), barTop: barTop, barBottom: 58, maxWidth: maxWidth,
                       covers: "Desktop 9", name: "")
    }

    private func capturedRow(
        _ image: CGImage, hovered: CaptionToMatch? = nil
    ) -> MissionControlCaptionLook.StripCapture {
        MissionControlCaptionLook.strip(in: image, origin: .zero, scale: 2, hovered: hovered ?? hoveredInRow(),
                                        background: "hills")
    }

    private func stripOfRow(_ image: CGImage, hovered: CaptionToMatch? = nil) throws -> CaptionStrip {
        let captured = capturedRow(image, hovered: hovered)
        if case .strip(let strip, _) = captured { return strip }
        return try XCTUnwrap(nil as CaptionStrip?, "no strip: \(captured)")
    }

    private func missOfRow(_ image: CGImage, hovered: CaptionToMatch? = nil) -> String? {
        if case .missed(let reason, _) = capturedRow(image, hovered: hovered) { return reason }
        return nil
    }

    private func components(_ color: CGColor) throws -> (Int, Int, Int) {
        let srgb = try XCTUnwrap(color.converted(
            to: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), intent: .defaultIntent, options: nil))
        let parts = try XCTUnwrap(srgb.components)
        return (Int((parts[0] * 255).rounded()), Int((parts[1] * 255).rounded()), Int((parts[2] * 255).rounded()))
    }

    func testAStripIsTheCaptionRowAcrossTheScreenWithItsOneCaptionErased() throws {
        let row = try magnifyingRow()
        let strip = try stripOfRow(row)
        // 18pt above the baseline and 8pt below, across the whole capture, its top below the screen's.
        XCTAssertEqual(strip.image.width, 800)
        XCTAssertEqual(strip.top, 32, accuracy: 0.01)
        XCTAssertEqual(strip.height, 26, accuracy: 0.01)
        XCTAssertEqual(strip.baseline, 18, accuracy: 0.01)
        let pixels = try pixels(strip.image)
        // Through the native text, 4pt above the baseline: bar, as it blends there.
        for x in stride(from: 262, through: 338, by: 4) {
            assertColor(pixels[28][x * 2], rowColor(at: CGFloat(x) + 0.25))
        }
        // Away from the caption the strip is the capture itself.
        let captured = try self.pixels(row)
        for x in [0, 300, 799] {
            XCTAssertTrue(pixels[0][x] == captured[64][x] && pixels[51][x] == captured[115][x])
        }
    }

    func testAStripMeasuresItsCaptionsText() throws {
        let strip = try stripOfRow(try magnifyingRow())
        XCTAssertEqual(strip.text.fontSize, 14, accuracy: 0.25)
        assertColor(try components(strip.text.color), textColor)
    }

    /// macOS draws no pill on a magnifying bar; anything like one round the caption captured is erased with it.
    func testAStripErasesAnythingLikeAPillRoundItsCaption() throws {
        let strip = try stripOfRow(try magnifyingRow(inPill: true))
        assertColor(try pixels(strip.image)[strip.image.height / 2][520], rowColor(at: 260.25))
    }

    func testARowWithNoCaptionGivesNoStrip() throws {
        XCTAssertNotNil(missOfRow(try magnifyingRow(caption: false)))
    }

    /// A neighbour's caption caught fading out would be baked into the strip.
    func testTextLeftBesideTheCaptionRejectsTheStrip() throws {
        XCTAssertEqual(missOfRow(try magnifyingRow(ghostAt: 120)), "text left beside the caption")
    }

    /// Further off than a neighbour's caption can be, text is a steady feature of the row: it would reject every strip.
    func testTextIsLookedForOnlyTwoThumbnailsWidthsEitherSideOfTheCaption() throws {
        let narrow = hoveredInRow(maxWidth: 100)
        XCTAssertEqual(missOfRow(try magnifyingRow(ghostAt: 200), hovered: narrow), "text left beside the caption")
        XCTAssertNotNil(try stripOfRow(try magnifyingRow(ghostAt: 120), hovered: narrow))
    }

    /// A capture rejected for what was left beside the caption still saw the bar beside it, and where the caption sat.
    func testACaptureRejectedForTextBesideTheCaptionStillSeesTheBarAndTheCaption() throws {
        guard case .missed(_, let seen) = capturedRow(try magnifyingRow(advanceCentre: 300, ghostAt: 120)), let seen
        else { return XCTFail("nothing seen") }
        assertColor(try components(try XCTUnwrap(seen.barColor)), rowColor(at: 300))
        assertColor(try components(seen.textColor), textColor)
        XCTAssertEqual(seen.baseline, 50, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(seen.lineOffset), 0, accuracy: 0.5)
    }

    /// The overlay draws the labels with the bar's top lifted by the bar's retraction, so depths measured from the
    /// screen's top would lift a bar resting a little short of fully in twice.
    func testAStripsDepthsAreMeasuredFromTheBarsTopWhereTheOverlayPutsIt() throws {
        XCTAssertEqual(CaptionStrips.depthTop(of: thumbnailBar(), geometry: geometry), primary.minY)
        let short = bar(primary, height: 146, retraction: 0.03, [caption(3, "Docs")])
        XCTAssertEqual(
            CaptionStrips.depthTop(of: short, geometry: geometry), primary.minY - 0.03 * 146, accuracy: 0.001)
        let strip = try stripOfRow(try magnifyingRow(), hovered: hoveredInRow(barTop: -4))
        XCTAssertEqual(strip.top, 36, accuracy: 0.01)
    }

    /// macOS centres the line of text on the thumbnail, by its advance: where its ink falls differs by caption.
    func testAStripMeasuresWhereMacOSCentresTheLineAndPlacesOtherCaptionsBy() throws {
        let strip = try stripOfRow(try magnifyingRow(advanceCentre: 303))
        XCTAssertEqual(strip.lineOffset, 3, accuracy: 0.5)
        let offset = MissionControlCaptionLook.inkOffset(of: "Desktop 12", size: 14)
        XCTAssertEqual(strip.inkCentre(underThumbnailAt: 500, inkOffset: offset), 500 + strip.lineOffset + offset)
    }

    func testACaptionFarOffItsThumbnailsMiddleWasCaughtMovingAndGivesNoStrip() throws {
        XCTAssertEqual(missOfRow(try magnifyingRow(advanceCentre: 312))?.hasSuffix("off its thumbnail's middle"), true)
    }

    func testTheBarsColourIsMeasuredBesideEachCaption() throws {
        let looks = try matchSyntheticBar()
        assertColor(try components(try XCTUnwrap(looks["other"]?.barColor)), barColor)
        assertColor(try components(try XCTUnwrap(looks["current"]?.barColor)), barColor)
    }

    /// A strip 400pt across at 2x, `height` points tall, over `background`, its text in `text`.
    private func strip(
        height: CGFloat = 26, background: String = "hills", text: (Int, Int, Int)? = nil, lineOffset: CGFloat = 0.5
    ) throws -> CaptionStrip {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 800, height: Int(height * 2), bitsPerComponent: 8, bytesPerRow: 800 * 4,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(cgColor(barColor))
        context.fill(CGRect(x: 0, y: 0, width: 800, height: Int(height * 2)))
        return CaptionStrip(
            image: try XCTUnwrap(context.makeImage()), scale: 2, top: 116, baseline: 18, lineOffset: lineOffset,
            text: CaptionStrip.TextStyle(fontSize: 14, color: cgColor(text ?? textColor)), background: background)
    }

    func testAStripIsCroppedWhereTheLabelIsDrawnOnWholePixels() throws {
        let strip = try strip()
        let layout = StripFace.Layout(size: CGSize(width: 80, height: 26), nameFrame: .zero)
        let placed = strip.placement(centreX: 300.3, layout: layout, screenLeft: 0)
        XCTAssertEqual(placed.left, 260.5)
        XCTAssertEqual(placed.crop.minX * 800, 521, accuracy: 0.001)
        XCTAssertEqual(placed.crop.width * 800, 160, accuracy: 0.001)
        XCTAssertEqual(placed.crop.minY, 0)
        XCTAssertEqual(placed.crop.height, 1)
        // The label moves with its thumbnail, and the part of the strip behind it with it.
        let moved = strip.placement(centreX: 310.3, layout: layout, screenLeft: 0)
        XCTAssertEqual(moved.crop.minX * 800, 541, accuracy: 0.001)
        // On a screen further right, the same part of its own strip.
        let right = strip.placement(centreX: 2860.3, layout: layout, screenLeft: 2560)
        XCTAssertEqual(right.left, 2820.5)
        XCTAssertEqual(right.crop, placed.crop)
    }

    func testAStripLabelHidesTheNativeCaptionAndSitsOnTheBaseline() throws {
        let strip = try strip()
        let name = try XCTUnwrap(NameImage.render("Mail", style: strip.text, scale: 2))
        let covers = MissionControlCaptionLook.inkBounds(of: "Desktop 9", size: 14).width
        let layout = strip.layout(name: name, coversWidth: covers)
        // As wide as a pill round "Desktop 9", which is wider than "Mail", would be, and over 2 pixels more either
        // side, on whole pixels.
        func width(holding ink: CGFloat) -> CGFloat { ((ink + 23 + 2.5) * 2).rounded(.up) / 2 }
        XCTAssertEqual(layout.size.width, width(holding: covers), accuracy: 0.001)
        XCTAssertEqual(layout.size.height, 26)
        XCTAssertEqual(layout.nameFrame.minX + name.inkMidX, layout.size.width / 2, accuracy: 0.25)
        XCTAssertEqual(layout.nameFrame.minY + name.baseline, 18, accuracy: 0.25)
        // Each caption's own native text: a wider one widens the label.
        let wider = MissionControlCaptionLook.inkBounds(of: "Desktop 16", size: 14).width
        XCTAssertGreaterThan(strip.layout(name: name, coversWidth: wider).size.width, layout.size.width)
        // A name wider than the native caption widens the label to hold it.
        let long = try XCTUnwrap(NameImage.render("A much longer name", style: strip.text, scale: 2))
        XCTAssertEqual(strip.layout(name: long, coversWidth: covers).size.width, width(holding: long.inkWidth),
                       accuracy: 0.001)
    }

    /// The current space's label cut into the foot of its thumbnail's border, more as the thumbnail grew: filmed, the
    /// strip ran from 118pt below the bar's top, the border, at its largest, to 122pt.
    func testAPlateStartsBelowTheThumbnailAboveItAndTheCurrentSpacesBorder() throws {
        let screen = CGSize(width: 2560, height: 1440)
        func ceiling(_ width: CGFloat, current: Bool) -> CGFloat {
            geometry.plateCeiling(underThumbnailWidth: width, barHeight: 146, screen: screen, current: current)
        }
        let fixture = try strip()
        let strip = CaptionStrip(image: fixture.image, scale: 2, top: 118, baseline: 18, lineOffset: 0,
                                 text: fixture.text, background: fixture.background)
        let name = try XCTUnwrap(NameImage.render("SpaceMan", style: strip.text, scale: 2))
        let covers = MissionControlCaptionLook.inkBounds(of: "Desktop 15", size: 14).width
        let whole = strip.layout(name: name, coversWidth: covers, ceiling: ceiling(126.7, current: true))
        XCTAssertEqual(whole.cut, 0)
        XCTAssertEqual(whole.size.height, 26)
        let cut = strip.layout(name: name, coversWidth: covers, ceiling: ceiling(160, current: true))
        XCTAssertEqual(strip.top + cut.cut, 123)
        XCTAssertEqual(cut.size.height, 21)
        XCTAssertEqual(cut.size.width, whole.size.width)
        // The name stays on the captions' baseline, 136pt down, and the plate still covers macOS's caption's ink,
        // filmed 127-140pt down.
        XCTAssertEqual(strip.top + cut.cut + cut.nameFrame.minY + name.baseline, 136, accuracy: 0.25)
        XCTAssertLessThan(strip.top + cut.cut, 127)
        XCTAssertGreaterThan(strip.top + cut.cut + cut.size.height, 140)
        // The strip behind it is cut as far down.
        let placed = strip.placement(centreX: 300, layout: cut, screenLeft: 0)
        XCTAssertEqual(placed.crop.minY, 5 / 26, accuracy: 0.0001)
        XCTAssertEqual(placed.crop.maxY, 1, accuracy: 0.0001)
    }

    /// A layer shows the part of a strip a face crops, the top of the strip being the top of the image.
    func testALayerShowsTheStripBelowItsCut() throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        func context(_ height: Int) throws -> CGContext {
            try XCTUnwrap(CGContext(data: nil, width: 4, height: height, bitsPerComponent: 8, bytesPerRow: 16,
                                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        }
        let drawing = try context(52)
        drawing.setFillColor(cgColor((0, 0, 255)))
        drawing.fill(CGRect(x: 0, y: 0, width: 4, height: 52))
        drawing.setFillColor(cgColor((255, 0, 0)))
        drawing.fill(CGRect(x: 0, y: 42, width: 4, height: 10))
        let image = try XCTUnwrap(drawing.makeImage())
        let face = StripFace(strip: image, crop: CGRect(x: 0, y: 10.0 / 52, width: 1, height: 42.0 / 52), name: image,
                             layout: StripFace.Layout(size: CGSize(width: 4, height: 42), nameFrame: .zero, cut: 10))
        let layer = CALayer()
        layer.contents = image
        layer.contentsGravity = .resize
        layer.contentsRect = face.contentsRect
        layer.frame = CGRect(x: 0, y: 0, width: 4, height: 42)
        let shown = try context(42)
        layer.render(in: shown)
        let pixels = try XCTUnwrap(shown.data).assumingMemoryBound(to: UInt8.self)
        for row in [0, 20, 41] {
            XCTAssertEqual(pixels[row * 16], 0, "red in row \(row) from the top")
            XCTAssertEqual(pixels[row * 16 + 2], 255, "no blue in row \(row) from the top")
        }
    }

    func testANameIsRenderedInItsTextStyle() throws {
        let name = try XCTUnwrap(NameImage.render("Mail", style: .init(fontSize: 14, color: cgColor(textColor)),
                                                  scale: 2))
        XCTAssertEqual(name.inkWidth, MissionControlCaptionLook.inkBounds(of: "Mail", size: 14).width, accuracy: 0.01)
        XCTAssertEqual(CGFloat(name.image.width), name.size.width * 2)
        let brightest = try pixels(name.image).joined().max { $0.0 + $0.1 + $0.2 < $1.0 + $1.1 + $1.2 }
        assertColor(try XCTUnwrap(brightest), textColor)
    }

    // MARK: Strips that agree

    func testStripsAgreeOnTextOfTheSameSizeAndColourCentredAlike() throws {
        let strip = try strip()
        XCTAssertTrue(strip.agrees(with: try self.strip(text: (241, 242, 250))))
        XCTAssertFalse(strip.agrees(with: try self.strip(text: (200, 200, 210))))
        // Caught as the thumbnails moved, a caption is measured off its centre.
        XCTAssertTrue(strip.agrees(with: try self.strip(lineOffset: 1.5)))
        XCTAssertFalse(strip.agrees(with: try self.strip(lineOffset: 1.6)))
        XCTAssertFalse(strip.agrees(with: try self.strip(lineOffset: -0.6)))
        let bigger = CaptionStrip(
            image: strip.image, scale: 2, top: 116, baseline: 18, lineOffset: 0.5,
            text: .init(fontSize: 15, color: cgColor(textColor)), background: "hills")
        XCTAssertFalse(strip.agrees(with: bigger))
    }

    // MARK: Style before a caption is measured

    private let namesRowText = (230, 230, 240)

    func testUntilACaptionIsMeasuredLabelsTakeTheNativeTextInTheColourMeasuredOnTheScreen() throws {
        let style = CaptionStrip.style(of: nil, measured: CaptionLooks.Colors(text: cgColor(namesRowText)))
        XCTAssertEqual(style.fontSize, 14)
        assertColor(try components(style.color), namesRowText)
    }

    func testWithNothingMeasuredLabelsAreWhite() throws {
        let style = CaptionStrip.style(of: nil, measured: CaptionLooks.Colors())
        assertColor(try components(style.color), (255, 255, 255))
    }

    func testAStripsOwnTextIsUsedOnceMeasured() throws {
        let strip = try strip()
        XCTAssertEqual(CaptionStrip.style(of: strip, measured: CaptionLooks.Colors(text: cgColor(namesRowText))),
                       strip.text)
    }

    func testColoursMeasuredOnAScreenComeFromItsBarAtThatHeightFirstThenTheNamesRow() throws {
        var looks = CaptionLooks()
        let names = mainBar
        let expanded = bar(primary, height: 146, [caption(3, "Docs")])
        func colored(_ text: (Int, Int, Int), bar: (Int, Int, Int)) throws -> NativeCaptionLook {
            var made = try look(top: 7.5)
            made.textColor = cgColor(text)
            made.barColor = cgColor(bar)
            return made
        }
        let namesLooks = [CaptionLooks.keys(bar: names, caption: mail).exact:
                            try colored(namesRowText, bar: (10, 10, 40))]
        _ = looks.finish(looks.capture(of: [names], attempt: 1), CaptionLooks.Result(found: namesLooks), movedOn: [])
        var colors = looks.measuredColors(onScreen: primaryKey, height: 146)
        assertColor(try components(try XCTUnwrap(colors.text)), namesRowText)
        assertColor(try components(try XCTUnwrap(colors.bar)), (10, 10, 40))
        let expandedLooks = [CaptionLooks.keys(bar: expanded, caption: caption(3, "Docs")).exact:
                                try colored(textColor, bar: barColor)]
        _ = looks.finish(looks.capture(of: [expanded], attempt: 1), CaptionLooks.Result(found: expandedLooks),
                         movedOn: [])
        colors = looks.measuredColors(onScreen: primaryKey, height: 146)
        assertColor(try components(try XCTUnwrap(colors.text)), textColor)
        assertColor(try components(try XCTUnwrap(colors.bar)), barColor)
        XCTAssertNil(looks.measuredColors(onScreen: builtInKey, height: 146).text)
    }

    // MARK: Strips kept and captured

    private let primaryInfo = ScreenInfo(frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), displayID: 1,
                                         uuid: "PRIMARY", scale: 2)

    /// Strips in a session with the primary screen showing `background`.
    private func strips(background: String = "hills") -> CaptionStrips {
        var strips = CaptionStrips()
        strips.beginSession(backgrounds: [primaryKey: background], screens: [primaryInfo])
        return strips
    }

    private var magnifiedKey: String { BarKey.strip(display: "PRIMARY", screen: primary.size, barHeight: 146) }

    /// The magnified bar drawn at `time` with the thumbnail at `place` hovered, measured to have `colors`.
    @discardableResult
    private func drawn(_ strips: inout CaptionStrips, hovered place: Int?, at time: TimeInterval,
                       colors: CaptionLooks.Colors = CaptionLooks.Colors()) -> StripDrawing {
        strips.drawing(for: magnifiedBar, hovered: place, colors: { colors }, at: time)
    }

    /// A capture of the magnified bar's strip with the thumbnail at `place` hovered, and everything steady, since
    /// `since`, at `time`.
    private func capture(_ strips: inout CaptionStrips, hovered place: Int = 5, since: TimeInterval = 10,
                         at time: TimeInterval = 10.2) -> CaptionStrips.Capture? {
        drawn(&strips, hovered: place, at: since)
        return due(strips, hovered: place, at: time, steadySince: since)
    }

    /// The capture due of the magnified bar's strip, with the thumbnail at `place` hovered, at `time`.
    private func due(_ strips: CaptionStrips, hovered place: Int = 5, at time: TimeInterval,
                     steadySince: TimeInterval = 9) -> CaptionStrips.Capture? {
        strips.capture(key: magnifiedKey, hovered: place, thumbnail: magnifiedBar.buttons[place].frame, at: time,
                       steadySince: steadySince)
    }

    /// What a capture saw of the hovered caption: the bar beside it in `bar`, its baseline 133pt below the bar's top,
    /// and its line 1pt right of its thumbnail's middle.
    private func sighting(bar: (Int, Int, Int)?) -> CaptionSighting {
        CaptionSighting(barColor: bar.map(cgColor), textColor: cgColor(textColor), baseline: 133, lineOffset: 1)
    }

    func testAStripIsKeptByDisplayScreenSizeAndBarHeightWhateverTheNumberOfThumbnails() {
        XCTAssertEqual(BarKey.strip(display: "PRIMARY", screen: primary.size, barHeight: 146.4),
                       "PRIMARY-2560x1440-146")
        var strips = strips()
        XCTAssertEqual(strips.key(for: magnifiedBar), magnifiedKey)
        XCTAssertEqual(strips.key(for: thumbnailBar(count: 17)), magnifiedKey)
        XCTAssertNotEqual(strips.key(for: thumbnailBar(height: 150)), magnifiedKey)
        XCTAssertNil(strips.key(for: thumbnailBar(on: builtIn)))
    }

    /// The first hover after launch, with a strip kept on disk: every thumbnail's label is drawn from it at once.
    func testAMagnifyingBarsCaptionsAreDrawnFromItsStripWithNoCaptureOfTheirOwn() throws {
        var strips = strips()
        strips.adopt([magnifiedKey: try strip()])
        let drawing = drawn(&strips, hovered: 5, at: 10)
        var looks = CaptionLooks()
        for caption in magnifiedBar.captions {
            let source = MissionControlLabels.lookSource(
                for: caption, on: magnifiedBar, strip: drawing, leaving: nil, looks: &looks)
            guard case .strip(let strip) = source else { return XCTFail("\(caption.covers) not drawn from the strip") }
            XCTAssertEqual(strip.background, "hills")
        }
    }

    /// Labels riding the grow from the names wear the names row's looks until they land. Looks are kept by bar
    /// height: none is ever captured at a magnifying bar's, so looked for there they never come.
    func testALabelRidingTheGrowOntoAMagnifyingBarWearsItsNamesRowLook() throws {
        let names = thumbnailBar(height: 40)
        var looks = CaptionLooks()
        _ = looks.finish(looks.capture(of: [names], attempt: 1),
                         CaptionLooks.Result(found: try found(names.captions, on: names)), movedOn: [])
        for kept in [nil, try strip()] {
            var strips = strips()
            if let kept { strips.adopt([magnifiedKey: kept]) }
            let drawing = drawn(&strips, hovered: 5, at: 10)
            for (caption, leaving) in zip(magnifiedBar.captions, names.captions) {
                let source = MissionControlLabels.lookSource(
                    for: caption, on: magnifiedBar, strip: drawing, leaving: (names, leaving), looks: &looks)
                guard case .riding(let worn, let from, let onto) = source
                else { return XCTFail("\(caption.covers) riding the grow drawn as \(source)") }
                XCTAssertTrue(worn.exact)
                XCTAssertEqual(worn.look.plain?.top, 7.5)
                XCTAssertEqual(from, leaving.centre)
                XCTAssertTrue(onto?.image === kept?.image)
            }
        }
    }

    // MARK: Riding the grow

    /// macOS's captions ride the grow down from the names sooner than the thumbnails grow. Filmed in three
    /// expansions, their depth in points of the 112pt ride, by seconds after Spaceman saw the pointer in the bar:
    /// the labels ride with them, to within 4.5pt.
    func testLabelsRideTheGrowAsMacOSsCaptionsDo() {
        let timing = DockMotion.growCaptions
        let filmed: [[(TimeInterval, CGFloat)]] = [
            [(0.050, 2), (0.067, 13), (0.084, 22), (0.100, 33), (0.117, 44), (0.134, 57), (0.150, 70), (0.167, 82),
             (0.217, 107), (0.234, 110)],
            [(0.034, 1), (0.050, 5), (0.067, 18), (0.084, 28), (0.100, 39), (0.117, 52), (0.134, 65), (0.150, 77),
             (0.167, 88), (0.184, 98), (0.200, 105), (0.217, 109)],
            [(0.050, 3), (0.067, 15), (0.084, 25), (0.100, 36), (0.117, 48), (0.134, 60), (0.150, 73), (0.167, 85),
             (0.184, 96), (0.200, 103), (0.217, 108), (0.234, 111)],
        ]
        for expansion in filmed {
            for (time, depth) in expansion {
                XCTAssertEqual(112 * timing.progress(at: time, from: 0), depth, accuracy: 4.5, "at \(time)s")
            }
        }
        XCTAssertEqual(timing.progress(at: 0.017, from: 0), 0)
        XCTAssertEqual(timing.end(from: 0), 0.241, accuracy: 0.001)
        // The thumbnails' timing, which the labels took before, is a quarter of the way behind at 0.1s.
        XCTAssertLessThan(Double(DockMotion.expand.progress(at: 0.100, from: 0)), 0.15)
    }

    /// The labels sat on the names for two frames as macOS's captions rode down, then jumped after them: the ride
    /// waited for the thumbnails to start growing, and its first frame reached the screen a frame late. It starts
    /// two frames before the captions move, with the Dock's report; without it, a frame later on an earlier
    /// expansion's; with neither, the report is awaited until the thumbnails grow.
    func testTheRideStartsBeforeMacOSsCaptionsMove() {
        let frame = 1.0 / 60
        func start(at ms: Double, reported: Bool = true, known: Bool = true) -> MissionControlLabels.GrowStart {
            MissionControlLabels.growStart(at: 10 + ms / 1000, frameDuration: frame, entered: 10,
                                           reported: reported, known: known, magnifies: true, motion: dockGrow)
        }
        let rides = DockMotion.growCaptions.delay * 1000, frameMs = frame * 1000
        XCTAssertEqual(start(at: rides - 2 * frameMs - 1), .wait)
        XCTAssertEqual(start(at: rides - 2 * frameMs + 0.01), .start)
        XCTAssertEqual(start(at: rides - 2 * frameMs + 0.01, reported: false), .wait)
        XCTAssertEqual(start(at: rides - frameMs + 0.01, reported: false), .start)
        XCTAssertEqual(start(at: rides - frameMs + 0.01, reported: false, known: false), .wait)
        let grows = DockMotion.expand.delay * 1000
        XCTAssertEqual(start(at: grows - frameMs - 1, reported: false, known: false), .wait)
        XCTAssertEqual(start(at: grows - frameMs + 0.01, reported: false, known: false), .giveUp)
        XCTAssertEqual(start(at: grows - frameMs + 0.01, known: false), .start)
    }

    /// The captions' ride was fitted on magnifying bars only. Onto a bar that doesn't magnify, or isn't known to,
    /// started on it the labels wore the thumbnails' looks for four frames while still held on the names: the grow
    /// starts the frame before the thumbnails grow, with the Dock's report or an earlier expansion's places alike.
    func testTheGrowOntoABarNotKnownToMagnifyStartsAsTheThumbnailsGrow() {
        let frame = 1.0 / 60
        func start(at ms: Double, reported: Bool = true, known: Bool = true) -> MissionControlLabels.GrowStart {
            MissionControlLabels.growStart(at: 10 + ms / 1000, frameDuration: frame, entered: 10,
                                           reported: reported, known: known, magnifies: false, motion: dockGrow)
        }
        let rides = DockMotion.growCaptions.delay * 1000, grows = DockMotion.expand.delay * 1000
        let frameMs = frame * 1000
        XCTAssertEqual(start(at: rides - 2 * frameMs + 0.01), .wait)
        XCTAssertEqual(start(at: rides - frameMs + 0.01, reported: false), .wait)
        XCTAssertEqual(start(at: grows - frameMs - 1), .wait)
        XCTAssertEqual(start(at: grows - frameMs - 1, reported: false), .wait)
        XCTAssertEqual(start(at: grows - frameMs + 0.01), .start)
        XCTAssertEqual(start(at: grows - frameMs + 0.01, reported: false), .start)
        XCTAssertEqual(start(at: grows - frameMs + 0.01, known: false), .start)
        XCTAssertEqual(start(at: grows - frameMs - 1, reported: false, known: false), .wait)
        XCTAssertEqual(start(at: grows - frameMs + 0.01, reported: false, known: false), .giveUp)
    }

    /// A grow whose start is hidden is replayed only onto thumbnails the host has reported, its hide starting at that
    /// report, and that don't magnify, the ride onto magnifying ones unfitted: onto an earlier expansion's places
    /// alone, or onto a magnifying bar, it gives up, left hidden whole. It starts as the thumbnails grow.
    func testAGrowHiddenAtItsStartIsReplayedOnlyOntoReportedThumbnailsThatDontMagnify() {
        let frame = 1.0 / 60
        var hidden = dockGrow
        hidden.hidden = GrowHide(shown: 0.42, span: 0.67, magnifyingSpan: 0.55)
        func start(at ms: Double, reported: Bool = true, known: Bool = true, magnifies: Bool = false)
            -> MissionControlLabels.GrowStart {
            MissionControlLabels.growStart(at: 10 + ms / 1000, frameDuration: frame, entered: 10,
                                           reported: reported, known: known, magnifies: magnifies, motion: hidden)
        }
        let grows = DockMotion.expand.delay * 1000, frameMs = frame * 1000
        XCTAssertEqual(start(at: grows - frameMs - 1), .wait)
        XCTAssertEqual(start(at: grows - frameMs + 0.01), .start)
        XCTAssertEqual(start(at: grows - frameMs + 0.01, known: false), .start)
        XCTAssertEqual(start(at: grows - frameMs + 0.01, reported: false), .giveUp)
        XCTAssertEqual(start(at: 0, magnifies: true), .giveUp)
        XCTAssertEqual(start(at: 0, reported: false, magnifies: true), .giveUp)
    }

    /// The grow is onto a magnifying bar if the thumbnails the Dock reports magnify, or failing a report, those an
    /// earlier expansion laid out, whatever the labels' style.
    func testTheGrowIsOntoAMagnifyingBarAsTheDockReportsItOrFailingThatAsLastLaidOut() {
        let magnification = magnificationLearned()
        func magnifies(onto reported: BarLayout?, known: BarLayout?) -> Bool {
            MissionControlLabels.growMagnifies(onto: reported, known: known, by: magnification)
        }
        let sixteen = thumbnailBar(), fifteen = thumbnailBar(count: 15)
        XCTAssertTrue(magnifies(onto: sixteen, known: nil))
        XCTAssertTrue(magnifies(onto: nil, known: sixteen))
        XCTAssertFalse(magnifies(onto: fifteen, known: sixteen))
        XCTAssertFalse(magnifies(onto: nil, known: fifteen))
        XCTAssertFalse(magnifies(onto: nil, known: thumbnailBar(height: 40)))
        XCTAssertFalse(magnifies(onto: nil, known: nil))
    }

    /// Onto a magnifying bar the labels ride as macOS's captions do, fitted against the labels' frames as they reach
    /// the screen; onto any other, as the thumbnails grow, half a frame early.
    func testTheGrowIsRiddenOnTheCaptionsTimingOntoAMagnifyingBarAndTheThumbnailsOtherwise() {
        let frame = 1.0 / 60
        let magnifying = MissionControlLabels.growTiming(magnifies: true, frameDuration: frame, motion: dockGrow)
        XCTAssertEqual(magnifying.timing, .both(DockMotion.growCaptions))
        XCTAssertEqual(magnifying.lead, 0)
        let other = MissionControlLabels.growTiming(magnifies: false, frameDuration: frame, motion: dockGrow)
        XCTAssertEqual(other.timing, .both(DockMotion.expand))
        XCTAssertEqual(other.lead, frame / 2)
    }

    /// What the screens show is read while Mission Control is closed, every second, and at once after a Space switch,
    /// which forgets when it was last read; never while it is tracked, as a fresh open ends and begins it at once.
    func testBackgroundsAreReadOnlyWhileClosedEverySecondOrAtOnceAfterASpaceSwitch() {
        func due(at now: TimeInterval, readAt: TimeInterval?, tracking: Bool = false) -> Bool {
            MissionControlLabels.backgroundsDue(at: now, readAt: readAt, tracking: tracking)
        }
        XCTAssertTrue(due(at: 10, readAt: nil))
        XCTAssertFalse(due(at: 10, readAt: nil, tracking: true))
        XCTAssertFalse(due(at: 10.9, readAt: 10))
        XCTAssertTrue(due(at: 11, readAt: 10))
        XCTAssertFalse(due(at: 11, readAt: 10, tracking: true))
    }

    /// From one expansion to the next macOS's ride starts up to 4ms sooner or later: filmed, the captions travelling
    /// furthest, 648 and 696pt across, came out 10.3 and 11.8pt past the labels' plates. A riding label's plate
    /// reaches past its look by 2% of its travel either side.
    func testARidingLabelsPlateReachesFurtherTheFurtherItTravels() {
        func padding(_ travel: CGFloat) -> CGFloat {
            MissionControlLabels.ridePadding(travel: travel, spread: dockGrow.rideSpread)
        }
        XCTAssertEqual(padding(648), 13)
        XCTAssertEqual(padding(-696), 14)
        XCTAssertGreaterThanOrEqual(padding(648), 10.3)
        XCTAssertGreaterThanOrEqual(padding(-696), 11.8)
        XCTAssertEqual(padding(0), 0)
    }

    /// Every label rides down, then stays landed under its thumbnail while macOS's captions under the thumbnails
    /// not hovered are there; then only the hovered one's is drawn.
    func testEveryLabelStaysThroughTheGrowUntilMacOSsOtherCaptionsHaveGone() {
        func phase(at time: TimeInterval) -> MissionControlLabels.GrowPhase {
            MissionControlLabels.growPhase(at: time, reference: 10, motion: dockGrow)
        }
        XCTAssertEqual(phase(at: 10.1), .riding)
        XCTAssertEqual(phase(at: 10 + DockMotion.growCaptions.end(from: 0) - 0.001), .riding)
        XCTAssertEqual(phase(at: 10 + DockMotion.growCaptions.end(from: 0)), .landed)
        // The last frame filmed with them showing came 0.217s after the pointer entered, and they land by 0.241s.
        XCTAssertEqual(phase(at: 10.245), .landed)
        XCTAssertEqual(phase(at: 10.25), .over)
    }

    /// macOS fades the current space's pill out as its caption rides down onto a magnifying bar: filmed, half of it
    /// was gone 0.117-0.134s after the pointer entered, and none was left by 0.217s. The label, never fading, drops
    /// its pill at once as the ride passes halfway. Riding onto a bar that doesn't magnify, and on the names, it keeps
    /// it.
    func testTheCurrentSpacesLabelDropsItsPillHalfwayThroughTheRideOntoAMagnifyingBar() throws {
        typealias Labels = MissionControlLabels
        let found = (look: try look(top: 7.5), exact: true)
        let riding = Labels.LookSource.riding(found, leaving: CGPoint(x: 511, y: 20), onto: try strip())
        func wears(_ source: Labels.LookSource, current: Bool = true, at time: TimeInterval,
                   growReference: TimeInterval? = 10) -> Bool {
            Labels.wearsPill(current: current, source: source, at: time,
                             grow: growReference.map { ($0, dockGrow) })
        }
        let drops = DockMotion.growCaptions.time(toReach: dockGrow.pillGone)
        XCTAssertGreaterThan(drops, 0.117)
        XCTAssertLessThan(drops, 0.134)
        XCTAssertTrue(wears(riding, at: 10 + drops - 0.001))
        XCTAssertFalse(wears(riding, at: 10 + drops))
        XCTAssertFalse(wears(riding, current: false, at: 10.05))
        XCTAssertTrue(wears(.captured(found), at: 10.2))
        XCTAssertTrue(wears(.captured(found), at: 30, growReference: nil))
    }

    /// A label riding the grow in its names row look starts where that caption was, and lands with its name where
    /// the strip draws it, so it never jumps as it turns into the strip's label.
    func testARidingLabelStartsOverItsCaptionOnTheNamesAndLandsWhereTheStripDrawsIt() throws {
        let look = try XCTUnwrap(try look(top: 7.5).plain)
        let leaving = CGPoint(x: 511, y: 20)
        XCTAssertEqual(MissionControlLabels.rideStart(of: look, leaving: leaving, barTop: 0), CGPoint(x: 468, y: 7.5))
        let strip = try strip()
        let landing = strip.landing(underThumbnailAt: 229, inkOffset: 0.4)
        XCTAssertEqual(landing, CGPoint(x: 229 + 0.5 + 0.4, y: 116 + 18))
        let end = MissionControlLabels.rideEnd(
            of: look, leaving: leaving, centre: CGPoint(x: 229, y: 95), landing: landing, barTop: 0)
        // Its name's ink middle, the image's middle, on the native ink's; its baseline on the native baseline.
        XCTAssertEqual(end.x + look.frame.width / 2, landing.x, accuracy: 0.001)
        XCTAssertEqual(end.y + look.baseline, landing.y, accuracy: 0.001)
        // With no strip, as far from where it started as the Dock's captions are apart.
        let unstripped = MissionControlLabels.rideEnd(
            of: look, leaving: leaving, centre: CGPoint(x: 229, y: 95), landing: nil, barTop: 0)
        XCTAssertEqual(unstripped, CGPoint(x: 229 - 43, y: 7.5 + 75))
    }

    /// With no names row look to wear, a label riding the grow is drawn as the magnifying bar's labels are.
    func testALabelRidingTheGrowWithNoNamesRowLookIsDrawnFromTheStrip() throws {
        let names = thumbnailBar(height: 40)
        var strips = strips()
        strips.adopt([magnifiedKey: try strip()])
        let drawing = drawn(&strips, hovered: 5, at: 10)
        var looks = CaptionLooks()
        let source = MissionControlLabels.lookSource(
            for: magnifiedBar.captions[2], on: magnifiedBar, strip: drawing, leaving: (names, names.captions[2]),
            looks: &looks)
        guard case .strip = source else { return XCTFail("drawn as \(source)") }
    }

    func testABarThatDoesNotMagnifyIsNeverDrawnFromAStrip() throws {
        let fifteen = thumbnailBar(count: 15)
        var looks = CaptionLooks()
        let caption = fifteen.captions[5]
        guard case .awaited = MissionControlLabels.lookSource(
            for: caption, on: fifteen, strip: nil, leaving: nil, looks: &looks)
        else { return XCTFail("a bar that doesn't magnify waits for its caption's own capture") }
        let found = [CaptionLooks.keys(bar: fifteen, caption: caption).exact: try look(top: 127)]
        _ = looks.finish(looks.capture(of: [fifteen], attempt: 1), CaptionLooks.Result(found: found), movedOn: [])
        guard case .captured(let captured) = MissionControlLabels.lookSource(
            for: caption, on: fifteen, strip: nil, leaving: nil, looks: &looks)
        else { return XCTFail("a bar that doesn't magnify takes its caption's own capture") }
        XCTAssertTrue(captured.exact)
    }

    func testOnlyBarsThatDoNotMagnifyAreCapturedCaptionByCaption() {
        let magnification = learnedToMagnify()
        let names = thumbnailBar(height: 40), fifteen = thumbnailBar(count: 15)
        let captured = MissionControlLabels.barsCapturedByCaption(
            [names, magnifiedBar, fifteen], magnification: magnification)
        XCTAssertEqual(captured.map(\.buttons.count), [16, 15])
        XCTAssertEqual(captured.map(\.captions.count), [16, 15])
        XCTAssertEqual(captured.map(\.frame.height), [40, 146])
    }

    func testACaptureWaitsForTheHoverAndEverythingElseToSettle() throws {
        var strips = strips()
        drawn(&strips, hovered: 5, at: 10)
        XCTAssertNil(due(strips, at: 10.1))
        XCTAssertNotNil(due(strips, at: 10.15))
        XCTAssertNil(due(strips, at: 10.15, steadySince: 10.05))
        drawn(&strips, hovered: 6, at: 10.2)
        XCTAssertNil(due(strips, hovered: 6, at: 10.3))
        XCTAssertNotNil(due(strips, hovered: 6, at: 10.35))
    }

    /// Steady once the bars have been still, and the thumbnails done resizing, for a moment.
    func testCapturesAreSteadyFromTheLaterOfTheBarsStillingAndTheThumbnailsLastResizing() {
        XCTAssertEqual(CaptionStrips.steadySince(stillSince: 9, resizedAt: nil), 9)
        XCTAssertEqual(CaptionStrips.steadySince(stillSince: 9, resizedAt: 10.05), 10.05)
        XCTAssertEqual(CaptionStrips.steadySince(stillSince: 10.1, resizedAt: 10.05), 10.1)
        XCTAssertNil(CaptionStrips.steadySince(stillSince: nil, resizedAt: 10.05))
    }

    /// The thumbnails can move between the last reading and the shot: the first reading after it tells.
    func testACaptureWhoseThumbnailMovedByTheFirstReadingAfterItsShotWasCaughtMoving() throws {
        let start = magnifiedBar.buttons[5].frame
        XCTAssertTrue(CaptionStrips.thumbnailStayed(at: start, now: start))
        XCTAssertTrue(CaptionStrips.thumbnailStayed(at: start, now: start.offsetBy(dx: 0.5, dy: -0.5)))
        XCTAssertFalse(CaptionStrips.thumbnailStayed(at: start, now: start.offsetBy(dx: 0.6, dy: 0)))
        XCTAssertFalse(CaptionStrips.thumbnailStayed(at: start, now: start.insetBy(dx: 0.3, dy: 0)))
        XCTAssertFalse(CaptionStrips.thumbnailStayed(at: start, now: nil))
        var strips = strips()
        let capture = try XCTUnwrap(capture(&strips))
        XCTAssertEqual(capture.thumbnail, start)
        XCTAssertEqual(strips.finish(capture, .strip(try strip()), moved: true, at: 10.2), .moved)
        XCTAssertNil(drawn(&strips, hovered: 5, at: 10.3).strip)
    }

    /// Captures that caught something moving show nothing about whether a strip can be had: only those that fail or
    /// miss count, and four of them and the bar stops waiting for one.
    func testOnlyFailedAndMissedCapturesCountTowardsTheLimit() throws {
        var strips = strips()
        var time: TimeInterval = 10.2
        func attempt(_ result: MissionControlCaptionLook.StripCapture?, moved: Bool) throws -> CaptionStrips.Outcome {
            let capture = try XCTUnwrap(self.capture(&strips, at: time))
            let outcome = strips.finish(capture, result, moved: moved, at: time)
            XCTAssertNil(due(strips, at: time + CaptionStrips.retryDelay - 0.01))
            time += CaptionStrips.retryDelay
            return outcome
        }
        for _ in 0..<10 { XCTAssertEqual(try attempt(.strip(try strip()), moved: true), .moved) }
        XCTAssertTrue(drawn(&strips, hovered: 5, at: 10).awaited)
        XCTAssertEqual(try attempt(nil, moved: false), .failed)
        XCTAssertEqual(try attempt(.missed("contrast 12, not over 40"), moved: false), .missed)
        XCTAssertEqual(try attempt(nil, moved: false), .failed)
        XCTAssertTrue(drawn(&strips, hovered: 5, at: 10).awaited)
        XCTAssertEqual(try attempt(.missed("cut off at the screen's edge"), moved: false), .missed)
        XCTAssertNil(capture(&strips, at: time))
        strips.looksChanged()
        let drawing = drawn(&strips, hovered: 5, at: 10, colors: CaptionLooks.Colors(bar: cgColor(barColor)))
        XCTAssertFalse(drawing.awaited)
        var looks = CaptionLooks()
        guard case .fallback(let fallback) = MissionControlLabels.lookSource(
            for: magnifiedBar.captions[5], on: magnifiedBar, strip: drawing, leaving: nil, looks: &looks)
        else { return XCTFail("no name shown once the strip can't arrive") }
        assertColor(try components(try XCTUnwrap(fallback?.fill)), barColor)
    }

    /// Captures that keep disagreeing with the strip drawn, and each other, stop after their own few.
    func testCapturesHeldHaveTheirOwnLimit() throws {
        var strips = strips()
        strips.adopt([magnifiedKey: try strip()])
        let first = try XCTUnwrap(capture(&strips))
        XCTAssertEqual(strips.finish(first, .strip(try strip(text: (180, 180, 190))), moved: false, at: 10.2), .held)
        let second = try XCTUnwrap(capture(&strips, since: 10.3, at: 10.5))
        XCTAssertEqual(strips.finish(second, .strip(try strip(text: (120, 120, 130))), moved: false, at: 10.5), .held)
        XCTAssertEqual(CaptionStrips.heldLimit, 2)
        XCTAssertNil(capture(&strips, since: 10.6, at: 11))
    }

    func testAMissIsTriedAgainUnderTheSameThumbnailAfterARest() throws {
        var strips = strips()
        let first = try XCTUnwrap(capture(&strips, hovered: 0))
        XCTAssertEqual(strips.finish(first, .missed("cut off at the screen's edge"), moved: false, at: 10.2),
                       .missed)
        XCTAssertNotNil(due(strips, hovered: 0, at: 10.2 + CaptionStrips.retryDelay, steadySince: 10))
    }

    func testAnotherThumbnailHoveredWhileACaptureRunsMakesItMoved() throws {
        var strips = strips()
        let capture = try XCTUnwrap(capture(&strips))
        drawn(&strips, hovered: 6, at: 10.25)
        XCTAssertEqual(strips.finish(capture, .strip(try strip()), moved: false, at: 10.3), .moved)
        XCTAssertNil(drawn(&strips, hovered: 6, at: 10.3).strip)
    }

    func testABarHoveredForASecondWithNoStripStopsWaitingForOne() {
        var strips = strips()
        XCTAssertTrue(drawn(&strips, hovered: 5, at: 10).awaited)
        XCTAssertTrue(drawn(&strips, hovered: 5, at: 10.6).awaited)
        // Off the bar, the wait stands still.
        drawn(&strips, hovered: nil, at: 10.7)
        drawn(&strips, hovered: nil, at: 15)
        XCTAssertTrue(drawn(&strips, hovered: 6, at: 15.1).awaited)
        XCTAssertTrue(drawn(&strips, hovered: 6, at: 15.49).awaited)
        XCTAssertFalse(drawn(&strips, hovered: 6, at: 15.5).awaited)
    }

    func testAScreenWithNoKnownBackgroundFallsBackAtOnce() {
        var strips = CaptionStrips()
        strips.beginSession(backgrounds: [:], screens: [primaryInfo])
        XCTAssertFalse(drawn(&strips, hovered: 5, at: 10).awaited)
        XCTAssertNil(due(strips, at: 11))
    }

    func testAMagnifyingBarFallsBackToThePlateColoursSeenOnItThenTheNamesRows() throws {
        let names = CaptionLooks.Colors(text: cgColor(namesRowText), bar: cgColor((10, 10, 40)))
        let seen = try XCTUnwrap(CaptionStrips.fallback(seen: sighting(bar: barColor), measured: names, scale: 2))
        assertColor(try components(seen.fill), barColor)
        assertColor(try components(seen.text), textColor)
        XCTAssertEqual(seen.baseline, 133)
        XCTAssertEqual(seen.lineOffset, 1)
        // A capture that saw no bar beside the caption: the names row's colours, placed where it saw the caption.
        let barless = try XCTUnwrap(CaptionStrips.fallback(seen: sighting(bar: nil), measured: names, scale: 2))
        assertColor(try components(barless.fill), (10, 10, 40))
        XCTAssertEqual(barless.baseline, 133)
        let unseen = try XCTUnwrap(CaptionStrips.fallback(seen: nil, measured: names, scale: 2))
        assertColor(try components(unseen.fill), (10, 10, 40))
        assertColor(try components(unseen.text), namesRowText)
        XCTAssertNil(unseen.baseline)
        XCTAssertEqual(unseen.lineOffset, 0)
        // A box only with no bar colour from anywhere.
        XCTAssertNil(CaptionStrips.fallback(seen: nil, measured: CaptionLooks.Colors(text: cgColor(namesRowText)),
                                            scale: 2))
    }

    /// The black box the label fell back to left the native pill showing round it.
    func testAFallbackPlateCoversTheNativePillWhereTheStripWouldCentreTheLabel() throws {
        let fallback = StripFallback(fill: cgColor(barColor), text: cgColor(textColor), baseline: 133, lineOffset: 1.5,
                                     scale: 2)
        let covers = StripNames.Ink(width: 60, offset: 0.4)
        let placed = fallback.plate(nameWidth: 30, covers: covers, thumbnailMidX: 500, captionCentreY: 140, barTop: 4)
        // The native pill, 24pt tall and its text's ink and 11.5pt either side wide, and 2 pixels more all round.
        XCTAssertEqual(placed.plate.size.width, 60 + 23 + 2, accuracy: 0.001)
        XCTAssertEqual(placed.plate.size.height, 24 + 2, accuracy: 0.001)
        XCTAssertEqual(placed.origin.x + placed.plate.size.width / 2, 500 + 1.5 + 0.4, accuracy: 0.001)
        XCTAssertEqual(placed.origin.y, 4 + 133 - 17 - 1, accuracy: 0.001)
        XCTAssertEqual(placed.plate.baseline, 18, accuracy: 0.001)
        assertColor(try components(placed.plate.fill), barColor)
        // A name wider than the native caption widens it.
        let wide = fallback.plate(nameWidth: 90, covers: covers, thumbnailMidX: 500, captionCentreY: 140, barTop: 4)
        XCTAssertEqual(wide.plate.size.width, 90 + 23 + 2, accuracy: 0.001)
        // With no caption seen, centred on the Dock's caption centre.
        let unseen = StripFallback(fill: cgColor(barColor), text: cgColor(textColor), baseline: nil, lineOffset: 0,
                                   scale: 2)
        let centred = unseen.plate(nameWidth: 30, covers: covers, thumbnailMidX: 500, captionCentreY: 140, barTop: 4)
        XCTAssertEqual(centred.origin.y + centred.plate.size.height / 2, 140, accuracy: 0.001)
        XCTAssertEqual(centred.origin.x + centred.plate.size.width / 2, 500.4, accuracy: 0.001)
        // Starting no higher than the ceiling, its name where it was.
        let low = fallback.plate(nameWidth: 30, covers: covers, thumbnailMidX: 500, captionCentreY: 140, barTop: 4,
                                 ceiling: 123)
        XCTAssertEqual(low.origin.y, 4 + 123, accuracy: 0.001)
        XCTAssertEqual(low.origin.y + low.plate.baseline, placed.origin.y + placed.plate.baseline, accuracy: 0.001)
        XCTAssertEqual(low.origin.y + low.plate.size.height, placed.origin.y + placed.plate.size.height,
                       accuracy: 0.001)
        let high = fallback.plate(nameWidth: 30, covers: covers, thumbnailMidX: 500, captionCentreY: 140, barTop: 4,
                                  ceiling: 100)
        XCTAssertEqual(high.origin, placed.origin)
        XCTAssertEqual(high.plate, placed.plate)
    }

    /// Whatever became of a capture, what it saw of the bar is kept for the fallback, for as long as the screen shows
    /// the same background.
    func testWhatAnyCaptureSawOfTheBarIsKeptForTheFallback() throws {
        var strips = strips()
        let names = CaptionLooks.Colors(bar: cgColor((10, 10, 40)))
        let capture = try XCTUnwrap(capture(&strips))
        let missed = MissionControlCaptionLook.StripCapture.missed(
            "text left beside the caption", seen: sighting(bar: barColor))
        XCTAssertEqual(strips.finish(capture, missed, moved: false, at: 10.2), .missed)
        let fallback = try XCTUnwrap(drawn(&strips, hovered: 5, at: 10.3, colors: names).fallback)
        assertColor(try components(fallback.fill), barColor)
        XCTAssertEqual(fallback.baseline, 133)
        strips.beginSession(backgrounds: [primaryKey: "hills"], screens: [primaryInfo])
        assertColor(try components(try XCTUnwrap(drawn(&strips, hovered: 5, at: 20, colors: names).fallback?.fill)),
                    barColor)
        strips.beginSession(backgrounds: [primaryKey: "desert"], screens: [primaryInfo])
        assertColor(try components(try XCTUnwrap(drawn(&strips, hovered: 5, at: 30, colors: names).fallback?.fill)),
                    (10, 10, 40))
    }

    /// What a capture saw is kept with what its screen showed as it was shot, as its strip is, not with what the
    /// session read before it opened, which a Space switch just before may have left behind.
    func testWhatACaptureSawIsKeptWithTheBackgroundReadAsItWasShot() throws {
        var strips = strips(background: "hills")
        let names = CaptionLooks.Colors(bar: cgColor((10, 10, 40)))
        var capture = try XCTUnwrap(capture(&strips))
        XCTAssertEqual(capture.background, "hills")
        capture.background = "desert"
        let missed = MissionControlCaptionLook.StripCapture.missed(
            "text left beside the caption", seen: sighting(bar: barColor))
        XCTAssertEqual(strips.finish(capture, missed, moved: false, at: 10.2), .missed)
        assertColor(try components(try XCTUnwrap(drawn(&strips, hovered: 5, at: 10.3, colors: names).fallback?.fill)),
                    (10, 10, 40))
        strips.beginSession(backgrounds: [primaryKey: "desert"], screens: [primaryInfo])
        assertColor(try components(try XCTUnwrap(drawn(&strips, hovered: 5, at: 20, colors: names).fallback?.fill)),
                    barColor)
    }

    func testAStripCapturedOverAnotherBackgroundIsNotDrawn() throws {
        var strips = strips(background: "desert")
        strips.adopt([magnifiedKey: try strip(background: "hills")])
        XCTAssertNil(drawn(&strips, hovered: 5, at: 10).strip)
        XCTAssertNotNil(capture(&strips))
    }

    /// A strip a capture caught moving would be drawn off centre at every launch: the first is drawn at once, there
    /// being none, but kept on disk only once a second capture agrees with it.
    func testAFirstStripIsDrawnAtOnceButKeptOnlyOnceASecondCaptureAgrees() throws {
        var strips = strips()
        let first = try XCTUnwrap(capture(&strips))
        let caught = try strip()
        XCTAssertEqual(strips.finish(first, .strip(caught), moved: false, at: 10.2), .drawn)
        XCTAssertTrue(drawn(&strips, hovered: 5, at: 10.3).strip?.image === caught.image)
        let second = try XCTUnwrap(capture(&strips, since: 10.3, at: 10.5))
        XCTAssertEqual(strips.finish(second, .strip(try strip(lineOffset: 2)), moved: false, at: 10.5), .held)
        let third = try XCTUnwrap(capture(&strips, since: 10.5, at: 10.8))
        XCTAssertEqual(strips.finish(third, .strip(try strip(lineOffset: 1.8)), moved: false, at: 10.8), .kept)
        XCTAssertEqual(strips.kept[magnifiedKey]?.lineOffset, 1.8)
        XCTAssertNil(capture(&strips, hovered: 6, since: 11, at: 11.2))
    }

    /// macOS draws no pill on a magnifying bar: once two captures agree, hovering the current space's thumbnail
    /// captures nothing more.
    func testAStripIsCapturedUntilTwoAgreeAndNoMore() throws {
        var strips = strips()
        let first = try XCTUnwrap(capture(&strips))
        XCTAssertEqual(strips.finish(first, .strip(try strip()), moved: false, at: 10.2), .drawn)
        let second = try XCTUnwrap(capture(&strips, hovered: 6, since: 11, at: 11.2))
        XCTAssertEqual(strips.finish(second, .strip(try strip()), moved: false, at: 11.2), .kept)
        for place in [7, 2] { XCTAssertNil(capture(&strips, hovered: place, since: 11.5, at: 11.7)) }
        // Each session captures it afresh, so a changed wallpaper is picked up.
        strips.beginSession(backgrounds: [primaryKey: "hills"], screens: [primaryInfo])
        XCTAssertNotNil(drawn(&strips, hovered: 5, at: 20).strip)
        let next = try XCTUnwrap(capture(&strips, since: 20, at: 20.2))
        XCTAssertEqual(strips.finish(next, .strip(try strip()), moved: false, at: 20.2), .kept)
        XCTAssertNil(capture(&strips, hovered: 2, since: 21, at: 21.2))
    }

    /// A capture caught as a caption faded measures it dim: it doesn't replace a good strip on its own.
    func testAStripThatDisagreesWithTheOneDrawnIsHeldUntilAnotherAgrees() throws {
        var strips = strips()
        let good = try strip()
        strips.adopt([magnifiedKey: good])
        let dim = (180, 180, 190)
        let first = try XCTUnwrap(capture(&strips))
        XCTAssertEqual(strips.finish(first, .strip(try strip(text: dim)), moved: false, at: 10.2), .held)
        XCTAssertTrue(drawn(&strips, hovered: 5, at: 10.3).strip?.image === good.image)
        XCTAssertTrue(strips.kept[magnifiedKey]?.image === good.image)
        let second = try XCTUnwrap(capture(&strips, since: 10.3, at: 10.5))
        let agreeing = try strip(text: (182, 181, 191))
        XCTAssertEqual(strips.finish(second, .strip(agreeing), moved: false, at: 10.5), .kept)
        XCTAssertTrue(strips.kept[magnifiedKey]?.image === agreeing.image)
    }

    func testAStripThatAgreesWithTheOneDrawnReplacesItAtOnce() throws {
        var strips = strips()
        strips.adopt([magnifiedKey: try strip()])
        let capture = try XCTUnwrap(capture(&strips))
        let fresh = try strip(text: (243, 244, 251))
        XCTAssertEqual(strips.finish(capture, .strip(fresh), moved: false, at: 10.2), .kept)
        XCTAssertTrue(drawn(&strips, hovered: 5, at: 10.3).strip?.image === fresh.image)
    }

    func testAStripCaptureFromAnEarlierSessionIsIgnored() throws {
        var strips = strips()
        let capture = try XCTUnwrap(capture(&strips))
        strips.beginSession(backgrounds: [primaryKey: "hills"], screens: [primaryInfo])
        XCTAssertEqual(strips.finish(capture, .strip(try strip()), moved: false, at: 10.2), .stale)
        XCTAssertNil(drawn(&strips, hovered: 5, at: 10.3).strip)
    }

    /// A shot landing after the next session began is dropped as it lands, by this, before it can take the place of
    /// that session's own shot: taking it there left the session's capture under way for good.
    func testOnlyAStripCaptureOfThisSessionIsCurrent() throws {
        var strips = strips()
        let earlier = try XCTUnwrap(capture(&strips))
        XCTAssertTrue(strips.isCurrent(earlier))
        strips.beginSession(backgrounds: [primaryKey: "hills"], screens: [primaryInfo])
        XCTAssertFalse(strips.isCurrent(earlier))
        XCTAssertTrue(strips.isCurrent(try XCTUnwrap(capture(&strips))))
    }

    func testStripsReadFromDiskNeverReplaceOnesCapturedThisRun() throws {
        var strips = strips()
        let capture = try XCTUnwrap(capture(&strips))
        _ = strips.finish(capture, .strip(try strip()), moved: false, at: 10.2)
        strips.adopt([magnifiedKey: try strip(height: 30)])
        XCTAssertEqual(drawn(&strips, hovered: 5, at: 10.3).strip?.height, 26)
    }

    /// The style is worked out once, not every frame, until the strip or the looks change.
    func testAStripsStyleIsWorkedOutOnceUntilTheLooksChange() throws {
        var strips = strips()
        var asked = 0
        func draw(at time: TimeInterval) -> StripDrawing {
            strips.drawing(for: magnifiedBar, hovered: 5, colors: {
                asked += 1
                return CaptionLooks.Colors(text: self.cgColor(self.namesRowText))
            }, at: time)
        }
        _ = draw(at: 10)
        _ = draw(at: 10.02)
        XCTAssertEqual(asked, 1)
        strips.looksChanged()
        assertColor(try components(draw(at: 10.04).style.color), namesRowText)
        XCTAssertEqual(asked, 2)
        strips.adopt([magnifiedKey: try strip()])
        XCTAssertEqual(draw(at: 10.06).style, try strip().text)
        XCTAssertEqual(asked, 3)
    }

    func testAStripSurvivesTheTripToDisk() throws {
        let kept = try strip()
        let read = try XCTUnwrap(CaptionStripStore.decode(try XCTUnwrap(CaptionStripStore.encode(kept))))
        XCTAssertEqual(read.image.width, kept.image.width)
        XCTAssertEqual(read.image.height, kept.image.height)
        XCTAssertEqual([read.scale, read.top, read.baseline, read.lineOffset, read.text.fontSize],
                       [2, 116, 18, 0.5, 14])
        XCTAssertEqual(read.background, "hills")
        assertColor(try components(read.text.color), textColor)
        assertColor(try pixels(read.image)[10][400], barColor)
    }

    /// `image` laid out as it is, with the pixel `x`, `y` from its bottom-left painted `rgb`, or none painted.
    private func redrawn(_ image: CGImage, painting rgb: (Int, Int, Int)? = nil, x: Int = 0, y: Int = 0)
        throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: image.bitsPerComponent,
            bytesPerRow: image.bytesPerRow, space: try XCTUnwrap(image.colorSpace),
            bitmapInfo: image.bitmapInfo.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        if let rgb {
            context.setFillColor(cgColor(rgb))
            context.fill(CGRect(x: x, y: y, width: 1, height: 1))
        }
        return try XCTUnwrap(context.makeImage())
    }

    /// Images are told apart by their pixels as they are, never encoded to compare.
    func testImagesHoldTheSamePixelsOnlyIfEveryPixelIsTheSame() throws {
        let image = try strip().image
        XCTAssertTrue(CacheFiles.samePixels(image, image))
        XCTAssertTrue(CacheFiles.samePixels(image, try strip().image))
        XCTAssertTrue(CacheFiles.samePixels(image, try redrawn(image)))
        XCTAssertFalse(CacheFiles.samePixels(image, try redrawn(image, painting: textColor, x: 400, y: 10)))
        XCTAssertFalse(CacheFiles.samePixels(image, try strip(height: 30).image))
        func remade(decode: [CGFloat]? = nil, intent: CGColorRenderingIntent? = nil) throws -> CGImage {
            try XCTUnwrap(CGImage(
                width: image.width, height: image.height, bitsPerComponent: image.bitsPerComponent,
                bitsPerPixel: image.bitsPerPixel, bytesPerRow: image.bytesPerRow,
                space: try XCTUnwrap(image.colorSpace), bitmapInfo: image.bitmapInfo,
                provider: try XCTUnwrap(image.dataProvider), decode: decode, shouldInterpolate: false,
                intent: intent ?? image.renderingIntent))
        }
        XCTAssertTrue(CacheFiles.samePixels(image, try remade()))
        XCTAssertFalse(CacheFiles.samePixels(image, try remade(decode: [1, 0, 0, 1, 0, 1, 0, 1])))
        XCTAssertFalse(CacheFiles.samePixels(image, try remade(
            intent: image.renderingIntent == .perceptual ? .saturation : .perceptual)))
    }

    /// `written` captured again as it is, and changed in each field its file holds but its version, by that field.
    private func variations(of written: CaptionStrip) throws -> (same: CaptionStrip, changed: [String: CaptionStrip]) {
        func changed(
            image: CGImage? = nil, scale: CGFloat? = nil, top: CGFloat? = nil, baseline: CGFloat? = nil,
            lineOffset: CGFloat? = nil, fontSize: CGFloat? = nil, color: CGColor? = nil, background: String? = nil
        ) -> CaptionStrip {
            CaptionStrip(
                image: image ?? written.image, scale: scale ?? written.scale, top: top ?? written.top,
                baseline: baseline ?? written.baseline, lineOffset: lineOffset ?? written.lineOffset,
                text: CaptionStrip.TextStyle(fontSize: fontSize ?? written.text.fontSize,
                                             color: color ?? written.text.color),
                background: background ?? written.background)
        }
        return (try strip(), [
            "png": changed(image: try redrawn(written.image, painting: textColor, x: 400, y: 10)),
            "scale": changed(scale: 1), "top": changed(top: 117), "baseline": changed(baseline: 19),
            "lineOffset": changed(lineOffset: 1), "fontSize": changed(fontSize: 13),
            "textColor": changed(color: cgColor((120, 120, 130))), "background": changed(background: "desert"),
        ])
    }

    /// Each session's captures keep a strip again: its file is written only once what it would hold changes.
    func testAStripIsWrittenAgainOnlyOnceWhatItWouldHoldChanges() throws {
        let written = try strip()
        let variations = try variations(of: written)
        XCTAssertTrue(written.holdsSame(as: variations.same))
        for (field, changed) in variations.changed { XCTAssertFalse(written.holdsSame(as: changed), field) }
        let data = try XCTUnwrap(CaptionStripStore.encode(written))
        let read = try XCTUnwrap(CaptionStripStore.decode(data))
        XCTAssertTrue(read.holdsSame(as: try XCTUnwrap(CaptionStripStore.decode(data))))
    }

    /// A strip holds the same as another exactly when their files would, each field the file holds changed in turn.
    /// The fields are pinned to those varied: one added to the file fails this until a variation of it is added, and
    /// then until the comparison takes it in.
    func testAStripHoldsTheSameAsAnotherExactlyWhenTheirFilesWould() throws {
        let written = try strip()
        let file = try XCTUnwrap(CaptionStripStore.encode(written))
        let variations = try variations(of: written)
        XCTAssertEqual(try fields(of: file), Set(variations.changed.keys).union(["version"]))
        for (field, other) in [("none", variations.same)] + variations.changed.map({ ($0.key, $0.value) }) {
            XCTAssertEqual(written.holdsSame(as: other), CaptionStripStore.encode(other) == file, field)
        }
    }

    /// A colour is kept as its components in the space its file keeps colours in, its alpha last, and read back only
    /// from as many as that space's components and an alpha.
    func testACacheFileKeepsAColourAsItsComponentsInItsSpaceAlphaLast() throws {
        let sRGB = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let grey = try XCTUnwrap(CGColorSpace(name: CGColorSpace.genericGrayGamma2_2))
        let color = CGColor(srgbRed: 0.25, green: 0.5, blue: 0.75, alpha: 0.5)
        XCTAssertEqual(CacheFiles.components(of: color, in: sRGB), [0.25, 0.5, 0.75, 0.5])
        XCTAssertEqual(CacheFiles.components(of: color, in: grey)?.count, 2)
        let read = try XCTUnwrap(CacheFiles.color([0.25, 0.5, 0.75, 0.5], in: sRGB))
        XCTAssertEqual(read.colorSpace?.name, CGColorSpace.sRGB)
        XCTAssertEqual(read.components, [0.25, 0.5, 0.75, 0.5])
        XCTAssertNil(CacheFiles.color([0.25, 0.5, 0.75], in: sRGB))
        XCTAssertNil(CacheFiles.color([0.25, 0.5, 0.75, 0.5], in: grey))
    }

    /// Each kept file noted, read or written, so it is written again only once what it would hold changes, and again
    /// after a write that failed.
    func testACacheFileIsWrittenOnlyOnceWhatItWouldHoldChangesOrItsLastWriteFailed() {
        var written = WrittenFiles<String>(same: ==)
        var writes: [String] = []
        func write(_ content: String, as file: String = "a", succeeding: Bool = true) {
            written.write(content, as: file) { content in
                writes.append(content)
                return succeeding
            }
        }
        write("hills")
        write("hills")
        XCTAssertEqual(writes, ["hills"])
        write("desert")
        XCTAssertEqual(writes, ["hills", "desert"])
        write("dunes", succeeding: false)
        write("dunes")
        XCTAssertEqual(writes, ["hills", "desert", "dunes", "dunes"])
        write("dunes", as: "b")
        XCTAssertEqual(writes.count, 5)
        written.read(["a": "read", "c": "meadow"])
        write("dunes")
        write("meadow", as: "c")
        XCTAssertEqual(writes.count, 5)
        write("read")
        XCTAssertEqual(writes.last, "read")
    }

    /// Strips written while the current space's pill was measured on magnifying bars still draw, without it.
    func testAStripWrittenWithAPillStillLoads() throws {
        let data = try XCTUnwrap(CaptionStripStore.encode(try strip()))
        var written = try XCTUnwrap(
            try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        written["version"] = 2
        written["pill"] = ["padding": 11.5, "above": 17, "below": 7, "color": [0.25, 0.22, 0.72, 1]]
        let withPill = try PropertyListSerialization.data(fromPropertyList: written, format: .binary, options: 0)
        let read = try XCTUnwrap(CaptionStripStore.decode(withPill))
        XCTAssertEqual(read.background, "hills")
        assertColor(try components(read.text.color), textColor)
    }

    // MARK: - Kept across launches

    /// What a run learns of the magnified bar, on the primary display known by its UUID.
    private func magnificationLearned() -> BarMagnification {
        var magnification = BarMagnification(geometry: geometry)
        magnification.know([primaryInfo])
        _ = magnification.learn(from: magnifiedBar, read: 10, pointer: overSixth, at: 10)
        return magnification
    }

    func testWhatIsLearnedOfABarSurvivesTheTripToDiskByDisplayUUID() throws {
        let kept = magnificationLearned().kept
        XCTAssertEqual(kept, ["PRIMARY|2560|16": .magnifies])
        let stored = try XCTUnwrap(BarMagnificationStore.encode(kept))
        XCTAssertEqual(BarMagnificationStore.decode(stored), kept)
        let notMagnifying: [String: BarMagnification.Learned] = ["PRIMARY|2560|15": .doesNotMagnify]
        let other = try XCTUnwrap(BarMagnificationStore.encode(notMagnifying))
        XCTAssertEqual(BarMagnificationStore.decode(other), notMagnifying)
    }

    /// The first session after a launch: macOS captions only the hovered thumbnail from the first frame of the grow.
    func testABarKnownToMagnifyBeforeALaunchShowsOnlyTheHoveredLabelFromItsFirstFrame() throws {
        let stored = try XCTUnwrap(BarMagnificationStore.decode(
            try XCTUnwrap(BarMagnificationStore.encode(magnificationLearned().kept))))
        var launched = BarMagnification(geometry: geometry)
        launched.know([primaryInfo])
        XCTAssertEqual(
            shownLabels(on: magnifiedBar, magnifies: launched.magnifies(magnifiedBar), pointer: overSixth), .all)
        launched.adopt(stored)
        XCTAssertTrue(launched.magnifies(magnifiedBar))
        XCTAssertEqual(
            shownLabels(on: magnifiedBar, magnifies: launched.magnifies(magnifiedBar), pointer: overSixth).hovered, 5)
        XCTAssertFalse(launched.magnifies(thumbnailBar(count: 15)))
    }

    func testWhatThisRunLearnedOfABarBeatsWhatWasKept() {
        var magnification = magnificationLearned()
        magnification.adopt(["PRIMARY|2560|16": .doesNotMagnify])
        XCTAssertTrue(magnification.magnifies(magnifiedBar))
    }

    /// A display's ID can change from one launch to the next: a bar on a display with no known UUID is kept for the
    /// run only.
    func testABarOnADisplayWithNoKnownUUIDIsKeptOnlyForTheRun() {
        var magnification = BarMagnification(geometry: geometry)
        _ = magnification.learn(from: magnifiedBar, read: 10, pointer: overSixth, at: 10)
        XCTAssertTrue(magnification.magnifies(magnifiedBar))
        XCTAssertTrue(magnification.kept.isEmpty)
    }

    // MARK: - Keys bars are kept by

    /// A screen 1511.4 by 982.5 points, beside the primary, on a display known as "BUILTIN": its size rounds to the
    /// nearest whole point in every key, a half away from zero, as v2.1.0 rounded it.
    private let fractionalInfo = ScreenInfo(frame: CGRect(x: 2560, y: 0, width: 1511.4, height: 982.5), displayID: 2,
                                            uuid: "BUILTIN", scale: 2)

    /// What is learned of bars is kept on disk by these keys, letter for letter: one changed loses all that was kept.
    func testWhatIsLearnedOfABarIsKeptByDisplayUUIDScreenWidthAndNumberOfThumbnails() {
        var magnification = BarMagnification(geometry: geometry)
        magnification.know([primaryInfo, fractionalInfo])
        let fractionalBar = thumbnailBar(count: 9, widths: [4: 160], on: fractionalInfo.frame)
        let overFifth = CGPoint(x: middle(of: 4, on: fractionalBar), y: 60)
        _ = magnification.learn(from: magnifiedBar, read: 10, pointer: overSixth, at: 10)
        _ = magnification.learn(from: fractionalBar, read: 10, pointer: overFifth, at: 10)
        XCTAssertEqual(magnification.kept, ["PRIMARY|2560|16": .magnifies, "BUILTIN|1511|9": .magnifies])
    }

    /// What is learned of bars on a display whose UUID isn't known is kept by its ID, marked to keep it off disk.
    func testWhatIsLearnedOfABarOnADisplayWithNoKnownUUIDIsKeptByItsMarkedID() {
        var magnification = BarMagnification(geometry: geometry)
        magnification.adopt(["1|2560|16": .magnifies])
        XCTAssertFalse(magnification.magnifies(magnifiedBar))
        magnification.adopt(["#1|2560|16": .magnifies])
        XCTAssertTrue(magnification.magnifies(magnifiedBar))
    }

    /// A strip's file is named by these keys, letter for letter: one changed loses every strip kept.
    func testAStripsFileIsNamedByDisplayUUIDScreenSizeAndBarHeight() {
        var strips = CaptionStrips()
        strips.beginSession(backgrounds: [:], screens: [primaryInfo, fractionalInfo])
        XCTAssertEqual(strips.key(for: thumbnailBar(height: 146.4)), "PRIMARY-2560x1440-146")
        XCTAssertEqual(strips.key(for: thumbnailBar(count: 9, height: 146.5, on: fractionalInfo.frame)),
                       "BUILTIN-1511x983-147")
    }

    /// A screen's looks are read from the file named by these keys, letter for letter, the name they are written under
    /// too: one changed loses every look kept.
    func testAScreensLooksFileIsNamedByDisplayUUIDAndScreenSize() throws {
        let kept = try XCTUnwrap(try namesRowLooks().screenLooks(primaryKey))
        var looks = CaptionLooks()
        let taken = looks.adopt(
            ["PRIMARY-2560x1440": kept, "BUILTIN-1511x983": kept], screens: [primaryInfo, fractionalInfo],
            current: [primaryKey: "hills", CaptionLooks.screenKey(fractionalInfo.frame): "hills"])
        XCTAssertEqual(taken, 2 * kept.entries.count)
    }

    /// A caption's looks are kept in its screen's file by these keys, letter for letter, the bar's height rounded to
    /// the nearest whole point, a half away from zero: one changed loses every look kept.
    func testACaptionsLookIsKeptByItsScreenTextNameAndBarHeight() {
        let keys = CaptionLooks.keys(bar: bar(primary, height: 72.5, [mail]), caption: mail)
        XCTAssertEqual(keys.screen, "0.0,0.0")
        XCTAssertEqual(keys.exact, "0.0,0.0|Desktop 1|Mail|73")
        XCTAssertEqual(keys.name, "0.0,0.0|Mail|73")
        XCTAssertEqual(CaptionLooks.keys(bar: bar(primary, height: 72.4, [mail]), caption: mail).exact,
                       "0.0,0.0|Desktop 1|Mail|72")
    }

    /// A screen's background, which every strip and screen's looks are kept with, names its size and scale as read,
    /// letter for letter, not rounded as keys are: one changed makes every strip and look kept as if over another.
    func testABackgroundNamesItsScreensSizeAndScaleUnrounded() {
        XCTAssertEqual(CaptionLooks.describeScreen(display: "BUILTIN", size: fractionalInfo.frame.size, scale: 2),
                       "BUILTIN|1511.4x982.5@2.0")
        XCTAssertEqual(CaptionLooks.describeScreen(display: "PRIMARY", size: primary.size, scale: 2),
                       "PRIMARY|2560.0x1440.0@2.0")
    }

    /// Each magnifying bar's hover is kept for the run by display, screen width to the nearest whole point and number
    /// of thumbnails, whatever the thumbnails' widths.
    func testAMagnifyingBarsHoverIsKeptForTheRunByDisplayScreenWidthAndNumberOfThumbnails() {
        func hover(count: Int = 9, width: CGFloat) -> BarKey.Hover {
            BarKey.Hover(thumbnailBar(count: count, on: CGRect(x: 2560, y: 0, width: width, height: 982.5)))
        }
        XCTAssertEqual(hover(width: 1511.4), hover(width: 1511))
        XCTAssertEqual(hover(width: 1510.5), hover(width: 1511))
        XCTAssertNotEqual(hover(width: 1511.4), hover(width: 1511.6))
        XCTAssertNotEqual(hover(width: 1511), hover(count: 8, width: 1511))
        XCTAssertEqual(BarKey.Hover(magnifiedBar), BarKey.Hover(thumbnailBar()))
    }

    // MARK: - Files written by v2.1.0

    /// A strip as small as a file holds one, 2 by 1 points at 2x, as v2.1.0 wrote it to `shippedStripFile`.
    private func shippedStrip() throws -> CaptionStrip {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 16,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(cgColor(barColor))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 2))
        return CaptionStrip(
            image: try XCTUnwrap(context.makeImage()), scale: 2, top: 116, baseline: 18, lineOffset: 0.5,
            text: CaptionStrip.TextStyle(fontSize: 14, color: cgColor(textColor)), background: "hills")
    }

    /// A screen's looks, a caption with both variants and its colours and one with a plain variant only, as v2.1.0
    /// wrote them to `shippedLooksFile`.
    private func shippedLooks() throws -> CaptionLooks.ScreenLooks {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 8,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(cgColor(pillColor))
        context.fill(CGRect(x: 0, y: 0, width: 2, height: 1))
        let image = try XCTUnwrap(context.makeImage())
        let plain = NativeCaptionLook.Variant(
            frame: CGRect(x: -43, y: -12.5, width: 86, height: 25), top: 7.5, image: image, baseline: 17.5)
        let current = NativeCaptionLook.Variant(
            frame: CGRect(x: -45, y: -13, width: 90, height: 26), top: 7, image: image, baseline: 18)
        var mail = NativeCaptionLook(plain: plain, current: current, wasCurrent: true, summary: "mail")
        mail.textColor = cgColor(textColor)
        mail.barColor = cgColor(barColor)
        let code = NativeCaptionLook(plain: plain, current: nil, wasCurrent: false, summary: "code")
        return CaptionLooks.ScreenLooks(background: "hills", entries: [
            CaptionLooks.ScreenLooks.Entry(exact: "Desktop 1|Mail|40", name: "Mail|40", look: mail),
            CaptionLooks.ScreenLooks.Entry(exact: "Desktop 2|Code|40", name: "Code|40", look: code)
        ])
    }

    /// The files v2.1.0's own code wrote for `shippedStrip()`, `shippedLooks()` and two bars learned.
    private let shippedStripFile = Data(base64Encoded:
        """
        YnBsaXN0MDDZAQIDBAUGBwgJCgsMDQ4PEBEVV3ZlcnNpb25TcG5nVXNjYWxlU3RvcFhiYXNlbGluZVpsaW5lT2Zmc2V0WGZvbnRT
        aXplWXRleHRDb2xvclpiYWNrZ3JvdW5kEAJPEKqJUE5HDQoaCgAAAA1JSERSAAAABAAAAAIIBgAAAH+ofWMAAAABc1JHQgCuzhzp
        AAAARGVYSWZNTQAqAAAACAABh2kABAAAAAEAAAAaAAAAAAADoAEAAwAAAAEAAQAAoAIABAAAAAEAAAAEoAMABAAAAAEAAAACAAAA
        AEosC6IAAAAUSURBVAgdY5QVmfSfAQkwIbHBTAA2MwHG5xuK5QAAAABJRU5ErkJggiNAAAAAAAAAACNAXQAAAAAAACNAMgAAAAAA
        ACM/4AAAAAAAACNALAAAAAAAAKQSEhMUIz/uvr6+vr6/Iz/vn5+fn5+gIz/wAAAAAAAAVWhpbGxzAAgAGwAjACcALQAxADoARQBO
        AFgAYwBlARIBGwEkAS0BNgE/AUQBTQFWAV8AAAAAAAACAQAAAAAAAAAWAAAAAAAAAAAAAAAAAAABZQ==
        """, options: .ignoreUnknownCharacters)
    private let shippedLooksFile = Data(base64Encoded:
        """
        YnBsaXN0MDDTAQIDBAUGV3ZlcnNpb25aYmFja2dyb3VuZFVsb29rcxACVWhpbGxzogc12AgJCgsMDQ4PEBESISssLTFVZXhhY3RU
        bmFtZVVwbGFpbldjdXJyZW50Wndhc0N1cnJlbnRXc3VtbWFyeVl0ZXh0Q29sb3JYYmFyQ29sb3JfEBFEZXNrdG9wIDF8TWFpbHw0
        MFdNYWlsfDQw1BMUFRYXHh8gVWZyYW1lU3RvcFhiYXNlbGluZVNwbmeiGBuiGRojwEWAAAAAAAAjwCkAAAAAAACiHB0jQFWAAAAA
        AAAjQDkAAAAAAAAjQB4AAAAAAAAjQDGAAAAAAABPEKWJUE5HDQoaCgAAAA1JSERSAAAAAgAAAAEIBgAAAPQif4oAAAABc1JHQgCu
        zhzpAAAARGVYSWZNTQAqAAAACAABh2kABAAAAAEAAAAaAAAAAAADoAEAAwAAAAEAAQAAoAIABAAAAAEAAAACoAMABAAAAAEAAAAB
        AAAAAKq4xnoAAAAPSURBVAgdY7S32PGfAQgADN0CMDjpdgYAAAAASUVORK5CYILUExQVFiIpKiCiIyaiJCUjwEaAAAAAAAAjwCoA
        AAAAAACiJygjQFaAAAAAAAAjQDoAAAAAAAAjQBwAAAAAAAAjQDIAAAAAAAAJVG1haWykLi4vMCM/7r6+vr6+vyM/75+fn5+foCM/
        8AAAAAAAAKQyMzQwIz+9HR0dHR0dIz+0FBQUFBQUIz/iUlJSUlJS1QgJCgwNNjc4PD1fEBFEZXNrdG9wIDJ8Q29kZXw0MFdDb2Rl
        fDQw1BMUFRY5Hh8gojo7ohkaohwdCFRjb2RlAAgADwAXACIAKAAqADAAMwBEAEoATwBVAF0AaABwAHoAgwCXAJ8AqACuALIAuwC/
        AMIAxQDOANcA2gDjAOwA9QD+AaYBrwGyAbUBvgHHAcoB0wHcAeUB7gHvAfQB+QICAgsCFAIZAiICKwI0Aj8CUwJbAmQCZwJqAm0C
        bgAAAAAAAAIBAAAAAAAAAD4AAAAAAAAAAAAAAAAAAAJz
        """, options: .ignoreUnknownCharacters)
    private let shippedMagnificationFile = Data(base64Encoded:
        """
        YnBsaXN0MDDSAQIDBFd2ZXJzaW9uWW1hZ25pZmllcxAB0gUGBwheQlVJTFRJTnwxNTExfDlfEA9QUklNQVJZfDI1NjB8MTYICQgN
        FR8hJjVHSAAAAAAAAAEBAAAAAAAAAAkAAAAAAAAAAAAAAAAAAABJ
        """, options: .ignoreUnknownCharacters)

    /// A strip's file written by v2.1.0 reads as it was written, and the same strip is written to the same bytes.
    func testAStripsFileWrittenByV210ReadsAsWrittenAndIsWrittenAlike() throws {
        let file = try XCTUnwrap(shippedStripFile)
        let read = try XCTUnwrap(CaptionStripStore.decode(file))
        XCTAssertEqual(read.image.width, 4)
        XCTAssertEqual(read.image.height, 2)
        XCTAssertEqual(read.scale, 2)
        XCTAssertEqual(read.top, 116)
        XCTAssertEqual(read.baseline, 18)
        XCTAssertEqual(read.lineOffset, 0.5)
        XCTAssertEqual(read.text.fontSize, 14)
        assertColor(try components(read.text.color), textColor)
        XCTAssertEqual(read.background, "hills")
        XCTAssertEqual(CaptionStripStore.encode(try shippedStrip()), file)
    }

    /// A screen's looks' file written by v2.1.0 reads as it was written, and the same looks are written to the same
    /// bytes.
    func testAScreensLooksFileWrittenByV210ReadsAsWrittenAndIsWrittenAlike() throws {
        let file = try XCTUnwrap(shippedLooksFile)
        let read = try XCTUnwrap(CaptionLookStore.decode(file))
        XCTAssertEqual(read.background, "hills")
        XCTAssertEqual(read.entries.map(\.exact), ["Desktop 1|Mail|40", "Desktop 2|Code|40"])
        XCTAssertEqual(read.entries.map(\.name), ["Mail|40", "Code|40"])
        let mail = try XCTUnwrap(read.entries.first?.look), code = try XCTUnwrap(read.entries.last?.look)
        XCTAssertEqual(mail.plain?.frame, CGRect(x: -43, y: -12.5, width: 86, height: 25))
        XCTAssertEqual(mail.plain?.top, 7.5)
        XCTAssertEqual(mail.plain?.baseline, 17.5)
        XCTAssertEqual(mail.plain?.image.width, 2)
        XCTAssertEqual(mail.current?.frame, CGRect(x: -45, y: -13, width: 90, height: 26))
        XCTAssertEqual(mail.current?.top, 7)
        XCTAssertEqual(mail.current?.baseline, 18)
        XCTAssertTrue(mail.wasCurrent)
        XCTAssertEqual(mail.summary, "mail")
        assertColor(try components(try XCTUnwrap(mail.textColor)), textColor)
        assertColor(try components(try XCTUnwrap(mail.barColor)), barColor)
        XCTAssertEqual(code.plain?.frame, CGRect(x: -43, y: -12.5, width: 86, height: 25))
        XCTAssertNil(code.current)
        XCTAssertFalse(code.wasCurrent)
        XCTAssertEqual(code.summary, "code")
        XCTAssertNil(code.textColor)
        XCTAssertNil(code.barColor)
        XCTAssertEqual(CaptionLookStore.encode(try shippedLooks()), file)
    }

    /// The file of bars learned that v2.1.0 wrote reads as it was written. Written again it may differ in order: a
    /// dictionary's order changes from one run to the next.
    func testTheBarsFileWrittenByV210ReadsAsWritten() throws {
        XCTAssertEqual(BarMagnificationStore.decode(try XCTUnwrap(shippedMagnificationFile)),
                       ["PRIMARY|2560|16": .magnifies, "BUILTIN|1511|9": .doesNotMagnify])
    }

    private var primaryLooksFile: String { BarKey.looks(display: "PRIMARY", screen: primary.size) }

    /// The names row's looks a run captured on the primary screen over `background`, `top` below the bar's top.
    private func namesRowLooks(over background: String = "hills", top: CGFloat = 7.5) throws -> CaptionLooks {
        var looks = CaptionLooks()
        var found: [String: NativeCaptionLook] = [:]
        for caption in mainBar.captions {
            var made = try look(top: top)
            made.textColor = cgColor(namesRowText)
            made.barColor = cgColor((10, 10, 40))
            found[CaptionLooks.keys(bar: mainBar, caption: caption).exact] = made
        }
        _ = looks.finish(looks.capture(of: [mainBar], attempt: 1),
                         CaptionLooks.Result(found: found, backgrounds: [primaryKey: background]), movedOn: [])
        return looks
    }

    /// The names row's looks as read back from disk after a launch.
    private func namesRowLooksFromDisk(over background: String = "hills") throws -> [String: CaptionLooks.ScreenLooks] {
        let kept = try XCTUnwrap(try namesRowLooks(over: background).screenLooks(primaryKey))
        let read = try XCTUnwrap(CaptionLookStore.decode(try XCTUnwrap(CaptionLookStore.encode(kept))))
        return [primaryLooksFile: read]
    }

    func testAScreensLooksSurviveTheTripToDiskWithTheirBackground() throws {
        let kept = try XCTUnwrap(try namesRowLooks().screenLooks(primaryKey))
        XCTAssertEqual(kept.entries.map(\.exact), ["Desktop 1|Mail|40", "Desktop 2|Code|40"])
        XCTAssertEqual(kept.entries.map(\.name), ["Mail|40", "Code|40"])
        let read = try XCTUnwrap(CaptionLookStore.decode(try XCTUnwrap(CaptionLookStore.encode(kept))))
        XCTAssertEqual(read.background, "hills")
        XCTAssertEqual(read.entries.map(\.exact), kept.entries.map(\.exact))
        XCTAssertEqual(read.entries.map(\.name), kept.entries.map(\.name))
        let look = try XCTUnwrap(read.entries.first?.look)
        let plain = try XCTUnwrap(look.plain)
        XCTAssertEqual(plain.top, 7.5)
        XCTAssertEqual(plain.frame, CGRect(x: -43, y: -12.5, width: 86, height: 25))
        XCTAssertEqual(plain.image.width, 1)
        assertColor(try components(try XCTUnwrap(look.textColor)), namesRowText)
        assertColor(try components(try XCTUnwrap(look.barColor)), (10, 10, 40))
        XCTAssertNil(CaptionLooks().screenLooks(primaryKey))
    }

    /// Every kept capture keeps its screens' looks again: a screen's file is written only once what it would hold
    /// changes.
    func testAScreensLooksAreWrittenAgainOnlyOnceWhatTheyWouldHoldChanges() throws {
        let written = try namesRowScreenLooks()
        let variations = try variations(of: written)
        XCTAssertTrue(written.holdsSame(as: variations.same))
        for (field, changed) in variations.changed { XCTAssertFalse(written.holdsSame(as: changed), field) }
        let data = try XCTUnwrap(CaptionLookStore.encode(written))
        let read = try XCTUnwrap(CaptionLookStore.decode(data))
        XCTAssertTrue(read.holdsSame(as: try XCTUnwrap(CaptionLookStore.decode(data))))
        XCTAssertEqual(read.entries.map(\.look.capturedX), [600, 600])
        XCTAssertEqual(read.entries.map(\.look.refreshLevels), [3, 3])
    }

    /// A screen's looks hold the same as others exactly when their files would, each field the file holds, and its
    /// list of looks, changed in turn. The fields are pinned to those varied: one added to the file fails this until a
    /// variation of it is added, and then until the comparison takes it in.
    func testAScreensLooksHoldTheSameAsOthersExactlyWhenTheirFilesWould() throws {
        let written = try namesRowScreenLooks()
        let file = try XCTUnwrap(CaptionLookStore.encode(written))
        let variations = try variations(of: written)
        XCTAssertEqual(try fields(of: file), Set(variations.changed.keys).subtracting(["looks"]).union(["version"]))
        for (field, other) in [("none", variations.same)] + variations.changed.map({ ($0.key, $0.value) }) {
            XCTAssertEqual(written.holdsSame(as: other), CaptionLookStore.encode(other) == file, field)
        }
    }

    /// The fields of the property list `file` holds, a nested one by its path, a list's by its first element's.
    private func fields(of file: Data) throws -> Set<String> {
        func leaves(_ dictionary: [String: Any], prefix: String) -> [String] {
            dictionary.flatMap { key, value -> [String] in
                if let nested = value as? [String: Any] { return leaves(nested, prefix: "\(prefix)\(key).") }
                if let list = value as? [[String: Any]], let first = list.first {
                    return leaves(first, prefix: "\(prefix)\(key).")
                }
                return [prefix + key]
            }
        }
        let stored = try PropertyListSerialization.propertyList(from: file, format: nil) as? [String: Any]
        return Set(leaves(try XCTUnwrap(stored), prefix: ""))
    }

    /// The names row's looks as a screen's file holds them, each made of the bar behind it, as WindowManager's plates
    /// are, so the file holds every field a look has.
    private func namesRowScreenLooks(over background: String = "hills", top: CGFloat = 7.5) throws
        -> CaptionLooks.ScreenLooks {
        let looks = try XCTUnwrap(try namesRowLooks(over: background, top: top).screenLooks(primaryKey))
        return CaptionLooks.ScreenLooks(background: looks.background, entries: looks.entries.map { entry in
            var look = entry.look
            look.capturedX = 600
            look.refreshLevels = 3
            return CaptionLooks.ScreenLooks.Entry(exact: entry.exact, name: entry.name, look: look)
        })
    }

    /// `written` captured again as it is, and changed in each field its file holds but its version, by the field's
    /// path, and with fewer looks ("looks").
    private func variations(of written: CaptionLooks.ScreenLooks) throws
        -> (same: CaptionLooks.ScreenLooks, changed: [String: CaptionLooks.ScreenLooks]) {
        typealias Variant = NativeCaptionLook.Variant
        let first = try XCTUnwrap(written.entries.first)
        let plain = try XCTUnwrap(first.look.plain), current = try XCTUnwrap(first.look.current)
        func variant(_ base: Variant, frame: CGRect? = nil, top: CGFloat? = nil, image: CGImage? = nil,
                     baseline: CGFloat? = nil) -> Variant {
            Variant(frame: frame ?? base.frame, top: top ?? base.top, image: image ?? base.image,
                    baseline: baseline ?? base.baseline)
        }
        func look(plain: Variant? = nil, current: Variant? = nil, wasCurrent: Bool? = nil, summary: String? = nil,
                  textColor: CGColor? = nil, barColor: CGColor? = nil, capturedX: CGFloat? = nil,
                  refreshLevels: Double? = nil) -> NativeCaptionLook {
            var made = NativeCaptionLook(
                plain: plain ?? first.look.plain, current: current ?? first.look.current,
                wasCurrent: wasCurrent ?? first.look.wasCurrent, summary: summary ?? first.look.summary)
            made.textColor = textColor ?? first.look.textColor
            made.barColor = barColor ?? first.look.barColor
            made.capturedX = capturedX ?? first.look.capturedX
            made.refreshLevels = refreshLevels ?? first.look.refreshLevels
            return made
        }
        func changed(exact: String? = nil, name: String? = nil, look: NativeCaptionLook? = nil)
            -> CaptionLooks.ScreenLooks {
            let entry = CaptionLooks.ScreenLooks.Entry(
                exact: exact ?? first.exact, name: name ?? first.name, look: look ?? first.look)
            return CaptionLooks.ScreenLooks(
                background: written.background, entries: [entry] + written.entries.dropFirst())
        }
        let moved = plain.frame.offsetBy(dx: 1, dy: 0)
        let repainted = try redrawn(plain.image, painting: (255, 0, 0))
        return (try namesRowScreenLooks(), [
            "background": try namesRowScreenLooks(over: "desert"),
            "looks": CaptionLooks.ScreenLooks(
                background: written.background, entries: Array(written.entries.prefix(1))),
            "looks.exact": changed(exact: "Desktop 9|Mail|40"), "looks.name": changed(name: "Post|40"),
            "looks.wasCurrent": changed(look: look(wasCurrent: !first.look.wasCurrent)),
            "looks.summary": changed(look: look(summary: "measured otherwise")),
            "looks.textColor": changed(look: look(textColor: cgColor((120, 120, 130)))),
            "looks.barColor": changed(look: look(barColor: cgColor((40, 10, 10)))),
            "looks.capturedX": changed(look: look(capturedX: 692)),
            "looks.refreshLevels": changed(look: look(refreshLevels: 4)),
            "looks.plain.frame": changed(look: look(plain: variant(plain, frame: moved))),
            "looks.plain.top": changed(look: look(plain: variant(plain, top: plain.top + 1))),
            "looks.plain.baseline": changed(look: look(plain: variant(plain, baseline: plain.baseline + 1))),
            "looks.plain.png": changed(look: look(plain: variant(plain, image: repainted))),
            "looks.current.frame": changed(look: look(current: variant(current, frame: moved))),
            "looks.current.top": changed(look: look(current: variant(current, top: current.top + 1))),
            "looks.current.baseline": changed(look: look(current: variant(current, baseline: current.baseline + 1))),
            "looks.current.png": changed(look: look(current: variant(current, image: repainted))),
        ])
    }

    /// The first session after a launch: the names row's labels are drawn from their first frame, with no capture.
    func testNamesRowCaptionsTakeTheirLooksFromDiskWithNoCapture() throws {
        var looks = CaptionLooks()
        XCTAssertEqual(looks.adopt(try namesRowLooksFromDisk(), screens: [primaryInfo], current: [primaryKey: "hills"]),
                       2)
        for caption in mainBar.captions {
            guard case .captured(let found) = MissionControlLabels.lookSource(
                for: caption, on: mainBar, strip: nil, leaving: nil, looks: &looks)
            else { return XCTFail("\(caption.name) has no look") }
            XCTAssertTrue(found.exact)
            XCTAssertEqual(found.look.plain?.top, 7.5)
        }
        assertColor(try components(try XCTUnwrap(looks.measuredColors(onScreen: primaryKey, height: 146).bar)),
                    (10, 10, 40))
    }

    /// After a wallpaper or appearance change, what was kept shows another background: the native captions show
    /// until captured again.
    func testLooksKeptOverAnotherBackgroundAreNotDrawn() throws {
        var looks = CaptionLooks()
        XCTAssertEqual(looks.adopt(try namesRowLooksFromDisk(), screens: [primaryInfo],
                                   current: [primaryKey: "desert"]), 0)
        guard case .awaited = MissionControlLabels.lookSource(
            for: mail, on: mainBar, strip: nil, leaving: nil, looks: &looks)
        else { return XCTFail("a look kept over another background drawn") }
    }

    func testLooksThisRunCapturedBeatThoseKept() throws {
        var looks = CaptionLooks()
        var found: [String: NativeCaptionLook] = [:]
        found[CaptionLooks.keys(bar: mainBar, caption: mail).exact] = try look(top: 9)
        _ = looks.finish(looks.capture(of: [bar(primary, [mail])], attempt: 1),
                         CaptionLooks.Result(found: found, backgrounds: [primaryKey: "hills"]), movedOn: [])
        XCTAssertEqual(looks.adopt(try namesRowLooksFromDisk(), screens: [primaryInfo], current: [primaryKey: "hills"]),
                       1)
        XCTAssertEqual(looks.look(for: mail, on: mainBar)?.look.plain?.top, 9)
        XCTAssertEqual(looks.look(for: code, on: mainBar)?.look.plain?.top, 7.5)
        // Captured this run over another background than those kept: none taken.
        var repainted = try namesRowLooks(over: "desert", top: 9)
        XCTAssertEqual(repainted.adopt(try namesRowLooksFromDisk(), screens: [primaryInfo],
                                       current: [primaryKey: "hills"]), 0)
    }

    /// A screen's looks are kept by its display and size: wherever the display is arranged, but not at another size.
    func testLooksAreKeptByDisplayAndScreenSize() throws {
        let moved = ScreenInfo(frame: CGRect(x: -2560, y: 0, width: 2560, height: 1440), displayID: 7,
                               uuid: "PRIMARY", scale: 2)
        let movedKey = CaptionLooks.screenKey(moved.frame)
        var looks = CaptionLooks()
        XCTAssertEqual(looks.adopt(try namesRowLooksFromDisk(), screens: [moved], current: [movedKey: "hills"]), 2)
        let movedBar = bar(moved.frame, [mail])
        XCTAssertEqual(looks.look(for: mail, on: movedBar)?.exact, true)
        let resized = ScreenInfo(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), displayID: 1, uuid: "PRIMARY",
                                 scale: 2)
        var other = CaptionLooks()
        XCTAssertEqual(other.adopt(try namesRowLooksFromDisk(), screens: [resized], current: [primaryKey: "hills"]), 0)
    }

    // MARK: - Motion recording

    func testDrawnLabelsAreLoggedByKeyAtTheirFrames() {
        let labels = [
            DrawnLabel(key: "12", frame: CGRect(x: 1180.5, y: -4, width: 76.5, height: 20)),
            DrawnLabel(key: "7", frame: CGRect(x: 2600, y: 1023.04, width: 80, height: 22)),
        ]
        XCTAssertEqual(
            MissionControlMotionRecorder.drawnLine(labels),
            "ours 12@1180.5,-4.0,76.5,20.0 7@2600.0,1023.0,80.0,22.0")
    }

    func testAFrameWithNoLabelsIsStillLogged() {
        XCTAssertEqual(MissionControlMotionRecorder.drawnLine([]), "ours")
    }

    /// Left out as an application, Spaceman's windows made after a film starts are left out too.
    func testTheFilmOfMacOSAloneLeavesOutSpacemanItself() {
        let applications: [(pid: pid_t, name: String)] = [(1, "Dock"), (getpid(), "Spaceman"), (2, "Finder")]
        XCTAssertEqual(MissionControlMotionRecorder.spaceman(among: applications) { $0.pid }.map(\.name), ["Spaceman"])
    }

    /// Films a start brings in after the recorder was stopped would film on, unseen, until the next launch.
    func testFilmsStartedBeforeAStopAreStoppedAsTheyComeIn() {
        var starts = FilmStarts()
        var stopped: [String] = []
        XCTAssertTrue(starts.start(filming: true, filmsRunning: false))
        starts.stop()
        XCTAssertEqual(starts.landed(["native", "shown"]) { stopped.append($0) }, [])
        XCTAssertEqual(stopped, ["native", "shown"])
    }

    /// Started again while its first start was under way, the recorder was left on with no films: those the first
    /// start brings in serve the second.
    func testFilmsStartedBeforeAStopServeAStartMadeWhileTheyCameIn() {
        var starts = FilmStarts()
        var stopped: [String] = []
        XCTAssertTrue(starts.start(filming: true, filmsRunning: false))
        starts.stop()
        XCTAssertFalse(starts.start(filming: true, filmsRunning: false))
        XCTAssertEqual(starts.landed(["native", "shown"]) { stopped.append($0) }, ["native", "shown"])
        XCTAssertEqual(stopped, [])
        XCTAssertTrue(starts.start(filming: true, filmsRunning: false))
    }

    /// Started again, after a stop, with the video turned off or the screen no longer recordable, the recorder
    /// films nothing: the first start's films are stopped as they come in, and none start with films running.
    func testFilmsAreWantedOnlyByAStartThatWouldFilm() {
        var starts = FilmStarts()
        var stopped: [String] = []
        XCTAssertTrue(starts.start(filming: true, filmsRunning: false))
        starts.stop()
        XCTAssertFalse(starts.start(filming: false, filmsRunning: false))
        XCTAssertEqual(starts.landed(["native", "shown"]) { stopped.append($0) }, [])
        XCTAssertEqual(stopped, ["native", "shown"])
        XCTAssertFalse(starts.start(filming: true, filmsRunning: true))
    }

    func testTheFilmedBandIs150PointsUnlessAskedOtherwise() {
        XCTAssertEqual(MissionControlMotionRecorder.band(0, displayHeight: 1440), 150)
        XCTAssertEqual(MissionControlMotionRecorder.band(-20, displayHeight: 1440), 150)
        XCTAssertEqual(MissionControlMotionRecorder.band(80, displayHeight: 1440), 80)
    }

    func testTheFilmedBandIsEven() {
        XCTAssertEqual(MissionControlMotionRecorder.band(151, displayHeight: 1440), 152)
        XCTAssertEqual(MissionControlMotionRecorder.band(100.4, displayHeight: 1440), 100)
        XCTAssertEqual(MissionControlMotionRecorder.band(0.5, displayHeight: 1440), 2)
    }

    func testTheFilmedBandStaysWithinTheDisplay() {
        XCTAssertEqual(MissionControlMotionRecorder.band(5000, displayHeight: 1440), 1440)
        XCTAssertEqual(MissionControlMotionRecorder.band(5000, displayHeight: 1117), 1116)
    }

    func testTheTallyWaitsForItsInterval() {
        var tally = FrameTally(name: "video", interval: 5)
        XCTAssertNil(tally.count(.complete(shown: 10, written: true), at: 10.01))
        XCTAssertNil(tally.count(.idle, at: 14.9))
    }

    func testTheTallySumsUpEachInterval() {
        var tally = FrameTally(name: "video", interval: 5)
        _ = tally.count(.complete(shown: 10, written: true), at: 10.01)
        _ = tally.count(.complete(shown: 10.05, written: false), at: 10.07)
        _ = tally.count(.idle, at: 12)
        _ = tally.count(.other, at: 13)
        XCTAssertEqual(
            tally.count(.complete(shown: 15, written: true), at: 15.01),
            "video tally 5.0s: 3 complete, 1 idle, 1 other, 1 unwritten, longest gap 4950.0ms, "
                + "longest delay 20.0ms")
    }

    func testTheTallyStartsAfreshAfterEachSummaryButCarriesTheGapOn() {
        var tally = FrameTally(name: "video", interval: 5)
        _ = tally.count(.complete(shown: 10, written: true), at: 10.01)
        _ = tally.count(.idle, at: 15.01)
        XCTAssertNil(tally.count(.complete(shown: 15.1, written: true), at: 15.11))
        XCTAssertEqual(
            tally.summary(at: 16),
            "video tally 0.9s: 1 complete, 0 idle, 0 other, 0 unwritten, longest gap 5100.0ms, "
                + "longest delay 10.0ms")
        XCTAssertNil(tally.summary(at: 17))
    }

    func testTheTallyIsNamedForItsFilmInEverySummary() {
        var tally = FrameTally(name: "shown", interval: 5)
        _ = tally.count(.complete(shown: 10, written: true), at: 10.01)
        XCTAssertEqual(
            tally.summary(at: 11),
            "shown tally 1.0s: 1 complete, 0 idle, 0 other, 0 unwritten, longest gap 0.0ms, longest delay 10.0ms")
        _ = tally.count(.idle, at: 12)
        XCTAssertEqual(
            tally.summary(at: 12.5),
            "shown tally 0.5s: 0 complete, 1 idle, 0 other, 0 unwritten, longest gap 0.0ms, longest delay 0.0ms")
    }

    func testABarReadingLogsEveryButtonsRawFrameByBar() {
        let line = SpacesBarProbe.line("wm", bars: [
            [(title: "Desktop 1", frame: CGRect(x: 1180.26, y: 60, width: 120, height: 77.04)),
             (title: "Mail", frame: CGRect(x: 1310, y: 60, width: 120, height: 77))],
            [(title: "Desktop 1", frame: CGRect(x: 3424, y: 940.5, width: 96, height: 24))],
        ])
        XCTAssertEqual(
            line, "wm Desktop 1@1180.3,60.0,120.0,77.0 Mail@1310.0,60.0,120.0,77.0 "
                + "| Desktop 1@3424.0,940.5,96.0,24.0")
    }

    func testACaptureReportSaysWhatMatchedAndWhyTheRestMissed() throws {
        let captions = Array(syntheticCaptions) + [
            CaptionToMatch(key: "silent", centre: CGPoint(x: 400, y: 20), barTop: 0, barBottom: 40, maxWidth: 96,
                           covers: "Desktop 4", name: "Quiet"),
        ]
        let matches = MissionControlCaptionLook.Matches(
            looks: ["current": try look(top: 7.5), "other": try look(top: 7.5)],
            misses: ["empty": "contrast 0, not over 40"])
        let report = CaptureReport(displayID: 2, asked: 10, taken: 10.0124, captions: captions, matches: matches)
        XCTAssertEqual(
            report.line(attempt: 1, outcome: .kept, moved: false),
            "capture display 2 attempt 1 kept, bars at rest, bar h 40, shot in 12ms: "
                + "matched \"Desktop 1\" h 25.0, \"Desktop 2\" h 25.0; "
                + "missed \"Desktop 3\" (contrast 0, not over 40), \"Desktop 4\" (no reason given)")
    }

    func testACaptureReportSaysWhenTheBarsMovedAndNothingMatched() {
        let report = CaptureReport(displayID: 1, asked: 5, taken: 5.03, captions: Array(syntheticCaptions.prefix(1)),
                                   matches: .init(misses: ["current": "cut off at the screen's edge"]))
        XCTAssertEqual(
            report.line(attempt: 4, outcome: .moved, moved: true),
            "capture display 1 attempt 4 moved, bars moved, bar h 40, shot in 30ms: matched none; "
                + "missed \"Desktop 1\" (cut off at the screen's edge)")
    }
}

private extension BarLayout {
    /// This layout following its thumbnails to `frames`, taken as they are, placed by the Dock's geometry.
    func following(count: Int?, frames: [CGRect]?) -> BarLayout? {
        following(count: count, frames: frames, normalisedBy: .identity, geometry: DockGeometry(),
                  labelHeight: MissionControlLabelOverlay.labelHeight)
    }
}
