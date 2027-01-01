//
//  CaptionText.swift
//  Spaceman
//
//  Text set as Mission Control sets its captions, in the system font, and where its ink falls.
//

import AppKit
import CoreText

enum CaptionText {

    static func line(_ text: String, size: CGFloat, color: CGColor?) -> CTLine {
        var attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size)]
        if let color {
            attributes[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = color
        }
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    static func inkBounds(of text: String, size: CGFloat) -> CGRect {
        CTLineGetBoundsWithOptions(line(text, size: size, color: nil), .useGlyphPathBounds)
    }

    /// How far right of the middle of `text`'s advance its ink's middle lies, in points.
    static func inkOffset(of text: String, size: CGFloat) -> CGFloat {
        let line = line(text, size: size, color: nil)
        return CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).midX
            - CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) / 2
    }
}
