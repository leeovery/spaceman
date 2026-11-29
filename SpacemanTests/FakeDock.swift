//
//  FakeDock.swift
//  SpacemanTests
//
//  The Dock of macOS 26 as a tracker test has it: its Spaces Bars laid out as measured, where measurements exist,
//  its Accessibility answered from them, and a reader that reads them through `DockReader`'s own logic, the test
//  deciding what the Dock shows and how slowly it answers.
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
    /// (`BarGeometryTests.testAFewThumbnailsKeepTheirSizeAndStayCentred`'s), magnified as there for their width:
    /// scaled from the primary's measurements, 107 with neighbours at 68 for the 83 of 16.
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

    /// The bar's layout as the Dock reader measures it with the Dock showing it alone, `retraction` of its height off
    /// its screen, macOS listing `spaces` on its display, its captions matched with the names `storedNames` as a
    /// session labelling unnamed spaces or not matches them.
    func layout(
        spaces: [String], retraction: CGFloat = 0, labelsUnnamed: Bool, storedNames: [String: SpaceNameInfo]
    ) throws -> BarLayout {
        let dock = FakeDockAccessibility { _ in spaces }
        dock.shown = FakeDockReader.Shown(bars: [self], retraction: retraction, missionControl: true)
        let geometry = DockGeometry()
        let source = BarSource.dock()
        var follower = BarFollower(
            ax: dock, host: .dock, normaliser: source.normaliser,
            matcher: CaptionMatcher(geometry: geometry, labelHeight: FakeText.labelHeight, spaceOrder: { _ in spaces },
                                    storedNames: { storedNames }),
            measureInterval: source.measureInterval)
        let subject = ReadingQueue.Subject(pid: FakeSystem.dockPID, screens: [screen], labelsUnnamed: labelsUnnamed)
        let read = follower.read(
            session: 1, subject: subject, remeasure: false, force: false,
            follows: BarMagnification(geometry: geometry).follows, at: 0)
        return try XCTUnwrap(read.reading.layouts.first, "\(self) measured no bar")
    }
}

/// The calls of one read of a Dock hung until `hungUntil`, made one after another from when the read was asked for:
/// a call made while the Dock hangs waits for it, or times out first. The Dock answers the read `latency` after it
/// began answering, once it is no longer busy and the calls are done; or, the last call having timed out, at once.
struct DockCalls: Equatable {
    private let hungUntil: TimeInterval
    /// When the next call is made.
    private var clock: TimeInterval
    /// Since when the Dock has been answering: since the read was asked for, or the last call that timed out.
    private var answering: TimeInterval
    /// Whether the last call timed out.
    private(set) var timedOut = false

    init(from asked: TimeInterval = 0, hungUntil: TimeInterval = 0) {
        self.hungUntil = hungUntil
        clock = asked
        answering = asked
    }

    /// A call that waits up to `timeout`: whether the Dock answers it.
    mutating func call(waitingUpTo timeout: TimeInterval) -> Bool {
        guard hungUntil - clock <= timeout else {
            clock += timeout
            answering = clock
            timedOut = true
            return false
        }
        clock = max(clock, hungUntil)
        timedOut = false
        return true
    }

    /// When the read answers, its calls made.
    func answer(latency: TimeInterval, busyUntil: TimeInterval) -> TimeInterval {
        timedOut ? clock : max(answering + latency, busyUntil, clock)
    }
}

/// The Dock's Accessibility, as a reader of its Spaces Bars calls it, answered from what the Dock shows: its
/// application element holds Mission Control while it is up, which holds each display's Spaces Bar, which holds the
/// list of its thumbnails and the button that adds a desktop. Each element is the same each time it is shown: a bar,
/// its list and its add button by their display, a thumbnail by the space it shows as the Dock lists them, so a
/// reader can follow it as the Dock moves it. Each is an application element, which no call ever reaches: the app's
/// of the Dock's process, as the poll finds it, the others' of processes no test runs. A call on one no longer shown
/// fails.
///
/// Each call is timed as `calls` has it. `DockReader` sets `axMessagingTimeout` on the Dock's application element
/// alone, as a timeout set on any element but the system-wide one holds for that element only (`AXUIElement.h`): a
/// call on it to a Dock hung longer times out, and fails, and a read making one, as a measure's first does, lands
/// empty then. A call on any other waits up to the global default, `defaultTimeout`, so a read following bars waits
/// out a shorter hang and follows. On macOS 26, left as it is, that blocks the reader's queue for as long as the Dock
/// hangs, up to seconds.
final class FakeDockAccessibility: AXClient {

