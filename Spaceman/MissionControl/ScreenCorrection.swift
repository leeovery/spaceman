//
//  ScreenCorrection.swift
//  Spaceman
//
//  Where the labels go once what the screen shows of the names row is set against the motion model, for the motions
//  the model can't know WindowManager will make: a close it leaves at rest while the fingers move, or plays at its own
//  pace, and a fast open's stiffer finish (`tools/measure/notes/macos27-bar.md`, section 7).
//

import Foundation

/// The motion model's place for the labels, corrected by what the screen showed of the names row, frame by frame.
///
/// Closing, the labels are kept on a leash: where the model has them, but never more than `leashAbove` above the
/// latest sighting, where they would uncover the names, nor more than `leashBelow` below it. Set against 48 filmed
/// closes, that left the labels over 5pt off the row in 6% of frames where the model alone left them so in 16%: 8%
/// of untracked swipe closes, where WindowManager leaves the row at rest while the fingers move, against 42%.
/// - **Still at rest:** the latest sighting within `stillSlack` of the one before and `restSlack` of rest, the labels
///   go no more than `stillAbove` above it, so a row left at rest while the fingers move uncovers no captions. Only at
///   rest: WindowManager holding the row mid-close, a keyboard close's labels so held came out further off.
/// - **Unreadable:** a frame the finder can't read, the row last read over `pastReachFrom` up, has the row gone past
///   the captions' reach, `NamesRowFinder.captionsReadTo`, in a refresh: the labels go no lower than `pastReachFloor`,
///   that reach less `leashBelow`, and as high as the model takes them. Read nearer rest, the frame is the captions
///   covered, by the pointer or a pill, and leaves the model alone.
/// - **Stale:** a sighting with none newer for longer than `freshFor`, the stream stalled, leaves the model alone, so a
///   stalled stream never pins the labels.
///
/// Opening or springing back, the latest sighting stands, the row where it showed, until a newer one. Every rule sets
/// the screen against the model only at the time the screen showed it: a sighting against the model at its display
/// time; one with none newer `standsAfter` on, the row still, against the model `standsAfter` before now, the latest
/// the screen surely had it.
/// And every rule allows the screen a frame behind the model, the timing between the two being no finer: how far the
/// model was past the screen is how far it was from anywhere the model was in the frame before, nothing within it.
/// Without the model's place a frame before, nothing is set against it.
/// - **Agreeing:** the screen moves and is within `disagreement` of the model: the labels go back onto the model.
/// - **Drifting:** both move, more than `disagreement` apart, the same way as at the sighting before: the labels go
///   that far off the model, as a fast open's stiffer finish leaves it behind, never past rest or gone. One sighting
///   apart is no drift: WindowManager holding the row shows one move short of the model's before it stops.
/// - Otherwise the model. A row the screen shows still mid-way, as WindowManager drawing a frame twice, corrects
///   nothing.
///
/// Opening, the labels never step back against the model's way: ahead of the model on its way, as a correction may
/// leave them, they wait for it. Moving onto a correction or back off it, they go no further a frame than the model
/// does and `maxStep` more its way, and `maxStep` the other; agreeing, they go onto the model at once.
struct ScreenCorrection {

    /// How far above the latest sighting the labels may go, closing, in points: further, they uncover the names.
    static let leashAbove: CGFloat = 2
    /// How far below the latest sighting the labels may go, closing, in points.
    static let leashBelow: CGFloat = 4
    /// How far above a row still at rest the labels may go, closing, in points.
    static let stillAbove: CGFloat = 0.5
    /// How far apart two sightings may be for the row to be still, in points.
    static let stillSlack: CGFloat = 0.3
    /// How near rest a sighting must show the row for it to be at rest, in points.
    static let restSlack: CGFloat = 1
    /// The most the names row moves in a refresh as it closes, in points: every close peaks about 400pt/s, 6.7pt a
    /// refresh at 60Hz, rounded up for a refresh drawn a little late.
    static let closingStep: CGFloat = 8
    /// How far up the row must have been last read for a frame that can't be read to have it gone past the captions'
    /// reach, in points: within a refresh's closing step of that reach.
    static let pastReachFrom = NamesRowFinder.captionsReadTo - closingStep
    /// The lowest the labels go, closing, while the row is past the captions' reach, in points.
    static let pastReachFloor = NamesRowFinder.captionsReadTo - leashBelow
    /// How long a sighting with none newer leashes the labels: three refreshes at 60Hz. The stream sends a frame
    /// every refresh it runs, complete or idle, and the recordings' tallies show at most three apart.
    static let freshFor: TimeInterval = 0.05
    /// How far apart the screen and the model must be for the screen to win, in points.
    static let disagreement: CGFloat = 3
    /// How far two sightings must be apart to show the row moving, in points: the film moves it in half points.
    static let movedSlack: CGFloat = 0.25
    /// The most the labels move off the model's own motion in one frame, in points.
    static let maxStep: CGFloat = 4
    /// How long after a sighting with none newer the row is taken to be still: a refresh and a half at 60Hz, so a
    /// frame late is no stop.
    static let standsAfter: TimeInterval = 0.025
    /// How long sightings and the model's places are kept, the latest sighting whatever its age.
    static let kept: TimeInterval = 0.25

