//
//  FakeWindowManager.swift
//  SpacemanTests
//
//  WindowManager as a tracker test has it: its Spaces Bars as its Accessibility reports them, from
//  `tools/measure/notes/macos27-bar.md` and B0's probe (`tools/measure/runs/probe/log.txt`), its Accessibility answered
//  from them for its bar source's own finding and `FakeSpacesBarReader` to read, with nothing sent to Accessibility.
//

import AppKit
import XCTest
@testable import Spaceman

/// A Spaces Bar on one of the fake system's screens as WindowManager's Accessibility reports it, measured on the
/// owner's 2560x1440 primary: a row of names, or of thumbnails. A button's position is its centre; the bar's own frame,
/// a group's, is its top-left corner.
struct WindowManagerBar: CustomStringConvertible {
    enum Row {
        case names
        case thumbnails
    }

    let screen: ScreenInfo
    let count: Int
    let row: Row
    /// How far right of where they rest the thumbnails sit, as when entered off centre at 15: entered at x 600,
    /// Accessibility had Desktop 1's centre there, 456 right of its rest (measured).
    var dx: CGFloat = 0
    /// The place of the thumbnail magnified under the pointer, where one measured is, as `measuredHovers` has it.
    var hovered: Int?
    /// How far of its travel the bar has risen off its screen, its buttons with it (invented: what Accessibility has of
    /// the bar as it closes is unfilmed, R28).
    var retraction: CGFloat = 0

    /// The names row's band at the screen's top (measured: AX's group is 0,0 2560x40).
    static let namesHeight: CGFloat = 40
    /// A name's button, its centre 32.5pt above the screen's top (measured, at 15 and 16 alike).
    static let nameSize = CGSize(width: 190, height: 129)
    static let nameCentreY: CGFloat = -32.5
    /// The names' centres on the 2560-point primary, from its left, by how many there are: at 16 every one, as B0's
    /// probe read them, 88 to 96 apart as their titles widen; at 15 the first and last (measured), evenly spaced
    /// between (assumed).
    static let measuredNames: [Int: [CGFloat]] = [
        15: evenly(from: 634.5, to: 1922, count: 15),
        16: [586.5, 674.5, 764, 854, 944, 1034, 1123.5, 1213, 1303, 1396, 1491, 1586, 1682, 1778, 1874, 1970],
    ]
    /// For any other number, or any other screen, the names 92 apart about a middle 1.75pt left of the screen's, as
    /// both measured rows' middles are (extrapolated).
    static let extrapolatedPitch: CGFloat = 92
    static let middleOffCentre: CGFloat = -1.75

    /// The thumbnails' band (measured: AX's group is 0,0 2560x146 at 15 and 16 alike).
    static let thumbnailsHeight: CGFloat = 146
    /// The thumbnails' cells on the 2560-point primary, as Accessibility gives them, by how many there are: at 15 at
    /// rest, 160.27x108.81 centred at y 77.5, as `ax.py runs/r1 2243.7` printed them; at 16 as B0's probe read them,
    /// with the pointer at `probePointer`, between Desktop 8's and 9's pictures, both magnified to 178.
    static let measuredThumbnails: [Int: [CGRect]] = [
        15: [144, 306.5, 468.5, 631, 793, 955.5, 1117.5, 1280, 1442.5, 1604.5, 1767, 1929, 2091.5, 2253.5, 2416].map {
            CGRect(x: $0, y: 77.5, width: 160.27, height: 108.81)
        },
        16: [111, 263, 415, 567, 719, 871.5, 1024, 1190, 1370, 1536, 1688.5, 1841, 1993, 2145, 2297, 2449]
            .enumerated().map { place, x in
                let magnified = CGSize(width: 178.00000000000003, height: 120.85263157894738)
                let beside = CGSize(width: 151, height: 102.52105263157894)
                let size = [5: beside, 7: magnified, 8: magnified, 10: beside][place]
                    ?? CGSize(width: 150, height: 101.84210526315789)
                return CGRect(origin: CGPoint(x: x, y: 77.5), size: size)
            },
    ]
    /// For fewer than 15, or on any other screen, the thumbnails at their full size as at 15, as far apart, about the
    /// screen's middle (extrapolated).
    static let fullCell = CGSize(width: 160.27, height: 108.81)
    static let fullCellPitch: CGFloat = 162.25
    static let cellCentreY: CGFloat = 77.5
    /// Where the probe's pointer was as it read the thumbnails at 16.
    static let probePointer = CGPoint(x: 1280, y: 78)
    /// The thumbnails' cells with the pointer on one's picture, by how many there are and that one's place: at 16 on
    /// Desktop 10's, magnified to 190 and the two beside it to 158, as r2's log read them at 7801.784 with the pointer
    /// crossing x 1507-1518 at y 78 (`hoverPointer`). No other hover was measured.
    static let measuredHovers: [Int: [Int: [CGRect]]] = [
        16: [9: [111, 263, 415, 567, 719, 871.5, 1024, 1176, 1332, 1508, 1685, 1841, 1993, 2145, 2297, 2449]
            .enumerated().map { place, x in
                let magnified = CGSize(width: 190, height: 129)
                let beside = CGSize(width: 158.00000000000003, height: 107.27368421052633)
                let edge = CGSize(width: 151, height: 102.52105263157894)
                let size = [5: edge, 8: beside, 9: magnified, 10: beside][place]
                    ?? CGSize(width: 150, height: 101.84210526315789)
                return CGRect(origin: CGPoint(x: x, y: 77.5), size: size)
            }],
    ]
    /// Where the pointer was as r2's log read Desktop 10 hovered at 16.
    static let hoverPointer = CGPoint(x: 1508, y: 78)

