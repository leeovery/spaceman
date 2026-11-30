//
//  ScreenCorrectionTests.swift
//  SpacemanTests
//
//  The rules that set what the screen shows of the names row against the motion model: a held bar holds the labels,
//  a held close that starts moving is replayed from when it started, a drift is eased away, and a screen that agrees,
//  says nothing or is late leaves the model alone.
//

import XCTest
@testable import Spaceman

final class ScreenCorrectionTests: XCTestCase {

    private let travel: CGFloat = 44
    private let frame: TimeInterval = 1.0 / 60
    private var correction = ScreenCorrection(travel: 44, close: WindowManagerMotion.closeFromRest)
    /// What the last frame did to the labels.
    private var outcome = ScreenCorrection.Outcome.model

    /// The retraction `points` above rest.
    private func up(_ points: CGFloat) -> CGFloat {
        points / travel
    }

    /// Frame `index`'s time: its frame reaches the screen then.
    private func time(_ index: Int) -> TimeInterval {
        100 + Double(index) * frame
    }

    /// Frame `index`, the model at `model`, after the screen has shown `screen` points up, nil for a frame it couldn't
    /// read, a frame before: the sighting reaching the tick about a frame after it showed.
    @discardableResult
    private func run(
        _ index: Int, model: CGFloat, screen: CGFloat?? = nil, closing: Bool = true
    ) -> ScreenCorrection.Outcome {
        if let screen {
            correction.note(
                BarSighting(offset: screen.map { -$0 }, shown: time(index - 1), delivered: time(index) - 0.01))
        }
        outcome = correction.correct(model, at: time(index), closing: closing)
        return outcome
    }

    /// Where the labels go after `outcome`, the model having them at `model`.
    private func placed(_ outcome: ScreenCorrection.Outcome, model: CGFloat, at index: Int) -> CGFloat {
        switch outcome {
        case .model: return model
        case .at(let place): return place
        case .replay(let close): return close.retraction(at: time(index))
        }
    }

    func testWithNothingSeenTheModelStands() {
        for index in 0..<20 {
            XCTAssertEqual(run(index, model: up(CGFloat(index))), .model)
        }
    }

    func testAScreenThatAgreesWithinThreePointsLeavesTheModel() {
        for index in 0..<20 {
            let model = up(CGFloat(index))
            XCTAssertEqual(run(index, model: model, screen: CGFloat(index - 1) + 2.9), .model, "frame \(index)")
        }
    }

    /// The fingers move the model off rest while the screen holds the bar there: once two sightings agree and the model
    /// is over 3pt off them, the labels are held to the screen: back 4pt, no more than the model's 1pt a frame and
    /// 4pt more.
    func testABarHeldAtRestHoldsTheLabelsThere() {
        var drawn: [CGFloat] = []
        for index in 0..<12 {
            let model = up(CGFloat(index))
            drawn.append(placed(run(index, model: model, screen: 0), model: model, at: index) * travel)
        }

        XCTAssertEqual(Array(drawn.prefix(5)), [0, 1, 2, 3, 4], "the model, until it is over 3pt off")
        for place in drawn.dropFirst(5) { XCTAssertEqual(place, 0, accuracy: 1e-6) }
        XCTAssertEqual(correction.held, 0)
    }

    /// The bar held by WindowManager mid-way, at 28pt up while the model opens on: held there too.
    func testABarHeldMidWayHoldsTheLabelsWhereItIs() {
        for index in 0..<6 { run(index, model: up(28), screen: 28, closing: false) }
        for index in 6..<12 { run(index, model: up(CGFloat(28 - 3 * (index - 5))), screen: 28, closing: false) }

        XCTAssertEqual(outcome, .at(up(28)))
    }

    /// An untracked close: held at rest, then the screen shows the bar 8.2pt up. The close the host plays from rest is
    /// replayed from where it held, released so that it showed 8.2pt up when that frame was shown.
    func testAHeldCloseThatStartsMovingIsReplayedFromWhenItStarted() throws {
        for index in 0..<10 { run(index, model: up(CGFloat(index)), screen: 0) }
        XCTAssertEqual(correction.held, 0)

        guard case .replay(let close) = run(10, model: up(10), screen: 8.2) else {
            return XCTFail("no replay: \(outcome)")
        }
        XCTAssertEqual(close.timing, WindowManagerMotion.closeFromRest)
        XCTAssertEqual(close.from, 0)
        XCTAssertEqual(close.to, 1)
        XCTAssertEqual(close.retraction(at: time(9)) * travel, 8.2, accuracy: 0.05)
        XCTAssertLessThan(close.reference, time(9))
    }

    /// The first picture after the hold already 30pt up, as WindowManager drew nothing for 100-125ms of three
    /// untracked closes: released well before that frame.
    func testACloseFirstSeenFarUpIsReleasedFarBack() throws {
        for index in 0..<10 { run(index, model: up(CGFloat(index)), screen: 0) }

        guard case .replay(let close) = run(10, model: up(10), screen: 30) else {
            return XCTFail("no replay: \(outcome)")
        }
        XCTAssertEqual(close.retraction(at: time(9)) * travel, 30, accuracy: 0.1)
        XCTAssertGreaterThan(time(9) - close.reference, 0.09, "the spring reaches 30pt 95ms after its release")
    }

