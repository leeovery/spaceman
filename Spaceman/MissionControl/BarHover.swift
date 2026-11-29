//
//  BarHover.swift
//  Spaceman
//
//  The hover over the bars: where the pointer is against a bar and where the hover passes on, which of a bar's
//  labels are drawn, how fast the pointer moves across the bars, and the label a magnifying bar's hover just left.
//

import AppKit

/// Where the pointer is against a bar, as its host's hover rule has it.
enum BarHover: Equatable {
    /// Off the bar: no thumbnail's caption shows, nor any beside where the hover passes on.
    case off
    /// Over the bar, on the thumbnail at the place given, or on none, as between two pictures.
    case over(Int?)
}

/// A point `x` across a bar where the hover passes from the thumbnail at the place `from`, on its left, to the one at
/// `to`, on its right; either nil where the hover passes to or from no thumbnail, as at the edge of a picture with a
/// gap beside it in which none is hovered.
struct HoverPass: Equatable {
    let x: CGFloat
    let from: Int?
    let to: Int?
}

/// How far the labels trail the host's caption as the hover passes on a magnifying bar, and so which labels beside the
/// hovered one are drawn to cover it: the caption is `framesBehind` frames ahead of a label drawn from the pointer, a
/// moving pointer shows both thumbnails' labels at least `leastReach` either side of where the hover passes on, and
/// the label the hover left stays for `keptFrames` frames after the one it left in. Part Spaceman's own drawing,
/// shared by every host, and part when the host moves its caption, its geometry's `hoverCaptionDelay`.
struct HoverLag: Equatable {
    var framesBehind: Int
    var leastReach: CGFloat
    var keptFrames: Int

    /// How many frames after the pointer moves a label drawn from it reaches the screen, at most: Spaceman's.
    static let drawFrames = 2
    /// The least distance either side of where the hover passes on in which a moving pointer shows both thumbnails'
    /// labels, so one barely moving across it still has both: Spaceman's, as its pointer's pace is.
    static let leastReach: CGFloat = 3

    /// None: the hovered thumbnail's label alone, and the one the hover left only in the frame it left in.
    static let none = HoverLag(framesBehind: 0, leastReach: 0, keptFrames: 0)

    /// The lag over a host that moves its caption `captionDelay` frames after the pointer crosses where the hover
    /// passes on: its caption is ahead of the labels by the frames Spaceman's drawing takes past that, in which it may
    /// caption either thumbnail. None while the host's delay isn't known. A host whose caption trailed Spaceman's
    /// drawing would need the label it left kept instead, which no host is known to do.
    static func over(captionDelay: Int?) -> HoverLag {
        guard let captionDelay else { return .none }
        let ahead = max(0, drawFrames - captionDelay)
        return HoverLag(framesBehind: ahead, leastReach: leastReach, keptFrames: ahead)
    }

    /// How far either side of where the hover passes on a pointer moving at `speed` (points a second) shows both
    /// thumbnails' labels: as far as it moves in `framesBehind` frames of `frameDuration`, and at least `leastReach`.
    /// None for a pointer at rest, which shows only the hovered thumbnail's.
    func reach(speed: CGFloat, frameDuration: TimeInterval) -> CGFloat {
        guard speed > 0 else { return 0 }
        return max(leastReach, speed * CGFloat(frameDuration) * CGFloat(framesBehind))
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
/// that one's label stays for the frames the host's `HoverLag` keeps it, as macOS may caption it in the frames the
/// pointer is ahead.
struct HoverTrail: Equatable {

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
    func kept(at time: TimeInterval, frameDuration: TimeInterval, keptFrames: Int) -> Int? {
        guard let left, time - leftAt < (Double(keptFrames) + 0.5) * frameDuration else { return nil }
        return left
    }
}
