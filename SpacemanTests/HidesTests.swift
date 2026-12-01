//
//  HidesTests.swift
//  SpacemanTests
//

import XCTest
@testable import Spaceman

/// The rules of the motions the host hides, apart from the tracker: how a hide starts, meets another, is held on by a
/// replayed motion and ends, and which screens it holds. Where the tracker starts, holds and ends them is
/// `MotionHiddenTests`'.
final class HidesTests: XCTestCase {

    private let primary = FakeSystem.screen.frame
    private let builtIn = FakeSystem.builtIn.frame

    // MARK: Starting

    func testNoSpanStartsNoHide() {
        var hides = Hides()
        hides.add(for: nil, from: 1, on: primary)
        XCTAssertTrue(hides.isEmpty)
    }

    /// A hide runs for its span from its trigger, on its screen or on every screen.
    func testAHideRunsForItsSpanFromItsTrigger() {
        var hides = Hides()
        hides.add(for: 0.25, from: 1, on: primary)
        hides.add(for: 0.5, from: 2, on: nil)
        XCTAssertFalse(hides.isEmpty)
        XCTAssertEqual(hides.all, [
            Hides.Hide(screen: primary, trigger: 1, until: 1.25), Hides.Hide(screen: nil, trigger: 2, until: 2.5),
        ])
    }

    // MARK: Meeting

    /// A second hide of the same screen inside the first restarts it from the second's trigger, past where the first
    /// would have ended.
    func testASecondHideOfTheSameScreenRunsFromTheLaterTrigger() {
        var hides = Hides()
        hides.add(for: 0.25, from: 1, on: primary)
        hides.add(for: 0.25, from: 1.125, on: primary)
        XCTAssertEqual(hides.all, [Hides.Hide(screen: primary, trigger: 1.125, until: 1.375)])
    }

    /// A shorter hide of the same screen inside a longer one runs on to the longer's end, and waits for a reading
    /// taken after the later trigger.
    func testAShorterHideOfTheSameScreenRunsOnToTheLongersEnd() {
        var hides = Hides()
        hides.add(for: 1, from: 1, on: primary)
        hides.add(for: 0.125, from: 1.25, on: primary)
        XCTAssertEqual(hides.all, [Hides.Hide(screen: primary, trigger: 1.25, until: 2)])
    }

    /// A hide timed from before one already there, as from a window server's event that came first, keeps the later
    /// trigger.
    func testAHideKeepsTheLaterTrigger() {
        var hides = Hides()
        hides.add(for: 0.25, from: 1.125, on: primary)
        hides.add(for: 0.25, from: 1, on: primary)
        XCTAssertEqual(hides.all, [Hides.Hide(screen: primary, trigger: 1.125, until: 1.375)])
    }

    /// Hides of every screen and of one screen, or of two screens, are apart: a shorter one never cuts a longer
    /// short.
    func testHidesOfOtherScreensNeverMeet() {
        var hides = Hides()
        hides.add(for: 1, from: 1, on: nil)
        hides.add(for: 0.125, from: 1.25, on: primary)
        hides.add(for: 0.125, from: 1.25, on: builtIn)
        XCTAssertEqual(hides.all, [
            Hides.Hide(screen: nil, trigger: 1, until: 2), Hides.Hide(screen: primary, trigger: 1.25, until: 1.375),
            Hides.Hide(screen: builtIn, trigger: 1.25, until: 1.375),
        ])
    }

    // MARK: Held on

    /// A replayed motion of one screen holds that screen's hide and every screen's on to its end, not another
    /// screen's; one of every screen holds them all; none is ever cut short.
    func testAMotionHoldsTheHidesOfTheScreensItMoves() {
        var hides = Hides()
        hides.add(for: 1, from: 1, on: nil)
        hides.add(for: 0.125, from: 1, on: primary)
        hides.add(for: 0.125, from: 1, on: builtIn)

        hides.hold(until: 1.5, on: primary)
        XCTAssertEqual(hides.all.map(\.until), [2, 1.5, 1.125])
        hides.hold(until: 1.8, on: nil)
        XCTAssertEqual(hides.all.map(\.until), [2, 1.8, 1.8])
    }

    // MARK: Ending

    /// Past its span, a hide carries on until a reading taken after its trigger is in hand.
    func testAHideEndsPastItsSpanOnceAReadingTakenSinceIsInHand() {
        var hides = Hides()
        hides.add(for: 0.25, from: 1, on: primary)
        hides.prune(at: 1.2, read: 1.1)
        XCTAssertFalse(hides.isEmpty)
        hides.prune(at: 1.3, read: 1)
        XCTAssertFalse(hides.isEmpty, "the reader stalled at the trigger")
        hides.prune(at: 1.3, read: 1.01)
        XCTAssertTrue(hides.isEmpty)
    }

    /// A replay drawing a screen's labels from partway through its motion cuts that screen's own hide short, to when
    /// it draws them, and lengthens none: every screen's hide and another screen's are left as they are.
    func testAReplayCutsItsScreensOwnHideShortAlone() {
        var hides = Hides()
        hides.add(for: 1, from: 1, on: nil)
        hides.add(for: 0.67, from: 1, on: primary)
        hides.add(for: 0.67, from: 1, on: builtIn)

        hides.cut(to: 1.42, on: primary)
        XCTAssertEqual(hides.all.map(\.until), [2, 1.42, 1.67])
        hides.cut(to: 1.9, on: primary)
        XCTAssertEqual(hides.all.map(\.until), [2, 1.42, 1.67], "never lengthened")
        XCTAssertEqual(hides.all.map(\.trigger), [1, 1, 1])
    }

    /// The hides of every screen end, as a swipe taken moves the bar up and down; a screen's own stay.
    func testEndingEveryScreensHidesLeavesEachScreensOwn() {
        var hides = Hides()
        hides.add(for: 2, from: 1, on: nil)
        hides.add(for: 2, from: 1, on: primary)
        hides.endAllScreen()
        XCTAssertEqual(hides.all.map(\.screen), [primary])
    }

    // MARK: Screens held

    /// A screen's hide holds that screen alone, every screen's holds each, and each screen held is listed once, in the
    /// order given.
    func testTheScreensHeldAreThoseAHideCoversEachOnce() {
        var hides = Hides()
        XCTAssertEqual(hides.held(among: [primary, builtIn]), [])
        hides.add(for: 1, from: 1, on: builtIn)
        XCTAssertEqual(hides.held(among: [primary, builtIn, builtIn]), [builtIn])
        hides.add(for: 1, from: 1, on: nil)
        XCTAssertEqual(hides.held(among: [builtIn, primary, primary]), [builtIn, primary])
    }
}
