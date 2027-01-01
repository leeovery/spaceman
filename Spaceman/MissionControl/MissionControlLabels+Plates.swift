//
//  MissionControlLabels+Plates.swift
//  Spaceman
//
//  The native look on a host whose labels are plates: each row's band captured once a session, at rest, and the
//  plates its labels wear cut from it.
//

import AppKit
import os

extension MissionControlLabels {

    /// A row to capture: its display, its captions as laid out, its place among the bands kept, what its screen shows
    /// and the band kept over that, which a capture that looks the same leaves in use.
    struct BandJob {
        let displayID: CGDirectDisplayID
        let captions: CaptionRow
        let row: PlateLooks.Row
        let background: String
        let held: CaptionBand?
    }

    /// What capturing a row brought back: its band, or why there is none; whether the band held `holds` against it;
    /// when its shot was asked for and came back (system uptime), nil where none did; and how long the band took to
    /// make, in ms.
    struct BandShot {
        var band: Result<CaptionBand, UnreadableBand>
        var holds = false
        var asked: TimeInterval?
        var taken: TimeInterval?
        var built: Double = 0
    }

    /// Captures each job's row off the main thread and hands the shots, in the jobs' order, to the completion on the
    /// main thread.
    typealias BandCapturing = ([BandJob], @escaping @Sendable ([BandShot]) -> Void) -> Void

    /// How far above and below a row's plates the screen is captured.
    private static let captureMargin: CGFloat = 2

    static func captureBands(_ jobs: [BandJob], then done: @escaping @Sendable ([BandShot]) -> Void) {
        Task.detached(priority: .userInitiated) {
            var shots: [BandShot] = []
            for job in jobs { shots.append(await capture(job)) }
            DispatchQueue.main.async { [shots] in done(shots) }
        }
    }

    private static func capture(_ job: BandJob) async -> BandShot {
        let captions = job.captions
        let top = max(captions.baseline + captions.shape.top - RowPlates.edgeFade - captureMargin, 0).rounded(.down)
        let bottom = (captions.baseline + captions.shape.bottom + captureMargin).rounded(.up)
        let region = CGRect(x: 0, y: top, width: captions.screen.width, height: bottom - top)
        guard let shot = await MissionControlCaptionLook.shoot(
            displayID: job.displayID, screen: captions.screen, sourceRect: region)
        else { return BandShot(band: .failure(UnreadableBand(why: "no screenshot came back"))) }
        let building = ContinuousClock.now
        let band = Result { try CaptionBand(of: captions, in: shot.image, top: top, scale: shot.scale) }
            .mapError { $0 as? UnreadableBand ?? UnreadableBand(why: "\($0)") }
        let holds = (try? band.get()).flatMap { fresh in job.held.map { $0.looksLike(fresh) } } ?? false
        if MissionControlCaptionLook.isDebugging {
            saveDebugImages(shot.image, band: try? band.get(), name: "display-\(job.displayID)-row-\(job.row.height)")
        }
        return BandShot(band: band, holds: holds, asked: shot.asked, taken: shot.taken,
                        built: (ContinuousClock.now - building) / .milliseconds(1))
    }

    /// Writes a capture and the band made of it to Spaceman's caches folder.
    private static func saveDebugImages(_ shot: CGImage, band: CaptionBand?, name: String) {
        guard let folder = MissionControlCaptionLook.debugFolder() else { return }
        MissionControlCaptionLook.write(shot, to: folder.appendingPathComponent("\(name).png"))
        if let image = band?.pixels.image {
            MissionControlCaptionLook.write(image, to: folder.appendingPathComponent("\(name)-band.png"))
        }
    }

    // MARK: - Capturing

    /// Captures each of `bars`' rows not yet captured this session, the bars having rested: one capture at a time.
    func captureBandsIfDue(_ bars: [BarLayout]) {
        guard bandCapture == nil else { return }
        let due = bars.compactMap { bar -> (bar: BarLayout, captions: CaptionRow, row: PlateLooks.Row)? in
            guard let captions = captionRow(of: bar) else { return nil }
            let row = plates.row(of: bar)
            return plates.takeTurn(at: row) ? (bar, captions, row) : nil
        }
        guard !due.isEmpty else { return }
        let backgrounds = environment.backgrounds()
        let jobs = due.map { bar, captions, row in
            let background = backgrounds[CaptionLooks.screenKey(bar.screen)] ?? ""
            let kept = plates.kept(of: row)
            return BandJob(displayID: bar.displayID, captions: captions, row: row, background: background,
                           held: kept?.background == background ? kept?.band : nil)
        }
        bandCapture = BandCapture()
        let owner = WeakOwner(self)
        environment.captureBands(jobs) { owner.labels?.finishBands(jobs, $0) }
    }

