//
//  KeptStore.swift
//  Spaceman
//
//  What the Mission Control labels keep from one run to the next, read back at launch and written as it changes,
//  behind one seam, and filed apart for each host.
//

import Foundation

/// The folders of Spaceman's caches folder a host's kept files go in, one for each kind.
struct KeptFolders: Equatable {
    /// Magnifying bars' caption strips, a file a strip.
    var strips: String
    /// The captions' looks, or the bands their plates are cut from, a file a screen.
    var looks: String
    /// Which bars magnify, in one file.
    var magnification: String

    /// The Dock's: the folders every run filed in before the host was known.
    static let dock = KeptFolders(strips: "CaptionStrips", looks: "CaptionLooks", magnification: "Bars")
    /// WindowManager's, under a folder of its own, so a Mac upgraded to 27 never reads what 26 kept of bars it no
    /// longer has.
    static let windowManager = KeptFolders(
        strips: "WindowManager/CaptionStrips", looks: "WindowManager/CaptionLooks", magnification: "WindowManager/Bars")
}

/// What earlier runs kept: magnifying bars' caption strips, by `BarKey.strip`; which bars magnify, by
/// `BarKey.magnification`; and each screen's looks or bands, by `BarKey.looks`. Each load hands what it read to the
/// main thread. `live` keeps them on disk; a test hands in its own.
struct KeptStore {
    /// Reads every caption strip kept, by key.
    var loadStrips: (@escaping ([String: CaptionStrip]) -> Void) -> Void
    /// Keeps a caption strip, by its key.
    var saveStrip: (CaptionStrip, String) -> Void
    /// Reads what was learned of bars magnifying: nothing when none was kept.
    var loadMagnification: (@escaping ([String: BarMagnification.Learned]) -> Void) -> Void
    /// Keeps what was learned of bars magnifying.
    var saveMagnification: ([String: BarMagnification.Learned]) -> Void
    /// Reads every screen's looks kept, by file.
    var loadLooks: (@escaping ([String: CaptionLooks.ScreenLooks]) -> Void) -> Void
    /// Keeps a screen's looks, in the file named.
    var saveLooks: (CaptionLooks.ScreenLooks, String) -> Void
    /// Reads every screen's bands kept, by file.
    var loadBands: (@escaping ([String: PlateLooks.ScreenBands]) -> Void) -> Void
    /// Keeps a screen's bands, in the file named.
    var saveBands: (PlateLooks.ScreenBands, String) -> Void

    /// Spaceman's caches folder's, filed in `folders`.
    static func live(in folders: KeptFolders) -> KeptStore {
        KeptStore(
            loadStrips: { CaptionStripStore.load(in: folders.strips, $0) },
            saveStrip: { CaptionStripStore.save($0, key: $1, in: folders.strips) },
            loadMagnification: { BarMagnificationStore.load(in: folders.magnification, $0) },
            saveMagnification: { BarMagnificationStore.save($0, in: folders.magnification) },
            loadLooks: { CaptionLookStore.load(in: folders.looks, $0) },
            saveLooks: { CaptionLookStore.save($0, file: $1, in: folders.looks) },
            loadBands: { CaptionBandStore.load(in: folders.looks, $0) },
            saveBands: { CaptionBandStore.save($0, file: $1, in: folders.looks) })
    }
}
