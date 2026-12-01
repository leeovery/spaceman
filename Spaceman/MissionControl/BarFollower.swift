//
//  BarFollower.swift
//  Spaceman
//
//  What a reader of the Spaces Bars learns of them through Accessibility, read by read: every bar measured when one
//  appears or changes, and followed in a few calls in between.
//

import AppKit
import ApplicationServices

/// How a host's Accessibility frames of a bar's buttons become the rects a `BarLayout` holds, as the follower measures
/// and follows the bar. A row is taken whole, as a host's correction can hang on a button's place, on how many there
/// are and on which kind of bar it is, which the bar's own frame tells; a lone button on the bar, as the one that adds
/// a desktop, is taken alone. The bar's own frame is taken as Accessibility gives it, and so are the positions of the
/// first and last buttons the follower reads again to notice a shift.
///
/// A row's rects must move as its frames do when the row slides across: the follower moves a shifted layout's rects
/// by the raw distance Accessibility has the buttons slide, without asking `row` again. One that hangs on where the
/// row sits, as a scale across the screen would, needs the shift to re-run `row` on frames moved instead. Its closures
/// are called on the reader's queue, and aren't `@Sendable`: they hold no state shared with another thread.
struct RowNormaliser {
    /// The rects of a row of buttons whose Accessibility frames are `raw`, left to right, one each, on a bar whose
    /// frame is `bar`.
    var row: (_ raw: [CGRect], _ bar: CGRect) -> [CGRect]
    /// The rect of a lone button whose Accessibility frame is `raw`, on a bar whose frame is `bar`.
    var button: (_ raw: CGRect, _ bar: CGRect) -> CGRect

    /// Frames that are already the rects on screen, taken as they are.
    static let identity = RowNormaliser(row: { raw, _ in raw }, button: { raw, _ in raw })

    /// `row`'s rects of `raw` on a bar whose frame is `bar`: one each, as those who zip them with the buttons need.
    func rects(of raw: [CGRect], on bar: CGRect) -> [CGRect] {
        let rects = row(raw, bar)
        assert(rects.count == raw.count, "a row normaliser made \(rects.count) rects of \(raw.count) frames")
        return rects
    }
}

/// Reads the Spaces Bars through Accessibility, a read at a time, for a reader that keeps it on its queue: it measures
/// every bar its host finds, with its thumbnails and captions, when there is none yet, one changed, or a measure is
/// due, and in between follows them in a few calls: the first bar's frame, each bar's thumbnails sliding together, and
/// the thumbnails of bars that magnify as they resize. What it measured is the session's: a read of another session
/// starts afresh.
struct BarFollower {

    /// What a read did beyond following the bars as measured.
    enum Change {
        /// Moved a bar's layout `dx` across, its thumbnails having slid together.
        case shifted(dx: CGFloat)
        /// Moved the captions of thumbnails followed as they resized or slid.
        case followedThumbnails
        /// Measured every bar afresh.
        case measured
    }

    private let ax: AXClient
    /// Where the host keeps its bars, found from its app's element.
    private let finding: BarFinding
    /// How the host's Accessibility frames of a bar's buttons become the rects its layout holds.
    private let normaliser: RowNormaliser
    /// How the captions are matched and placed: by the tracker's own geometry, so a reading and its drawing agree.
    private let matcher: CaptionMatcher
    /// Where the captions of thumbnails followed go, as the matcher placed them when measured.
    private let geometry: BarGeometry
    private let labelHeight: CGFloat
    /// How often the bars are measured afresh while they rest, for reorders and renames.
    private let measureInterval: TimeInterval

    private var app: (pid: pid_t, element: AXUIElement)?
    private var layouts: [BarLayout] = []
    private var layoutsVersion = 0
    private var mismatch: String?
    private var layoutsSession = -1
    private var lastMeasured: TimeInterval = 0
    /// Each followed bar's frame at the last reading, by its place among the bars, to tell it has come to rest.
    private var followedBarFrames: [Int: CGRect] = [:]

    /// A follower of `source`'s bars, read through its Accessibility where its finding has them, their buttons' frames
    /// made rects by its normaliser, their captions matched by `matcher`, measured afresh as often as it has it while
    /// they rest.
    init(source: BarSource, matcher: CaptionMatcher) {
        ax = source.ax
        finding = source.finding
        normaliser = source.normaliser
        self.matcher = matcher
        geometry = matcher.geometry
        labelHeight = matcher.labelHeight
        measureInterval = source.measureInterval
    }

