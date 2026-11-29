//
//  FakeDock.swift
//  SpacemanTests
//
//  The Dock of macOS 26 as a tracker test has it: its Spaces Bars laid out as measured, where measurements exist,
//  and a reader that reads them as `DockReader` does, the test deciding what the Dock shows and how slowly it
//  answers.
//

import AppKit
import XCTest
@testable import Spaceman

/// How the Dock lays a screen's Spaces Bar out on macOS 26, and where each figure comes from: measured on the owner's
/// 2560x1440 primary and 1728x1117 built-in displays, as `BarGeometryTests`, `MissionControlLabelsTests` and
/// `DockMotion` record, or invented where nothing was measured.
struct DockMeasures {
    /// The bar of names' height (measured), and how far below the bar's top its captions' middles sit.
    let namesHeight: CGFloat
    let namesCaptionY: CGFloat
    /// The bar of thumbnails' height (measured).
    let thumbnailsHeight: CGFloat
    /// Thumbnails' widths and pitches as measured, by their number.
    let measuredWidths: [Int: (width: CGFloat, pitch: CGFloat)]
    /// The widest a thumbnail grows with room to spare.
    let widestThumbnail: CGFloat
    /// A magnified thumbnail's width, and its neighbours', for the thumbnails' width.
    let magnifiedWidths: (CGFloat) -> (magnified: CGFloat, beside: CGFloat)

    /// The names' pitch and size in the bar of names: invented, no measurement of either existing.
    static let namesPitch: CGFloat = 92
    static let nameSize = CGSize(width: 80, height: 24)
    /// The margin at each end of thumbnails filling the screen, measured on the primary (`predictedCentres`), and
    /// their gap for their width, from the widths measured there: 27/135 at 15, 29/145 at 14.
    static let fullMargin: CGFloat = 77.5
    static let gapRatio: CGFloat = 0.2

    /// The primary's: its names row 40pt tall (measured), its captions at y 20, the middle of the row, so the ride
    /// down onto a magnified thumbnail, to 136, is about the 112pt `DockMotion.growCaptions` was filmed riding; the
    /// thumbnails' bar 146pt (measured); 16, 15 and 14 thumbnails as measured; at most as wide as at 14 (invented);
    /// magnified to 164 with neighbours at 104 (measured at 16, held at every number, invented).
    static let primary = DockMeasures(
        namesHeight: 40, namesCaptionY: 20, thumbnailsHeight: 146,
        measuredWidths: [16: (127, 152), 15: (135, 162), 14: (145, 174)], widestThumbnail: 145,
        magnifiedWidths: { _ in (164, 104) })

    /// The primary's magnified thumbnail and its neighbours, measured at 16, for the 127 those thumbnails are.
    private static let measuredMagnification = (magnified: 164.0 / 127, beside: 104.0 / 127)

    /// The built-in's: its names row 72pt and its thumbnails' bar 164pt (both measured); the rest invented, as on the
    /// primary: captions 20pt above the names row's foot, thumbnails filling the screen as there, at most 140 wide
    /// (`BarGeometryTests.testAFewThumbnailsKeepTheirSizeAndStayCentred`'s), magnified as there for their width: scaled from the
    /// primary's measurements, 107 with neighbours at 68 for the 83 of 16.
    static let builtIn = DockMeasures(
        namesHeight: 72, namesCaptionY: 52, thumbnailsHeight: 164, measuredWidths: [:], widestThumbnail: 140,
        magnifiedWidths: { width in
            ((width * measuredMagnification.magnified).rounded(), (width * measuredMagnification.beside).rounded())
        })

    static func of(_ screen: ScreenInfo) -> DockMeasures {
        screen.frame.width == 2560 ? primary : builtIn
    }
}

