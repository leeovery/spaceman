//
//  PlateLooks.swift
//  Spaceman
//
//  The clean bands kept of a host's rows, across sessions and on disk, and the plates cut from them.
//

import AppKit

/// The bands captured of each row, and the plates its labels wear, cut from the band kept over what the screen shows.
/// A band captured over anything else is worn all the same until this session's own capture replaces it, under a
/// second into an opening: a plate a wallpaper behind, for that long, over a box for the whole of it.
struct PlateLooks {

    /// A row of captions on a display, by the file the display's bands are kept in, as `BarKey.looks` names it, and its
    /// bar's height: names and thumbnails put their captions over different stretches of the bar.
    struct Row: Hashable {
        let display: String
        let height: Int
    }

    /// A band, and what the screen showed behind the bar as it was captured.
    struct Kept {
        let background: String
        let band: CaptionBand
    }

    /// A screen's bands as kept on disk: each row's, by its bar's height, the latest first.
    typealias ScreenBands = [Int: [Kept]]

    /// How many bands are kept of a row, each over another background: a light and a dark appearance and two
    /// wallpapers.
    static let backgroundsKept = 4
    /// How many times a session captures a row that can't be read before it gives up.
    static let attemptLimit = 4

    /// The plates cut from a band for a row, by its spaces.
    private struct Cut {
        let row: CaptionRow
        let background: String
        let version: Int
        let plates: [String: NativeCaptionLook]
    }

    private var bands: [Row: [Kept]] = [:]
    /// Counts the changes to `bands`, for a cut to tell it is from the band kept now.
    private var version = 0
    private var cuts: [Row: Cut] = [:]
    /// The displays connected as the session began, each by the name its rows go by, and what each shows behind its
    /// bar.
    private var displays: [CGDirectDisplayID: String] = [:]
    private var showing: [String: String] = [:]
    /// The rows this session has captured, and how often it has tried each it hasn't.
    private var captured: Set<Row> = []
    private var attempts: [Row: Int] = [:]

    /// Starts a session on `screens`, showing `backgrounds`, by their `ScreenBackgrounds.key`: each row is captured
    /// once more.
    mutating func beginSession(on screens: [ScreenInfo], showing backgrounds: [String: String]) {
        displays = Dictionary(
            screens.map { ($0.displayID, Self.name(of: $0)) }, uniquingKeysWith: { first, _ in first })
        showing = Self.byDisplay(backgrounds, on: screens)
        captured = []
        attempts = [:]
    }

    /// Takes in what `screens` show now, `backgrounds`, in a session under way: the rows of one showing another
    /// background than it did are captured again. Whether any does.
    mutating func show(_ backgrounds: [String: String], on screens: [ScreenInfo]) -> Bool {
        let now = Self.byDisplay(backgrounds, on: screens)
        let changed = Set(now.filter { $0.value != showing[$0.key] }.keys)
        showing.merge(now) { $1 }
        captured = captured.filter { !changed.contains($0.display) }
        attempts = attempts.filter { !changed.contains($0.key.display) }
        return !changed.isEmpty
    }

    /// The name the rows of `screen` go by, and the file they are kept in: its display's and its size, so a display
    /// has its own wherever it is arranged. One with no UUID goes by its ID, for the run only.
    static func name(of screen: ScreenInfo) -> String {
        BarKey.looks(display: screen.uuid ?? unnamed(screen.displayID), screen: screen.frame.size)
    }

    private static func unnamed(_ display: CGDirectDisplayID) -> String {
        "#\(display)"
    }

    private static func byDisplay(_ backgrounds: [String: String], on screens: [ScreenInfo]) -> [String: String] {
        Dictionary(screens.compactMap { info in
            backgrounds[ScreenBackgrounds.key(of: info.frame)].map { (name(of: info), $0) }
        }, uniquingKeysWith: { first, _ in first })
    }

    /// The row `bar` shows.
    func row(of bar: BarLayout) -> Row {
        Row(display: displays[bar.displayID]
                ?? BarKey.looks(display: Self.unnamed(bar.displayID), screen: bar.screen.size),
            height: BarKey.points(bar.frame.height))
    }

    /// The band kept of `row`: over what its screen shows, else the latest.
    func kept(of row: Row) -> Kept? {
        let all = bands[row] ?? []
        return all.first { $0.background == showing[row.display] } ?? all.first
    }

