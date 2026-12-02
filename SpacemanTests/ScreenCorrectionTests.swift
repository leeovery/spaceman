//
//  ScreenCorrectionTests.swift
//  SpacemanTests
//
//  The rules that set what the screen shows of the names row against the motion model: closing, the model is kept
//  within reach of the latest sighting, closer above a row still at rest, the row gone past the captions' reach holds
//  the labels up, and a stalled stream leaves the model alone; opening, a drift is eased away, and a screen that
//  agrees, shows the row still mid-way or says nothing leaves the model alone.
//

import XCTest
@testable import Spaceman

final class ScreenCorrectionTests: XCTestCase {

    private let travel: CGFloat = 44
    private let frame: TimeInterval = 1.0 / 60
    private var correction = ScreenCorrection(travel: 44)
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

    /// Tick `index`, the model having the labels `model` points up, closing unless not, after the stream sent the
    /// frame the screen showed a frame before: the row `screen` points up, nil for a frame it couldn't read; none
    /// where `screen` is nil.
    /// The frame `idle` where the screen didn't change, its offset the last one's; shown `framesAgo` frames before the
    /// tick, one unless given.
    @discardableResult
    private func run(
        _ index: Int, model: CGFloat, screen: CGFloat?? = nil, idle: Bool = false, framesAgo: Double = 1,
        closing: Bool = true
    ) -> ScreenCorrection.Outcome {
        let shown = time(index) - frame * framesAgo
        if let screen {
            correction.note(
                BarSighting(offset: screen.map { -$0 }, shown: shown, delivered: shown + 0.004, idle: idle))
        }
        let modelled = ScreenCorrection.Model(place: up(model), frameTime: time(index) + frame, closing: closing)
        outcome = correction.correct(modelled, now: time(index))
        drawn.append(placed(outcome, model: model))
        return outcome
    }

    /// Where the labels go after `outcome`, in points up, the model having them at `model`.
    private func placed(_ outcome: ScreenCorrection.Outcome, model: CGFloat) -> CGFloat {
        switch outcome {
        case .model: return model
        case .eased(let place), .leashed(let place): return place * travel
        }
    }

    /// That `outcome` leashes the labels `points` up.
    private func assertLeashed(
        _ outcome: ScreenCorrection.Outcome, to points: CGFloat, _ message: String = "",
        file: StaticString = #filePath, line: UInt = #line
    ) {
        guard case .leashed(let place) = outcome else {
            return XCTFail("not leashed: \(outcome) \(message)", file: file, line: line)
        }
        XCTAssertEqual(place * travel, points, accuracy: 1e-6, message, file: file, line: line)
    }

    func testWithNothingSeenTheModelStands() {
        for index in 0..<20 {
            XCTAssertEqual(run(index, model: CGFloat(index)), .model)
        }
    }

    // MARK: Closing

    /// The model 10pt above the row: the labels go no more than 2pt above it. 10pt below: no more than 4pt below.
    func testAClosesLabelsGoNoMoreThanTwoPointsAboveTheRowNorFourBelow() {
        assertLeashed(run(0, model: 30, screen: 20), to: 22)
        assertLeashed(run(1, model: 10, screen: 20), to: 16)
    }

    /// A close WindowManager tracks, the row a frame behind the model and moving from the first sighting, never 2pt
    /// above nor 4pt below it: the model stands every frame.
    func testATrackedCloseWithinReachOfTheRowLeavesTheModel() {
        for index in 0..<20 {
            let model = CGFloat(2 * index + 2)
            XCTAssertEqual(run(index, model: model, screen: model - 1.9), .model, "frame \(index)")
        }
        XCTAssertEqual(run(20, model: 40, screen: 44), .model, "4pt below")
    }