    /// What the Dock shows.
    var shown = FakeDockReader.Shown()
    /// The calls of the read under way, or of the poll's look for Mission Control.
    var calls = DockCalls()

    /// How long a call on the Dock's application element waits: the AX timeout `DockReader` gives it.
    static let appTimeout = TimeInterval(AXApps.axMessagingTimeout)

    /// How long a call on an element with no messaging timeout of its own waits: the global default, about 6 seconds
    /// by Apple's documentation of `AXUIElementSetMessagingTimeout`.
    static let defaultTimeout: TimeInterval = 6

    /// What an element is.
    private enum Part: Hashable {
        case app
        case missionControl
        case bar(CGDirectDisplayID)
        case list(CGDirectDisplayID)
        case addButton(CGDirectDisplayID)
        /// A thumbnail, by the space it shows.
        case thumbnail(String)
    }

    private let spaces: (CGDirectDisplayID) -> [String]
    private var elements: [Part: AXUIElement] = [:]
    private var parts: [pid_t: Part] = [:]

    /// The Dock listing each display's `spaces`, as macOS does, until it lays them out otherwise.
    init(spaces: @escaping (CGDirectDisplayID) -> [String]) {
        self.spaces = spaces
        _ = element(.app)
    }

    // MARK: AXClient

    func element(ofProcess pid: pid_t) -> AXUIElement {
        if pid != FakeSystem.dockPID { XCTFail("The Dock's element asked for by process \(pid), not the Dock's") }
        return element(.app)
    }

    func children(of element: AXUIElement) -> [AXUIElement] {
        answering(element).map { children(of: $0) } ?? []
    }

    func title(of element: AXUIElement) -> String? {
        switch answering(element) {
        case .missionControl?: return "Mission Control"
        case .bar?: return "Spaces Bar"
        case .thumbnail(let space)?:
            return thumbnail(showing: space).map { $0.bar.untitled.contains($0.place) ? "" : "Desktop \($0.place + 1)" }
        default: return nil
        }
    }

    func identifier(of element: AXUIElement) -> String? {
        guard case .addButton? = answering(element) else { return nil }
        return "mc.spaces.add"
    }

    func childCount(of element: AXUIElement) -> Int? {
        answering(element).map { children(of: $0).count }
    }

    /// The element of the thumbnail the Dock has selected on the list's display, the moment it changes, before macOS
    /// announces the space.
    func selectedChild(of list: AXUIElement) -> AXUIElement? {
        guard case .list(let display)? = answering(list), let space = shown.selected[display] else { return nil }
        return elements[.thumbnail(space)]
    }

    func position(of element: AXUIElement) -> CGPoint? {
        frame(of: element)?.origin
    }

    func frame(of element: AXUIElement) -> CGRect? {
        answering(element).flatMap { frame(of: $0) }
    }

    func frames(of elements: [AXUIElement]) -> [CGRect]? {
        var frames: [CGRect] = []
        for element in elements {
            guard let frame = frame(of: element) else { return nil }
            frames.append(frame)
        }
        return frames
    }

    // MARK: The Dock's elements