    static func names(_ count: Int, on screen: ScreenInfo = FakeSystem.screen) -> WindowManagerBar {
        WindowManagerBar(screen: screen, count: count, row: .names)
    }

    /// The thumbnails of `count` desktops, `dx` right of where they rest, the one at `hovered` magnified under the
    /// pointer if given: as measured on the 2560-point primary, or extrapolated where they show at their full size. The
    /// test fails for a magnified row not measured.
    static func thumbnails(
        _ count: Int, on screen: ScreenInfo = FakeSystem.screen, dx: CGFloat = 0, hovering hovered: Int? = nil
    ) -> WindowManagerBar {
        let bar = WindowManagerBar(screen: screen, count: count, row: .thumbnails, dx: dx, hovered: hovered)
        if bar.measured == nil, count > 15 || hovered != nil {
            let hover = hovered.map { " hovering Desktop \($0 + 1)" } ?? ""
            XCTFail("No row of \(count) thumbnails\(hover) was measured on \(screen.frame.width)pt")
        }
        return bar
    }

    private static func evenly(from first: CGFloat, to last: CGFloat, count: Int) -> [CGFloat] {
        let pitch = count > 1 ? (last - first) / CGFloat(count - 1) : 0
        return (0..<count).map { first + CGFloat($0) * pitch }
    }

    /// The bar's frame, as Accessibility gives it: its top-left corner and its size.
    var frame: CGRect {
        CGRect(x: screen.frame.minX, y: screen.frame.minY - lift, width: screen.frame.width, height: height)
    }

    private var height: CGFloat { row == .names ? Self.namesHeight : Self.thumbnailsHeight }

    /// How far up the bar has risen.
    private var lift: CGFloat {
        retraction * (row == .names ? WindowManagerGeometry.namesTravel : height)
    }

    /// The middle of the thumbnail at `place`, or where the pointer reaches the name there.
    func point(at place: Int) -> CGPoint {
        let centre = buttonFrames[place].origin
        return row == .names ? CGPoint(x: centre.x, y: frame.midY) : centre
    }

    /// The cells measured for this row, from the screen's top-left corner, if it was measured.
    private var measured: [CGRect]? {
        guard screen.frame.width == 2560 else { return nil }
        switch row {
        case .names:
            return Self.measuredNames[count]?.map {
                CGRect(origin: CGPoint(x: $0, y: Self.nameCentreY), size: Self.nameSize)
            }
        case .thumbnails:
            guard let hovered else { return Self.measuredThumbnails[count] }
            return Self.measuredHovers[count]?[hovered]
        }
    }

    /// Each button's frame, as Accessibility gives it: its origin the button's centre.
    var buttonFrames: [CGRect] {
        let origin = CGPoint(x: screen.frame.minX + dx, y: screen.frame.minY - lift)
        return (measured ?? extrapolated).map { $0.offsetBy(dx: origin.x, dy: origin.y) }
    }

