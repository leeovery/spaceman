//
//  BarFinding.swift
//  Spaceman
//
//  Where the app that draws Mission Control's Spaces Bar keeps its bars in its Accessibility.
//

import ApplicationServices
import Foundation

/// Where the host keeps its Spaces Bars in its Accessibility, and how they are read there, each asked through the
/// client handed it: so the poll and the reader find the bars alike, through the one client their bar source holds. A
/// test stands in for any part. The reader calls them on its queue, and they aren't `@Sendable`: they hold no state
/// shared with another thread.
struct BarFinding {
    /// The host's bars, by its app's element.
    var bars: (_ app: AXUIElement, _ ax: AXClient) -> [AXUIElement]
    /// Whether the host, by its app's element, shows Mission Control, for the poll to start tracking it.
    var showsMissionControl: (_ app: AXUIElement, _ ax: AXClient) -> Bool
    /// A bar's list of thumbnails or names, and its buttons as Accessibility gives them.
    var list: (_ bar: AXUIElement, _ ax: AXClient) -> (element: AXUIElement, buttons: [AXButton])?
}

extension BarFinding {

    /// WindowManager's: its bars among its displays' groups, Mission Control showing while there is one, as it has none
    /// before Mission Control opens.
    static let windowManager = BarFinding(
        bars: { app, ax in windowManagersBars(in: app, through: ax) },
        showsMissionControl: { app, ax in !windowManagersBars(in: app, through: ax).isEmpty },
        list: { bar, ax in ax.list(in: bar) })

    private static func windowManagersBars(in app: AXUIElement, through ax: AXClient) -> [AXUIElement] {
        ax.spacesBars(in: app, depthLimit: 2) { ax.identifier(of: $0) == "mc.spaces" }
    }
}
