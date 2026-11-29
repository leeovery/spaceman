//
//  BarMagnification.swift
//  Spaceman
//
//  Expanded bars whose thumbnails macOS magnifies under the pointer, as the Dock does its icons, once
//  too many desktops share a screen to fit at full size; and which of a bar's labels are drawn.
//

import AppKit

/// How a host's expanded bars are known to magnify the hovered thumbnail, which decides both the thumbnails its reader
/// follows as they resize and the labels shown: macOS draws a magnifying bar's caption only under the hovered
/// thumbnail. Each host's is its `BarSource.makeMagnification`. A value type: the reader asks a copy taken at its
/// request, on its own queue, while the tracker goes on learning on the main thread.
protocol MagnificationPolicy {
    /// What has been learned of bars on displays known by UUID, to keep on disk.
    var kept: [String: BarMagnification.Learned] { get }
    /// Whether `bar` shows thumbnails known to magnify: never a bar of names.
    func magnifies(_ bar: BarLayout) -> Bool
    /// Whether `bar`'s thumbnails are read one by one as they resize. Any thread: the reader asks it on its queue.
    func follows(_ bar: BarLayout) -> Bool
    /// Notes the displays `screens` are on, by UUID.
    mutating func know(_ screens: [ScreenInfo])
    /// Takes what was learned in earlier runs, for bars this run hasn't learned about.
    mutating func adopt(_ stored: [String: BarMagnification.Learned])
    /// Learns from `bar` as its host reported it in a reading taken at `read`, with the pointer at `pointer` (AX
    /// coordinates) at `time` and nothing else moving its thumbnails. Returns what it learned, when that changed.
    mutating func learn(from bar: BarLayout, read: TimeInterval, pointer: CGPoint?, at time: TimeInterval)
        -> BarMagnification.Learned?
    /// Breaks what is being learned of every bar, as while something else moves the thumbnails.
    mutating func interrupt()
}

/// Which expanded bars magnify, by screen and number of thumbnails, learned from the host's reports and
/// kept for the run and on disk, so a later session, even the first after a launch, knows from the first frame
/// of the grow. A bar not yet known is labelled as one that doesn't magnify, and its thumbnails are followed as a
/// magnifying bar's, so one reading tells.
struct BarMagnification: MagnificationPolicy {

    enum Learned: Equatable {
        case magnifies
        case doesNotMagnify
    }

    /// How far apart the widest and narrowest thumbnails may be on a bar that doesn't magnify. A magnified
    /// thumbnail and its neighbours are 20pt or more off the others' width (measured on macOS 26.7 with 16
    /// desktops on a 2560-point screen); a bar that doesn't magnify has them all the same.
    static let widthTolerance: CGFloat = 2
    /// How long the thumbnails must stay one width, with the pointer over one, to show the bar doesn't
    /// magnify: a magnifying bar always has the one under the pointer grown.
    static let evenWidthsTime: TimeInterval = 0.3

    /// Where the bars' host puts their parts, which tells a bar of thumbnails from its bar of names.
    let geometry: BarGeometry

    private var learned: [String: Learned] = [:]
    /// Since when the pointer has been on one of each bar's thumbnails, all one width, without a break.
    private var evenSince: [String: TimeInterval] = [:]
    /// Each display's UUID, which, unlike its ID, stays the same from one launch to the next.
    private var displays: [CGDirectDisplayID: String] = [:]

    init(geometry: BarGeometry) {
        self.geometry = geometry
    }

    /// `bar`'s key in what is learned, as `BarKey.magnification` makes it from the display UUIDs known.
    private func learnedKey(of bar: BarLayout) -> String {
        BarKey.magnification(of: bar, display: displays[bar.displayID])
    }

    /// What has been learned of bars on displays known by UUID, to keep on disk.
    var kept: [String: Learned] {
        learned.filter { !$0.key.hasPrefix("#") }
    }

    /// Notes the displays `screens` are on, by UUID.
    mutating func know(_ screens: [ScreenInfo]) {
        for screen in screens {
            if let uuid = screen.uuid { displays[screen.displayID] = uuid }
        }
    }

    /// Takes what was learned in earlier runs, for bars this run hasn't learned about.
    mutating func adopt(_ stored: [String: Learned]) {
        learned.merge(stored) { current, _ in current }
    }

