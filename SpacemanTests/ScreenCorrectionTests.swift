//
//  ScreenCorrectionTests.swift
//  SpacemanTests
//
//  The rules that set what the screen shows of the names row against the motion model: the model is kept within
//  reach of the row, closer above a row still at rest, the row gone past the captions' reach holds the labels up, and a
//  stalled stream leaves the model alone. Closing, the row is where the latest sighting showed it; opening, where the
//  model's own move since takes it, where the model can say. A sighting jumping against the model's way is a misread.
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
    /// tick, one unless given. The model says where it had the labels at another time, in points up, through `slide`.
    @discardableResult
    private func run(
        _ index: Int, model: CGFloat, screen: CGFloat?? = nil, idle: Bool = false, framesAgo: Double = 1,
        closing: Bool = true, slide: ((TimeInterval) -> CGFloat)? = nil
    ) -> ScreenCorrection.Outcome {
        let shown = time(index) - frame * framesAgo
        if let screen {
            correction.note(
                BarSighting(offset: screen.map { -$0 }, shown: shown, delivered: shown + 0.004, idle: idle))
        }
        let placeAt = slide.map { slide in { self.up(slide($0)) } }
        let modelled = ScreenCorrection.Model(place: up(model), closing: closing, placeAt: placeAt)
        outcome = correction.correct(modelled, now: time(index))
        drawn.append(placed(outcome, model: model))
        return outcome
    }

    /// Tick `index` of an open the model replays as `slide`, in points up by time, the screen showing the row
    /// `screen` points up a frame before.
    @discardableResult
    private func open(
        _ index: Int, on slide: @escaping (TimeInterval) -> CGFloat, screen: CGFloat
    ) -> ScreenCorrection.Outcome {
        run(index, model: slide(time(index) + frame), screen: screen, closing: false, slide: slide)
    }

    /// An open's slide in points up by time, coming in from 40pt up at `pointsAFrame` a refresh from tick 0's time.
    private func comingIn(_ pointsAFrame: CGFloat) -> (TimeInterval) -> CGFloat {
        { time in max(40 - pointsAFrame * CGFloat((time - self.time(0)) / self.frame), 0) }
    }

    /// Where the labels go after `outcome`, in points up, the model having them at `model`.
    private func placed(_ outcome: ScreenCorrection.Outcome, model: CGFloat) -> CGFloat {
        switch outcome {
        case .model: return model
        case .leashed(let place): return place * travel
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

    /// The screen has shown something once a sighting is noted, one that couldn't be read among them.
    func testTheScreenHasShownSomethingFromTheFirstSighting() {
        XCTAssertFalse(correction.hasSighted)
        run(0, model: 10, screen: .some(nil))
        XCTAssertTrue(correction.hasSighted)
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
    /// the labels go no lower than 22pt up, the captions' 26pt reach less 4pt, and as high as the model goes. Opening
    /// as closing.
    func testAFrameThatCantBeReadWithTheRowWellUpKeepsTheLabelsAtLeast22PointsUp() {
        for closing in [true, false] {
            correction = ScreenCorrection(travel: travel)
            run(0, model: 20, screen: 20, closing: closing)

            assertLeashed(run(1, model: 15, screen: .some(nil), closing: closing), to: 22, "closing \(closing)")
            XCTAssertEqual(run(2, model: 35, screen: .some(nil), closing: closing), .model, "no higher bound")
        }
        XCTAssertEqual(ScreenCorrection.pastReachFloor, NamesRowFinder.captionsReadTo - ScreenCorrection.leashBelow)
    }

    /// A frame the finder can't read with the row last read under 18pt up, as the pointer or a pill over the captions
    /// near rest leaves one, or with nothing read yet: the model stands. Over 18pt, it holds the labels up. Opening as
    /// closing, the row read each the motion's own way.
    func testAFrameThatCantBeReadNearRestLeavesTheModel() {
        let reads: [(points: CGFloat, holdsUp: Bool)] = [(10, false), (17.5, false), (18.5, true)]
        for closing in [true, false] {
            correction = ScreenCorrection(travel: travel)
            let unread = { (index: Int) in self.run(index, model: 12, screen: .some(nil), closing: closing) }
            XCTAssertEqual(run(0, model: 10, screen: .some(nil), closing: closing), .model, "nothing read")
            for (step, read) in (closing ? reads : reads.reversed()).enumerated() {
                run(2 * step + 1, model: 10, screen: read.points, closing: closing)
                let message = "read \(read.points), closing \(closing)"
                if read.holdsUp {
                    assertLeashed(unread(2 * step + 2), to: 22, message)
                } else {
                    XCTAssertEqual(unread(2 * step + 2), .model, message)
                }
            }
        }
        XCTAssertEqual(ScreenCorrection.pastReachFrom, NamesRowFinder.captionsReadTo - ScreenCorrection.closingStep)
    }

    /// A stream that stops sending, the row last shown at rest: the labels are leashed while its sighting is 50ms old
    /// or less, three refreshes, and then, the stream stalled, left to the model. Opening as closing, on a slide that
    /// carries the row nowhere.
    func testAStalledStreamLeavesTheModel() {
        correction.note(BarSighting(offset: 0, shown: 100, delivered: 100.004))
        for closing in [true, false] {
            let model = ScreenCorrection.Model(place: up(10), closing: closing, placeAt: { _ in self.up(10) })

            assertLeashed(correction.correct(model, now: 100.049), to: 2, "closing \(closing)")
            XCTAssertEqual(correction.correct(model, now: 100.051), .model, "closing \(closing)")
        }
    }

    /// The screen unchanged, the stream sends idle frames: each keeps the row where it was fresh for the leash.
    func testIdleFramesKeepTheLeashFresh() {
        correction.note(BarSighting(offset: -20, shown: 100, delivered: 100.004))
        correction.note(BarSighting(offset: -20, shown: 100.04, delivered: 100.044, idle: true))
        let model = ScreenCorrection.Model(place: up(30), closing: true)

        assertLeashed(correction.correct(model, now: 100.08), to: 22)
    }

    // MARK: Opening

    /// An open whose model can't say where it had the labels when the sighting showed: leashed to the latest sighting
    /// as it stands, as a close is, no more than 2pt above it nor 4pt below.
    func testAnOpenWhoseModelCantSayWhereItWasIsLeashedToTheLatestSighting() {
        assertLeashed(run(0, model: 30, screen: 20, closing: false), to: 22)
        assertLeashed(run(1, model: 10, screen: 20, closing: false), to: 16)
    }

    /// An open replayed as a slide, the row coming in with it 5pt a refresh, each sighting shown a frame before the
    /// frame is made and two before it reaches the screen: carried on by the slide's move since, the row is where the
    /// model is, and the model stands. Uncarried, the row 10pt above the model, the labels would be held 6pt up.
    func testAnOpenTheRowFollowsLeavesTheModel() {
        let slide = comingIn(5)
        for index in 0..<8 {
            XCTAssertEqual(open(index, on: slide, screen: slide(time(index) - frame)), .model, "frame \(index)")
        }
        correction = ScreenCorrection(travel: travel)
        assertLeashed(run(0, model: 30, screen: 40, closing: false), to: 36, "uncarried")
    }

    /// An open the model runs ahead of, the row 8pt behind where the slide was when it showed: the labels go no more
    /// than 4pt below the row carried on by the slide's move since, 4pt above the model. The row 5pt ahead of the
    /// slide: no more than 2pt above it, 3pt below the model.
    func testAnOpensLabelsAreLeashedToTheRowCarriedOnByTheSlide() {
        let slide = comingIn(3)
        let model = { (index: Int) in slide(self.time(index) + self.frame) }
        for index in 0..<5 {
            let shown = slide(time(index) - frame)
            assertLeashed(open(index, on: slide, screen: shown + 8), to: model(index) + 4, "frame \(index)")
        }
        correction = ScreenCorrection(travel: travel)
        for index in 0..<5 {
            let shown = slide(time(index) - frame)
            assertLeashed(open(index, on: slide, screen: shown - 5), to: model(index) - 3, "frame \(index)")
        }
    }

    /// WindowManager holding the row 28pt up for four refreshes mid-open while the slide goes on 3pt a refresh: the
    /// held row is carried on by the slide's move since it showed, and the labels go with the model until it is more
    /// than 4pt below that, then no further. Back on the slide, the model stands.
    func testAnOpenHeldMidWayHoldsTheLabelsWithinFourPointsBelowTheRowCarriedOn() {
        let slide = comingIn(3)
        let held = 5...8
        for index in 0..<11 {
            open(index, on: slide, screen: held.contains(index) ? 28 : slide(time(index) - frame))
        }

        let expected: [CGFloat] = [37, 34, 31, 28, 25, 22, 19, 18, 18, 10, 7]
        XCTAssertEqual(drawn.count, expected.count)
        for (index, place) in zip(drawn, expected).enumerated() {
            XCTAssertEqual(place.0, place.1, accuracy: 1e-6, "frame \(index)")
        }
    }

    /// The row shown still at rest, the model a few points up, as an open's stiffer finish leaves it: the labels go no
    /// more than half a point above the row, as closing.
    func testAnOpensLabelsGoNoMoreThanHalfAPointAboveARowStillAtRest() {
        run(0, model: 3, screen: 0, closing: false)
        assertLeashed(run(1, model: 3, screen: 0, closing: false), to: 0.5)
    }

    /// A slide that carries on what the model had the labels follow before, as a swipe's finish carries on its
    /// fingers: before the lead-in's end the model's place is the lead-in's, as the frames then drew it, not the
    /// slide's start; from then, the slide's. Another slide takes nothing from it.
    func testASlidesModelBeforeItTookOverIsWhatLedIntoIt() {
        let timing = MotionTiming.spring(omega: 24.25, delay: 0.007)
        let finish = TimedSlide(timing: timing, reference: 100, from: 0.5, to: 0)
        let leadIn = SlideLeadIn(slide: finish, until: 100.02) { 0.9 - CGFloat($0 - 99.9) }
        let modelled = SlideLeadIn.modelled(finish, after: leadIn)

        XCTAssertEqual(modelled(99.99), 0.81, accuracy: 1e-9, "the fingers")
        XCTAssertEqual(modelled(100.03), finish.retraction(at: 100.03), accuracy: 1e-9, "the slide")
        let other = TimedSlide(timing: timing, reference: 101, from: 0.5, to: 0)
        XCTAssertEqual(SlideLeadIn.modelled(other, after: leadIn)(99.99), 0.5, accuracy: 1e-9, "another slide")
    }

    /// The row shown at rest while the slide, slower, has come down from 3pt to 1pt since: carried on by that move the
    /// row would sit 2pt below rest, where it can't, so it is carried no further than rest. The model stands within 2pt
    /// above it; then, the row still at rest, the labels go half a point above rest, not below it.
    func testAnOpensRowIsCarriedNoFurtherThanRest() {
        let slide = { (time: TimeInterval) -> CGFloat in time > self.time(1) ? 1 : 3 }
        XCTAssertEqual(run(0, model: 1, screen: 0, closing: false, slide: slide), .model)
        assertLeashed(run(1, model: 1, screen: 0, closing: false, slide: slide), to: 0.5)
    }

    // MARK: Sightings not believed

    /// The owner's slow trackpad close at 437424.35, the row about 22pt up, the model a little above it and rising
    /// 0.12pt a refresh: the finder misread the row 15.4pt up, then 22pt again, then 15.3pt for six frames before it
    /// could read nothing. Each misread jumps over 6pt toward rest and stands as unread, the row last believed past
    /// 18pt up: the labels never drop below the model, 21.6pt up, and never jump.
    func testASlowClosesMisreadsTowardRestLeaveTheLabelsUp() {
        let screens: [CGFloat?] = [21.38, 21.47, 21.67, 21.81, 15.39, 22.03, 22.15, 22.22,
                                   15.36, 15.30, 15.31, 15.32, 15.39, 15.25, nil, nil, nil, nil]
        let fingers = { (time: TimeInterval) in 21.6 + 0.12 * CGFloat((time - self.time(0)) / self.frame) }
        for (index, screen) in screens.enumerated() {
            run(index, model: fingers(time(index)), screen: .some(screen), slide: fingers)
        }

        XCTAssertGreaterThanOrEqual(drawn.min() ?? 0, 21.6 - 1e-6)
        let jumps = zip(drawn, drawn.dropFirst()).map { abs($1 - $0) }
        XCTAssertLessThan(jumps.max() ?? 0, 0.5)
    }

    /// The owner's fast close at 437059.94, the row going up 6-8pt a refresh, the model 6pt behind it: every sighting
    /// is believed, the labels held 4pt below each.
    func testAFastClosesSightingsAreBelieved() {
        for (index, screen) in [8.95, 15.69, 21.81, 27.94, 35.46].enumerated() {
            assertLeashed(run(index, model: screen - 6, screen: screen), to: screen - 4, "frame \(index)")
        }
    }

    /// The owner's fast open at 437062.00, the row coming in 4-6pt a refresh, the model 6pt ahead of it: jumps toward
    /// rest go the open's way, and every sighting is believed, the labels held 4pt below each.
    func testAFastOpensSightingsAreBelieved() {
        for (index, screen) in [30.75, 24.90, 19.31, 15.02, 10.75].enumerated() {
            let outcome = run(index, model: screen - 6, screen: screen, closing: false)
            assertLeashed(outcome, to: screen - 4, "frame \(index)")
        }
    }

    /// A close's fingers turning back 6pt a refresh, the row with them, each sighting a refresh old: the row jumps
    /// toward rest as far as the model moved between the sightings, and is believed, the labels leashed to it.
    /// Disbelieved, the row last read 24pt up would hold them at 22pt.
    func testAClosesRowTurningBackWithTheFingersIsBelieved() {
        let fingers = { (time: TimeInterval) -> CGFloat in
            let refreshes = CGFloat((time - self.time(0)) / self.frame)
            return refreshes <= 3 ? 18 + 2 * refreshes : 24 - 6 * (refreshes - 3)
        }
        for index in 0..<7 {
            let model = fingers(time(index)), screen = fingers(time(index) - frame)
            run(index, model: model, screen: screen, slide: fingers)
            XCTAssertEqual(drawn[index], min(max(model, screen - 4), screen + 2), accuracy: 1e-6, "frame \(index)")
        }
    }

    /// Opening, a sighting more than 4pt back up from the latest believed, the model not moving up, stands as unread:
    /// the row last believed 20pt up holds the labels at 22pt. One 3pt back up is believed.
    func testAnOpensSightingJumpingBackUpIsNotBelieved() {
        for (index, screen) in [30, 25, 20].enumerated() {
            run(index, model: CGFloat(screen) - 2, screen: CGFloat(screen), closing: false)
        }

        assertLeashed(run(3, model: 15, screen: 27, closing: false), to: 22, "7pt back up")
        assertLeashed(run(4, model: 15, screen: 23, closing: false), to: 19, "3pt back up")
    }

    /// The correction says whether it believed a sighting, and judges by a model of a frame made within 50ms of the
    /// sighting's showing: later, nothing says which way the row goes, and the sighting is believed.
    func testOnlyAFreshModelJudgesTheSightings() {
        let model = ScreenCorrection.Model(place: up(22), closing: true)
        let sighting = { (points: CGFloat, shown: TimeInterval) in
            BarSighting(offset: -points, shown: shown, delivered: shown + 0.004)
        }
        XCTAssertTrue(correction.note(sighting(22, 100)))
        _ = correction.correct(model, now: 100.01)

        XCTAssertFalse(correction.note(sighting(15, 100.059)), "made 49ms before")
        XCTAssertTrue(correction.note(sighting(15, 100.061)), "made 51ms before")
        XCTAssertTrue(correction.note(BarSighting(offset: nil, shown: 100.07, delivered: 100.074)), "unread")
    }

    // MARK: - The row at rest, for the native look's capture

    /// The screen shows the row still at rest once two sightings in a row have it there, the latest fresh: not after
    /// one, nor with the row moving, nor once the stream has stalled.
    func testTheScreenShowsTheRowStillAtRestOnceTwoFreshSightingsHaveIt() {
        let sight = { (points: CGFloat, index: Int) in
            self.correction.note(BarSighting(offset: -points, shown: self.time(index), delivered: self.time(index)))
        }
        sight(0, 0)
        XCTAssertFalse(correction.showsRowStillAtRest(now: time(0)))
        sight(0, 1)
        XCTAssertTrue(correction.showsRowStillAtRest(now: time(1)))
        XCTAssertFalse(correction.showsRowStillAtRest(now: time(1) + ScreenCorrection.freshFor + 0.001))
        sight(2, 2)
        XCTAssertFalse(correction.showsRowStillAtRest(now: time(2)))
        sight(2, 3)
        XCTAssertFalse(correction.showsRowStillAtRest(now: time(3)), "still, but off rest")
    }
}
