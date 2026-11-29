//
//  SpaceOrder.swift
//  Spaceman
//
//  The spaces as the window server has them, for the Mission Control labels: each display's in the order Mission
//  Control shows them, each display's current one, whether the displays share theirs, and a screen's display UUID.
//

import AppKit

enum SpaceOrder {

    /// Each display's current space, as ManagedSpaceIDs.
    static func currentSpaceIDs() -> Set<String> {
        let conn = _CGSDefaultConnection()
        guard let spacesRef = CGSCopyManagedDisplaySpaces(conn),
              let displays = spacesRef.takeRetainedValue() as? [[String: Any]] else { return [] }
        return Set(displays.compactMap { display in
            (display["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int
        }.map(String.init))
    }

    /// Whether every display shows the same spaces, as when Displays have separate Spaces is off.
    static func displaysShareSpaces() -> Bool {
        let conn = _CGSDefaultConnection()
        guard let spacesRef = CGSCopyManagedDisplaySpaces(conn) else { return false }
        let spaces = spacesRef.takeRetainedValue() as? [[String: Any]]
        return spaces?.count == 1
    }

    /// Returns ManagedSpaceIDs (as strings) for the display with `displayUUID`, in visual order.
    /// With one display, or with displays sharing their spaces, that display's spaces.
    static func orderedSpaceIDs(displayUUID: String?) -> [String] {
        let conn = _CGSDefaultConnection()
        guard let spacesRef = CGSCopyManagedDisplaySpaces(conn) else { return [] }
        guard let displays = spacesRef.takeRetainedValue() as? [[String: Any]] else { return [] }

        let display = displays.count == 1
            ? displays.first
            : displays.first { ($0["Display Identifier"] as? String) == displayUUID }
        guard let display, let spaces = display["Spaces"] as? [[String: Any]] else { return [] }

        // Get UUIDs for visual order lookup
        let uuids = spaces.compactMap { $0["uuid"] as? String }
        let orderedUUIDs = visualOrder(of: uuids)

        // Build UUID -> ManagedSpaceID map
        var uuidToID: [String: String] = [:]
        for space in spaces {
            if let uuid = space["uuid"] as? String,
               let managedSpaceID = space["ManagedSpaceID"] as? Int {
                uuidToID[uuid] = String(managedSpaceID)
            }
        }

        // Return ManagedSpaceIDs in visual order
        return orderedUUIDs.compactMap { uuidToID[$0] }
    }

    /// The Dock's order of the spaces, left to right in Mission Control.
    private static func visualOrder(of uuids: [String]) -> [String] {
        // Through the preferences system, which has the Dock's order the moment it changes: the file on
        // disk catches up 7-9 seconds after a thumbnail is dragged to another place.
        let domain = "com.apple.spaces" as CFString
        CFPreferencesAppSynchronize(domain)
        guard let config = CFPreferencesCopyAppValue("SpacesDisplayConfiguration" as CFString, domain)
                as? [String: Any],
              let management = config["Management Data"] as? [String: Any],
              let monitors = management["Monitors"] as? [[String: Any]] else { return uuids }

        let wanted = Set(uuids)
        var best: [String] = []
        for monitor in monitors {
            let spaces = monitor["Spaces"] as? [[String: Any]] ?? []
            let order = spaces.compactMap { $0["uuid"] as? String }
            if Set(order).intersection(wanted).count > Set(best).intersection(wanted).count {
                best = order
            }
        }
        return Set(best) == wanted && best.count == uuids.count ? best : uuids
    }

    /// The UUID of the display `screen` shows, as the window server names displays in its spaces.
    static func displayUUID(of screen: NSScreen) -> String? {
        guard let screenNumber = screen.deviceDescription[
            NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(
            CGDirectDisplayID(screenNumber.uint32Value))?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}
