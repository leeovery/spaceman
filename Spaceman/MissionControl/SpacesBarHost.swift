//
//  SpacesBarHost.swift
//  Spaceman
//
//  The app that draws Mission Control's Spaces Bar: the Dock up to macOS 26, WindowManager from macOS 27.
//

import ApplicationServices
import Foundation

enum SpacesBarHost {
    /// The Dock, up to macOS 26.
    case dock
    /// WindowManager, from macOS 27, which left the Dock an empty stub.
    case windowManager

    /// The host on this Mac.
    static let current = host(onMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)

    /// The host on a macOS of `majorVersion`. macOS 26.7's WindowManager shows a Spaces Bar too, at its resting place
    /// from the first moment of a swipe, so on 26 the Dock alone is followed.
    static func host(onMajorVersion majorVersion: Int) -> SpacesBarHost {
        majorVersion < 27 ? .dock : .windowManager
    }

    /// The host's app's bundle ID.
    var bundleID: String {
        switch self {
        case .dock: return "com.apple.dock"
        case .windowManager: return "com.apple.WindowManager"
        }
    }

    /// Where the host keeps its bars in its Accessibility, and how they are read there, as its bar source has it.
    var finding: BarFinding {
        BarFinding(bars: bars(in:through:), showsMissionControl: showsMissionControl(in:through:),
                   list: list(in:through:), addButton: addButton(on:through:))
    }

    /// The host's Spaces Bars, found from its app's element through `ax`: the Dock's in its Mission Control,
    /// WindowManager's among its displays' groups. Any thread.
    func bars(in app: AXUIElement, through ax: AXClient) -> [AXUIElement] {
        switch self {
        case .dock:
            guard let missionControl = Self.dockMissionControl(in: app, through: ax) else { return [] }
            return ax.spacesBars(in: missionControl, depthLimit: 3) { ax.title(of: $0) == "Spaces Bar" }
        case .windowManager:
            return ax.spacesBars(in: app, depthLimit: 2) { ax.identifier(of: $0) == "mc.spaces" }
        }
    }

    /// Whether the host, by its app's element, shows Mission Control, for the poll to start tracking it: the Dock while
    /// its app holds Mission Control, WindowManager while it shows a Spaces Bar, of which B0's probe found none before
    /// Mission Control opened.
    func showsMissionControl(in app: AXUIElement, through ax: AXClient) -> Bool {
        switch self {
        case .dock: return Self.dockMissionControl(in: app, through: ax) != nil
        case .windowManager: return !bars(in: app, through: ax).isEmpty
        }
    }

    /// A bar's list of thumbnails or names and its buttons, read through `ax`: on both hosts the first of the bar's
    /// children holding any button with a frame.
    func list(in bar: AXUIElement, through ax: AXClient) -> (element: AXUIElement, buttons: [AXButton])? {
        ax.list(in: bar)
    }

    /// A bar's button that adds a desktop, read through `ax`: the Dock's is the bar's child identified `mc.spaces.add`.
    /// WindowManager's Accessibility has none, on the names row or the thumbnails: its bar holds its list alone, and
    /// the list nothing but desktops.
    func addButton(on bar: AXUIElement, through ax: AXClient) -> AXUIElement? {
        switch self {
        case .dock: return ax.children(of: bar).first { ax.identifier(of: $0) == "mc.spaces.add" }
        case .windowManager: return nil
        }
    }

    /// The Dock's Mission Control, by its app's element: the first of the app's children of that title.
    private static func dockMissionControl(in app: AXUIElement, through ax: AXClient) -> AXUIElement? {
        ax.children(of: app).first { ax.title(of: $0) == "Mission Control" }
    }
}

/// Where a host keeps its Spaces Bars in its Accessibility, and how they are read there, each asked through the client
/// handed it: so the poll, its drawing at rest and the reader find and read the bars alike, through the one client
/// their bar source holds. A test stands in for any part. The reader calls them on its queue, and they aren't
/// `@Sendable`: they hold no state shared with another thread.
struct BarFinding {
    /// The host's bars, by its app's element.
    var bars: (_ app: AXUIElement, _ ax: AXClient) -> [AXUIElement]
    /// Whether the host, by its app's element, shows Mission Control.
    var showsMissionControl: (_ app: AXUIElement, _ ax: AXClient) -> Bool
    /// A bar's list of thumbnails or names, and its buttons as Accessibility gives them.
    var list: (_ bar: AXUIElement, _ ax: AXClient) -> (element: AXUIElement, buttons: [AXButton])?
    /// A bar's button that adds a desktop, if it has one.
    var addButton: (_ bar: AXUIElement, _ ax: AXClient) -> AXUIElement?
}
