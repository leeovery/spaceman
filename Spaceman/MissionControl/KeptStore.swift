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
    /// The captions' looks, a file a screen.
    var looks: String
    /// Which bars magnify, in one file.
    var magnification: String
}

/// What earlier runs kept: magnifying bars' caption strips, by `BarKey.strip`; which bars magnify, by
/// `BarKey.magnification`; and each screen's looks, by `BarKey.looks`. Each load hands what it read to the main
/// thread. `live` keeps them on disk; a test hands in its own.
struct KeptStore {
    var loadStrips: (@escaping ([String: CaptionStrip]) -> Void) -> Void
    /// Keeps a caption strip, by its key.
    var saveStrip: (CaptionStrip, String) -> Void
    var loadMagnification: (@escaping ([String: BarMagnification.Learned]) -> Void) -> Void
    /// Keeps what was learned of bars magnifying.
    var saveMagnification: ([String: BarMagnification.Learned]) -> Void
    var loadLooks: (@escaping ([String: CaptionLooks.ScreenLooks]) -> Void) -> Void
    /// Keeps a screen's looks, in the file named.
    var saveLooks: (CaptionLooks.ScreenLooks, String) -> Void

    /// Spaceman's caches folder's, filed in `folders`.
    static func live(in folders: KeptFolders) -> KeptStore {
        KeptStore(
            loadStrips: { CaptionStripStore.load(in: folders.strips, $0) },
            saveStrip: { CaptionStripStore.save($0, key: $1, in: folders.strips) },
            loadMagnification: { BarMagnificationStore.load(in: folders.magnification, $0) },
            saveMagnification: { BarMagnificationStore.save($0, in: folders.magnification) },
            loadLooks: { CaptionLookStore.load(in: folders.looks, $0) },
            saveLooks: { CaptionLookStore.save($0, file: $1, in: folders.looks) })
    }
}
