//
//  BarHover.swift
//  Spaceman
//
//  The hover over the bars: where the pointer is against a bar, which of a bar's labels are drawn, and the label a
//  magnifying bar's hover just left.
//

import AppKit

/// Where the pointer is against a bar.
enum BarHover: Equatable {
    /// Off the bar: no thumbnail's caption shows.
    case off
    /// Over the bar, on the thumbnail at the place given, or on none, as between two pictures.
    case over(Int?)
}

/// Which of a bar's labels are drawn.
enum ShownLabels: Equatable {
    case all
    /// Only the label of the thumbnail at this place, the hovered one on a magnifying bar, or none with the pointer on
    /// the bar between thumbnails; and that of the one the hover has just left.
    case only(Int?, left: Int? = nil)
    /// None: the pointer is off a magnifying bar.
    case none

    /// A bar's labels: all of them, unless its thumbnails `magnifies`. Then, while `geometry` has `pointer` (AX
    /// coordinates) over the bar, the thumbnail it hovers, if any, and the one at `kept`, which the hover has just
    /// left.
    static func on(
        _ bar: BarLayout, geometry: WindowManagerGeometry, magnifies: Bool, pointer: CGPoint?, keeping kept: Int? = nil
    ) -> ShownLabels {
        guard magnifies else { return .all }
        guard let pointer, case .over(let place) = geometry.hover(on: bar, pointer: pointer) else { return .none }
        let left = kept.flatMap { bar.buttons.indices.contains($0) && $0 != place ? $0 : nil }
        return .only(place, left: left)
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
        guard case .only(let place, let left) = self else { return [] }
        return [place, left].compactMap { $0 }.sorted()
    }

    func shows(_ caption: Caption) -> Bool {
        switch self {
        case .all: return true
        case .only(let place, let left): return caption.index == place || caption.index == left
        case .none: return false
        }
    }
}

/// A magnifying bar's hovered thumbnail as last drawn, and the one the hover last left with the frame it left in, in
/// which that one's label is still drawn.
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

    /// The place whose label is kept in the frame reaching the screen at `time`, frames lasting `frameDuration`: the
    /// one the hover left, in the frame it left in. Half a frame spare, so a frame drawn a little late still counts as
    /// it.
    func kept(at time: TimeInterval, frameDuration: TimeInterval) -> Int? {
        guard let left, time - leftAt < 0.5 * frameDuration else { return nil }
        return left
    }
}