    /// An untracked close: the model leads 3pt a frame while the screen shows the row still at rest, every refresh,
    /// then closing a refresh behind its own close. The labels stay within 2pt above the row throughout, half a point
    /// once the screen shows it still at rest, and follow it up once it moves.
    func testAnUntrackedClosesLabelsStayWithinHalfAPointAboveTheRowAtRest() {
        let screens: [CGFloat] = Array(repeating: 0, count: 15) + [3, 9, 17, 25]
        for (index, screen) in screens.enumerated() {
            run(index, model: min(CGFloat(3 * index), 44), screen: screen)
            XCTAssertLessThanOrEqual(drawn[index], screen + ScreenCorrection.leashAbove + 1e-6, "frame \(index)")
        }
        XCTAssertEqual(drawn.prefix(15).max() ?? 0, 0.5, accuracy: 1e-6, "never more than 0.5pt up at rest")
        XCTAssertEqual(drawn.last ?? 0, 27, accuracy: 1e-6, "up with the row")
    }

    /// The row shown at rest twice running, within 0.3pt and under 1pt from rest: still at rest, the labels go no more
    /// than 0.5pt above it. The first sighting, or one moved more than 0.3pt, or held still 1pt up or more, is no
    /// rest: 2pt.
    func testARowStillAtRestHoldsAClosesLabelsWithinHalfAPointAboveIt() {
        assertLeashed(run(0, model: 10, screen: 0), to: 2, "the first sighting")
        assertLeashed(run(1, model: 10, screen: 0.2), to: 0.7)
        assertLeashed(run(2, model: 10, screen: 0.9), to: 2.9, "moved 0.7pt")
        assertLeashed(run(3, model: 10, screen: 0.9), to: 1.4)
        assertLeashed(run(4, model: 10, screen: 1), to: 3, "1pt up")
        assertLeashed(run(5, model: 10, screen: 1), to: 3, "held 1pt up")
    }

    /// WindowManager holding the row mid-close, the screen showing it still 20pt up: the labels go 2pt above it, not
    /// half a point.
    func testARowHeldStillMidCloseKeepsTheTwoPointLeash() {
        run(0, model: 30, screen: 20)
        assertLeashed(run(1, model: 30, screen: 20), to: 22)
        assertLeashed(run(2, model: 30, screen: 20, idle: true), to: 22, "idle")
    }

    /// The row still at rest, then a frame the finder can't read, then at rest again: the frame before that can be
    /// read stands for the one before, and the row is still.
    func testAFrameThatCantBeReadBetweenTwoAtRestLeavesTheRowStill() {
        run(0, model: 10, screen: 0)
        XCTAssertEqual(run(1, model: 10, screen: .some(nil)), .model)
        assertLeashed(run(2, model: 10, screen: 0), to: 0.5)
    }

    /// The row last read 20pt up, then a frame the finder can't read: it has gone past where the captions read, so
    /// the labels go no lower than 22pt up, the captions' 26pt reach less 4pt, and as high as the model goes.
    func testAFrameThatCantBeReadWithTheRowWellUpKeepsTheLabelsAtLeast22PointsUp() {
        run(0, model: 20, screen: 20)

        assertLeashed(run(1, model: 15, screen: .some(nil)), to: 22)
        XCTAssertEqual(run(2, model: 35, screen: .some(nil)), .model, "no higher bound")
        XCTAssertEqual(ScreenCorrection.pastReachFloor, NamesRowFinder.captionsReadTo - ScreenCorrection.leashBelow)
    }

    /// A frame the finder can't read with the row last read under 18pt up, as the pointer or a pill over the captions
    /// near rest leaves one, or with nothing read yet: the model stands. Over 18pt, it holds the labels up.
    func testAFrameThatCantBeReadNearRestLeavesTheModel() {
        XCTAssertEqual(run(0, model: 10, screen: .some(nil)), .model, "nothing read")
        run(1, model: 10, screen: 10)
        XCTAssertEqual(run(2, model: 12, screen: .some(nil)), .model)
        run(3, model: 10, screen: 17.5)
        XCTAssertEqual(run(4, model: 12, screen: .some(nil)), .model)
        run(5, model: 10, screen: 18.5)
        assertLeashed(run(6, model: 12, screen: .some(nil)), to: 22)
        XCTAssertEqual(ScreenCorrection.pastReachFrom, NamesRowFinder.captionsReadTo - ScreenCorrection.closingStep)
    }

