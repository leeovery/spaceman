//
//  MissionControlLabels+Readings.swift
//  Spaceman
//
//  What each of the reader's readings tells the labels: a new measurement of the bars, with the thumbnails
//  sliding sideways or resizing under the pointer, and which expanded bars magnify.
//

import AppKit

extension MissionControlLabels {

    /// Takes in what the reader last learned: a new measurement of the bars, and when it read.
    func take(_ reading: BarReading) {
        if reading.layoutsVersion != layoutsVersion {
            layoutsVersion = reading.layoutsVersion
            logMismatch(reading.mismatch)
            if !reading.layouts.isEmpty {
                record("layout v\(reading.layoutsVersion): " + reading.layouts.map { bar in
                    String(format: "%d thumbnails h %.0f, first at %.0f, labels ", bar.buttons.count, bar.frame.height,
                           bar.buttons.first?.frame.midX ?? -1)
                        + bar.captions.map { "\($0.spaceID)@\(Int($0.centre.x.rounded()))" }.joined(separator: " ")
                }.joined(separator: " | "), at: reading.answered)
                restingLayouts = reading.layouts.map { $0.atRest() }
                followBarWatch(onto: watchedBar(among: restingLayouts))
                settleDrop(reading.layouts, answered: reading.answered)
                logOutcome("Spaces Bar found, \(reading.layouts.reduce(0) { $0 + $1.captions.count }) labels shown")
                for layout in reading.layouts {
                    if environment.source.geometry.showsThumbnails(layout) {
                        let centred = environment.source.geometry.centred(layout.atRest())
                        let key = BarKey.Layout(display: layout.displayID, count: layout.buttons.count)
                        expandedLayoutsByCount[key] = centred
                    } else {
                        namesRows[layout.displayID] = layout.atRest()
                    }
                }
                // The reader noticed the change as it began this reading.
                let changedAt = latestReadingTime > 0 ? (latestReadingTime + reading.time) / 2 : reading.time
                let growing = grow.flatMap { running in
                    reading.layouts.first {
                        $0.screen == running.screen && environment.source.geometry.showsThumbnails($0)
                    }
                }
                if let growing { followGrow(onto: growing, at: changedAt) }
                // Every other bar, another display's grow among them.
                let others = reading.layouts.filter { $0.screen != growing?.screen }
                noticeHiddenGrow(from: shownLayouts, to: others, at: changedAt)
                if !noticeDesktopsChange(from: shownLayouts, to: others, at: changedAt) {
                    noticeShift(from: shownLayouts, to: others, at: changedAt)
                }
                noteThumbnailsResizing(from: shownLayouts, to: reading.layouts)
                noteBarsMoving(from: shownLayouts, to: reading.layouts)
                shownLayouts = reading.layouts
            }
        }
        guard reading.answered != latestReadingTime else { return }
        previousReadingTime = latestReadingTime
        latestReadingTime = reading.answered
        latestReadingTaken = reading.time
        record((reading.barFrame.map { String(format: "dock bar y %.1f h %.0f", $0.minY, $0.height) } ?? "dock no bar")
               + String(format: ", asked %.4f, requested %.4f", reading.time, reading.requested)
               + reading.layouts.filter(magnification.follows).map { ", " + Self.thumbnailFrames(of: $0) }.joined(),
               at: reading.answered)
    }

    /// Thumbnails still resizing under the pointer, as followed: a capture waits for them to settle, or the
    /// plate it takes lands off the caption, and a strip's capture, or the line it measures does.
    private func noteThumbnailsResizing(from old: [BarLayout], to new: [BarLayout]) {
        let resizing = new.contains { bar in
            magnification.follows(bar)
                && old.first { $0.screen == bar.screen }.map { bar.thumbnailsMoved(since: $0) } == true
        }
        guard resizing else { return }
        noteMotion()
        thumbnailsResizedAt = environment.now()
    }

    /// Bars reported away from where they were last, as when the host moves one a little within `restSlack` of fully
    /// in: a strip's capture under way may have caught them moving, and the next waits for them to be still again.
    private func noteBarsMoving(from old: [BarLayout], to new: [BarLayout]) {
        let moving = new.contains { bar in
            old.first { $0.screen == bar.screen }.map { !$0.isWhereMeasured(now: bar.frame) } == true
        }
        guard moving else { return }
        barMotionCount &+= 1
        stillSince = nil
    }

    /// Learns, each frame, which expanded bars magnify from the reader's latest report of them, while nothing
    /// but the pointer moves their thumbnails: no grow, slide, zoom, drag, desktop coming or going, swipe,
    /// press, as for a window dragged onto the bar, or bar off its place.
    func learnMagnification(from reading: BarReading, at time: TimeInterval) {
        guard grow == nil, pendingGrow == nil, slide == nil, zoom == nil, drag == nil, reflow == nil,
              pendingChange == nil, swipe.state == .idle, swipe.pressedAt == nil, retraction <= 0
        else {
            magnification.interrupt()
            return
        }
        for layout in reading.layouts {
            guard let learned = magnification.learn(
                from: layout, read: reading.time, pointer: pointer?.point, at: time)
            else { continue }
            let found = "Spaces Bar on display \(layout.displayID) with \(layout.buttons.count) thumbnails "
                + (learned == .magnifies ? "magnifies" : "doesn't magnify")
            let labelling = learned == .magnifies ? "only the hovered one" : "every thumbnail"
            Self.log.log("\(found, privacy: .public): labelling \(labelling, privacy: .public)")
            record(found, at: time)
            environment.kept.saveMagnification(magnification.kept)
        }
    }

