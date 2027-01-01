//
//  MissionControlLabels+Drawing.swift
//  Spaceman
//
//  Turns the measured bars into the labels the overlay draws, each frame.
//

import AppKit

extension MissionControlLabels {

    /// Draws every bar's labels with the bar `retraction` of the way off its screen, or moving with
    /// `slide`. The labels stay opaque all the way: a fading label would show the native caption
    /// through it. `selected` gives each bar's current space, as the host has it; without it, macOS's
    /// current spaces, which it announces only after switching.
    func draw(
        _ bars: [BarLayout], retraction: CGFloat, selected: [Int?], slide: TimedSlide?, at frameTime: TimeInterval
    ) {
        var labels: [MissionControlLabel] = []
        var shownByBar: [(bar: BarLayout, shown: ShownLabels)] = []
        for (index, measured) in bars.enumerated() {
            let selectedPlace = index < selected.count ? selected[index] : nil
            // A bar growing into thumbnails is drawn at the thumbnails' places, each label moving there
            // from its name; one about to grow stays as it was until it starts.
            let growing = grow.flatMap { $0.screen == measured.screen ? $0 : nil }
            let held = pendingGrow.flatMap { $0.bar.screen == measured.screen ? $0.bar : nil }
            let bar = growing?.to ?? held ?? measured
            // Placed as with the bar in; the overlay moves them all up by the retraction.
            let barTop = bar.screen.minY
            // Started half a frame early, as for `slide`.
            let sliding = shift.flatMap {
                $0.screen == bar.screen ? $0.slide.earlier(by: clock.frameDuration / 2) : nil
            }
            let offset = barTop - bar.frame.minY
            noteHover(on: bar, at: frameTime)
            let shown = shownLabels(on: bar, at: frameTime)
            shownByBar.append((bar, shown))
            let row = labelStyle == .nativeLook && environment.looksNative(bar) ? captionRow(of: bar) : nil
            let worn = row.map { plates.plates(on: bar, laidOut: $0) } ?? [:]
            for caption in bar.captions where shown.shows(caption) {
                let centre = CGPoint(x: caption.centre.x, y: caption.centre.y + offset)
                let current = Self.isCurrent(
                    caption, selected: selectedPlace, on: measured, currentSpaceIDs: currentSpaceIDs)
                var label = Self.label(for: caption, centre: centre, screen: bar.screen)
                if let look = worn[caption.spaceID] { label.wear(look, current: current) }
                label.travel = environment.source.geometry.travel(ofBar: bar.frame)
                label.raised = current
                label.shift = sliding
                label.grow = growing.flatMap { growMove(to: caption, in: $0) }
                labels.append(label)
            }
        }
        // A screen a motion hides is drawn empty, its window kept in so its labels come back on time.
        let held = hides.held(among: bars.map(\.screen))
        labels.removeAll { held.contains($0.screen) }
        overlay.render(labels, retraction: retraction, slide: slide, held: held)
        recordDrawn(at: frameTime)
        recordShown(shownByBar.filter { !held.contains($0.bar.screen) }, at: frameTime)
        if environment.isDebuggingLooks() { trace(bars.first, labels: labels, retraction: retraction) }
    }

    /// The move of `caption`'s label with the bar of names growing into thumbnails as `running` has it: from where it
    /// sat on the names, less the captions' jump up, to where it is placed, started half a frame early, as for `slide`.
    private func growMove(
        to caption: Caption,
        in running: (screen: CGRect, reference: TimeInterval, from: BarLayout, to: BarLayout, motion: GrowMotion)
    ) -> TimedMove? {
        guard let leaving = running.from.captions.first(where: { $0.spaceID == caption.spaceID }) else { return nil }
        let from = CGVector(dx: leaving.centre.x - caption.centre.x,
                            dy: leaving.centre.y - caption.centre.y - running.motion.jump)
        return TimedMove(timing: running.motion.thumbnails, reference: running.reference, from: from)
            .earlier(by: clock.frameDuration / 2)
    }

    /// Which of `bar`'s labels are drawn in the frame reaching the screen at `time`: on a bar of thumbnails that
    /// magnifies, the hovered one's, with those beside a gap the pointer is about to cross and the one it just left,
    /// as far as the host's caption runs ahead of the labels. Every label on any other bar, whose host isn't asked.
    func shownLabels(on bar: BarLayout, at time: TimeInterval) -> ShownLabels {
        guard magnification.magnifies(bar) else { return .all }
        let geometry = environment.source.geometry
        let lag = HoverLag.over(captionDelay: geometry.hoverCaptionDelay)
        let kept = hoverTrails[BarKey.Hover(bar)]?.kept(
            at: time, frameDuration: clock.frameDuration, keptFrames: lag.keptFrames)
        return ShownLabels.on(
            bar, geometry: geometry, magnifies: true, pointer: pointer?.point,
            reach: lag.reach(speed: pointerPace.speed, frameDuration: clock.frameDuration), keeping: kept)
    }

    /// Notes the thumbnail hovered on `bar`, if any, in the frame reaching the screen at `time`.
    private func noteHover(on bar: BarLayout, at time: TimeInterval) {
        let shown = ShownLabels.on(
            bar, geometry: environment.source.geometry, magnifies: magnification.magnifies(bar),
            pointer: pointer?.point)
        hoverTrails[BarKey.Hover(bar), default: HoverTrail()].note(shown.hovered, overBar: shown.isOverBar, at: time)
    }

    /// Whether `caption`'s space is the current one, which has its pill where its bar doesn't magnify: the
    /// space of the thumbnail the host has selected on `measured`, the bar as it reported it, or without a selection
    /// macOS's current spaces. Told by space, as a bar drawn where it is growing to may have its places renumbered. A
    /// selection whose space isn't known has no pill.
    static func isCurrent(
        _ caption: Caption, selected: Int?, on measured: BarLayout, currentSpaceIDs: Set<String>
    ) -> Bool {
        guard let selected else { return currentSpaceIDs.contains(caption.spaceID) }
        return measured.spaceIDs.indices.contains(selected) && measured.spaceIDs[selected] == caption.spaceID
    }

    private static func label(for caption: Caption, centre: CGPoint, screen: CGRect) -> MissionControlLabel {
        var label = MissionControlLabel(
            name: caption.name, covers: caption.covers, maxWidth: caption.maxWidth,
            colorHex: caption.colorHex, centre: centre, screen: screen)
        label.key = caption.spaceID
        return label
    }
}

private extension MissionControlLabel {

    /// Takes `look`, as the current space's or not.
    mutating func wear(_ look: NativeCaptionLook, current: Bool) {
        let worn = look.variant(current: current)
        self.look = worn
        lookOrigin = CGPoint(x: centre.x + worn.frame.minX, y: screen.minY + worn.top)
    }
}
