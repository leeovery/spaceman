//
//  ScreenCorrection.swift
//  Spaceman
//
//  Where the labels go once what the screen shows of the names row is set against the motion model, for the motions
//  the model can't know WindowManager will make: a close it leaves at rest while the fingers move, and a fast open's
//  stiffer finish (`tools/measure/notes/macos27-bar.md`, section 7).
//

import Foundation

/// The motion model's place for the labels, corrected by what the screen showed of the names row, frame by frame.
///
/// The stream sends a frame only when the screen changes, so the latest sighting stands, the row still where it
/// showed, until a newer one: the bar sits still for seconds before a close. Its caller corrects nothing once the
/// stream has stopped. Every rule sets the screen against the model only at the time the screen showed it: a sighting
/// against the model at its display time; one with none newer `standsAfter` on, the row still, against the model
/// `standsAfter` before now, the latest the screen surely had it. And every rule allows the screen a frame behind the
/// model, the timing between the two being no finer: how far the model was past the screen is how far it was from
/// anywhere the model was in the frame before, nothing within it. Without the model's place a frame before, nothing
/// is set against it.
/// - **Held at rest:** closing, the screen has the row at rest and still, within `restSlack`, while the model a frame
///   before then was more than `disagreement` off it: an untracked close, WindowManager leaving the row at rest as the
///   fingers move. The labels stay where they are. Once the fingers are up, a hold lasts no more than `holdFor` after
///   the model's motion was released, the lift or a keyboard close's start: a row still at rest then, as a stream
///   stalled on it would show, has the close from rest replayed from now.
/// - **Replayed:** after such a hold, closing, the screen shows the row `restSlack` or more off rest while the model
///   was more than `disagreement` past it then, and `replayClear` or more with the fingers down: the close
///   WindowManager plays from rest begun. It is replayed from rest, released when it would have reached that
///   sighting by its display time, so backdated however late it showed, and stands for the rest of the close. With
///   the fingers up, a frame the finder can't read straight after the hold has the row gone past where its captions
///   read, `NamesRowFinder.captionsReadTo`, as three of section 7's six untracked closes first showed: the replay
///   reaches that by its display time, and the first frame read after it may release it earlier, never later. With
///   the fingers down such a frame keeps the hold. A row that leaves rest with the model is no replay: the labels go
///   back onto the model.
/// - **Agreeing:** the screen moves and is within `disagreement` of the model: the labels go back onto the model.
/// - **Drifting:** both move, more than `disagreement` apart, the same way as at the sighting before: the labels go
///   that far off the model, as a fast open's stiffer finish leaves it behind, never past rest or gone. One sighting
///   apart is no drift: WindowManager holding the row shows one move short of the model's before it stops.
/// - Otherwise the model. A row the screen shows still mid-way, as WindowManager drawing a frame twice, corrects
///   nothing: only the row at rest is held.
///
/// The labels never step back against the model's way: held, or ahead of the model on its way, as a correction or the
/// replay may leave them, they wait for it. Moving onto a correction or back off it, they go no further a frame than
/// the model does and `maxStep` more its way, and `maxStep` the other; agreeing, they go onto the model at once.
struct ScreenCorrection {

    /// How far apart the screen and the model must be for the screen to win, in points.
    static let disagreement: CGFloat = 3
    /// How near rest the screen must show the row for it to be at rest, in points; as far off it shows it begun.
    static let restSlack: CGFloat = 1
    /// How far two sightings must be apart to show the row moving, in points: the film moves it in half points.
    static let movedSlack: CGFloat = 0.25
    /// How far past the screen the model must be, the fingers down, for a close leaving the hold to be the one
    /// WindowManager plays by itself rather than the row taking the fingers, in points.
    static let replayClear: CGFloat = 8
    /// The most the labels move off the model's own motion in one frame, in points.
    static let maxStep: CGFloat = 4
    /// How long after a sighting with none newer the row is taken to be still: a refresh and a half at 60Hz, so a
    /// frame late is no stop.
    static let standsAfter: TimeInterval = 0.025
    /// How long after the motion's release, the fingers up, the labels are held at rest: untracked closes started up
    /// to 62ms after the lift (section 7), and their first moved frame comes a frame or two after.
    static let holdFor: TimeInterval = 0.15
    /// How long sightings and the model's places are kept, the latest sighting whatever its age.
    static let kept: TimeInterval = 0.25