    /// The cells of a row not measured, from the screen's top-left corner.
    private var extrapolated: [CGRect] {
        let names = row == .names
        let middle = screen.frame.width / 2 + (names ? Self.middleOffCentre : 0)
        let half = CGFloat(count - 1) / 2 * (names ? Self.extrapolatedPitch : Self.fullCellPitch)
        return Self.evenly(from: middle - half, to: middle + half, count: count).map {
            CGRect(origin: CGPoint(x: $0, y: names ? Self.nameCentreY : Self.cellCentreY),
                   size: names ? Self.nameSize : Self.fullCell)
        }
    }

    var titles: [String] {
        (0..<count).map { "Desktop \($0 + 1)" }
    }

    /// The bar's layout as the reader measures it with WindowManager showing it alone, `retraction` of its travel off
    /// its screen, macOS listing `spaces` on its display, its captions matched with the names `storedNames` as a
    /// session labelling unnamed spaces or not matches them, its geometry tuned by `defaults`.
    func layout(
        spaces: [String], retraction: CGFloat = 0, labelsUnnamed: Bool, storedNames: [String: SpaceNameInfo],
        tunedBy defaults: UserDefaults = .standard
    ) throws -> BarLayout {
        let accessibility = FakeWindowManagerAccessibility()
        var bar = self
        bar.retraction = retraction
        accessibility.shown.bars = [bar]
        let source = BarSource.windowManager(tunedBy: defaults, through: accessibility)
        var follower = BarFollower(
            source: source,
            matcher: CaptionMatcher(
                geometry: source.geometry, spaceOrder: { _ in spaces }, storedNames: { storedNames }))
        let subject = ReadingQueue.Subject(
            pid: FakeWindowManagerAccessibility.pid, screens: [screen], labelsUnnamed: labelsUnnamed)
        let read = follower.read(
            session: 1, subject: subject, remeasure: false,
            follows: BarMagnification(geometry: source.geometry).follows, at: 0)
        return try XCTUnwrap(read.reading.layouts.first, "\(self) measured no bar")
    }

    var description: String {
        let place = screen.displayID == FakeSystem.screen.displayID ? "" : " on display \(screen.displayID)"
        let extrapolated = measured == nil ? ", extrapolated" : ""
        let kind = row == .names ? "names row of \(count)" : "\(count) thumbnails"
        let off = dx == 0 ? "" : String(format: " %.0f off their rest", dx)
        let hover = hovered.map { " hovering Desktop \($0 + 1)" } ?? ""
        return kind + place + off + hover + " in " + TraceLog.rect(frame) + extrapolated
    }
}

/// WindowManager's Accessibility, as its bar source's finding and a reader of its Spaces Bars call it, answered from
/// what it shows: its application element holds a group for each display showing a bar (invented: the probe read
/// from the bar down), which holds the bar, identified `mc.spaces` and titled "Spaces Bar", which holds its list,
/// `mc.spaces.list`, of the bar's frame, which holds a button for each desktop, titled "Desktop N". Nothing else: no
/// button adds a desktop, on either row, as the probe found. The list's selected child is the current desktop's button.
/// Each element is the same each time it is shown, by its display and place: whether WindowManager keeps them within a
/// session is R70's. Each is an application element, which no call ever reaches: the app's of WindowManager's process,
/// as the poll finds it, the others' of processes no test runs. A call on one no longer shown fails.
///
/// Each call is timed as `calls` has it: a call on the app's element waits up to the AX timeout set on it,
/// one on any other up to the global default.
final class FakeWindowManagerAccessibility: FakeHostAccessibility {

    /// What WindowManager shows: its bars, and the place of the desktop selected on each display's.
    struct Shown {
        var bars: [WindowManagerBar] = []
        var selected: [CGDirectDisplayID: Int] = [:]
    }

    static let pid: pid_t = 4343
    static let traceName = "window manager"

    var shown = Shown()
    var calls = HostCalls()

    /// What an element is.
    private enum Part: Hashable {
        case app
        case display(CGDirectDisplayID)
        case bar(CGDirectDisplayID)
        case list(CGDirectDisplayID)
        case button(CGDirectDisplayID, place: Int)
    }

    private var elements: [Part: AXUIElement] = [:]
    private var parts: [pid_t: Part] = [:]
    /// The processes of elements WindowManager has made afresh since, which answer nothing.
    private var remade: Set<pid_t> = []

    init() {
        _ = element(.app)
    }