    /// Once replayed, the close stands for the rest of the close, whatever the model or the screen say: a frame shown
    /// twice reads as nothing; a motion no longer closing goes back to the model at once.
    func testTheReplayStandsUntilTheMotionIsNoLongerAClose() throws {
        for index in 0..<10 { run(index, model: up(CGFloat(index)), screen: 0) }
        guard case .replay(let close) = run(10, model: up(10), screen: 8.2) else { return XCTFail("no replay") }

        XCTAssertEqual(run(11, model: up(40), screen: 8.2), .replay(close))
        XCTAssertEqual(run(12, model: up(44), screen: 8.2), .replay(close))
        XCTAssertEqual(run(13, model: up(44), screen: nil), .replay(close))
        XCTAssertEqual(run(14, model: up(30), screen: nil, closing: false), .model, "the model's at once")
    }

    /// A held open that moves on is no close: nothing is replayed, and the labels go back to the model.
    func testAHeldOpenThatMovesOnIsNotReplayed() {
        for index in 0..<10 { run(index, model: up(CGFloat(30 - index)), screen: 30, closing: false) }
        XCTAssertNotNil(correction.held)

        let next = run(10, model: up(20), screen: 22, closing: false)

        if case .replay = next { XCTFail("an open replayed as a close") }
        XCTAssertNil(correction.held)
    }

    /// A stiff open: the screen runs 6pt nearer rest than the model while both move. The labels go to the screen's
    /// side of the model, eased: never further in a frame than the model's 3pt and 4pt more.
    func testADriftIsEasedTowardsTheScreen() {
        var drawn: [CGFloat] = []
        var models: [CGFloat] = []
        for index in 0..<8 {
            let model = up(CGFloat(40 - 3 * index))
            let screen = CGFloat(40 - 3 * (index - 1)) - 6
            models.append(model * travel)
            let outcome = run(index, model: model, screen: screen, closing: false)
            drawn.append(placed(outcome, model: model, at: index) * travel)
        }

        XCTAssertEqual(drawn[0], models[0], "nothing shown in the model's time")
        XCTAssertEqual(drawn[1], models[1] - 4, accuracy: 1e-6, "4pt off the model at most")
        for index in 2..<8 { XCTAssertEqual(drawn[index], models[index] - 6, accuracy: 1e-6) }
    }

    /// A stiff open coming to rest ahead of the model: the drift takes the labels no further than rest, and there they
    /// wait for the model rather than step back up onto it once the two agree.
    func testADriftEndsAtRestAndWaitsThereForTheModel() {
        let models: [CGFloat] = [20, 16, 12, 9, 7, 5, 3.5, 2.5, 1.5, 1, 0.5, 0]
        let screens: [CGFloat] = [14, 8, 4, 1, 0.2, 0, 0, 0, 0, 0, 0, 0]
        var drawn: [CGFloat] = []
        for index in models.indices {
            let model = up(models[index])
            let screen = index == 0 ? nil : screens[index - 1]
            let outcome = run(index, model: model, screen: screen, closing: false)
            drawn.append(placed(outcome, model: model, at: index) * travel)
        }

        XCTAssertGreaterThanOrEqual(drawn.min() ?? -1, 0, "never below rest")
        let atRest = drawn.firstIndex { $0 < 1e-6 } ?? 0
        XCTAssertLessThan(atRest, 6, "the labels reach rest with the screen")
        for place in drawn[atRest...] { XCTAssertEqual(place, 0, accuracy: 1e-6, "and stay there") }
    }

    /// Once the screen agrees again the labels go back to the model, the model's 1pt a frame and 4pt more at most.
    func testTheLabelsEaseBackToTheModelOnceTheScreenAgrees() {
        for index in 0..<10 { run(index, model: up(CGFloat(index)), screen: 0) }
        XCTAssertEqual(outcome, .at(0))

        var drawn: [CGFloat] = []
        for index in 10..<14 {
            let model = up(CGFloat(index))
            drawn.append(placed(run(index, model: model, screen: CGFloat(index - 1), closing: false), model: model,
                                at: index) * travel)
        }

        XCTAssertEqual(drawn[0], 5, accuracy: 1e-6, "the model's 1pt and 4pt more")
        XCTAssertEqual(drawn[1], 10, accuracy: 1e-6)
        XCTAssertEqual(drawn[2], 12, accuracy: 1e-6)
        XCTAssertEqual(drawn[3], 13, accuracy: 1e-6)
    }

    /// Frames the screen couldn't read are no sightings: the two around them still show the bar held.
    func testFramesThatCantBeReadAreSkipped() {
        for index in 0..<6 { run(index, model: up(CGFloat(index)), screen: 0) }
        run(6, model: up(6), screen: .some(nil))

        XCTAssertEqual(run(7, model: up(7), screen: 0), .at(0))
    }

    /// A sighting over 40ms old at the frame's time corrects nothing: the labels go back to the model.
    func testALateSightingCorrectsNothing() {
        for index in 0..<10 { run(index, model: up(CGFloat(index)), screen: 0) }
        XCTAssertEqual(outcome, .at(0))

        XCTAssertEqual(run(10, model: up(10), screen: nil), .at(0), "two frames late: still held")
        run(11, model: up(11), screen: nil)
        XCTAssertEqual(run(12, model: up(12), screen: nil), .at(up(10)), "easing back off the hold")
        for index in 13..<16 { run(index, model: up(CGFloat(index)), screen: nil) }
        XCTAssertEqual(outcome, .model)
    }

    /// The close, released so it reaches the sighting when it was shown, from where the bar was held.
    func testABackdatedCloseReachesTheSightingWhenItShowed() {
        let close = ScreenCorrection.backdated(
            WindowManagerMotion.closeFromRest, from: up(2), reaching: up(20), shownAt: 50)

        XCTAssertEqual(close.from, up(2))
        XCTAssertEqual(close.retraction(at: 50) * travel, 20, accuracy: 0.05)
    }
}
