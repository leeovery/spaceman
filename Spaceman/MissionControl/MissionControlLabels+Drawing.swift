//
//  MissionControlLabels+Drawing.swift
//  Spaceman
//
//  Turns the measured bars into the labels the overlay draws, each frame.
//

import AppKit

extension MissionControlLabels {

    /// How far through the grow from the names a magnifying bar's labels are.
    enum GrowPhase: Equatable {
        /// Riding down with macOS's captions, in the looks of those on the names.
        case riding
        /// Landed under the thumbnails, every one, while macOS's captions under those not hovered are there.
        case landed
        /// Over: only those macOS captions are drawn.
        case over
    }

    /// The grow's phase in the frame reaching the screen at `time`, the pointer having entered the bar at `reference`
    /// and the grow running on `motion`.
    static func growPhase(at time: TimeInterval, reference: TimeInterval, motion: GrowMotion) -> GrowPhase {
        if time < motion.captions.end(from: reference) { return .riding }
        return time < reference + motion.captionsGone ? .landed : .over
    }

    /// Whether a label wears the current space's pill in the frame reaching the screen at `time`: if it is the
    /// `current` space's, unless it rides the `grow` from the names onto a magnifying bar, the pointer having entered
    /// the bar at its reference, and is past its motion's `pillGone` of the way down its ride. Strips draw no pill
    /// whatever this says.
    static func wearsPill(
        current: Bool, source: LookSource, at time: TimeInterval, grow: (reference: TimeInterval, motion: GrowMotion)?
    ) -> Bool {
        guard current else { return false }
        guard source.rides, let grow else { return true }
        return time < grow.reference + grow.motion.captions.y.time(toReach: grow.motion.pillGone)
    }

