//
//  CGRect.swift
//  Spaceman
//
//  Frames compared within a tolerance, as frames read from the Dock are.
//

import CoreGraphics

extension CGRect {
    /// Whether this is `other` to within `tolerance` points: its least x and y, its width and its height each, the
    /// bound included.
    func isWithin(_ tolerance: CGFloat, of other: CGRect) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}