    /// What the correction does to a frame.
    enum Outcome: Equatable {
        /// The model's place stands.
        case model
        /// The labels go here, as a retraction, eased off the model as the screen shows an open going.
        case eased(CGFloat)
        /// The labels go here, as a retraction, the model's place for a close kept within reach of the screen.
        case leashed(CGFloat)
    }

    /// The model's place for the labels in one frame.
    struct Model {
        /// Its retraction in the frame reaching the screen at `frameTime`.
        let place: CGFloat
        let frameTime: TimeInterval
        /// Whether it takes the bar off the screen.
        let closing: Bool
    }

    /// How far the labels rise as the bar goes, in points: the names row's travel.
    let travel: CGFloat

    /// The sightings of complete frames, latest last: when shown, and the bar's retraction then, nil where the frame
    /// couldn't tell. An idle frame repeats the last, so the open's rules, which judge the row's moves, leave it out.
    private var sightings: [(shown: TimeInterval, retraction: CGFloat?)] = []
    /// The latest sighting, complete or idle, the leash's.
    private var latest: (shown: TimeInterval, retraction: CGFloat?)?
    /// The latest retraction a sighting could tell, however old.
    private var lastRead: CGFloat?
    /// The latest retraction a sighting before `latest` could tell, however old. An idle frame repeats the last
    /// complete one, so it is the one before whatever its kind.
    private var readBefore: CGFloat?
    /// The model's place at each frame's time, latest last.
    private var models: [(time: TimeInterval, retraction: CGFloat)] = []
    /// The last frame's model place, and where the labels went.
    private var last: (model: CGFloat, placed: CGFloat)?

    init(travel: CGFloat) {
        self.travel = travel
    }

    /// Takes in what the screen showed: complete frames' sightings older than `kept` are dropped but the newest.
    mutating func note(_ sighting: BarSighting) {
        let retraction = sighting.offset.map { -$0 / travel }
        readBefore = lastRead
        latest = (sighting.shown, retraction)
        if let retraction { lastRead = retraction }
        guard !sighting.idle else { return }
        sightings.append((sighting.shown, retraction))
        if let newestOld = sightings.lastIndex(where: { sighting.shown - $0.shown > Self.kept }) {
            sightings.removeFirst(newestOld)
        }
    }

    /// Forgets where the labels went, for a motion the model starts after a pause: what the screen showed stands.
    mutating func resume() {
        last = nil
    }

    /// Where the labels go for `model`, `now` the time the frame is made.
    mutating func correct(_ model: Model, now: TimeInterval) -> Outcome {
        models.append((model.frameTime, model.place))
        models.removeAll { model.frameTime - $0.time > Self.kept }
        if model.closing { return leashed(model.place, now: now) }
        switch rule(for: model, now: now) {
        case .agree:
            return eased(waiting(for: model.place), model: model.place)
        case .drift(let target):
            return slewed(model.place, toward: target)
        case .none:
            return slewed(model.place, toward: waiting(for: model.place))
        }
    }

    // MARK: Closing

    /// The model's place for a close, `model`, kept within `leash`'s reach.
    private mutating func leashed(_ model: CGFloat, now: TimeInterval) -> Outcome {
        let place = leash(now: now).map { min(max(model, $0.low), $0.high) } ?? model
        last = (model, place)
        return abs(place - model) < 1e-6 ? .model : .leashed(place)
    }

    /// Where the latest sighting lets the labels go, as retractions, `now`; nil where it lets them go anywhere.
    private func leash(now: TimeInterval) -> (low: CGFloat, high: CGFloat)? {
        guard let latest, now - latest.shown <= Self.freshFor else { return nil }
        if let read = latest.retraction {
            let above = isStillAtRest ? Self.stillAbove : Self.leashAbove
            return (read - Self.leashBelow / travel, read + above / travel)
        }
        guard let lastRead, lastRead * travel > Self.pastReachFrom else { return nil }
        return (Self.pastReachFloor / travel, .infinity)
    }

