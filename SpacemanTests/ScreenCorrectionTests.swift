//
//  ScreenCorrectionTests.swift
//  SpacemanTests
//
//  The rules that set what the screen shows of the names row against the motion model: a row at rest while the model
//  closes holds the labels, a held close that starts moving is replayed from when it started, a drift is eased away,
//  and a screen that agrees, shows the row still mid-way, says nothing or has gone quiet leaves the model alone.
//

import XCTest
@testable import Spaceman

final class ScreenCorrectionTests: XCTestCase {

    private let travel: CGFloat = 44
    private let frame: TimeInterval = 1.0 / 60
    private var correction = ScreenCorrection(travel: 44, close: WindowManagerMotion.closeFromRest)
    /// What the last frame did to the labels.
    private var outcome = ScreenCorrection.Outcome.model
    /// Where each frame drew the labels, in points off rest.
    private var drawn: [CGFloat] = []

    /// The retraction `points` above rest.
    private func up(_ points: CGFloat) -> CGFloat {
        points / travel
    }

    /// When tick `index` runs; its frame reaches the screen a frame later.
    private func time(_ index: Int) -> TimeInterval {
        100 + Double(index) * frame
    }

    /// Tick `index`, the model having the labels `model` points up, closing or not, the fingers down or released at
    /// tick `releasedAt`, this one unless given, after the stream sent the frame the screen showed a frame before: the
    /// row `screen` points up, nil for a frame it couldn't read; none where `screen` is nil, the screen unchanged.
    @discardableResult
    private func run(
        _ index: Int, model: CGFloat, screen: CGFloat?? = nil, closing: Bool = true, fingersDown: Bool = false,
        releasedAt: Int? = nil
    ) -> ScreenCorrection.Outcome {
        let shown = time(index) - frame
        if let screen {
            correction.note(BarSighting(offset: screen.map { -$0 }, shown: shown, delivered: shown + 0.004))
        }
        let released = fingersDown ? nil : time(releasedAt ?? index)
        let modelled = ScreenCorrection.Model(
            place: up(model), frameTime: time(index) + frame, closing: closing, released: released)
        outcome = correction.correct(modelled, now: time(index))
        drawn.append(placed(outcome, model: up(model), at: index) * travel)
        return outcome
    }

    /// Where the labels go after `outcome` in tick `index`'s frame, the model having them at `model`.
    private func placed(_ outcome: ScreenCorrection.Outcome, model: CGFloat, at index: Int) -> CGFloat {
        switch outcome {
        case .model: return model
        case .at(let place): return place
        case .replay(let close): return close.retraction(at: time(index) + frame)
        }
    }

    /// The first frame of the close `heldAtRest` runs, its rest before.
    private let closeStart = 20

    /// The row at rest, sent once and nothing since, the labels at rest for `closeStart` frames, over 250ms; then the
    /// model closing 2.5pt a frame, the fingers down or not, for `frames` frames: held from the frame the model was
    /// over 3pt off the row a frame before 25ms back, at 10pt.
    private func heldAtRest(frames: Int = 10, fingersDown: Bool = true) {
        run(0, model: 0, screen: 0, closing: false)
        for index in 1..<closeStart { run(index, model: 0, closing: false) }
        for index in closeStart..<closeStart + frames {
            run(index, model: 2.5 * CGFloat(index - closeStart), fingersDown: fingersDown)
        }
    }

    func testWithNothingSeenTheModelStands() {
        for index in 0..<20 {
            XCTAssertEqual(run(index, model: CGFloat(index)), .model)
        }
    }

    /// The screen moving within 3pt of the model at its display time: the model stands.
    func testAScreenThatAgreesWithinThreePointsLeavesTheModel() {
        for index in 0..<20 {
            let screen = CGFloat(40 - 3 * (index - 2)) + 2.9
            XCTAssertEqual(run(index, model: CGFloat(40 - 3 * index), screen: screen, closing: false), .model)
        }
    }

