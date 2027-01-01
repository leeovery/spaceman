//
//  CGRect.swift
//  Spaceman
//
//  Frames compared within a tolerance, as frames read through Accessibility are, and frames whose origins are centres.
//

import CoreGraphics

extension CGRect {
    /// Whether this is `other` to within `tolerance` points: its least x and y, its width and its height each, the
    /// bound included.
    func isWithin(_ tolerance: CGFloat, of other: CGRect) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }

    /// The rect this frame covers, its origin taken for its centre, as WindowManager's Accessibility gives a button's.
    func centredOnOrigin() -> CGRect {
        CGRect(x: minX - width / 2, y: minY - height / 2, width: width, height: height)
    }
}
