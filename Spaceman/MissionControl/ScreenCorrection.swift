//
//  ScreenCorrection.swift
//  Spaceman
//
//  Where the labels go once what the screen shows of the names row is set against the motion model, for the motions
//  the model can't know WindowManager will make: a close it leaves at rest while the fingers move, a hold around a
//  lift, and a fast open's stiffer finish (`tools/measure/notes/macos27-bar.md`, section 7).
//

import Foundation

/// The motion model's place for the labels, corrected by what the screen showed of the names row, frame by frame.
///
/// Each frame, the model's retraction is set against the latest sighting, the model taken at that sighting's display
/// time. A sighting reaches the tick about a frame after it was shown, so each rule assumes the bar on screen is
/// where it last showed it a frame later; one older than `staleAfter` corrects nothing.
/// - **Held:** two sightings in a row agree, the bar at rest or held, while the model is `disagreement` or more away
///   from them: the labels are held where the screen has the bar.
/// - **Moving after a hold, closing:** the screen shows the bar `moveSlack` further off than it held, an untracked
///   close begun: the host's close from rest is replayed from where it held, released when it would have reached the
///   sighting by its display time, so backdated by however late it showed. That replay stands for the rest of the
///   close: the spring tracks the screen from there, and WindowManager, drawing a frame twice now and then, would
///   otherwise read as holding the bar and pull the labels back.
/// - **Drifting:** both the screen and the model move, `disagreement` or more apart: the labels go that far off the
///   model, as a fast open's stiffer finish leaves it behind, never past rest or gone.
/// - Otherwise the model alone, which runs ahead of the screen by its own lag rather than a frame behind it; labels a
///   correction left ahead of it on its way wait there for it.
///
/// The labels never move further in a frame than the model does and `maxStep` more, onto a correction or back off
/// it; only the replay takes them straight to its place, and a motion that stops closing back to the model's.
struct ScreenCorrection {

    /// How far apart the screen and the model must be for the screen to win, in points.
    static let disagreement: CGFloat = 3
    /// How close two sightings must be to show the bar held, in points: the film moves it in half points.
    static let heldSlack: CGFloat = 0.25
    /// How far past where it was held the bar must show to have started moving, in points.
    static let moveSlack: CGFloat = 1
    /// The most the labels move off the model's own motion in one frame, in points.
    static let maxStep: CGFloat = 4
    /// The oldest a sighting may be at a frame's time to correct it: two frames at 60Hz, and a little more.
    static let staleAfter: TimeInterval = 0.04
    /// How long sightings and the model's places are kept, past any sighting still fresh.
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

    /// How far the labels rise as the bar goes, in points: the names row's travel.
    let travel: CGFloat
    /// The close the host plays from rest, replayed once an untracked one shows it moving.
    let close: MotionTiming?

    /// The sightings kept, latest last: when shown, and the bar's retraction then, nil where the frame couldn't tell.
    private var sightings: [(shown: TimeInterval, retraction: CGFloat?)] = []
    /// The model's place at each frame's time, latest last.
    private var models: [(time: TimeInterval, retraction: CGFloat)] = []
    /// The last frame's model place, and where the labels went.
    private var last: (model: CGFloat, placed: CGFloat)?
    /// Where the screen holds the bar while the labels are held to it.
    private(set) var held: CGFloat?
    /// The close replayed after a hold, once the screen showed it moving.
    private(set) var replay: TimedSlide?

    init(travel: CGFloat, close: MotionTiming?) {
        self.travel = travel
        self.close = close
    }

    /// Takes in what the screen showed.
    mutating func note(_ sighting: BarSighting) {
        sightings.append((sighting.shown, sighting.offset.map { -$0 / travel }))
        sightings.removeAll { sighting.shown - $0.shown > Self.kept }
    }

    /// Where the labels go in the frame reaching the screen at `frameTime`, the model having them at `model`,
    /// `closing` or not.
    mutating func correct(_ model: CGFloat, at frameTime: TimeInterval, closing: Bool) -> Outcome {
        models.append((frameTime, model))
        models.removeAll { frameTime - $0.time > Self.kept }
        if !closing, replay != nil {
            replay = nil
            last = nil
        }
        if let replay { return .replay(replay) }
        switch rule(for: model, at: frameTime, closing: closing) {
        case .replay(let slide):
            replay = slide
            held = nil
            return .replay(slide)
        case .hold(let screen):
            held = screen
            return slewed(model, toward: screen)
        case .drift(let target):
            held = nil
            return slewed(model, toward: target)
        case .model:
            held = nil
            return slewed(model, toward: waiting(for: model))
        }
    }

    private enum Rule {
        case model
        case hold(CGFloat)
        case drift(CGFloat)
        case replay(TimedSlide)
    }

    /// Which rule the latest sighting brings in, the model having the labels at `model` this frame.
    private func rule(for model: CGFloat, at frameTime: TimeInterval, closing: Bool) -> Rule {
        let seen = sightings.compactMap { sighting in sighting.retraction.map { (shown: sighting.shown, at: $0) } }
        guard let latest = seen.last, frameTime - latest.shown <= Self.staleAfter,
              let modelThen = self.model(at: latest.shown)
        else { return .model }
        if let hold = held, closing, (latest.at - hold) * travel >= Self.moveSlack, let close {
            return .replay(Self.backdated(close, from: hold, reaching: latest.at, shownAt: latest.shown))
        }
        guard let before = seen.dropLast().last?.at else { return .model }
        let screenMoved = abs(latest.at - before) * travel > Self.heldSlack
        let apart = abs(latest.at - modelThen) * travel > Self.disagreement
        if !screenMoved, apart { return .hold(latest.at) }
        let modelMoved = last.map { abs(model - $0.model) > 1e-6 } ?? false
        guard screenMoved, modelMoved, apart else { return .model }
        return .drift(min(max(model + latest.at - modelThen, 0), 1))
    }

    /// Where the labels go back to the model from: where they are, while the model is on its way to them, so labels
    /// a correction set ahead of it wait for it rather than step back; the model's place otherwise.
    private func waiting(for model: CGFloat) -> CGFloat {
        guard let last else { return model }
        return (model - last.model) * (last.placed - model) > 0 ? last.placed : model
    }

    /// `target`, the labels moving there from where they were no further than the model's own move to `model` and
    /// `maxStep` more.
    private mutating func slewed(_ model: CGFloat, toward target: CGFloat) -> Outcome {
        let from = last?.placed ?? model
        let reach = abs(model - (last?.model ?? model)) + Self.maxStep / travel
        let placed = min(max(target, from - reach), from + reach)
        last = (model, placed)
        return abs(placed - model) < 1e-6 ? .model : .at(placed)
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

    /// The close on `timing` from `hold` off the screen, released so that it reaches `screen` at `shown`.
    static func backdated(
        _ timing: MotionTiming, from hold: CGFloat, reaching screen: CGFloat, shownAt shown: TimeInterval
    ) -> TimedSlide {
        let fraction = min(max((screen - hold) / max(1 - hold, 1e-6), 0), 1)
        return TimedSlide(timing: timing, reference: shown - timing.time(toReach: fraction), from: hold, to: 1)
    }
}