/// A Spaces Bar on one of the fake system's screens as the Dock lays it out on macOS 26: a row of names, or
/// thumbnails across the screen, magnified about the hovered one where the bar magnifies, as `DockMeasures` has them.
/// Thumbnails stand centred down the bar, as tall for their width as their screen, as filmed (`plateCeiling`).
struct DockBar: CustomStringConvertible {
    let screen: ScreenInfo
    let count: Int
    let expanded: Bool
    /// How far right of the middle the thumbnails sit, as when the bar grew under a pointer off it.
    var dx: CGFloat = 0
    /// The thumbnail magnified under the pointer, by place, its neighbours shrunk, each about its middle (invented:
    /// the Dock moves the others a little too).
    var magnified: Int?
    /// The places whose thumbnails have no title, as while the Dock makes one (invented).
    var untitled: Set<Int> = []

    static func names(_ count: Int, on screen: ScreenInfo = FakeSystem.screen) -> DockBar {
        DockBar(screen: screen, count: count, expanded: false)
    }

    static func thumbnails(
        _ count: Int, on screen: ScreenInfo = FakeSystem.screen, dx: CGFloat = 0, magnified: Int? = nil
    ) -> DockBar {
        DockBar(screen: screen, count: count, expanded: true, dx: dx, magnified: magnified)
    }

    var measures: DockMeasures { .of(screen) }
    var frame: CGRect { screen.frame }

    var description: String {
        let place = screen.displayID == FakeSystem.screen.displayID ? "" : " on display \(screen.displayID)"
        guard expanded else { return "names row of \(count)" + place }
        return "\(count) thumbnails" + place + (dx == 0 ? "" : String(format: " %.0f off the middle", dx))
            + (magnified.map { ", \($0 + 1) magnified" } ?? "")
            + (untitled.isEmpty ? "" : ", " + untitled.sorted().map { "\($0 + 1)" }.joined(separator: ", ")
                + " untitled")
    }

    var height: CGFloat { expanded ? measures.thumbnailsHeight : measures.namesHeight }

    /// The thumbnails' width and pitch: as measured for as many, else filling the screen, no wider than they grow.
    var thumbnailWidth: CGFloat {
        if let measured = measures.measuredWidths[count] { return measured.width }
        let filling = (frame.width - 2 * DockMeasures.fullMargin)
            / (CGFloat(count) + CGFloat(count - 1) * DockMeasures.gapRatio)
        return min(measures.widestThumbnail, filling.rounded())
    }

    var pitch: CGFloat {
        guard expanded else { return DockMeasures.namesPitch }
        return measures.measuredWidths[count]?.pitch ?? (thumbnailWidth * (1 + DockMeasures.gapRatio)).rounded()
    }

    /// The middle of the thumbnail or name at `place`.
    func middle(of place: Int) -> CGFloat {
        frame.midX + dx + (CGFloat(place) - CGFloat(count - 1) / 2) * pitch
    }

    /// Where the pointer reaches the name at `place`, or the middle of the thumbnail there.
    func point(at place: Int) -> CGPoint {
        CGPoint(x: middle(of: place), y: frame.minY + (expanded ? height / 2 : measures.namesCaptionY))
    }

    /// Each thumbnail's or name's frame, with the bar at rest. A name's sits above its caption, as
    /// `captionCentre(below:)` places a caption under it, a label being `FakeText.labelHeight` tall.
    var frames: [CGRect] {
        (0..<count).map { place in
            guard expanded else {
                let size = DockMeasures.nameSize
                let bottom = frame.minY + measures.namesCaptionY - 18 - FakeText.labelHeight / 2
                return CGRect(x: middle(of: place) - size.width / 2, y: bottom - size.height, width: size.width,
                              height: size.height)
            }
            var width = thumbnailWidth
            if let magnified {
                let widths = measures.magnifiedWidths(width)
                if place == magnified { width = widths.magnified }
                if abs(place - magnified) == 1 { width = widths.beside }
            }
            let tall = width * frame.height / frame.width
            return CGRect(x: middle(of: place) - width / 2, y: frame.minY + (height - tall) / 2, width: width,
                          height: tall)
        }
    }

