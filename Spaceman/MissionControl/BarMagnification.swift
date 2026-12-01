//
//  BarMagnification.swift
//  Spaceman
//
//  Expanded bars whose thumbnails macOS magnifies under the pointer, as the Dock does its icons, once
//  too many desktops share a screen to fit at full size.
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
    /// Whether `bar` shows thumbnails magnified as it is, known to magnify or not.
    func showsMagnification(_ bar: BarLayout) -> Bool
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

    /// Learns from `bar` as the host reported it in a reading taken at `read`, with the pointer at `pointer`
    /// (AX coordinates) at `time` and nothing else moving its thumbnails. Thumbnails of different widths with
    /// the pointer over the bar show that it magnifies. Thumbnails of one width with the pointer on one show
    /// that it doesn't, once a reading taken `evenWidthsTime` after the pointer came onto it still has them
    /// so: a reading older than that, from a host slow to answer, may predate the pointer. That undoes a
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
