//
//  CaptionMatcher.swift
//  Spaceman
//
//  The Spaces Bar's captions: where each sits below its thumbnail, how wide its label may be, and which space and
//  stored name it shows, the spaces in the order Mission Control shows them.
//

import AppKit
import ApplicationServices

/// Matches a Spaces Bar's thumbnails to the spaces they show, and those to the names and colours stored for them, each
/// caption placed by `geometry` below its thumbnail for a label `labelHeight` tall. A reader matches each bar as it
/// measures it, on its own queue: it asks `spaceOrder` for the bar's display's spaces, then `storedNames` for their
/// names. Safe off the main thread.
struct CaptionMatcher {

    /// Gap between neighbouring labels.
    static let labelGap: CGFloat = 4

    let geometry: BarGeometry
    let labelHeight: CGFloat
    /// A display's spaces, by its UUID, in the order Mission Control shows them.
    let spaceOrder: (String?) -> [String]
    /// The names and colours given to spaces, by ManagedSpaceID.
    let storedNames: () -> [String: SpaceNameInfo]

    /// The captions of the thumbnails `found` in one Spaces Bar, whose frame is `bar`, on `screen`, and every
    /// thumbnail's space when they match; a caption can sit above its screen while the bar slides in or out.
    func captions(
        _ found: [AXButton], in bar: CGRect, on screen: ScreenInfo, labelsUnnamed: Bool
    ) -> (captions: [Caption], spaceIDs: [String], mismatch: String?) {
        let spaceIDs = spaceOrder(screen.uuid)
        let result = Self.captions(
            found, in: bar, spaceIDs: spaceIDs, labelsUnnamed: labelsUnnamed, storedNames: storedNames(),
            geometry: geometry, labelHeight: labelHeight)
        return (result.captions, spaceIDs.count == found.count ? spaceIDs : [], result.mismatch)
    }

    /// The captions of thumbnails `found` in a bar whose frame is `bar`, showing the spaces `spaceIDs`, placed by
    /// `geometry`, a label being `labelHeight` tall.
    static func captions(
        _ found: [AXButton],
        in bar: CGRect,
        spaceIDs: [String],
        labelsUnnamed: Bool,
        storedNames: [String: SpaceNameInfo],
        geometry: BarGeometry,
        labelHeight: CGFloat
    ) -> (captions: [Caption], mismatch: String?) {
        let centres = geometry.captionCentres(below: found.map(\.frame), on: bar, labelHeight: labelHeight)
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
    /// reading its caption's own title when `labelsUnnamed`; otherwise none, so the host's own caption
    /// shows. Safe off the main thread.
    private static func match(
        _ found: [AXButton],
        centres: [CGPoint],
        fallbackWidth: CGFloat,
        spaceIDs: [String],
        labelsUnnamed: Bool,
        storedNames: [String: SpaceNameInfo]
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
}

extension CaptionMatcher {

    /// The environment's: its geometry, its label height, its order of the spaces and the names stored for them.
    init(environment: TrackerEnvironment) {
        self.init(geometry: environment.source.geometry, labelHeight: environment.textMetrics.labelHeight,
                  spaceOrder: environment.spaceOrder, storedNames: environment.storedNames)
    }
}