    /// How far below its screen's top the caption of the thumbnail or name at `place` sits, as `captionCentre`
    /// places it under the frame the Dock gives it.
    func captionY(at place: Int) -> CGFloat {
        DockGeometry().captionCentre(below: frames[place], labelHeight: FakeText.labelHeight).y - frame.minY
    }

    /// How far below `screen`'s top a capture's look of a names-row caption starts: 25pt tall about the caption.
    static func lookTop(on screen: ScreenInfo) -> CGFloat {
        names(1, on: screen).captionY(at: 0) - 12.5
    }

    /// How far below `screen`'s top a capture's strip of its thumbnails' captions starts: 30pt tall about a
    /// magnified thumbnail's caption, its baseline 19pt down it.
    static func stripTop(on screen: ScreenInfo) -> CGFloat {
        thumbnails(16, on: screen, magnified: 0).captionY(at: 0) - 15
    }

    /// The thumbnail whose frame holds `x`, if any. Fails the test if two frames overlap, which leaves it to their
    /// order which holds it.
    func place(holding x: CGFloat) -> Int? {
        let frames = frames
        for (left, right) in zip(frames, frames.dropFirst()) where left.maxX > right.minX {
            XCTFail("\(self) lays out overlapping thumbnails: \(left) and \(right)")
        }
        return frames.firstIndex { $0.minX <= x && x < $0.maxX }
    }

    /// This bar with nothing magnified.
    var unmagnified: DockBar {
        var bar = self
        bar.magnified = nil
        return bar
    }

    /// The thumbnail the Dock captions under the pointer at `x`: the one whose middle is nearest, as far as half the
    /// gap past the end ones. Worked out here apart from `ShownLabels`, which the tracker decides by.
    func hovered(at x: CGFloat) -> Int? {
        let frames = frames
        guard let first = frames.first, let last = frames.last else { return nil }
        let gap = count > 1 ? frames[1].minX - frames[0].maxX : 0
        guard x >= first.minX - gap / 2, x < last.maxX + gap / 2 else { return nil }
        return frames.indices.min { abs(frames[$0].midX - x) < abs(frames[$1].midX - x) }
    }

    /// The button that adds a desktop, in the bar's top right corner (invented).
    var addButton: CGRect {
        expanded ? CGRect(x: frame.maxX - 60, y: frame.minY + 50, width: 44, height: 44)
            : CGRect(x: frame.maxX - 40, y: frame.minY + 8, width: 24, height: 24)
    }

    /// The bar as the Dock reader measures it with the bar `retraction` of its height off the screen, macOS listing
    /// `spaces` on its display, its captions matched as a session labelling unnamed spaces or not matches them, and
    /// why they match none, as `captions(_:screen:)` matches them: against every space of the display, none when
    /// the Dock shows more or fewer. Each thumbnail is the element `element` gives the space at its place in the
    /// Dock's own list, `shows`, which is macOS's but while the Dock catches up with it, one past those the element
    /// of its place, so a reader can follow it as the Dock moves it.
    func measured(
        spaces: [String], shows: [String]? = nil, retraction: CGFloat = 0, labelsUnnamed: Bool,
        storedNames: [String: SpaceNameInfo], geometry: BarGeometry = DockGeometry(), element: (String) -> AXUIElement
    ) -> (layout: BarLayout, mismatch: String?) {
        let lift = retraction * height
        let shown = shows ?? spaces
        let found: [AX.Button] = frames.enumerated().map { place, frame in
            let key = shown.indices.contains(place) ? shown[place] : "\(screen.displayID) place \(place)"
            return (element(key), frame.offsetBy(dx: 0, dy: -lift),
                    untitled.contains(place) ? "" : "Desktop \(place + 1)")
        }
        let matched = MissionControlLabels.captions(
            found, spaceIDs: spaces, labelsUnnamed: labelsUnnamed, storedNames: storedNames, geometry: geometry,
            labelHeight: FakeText.labelHeight)
        let layout = BarLayout(
            bar: nil, firstButton: found.first?.element,
            frame: CGRect(x: frame.minX, y: frame.minY - lift, width: frame.width, height: height),
            firstButtonX: found.first?.frame.minX, screen: frame, displayID: screen.displayID,
            captions: matched.captions, buttons: found.map { ($0.element, $0.title, $0.frame) },
            spaceIDs: spaces.count == found.count ? spaces : [], lastButton: found.last?.element,
            lastButtonX: found.last?.frame.minX, addButton: addButton.offsetBy(dx: 0, dy: -lift))
        return (layout, matched.mismatch)
    }