    /// Whether the latest sighting shows the row still at rest.
    private var isStillAtRest: Bool {
        guard let read = latest?.retraction, let readBefore else { return false }
        return abs(read - readBefore) * travel <= Self.stillSlack && abs(read) * travel < Self.restSlack
    }

    // MARK: Opening

    private enum Rule: Equatable {
        case none
        case agree
        case drift(CGFloat)
    }

    /// What the screen shows now, as far as it can tell: the latest sighting standing, the time the screen surely had
    /// it, whether it shows the row moving, and the sighting before it.
    private func screen(now: TimeInterval) -> Screen? {
        guard let latest = sightings.last, let at = latest.retraction else { return nil }
        let still = now - latest.shown > Self.standsAfter
        let before = sightings.dropLast().last.flatMap { sighting in
            sighting.retraction.map { (shown: sighting.shown, at: $0) }
        }
        let moving = !still && before.map { abs(at - $0.at) * travel > Self.movedSlack } == true
        return Screen(at: at, asOf: max(latest.shown, now - Self.standsAfter), moving: moving, before: before)
    }

    private struct Screen {
        let at: CGFloat
        let asOf: TimeInterval
        let moving: Bool
        let before: (shown: TimeInterval, at: CGFloat)?
    }

    /// How far the model was past the screen when it showed the row `at`, at `shown`, in points, the screen allowed a
    /// frame behind: nothing while the row is anywhere the model was in the frame before; nil without the model's
    /// place a frame before. The screen trails the model by up to a frame, as a swipe's fitted lag leaves it, so a
    /// fast motion is that far behind it with nothing amiss. The model's place at the last frame at or before `shown`,
    /// what the screen had drawn then, is always in that span, so a time between frames credits the screen with
    /// nothing it hasn't drawn.
    private func past(_ at: CGFloat, shownAt shown: TimeInterval) -> CGFloat? {
        guard models.count > 1 else { return nil }
        let refresh = models[models.count - 1].time - models[models.count - 2].time
        guard let then = model(at: shown), let frameBefore = model(at: shown - refresh) else { return nil }
        let nearest = min(max(at, min(then, frameBefore)), max(then, frameBefore))
        return (nearest - at) * travel
    }

    /// Which rule what the screen shows brings in, the model having the labels at `model` this frame.
    private func rule(for model: Model, now: TimeInterval) -> Rule {
        guard let screen = screen(now: now), screen.moving, let past = past(screen.at, shownAt: screen.asOf) else {
            return .none
        }
        if abs(past) <= Self.disagreement { return .agree }
        let pastBefore = screen.before.flatMap { self.past($0.at, shownAt: $0.shown) }
        let drifting = pastBefore.map { $0 * past > 0 && abs($0) > Self.disagreement } == true
        let modelMoved = last.map { abs(model.place - $0.model) > 1e-6 } ?? false
        return drifting && modelMoved ? .drift(min(max(model.place - past / travel, 0), 1)) : .none
    }

    /// The labels at `place`, the model having them at `model`.
    private mutating func eased(_ place: CGFloat, model: CGFloat) -> Outcome {
        last = (model, place)
        return abs(place - model) < 1e-6 ? .model : .eased(place)
    }

    /// `target`, the labels moving there from where they were no further than the model's own move to `model` and
    /// `maxStep` more its way, and `maxStep` the other.
    private mutating func slewed(_ model: CGFloat, toward target: CGFloat) -> Outcome {
        let from = last?.placed ?? model
        let move = model - (last?.model ?? model)
        let step = Self.maxStep / travel
        let low = move < 0 ? from + move - step : from - step
        let high = move > 0 ? from + move + step : from + step
        return eased(min(max(target, low), high), model: model)
    }

    /// Where the labels go back to the model from: where they are, while the model is on its way to them, so labels
    /// a correction set ahead of it wait for it rather than step back; the model's place otherwise.
    private func waiting(for model: CGFloat) -> CGFloat {
        guard let last else { return model }
        return (model - last.model) * (last.placed - model) > 0 ? last.placed : model
    }

    /// The model's place at `time`, between the frames either side; nil before the first kept.
    private func model(at time: TimeInterval) -> CGFloat? {
        guard let first = models.first, time >= first.time else { return nil }
        guard let next = models.firstIndex(where: { $0.time >= time }) else { return models.last?.retraction }
        guard next > 0 else { return models[next].retraction }
        let from = models[next - 1], to = models[next]
        let share = CGFloat((time - from.time) / (to.time - from.time))
        return from.retraction + (to.retraction - from.retraction) * share
    }
}
