//
//  NativeCaptionLook.swift
//  Spaceman
//
//  A name label's image in the native look: a plate of the bar with the name on it, over Mission Control's own
//  "Desktop N" caption.
//

import AppKit

/// A label's plate, as a plain caption on the bar and as the current desktop's: the current desktop can change while
/// Mission Control is open.
struct NativeCaptionLook {
    struct Variant {
        /// Where the image goes, in points relative to the label's centre, y down.
        let frame: CGRect
        /// The image's top below the bar's top, in points.
        let top: CGFloat
        let image: CGImage
    }

    let plain: Variant
    let current: Variant

    func variant(current isCurrent: Bool) -> Variant {
        isCurrent ? current : plain
    }
}