    /// The bar's layout as `measured` has it, every thumbnail one element, for a test that follows none.
    func layout(
        spaces: [String], retraction: CGFloat = 0, labelsUnnamed: Bool, storedNames: [String: SpaceNameInfo]
    ) -> BarLayout {
        measured(spaces: spaces, retraction: retraction, labelsUnnamed: labelsUnnamed, storedNames: storedNames) { _ in
            Self.anyElement
        }.layout
    }

    private static let anyElement = AXUIElementCreateApplication(getpid())
}

/// The Dock's Spaces Bars as `DockReader` reads them, from a Dock the test moves. A request starts one read, unless
/// one is under way, stamped just after it is asked for, as `DockReader` stamps it once on its queue, and answered
/// `latency` later, or once the Dock is no longer busy or hung. `DockReader` sets `axMessagingTimeout` on the Dock's
/// application element alone, as a timeout set on any element but the system-wide one holds for that element only
/// (`AXUIElement.h`): a call on it to a Dock hung longer times out, and a read making one, as a measure's first does,
/// lands empty then. A call on a bar or a thumbnail waits up to the global default, `defaultTimeout`, so a read
/// following bars waits out a shorter hang and follows. On macOS 26, left as it is, that blocks the reader's queue
/// for as long as the Dock hangs, up to seconds. The latest reading is a read that lands within the wait, or else
/// the one before. A read follows the bars measured already, and the thumbnails of those
/// `magnification` follows, each by its element, the space it shows; it measures everything afresh as `DockReader`
/// does: for a session's first, a bar gone, reshaped or slid sideways other than together, the thumbnails followed
/// changed in number or come to rest off their place, every `measureInterval` while allowed, and after
/// `remeasureSoon`. Each read answers with what the Dock shows as it answers, and the thumbnail the Dock has
/// selected on each bar measured, by its element.
final class FakeDockReader: BarReader {

    /// What the Dock shows: its bars, how far off their screens, whether Mission Control is up at all, the space
    /// whose thumbnail it has selected on each display, which it moves the moment it changes, before macOS
    /// announces the space, and the spaces whose thumbnails it shows on each, in order, as it last laid them out,
    /// which macOS's list may have moved on from.
    struct Shown {
        var bars: [DockBar] = []
        var retraction: CGFloat = 0
        var missionControl = false
        var selected: [CGDirectDisplayID: String] = [:]
        var lists: [CGDirectDisplayID: [String]] = [:]
    }

    /// A read under way.
    private struct Read {
        let session: Int
        let asked: TimeInterval
        let answers: TimeInterval
        let remeasure: Bool
        let force: Bool
        let magnification: BarMagnification
        /// Whether the Dock is hung past the AX timeout, so the read times out and finds nothing.
        let timesOut: Bool
        /// Whether its call for the first bar's frame timed out, so it measures everything.
        var measuresAll = false
    }

