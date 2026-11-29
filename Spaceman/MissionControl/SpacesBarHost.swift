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

    /// The host's Spaces Bars, found from its app's element through `ax`: the Dock's in its Mission Control, as its
    /// reader and the debug probe find them, WindowManager's as the poll does. Any thread.
    func bars(in app: AXUIElement, through ax: AXClient) -> [AXUIElement] {
        switch self {
        case .dock:
            guard let missionControl = Self.dockMissionControl(in: app, through: ax) else { return [] }
            return ax.spacesBars(in: missionControl, depthLimit: 3) { ax.title(of: $0) == "Spaces Bar" }
        case .windowManager:
            return ax.spacesBars(in: app, depthLimit: 2) { ax.identifier(of: $0) == "mc.spaces" }
        }
    }

    /// Whether the host, by its app's element, shows Mission Control, for the poll to start tracking it. WindowManager
    /// never says so, as the poll never started tracking it before: it needs its own check before it is tracked.
    func showsMissionControl(in app: AXUIElement, through ax: AXClient) -> Bool {
        switch self {
        case .dock: return Self.dockMissionControl(in: app, through: ax) != nil
        case .windowManager: return false
        }
    }

    /// The Dock's Mission Control, by its app's element: the first of the app's children of that title.
    private static func dockMissionControl(in app: AXUIElement, through ax: AXClient) -> AXUIElement? {
        ax.children(of: app).first { ax.title(of: $0) == "Mission Control" }
    }
}
