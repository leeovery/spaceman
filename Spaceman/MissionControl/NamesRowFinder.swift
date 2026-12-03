//
//  NamesRowFinder.swift
//  Spaceman
//
//  Where macOS 27 has drawn the Spaces Bar's names row in one frame of the screen's top band: its offset from rest,
//  read from the captions' ink against where the resting layout has them, or from the band's bottom edge once they
//  have gone off the top.
//

import Foundation

/// A grey frame of a screen's top band, one byte of luma a pixel, row after row, at one pixel a point.
struct LumaImage {
    let width: Int
    let height: Int
    let pixels: [UInt8]

    init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height, "a luma image needs a byte a pixel")
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    subscript(column: Int, row: Int) -> Double {
        Double(pixels[row * width + column])
    }
}

/// Finds the names row in a frame of the screen's top band, taken at one pixel a point from the screen's top-left
/// corner, as `mc27.names_row_offset` reads it on film (`tools/measure/notes/macos27-bar.md`, section 7).
///
/// The captions come first: the ink in a window around each of `captionXs`, the resting layout's caption middles
/// across the frame, must sit clear of the window's sides, centred on its caption, and in one run of rows no taller
/// than a line of text; two or more must agree on where their ink ends. Ink in two runs is two things: near their
/// reach, the captions' last rows over a menu bar item fading in under the band, which read as one put the row about
/// 15pt up wherever it was past 20pt. Their ink's bottom against its resting row is the offset, read until the
/// captions leave the top, 24pt up. Further up only the band's bottom edge shows, from 1.5pt of band down to 22pt, and
/// the menu bar fades in under it: it counts only where two or more caption windows find the same rise out of the
/// band's own grey there, as last learned from a frame whose captions showed. The band lets the wallpaper through, so
/// its grey is learned window by window: 79 to 92 across the films' row at rest.
struct NamesRowFinder {

    /// Where the captions are across the frame, in points from its left edge.
    let captionXs: [CGFloat]

    /// What a frame shows: the row's offset from rest, negative above it, and, where the captions showed, the band's
    /// grey in each caption's window, for frames whose captions don't.
    struct Finding: Equatable {
        let offset: CGFloat
        let bandGreys: [Double]?
    }

    /// How far each way from a caption's middle its window reaches: wider than "Desktop 16", 71pt, narrower than the
    /// pitch of 16 desktops less a caption.
    static let halfWindow: CGFloat = 40
    /// The least ink, in luma levels over its row's median, that is a caption's: they show 162-175 at rest.
    static let minimumInk = 60.0
    /// How close to its window's sides a caption's ink may come, in pixels.
    static let sideMargin = 3
    /// The narrowest a caption's ink can be, and the tallest a line of it, in pixels.
    static let narrowestCaption = 20
    static let tallestCaption = 15
    /// How far off its caption's middle the ink's may be: the film has it within 0.2pt of Accessibility's.
    static let centreSlack: CGFloat = 2
    /// How far apart the captions' bottoms may be and still agree.
    static let bottomsAgree = 1.0
    /// Where the captions' ink ends with the row at rest, at one pixel a point: the descender's bottom, 28.48pt on
    /// the 2x film, half a pixel's blur higher once halved.
    static let restingBottom = 28.0
    /// The lowest the captions' bottom is read from: higher, too little of them shows.
    static let lowestBottom = 2.0
    /// How far up the captions are read, in points: further up only the band's edge shows, where it can be read.
    static let captionsReadTo = CGFloat(restingBottom - lowestBottom)
    /// The band's bottom edge at rest (section 1).
    static let restingEdge = 40.5
    /// How many rows down the band's edge is looked for once the captions have gone: where it is, 22pt or less.
    static let edgeRows = 24
    /// The rise into what is below the band, over three rows: the band's own is 15-35 levels; the menu bar's items
    /// fading in under it rise 75 and more.
    static let edgeRise = 8.0...60.0
    /// How far the band's grey above the edge may be from the grey learned in its window, in luma levels.
    static let greySlack = 8.0
    /// How far apart the windows' edges may be and still agree.
    static let edgesAgree = 1.5
    /// The offsets read from the band's edge: off the top past 40pt, and the captions' own below 18pt.
    static let edgeOffsets: ClosedRange<CGFloat> = -40 ... -18

    /// What `image` shows of the names row, `bandGreys` the band's grey in each caption's window as last learned; nil
    /// when it can't tell, the bar off the screen among them.
    func find(in image: LumaImage, bandGreys: [Double]?) -> Finding? {
        if let bottom = captionsBottom(in: image) {
            guard bottom - Self.restingBottom <= 2 else { return nil }
            return Finding(offset: CGFloat(bottom - Self.restingBottom), bandGreys: greys(in: image, below: bottom))
        }
        guard let bandGreys, let edge = bandEdge(in: image, greys: bandGreys) else { return nil }
        let offset = CGFloat(edge - Self.restingEdge)
        return Self.edgeOffsets.contains(offset) ? Finding(offset: offset, bandGreys: nil) : nil
    }

    /// The captions' ink window by window, each `halfWindow` either side of its middle, clipped to the frame.
    private func windows(in image: LumaImage) -> [(x0: Int, x1: Int, middle: CGFloat)] {
        captionXs.compactMap { middle in
            let x0 = max(Int((middle - Self.halfWindow).rounded()), 0)
            let x1 = min(Int((middle + Self.halfWindow).rounded()), image.width)
            return x1 - x0 > 2 * Self.sideMargin + Self.narrowestCaption ? (x0, x1, middle) : nil
        }
    }