    /// The row left at rest, sent once, while the model closes: set against the model 25ms back, two and a half frames
    /// before the frame being made, and allowed a frame behind that, the model is 3.75pt off at the fifth frame, the
    /// first over 3: from there the labels stay where they are, never stepping back.
    func testARowAtRestWhileTheModelClosesHoldsTheLabelsWhereTheyAre() {
        heldAtRest()

        for (place, model) in zip(drawn[closeStart..<closeStart + 5], [0, 2.5, 5, 7.5, 10] as [CGFloat]) {
            XCTAssertEqual(place, model, accuracy: 1e-6, "the model till then")
        }
        for place in drawn.dropFirst(closeStart + 5) { XCTAssertEqual(place, 10, accuracy: 1e-6) }
        XCTAssertTrue(correction.held)
    }

    /// The screen trailing the model by a frame, a close at 6pt a frame: the row a frame behind is where the model
    /// was, so nothing is held, eased or replayed, at rest or moving.
    func testAScreenAFrameBehindTheModelLeavesIt() {
        run(0, model: 0, screen: 0, closing: false)
        for index in 1..<closeStart { run(index, model: 0, closing: false) }
        for index in closeStart..<closeStart + 12 {
            let model = { (frame: Int) in CGFloat(6 * max(frame - self.closeStart, 0)) }
            let screen = model(index - 3)
            XCTAssertEqual(run(index, model: model(index), screen: screen, fingersDown: true), .model, "\(index)")
        }
        XCTAssertFalse(correction.held)
    }

    /// A close the row follows, the model two frames past the screen's last frame and 6pt off rest before the row's
    /// first move comes: set against the screen when it showed, the model agrees throughout, and stands.
    func testAModelAheadOfTheScreensLastFrameIsNoHold() {
        run(0, model: 0, screen: 0, closing: false)
        for index in 1..<closeStart { run(index, model: 0, closing: false) }
        for index in closeStart..<closeStart + 15 {
            let screen = CGFloat(3 * (index - closeStart - 2))
            let outcome = run(index, model: CGFloat(3 * (index - closeStart)), screen: screen > 0 ? screen : nil,
                              fingersDown: true)
            XCTAssertEqual(outcome, .model, "frame \(index)")
        }
        XCTAssertFalse(correction.held)
    }

    /// An open coming to rest behind the row is no close: nothing is held.
    func testARowAtRestWhileTheModelOpensHoldsNothing() {
        run(0, model: 10, screen: 0, closing: false)
        for index in 1..<10 {
            XCTAssertEqual(run(index, model: CGFloat(10 - index), closing: false), .model)
        }
        XCTAssertFalse(correction.held)
    }

    /// The row shown still mid-way, as WindowManager drawing a frame twice or holding the row around a lift, holds
    /// nothing, opening or closing: the model stands.
    func testARowShownStillMidWayLeavesTheModel() {
        run(0, model: 30, screen: 28, closing: false)
        for index in 1..<10 {
            XCTAssertEqual(run(index, model: CGFloat(30 - 3 * index), closing: false), .model)
        }
        correction = ScreenCorrection(travel: travel, close: WindowManagerMotion.closeFromRest)
        run(0, model: 12, screen: 10)
        for index in 1..<10 {
            XCTAssertEqual(run(index, model: CGFloat(12 + index)), .model)
        }
    }

    /// An untracked close: held at rest, then, the fingers up, the screen shows the row 8.2pt up, the model 17.5pt a
    /// frame before then.
    /// The close the host plays from rest is replayed from rest, released so it showed 8.2pt up when that frame was
    /// shown.
    func testAHeldCloseThatStartsMovingIsReplayedFromWhenItStarted() throws {
        heldAtRest(fingersDown: false)

        guard case .replay(let close) = run(30, model: 25, screen: 8.2) else { return XCTFail("no replay: \(outcome)") }
        XCTAssertEqual(close.timing, WindowManagerMotion.closeFromRest)
        XCTAssertEqual(close.from, 0)
        XCTAssertEqual(close.to, 1)
        XCTAssertEqual(close.retraction(at: time(30) - frame) * travel, 8.2, accuracy: 0.05)
    }