    private(set) var shown = Shown()
    /// How long the Dock takes to answer a read once it isn't busy.
    var latency: TimeInterval = 0.001
    /// Until when the Dock is slow, as while it animates Mission Control open: each call answered within the AX
    /// timeout, but no read finished before then.
    private(set) var busyUntil: TimeInterval = 0
    /// Until when the Dock answers no call, as when hung.
    private(set) var hungUntil: TimeInterval = 0
    /// Told what each read that lands did, when it did more than follow the bars.
    var onRead: ((String) -> Void)?
    /// A time as the trace writes it.
    var seconds: (TimeInterval) -> String = { TraceLog.number($0, 4) }
    /// The latest answer time of a read landed ahead of now, as a frame's wait lands one: what it read was the Dock as
    /// it was when landed, so the Dock must not change before then.
    private(set) var answeredAhead: TimeInterval = 0

    private let now: () -> TimeInterval
    private let spaces: (CGDirectDisplayID) -> [String]
    private let storedNames: () -> [String: SpaceNameInfo]

    private var reading = BarReading()
    private var session = 0
    private var inFlight: Read?
    private var screens: [ScreenInfo] = []
    private var labelsUnnamed = false
    private var measureRequested = false
    private var layouts: [BarLayout] = []
    private var layoutsVersion = 0
    private var mismatch: String?
    private var layoutsSession = -1
    private var lastMeasured: TimeInterval = 0
    private var followedBarFrames: [Int: CGRect] = [:]
    private var lastLag: TimeInterval?
    /// Each thumbnail's element, by the space it shows.
    private var elements: [String: AXUIElement] = [:]
    /// Where the bars' parts are as the reader places them: the tracker's geometry, as the Dock reader is given it.
    var geometry: BarGeometry = DockGeometry()

    /// A reader of a Dock at `now`, showing each display's `spaces`, named as `storedNames`.
    init(
        now: @escaping () -> TimeInterval, spaces: @escaping (CGDirectDisplayID) -> [String],
        storedNames: @escaping () -> [String: SpaceNameInfo]
    ) {
        self.now = now
        self.spaces = spaces
        self.storedNames = storedNames
    }

    /// Whether the Dock answers a look for Mission Control within the AX timeout, and shows it.
    var answersMissionControl: Bool {
        shown.missionControl && hungUntil - now() <= Self.timeout
    }

    /// The Dock showing something else from now on: a read due to land before now answers with what it showed.
    func show(_ change: (inout Shown) -> Void) {
        changing()
        change(&shown)
    }

    /// The Dock selecting the thumbnail of `space` on `display`, as it does the moment the space is chosen.
    func select(_ space: String, on display: CGDirectDisplayID) {
        changing()
        shown.selected[display] = space
    }

    /// The Dock busy until `time`: no read lands before then.
    func busy(until time: TimeInterval) {
        changing()
        busyUntil = time
    }

    /// The Dock hung until `time`: a call made before then waits for it, or times out first, as its element has it.
    func hang(until time: TimeInterval) {
        changing()
        hungUntil = time
    }

    /// The Dock, or the spaces or names it shows, about to change: a read due to land before now answers with them as
    /// they were. `DockTraceHarness` fails a change scripted inside a read landed ahead, which answered with them as
    /// they were later.
    func changing() {
        land(before: now())
    }

    /// The Dock answering `latency` after each read is asked for, from now.
    func answer(after latency: TimeInterval) {
        changing()
        self.latency = latency
    }

    // MARK: BarReader

    func begin(dockPID: pid_t, screens: [ScreenInfo], labelsUnnamed: Bool) {
        session += 1
        reading = BarReading(session: session)
        self.screens = screens
        self.labelsUnnamed = labelsUnnamed
    }

    func end() {
        session += 1
        reading = BarReading(session: session)
    }

    func latest(waitingUpTo timeout: TimeInterval) -> BarReading {
        land(before: now() + timeout, including: true)
        return reading
    }