    /// The host reports the expanded thumbnails of a bar at their new places as they start sliding sideways, each bar
    /// told against the one on its display: with two displays the first bar listed may be the other display's.
    private func noticeShift(from old: [BarLayout], to new: [BarLayout], at time: TimeInterval) {
        for after in new {
            guard let before = old.first(where: { $0.screen == after.screen }) else { continue }
            noticeShift(from: before, to: after, at: time)
        }
    }

    /// One bar's thumbnails reported slid from `before` to `after`: slide the labels there on the host's timing, from
    /// where they are now, where its shift is replayed, or hide them for it where it is hidden. How far they slid, if
    /// they did.
    @discardableResult
    private func noticeShift(from before: BarLayout, to after: BarLayout, at time: TimeInterval) -> CGFloat? {
        let running = shift.flatMap { $0.screen == after.screen ? $0.slide : nil }
        guard let dx = Self.sidewaysShift(from: before, to: after, byThumbnails: magnification.follows(after)),
              abs(dx) > 0.5
        else {
            if running != nil, before.frame != after.frame { shift = nil }
            return nil
        }
        // A slide still running leaves the labels short of the places it was taking them to.
        let left = running.map { $0.offset(at: time) } ?? 0
        let answer = environment.source.motion.shift
        shift = answer?.timing.map { timing in
            (after.screen, TimedShift(timing: timing, reference: time, from: left - dx))
        }
        hides.add(for: answer?.span, from: time, on: after.screen)
        record(Self.noted(String(format: "shift %.1f", dx), answer), at: time)
        return dx
    }

    /// The host reporting the thumbnails of the bar a replayed grow takes there, `reported`: the first report, as the
    /// names switch to thumbnails, gives the grow its places. A later one with the strip slid sideways, as the pointer
    /// leaving an off-centre strip mid-grow has WindowManager report it centred, starts the shift's replay over the
    /// grow: the grow keeps its course, carried along by the slide, rather than turned to the strip's new places.
    private func followGrow(onto reported: BarLayout, at time: TimeInterval) {
        guard var running = grow else { return }
        if let before = shownLayouts.first(where: { $0.screen == reported.screen }),
           environment.source.geometry.showsThumbnails(before),
           let dx = noticeShift(from: before, to: reported, at: time) {
            running.from = running.from.offsetBy(dx: dx)
            running.to = running.to.offsetBy(dx: dx)
        }
        var to = reported.atRest()
        to.captions = running.to.captions.count == to.captions.count ? to.captions : running.to.captions
        running.to = to
        grow = running
    }

    /// The host reports a bar of names grown into thumbnails, or a bar first seen already grown, as when the pointer
    /// sat in the names' band as Mission Control opened: where its grow is hidden, or its start is, hide that bar's
    /// screen's labels for it from when the reader noticed, the whole grow long, shorter onto thumbnails that magnify,
    /// known to or reported magnified; a replay starting cuts it short (`startGrowIfDue`). WindowManager's
    /// Accessibility switches in one step 27-41ms after the pointer enters, before anything moves on screen, so the
    /// labels stay on the names until then.
    private func noticeHiddenGrow(from old: [BarLayout], to new: [BarLayout], at time: TimeInterval) {
        let answer = environment.source.motion.grow, geometry = environment.source.geometry
        let hidden = answer?.timing?.hidden
        guard answer?.span != nil || hidden != nil else { return }
        for bar in new where geometry.showsThumbnails(bar) {
            if let before = old.first(where: { $0.screen == bar.screen }), geometry.showsThumbnails(before) { continue }
            let magnifies = magnification.magnifies(bar) || magnification.showsMagnification(bar)
            hides.add(for: answer?.span ?? hidden?.span(magnifies: magnifies), from: time, on: bar.screen)
            record("grow (hidden)", at: time)
        }
    }

    /// How far every caption of a bar moved sideways between two measurements of the same bar, or nil
    /// if they didn't all move together.
    static func uniformShift(from old: [CGPoint], to new: [CGPoint]) -> CGFloat? {
        guard !old.isEmpty, old.count == new.count else { return nil }
        let dx = new[0].x - old[0].x
        let together = zip(old, new).allSatisfy { abs(($1.x - $0.x) - dx) <= 1 && abs($1.y - $0.y) <= 1 }
        return together ? dx : nil
    }

    /// How far a bar's thumbnails slid sideways together between two measurements of it, or nil. Judged on
    /// the thumbnails themselves `byThumbnails`, for a bar whose thumbnails resize under the pointer: there a
    /// lone caption moving tells nothing. Otherwise on the captions.
    static func sidewaysShift(from old: BarLayout, to new: BarLayout, byThumbnails: Bool) -> CGFloat? {
        if byThumbnails { return new.thumbnailShift(since: old) }
        guard old.frame == new.frame else { return nil }
        return uniformShift(from: old.captions.map(\.centre), to: new.captions.map(\.centre))
    }
}