    /// What `element` is, if the Dock shows it and answers a call on it now, which waits out a hang or times out first,
    /// as its element has it.
    private func answering(_ element: AXUIElement) -> Part? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, let part = parts[pid] else {
            XCTFail("A call on an element the Dock never showed")
            return nil
        }
        guard calls.call(waitingUpTo: part == .app ? Self.appTimeout : Self.defaultTimeout), isShown(part) else {
            return nil
        }
        return part
    }

    private func isShown(_ part: Part) -> Bool {
        switch part {
        case .app: return true
        case .missionControl: return shown.missionControl
        case .bar(let display), .list(let display), .addButton(let display): return bar(on: display) != nil
        case .thumbnail(let space): return thumbnail(showing: space) != nil
        }
    }

    private func children(of part: Part) -> [AXUIElement] {
        switch part {
        case .app: return shown.missionControl ? [element(.missionControl)] : []
        case .missionControl: return shown.bars.map { element(.bar($0.screen.displayID)) }
        case .bar(let display): return [element(.list(display)), element(.addButton(display))]
        case .list(let display): return bar(on: display).map { spaces(on: $0).map { element(.thumbnail($0)) } } ?? []
        case .addButton, .thumbnail: return []
        }
    }

    /// Where `part` is, `shown.retraction` of its bar's height off its screen.
    private func frame(of part: Part) -> CGRect? {
        switch part {
        case .bar(let display):
            return bar(on: display).map {
                lifted(CGRect(x: $0.frame.minX, y: $0.frame.minY, width: $0.frame.width, height: $0.height), on: $0)
            }
        case .addButton(let display): return bar(on: display).map { lifted($0.addButton, on: $0) }
        case .thumbnail(let space): return thumbnail(showing: space).map { lifted($0.bar.frames[$0.place], on: $0.bar) }
        case .app, .missionControl, .list: return nil
        }
    }

    private func lifted(_ frame: CGRect, on bar: DockBar) -> CGRect {
        frame.offsetBy(dx: 0, dy: -shown.retraction * bar.height)
    }

    /// The bar the Dock shows on `display`, while it shows Mission Control.
    private func bar(on display: CGDirectDisplayID) -> DockBar? {
        guard shown.missionControl else { return nil }
        return shown.bars.first { $0.screen.displayID == display }
    }

    /// The spaces `bar`'s thumbnails show, by place, as the Dock lists them, each place past those its own.
    private func spaces(on bar: DockBar) -> [String] {
        let display = bar.screen.displayID
        let listed = shown.lists[display] ?? spaces(display)
        return (0..<bar.count).map { listed.indices.contains($0) ? listed[$0] : "\(display) place \($0)" }
    }

    /// The bar showing `space`'s thumbnail, and its place there, while the Dock shows it.
    private func thumbnail(showing space: String) -> (bar: DockBar, place: Int)? {
        guard shown.missionControl else { return nil }
        for bar in shown.bars {
            if let place = spaces(on: bar).firstIndex(of: space) { return (bar, place) }
        }
        return nil
    }

    /// The element of `part`, the same each time.
    private func element(_ part: Part) -> AXUIElement {
        if let made = elements[part] { return made }
        let pid = part == .app ? FakeSystem.dockPID : pid_t(90_000 + elements.count)
        let made = AXUIElementCreateApplication(pid)
        elements[part] = made
        parts[pid] = part
        return made
    }
}