    /// Whether `bar` shows thumbnails that differ in width, as only magnified ones do.
    func showsMagnification(_ bar: BarLayout) -> Bool {
        let widths = bar.buttons.map(\.frame.width)
        guard geometry.showsThumbnails(bar), let widest = widths.max(),
              let narrowest = widths.min()
        else { return false }
        return widest - narrowest > Self.widthTolerance
    }

    /// Whether `bar` shows thumbnails known to magnify: never a bar of names.
    func magnifies(_ bar: BarLayout) -> Bool {
        geometry.showsThumbnails(bar) && learned[learnedKey(of: bar)] == .magnifies
    }

    /// Whether `bar`'s thumbnails are read one by one as they resize: thumbnails known to magnify, or not
    /// known yet. Never a bar of names, nor thumbnails known not to magnify.
    func follows(_ bar: BarLayout) -> Bool {
        geometry.showsThumbnails(bar) && learned[learnedKey(of: bar)] != .doesNotMagnify
    }

    /// Learns from `bar` as the Dock reported it in a reading taken at `read`, with the pointer at `pointer`
    /// (AX coordinates) at `time` and nothing else moving its thumbnails. Thumbnails of different widths with
    /// the pointer over the bar show that it magnifies. Thumbnails of one width with the pointer on one show
    /// that it doesn't, once a reading taken `evenWidthsTime` after the pointer came onto it still has them
    /// so: a reading older than that, from a Dock slow to answer, may predate the pointer. That undoes a
    /// wrong guess. Returns what it learned, when that changed.
    mutating func learn(from bar: BarLayout, read: TimeInterval, pointer: CGPoint?, at time: TimeInterval)
        -> Learned? {
        let key = learnedKey(of: bar)
        let top = bar.screen.minY
        guard geometry.showsThumbnails(bar), let pointer,
              (top...(top + bar.frame.height)).contains(pointer.y),
              (bar.frame.minX...bar.frame.maxX).contains(pointer.x)
        else {
            evenSince[key] = nil
            return nil
        }
        if showsMagnification(bar) {
            evenSince[key] = nil
            return settle(key, as: .magnifies)
        }
        guard bar.buttons.contains(where: { $0.frame.contains(pointer) }) else {
            evenSince[key] = nil
            return nil
        }
        let since = evenSince[key] ?? time
        evenSince[key] = since
        return read - since >= Self.evenWidthsTime ? settle(key, as: .doesNotMagnify) : nil
    }

    /// Breaks every bar's run of even widths, as while something else moves the thumbnails.
    mutating func interrupt() {
        evenSince = [:]
    }

    private mutating func settle(_ key: String, as found: Learned) -> Learned? {
        guard learned[key] != found else { return nil }
        learned[key] = found
        return found
    }
}

/// Which of a bar's labels are drawn.
enum ShownLabels: Equatable {
    case all
    /// Only the label of the thumbnail at this place, the hovered one on a magnifying bar, or none with the pointer on
    /// the bar between thumbnails; and those at the places `also`: either side of where the hover is about to pass on,
    /// and the one it has just left, so whichever macOS captions in the frames the pointer is ahead of the labels is
    /// covered.
    case only(Int?, also: Set<Int> = [])
    /// None: the pointer is off a magnifying bar.
    case none

    /// How many frames the pointer is ahead of the labels: macOS moves its caption the instant the pointer crosses
    /// where the hover passes on, and a label drawn from the pointer reaches the screen up to two frames later.
    static let framesBehind = 2
    /// The least distance either side of where the hover passes on in which a moving pointer shows both thumbnails'
    /// labels.
    static let leastReach: CGFloat = 3