    /// Reads `subject`'s bars for `session`, at `now`, as the read is stamped: measuring them if `force` or, with
    /// `remeasure`, if the periodic measure is due, which takes many more calls than following them, and following
    /// the thumbnails of the bars `follows` picks as they resize. With what the read did beyond following them.
    mutating func read(
        session: Int, subject: ReadingQueue.Subject, remeasure: Bool, force: Bool, follows: (BarLayout) -> Bool,
        at now: TimeInterval
    ) -> (reading: BarReading, change: Change?) {
        if layoutsSession != session {
            layouts = []
            layoutsVersion = 0
            mismatch = nil
            layoutsSession = session
            lastMeasured = 0
            followedBarFrames = [:]
        }

        // Follow the bars measured already: the first bar's frame, every thumbnail of each bar whose thumbnails resize
        // under the pointer, and the first thumbnail of each bar not followed so, to notice it shift.
        if let layout = layouts.first, let bar = layout.bar, let barFrame = ax.frame(of: bar) {
            let reshaped = layout.isReshaped(now: barFrame)
            let slid = slide(of: follows, firstBarFrame: barFrame)
            if !reshaped, let slid, case .together(let dx) = slid.slide {
                // The thumbnails sliding together, as the host moves them back to the middle: move the
                // layout with them rather than measure it all again, which takes many calls to a host
                // slow to answer as it starts the slide, as the Dock is.
                layouts[slid.index] = layouts[slid.index].offsetBy(dx: dx)
                layoutsVersion += 1
                lastMeasured = now
                return (reading(session, at: now, barFrame: barFrame), .shifted(dx: dx))
            }
            let due = force || remeasure && now - lastMeasured >= measureInterval
            if !reshaped, slid == nil, !due, let moved = followThumbnails(follows, firstBarFrame: barFrame) {
                return (reading(session, at: now, barFrame: barFrame), moved ? .followedThumbnails : nil)
            }
        }

        // No bar yet, the bar was replaced, or it changed: measure everything.
        mismatch = measure(subject, at: now)
        layoutsVersion += 1
        return (reading(session, at: now, barFrame: layouts.first?.frame), .measured)
    }

    /// The reading of `session` at `now`, the first bar's frame now `barFrame`, with each bar's selected thumbnail.
    private func reading(_ session: Int, at now: TimeInterval, barFrame: CGRect?) -> BarReading {
        BarReading(session: session, time: now, layouts: layouts, layoutsVersion: layoutsVersion, barFrame: barFrame,
                   mismatch: mismatch, selected: selected())
    }

    /// How a bar's first thumbnail has moved since the bar was measured.
    private enum Slide {
        /// Slid `dx` across with its last, the bar the size it was measured at.
        case together(dx: CGFloat)
        /// Moved otherwise: the bar is measured again.
        case apart
    }

    /// The first of the bars not followed one by one, as `follows` picks them, whose first thumbnail has moved since
    /// it was measured, by its place among the bars, and how; nil where none has. The first bar's frame is
    /// `firstBarFrame`; another's is read only once its first thumbnail has moved. Each bar is told by itself: with
    /// two displays, the first bar listed may be the other display's.
    private func slide(of follows: (BarLayout) -> Bool, firstBarFrame: CGRect) -> (index: Int, slide: Slide)? {
        for index in layouts.indices where !follows(layouts[index]) {
            if let slide = slide(ofBarAt: index, barFrame: index == 0 ? firstBarFrame : nil) { return (index, slide) }
        }
        return nil
    }

    /// How the first thumbnail of the bar at `index` has moved since it was measured, nil where it hasn't: told by its
    /// raw position against the raw one measured, never against a rect made from it, and by its last thumbnail's, on
    /// the bar at `barFrame`, or as read where nil. A desktop added or removed slides the others too, so the bar's
    /// thumbnails are counted before it is taken for a slide. A first thumbnail that no longer answers, as where the
    /// host makes its buttons afresh, has moved apart: the bar is measured again, once, for the new ones.
    private func slide(ofBarAt index: Int, barFrame: CGRect?) -> Slide? {
        let layout = layouts[index]
        guard let button = layout.firstButton, let measuredX = layout.firstButtonX else { return nil }
        guard let buttonX = ax.position(of: button)?.x else { return .apart }
        guard abs(buttonX - measuredX) > 0.5 else { return nil }
        let dx = buttonX - measuredX
        guard let barFrame = barFrame ?? layout.bar.flatMap(ax.frame(of:)), !layout.isReshaped(now: barFrame),
              let last = layout.lastButton, let lastX = layout.lastButtonX,
              let lastNow = ax.position(of: last)?.x, abs((lastNow - lastX) - dx) <= 0.5,
              layout.list.flatMap(ax.childCount(of:)) == layout.buttons.count
        else { return .apart }
        return .together(dx: dx)
    }