    /// Draws every bar's labels with the bar `retraction` of the way off its screen, or moving with
    /// `slide`. The labels stay opaque all the way: a fading label would show the native caption
    /// through it. `selected` gives each bar's current space, as the host has it; without it, macOS's
    /// current spaces, which it announces only after switching.
    func draw(
        _ bars: [BarLayout], retraction: CGFloat, selected: [Int?], slide: TimedSlide?, at frameTime: TimeInterval
    ) {
        let awaitsLooks = environment.source.nativeLook.awaitsLooks
        var labels: [MissionControlLabel] = []
        var shownByBar: [(bar: BarLayout, shown: ShownLabels)] = []
        for (index, measured) in bars.enumerated() {
            let selectedPlace = index < selected.count ? selected[index] : nil
            // A bar growing into thumbnails is drawn at the thumbnails' places, each label moving there
            // from its name; one about to grow stays as it was until it starts.
            let growing = grow.flatMap { $0.screen == measured.screen ? $0 : nil }
            let held = pendingGrow.flatMap { $0.bar.screen == measured.screen ? $0.bar : nil }
            // A desktop coming or going: where the host will put the thumbnails, until it reports them.
            let predicted = reflow.flatMap { $0.screen == measured.screen ? $0.predicted : nil }
            let bar = growing?.to ?? held ?? predicted ?? measured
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
            let phase = growing.map { Self.growPhase(at: frameTime, reference: $0.reference, motion: $0.motion) }
            let magnifies = magnification.magnifies(bar)
            let matching = labelStyle == .nativeLook && environment.looksNative(bar)
            let drawing = matching && magnifies ? stripDrawing(for: bar, shown: shown, at: frameTime) : nil
            for caption in bar.captions {
                // A label macOS draws no caption for goes; in the grow from the names, every one stays until
                // macOS's captions under the thumbnails not hovered have gone.
                guard shown.shows(caption) || (phase ?? .over) != .over else { continue }
                var centre = CGPoint(x: caption.centre.x, y: caption.centre.y + offset)
                // Covered by the zoom to another desktop, as the host's caption is.
                if let cover = zoomCover, zoom?.screen == bar.screen, cover.contains(centre) { continue }
                let leaving = phase == .riding ? growing.flatMap { running in
                    running.from.captions.first { $0.spaceID == caption.spaceID }.map { (running.from, $0) }
                } : nil
                let source = matching ? Self.lookSource(
                    for: caption, on: bar, strip: drawing, leaving: leaving, awaiting: awaitsLooks,
                    looks: &captionLooks)
                    : .fallback(nil)
                if case .awaited = source { continue }
                var dragged: TimedMove?
                if let drag, drag.screen == bar.screen {
                    if caption.spaceID == drag.spaceID {
                        // The dragged thumbnail shows no caption until it has settled where it was let go.
                        guard let settles = drag.settlesAt, frameTime + clock.frameDuration / 2 >= settles,
                              let slot = drag.gapCentre(in: bar)
                        else { continue }
                        // Once the host reports the drop, where it says.
                        if !drag.reported { centre.x = slot }
                    } else {
                        // The others move aside to make room.
                        if let slot = drag.place(of: caption.spaceID, in: bar), bar.buttons.indices.contains(slot) {
                            centre.x = bar.buttons[slot].frame.midX
                        }
                        // A move timed from the captions on screen is timed as they show: no lead.
                        dragged = drag.moves[caption.spaceID]?.earlier(by: drag.watched ? 0 : clock.frameDuration / 2)
                    }
                }
                let running = reflow.flatMap { $0.screen == bar.screen ? $0 : nil }
                if running?.holds(caption) == true { continue }
                let reflowing = running?.move(of: caption)?.earlier(by: clock.frameDuration / 2)
                let current = Self.isCurrent(
                    caption, selected: selectedPlace, on: measured, currentSpaceIDs: currentSpaceIDs)
                let inPill = Self.wearsPill(current: current, source: source, at: frameTime,
                                            grow: growing.map { ($0.reference, $0.motion) })
                let plain = Self.label(for: caption, centre: centre, screen: bar.screen, look: nil)
                let ceiling = drawing == nil ? 0 : plateCeiling(under: caption, on: bar, current: current)
                guard var label = dressed(
                    plain, from: source, current: inPill, style: drawing?.style, ceiling: ceiling)
                else { continue }
                label.travel = environment.source.geometry.travel(ofBar: bar.frame)
                label.raised = inPill
                label.shift = sliding
                label.grow = dragged ?? reflowing ?? growing.flatMap { running in
                    growMove(of: label, for: caption, from: source, in: running, magnifies: magnifies)
                }
                if case .riding(let worn, _, _) = source, let move = label.grow, let fill = worn.look.barColor,
                   let running = growing {
                    let padding = Self.ridePadding(travel: move.from.dx, spread: running.motion.rideSpread)
                    label.lookPadding = (padding, fill)
                }
                if let dropped = droppedSpace, dropped.spaceID == caption.spaceID {
                    traceDropped(caption, label: label, look: source.captured, at: frameTime, since: dropped.time)
                }
                labels.append(label)
            }
        }
        // A screen a motion hides is drawn empty, its window kept in so its labels come back on time.
        let held = hides.held(among: bars.map(\.screen))
        labels.removeAll { held.contains($0.screen) }
        overlay.nudgesEveryFrame = watchNudgesEveryFrame
        overlay.render(labels, retraction: retraction, slide: slide, redrawing: drag != nil, held: held)
        recordDrawn(at: frameTime)
        recordShown(shownByBar.filter { !held.contains($0.bar.screen) }, at: frameTime)
        if environment.isDebuggingLooks() { trace(bars.first, labels: labels, retraction: retraction) }
        traceDrag(bars, labels: labels, at: frameTime)
    }

    /// `label`'s move with the bar of names growing into thumbnails as `running` has it, `caption` its caption
    /// there: from where it sat on the names, less the captions' jump up, to where it is placed, timed by
    /// `growTiming`.
    private func growMove(
        of label: MissionControlLabel, for caption: Caption, from source: LookSource,
        in running: (screen: CGRect, reference: TimeInterval, from: BarLayout, to: BarLayout, motion: GrowMotion),
        magnifies: Bool
    ) -> TimedMove? {
        var from: CGVector
        if case .riding(_, let leaving, _) = source, let look = label.look, let end = label.lookOrigin {
            let start = Self.rideStart(of: look, leaving: leaving, barTop: label.screen.minY)
            from = CGVector(dx: start.x - end.x, dy: start.y - end.y)
        } else {
            guard let leaving = running.from.captions.first(where: { $0.spaceID == caption.spaceID }) else {
                return nil
            }
            from = CGVector(dx: leaving.centre.x - caption.centre.x, dy: leaving.centre.y - caption.centre.y)
        }
        from.dy -= running.motion.jump
        let ride = Self.growTiming(magnifies: magnifies, frameDuration: clock.frameDuration, motion: running.motion)
        return TimedMove(timing: ride.timing, reference: running.reference, from: from).earlier(by: ride.lead)
    }