    /// A stream that stops sending, the row last shown at rest: the labels are leashed while its sighting is 50ms old
    /// or less, three refreshes, and then, the stream stalled, left to the model.
    func testAStalledStreamLeavesTheModel() {
        correction.note(BarSighting(offset: 0, shown: 100, delivered: 100.004))
        let model = { (now: TimeInterval) in
            ScreenCorrection.Model(place: self.up(10), frameTime: now + self.frame, closing: true)
        }

        assertLeashed(correction.correct(model(100.049), now: 100.049), to: 2)
        XCTAssertEqual(correction.correct(model(100.051), now: 100.051), .model)
    }

    /// The screen unchanged, the stream sends idle frames: each keeps the row where it was fresh for the leash.
    func testIdleFramesKeepTheLeashFresh() {
        correction.note(BarSighting(offset: -20, shown: 100, delivered: 100.004))
        correction.note(BarSighting(offset: -20, shown: 100.04, delivered: 100.044, idle: true))
        let model = ScreenCorrection.Model(place: up(30), frameTime: 100.09, closing: true)

        assertLeashed(correction.correct(model, now: 100.08), to: 22)
    }

    /// The same frames opening, the model far from the row: no leash.
    func testAnOpenIsNoLeash() {
        XCTAssertEqual(run(0, model: 30, screen: 20, closing: false), .model)
        XCTAssertEqual(run(1, model: 10, screen: 20, closing: false), .model)
    }

    // MARK: Opening

    /// The screen moving within 3pt of the model at its display time: the model stands.
    func testAScreenThatAgreesWithinThreePointsLeavesTheModel() {
        for index in 0..<20 {
            let screen = CGFloat(40 - 3 * (index - 2)) + 2.9
            XCTAssertEqual(run(index, model: CGFloat(40 - 3 * index), screen: screen, closing: false), .model)
        }
    }

    /// An open coming to rest behind the row is no correction: the model stands.
    func testARowAtRestWhileTheModelOpensLeavesTheModel() {
        run(0, model: 10, screen: 0, closing: false)
        for index in 1..<10 {
            XCTAssertEqual(run(index, model: CGFloat(10 - index), closing: false), .model)
        }
    }

    /// The row shown still mid-way, as WindowManager drawing a frame twice or holding the row around a lift, corrects
    /// nothing opening: the model stands.
    func testARowShownStillMidWayLeavesTheModel() {
        run(0, model: 30, screen: 28, closing: false)
        for index in 1..<10 {
            XCTAssertEqual(run(index, model: CGFloat(30 - 3 * index), closing: false), .model)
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

    /// The stiff open's drift, each frame having the screen's frame shown as it is made, WindowManager drawing a
    /// refresh twice, which the stream sends idle: the labels go as with no frame sent then, as before idle frames were
    /// handed on. Sent complete, the same frame would step them back towards the model.
    func testAnIdleFrameDuringAnOpensDriftChangesNothing() {
        let screens = (0..<9).map { CGFloat(40 - 3 * ($0 - 1)) - 6 }
        let drift = { (repeated: (CGFloat) -> CGFloat??, idle: Bool) -> [CGFloat] in
            self.correction = ScreenCorrection(travel: self.travel)
            self.drawn = []
            for index in 0..<9 {
                let screen = index == 5 ? repeated(screens[4]) : .some(screens[index])
                self.run(index, model: CGFloat(40 - 3 * index), screen: screen, idle: index == 5 && idle,
                         framesAgo: 0, closing: false)
            }
            return self.drawn
        }

        let unsent = drift({ _ in nil }, false)
        XCTAssertEqual(drift({ .some($0) }, true), unsent)
        XCTAssertNotEqual(drift({ .some($0) }, false), unsent)
    }

    /// Against the model's way the labels step back no more than 4pt a frame, towards the screen 7pt past where the
    /// model was a frame before it showed.
    func testADriftBackAgainstTheModelStepsNoMoreThanFourPoints() {
        for index in 0..<6 {
            run(index, model: CGFloat(20 + index), screen: CGFloat(20 + index - 2) - 8, closing: false)
        }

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
}