    /// Re-reads the thumbnails of each bar followed as they resize or slide under the pointer: a call for
    /// the list's count and one per thumbnail. Not while the bar itself is off its place, sliding in or out:
    /// the thumbnails move with it, which its frame tells, and taking their places too would move the labels
    /// twice. Whether any moved; nil, to measure everything, when they can't be read, their number changed, or the
    /// bar has come to rest off the place it was measured at.
    private mutating func followThumbnails(_ follows: (BarLayout) -> Bool, firstBarFrame: CGRect) -> Bool? {
        var changed = false
        for (index, layout) in layouts.enumerated() where follows(layout) {
            guard let barFrame = index == 0 ? firstBarFrame : layout.bar.flatMap(ax.frame(of:)) else { continue }
            let before = followedBarFrames[index]
            followedBarFrames[index] = barFrame
            guard layout.isWhereMeasured(now: barFrame) else {
                if layout.restsOffItsPlace(now: barFrame, before: before) { return nil }
                continue
            }
            guard let followed = layout.following(
                count: layout.list.flatMap(ax.childCount(of:)), frames: ax.frames(of: layout.buttons.map(\.element)),
                normalisedBy: normaliser, geometry: geometry, labelHeight: labelHeight)
            else { return nil }
            guard followed.buttons.map(\.frame) != layout.buttons.map(\.frame) else { continue }
            layouts[index] = followed
            changed = true
        }
        if changed { layoutsVersion += 1 }
        return changed
    }

    /// Each bar's selected thumbnail, as its host has it: the Dock moves the pill the moment it changes, before macOS
    /// announces the new space.
    private func selected() -> [Int?] {
        layouts.map { layout in
            guard let list = layout.list, let chosen = ax.selectedChild(of: list) else { return nil }
            return layout.buttons.firstIndex { CFEqual($0.element, chosen) }
        }
    }

    /// Measures every Spaces Bar of `subject` and its captions, returning why they match no spaces, if they don't:
    /// dozens of AX calls, so it runs when a bar appears or changes, and twice a second while it rests.
    private mutating func measure(_ subject: ReadingQueue.Subject, at now: TimeInterval) -> String? {
        lastMeasured = now
        var measured: [BarLayout] = []
        var mismatch: String?
        for bar in finding.bars(appElement(subject.pid), ax) {
            guard let barFrame = ax.frame(of: bar),
                  let screen = Self.screen(holding: barFrame, among: subject.screens)
            else { continue }
            let list = finding.list(bar, ax)
            let raw = list?.buttons ?? []
            let rects = normaliser.rects(of: raw.map(\.frame), on: barFrame)
            let found = zip(raw, rects).map { button, frame -> AXButton in (button.element, frame, button.title) }
            let result = matcher.captions(found, in: barFrame, on: screen, labelsUnnamed: subject.labelsUnnamed)
            mismatch = result.mismatch ?? mismatch
            measured.append(BarLayout(
                bar: bar,
                firstButton: found.first?.element,
                frame: barFrame,
                firstButtonX: raw.first?.frame.minX,
                screen: screen.frame,
                displayID: screen.displayID,
                captions: result.captions,
                list: list?.element,
                buttons: found.map { ($0.element, $0.title, $0.frame) },
                spaceIDs: result.spaceIDs,
                lastButton: found.last?.element,
                lastButtonX: raw.last?.frame.minX,
                addButton: finding.addButton(bar, ax).flatMap(ax.frame(of:)).map { normaliser.button($0, barFrame) }))
        }
        layouts = measured
        return mismatch
    }

    /// The screen a bar with frame `bar` is on, of `screens`: the one holding the middle of its bottom edge, so a bar
    /// slid up off a lower display is never taken for one at rest on the display above it.
    static func screen(holding bar: CGRect, among screens: [ScreenInfo]) -> ScreenInfo? {
        let foot = CGPoint(x: bar.midX, y: bar.maxY)
        return screens.first { $0.frame.contains(foot) }
    }

    /// The element of the host's app, whose process is `pid`: made once, and again only for another process.
    private mutating func appElement(_ pid: pid_t) -> AXUIElement {
        if let app, app.pid == pid { return app.element }
        let element = ax.element(ofProcess: pid)
        app = (pid, element)
        return element
    }
}