    /// How the labels ride the grow on `motion` onto a bar that `magnifies`: as macOS's captions do, with no lead,
    /// the captions' ride having been fitted against the labels' frames as they reach the screen. Onto any other, as
    /// the thumbnails grow, started half a frame of `frameDuration` early, as for `slide`.
    static func growTiming(magnifies: Bool, frameDuration: TimeInterval, motion: GrowMotion)
        -> (timing: MoveTiming, lead: TimeInterval) {
        magnifies ? (motion.captions, 0) : (motion.thumbnails, frameDuration / 2)
    }

    /// How far a label riding the grow onto a magnifying bar reaches past its look either side, `travel` across, the
    /// host's captions spreading `spread` of their travel either side of the labels'.
    static func ridePadding(travel: CGFloat, spread: CGFloat) -> CGFloat {
        (abs(travel) * spread).rounded(.up)
    }

    /// Where a label riding the grow in `look`, the look of the caption at `leaving` on the names, starts: where
    /// that caption was.
    static func rideStart(of look: NativeCaptionLook.Variant, leaving: CGPoint, barTop: CGFloat) -> CGPoint {
        CGPoint(x: leaving.x + look.frame.minX, y: barTop + look.top)
    }

    /// Where a label riding the grow in `look`, the look of the caption at `leaving` on the names, lands over the
    /// caption the host puts at `centre`: its name where a strip draws it, `landing` (its ink's middle across and
    /// its baseline below the bar's top), when there is one; else as far from where it started as the host's
    /// captions are apart.
    static func rideEnd(
        of look: NativeCaptionLook.Variant, leaving: CGPoint, centre: CGPoint, landing: CGPoint?, barTop: CGFloat
    ) -> CGPoint {
        guard let landing else {
            return CGPoint(x: centre.x + look.frame.minX, y: barTop + look.top + centre.y - leaving.y)
        }
        return CGPoint(x: landing.x - look.frame.width / 2, y: barTop + landing.y - look.baseline)
    }

    /// Where a label's look comes from in the native look.
    enum LookSource {
        /// The caption strip of the magnifying bar it is on.
        case strip(CaptionStrip)
        /// A capture of its own caption, or one of its name elsewhere.
        case captured(FoundLook)
        /// A capture of the caption it rides the grow from, on the names, at `leaving`: landing where `strip`
        /// draws the label, when there is one.
        case riding(FoundLook, leaving: CGPoint, onto: CaptionStrip?)
        /// None yet: macOS's own caption shows until one arrives.
        case awaited
        /// None will arrive in time: drawn plainly, so the name still shows; on a magnifying bar on a plate of the
        /// bar's colour where that is known, else as a box in its space's colour.
        case fallback(StripFallback?)

        var captured: FoundLook? {
            switch self {
            case .captured(let found), .riding(let found, _, _): return found
            default: return nil
            }
        }

        var rides: Bool {
            if case .riding = self { return true }
            return false
        }
    }

    /// Where `caption`'s look comes from on `bar`, in the native look. On a magnifying bar, drawn as `strip` has it,
    /// whatever thumbnail it is under, with no capture of the caption itself, unless it rides the grow from the
    /// names, `leaving` that bar and its caption there, whose capture it takes while there is one. Elsewhere, a
    /// capture of the caption: one `awaiting` while it may still arrive; else, with none from the session's start, a
    /// box until it ends.
    static func lookSource(
        for caption: Caption, on bar: BarLayout, strip drawing: StripDrawing?,
        leaving: (bar: BarLayout, caption: Caption)?, awaiting: Bool = true, looks: inout CaptionLooks
    ) -> LookSource {
        if let drawing {
            if let leaving, let found = looks.look(for: leaving.caption, on: leaving.bar) {
                return .riding(found, leaving: leaving.caption.centre, onto: drawing.strip)
            }
            if let strip = drawing.strip { return .strip(strip) }
            return drawing.awaited ? .awaited : .fallback(drawing.fallback)
        }
        guard awaiting else {
            return looks.lookHeldThroughout(for: caption, on: bar).map(LookSource.captured) ?? .fallback(nil)
        }
        if let found = looks.look(for: caption, on: bar) { return .captured(found) }
        return looks.lookMayArrive(for: caption, on: bar) ? .awaited : .fallback(nil)
    }

