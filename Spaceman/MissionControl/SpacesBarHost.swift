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

    /// The tracker's features on this host: on the Dock, everything; on WindowManager, none yet, each turned on once
    /// it has been filmed there.
    var features: BarFeatures {
        switch self {
        case .dock: return .all
        case .windowManager: return []
        }
    }

    /// Where the host puts the bar's captions, thumbnails and buttons, with any tuning of it read from `defaults`, and
    /// each answer asked that isn't yet measured on it told to `report`, with the step that films it.
    func geometry(
        tunedBy defaults: UserDefaults,
        reportingUnmeasured report: @escaping @Sendable (_ answer: String, _ step: String) -> Void = {
            WindowManagerGeometry.flagUnmeasured($0, step: $1)
        }
    ) -> BarGeometry {
        switch self {
        case .dock: return DockGeometry()
        case .windowManager: return WindowManagerGeometry(tuning: defaults, reportUnmeasured: report)
        }
    }

    /// How the host moves the bar where it reports only where the bar ends up, as the labels replay it.
    var motion: BarMotion {
        switch self {
        case .dock: return DockMotion.motion
        case .windowManager: return WindowManagerMotion.motion
        }
    }

    /// Makes the host's reader of its bars every frame, in the environment it is handed: the Dock's through
    /// Accessibility. WindowManager has none until B1 makes one.
    var readerFactory: ((TrackerEnvironment) -> BarReader)? {
        switch self {
        case .dock: return { DockReader(environment: $0) }
        case .windowManager: return nil
        }
    }

    /// How often the host's reader measures its bars afresh while they rest, for reorders and renames.
    var measureInterval: TimeInterval {
        switch self {
        case .dock, .windowManager: return 0.5
        }
    }

    /// The folders what earlier runs kept is filed in: the Dock's as every run before the host was known filed it,
    /// WindowManager's apart, so a Mac upgraded to 27 never reads what 26 kept of bars it no longer has.
    var keptFolders: KeptFolders {
        switch self {
        case .dock: return KeptFolders(strips: "CaptionStrips", looks: "CaptionLooks", magnification: "Bars")
        case .windowManager:
            return KeptFolders(
                strips: "WindowManager/CaptionStrips", looks: "WindowManager/CaptionLooks",
                magnification: "WindowManager/Bars")
        }
    }

    /// How the host's bars are known to magnify, bars of thumbnails told by `geometry`: learned, and kept across
    /// runs, on both. WindowManager's is never asked on 27, which has no per-frame tracking yet: B1 decides it (R3).
    func magnification(tellingBarsBy geometry: BarGeometry) -> MagnificationPolicy {
        switch self {
        case .dock, .windowManager: return BarMagnification(geometry: geometry)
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
