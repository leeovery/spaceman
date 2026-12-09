//
//  CloseStartRuleTests.swift
//  SpacemanTests
//
//  The rule that tells when WindowManager starts moving the names row on a key's or a click's close, from its main
//  thread's CPU time, on the owner's close3: nine closes from a resting names row, 4 by the keyboard, 3 of them
//  stalls, and 5 by a click, filmed by film27 while closesignal logged WindowManager's main thread. The fixture,
//  `Fixtures/CloseStart/close3.json`, keeps each close's 1508 (`event`, system uptime), the row's last frame at rest
//  and first moved frame on the film, and every burst of the main thread's CPU time from 60ms before the 1508 to
//  200ms after it, as closesignal logged them: its start and its CPU, in milliseconds from the 1508. closesignal's
//  poll stamped each burst's start and its CPU, but its length only to the poll's gaps, so each burst here uses its
//  CPU flat out from its start, sampled as the watch samples it, every millisecond from the 1508 until the cap.
//

import XCTest
@testable import Spaceman

final class CloseStartRuleTests: XCTestCase {

    private struct Fixture: Decodable {
        let closes: [Close]
    }

    /// One close of close3, its times in milliseconds from its 1508.
    private struct Close: Decodable {
        let kind: String
        let stall: Bool
        let event: Double
        let lastAtRest: Double
        let firstMoved: Double
        /// Each burst's start and CPU.
        let bursts: [[Double]]
    }

    private let rule = WindowManagerMotion.watchedClose.rule