    /// What the correction does to a frame.
    enum Outcome: Equatable {
        /// The model's place stands.
        case model
        /// The labels go here, as a retraction.
        case at(CGFloat)
        /// The close is replayed on this slide.
        case replay(TimedSlide)
    }

    /// The model's place for the labels in one frame.
    struct Model {
        /// Its retraction in the frame reaching the screen at `frameTime`.
        let place: CGFloat
        let frameTime: TimeInterval
        /// Whether it takes the bar off the screen.
        let closing: Bool
        /// When the motion was released, the fingers up; nil while they are down, the model following them.
        let released: TimeInterval?

        var fingersDown: Bool { released == nil }
    }

    /// How far the labels rise as the bar goes, in points: the names row's travel.
    let travel: CGFloat
    /// The close the host plays from rest, replayed once an untracked one shows it moving.
    let close: MotionTiming?

    /// The sightings, latest last: when shown, and the bar's retraction then, nil where the frame couldn't tell.
    private var sightings: [(shown: TimeInterval, retraction: CGFloat?)] = []
    /// The model's place at each frame's time, latest last.
    private var models: [(time: TimeInterval, retraction: CGFloat)] = []
    /// The last frame's model place, and where the labels went.
    private var last: (model: CGFloat, placed: CGFloat)?
    /// Whether the last frame held the labels, the screen having the row at rest.
    private(set) var held = false
    /// The close replayed after a hold, once the screen showed it moving.
    private(set) var replay: TimedSlide?
    /// When the frame the finder couldn't read showed, for a replay that frame started: the first frame read after it
    /// may release the replay earlier.
    private var replayedUnread: TimeInterval?

    init(travel: CGFloat, close: MotionTiming?) {
        self.travel = travel
        self.close = close
    }

    /// Takes in what the screen showed: sightings older than `kept` are dropped but the newest of them, the row at rest
    /// a long while before a close.
    mutating func note(_ sighting: BarSighting) {
        sightings.append((sighting.shown, sighting.offset.map { -$0 / travel }))
        if let newestOld = sightings.lastIndex(where: { sighting.shown - $0.shown > Self.kept }) {
            sightings.removeFirst(newestOld)
        }
    }

    /// Forgets where the labels went, the hold and the replay, for a motion the model starts after a pause: what the
    /// screen showed stands.
    mutating func resume() {
        last = nil
        held = false
        replay = nil
    }

    /// Where the labels go for `model`, `now` the time the frame is made.
    mutating func correct(_ model: Model, now: TimeInterval) -> Outcome {
        models.append((model.frameTime, model.place))
        models.removeAll { model.frameTime - $0.time > Self.kept }
        if !model.closing { replay = nil }
        if replay == nil { replayedUnread = nil }
        firmUpReplay()
        if let replay { return following(replay, at: model.frameTime) }
        let rule = rule(for: model, now: now)
        held = rule == .hold
        switch rule {
        case .replay(let slide):
            replay = slide
            replayedUnread = sightings.last.flatMap { $0.retraction == nil ? $0.shown : nil }
            return following(slide, at: model.frameTime)
        case .hold:
            return placed(min(max(last?.placed ?? model.place, 0), 1), model: model.place)
        case .agree:
            return placed(waiting(for: model.place), model: model.place)
        case .drift(let target):
            return slewed(model.place, toward: target)
        case .none:
            return slewed(model.place, toward: waiting(for: model.place))
        }
    }

    private enum Rule: Equatable {
        case none
        case hold
        case agree
        case drift(CGFloat)
        case replay(TimedSlide)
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
        return Screen(at: at, shown: latest.shown, asOf: max(latest.shown, now - Self.standsAfter), moving: moving,
                      before: before)
    }

    private struct Screen {
        let at: CGFloat
        let shown: TimeInterval
        let asOf: TimeInterval
        let moving: Bool
        let before: (shown: TimeInterval, at: CGFloat)?
    }

    /// How far the model was past the screen when it showed the row `at`, at `shown`, in points, the screen allowed a
    /// frame behind: nothing while the row is anywhere the model was in the frame before; nil without the model's
    /// place a frame before. The screen trails the model by up to a frame, as a keyboard close's start, taken between
    /// two readings, and a swipe's fitted lag leave it, so a fast close is that far behind it with nothing amiss. The
    /// model's place at the last frame at or before `shown`, what the screen had drawn then, is always in that span,
    /// so a time between frames credits the screen with nothing it hasn't drawn.
    private func past(_ at: CGFloat, shownAt shown: TimeInterval) -> CGFloat? {
        guard models.count > 1 else { return nil }
        let refresh = models[models.count - 1].time - models[models.count - 2].time
        guard let then = model(at: shown), let frameBefore = model(at: shown - refresh) else { return nil }
        let nearest = min(max(at, min(then, frameBefore)), max(then, frameBefore))
        return (nearest - at) * travel
    }

