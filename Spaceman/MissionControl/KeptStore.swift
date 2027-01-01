//
//  KeptStore.swift
//  Spaceman
//
//  What the Mission Control labels keep from one run to the next, read back at launch and written as it changes, behind
//  one seam.
//

import Foundation

/// The folders of Spaceman's caches folder the kept files go in, one for each kind.
struct KeptFolders: Equatable {
    /// The bands the labels' plates are cut from, a file a screen.
    var bands: String
    /// Which bars magnify, in one file.
    var magnification: String

    /// The folders of WindowManager's bars.
    static let windowManager = KeptFolders(
        bands: "WindowManager/CaptionLooks", magnification: "WindowManager/Bars")
}

/// What earlier runs kept: which bars magnify, by `BarKey.magnification`; and each screen's bands, by `BarKey.looks`.
/// Each load hands what it read to the main thread. `live` keeps them on disk; a test hands in its own.
struct KeptStore {
    /// Reads what was learned of bars magnifying: nothing when none was kept.
    var loadMagnification: (@escaping ([String: BarMagnification.Learned]) -> Void) -> Void
    /// Keeps what was learned of bars magnifying.
    var saveMagnification: ([String: BarMagnification.Learned]) -> Void
    /// Reads every screen's bands kept, by file.
    var loadBands: (@escaping ([String: PlateLooks.ScreenBands]) -> Void) -> Void
    /// Keeps a screen's bands, in the file named.
    var saveBands: (PlateLooks.ScreenBands, String) -> Void

    /// Spaceman's caches folder's, filed in `folders`.
    static func live(in folders: KeptFolders) -> KeptStore {
        KeptStore(
            loadMagnification: { BarMagnificationStore.load(in: folders.magnification, $0) },
            saveMagnification: { BarMagnificationStore.save($0, in: folders.magnification) },
            loadBands: { CaptionBandStore.load(in: folders.bands, $0) },
            saveBands: { CaptionBandStore.save($0, file: $1, in: folders.bands) })
    }
}