    /// How far below `bar`'s top the plate of `caption`'s label may start under its thumbnail, `current` or not: at
    /// the top for a caption with no thumbnail.
    private func plateCeiling(under caption: Caption, on bar: BarLayout, current: Bool) -> CGFloat {
        guard bar.buttons.indices.contains(caption.index) else { return 0 }
        return environment.source.geometry.plateCeiling(
            underThumbnailWidth: bar.buttons[caption.index].frame.width, barHeight: bar.frame.height,
            screen: bar.screen.size, current: current)
    }

    /// `label` with its look from `source`, as the current space's or not, placed as high as the native caption sits
    /// in a bar this tall; a strip's drawn in `style`, with no pill, and it and a fallback's plate start no higher than
    /// `ceiling` below the bar's top. Nil when a strip's label can't be drawn: then macOS's caption shows rather than
    /// the fallback.
    private func dressed(
        _ label: MissionControlLabel, from source: LookSource, current: Bool, style: CaptionStrip.TextStyle?,
        ceiling: CGFloat
    ) -> MissionControlLabel? {
        var dressed = label
        let barTop = label.screen.minY
        switch source {
        case .strip(let strip):
            guard let style, let drawn = stripFace(for: label, strip: strip, style: style, ceiling: ceiling)
            else { return nil }
            dressed.strip = drawn.face
            dressed.lookOrigin = drawn.origin
        case .captured(let found):
            dressed.wear(found.look, current: current, barTop: barTop)
        case .riding(let found, let leaving, let strip):
            dressed.look = found.look.variant(current: current)
            let landing = strip.flatMap { strip in
                style.map { strip.landing(underThumbnailAt: label.centre.x,
                                          inkOffset: stripNames.ink(of: label.covers, style: $0).offset) }
            }
            dressed.lookOrigin = dressed.look.map {
                Self.rideEnd(of: $0, leaving: leaving, centre: label.centre, landing: landing, barTop: barTop)
            }
        case .fallback(let fallback):
            guard let fallback, let style else { break }
            let placed = fallbackPlate(for: label, fallback: fallback, style: style, ceiling: ceiling)
            dressed.plate = placed.plate
            dressed.lookOrigin = placed.origin
        case .awaited:
            break
        }
        return dressed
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
    /// space of the thumbnail the host has selected on `measured`, the bar as it reported it, or without a
    /// selection macOS's current spaces. Told by space, as a bar drawn where a desktop is being removed has its
    /// places renumbered. A selection whose space isn't known has no pill.
    static func isCurrent(
        _ caption: Caption, selected: Int?, on measured: BarLayout, currentSpaceIDs: Set<String>
    ) -> Bool {
        guard let selected else { return currentSpaceIDs.contains(caption.spaceID) }
        return measured.spaceIDs.indices.contains(selected) && measured.spaceIDs[selected] == caption.spaceID
    }

    static func label(
        for caption: Caption, centre: CGPoint, screen: CGRect, look: NativeCaptionLook.Variant?
    ) -> MissionControlLabel {
        var label = MissionControlLabel(
            name: caption.name, covers: caption.covers, maxWidth: caption.maxWidth,
            colorHex: caption.colorHex, centre: centre, screen: screen, look: look)
        label.key = caption.spaceID
        return label
    }
}

private extension MissionControlLabel {

    /// Takes `look`, as the current space's or not, placed under whichever thumbnail the native caption was found
    /// under, as far below `barTop` as it was found.
    mutating func wear(_ look: NativeCaptionLook, current: Bool, barTop: CGFloat) {
        self.look = look.variant(current: current)
        lookOrigin = self.look.map { CGPoint(x: centre.x + $0.frame.minX, y: barTop + $0.top) }
    }
}
