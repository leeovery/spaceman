//
//  Screenshot.swift
//  Spaceman
//
//  Screenshots of a strip of a screen, Spaceman's own windows left out, and the files they are saved in while the
//  native look is being debugged.
//

import AppKit
import ImageIO
import ScreenCaptureKit
import os

/// A screenshot, with `scale` pixels to the point, and when it was asked for and came back (system uptime).
struct Screenshot {
    let image: CGImage
    let scale: CGFloat
    let asked: TimeInterval
    let taken: TimeInterval

    private static let log = Logger(subsystem: Constants.AppInfo.bundleId, category: "missionControlLook")

    /// Captures `region` of the display, in points from its top-left, leaving out Spaceman's own windows. Nil when the
    /// capture fails.
    static func take(of region: CGRect, onDisplay displayID: CGDirectDisplayID) async -> Screenshot? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                log.log("No display \(displayID, privacy: .public) to capture")
                return nil
            }
            let pid = ProcessInfo.processInfo.processIdentifier
            let own = content.windows.filter { $0.owningApplication?.processID == pid }
            let filter = SCContentFilter(display: display, excludingWindows: own)
            let config = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            config.sourceRect = region
            config.width = Int((region.width * scale).rounded())
            config.height = Int((region.height * scale).rounded())
            config.showsCursor = false
            let asked = ProcessInfo.processInfo.systemUptime
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let taken = ProcessInfo.processInfo.systemUptime
            return Screenshot(image: image, scale: CGFloat(image.width) / region.width, asked: asked, taken: taken)
        } catch {
            log.log("Capture failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}

// MARK: - Debugging

extension Screenshot {

    /// Whether each capture, and what was made of it, is saved to Spaceman's caches folder.
    static var isDebugging: Bool {
        UserDefaults.standard.bool(forKey: "missionControlLookDebug")
    }

    /// Spaceman's caches folder, made if need be.
    static func debugFolder() -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        else { return nil }
        let folder = caches.appendingPathComponent(Constants.AppInfo.bundleId, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func write(_ image: CGImage, to url: URL) {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }
}