    /// Where the captions' ink ends, in points down the frame, where two or more agree.
    private func captionsBottom(in image: LumaImage) -> Double? {
        let bottoms = windows(in: image).compactMap { captionBottom(in: image, from: $0.x0, to: $0.x1, at: $0.middle) }
        guard bottoms.count >= 2 else { return nil }
        let middle = Self.median(bottoms)
        let agreeing = bottoms.filter { abs($0 - middle) <= Self.bottomsAgree }
        guard agreeing.count >= 2, middle >= Self.lowestBottom else { return nil }
        return agreeing.reduce(0, +) / Double(agreeing.count)
    }

    /// Where one caption's ink ends, in columns `x0..<x1` centred on `middle`, or nil where it isn't a caption's.
    private func captionBottom(in image: LumaImage, from x0: Int, to x1: Int, at middle: CGFloat) -> Double? {
        let width = x1 - x0
        var ink = [[Double]](repeating: [], count: image.height)
        var peak = -Double.infinity
        for row in 0..<image.height {
            let values = (x0..<x1).map { image[$0, row] }
            let background = Self.median(values)
            ink[row] = values.map { $0 - background }
            peak = max(peak, ink[row].max() ?? peak)
        }
        guard peak >= Self.minimumInk else { return nil }
        let half = peak / 2
        let inked = (0..<width).filter { column in ink.contains { $0[column] > half } }
        guard let left = inked.first, let right = inked.last, left >= Self.sideMargin,
              right <= width - 1 - Self.sideMargin, right - left + 1 >= Self.narrowestCaption,
              abs(CGFloat(left + right + 1) / 2 + CGFloat(x0) - middle) <= Self.centreSlack
        else { return nil }
        let rows = ink.map { $0.max() ?? 0 }
        let lines = rows.indices.filter { rows[$0] > half }
        guard let top = lines.first, let bottom = lines.last, bottom - top + 1 <= Self.tallestCaption,
              lines.count == bottom - top + 1
        else { return nil }
        return Self.crossing(rows, level: half, from: bottom, step: 1) + 0.5
    }

    /// The band's grey just under the captions, whose bottom is at `bottom`, window by window: the median of the low
    /// percentile of its rows from 2pt to 8pt below it.
    private func greys(in image: LumaImage, below bottom: Double) -> [Double]? {
        let rows = max(Int(bottom + 2), 0)..<min(Int(bottom + 8), image.height)
        guard !rows.isEmpty else { return nil }
        return windows(in: image).map { window in
            Self.median(rows.map { Self.lowGrey(in: image, row: $0, from: window.x0, to: window.x1) })
        }
    }

    /// The band's bottom edge, in points down the frame, where two or more caption windows find it below the band's
    /// grey `greys` has for them.
    private func bandEdge(in image: LumaImage, greys: [Double]) -> Double? {
        let windows = windows(in: image)
        guard greys.count == windows.count else { return nil }
        let edges = zip(windows, greys).compactMap { window, grey -> Double? in
            let profile = (0..<min(Self.edgeRows, image.height)).map {
                Self.lowGrey(in: image, row: $0, from: window.x0, to: window.x1)
            }
            guard let edge = Self.edge(of: profile) else { return nil }
            let top = Int(edge - 2)
            guard top >= 1, abs(Self.median(Array(profile[0..<top])) - grey) <= Self.greySlack else { return nil }
            return edge
        }
        guard edges.count >= 2 else { return nil }
        let middle = Self.median(edges)
        let agreeing = edges.filter { abs($0 - middle) <= Self.edgesAgree }
        return agreeing.count >= 2 ? agreeing.reduce(0, +) / Double(agreeing.count) : nil
    }

    /// The biggest rise down `profile` over three rows, within `edgeRise`, at the row where it crosses halfway.
    private static func edge(of profile: [Double]) -> Double? {
        guard profile.count > 3 else { return nil }
        let rises = (0..<(profile.count - 3)).map { profile[$0 + 3] - profile[$0] }
        guard let rise = rises.max(), edgeRise.contains(rise), let row = rises.firstIndex(of: rise) else {
            return nil
        }
        return crossing(profile, level: (profile[row] + profile[row + 3]) / 2, from: row, step: 1) + 0.5
    }

    /// A row's grey under any text on it: the 20th percentile of columns `x0..<x1`.
    private static func lowGrey(in image: LumaImage, row: Int, from x0: Int, to x1: Int) -> Double {
        percentile((x0..<x1).map { image[$0, row] }, 0.2)
    }

    /// Where `profile` first crosses `level`, walking from `start` by `step`, between the two rows either side; at
    /// `start` where it never does.
    static func crossing(_ profile: [Double], level: Double, from start: Int, step: Int) -> Double {
        var row = start
        while profile.indices.contains(row + step) {
            let here = profile[row], next = profile[row + step]
            if (here < level) != (next < level) {
                return Double(row) + Double(step) * (level - here) / (next - here)
            }
            row += step
        }
        return Double(start)
    }

    /// The median, halfway between the middle two of an even count.
    static func median(_ values: [Double]) -> Double {
        percentile(values, 0.5)
    }

    /// The `fraction` percentile, between the two values either side, as numpy's.
    static func percentile(_ values: [Double], _ fraction: Double) -> Double {
        let sorted = values.sorted()
        guard let first = sorted.first else { return 0 }
        let place = fraction * Double(sorted.count - 1)
        let below = Int(place.rounded(.down))
        let above = min(below + 1, sorted.count - 1)
        return first == sorted.last ? first : sorted[below] + (sorted[above] - sorted[below]) * (place - Double(below))
    }
}