    func request(remeasure: Bool, magnification: BarMagnification) {
        let asked = now()
        land(before: asked, including: true)
        guard inFlight == nil else { return }
        // A read following bars measured this session first asks the first bar for its frame, waiting out a hang up
        // to the default timeout; a measure, its first call on the Dock's application element, up to the AX one.
        let following = layoutsSession == session && !layouts.isEmpty
        let frameTimesOut = following && hungUntil - asked > Self.defaultTimeout
        let measuredFrom = frameTimesOut ? asked + Self.defaultTimeout : asked
        let timesOut = (!following || frameTimesOut) && hungUntil - measuredFrom > Self.timeout
        let answers = timesOut ? measuredFrom + Self.timeout : max(measuredFrom + latency, busyUntil, hungUntil)
        inFlight = Read(session: session, asked: asked, answers: answers, remeasure: remeasure,
                        force: measureRequested, magnification: magnification, timesOut: timesOut,
                        measuresAll: frameTimesOut)
        measureRequested = false
    }

    func remeasureSoon() {
        measureRequested = true
    }

    // MARK: Reading

    /// Lands the read under way if it answers before `time`, or at it, `including` it.
    private func land(before time: TimeInterval, including: Bool = false) {
        guard let read = inFlight, read.answers < time || including && read.answers <= time else { return }
        inFlight = nil
        if read.answers > now() { answeredAhead = max(answeredAhead, read.answers) }
        var notes: [String] = []
        var fresh = self.read(read) { notes.append($0) }
        fresh.answered = read.answers
        fresh.requested = read.asked
        guard fresh.session == session else {
            onRead?("an earlier session's read, answered at \(seconds(read.answers)), discarded")
            return
        }
        notes.forEach { onRead?($0) }
        reading = fresh
        let lag = read.answers - read.asked
        if lastLag.map({ abs($0 - lag) > 0.0005 }) ?? true {
            onRead?(String(format: "dock answers in %.0fms", lag * 1000))
        }
        lastLag = lag
    }

    /// What the Dock shows now, as `DockReader` reads it for `read`.
    private func read(_ read: Read, note: (String) -> Void) -> BarReading {
        let time = read.asked + Self.queueDelay
        if layoutsSession != read.session {
            layouts = []
            layoutsVersion = 0
            mismatch = nil
            layoutsSession = read.session
            lastMeasured = 0
            followedBarFrames = [:]
        }
        let measured = read.timesOut ? [] : shownLayouts()
        let truth = measured.map(\.layout)
        let reading = { (barFrame: CGRect?) in
            BarReading(session: read.session, time: time, layouts: self.layouts, layoutsVersion: self.layoutsVersion,
                       barFrame: barFrame, mismatch: self.mismatch, selected: self.selected(on: truth))
        }
        if !read.measuresAll, let layout = layouts.first, let now = Self.bar(on: layout, in: truth) {
            let reshaped = abs(now.frame.width - layout.frame.width) > 0.5
                || abs(now.frame.height - layout.frame.height) > 0.5
            var shifted = false
            if !read.magnification.follows(layout), let measuredX = layout.firstButtonX,
               let buttonX = Self.frame(of: layout.firstButton, in: now)?.minX {
                shifted = abs(buttonX - measuredX) > 0.5
                let dx = buttonX - measuredX
                if shifted, !reshaped, let lastX = layout.lastButtonX,
                   let lastNow = Self.frame(of: layout.lastButton, in: now)?.minX, abs((lastNow - lastX) - dx) <= 0.5 {
                    layouts[0] = layout.offsetBy(dx: dx)
                    layoutsVersion += 1
                    lastMeasured = time
                    note("dock moves the layout \(TraceLog.number(dx, 1))")
                    return reading(now.frame)
                }
            }
            let due = read.force || read.remeasure && time - lastMeasured >= MissionControlLabels.measureInterval
            if !reshaped, !shifted, !due, followThumbnails(read.magnification, in: truth, note: note) {
                return reading(now.frame)
            }
        }
        lastMeasured = time
        layouts = truth
        mismatch = measured.reduce(nil) { $1.mismatch ?? $0 }
        layoutsVersion += 1
        note(read.timesOut ? "dock times out" : truth.isEmpty ? "dock measures no bar"
             : "dock measures" + (mismatch.map { ", " + $0 } ?? ""))
        return reading(layouts.first?.frame)
    }