    /// `bar`'s captions as plates are cut for them, its shape the host's for its row: nil where its labels are boxes.
    func captionRow(of bar: BarLayout) -> CaptionRow? {
        environment.source.nativeLook.plates.flatMap { plates in
            plates.shape(bar).flatMap {
                CaptionRow(bar, shape: $0, baselineBelowCentre: plates.baselineBelowCentre)
            }
        }
    }

    /// Keeps the bands `shots` brought back of `jobs`, but for those shot after the bars began to move, or the session
    /// ended: whichever session it lands in, a band is of the bar at rest. A row whose band wasn't kept is captured
    /// again after another rest.
    private func finishBands(_ jobs: [BandJob], _ shots: [BandShot]) {
        let movedAt = bandCapture?.movedAt
        bandCapture = nil
        var changed: Set<String> = []
        for (job, shot) in zip(jobs, shots) {
            let outcome: String
            switch shot.band {
            case .failure(let unreadable): outcome = "none made: \(unreadable.why)"
            case .success where movedAt.map { shot.taken ?? .infinity > $0 } ?? false: outcome = "dropped: the bars had moved"
            case .success(let band):
                let kept = plates.take(band, of: job.row, over: job.background, holds: shot.holds)
                if kept { changed.insert(job.row.display) }
                outcome = (shot.holds ? "as the one kept" : "kept")
                    + String(format: ", its captions %.1f along from where they were laid out", band.along)
            }
            let line = String(format: "band of display %u's row %d tall, shot in %.0fms, made in %.0fms: %@",
                              job.displayID, job.row.height, ((shot.taken ?? 0) - (shot.asked ?? 0)) * 1000, shot.built,
                              outcome)
            record(line, at: shot.taken ?? environment.now())
            Self.log.log("\(line, privacy: .public)")
        }
        restingSince = environment.now()
        for info in environment.screens() where info.uuid != nil && changed.contains(PlateLooks.name(of: info)) {
            let name = PlateLooks.name(of: info)
            environment.kept.saveBands(plates.bands(of: name), name)
        }
    }

    /// Takes the bands read from disk at launch.
    func adoptBands(_ stored: [String: PlateLooks.ScreenBands]) {
        let taken = plates.adopt(stored)
        record("bands kept from before: \(taken) rows taken")
    }

    /// Notes in the recording each of `screens` showing another background than any of its bands was captured over, as
    /// `backgrounds` has it, with both.
    func recordBackgrounds(_ backgrounds: [String: String], on screens: [ScreenInfo]) {
        for info in screens {
            let kept = plates.bands(of: PlateLooks.name(of: info)).values.flatMap { $0 }.map(\.background)
            guard let now = backgrounds[CaptionLooks.screenKey(info.frame)], let last = kept.first, !kept.contains(now)
            else { continue }
            record("background changed on display \(info.displayID): from \(last) to \(now)")
        }
    }

    /// Takes in what the screens show after a switch of space with Mission Control open, as each space may have a
    /// wallpaper of its own: once this turn of the run loop is done, as the reading takes a few milliseconds.
    func readBackgroundsWhileOpen() {
        guard isTracking, labelStyle == .nativeLook, environment.source.nativeLook.plates != nil else { return }
        environment.onMain { [weak self] in
            guard let self, self.isTracking else { return }
            self.plates.show(self.environment.backgrounds(), on: self.environment.screens())
        }
    }

    // MARK: - Wearing

    /// Where `caption`'s label comes from, `worn` being its bar's plates: its plate, or a box with no band kept yet.
    static func lookSource(for caption: Caption, wearing worn: [String: NativeCaptionLook]) -> LookSource {
        worn[caption.spaceID].map { .captured(($0, true)) } ?? .fallback(nil)
    }
}

/// A capture of the rows' bands under way.
struct BandCapture {
    /// When a frame first found the bars moving, or not fully in, or the session ended, while it ran.
    private(set) var movedAt: TimeInterval?

    mutating func noteMotion(at time: TimeInterval) {
        movedAt = movedAt ?? time
    }
}
