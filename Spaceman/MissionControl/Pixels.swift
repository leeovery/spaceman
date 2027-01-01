//
//  Pixels.swift
//  Spaceman
//
//  A capture's pixels, read to find what the bar shows behind its captions.
//

import CoreGraphics
import Foundation

/// A capture's pixels as 8-bit RGB, in the capture's own colour space, read from the top-left.
struct Pixels {
    let width: Int
    let height: Int
    let colorSpace: CGColorSpace
    private let bytes: [UInt8]

    init?(_ image: CGImage) {
        let width = image.width, height = image.height
        let candidates = [image.colorSpace, CGColorSpace(name: CGColorSpace.sRGB)].compactMap { $0 }
        for space in candidates where space.model == .rgb {
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            if drawn {
                self.width = width
                self.height = height
                self.colorSpace = space
                self.bytes = bytes
                return
            }
        }
        return nil
    }

    /// `bytes` as they are: premultiplied RGBA, row by row from the top-left.
    init(width: Int, height: Int, colorSpace: CGColorSpace, bytes: [UInt8]) {
        self.width = width
        self.height = height
        self.colorSpace = colorSpace
        self.bytes = bytes
    }

    /// These pixels as an image, in their colour space.
    var image: CGImage? {
        CGDataProvider(data: Data(bytes) as CFData).flatMap {
            CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                    space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                    provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }

    /// The pixel `x` across and `y` down from the top-left, as 0–255 RGB.
    func color(_ x: Int, _ y: Int) -> SIMD3<Double> {
        let index = (y * width + x) * 4
        return SIMD3(Double(bytes[index]), Double(bytes[index + 1]), Double(bytes[index + 2]))
    }

    func luminance(_ x: Int, _ y: Int) -> Double {
        Self.luminance(color(x, y))
    }

    static func luminance(_ color: SIMD3<Double>) -> Double {
        0.299 * color.x + 0.587 * color.y + 0.114 * color.z
    }
}