    private static let close3: [Close] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/CloseStart/close3.json")
        do {
            return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url)).closes
        } catch {
            XCTFail("close3's fixture: \(error)")
            return []
        }
    }()

    /// What the watch sees of a main thread whose bursts start at `bursts`' times using their CPU, both in
    /// milliseconds from the close's event: sampled every millisecond from the event until the rule fires or the cap
    /// passes, a burst first seen at the sample after it starts. When it fired and when it knew, in whole
    /// milliseconds from the event, and every event it saw.
    private func watch(_ bursts: [[Double]]) -> (fired: Double?, knownAt: Double?, events: [CloseStartEvent]) {
        let flat = bursts.map { (start: $0[0] / 1000, cpu: $0[1] / 1000) }
        var detector = CloseStartDetector(rule: rule)
        var events: [CloseStartEvent] = []
        var sample = 0
        while true {
            let time = Double(sample) / 1000
            guard time < rule.cap else { return (nil, nil, events + detector.finish()) }
            events += detector.feed(at: time, cpu: FakeCloseStartWatch.cpu(of: flat, at: time))
            if let fired = detector.fired { return ((fired * 1000).rounded(), Double(sample), events) }
            sample += 1
        }
    }

    func testTheFixtureIsClose3sNineClosesFromTheNamesRow() {
        let closes = Self.close3
        XCTAssertEqual(closes.map(\.kind), ["key", "key", "key", "key", "click", "click", "click", "click", "click"])
        XCTAssertEqual(closes.map(\.stall), [true, false, true, true, false, false, false, false, false])
        XCTAssertEqual(rule.period, 0.001, "the helper samples every millisecond, as the watch does")
    }

    /// In 8 of the 9 the rule fires on the row's first per-frame burst: at its first moved frame, give or take the
    /// millisecond the watch samples by and the probe's own, in 3 keys and 2 clicks; a frame before it in 3 clicks,
    /// after the row's last frame at rest. In close 1, a stall, the main thread stays busy past the cap.
    func testTheRuleFiresWithTheRowsStartInEightOfClose3sNineCloses() {
        let fired = Self.close3.map { watch($0.bursts).fired }
        XCTAssertEqual(fired, [nil, 61, 82, 58, 19, 28, 22, 40, 23])
        for (close, fired) in zip(Self.close3, fired) {
            guard let fired else { continue }
            XCTAssertGreaterThanOrEqual(fired, close.lastAtRest - 1, "\(close.kind) close at \(close.event)")
            XCTAssertLessThanOrEqual(fired, close.firstMoved + 2, "\(close.kind) close at \(close.event)")
        }
        let atTheRowsStart = zip(Self.close3, fired).filter { close, fired in
            fired.map { abs($0 - close.firstMoved) <= 2 } ?? false
        }
        XCTAssertEqual(atTheRowsStart.map(\.0.kind), ["key", "key", "key", "click", "click"])
    }

    /// Close 3, a stall: the main thread sets the close up from 26ms before the 1508, the row held at rest 82ms while
    /// the window server stalls, then the first frame's burst comes as the row jumps 22pt onto its curve. The rule
    /// fires at it, and knows a burst of 1.39ms is over once the thread has rested 5ms.
    func testAStallsCloseFiresAsItsRowJumps() throws {
        let close = Self.close3[2]
        XCTAssertTrue(close.stall)
        let seen = watch(close.bursts)
        XCTAssertEqual(seen.fired, 82)
        XCTAssertEqual(seen.knownAt, 82 + 1 + 5)
        XCTAssertEqual(close.firstMoved, 81.9)
    }

    /// Click 6: the first frame's burst comes 27ms after the 1508, seen at the next millisecond, a frame before the
    /// row's first moved frame.
    func testAClickCloseFiresAFrameBeforeItsRowMoves() {
        let close = Self.close3[5]
        XCTAssertEqual(close.kind, "click")
        XCTAssertEqual(watch(close.bursts).fired, 28)
        XCTAssertEqual(close.firstMoved - 28, 15.4, accuracy: 1e-9)
    }

    /// Close 1, a stall: the main thread works 55ms of CPU from 38ms after the 1508, through the row's first moved
    /// frame 92ms in, and again from 124ms: no burst is small enough before the cap, 100ms after the 1508, which lets
    /// the labels go a frame after the row moved.
    func testAStallWhoseThreadStaysBusyNeverFires() {
        let close = Self.close3[0]
        XCTAssertTrue(close.stall)
        let seen = watch(close.bursts)
        XCTAssertNil(seen.fired)
        XCTAssertEqual(seen.events.count, 1)
        guard case let .burst(start, cpu, _, running)? = seen.events.first else { return XCTFail("no burst") }
        XCTAssertEqual(start * 1000, 38, accuracy: 1e-6)
        XCTAssertEqual(cpu * 1000, 54.99, accuracy: 1e-6)
        XCTAssertFalse(running)
        XCTAssertLessThan(close.firstMoved, rule.cap * 1000)
        XCTAssertGreaterThan(close.firstMoved + 1000.0 / 60, rule.cap * 1000)
    }

    /// The setup still running as the watch begins, in 8 of the 9, is never the close's start, however little of it
    /// is left: here 0.97ms, in close 4.
    func testTheSetupStillRunningAsTheWatchBeginsNeverFires() {
        let close = Self.close3[3]
        let seen = watch(close.bursts)
        guard case let .burst(start, cpu, _, running)? = seen.events.first else { return XCTFail("no burst") }
        XCTAssertTrue(running)
        XCTAssertEqual(start, 0.001, accuracy: 1e-9)
        XCTAssertEqual(cpu * 1000, 0.97, accuracy: 1e-6)
        XCTAssertEqual(seen.fired, 58)
        let begunBefore = Self.close3.filter { close in
            watch(close.bursts).events.contains { event in
                if case .burst(_, _, _, true) = event { return true }
                return false
            }
        }
        XCTAssertEqual(begunBefore.count, 8)
    }

    /// Close 2's burst of 7.67ms, 29ms after the 1508 and 31ms before the row moved, is more than a frame's: the rule
    /// waits for the first frame's.
    func testABurstBiggerThanAFramesIsSkipped() {
        let close = Self.close3[1]
        let seen = watch(close.bursts)
        XCTAssertTrue(seen.events.contains { event in
            if case let .burst(start, cpu, _, false) = event { return abs(start - 0.030) < 1e-9 && cpu > rule.most }
            return false
        })
        XCTAssertEqual(seen.fired, 61)
    }

    /// A burst of 0.3ms, as WindowManager's frames at rest and Spaceman's own reads of it take, is too little.
    func testABurstAsSmallAsARestingFramesIsTooLittle() {
        let seen = watch([[20.5, 0.3], [40.5, 1.4]])
        XCTAssertEqual(seen.fired, 41)
    }

    /// The burst counts only once it is over: a thread that rests less than 5ms between bursts runs them together,
    /// here into one too big to count, from 21 to 31ms.
    func testBurstsLessThanFiveMillisecondsApartRunTogether() {
        let seen = watch([[20.5, 2.6], [27.5, 2.6], [60.5, 1.4]])
        XCTAssertEqual(seen.fired, 61)
        guard case let .burst(start, cpu, span, running)? = seen.events.first else { return XCTFail("no burst") }
        XCTAssertEqual(start, 0.021)
        XCTAssertEqual(cpu, 0.0052, accuracy: 1e-9)
        XCTAssertEqual(span, 0.010, accuracy: 1e-9)
        XCTAssertFalse(running)
    }

    /// The live watch reads a process's main thread's CPU time: here the tests' own, which this test works.
    func testTheWatchReadsAProcesssMainThread() throws {
        XCTAssertTrue(Thread.isMainThread)
        let pid = getpid()
        let thread = try XCTUnwrap(CloseStartWatch.firstThread(of: pid))
        let before = try XCTUnwrap(CloseStartWatch.cpu(of: thread, in: pid))
        var sum = 0.0
        for step in 0..<2_000_000 { sum += Double(step).squareRoot() }
        XCTAssertGreaterThan(sum, 0)
        let after = try XCTUnwrap(CloseStartWatch.cpu(of: thread, in: pid))
        XCTAssertGreaterThan(after, before)
        XCTAssertNil(CloseStartWatch.cpu(of: thread, in: -1))
    }

    /// Once fired, the detector takes no more.
    func testTheRuleFiresOnce() {
        var detector = CloseStartDetector(rule: rule)
        var fired: [CloseStartEvent] = []
        let bursts = [(start: 0.0205, cpu: 0.001), (start: 0.0405, cpu: 0.001)]
        for sample in 0..<100 {
            let time = Double(sample) / 1000
            fired += detector.feed(at: time, cpu: FakeCloseStartWatch.cpu(of: bursts, at: time)).filter { event in
                if case .fired = event { return true }
                return false
            }
        }
        XCTAssertEqual(fired, [.fired(0.021)])
    }
}