    /// The first picture after the hold already 30pt up, as WindowManager drew nothing for 100-125ms of three
    /// untracked closes, the model at 40pt a frame before then: released well before that frame.
    func testACloseFirstSeenFarUpIsReleasedFarBack() throws {
        heldAtRest(fingersDown: false)
        run(30, model: 40)
        run(31, model: 44)
        run(32, model: 44)

        guard case .replay(let close) = run(33, model: 44, screen: 30) else { return XCTFail("no replay: \(outcome)") }
        let shown = time(33) - frame
        XCTAssertEqual(close.retraction(at: shown) * travel, 30, accuracy: 0.1)
        XCTAssertGreaterThan(shown - close.reference, 0.09, "the spring reaches 30pt 95ms after its release")
    }

    /// A frame the finder can't read straight after the hold, the fingers up, as WindowManager drew the row first
    /// 30-35pt up where only the band's edge shows, and not in every frame: the row is past where the captions read,
    /// and the close is replayed to reach that when the frame was shown.
    func testAFrameThatCantBeReadAfterAHoldIsTheRowGonePastItsCaptions() throws {
        heldAtRest(fingersDown: false)

        guard case .replay(let close) = run(30, model: 25, screen: .some(nil)) else {
            return XCTFail("no replay: \(outcome)")
        }
        XCTAssertEqual(close.retraction(at: time(30) - frame) * travel, NamesRowFinder.captionsReadTo, accuracy: 0.1)
    }

    /// The first frame read after a replay an unread frame started, showing the row 35pt up: the replay is released
    /// earlier, to have reached that when it showed. One showing it less far on leaves it.
    func testTheFirstFrameReadAfterAnUnreadReplayReleasesItEarlierOnly() throws {
        heldAtRest(fingersDown: false)
        guard case .replay(let unread) = run(30, model: 25, screen: .some(nil)) else { return XCTFail("no replay") }

        guard case .replay(let firmed) = run(31, model: 30, screen: 35) else { return XCTFail("no replay") }
        XCTAssertLessThan(firmed.reference, unread.reference)
        XCTAssertEqual(firmed.retraction(at: time(31) - frame) * travel, 35, accuracy: 0.1)
        XCTAssertEqual(run(32, model: 33, screen: 44), .replay(firmed), "only the first frame read")

        correction = ScreenCorrection(travel: travel, close: WindowManagerMotion.closeFromRest)
        heldAtRest(fingersDown: false)
        guard case .replay(let left) = run(30, model: 25, screen: .some(nil)) else { return XCTFail("no replay") }
        XCTAssertEqual(run(31, model: 30, screen: 20), .replay(left))
    }

    /// The fingers down, a frame the finder can't read after the hold may be the row leaving rest with them: the hold
    /// stands, nothing replayed.
    func testWithTheFingersDownAFrameThatCantBeReadKeepsTheHold() {
        heldAtRest()

        run(30, model: 25, screen: .some(nil), fingersDown: true)
        XCTAssertTrue(correction.held)
        XCTAssertNil(correction.replay)
        XCTAssertEqual(drawn.last ?? 0, 10, accuracy: 1e-6)
    }

    /// The stream's first frame late, the model already 12pt off a frame before it showed the row at rest: the labels
    /// are held at 20pt, and, higher than the replay starts, wait for it rather than step back.
    func testLabelsHeldAboveTheReplayWaitForIt() throws {
        for index in 0..<6 { run(index, model: CGFloat(4 * index)) }
        run(6, model: 21, screen: 0)
        run(7, model: 22)
        XCTAssertTrue(correction.held)
        XCTAssertEqual(drawn.last ?? 0, 20, accuracy: 1e-6, "held where the model had them")

        guard case .at(let waiting) = run(8, model: 23, screen: 1.2) else { return XCTFail("no wait: \(outcome)") }
        XCTAssertEqual(waiting * travel, 20, accuracy: 1e-6)
        var index = 9
        while case .at(_) = run(index, model: 23) { index += 1 }
        guard case .replay = outcome else { return XCTFail("never replayed: \(outcome)") }
        XCTAssertGreaterThanOrEqual(drawn[index], 20)
    }

