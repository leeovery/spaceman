//
//  MissionControlLabels+Captions.swift
//  Spaceman
//
//  Matches the Spaces Bar's thumbnails to spaces and their stored names, in the order
//  Mission Control shows them.
//

import AppKit
import ApplicationServices

extension MissionControlLabels {

    /// Offset from AX position (thumbnail center) to caption center.
    /// On macOS 27+, AX reports position as thumbnail center, not top-left.
    /// Caption sits 53pt below center (measured by ActiveSpace on macOS 27.0).
    private var captionOffset: CGFloat {
        let offset = environment.defaults.object(forKey: "missionControlCaptionOffset") as? Double
        return offset.map { CGFloat($0) } ?? 53
    }

    func windowManagerCaptions(
        in bar: AXUIElement,
        mirrorToOtherScreens mirror: Bool,
        screens: [ScreenInfo]
    ) -> [Caption] {
        let found = environment.barButtons(bar)
        let centres = found.map {
            // macOS 27: AX position is thumbnail CENTER, not top-left
            // frame.minX/minY = center point
            // Caption sits below the visible thumbnail
            CGPoint(x: $0.frame.minX, y: $0.frame.minY + captionOffset)
        }
        guard let first = centres.first, let last = centres.last else { return [] }
        let source = screens.first { $0.frame.contains(first) }
        let fallbackWidth = found.first?.frame.width ?? 0
        let result = Self.match(found, centres: centres, fallbackWidth: fallbackWidth,
                                spaceIDs: environment.spaceOrder(source?.uuid), labelsUnnamed: true,
                                storedNames: environment.storedNames())
        logMismatch(result.mismatch)
        var captions = result.captions

        guard mirror, let source else { return captions }
        let layoutMid = (first.x + last.x) / 2
        for target in screens where target.frame != source.frame {
            let offsetX = target.frame.midX - layoutMid
            let offsetY = target.frame.minY - source.frame.minY
            let moved = centres.map { CGPoint(x: $0.x + offsetX, y: $0.y + offsetY) }
            let mirrored = Self.match(found, centres: moved, fallbackWidth: fallbackWidth,
                                      spaceIDs: environment.spaceOrder(target.uuid), labelsUnnamed: true,
                                      storedNames: environment.storedNames())
            logMismatch(mirrored.mismatch)
            captions += mirrored.captions
        }
        return captions
    }

    /// Each display's current space, as ManagedSpaceIDs.
    static func currentSpaceIDs() -> Set<String> {
        let conn = _CGSDefaultConnection()
        guard let spacesRef = CGSCopyManagedDisplaySpaces(conn),
              let displays = spacesRef.takeRetainedValue() as? [[String: Any]] else { return [] }
        return Set(displays.compactMap { display in
            (display["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int
        }.map(String.init))
    }

    static func displaysShareSpaces() -> Bool {
        let conn = _CGSDefaultConnection()
        guard let spacesRef = CGSCopyManagedDisplaySpaces(conn) else { return false }
        let spaces = spacesRef.takeRetainedValue() as? [[String: Any]]
        return spaces?.count == 1
    }

    /// The captions of one Dock Spaces Bar on `screen`, and every thumbnail's space when they match, a label being
    /// `labelHeight` tall; a caption can sit above its screen while the bar slides in or out. Safe off the main
    /// thread.
    static func dockCaptions(_ found: [AX.Button], screen: ScreenInfo, labelsUnnamed: Bool, labelHeight: CGFloat)
        -> (captions: [Caption], spaceIDs: [String], mismatch: String?) {
        let spaceIDs = orderedSpaceIDs(displayUUID: screen.uuid)
        let result = dockCaptions(found, spaceIDs: spaceIDs, labelsUnnamed: labelsUnnamed, labelHeight: labelHeight)
        return (result.captions, spaceIDs.count == found.count ? spaceIDs : [], result.mismatch)
    }

    /// The captions of Dock thumbnails `found` showing the spaces `spaceIDs`, a label being `labelHeight` tall.
    static func dockCaptions(
        _ found: [AX.Button],
        spaceIDs: [String],
        labelsUnnamed: Bool,
        storedNames: [String: SpaceNameInfo] = SpaceNameStore.shared.loadAll(),
        labelHeight: CGFloat
    ) -> (captions: [Caption], mismatch: String?) {
        let centres = found.map { captionCentre(below: $0.frame, labelHeight: labelHeight) }
        return match(found, centres: centres, fallbackWidth: found.first?.frame.width ?? 0, spaceIDs: spaceIDs,
                     labelsUnnamed: labelsUnnamed, storedNames: storedNames)
    }

    /// Where the Dock's caption sits under a thumbnail with AX frame `frame`, top-left origin, for a label
    /// `labelHeight` tall: about 15pt below a bar of names (~24pt high), 8pt below thumbnails (~77pt high).
    static func captionCentre(below frame: CGRect, labelHeight: CGFloat) -> CGPoint {
        let gapToCaption: CGFloat = frame.height < 40 ? 18 : 8
        return CGPoint(x: frame.midX, y: frame.maxY + gapToCaption + labelHeight / 2)
    }

    /// How wide the label over the caption at `centres[index]` may be: up to the nearest neighbour's.
    static func labelWidth(at index: Int, centres: [CGPoint], fallbackWidth: CGFloat) -> CGFloat {
        let neighbours = [index - 1, index + 1]
            .filter(centres.indices.contains)
            .map { abs(centres[$0].x - centres[index].x) }
        return (neighbours.min() ?? fallbackWidth) - labelGap
    }

    /// Matches thumbnails to spaces and their stored names and colours. A space never named gets a label
    /// reading its caption's own title when `labelsUnnamed`; otherwise none, so the Dock's own caption
    /// shows. Safe off the main thread.
    static func match(
        _ found: [AX.Button],
        centres: [CGPoint],
        fallbackWidth: CGFloat,
        spaceIDs: [String],
        labelsUnnamed: Bool,
        storedNames: [String: SpaceNameInfo] = SpaceNameStore.shared.loadAll()
    ) -> (captions: [Caption], mismatch: String?) {
        guard !centres.isEmpty else { return ([], nil) }
        guard spaceIDs.count == found.count else {
            return ([], "\(found.count) thumbnails but \(spaceIDs.count) spaces")
        }

        let captions = centres.indices.compactMap { index -> Caption? in
            let spaceID = spaceIDs[index]
            let nameInfo = storedNames[spaceID]
            let title = found[index].title
            guard let name = givenName(nameInfo) ?? (labelsUnnamed && !title.isEmpty ? title : nil)
            else { return nil }
            return Caption(
                centre: centres[index],
                maxWidth: labelWidth(at: index, centres: centres, fallbackWidth: fallbackWidth),
                index: index,
                covers: title,
                name: name,
                colorHex: nameInfo?.colorHex,
                spaceID: spaceID)
        }
        return (captions, nil)
    }

    /// The name the user gave a space, or nil when it has none.
    private static func givenName(_ nameInfo: SpaceNameInfo?) -> String? {
        guard let name = nameInfo?.spaceName, !name.isEmpty, name != SpaceObserver.unnamedSpaceName else { return nil }
        return name
    }

    // MARK: - Spaces, in the order Mission Control shows them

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

    static func displayUUID(of screen: NSScreen) -> String? {
        guard let screenNumber = screen.deviceDescription[
            NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(
            CGDirectDisplayID(screenNumber.uint32Value))?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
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
}
