//
//  ScreenBackgrounds.swift
//  Spaceman
//
//  What each screen shows behind its Spaces Bar, which the bar's bands are kept by.
//

import AppKit

enum ScreenBackgrounds {

    /// A screen's key, by its frame in AX coordinates.
    static func key(of screen: CGRect) -> String {
        "\(screen.minX),\(screen.minY)"
    }

    /// What each screen shows behind its captions, by `key(of:)`: which display it is, at what size
    /// and scale, the appearance, accent colour and contrast settings, and its wallpaper. A dynamic or
    /// shuffling wallpaper can change the picture without changing these. On the main thread: it takes
    /// a few milliseconds, once a capture.
    static func current() -> [String: String] {
        let workspace = NSWorkspace.shared
        let appearance = "\(NSApp.effectiveAppearance.name.rawValue)|\(describe(NSColor.controlAccentColor))"
            + "|\(workspace.accessibilityDisplayShouldReduceTransparency)"
            + "|\(workspace.accessibilityDisplayShouldIncreaseContrast)"
        return Dictionary(NSScreen.screens.map { screen in
            let display = SpaceOrder.displayUUID(of: screen) ?? "unknown"
            let options = (workspace.desktopImageOptions(for: screen) ?? [:])
                .map { "\($0.key.rawValue)=\(describe($0.value))" }.sorted().joined(separator: ",")
            let image = workspace.desktopImageURL(for: screen)?.absoluteString ?? "none"
            let described = describeScreen(display: display, size: screen.frame.size, scale: screen.backingScaleFactor)
            return (key(of: ScreenInfo.axFrame(of: screen)), "\(described)|\(appearance)|\(image)|\(options)")
        }) { first, _ in first }
    }

    /// A screen as its background names it: its display, and its size and scale as read, unrounded, unlike the keys
    /// `BarKey` makes: the bands on disk hold backgrounds so.
    static func describeScreen(display: String, size: CGSize, scale: CGFloat) -> String {
        "\(display)|\(size.width)x\(size.height)@\(scale)"
    }

    /// An option's value, the same each time it is read: a colour's description can include its address.
    static func describe(_ value: Any) -> String {
        guard let color = value as? NSColor else { return "\(value)" }
        guard let rgb = color.usingColorSpace(.sRGB) else { return "colour" }
        return String(format: "%.3f %.3f %.3f %.3f", rgb.redComponent, rgb.greenComponent, rgb.blueComponent,
                      rgb.alphaComponent)
    }
}