    /// A bar's labels: all of them, unless its thumbnails `magnifies`. Then, while `geometry` has `pointer` (AX
    /// coordinates) over the bar, the thumbnail it hovers, if any; with those beside each point the hover passes on
    /// within `reach` of the pointer, and the one at `kept`, which the hover has just left.
    static func on(
        _ bar: BarLayout, geometry: BarGeometry, magnifies: Bool, pointer: CGPoint?, reach: CGFloat = 0,
        keeping kept: Int? = nil
    ) -> ShownLabels {
        guard magnifies else { return .all }
        guard let pointer, case .over(let place) = geometry.hover(on: bar, pointer: pointer) else { return .none }
        let near = geometry.hoverPasses(on: bar).filter { abs($0.x - pointer.x) < reach }
        var also = Set(near.flatMap { [$0.from, $0.to].compactMap { $0 } })
        if let kept, bar.buttons.indices.contains(kept) { also.insert(kept) }
        if let place { also.remove(place) }
        return .only(place, also: also)
    }

    /// How far either side of where the hover passes on a pointer moving at `speed` (points a second) shows both
    /// thumbnails' labels: as far as it moves in `framesBehind` frames of `frameDuration`, and at least `leastReach`.
    /// None for a pointer at rest, which shows only the hovered thumbnail's.
    static func reach(speed: CGFloat, frameDuration: TimeInterval) -> CGFloat {
        guard speed > 0 else { return 0 }
        return max(leastReach, speed * CGFloat(frameDuration) * CGFloat(framesBehind))
    }

    /// The hovered thumbnail's place, on a magnifying bar.
    var hovered: Int? {
        guard case .only(let place, _) = self else { return nil }
        return place
    }

    /// Whether the pointer is over a magnifying bar, on a thumbnail or between them.
    var isOverBar: Bool {
        guard case .only = self else { return false }
        return true
    }

    /// Every place whose label is drawn on a magnifying bar, left to right.
    var places: [Int] {
        guard case .only(let place, let also) = self else { return [] }
        return also.union(place.map { [$0] } ?? []).sorted()
    }

    func shows(_ caption: Caption) -> Bool {
        switch self {
        case .all: return true
        case .only(let place, let also): return caption.index == place || also.contains(caption.index)
        case .none: return false
        }
    }
}

/// How fast the pointer moves across the bars, from where it was over the last few frames.
struct PointerPace {

    /// How far back the pointer's places count towards its speed: three frames at 60 a second.
    static let window: TimeInterval = 0.05

    private var samples: [(time: TimeInterval, x: CGFloat)] = []

    /// Notes the pointer at `point` (AX coordinates), or nowhere, at `time`: once a frame, moved or not, so a
    /// pointer come to rest has its speed fall to none.
    mutating func note(_ point: CGPoint?, at time: TimeInterval) {
        guard let point else {
            samples = []
            return
        }
        samples.removeAll { $0.time < time - Self.window || $0.time > time }
        samples.append((time, point.x))
    }

    /// The pointer's speed across the bars, in points a second, either way.
    var speed: CGFloat {
        guard let first = samples.first, let last = samples.last, last.time > first.time else { return 0 }
        return abs(last.x - first.x) / CGFloat(last.time - first.time)
    }
}

/// A magnifying bar's hovered thumbnail as last drawn, and the one the hover last left with the frame it left in:
/// that one's label stays for `keptFrames` frames more, as macOS may caption it in the frames the pointer is ahead.
struct HoverTrail: Equatable {

    static let keptFrames = 2

    private(set) var hovered: Int?
    private(set) var left: Int?
    private(set) var leftAt: TimeInterval = 0

    /// Notes `place` hovered, or none, in the frame reaching the screen at `time`, the pointer `overBar` or not. The
    /// hover moving on from a thumbnail, to the next or into a gap of the bar, keeps the one it left, and goes on
    /// keeping it as it passes from the gap onto a thumbnail; moving off the bar keeps none.
    mutating func note(_ place: Int?, overBar: Bool, at time: TimeInterval) {
        guard place != hovered else { return }
        if !overBar {
            left = nil
            leftAt = time
        } else if let hovered {
            left = hovered
            leftAt = time
        }
        hovered = place
    }

    /// The place whose label is kept in the frame reaching the screen at `time`, frames lasting `frameDuration`:
    /// the one the hover left, in the frame it left in and the `keptFrames` after. Counted by time, half a frame
    /// spare, so a frame drawn a little late still counts as the one it is.
    func kept(at time: TimeInterval, frameDuration: TimeInterval) -> Int? {
        guard let left, time - leftAt < (Double(Self.keptFrames) + 0.5) * frameDuration else { return nil }
        return left
    }
}