    /// The plates of `bar`'s labels, its captions laid out as `captions`, by their spaces: none with no band kept of
    /// its row. Cut once for a row, and again as its names or places change.
    mutating func plates(on bar: BarLayout, laidOut captions: CaptionRow) -> [String: NativeCaptionLook] {
        let row = row(of: bar)
        guard let kept = kept(of: row) else { return [:] }
        if let cut = cuts[row], cut.version == version, cut.background == kept.background, cut.row.serves(captions) {
            return cut.plates
        }
        let plates = kept.band.plates(for: captions)
        cuts[row] = Cut(row: captions, background: kept.background, version: version, plates: plates)
        return plates
    }

    /// Whether `row` is still to be captured this session, counting this as a try at it.
    mutating func takeTurn(at row: Row) -> Bool {
        guard !captured.contains(row), attempts[row, default: 0] < Self.attemptLimit else { return false }
        attempts[row, default: 0] += 1
        return true
    }

    /// Takes in `band`, captured of `row` over `background`, which is then what its screen shows, or that the band kept
    /// over it still `holds`: whether what is kept, or its order, changed.
    mutating func take(_ band: CaptionBand, of row: Row, over background: String, holds: Bool) -> Bool {
        captured.insert(row)
        showing[row.display] = background
        var kept = bands[row] ?? []
        if holds, let place = kept.firstIndex(where: { $0.background == background }) {
            guard place > 0 else { return false }
            kept.insert(kept.remove(at: place), at: 0)
            bands[row] = kept
            return true
        }
        kept.removeAll { $0.background == background }
        kept.insert(Kept(background: background, band: band), at: 0)
        bands[row] = Array(kept.prefix(Self.backgroundsKept))
        version += 1
        return true
    }

    /// The bands of the rows of `display`, by its name, to keep on disk.
    func bands(of display: String) -> ScreenBands {
        Dictionary(uniqueKeysWithValues: bands.filter { $0.key.display == display }.map { ($0.key.height, $0.value) })
    }

    /// Takes the bands kept on disk, by their displays' names, connected now or not, for the rows this run has captured
    /// none of: how many rows it took.
    mutating func adopt(_ stored: [String: ScreenBands]) -> Int {
        var taken = 0
        for (display, rows) in stored {
            for (height, kept) in rows where !kept.isEmpty {
                let row = Row(display: display, height: height)
                guard bands[row] == nil else { continue }
                bands[row] = kept
                taken += 1
            }
        }
        if taken > 0 { version += 1 }
        return taken
    }
}

// MARK: - On disk

/// The bands kept in a folder on disk, a file a screen, by display and size.
enum CaptionBandStore {

    /// The looks kept in the same files before bands were versions 1 and 2.
    private static let version = 3

    private struct Stored: Codable {
        struct Band: Codable {
            let height: Int
            let background: String
            let scale: CGFloat
            let top: CGFloat
            let baselineRow: Int
            let lift: [Double]
            let png: Data
        }

        let version: Int
        let bands: [Band]
    }

    /// Writes `bands` in place of those kept in `file` in `folder`.
    static func save(_ bands: PlateLooks.ScreenBands, file: String, in folder: String) {
        CacheFiles.write(file, in: folder) { encode(bands) }
    }

    /// Reads every screen's bands kept in `folder`, by file, and hands them to `done` on the main thread.
    static func load(in folder: String, _ done: @escaping ([String: PlateLooks.ScreenBands]) -> Void) {
        CacheFiles.readAll(in: folder, decode: decode, done: done)
    }

    static func encode(_ bands: PlateLooks.ScreenBands) -> Data? {
        let stored = bands.sorted { $0.key < $1.key }.flatMap { height, row in
            row.compactMap { kept -> Stored.Band? in
                let band = kept.band
                return band.pixels.image.flatMap(CacheFiles.png).map {
                    Stored.Band(height: height, background: kept.background, scale: band.scale, top: band.top,
                                baselineRow: band.baselineRow, lift: [band.lift.x, band.lift.y, band.lift.z], png: $0)
                }
            }
        }
        return try? PropertyListEncoder().encode(Stored(version: version, bands: stored))
    }

    static func decode(_ data: Data) -> PlateLooks.ScreenBands? {
        guard let stored = try? PropertyListDecoder().decode(Stored.self, from: data), stored.version == version
        else { return nil }
        return stored.bands.reduce(into: [:]) { bands, kept in
            guard kept.lift.count == 3, let pixels = CacheFiles.image(png: kept.png).flatMap(Pixels.init),
                  (0..<pixels.height).contains(kept.baselineRow)
            else { return }
            let band = CaptionBand(pixels: pixels, scale: kept.scale, top: kept.top, baselineRow: kept.baselineRow,
                                   lift: SIMD3(kept.lift[0], kept.lift[1], kept.lift[2]))
            bands[kept.height, default: []].append(PlateLooks.Kept(background: kept.background, band: band))
        }
    }
}