/// The Dock's Spaces Bars as `DockReader` reads them, by its own `BarFollower` through `FakeDockAccessibility`, from a
/// Dock the test moves. A request starts one read, unless one is under way, stamped just after it is asked for, as
/// `DockReader` stamps it once on its queue. Its calls, timed by `DockCalls`, tell when it answers: `latency` after it
/// is asked for, or once the Dock is no longer busy or hung, or as a call on a Dock hung longer times out. What it
/// reads is the Dock as it answers. The latest reading is a read that lands within the wait, or else the one before:
/// what the Dock showed as it answered, and the thumbnail it had selected on each bar measured, by its element.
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

    /// A read asked for: of what, when, and with the Dock hung until when, which its calls wait on.
    private struct Read {
        let session: Int
        let subject: ReadingQueue.Subject
        let asked: TimeInterval
        let hungUntil: TimeInterval
        let remeasure: Bool
        let force: Bool
        let follows: (BarLayout) -> Bool
    }

    var shown: Shown { accessibility.shown }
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
    private let accessibility: FakeDockAccessibility
    private var follower: BarFollower

    private var reading = BarReading()
    private var session = 0
    private var subject = ReadingQueue.Subject()
    /// The read under way, its calls as made when it was asked for, and when it answers.
    private var inFlight: (read: Read, calls: DockCalls, answers: TimeInterval)?
    private var measureRequested = false
    private var lastLag: TimeInterval?

    /// A reader of a Dock on `environment`'s clock, their captions matched with its spaces and names, as its geometry
    /// places them, the Dock listing each display's `spaces` until it lays them out otherwise.
    init(environment: TrackerEnvironment, spaces: @escaping (CGDirectDisplayID) -> [String]) {
        now = environment.now
        accessibility = FakeDockAccessibility(spaces: spaces)
        follower = BarFollower(
            ax: accessibility, host: .dock, normaliser: environment.source.normaliser,
            matcher: CaptionMatcher(environment: environment),
            measureInterval: environment.source.measureInterval)
    }

    /// Whether the Dock, by its application element `app`, shows Mission Control as its host tells it for the poll:
    /// the calls made now, the first waiting out a hang up to the AX timeout.
    func showsMissionControl(in app: AXUIElement) -> Bool {
        accessibility.calls = DockCalls(from: now(), hungUntil: hungUntil)
        return SpacesBarHost.dock.showsMissionControl(in: app, through: accessibility)
    }

    /// The Dock showing something else from now on: a read due to land before now answers with what it showed.
    func show(_ change: (inout Shown) -> Void) {
        changing()
        change(&accessibility.shown)
    }

    /// The Dock selecting the thumbnail of `space` on `display`, as it does the moment the space is chosen.
    func select(_ space: String, on display: CGDirectDisplayID) {
        changing()
        accessibility.shown.selected[display] = space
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

    func begin(_ subject: ReadingQueue.Subject) {
        session += 1
        reading = BarReading(session: session)
        self.subject = subject
    }

    func end() {
        session += 1
        reading = BarReading(session: session)
    }

    func latest(waitingUpTo timeout: TimeInterval) -> BarReading {
        land(before: now() + timeout, including: true)
        return reading
    }

    func request(remeasure: Bool, follows: @escaping (BarLayout) -> Bool) {
        let asked = now()
        land(before: asked, including: true)
        guard inFlight == nil else { return }
        let read = Read(session: session, subject: subject, asked: asked, hungUntil: hungUntil, remeasure: remeasure,
                        force: measureRequested, follows: follows)
        measureRequested = false
        // A call that times out fails, so the calls a read makes until the Dock answers one, and how long they take,
        // hang on what the follower measured alone, not on what the Dock shows: a copy making them now times the read
        // the follower makes as it lands.
        var probe = follower
        let calls = run(read, on: &probe).calls
        inFlight = (read, calls, calls.answer(latency: latency, busyUntil: busyUntil))
    }

    func remeasureSoon() {
        measureRequested = true
    }

    // MARK: Reading

    /// Lands the read under way if it answers before `time`, or at it, `including` it.
    private func land(before time: TimeInterval, including: Bool = false) {
        guard let flight = inFlight, flight.answers < time || including && flight.answers <= time else { return }
        inFlight = nil
        let read = flight.read, answers = flight.answers
        if answers > now() { answeredAhead = max(answeredAhead, answers) }
        let ran = run(read, on: &follower)
        XCTAssertEqual(ran.calls, flight.calls, "a read's calls hang on what the Dock shows")
        var fresh = ran.reading
        fresh.answered = answers
        fresh.requested = read.asked
        guard fresh.session == session else {
            onRead?("an earlier session's read, answered at \(seconds(answers)), discarded")
            return
        }
        if let note = Self.note(on: ran.change, of: fresh, timedOut: ran.calls.timedOut) { onRead?(note) }
        reading = fresh
        let lag = answers - read.asked
        if lastLag.map({ abs($0 - lag) > 0.0005 }) ?? true {
            onRead?(String(format: "dock answers in %.0fms", lag * 1000))
        }
        lastLag = lag
    }

    /// `read` made through `follower` of the Dock as it shows now, its calls timed from when it was asked for: what
    /// it read, what it did beyond following the bars, and its calls.
    private func run(_ read: Read, on follower: inout BarFollower)
        -> (reading: BarReading, change: BarFollower.Change?, calls: DockCalls) {
        accessibility.calls = DockCalls(from: read.asked, hungUntil: read.hungUntil)
        let (reading, change) = follower.read(
            session: read.session, subject: read.subject, remeasure: read.remeasure, force: read.force,
            follows: read.follows, at: read.asked + Self.queueDelay)
        return (reading, change, accessibility.calls)
    }

    /// What a read that landed did, for the trace, when it did more than follow the bars as measured: `reading` its
    /// reading, `timedOut` whether its last call timed out.
    private static func note(on change: BarFollower.Change?, of reading: BarReading, timedOut: Bool) -> String? {
        switch change {
        case nil: return nil
        case .shifted(let dx)?: return "dock moves the layout \(TraceLog.number(dx, 1))"
        case .followedThumbnails?: return "dock follows the thumbnails"
        case .measured? where timedOut: return "dock times out"
        case .measured? where reading.layouts.isEmpty: return "dock measures no bar"
        case .measured?: return "dock measures" + (reading.mismatch.map { ", " + $0 } ?? "")
        }
    }

    /// How long after it is asked for a read starts on `DockReader`'s queue, stamping its reading then: never in the
    /// same instant, invented.
    private static let queueDelay: TimeInterval = 0.000_001
}
