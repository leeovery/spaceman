//
//  MissionControlLabels+Captions.swift
//  Spaceman
//
//  The captions of WindowManager's Spaces Bars at rest, as the poll draws them: matched as `CaptionMatcher` matches
//  them, and mirrored onto every screen when the displays share their spaces.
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
        let centres = environment.source.geometry.captionCentres(
            below: found.map(\.frame), labelHeight: environment.textMetrics.labelHeight)
        guard let first = centres.first, let last = centres.last else { return [] }
        let source = screens.first { $0.frame.contains(first) }
        let fallbackWidth = found.first?.frame.width ?? 0
        let result = CaptionMatcher.match(found, centres: centres, fallbackWidth: fallbackWidth,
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
            let mirrored = CaptionMatcher.match(found, centres: moved, fallbackWidth: fallbackWidth,
                                                spaceIDs: environment.spaceOrder(target.uuid), labelsUnnamed: true,
                                                storedNames: environment.storedNames())
            logMismatch(mirrored.mismatch)
            captions += mirrored.captions
        }
        return captions
    }
}