    /// WindowManager making `display`'s buttons afresh, as it may as the names grow into thumbnails (R70, unknown):
    /// the elements read before answer nothing from then on.
    func remakesButtons(on display: CGDirectDisplayID) {
        for (part, element) in elements {
            guard case .button(display, _) = part else { continue }
            var pid: pid_t = 0
            if AXUIElementGetPid(element, &pid) == .success { remade.insert(pid) }
            elements[part] = nil
        }
    }

    /// The place among the bars shown of the bar whose element is `bar`, if it is shown, asking nothing of the host.
    func place(ofBar bar: AXUIElement) -> Int? {
        guard case .bar(let display)? = part(of: bar) else { return nil }
        return shown.bars.firstIndex { $0.screen.displayID == display }
    }

    // MARK: AXClient

    func element(ofProcess pid: pid_t) -> AXUIElement {
        if pid != Self.pid { XCTFail("WindowManager's element asked for by process \(pid), not WindowManager's") }
        return element(.app)
    }

    func children(of element: AXUIElement) -> [AXUIElement] {
        answering(element).map { children(of: $0) } ?? []
    }

    func title(of element: AXUIElement) -> String? {
        switch answering(element) {
        case .bar?: return "Spaces Bar"
        case .button(let display, let place)?: return bar(on: display)?.titles[place]
        default: return nil
        }
    }

    func identifier(of element: AXUIElement) -> String? {
        switch answering(element) {
        case .bar?: return "mc.spaces"
        case .list?: return "mc.spaces.list"
        default: return nil
        }
    }

    func childCount(of element: AXUIElement) -> Int? {
        answering(element).map { children(of: $0).count }
    }

    func selectedChild(of list: AXUIElement) -> AXUIElement? {
        guard case .list(let display)? = answering(list), let place = shown.selected[display],
              isShown(.button(display, place: place))
        else { return nil }
        return element(.button(display, place: place))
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

    // MARK: WindowManager's elements

    /// What `element` is, if WindowManager shows it and answers a call on it now, which waits out a hang or times out
    /// first, as its element has it.
    private func answering(_ element: AXUIElement) -> Part? {
        guard let part = part(of: element) else {
            XCTFail("A call on an element WindowManager never showed")
            return nil
        }
        guard calls.call(waitingUpTo: part == .app ? HostCalls.appTimeout : HostCalls.defaultTimeout),
              isShown(part), !remade.contains(pid(of: element))
        else { return nil }
        return part
    }

    private func part(of element: AXUIElement) -> Part? {
        parts[pid(of: element)]
    }

    private func pid(of element: AXUIElement) -> pid_t {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : 0
    }

    private func isShown(_ part: Part) -> Bool {
        switch part {
        case .app: return true
        case .display(let display), .bar(let display), .list(let display): return bar(on: display) != nil
        case .button(let display, let place): return bar(on: display)?.buttonFrames.indices.contains(place) ?? false
        }
    }

    private func children(of part: Part) -> [AXUIElement] {
        switch part {
        case .app: return shown.bars.map { element(.display($0.screen.displayID)) }
        case .display(let display): return [element(.bar(display))]
        case .bar(let display): return [element(.list(display))]
        case .list(let display):
            return bar(on: display).map { $0.buttonFrames.indices.map { element(.button(display, place: $0)) } } ?? []
        case .button: return []
        }
    }

    private func frame(of part: Part) -> CGRect? {
        switch part {
        case .bar(let display), .list(let display): return bar(on: display)?.frame
        case .button(let display, let place): return bar(on: display)?.buttonFrames[place]
        case .app, .display: return nil
        }
    }

    /// The bar WindowManager shows on `display`.
    private func bar(on display: CGDirectDisplayID) -> WindowManagerBar? {
        shown.bars.first { $0.screen.displayID == display }
    }

    /// The element of `part`, the same each time.
    private func element(_ part: Part) -> AXUIElement {
        if let made = elements[part] { return made }
        let pid = part == .app ? Self.pid : pid_t(92_000 + parts.count)
        let made = AXUIElementCreateApplication(pid)
        elements[part] = made
        parts[pid] = part
        return made
    }
}

/// WindowManager's Spaces Bars as the reader reads them, through `FakeWindowManagerAccessibility`, from a
/// WindowManager the test moves.
typealias FakeWindowManagerReader = FakeSpacesBarReader<FakeWindowManagerAccessibility>
