//
//  ScreenCorrection.swift
//  Spaceman
//
//  Where the labels go once what the screen shows of the names row is set against the motion model, for the motions
//  the model can't know WindowManager will make: a close it leaves at rest while the fingers move, or plays at its own
//  pace, and an open it holds or finishes stiffer (`tools/measure/notes/macos27-bar.md`, section 7).
//

import Foundation

/// The motion model's place for the labels, corrected by what the screen showed of the names row, frame by frame.
///
/// The labels are kept on a leash: where the model has them, but never more than `leashAbove` above the row, where
/// they would uncover the names, nor more than `leashBelow` below it. Set against 48 filmed closes, that left the
/// labels over 5pt off the row in 6% of frames where the model alone left them so in 16%: 8% of untracked swipe
/// closes, where WindowManager leaves the row at rest while the fingers move, against 42%.
/// - **The row:** closing, where the latest sighting showed it. Opening, that sighting carried on by the model's own
///   move from when it showed to the frame, where the model can say where it was then, as a replayed slide and the
///   fingers on a swipe the host took can, and never past rest, where the row stops: a sighting a frame or two old
///   then leashes the labels to where the row has likely gone. Set against a day's swipe opens, that left the labels
///   over 5pt off the row in 3.5% of frames, and over 2pt above it in 44, where the rules it replaced left them so in
///   4.5% and 60. Uncarried, an open's sightings, always behind a row coming in, held the labels over 2pt above it in
///   130.
/// - **Still at rest:** the latest sighting within `stillSlack` of the one before and `restSlack` of rest, the labels
///   go no more than `stillAbove` above it, so a row left at rest while the fingers move uncovers no captions. Only at
///   rest: WindowManager holding the row mid-close, a keyboard close's labels so held came out further off.
/// - **Unreadable:** a frame the finder can't read, the row last read over `pastReachFrom` up, has the row gone past
///   the captions' reach, `NamesRowFinder.captionsReadTo`, in a refresh: the labels go no lower than `pastReachFloor`,
///   that reach less `leashBelow`, and as high as the model takes them. Read nearer rest, the frame is the captions
///   covered, by the pointer or a pill, and leaves the model alone.
/// - **Stale:** a sighting with none newer for longer than `freshFor`, the stream stalled, leaves the model alone, so a
///   stalled stream never pins the labels.
/// - **Not believed:** a sighting that has the row jump against the way the model moves, toward rest closing or away
///   from it opening, more than `believableJump` from the latest believed, beyond the model's own move that way since,
///   is a misread and stands as one the finder couldn't read. The row never turns back faster than the fingers take
///   it; WindowManager's holds and jumps go the model's way. Judged only by a model of a frame made within `freshFor`.
struct ScreenCorrection {

    /// How far above the row the labels may go, in points: further, they uncover the names.
    static let leashAbove: CGFloat = 2
    /// How far below the row the labels may go, in points.
    static let leashBelow: CGFloat = 4
    /// How far above a row still at rest the labels may go, in points.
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
    /// The lowest the labels go while the row is past the captions' reach, in points.
    static let pastReachFloor = NamesRowFinder.captionsReadTo - leashBelow
    /// How long a sighting with none newer leashes the labels: three refreshes at 60Hz. The stream sends a frame
    /// every refresh it runs, complete or idle, and the recordings' tallies show at most three apart.
    static let freshFor: TimeInterval = 0.05
    /// The furthest a sighting may have the row jump against the model's way, beyond the model's own move, in points:
    /// the finder's misreads with the captions near their reach, a menu bar item read as their ink, jumped 5.2-8.5.
    static let believableJump: CGFloat = 4

    /// What the correction does to a frame.
    enum Outcome: Equatable {
        /// The model's place stands.
        case model
        /// The labels go here, as a retraction, the model's place kept within reach of the row.
        case leashed(CGFloat)
    }

    /// The model's place for the labels in one frame.
    struct Model {
        /// Its retraction in the frame.
        let place: CGFloat
        /// Whether it takes the bar off the screen.
        let closing: Bool
        /// Its retraction at an earlier time, where it can say, as a replayed slide and the fingers can.
        var placeAt: ((TimeInterval) -> CGFloat)?
    }

    /// How far the labels rise as the bar goes, in points: the names row's travel.
    let travel: CGFloat