    /// Once replayed, the close stands for the rest of the close, whatever the model or the screen say; a motion no
    /// longer closing goes back to the model at once.
    func testTheReplayStandsUntilTheMotionIsNoLongerAClose() throws {
        heldAtRest(fingersDown: false)
        guard case .replay(let close) = run(30, model: 25, screen: 8.2) else { return XCTFail("no replay") }

        XCTAssertEqual(run(31, model: 40, screen: 3), .replay(close))
        XCTAssertEqual(run(32, model: 44), .replay(close))
        XCTAssertEqual(run(33, model: 44, screen: .some(nil)), .replay(close))
        XCTAssertEqual(run(34, model: 30, closing: false), .model, "the model's at once")
    }

    /// The row leaving rest within 3pt of where the model was a frame before then, its rest over 250ms before: the row
    /// taking the fingers, no replay. Moving from the rest still kept, it agrees, and the labels go back onto the model
    /// at once.
    func testTheRowLeavingRestWithTheModelIsNoReplay() {
        for fingersDown in [true, false] {
            correction = ScreenCorrection(travel: travel, close: WindowManagerMotion.closeFromRest)
            heldAtRest(fingersDown: fingersDown)

            XCTAssertEqual(run(30, model: 25, screen: 15, fingersDown: fingersDown), .model)
            XCTAssertNil(correction.replay)
            XCTAssertFalse(correction.held)
        }
    }

    /// The fingers down, the row leaving rest 5.5pt behind where the model was a frame before then: under 8pt, so no
    /// replay.
    func testWithTheFingersDownTheRowLeavingRestNearTheModelIsNoReplay() {
        heldAtRest()

        run(30, model: 25, screen: 12, fingersDown: true)
        XCTAssertNil(correction.replay)
    }

    /// The fingers down, the model 8pt or more past the row as it leaves rest: WindowManager's own close, replayed.
    func testWithTheFingersDownTheRowLeavingRestFarBehindTheModelIsReplayed() {
        heldAtRest()

        guard case .replay = run(30, model: 25, screen: 2, fingersDown: true) else {
            return XCTFail("no replay: \(outcome)")
        }
    }

    /// A stiff open: the screen runs 6pt nearer rest than the model while both move. From the second sighting so far
    /// off with the model's frame before it to set it against, the labels go to the screen's side of the model, eased:
    /// never further in a frame than the model's 3pt and 4pt more.
    func testADriftIsEasedTowardsTheScreen() {
        var models: [CGFloat] = []
        for index in 0..<9 {
            let model = CGFloat(40 - 3 * index)
            models.append(model)
            run(index, model: model, screen: CGFloat(40 - 3 * (index - 2)) - 6, closing: false)
        }

        XCTAssertEqual(Array(drawn.prefix(4)), Array(models.prefix(4)), "one sighting off is no drift")
        XCTAssertEqual(drawn[4], models[4] - 4, accuracy: 1e-6, "4pt off the model at most")
        for index in 5..<9 { XCTAssertEqual(drawn[index], models[index] - 6, accuracy: 1e-6) }
    }

    /// Against the model's way the labels step back no more than 4pt a frame, towards the screen 7pt past where the
    /// model was a frame before it showed.
    func testADriftBackAgainstTheModelStepsNoMoreThanFourPoints() {
        for index in 0..<6 { run(index, model: CGFloat(20 + index), screen: CGFloat(20 + index - 2) - 8) }

        XCTAssertEqual(drawn[4], drawn[3] - 4, accuracy: 1e-6)
        XCTAssertEqual(drawn[5], 25 - 7, accuracy: 1e-6, "on the screen's side of the model")
    }