    /// `DockReader.followThumbnails`, over the bars the Dock shows, `truth`.
    private func followThumbnails(
        _ magnification: BarMagnification, in truth: [BarLayout], note: (String) -> Void
    ) -> Bool {
        var changed = false
        for (index, layout) in layouts.enumerated() where magnification.follows(layout) {
            guard let now = Self.bar(on: layout, in: truth) else { continue }
            let before = followedBarFrames[index]
            followedBarFrames[index] = now.frame
            guard layout.isWhereMeasured(now: now.frame) else {
                if layout.restsOffItsPlace(now: now.frame, before: before) { return false }
                continue
            }
            let frames = layout.buttons.map { Self.frame(of: $0.element, in: now) }
            guard let followed = layout.following(
                count: now.buttons.count, frames: frames.contains(nil) ? nil : frames.compactMap { $0 },
                geometry: geometry, labelHeight: FakeText.labelHeight)
            else { return false }
            guard followed.buttons.map(\.frame) != layout.buttons.map(\.frame) else { continue }
            layouts[index] = followed
            changed = true
        }
        if changed {
            layoutsVersion += 1
            note("dock follows the thumbnails")
        }
        return true
    }

    /// The bars the Dock shows now, as a measurement finds them: those on the screens of the session, each with why
    /// its captions match no space, if they don't.
    private func shownLayouts() -> [(layout: BarLayout, mismatch: String?)] {
        guard shown.missionControl else { return [] }
        return shown.bars.compactMap { bar in
            guard let screen = screens.first(where: { $0.displayID == bar.screen.displayID }),
                  screen.frame == bar.screen.frame
            else { return nil }
            return bar.measured(spaces: spaces(screen.displayID), shows: shown.lists[screen.displayID],
                                retraction: shown.retraction, labelsUnnamed: labelsUnnamed,
                                storedNames: storedNames(), geometry: geometry, element: element(for:))
        }
    }

    private static let timeout = TimeInterval(MissionControlLabels.axMessagingTimeout)

    /// How long a call on an element with no messaging timeout of its own waits: the global default, about 6 seconds
    /// by Apple's documentation of `AXUIElementSetMessagingTimeout`.
    private static let defaultTimeout: TimeInterval = 6

    /// How long after it is asked for a read starts on `DockReader`'s queue, stamping its reading then: never in the
    /// same instant, invented.
    private static let queueDelay: TimeInterval = 0.000_001

    /// The element of the thumbnail showing `key`, the same each time it is shown: an application element of a
    /// process no test runs, which no AX call is ever made to.
    private func element(for key: String) -> AXUIElement {
        if let known = elements[key] { return known }
        let made = AXUIElementCreateApplication(pid_t(90_000 + elements.count))
        elements[key] = made
        return made
    }

    /// Where `element` is now on `bar`, if the bar still shows it.
    private static func frame(of element: AXUIElement?, in bar: BarLayout) -> CGRect? {
        guard let element else { return nil }
        return bar.buttons.first { CFEqual($0.element, element) }?.frame
    }

    /// The bar the Dock shows now where `layout` was measured, if it still shows one there.
    private static func bar(on layout: BarLayout, in truth: [BarLayout]) -> BarLayout? {
        truth.first { $0.displayID == layout.displayID }
    }

    /// Each measured bar's selected thumbnail, as `DockReader` finds it: the place on the bar as measured of the
    /// element the Dock has selected, while it still shows the bar.
    private func selected(on truth: [BarLayout]) -> [Int?] {
        layouts.map { layout in
            guard Self.bar(on: layout, in: truth) != nil, let space = shown.selected[layout.displayID],
                  let chosen = elements[space]
            else { return nil }
            return layout.buttons.firstIndex { CFEqual($0.element, chosen) }
        }
    }
}