    /// The latest sighting, complete or idle: when shown, and the bar's retraction then, nil where the frame couldn't
    /// tell or wasn't believed.
    private var latest: (shown: TimeInterval, retraction: CGFloat?)?
    /// The latest sighting believed that could tell the row, however old: when shown, and the retraction then.
    private var lastRead: (shown: TimeInterval, retraction: CGFloat)?
    /// The latest retraction a sighting before `latest` could tell, however old. An idle frame repeats the last
    /// complete one, so it is the one before whatever its kind.
    private var readBefore: CGFloat?
    /// The model of the latest frame corrected, and when that frame was made, which the sightings are judged by.
    private var motion: (model: Model, made: TimeInterval)?

    init(travel: CGFloat) {
        self.travel = travel
    }

    /// Whether the screen has shown anything yet.
    var hasSighted: Bool {
        latest != nil
    }

    /// Takes in what the screen showed; whether it was believed, as any sighting the finder couldn't read is.
    @discardableResult
    mutating func note(_ sighting: BarSighting) -> Bool {
        let read = sighting.offset.map { -$0 / travel }
        let retraction = read.flatMap { isBelievable($0, shownAt: sighting.shown) ? $0 : nil }
        readBefore = lastRead?.retraction
        latest = (sighting.shown, retraction)
        if let retraction { lastRead = (sighting.shown, retraction) }
        return read == retraction
    }

    /// Where the labels go for `model`, `now` the time the frame is made. The sightings that follow are judged by it.
    mutating func correct(_ model: Model, now: TimeInterval) -> Outcome {
        motion = (model, now)
        guard let leash = leash(for: model, now: now) else { return .model }
        let place = min(max(model.place, leash.low), leash.high)
        return abs(place - model.place) < 1e-6 ? .model : .leashed(place)
    }

    /// Where the latest sighting lets the labels go for `model`, as retractions, `now`; nil where it lets them go
    /// anywhere.
    private func leash(for model: Model, now: TimeInterval) -> (low: CGFloat, high: CGFloat)? {
        guard let latest, now - latest.shown <= Self.freshFor else { return nil }
        guard let read = latest.retraction else {
            guard let lastRead, lastRead.retraction * travel > Self.pastReachFrom else { return nil }
            return (Self.pastReachFloor / travel, .infinity)
        }
        let row = model.closing ? read : carried(read, shownAt: latest.shown, by: model)
        let above = isStillAtRest ? Self.stillAbove : Self.leashAbove
        return (row - Self.leashBelow / travel, row + above / travel)
    }

    /// Whether a sighting of the row at `retraction`, shown at `shown`, is believed: it jumps against the way the
    /// latest frame's model moves no more than `believableJump` from the latest believed, beyond the model's own move
    /// that way between their showings, where it can say. Without a model of a frame made within `freshFor`, or a
    /// sighting believed before, every one is.
    private func isBelievable(_ retraction: CGFloat, shownAt shown: TimeInterval) -> Bool {
        guard let motion, shown - motion.made <= Self.freshFor, let lastRead else { return true }
        let against = { (move: CGFloat) in motion.model.closing ? -move : move }
        let modelMoved = motion.model.placeAt.map { placeAt in against(placeAt(shown) - placeAt(lastRead.shown)) }
        let jumped = against(retraction - lastRead.retraction) - max(modelMoved ?? 0, 0)
        return jumped * travel <= Self.believableJump
    }

    /// The row shown at `read` at `shown`, carried on by `model`'s own move since, where it can say where it was then,
    /// no further than rest.
    private func carried(_ read: CGFloat, shownAt shown: TimeInterval, by model: Model) -> CGFloat {
        guard let then = model.placeAt?(shown) else { return read }
        return max(read + model.place - then, 0)
    }

    /// Whether the screen shows the row still at rest, `now`: its latest sighting fresh, and it and the one before at
    /// rest.
    func showsRowStillAtRest(now: TimeInterval) -> Bool {
        guard let latest, now - latest.shown <= Self.freshFor else { return false }
        return isStillAtRest
    }

    /// Whether the latest sighting shows the row still at rest.
    private var isStillAtRest: Bool {
        guard let read = latest?.retraction, let readBefore else { return false }
        return abs(read - readBefore) * travel <= Self.stillSlack && abs(read) * travel < Self.restSlack
    }
}