    /// Which rule what the screen shows brings in, the model having the labels at `model` this frame.
    private func rule(for model: Model, now: TimeInterval) -> Rule {
        if held, model.closing, let latest = sightings.last, latest.retraction == nil {
            return unreadAfterHold(shownAt: latest.shown, model: model)
        }
        guard let screen = screen(now: now), let past = past(screen.at, shownAt: screen.asOf) else { return .none }
        if model.closing, !screen.moving, abs(screen.at) * travel < Self.restSlack, past > Self.disagreement {
            guard let released = model.released, now - released > Self.holdFor, let close else { return .hold }
            return .replay(TimedSlide(timing: close, reference: now, from: 0, to: 1))
        }
        let begun = screen.at * travel >= Self.restSlack
        let clear = past > Self.disagreement && (!model.fingersDown || past >= Self.replayClear)
        if held, model.closing, begun, clear, let close {
            return .replay(Self.backdated(close, reaching: screen.at, shownAt: screen.shown))
        }
        guard screen.moving else { return .none }
        if abs(past) <= Self.disagreement { return .agree }
        let pastBefore = screen.before.flatMap { self.past($0.at, shownAt: $0.shown) }
        let drifting = pastBefore.map { $0 * past > 0 && abs($0) > Self.disagreement } == true
        let modelMoved = last.map { abs(model.place - $0.model) > 1e-6 } ?? false
        return drifting && modelMoved ? .drift(min(max(model.place - past / travel, 0), 1)) : .none
    }

    /// The rule for a frame the finder couldn't read after a hold. The fingers up, the row has gone past where its
    /// captions read, and the close is replayed to have reached that when the frame showed. The fingers down, the row
    /// may be leaving rest with them: the hold stands.
    private func unreadAfterHold(shownAt shown: TimeInterval, model: Model) -> Rule {
        guard !model.fingersDown else { return .hold }
        guard let close else { return .none }
        return .replay(Self.backdated(close, reaching: NamesRowFinder.captionsReadTo / travel, shownAt: shown))
    }

    /// A replay an unread frame started, released earlier if the first frame read after it shows the close further
    /// on than it had it: never later.
    private mutating func firmUpReplay() {
        guard let unread = replayedUnread, let replay else { return }
        guard let seen = sightings.first(where: { $0.shown > unread && $0.retraction != nil }),
              let at = seen.retraction else { return }
        replayedUnread = nil
        let firmed = Self.backdated(replay.timing, reaching: at, shownAt: seen.shown)
        if firmed.reference < replay.reference { self.replay = firmed }
    }

    /// `replay`'s place at `frameTime`, the labels waiting where they are while it hasn't reached them.
    private mutating func following(_ replay: TimedSlide, at frameTime: TimeInterval) -> Outcome {
        let place = replay.retraction(at: frameTime)
        guard let ahead = last?.placed, ahead > place else {
            last = (place, place)
            return .replay(replay)
        }
        last = (place, ahead)
        return .at(ahead)
    }

    /// The labels at `place`, the model having them at `model`.
    private mutating func placed(_ place: CGFloat, model: CGFloat) -> Outcome {
        last = (model, place)
        return abs(place - model) < 1e-6 ? .model : .at(place)
    }

    /// `target`, the labels moving there from where they were no further than the model's own move to `model` and
    /// `maxStep` more its way, and `maxStep` the other.
    private mutating func slewed(_ model: CGFloat, toward target: CGFloat) -> Outcome {
        let from = last?.placed ?? model
        let move = model - (last?.model ?? model)
        let step = Self.maxStep / travel
        let low = move < 0 ? from + move - step : from - step
        let high = move > 0 ? from + move + step : from + step
        return placed(min(max(target, low), high), model: model)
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

    /// The close on `timing` from rest, released so that it reaches `screen` at `shown`.
    static func backdated(_ timing: MotionTiming, reaching screen: CGFloat, shownAt shown: TimeInterval) -> TimedSlide {
        let fraction = min(max(screen, 0), 1)
        return TimedSlide(timing: timing, reference: shown - timing.time(toReach: fraction), from: 0, to: 1)
    }
}
