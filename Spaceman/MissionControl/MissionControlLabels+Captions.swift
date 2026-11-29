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

    func windowManagerCaptions(
        in bar: AXUIElement,
        mirrorToOtherScreens mirror: Bool,
        screens: [ScreenInfo]
    ) -> [Caption] {
        // WindowManager's Accessibility puts each button's centre at its frame's origin.
        let found = environment.barButtons(bar).map { (element: $0.element, frame: $0.frame.centredOnOrigin(),
                                                       title: $0.title) }
        let centres = environment.geometry.captionCentres(
            below: found.map(\.frame), labelHeight: environment.textMetrics.labelHeight)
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

    /// The captions of one Spaces Bar on `screen`, placed by `geometry`, and every thumbnail's space when they match,
    /// a label being `labelHeight` tall; a caption can sit above its screen while the bar slides in or out. Safe off
    /// the main thread.
    static func captions(
        _ found: [AX.Button], screen: ScreenInfo, labelsUnnamed: Bool, geometry: BarGeometry, labelHeight: CGFloat
    ) -> (captions: [Caption], spaceIDs: [String], mismatch: String?) {
        let spaceIDs = SpaceOrder.orderedSpaceIDs(displayUUID: screen.uuid)
        let result = captions(
            found, spaceIDs: spaceIDs, labelsUnnamed: labelsUnnamed, geometry: geometry, labelHeight: labelHeight)
        return (result.captions, spaceIDs.count == found.count ? spaceIDs : [], result.mismatch)
    }

    /// The captions of thumbnails `found` showing the spaces `spaceIDs`, placed by `geometry`, a label being
    /// `labelHeight` tall.
    static func captions(
        _ found: [AX.Button],
        spaceIDs: [String],
        labelsUnnamed: Bool,
        storedNames: [String: SpaceNameInfo] = SpaceNameStore.shared.loadAll(),
        geometry: BarGeometry,
        labelHeight: CGFloat
    ) -> (captions: [Caption], mismatch: String?) {
        let centres = geometry.captionCentres(below: found.map(\.frame), labelHeight: labelHeight)
        return match(found, centres: centres, fallbackWidth: found.first?.frame.width ?? 0, spaceIDs: spaceIDs,
                     labelsUnnamed: labelsUnnamed, storedNames: storedNames)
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

    static func displayUUID(of screen: NSScreen) -> String? {
        guard let screenNumber = screen.deviceDescription[
            NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(
            CGDirectDisplayID(screenNumber.uint32Value))?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}