    /// A stiff open coming to rest ahead of the model: the drift takes the labels no further than rest, and there they
    /// wait for the model rather than step back up onto it once the two agree.
    func testADriftEndsAtRestAndWaitsThereForTheModel() {
        let models: [CGFloat] = [20, 16, 12, 9, 7, 5, 3.5, 2.5, 1.5, 1, 0.5, 0]
        let screens: [CGFloat] = [14, 8, 4, 1, 0.2, 0]
        for index in models.indices {
            let screen = screens.indices.contains(index - 2) ? screens[index - 2] : nil
            run(index, model: models[index], screen: screen.map { $0 }, closing: false)
        }

        XCTAssertGreaterThanOrEqual(drawn.min() ?? -1, 0, "never below rest")
        let atRest = drawn.firstIndex { $0 < 1e-6 } ?? 0
        XCTAssertLessThan(atRest, 8, "the labels reach rest with the screen")
        for place in drawn[atRest...] { XCTAssertEqual(place, 0, accuracy: 1e-6, "and stay there") }
    }

    /// A row that stops short of the model for a refresh, as WindowManager holding it shows, then goes on with it: one
    /// sighting off is no drift, and the model stands.
    func testARowStoppingShortForARefreshIsNoDrift() {
        let screens: [CGFloat] = [40, 36, 35.5, 28, 24, 20]
        for index in 0..<8 {
            let screen = screens.indices.contains(index - 2) ? screens[index - 2] : nil
            let outcome = run(index, model: CGFloat(40 - 4 * index), screen: screen.map { $0 }, closing: false)
            XCTAssertEqual(outcome, .model, "frame \(index)")
        }
    }

    /// A stream that stops sending after showing the row at rest: once the fingers are up, the hold lasts 150ms after
    /// the lift, then the close from rest is replayed from then, not backdated, rather than the labels held to the end.
    func testARowStillAtRestOnceTheHoldRunsOutHasTheCloseReplayedFromThen() throws {
        heldAtRest()
        var index = 30
        while correction.replay == nil, index < 60 {
            run(index, model: 2.5 * CGFloat(index - closeStart), releasedAt: 30)
            index += 1
        }

        let close = try XCTUnwrap(correction.replay)
        let replayed = time(index - 1)
        XCTAssertEqual(close.reference, replayed)
        XCTAssertGreaterThan(replayed - time(30), ScreenCorrection.holdFor)
        XCTAssertLessThanOrEqual(replayed - time(30), ScreenCorrection.holdFor + frame)
        for place in drawn.dropLast() { XCTAssertLessThanOrEqual(place, 10 + 1e-6, "held until then") }
        XCTAssertEqual(close.from, 0)
        XCTAssertEqual(close.timing, WindowManagerMotion.closeFromRest)
    }

    /// While the fingers are down the hold stands as long as the row shows at rest.
    func testWithTheFingersDownAHoldAtRestStands() {
        heldAtRest(frames: 60)

        XCTAssertTrue(correction.held)
        XCTAssertNil(correction.replay)
    }

    /// The row at rest for 2s before an untracked close, the stream sending nothing meanwhile: the sighting still
    /// stands, the labels are held, and replayed once the row shows the close begun.
    func testARowAtRestForTwoSecondsStillHoldsAnUntrackedClose() {
        run(0, model: 0, screen: 0, closing: false)
        for index in 120...130 { run(index, model: CGFloat(3 * (index - 120)), fingersDown: true) }
        XCTAssertTrue(correction.held)

        guard case .replay = run(131, model: 33, screen: 8.2) else { return XCTFail("no replay: \(outcome)") }
    }

    /// The close, released from rest so it reaches the sighting when it was shown.
    func testABackdatedCloseReachesTheSightingWhenItShowed() {
        let close = ScreenCorrection.backdated(WindowManagerMotion.closeFromRest, reaching: up(20), shownAt: 50)

        XCTAssertEqual(close.from, 0)
        XCTAssertEqual(close.retraction(at: 50) * travel, 20, accuracy: 0.05)
    }
}
