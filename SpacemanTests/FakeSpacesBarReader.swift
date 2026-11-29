//
//  FakeSpacesBarReader.swift
//  SpacemanTests
//
//  A reader of a fake host's Spaces Bars through the app's own read logic, any fake host's Accessibility answering it,
//  the test deciding what the host shows and how slowly it answers.
//

import AppKit
import XCTest
@testable import Spaceman

/// The calls of one read of a host hung until `hungUntil`, made one after another from when the read was asked for: a
/// call made while the host hangs waits for it, or times out first. The host answers the read `latency` after it began
/// answering, once it is no longer busy and the calls are done; or, the last call having timed out, at once.
struct HostCalls: Equatable {
    /// How long a call on the host's application element waits: the AX timeout the reader's app element is given.
    static let appTimeout = TimeInterval(AXApps.axMessagingTimeout)

    /// How long a call on an element with no messaging timeout of its own waits: the global default, about 6 seconds
    /// by Apple's documentation of `AXUIElementSetMessagingTimeout`.
    static let defaultTimeout: TimeInterval = 6

    private let hungUntil: TimeInterval
    /// When the next call is made.
    private var clock: TimeInterval
    /// Since when the host has been answering: since the read was asked for, or the last call that timed out.
    private var answering: TimeInterval
    /// Whether the last call timed out.
    private(set) var timedOut = false

    init(from asked: TimeInterval = 0, hungUntil: TimeInterval = 0) {
        self.hungUntil = hungUntil
        clock = asked
        answering = asked
    }

    /// A call that waits up to `timeout`: whether the host answers it.
    mutating func call(waitingUpTo timeout: TimeInterval) -> Bool {
        guard hungUntil - clock <= timeout else {
            clock += timeout
            answering = clock
            timedOut = true
            return false
        }
        clock = max(clock, hungUntil)
        timedOut = false
        return true
    }

    /// When the read answers, its calls made.
    func answer(latency: TimeInterval, busyUntil: TimeInterval) -> TimeInterval {
        timedOut ? clock : max(answering + latency, busyUntil, clock)
    }
}

/// A fake host's Accessibility, answered from what the host shows, which a test moves, each call timed as `calls` has
/// it: a call that times out fails, a hang is fixed when the read is asked for, and once one call answers no later
/// call of the read can time out, so a read's calls and their times hang on what it asks, not on what the host shows.
protocol FakeHostAccessibility: AXClient, AnyObject {
    /// What the host shows.
    associatedtype Shown
    var shown: Shown { get set }
    /// The calls of the read under way, or of the poll's look for Mission Control.
    var calls: HostCalls { get set }
    /// How a trace names the host, as in "dock answers in 1ms".
    static var traceName: String { get }
}

/// A fake host's Spaces Bars as `SpacesBarReader` reads them, by its own `BarFollower` through the host's fake
/// Accessibility, as the environment's bar source finds and normalises them, from a host the test moves. A request
/// starts one read, unless one is under way, stamped just after it is asked for, as the reader stamps it once on its
/// queue. Its calls, timed by `HostCalls`, tell when it answers: `latency` after it is asked for, or once the host is
/// no longer busy or hung, or as a call on a host hung longer times out. What it reads is the host as it answers. The
/// latest reading is a read that lands within the wait, or else the one before: what the host showed as it answered,
/// and the thumbnail it had selected on each bar measured, by its element.
final class FakeSpacesBarReader<Accessibility: FakeHostAccessibility>: BarReader {

    /// A read asked for: of what, when, and with the host hung until when, which its calls wait on.
    private struct Read {
        let session: Int
        let subject: ReadingQueue.Subject
        let asked: TimeInterval
        let hungUntil: TimeInterval
        let remeasure: Bool
        let force: Bool
        let follows: (BarLayout) -> Bool
    }

    var shown: Accessibility.Shown { accessibility.shown }
    /// How long the host takes to answer a read once it isn't busy.
    var latency: TimeInterval = 0.001
    /// Until when the host is slow, as while the Dock animates Mission Control open: each call answered within the AX
    /// timeout, but no read finished before then.
    private(set) var busyUntil: TimeInterval = 0
    /// Until when the host answers no call, as when hung.
    private(set) var hungUntil: TimeInterval = 0
    /// Told what each read that lands did, when it did more than follow the bars.
    var onRead: ((String) -> Void)?
    /// A time as the trace writes it.
    var seconds: (TimeInterval) -> String = { TraceLog.number($0, 4) }
    /// The latest answer time of a read landed ahead of now, as a frame's wait lands one: what it read was the host as
    /// it was when landed, so the host must not change before then.
    private(set) var answeredAhead: TimeInterval = 0

    private let now: () -> TimeInterval
    private let accessibility: Accessibility
    private let finding: BarFinding
    private var follower: BarFollower

    private var reading = BarReading()
    private var session = 0
    private var subject = ReadingQueue.Subject()
    /// The read under way, its calls as made when it was asked for, and when it answers.
    private var inFlight: (read: Read, calls: HostCalls, answers: TimeInterval)?
    private var measureRequested = false
    private var lastLag: TimeInterval?

    /// A reader of the host `accessibility` answers for, on `environment`'s clock, as its bar source finds, normalises
    /// and measures the bars, their captions matched with its spaces and names, as its geometry places them.
    init(environment: TrackerEnvironment, accessibility: Accessibility) {
        now = environment.now
        self.accessibility = accessibility
        var source = environment.source
        source.ax = accessibility
        finding = source.finding
        follower = BarFollower(source: source, matcher: CaptionMatcher(environment: environment))
    }

    /// Whether the host, by its application element `app`, shows Mission Control as its bar finding tells it for the
    /// poll: the calls made now, the first waiting out a hang as its element has it.
    func showsMissionControl(in app: AXUIElement) -> Bool {
        accessibility.calls = HostCalls(from: now(), hungUntil: hungUntil)
        return finding.showsMissionControl(app, accessibility)
    }

    /// The host showing something else from now on: a read due to land before now answers with what it showed.
    func show(_ change: (inout Accessibility.Shown) -> Void) {
        changing()
        change(&accessibility.shown)
    }

    /// The host busy until `time`: no read lands before then.
    func busy(until time: TimeInterval) {
        changing()
        busyUntil = time
    }

    /// The host hung until `time`: a call made before then waits for it, or times out first, as its element has it.
    func hang(until time: TimeInterval) {
        changing()
        hungUntil = time
    }

    /// The host, or the spaces or names it shows, about to change: a read due to land before now answers with them as
    /// they were. A trace harness fails a change scripted inside a read landed ahead, which answered with them as they
    /// were later.
    func changing() {
        land(before: now())
    }

    /// The host answering `latency` after each read is asked for, from now.
    func answer(after latency: TimeInterval) {
        changing()
        self.latency = latency
    }

    // MARK: BarReader

    func begin(_ subject: ReadingQueue.Subject) {
        session += 1
        reading = BarReading(session: session)
        self.subject = subject
    }

    func end() {
        session += 1
        reading = BarReading(session: session)
    }

    func latest(waitingUpTo timeout: TimeInterval) -> BarReading {
        land(before: now() + timeout, including: true)
        return reading
    }

    func request(remeasure: Bool, follows: @escaping (BarLayout) -> Bool) {
        let asked = now()
        land(before: asked, including: true)
        guard inFlight == nil else { return }
        let read = Read(session: session, subject: subject, asked: asked, hungUntil: hungUntil, remeasure: remeasure,
                        force: measureRequested, follows: follows)
        measureRequested = false
        // A call that times out fails, so the calls a read makes until the host answers one, and how long they take,
        // hang on what the follower measured alone, not on what the host shows: a copy making them now times the read
        // the follower makes as it lands.
        var probe = follower
        let calls = run(read, on: &probe).calls
        inFlight = (read, calls, calls.answer(latency: latency, busyUntil: busyUntil))
    }

    func remeasureSoon() {
        measureRequested = true
    }

    // MARK: Reading

    /// Lands the read under way if it answers before `time`, or at it, `including` it.
    private func land(before time: TimeInterval, including: Bool = false) {
        guard let flight = inFlight, flight.answers < time || including && flight.answers <= time else { return }
        inFlight = nil
        let read = flight.read, answers = flight.answers
        if answers > now() { answeredAhead = max(answeredAhead, answers) }
        let ran = run(read, on: &follower)
        XCTAssertEqual(ran.calls, flight.calls, "a read's calls hang on what the host shows")
        var fresh = ran.reading
        fresh.answered = answers
        fresh.requested = read.asked
        guard fresh.session == session else {
            onRead?("an earlier session's read, answered at \(seconds(answers)), discarded")
            return
        }
        if let note = Self.note(on: ran.change, of: fresh, timedOut: ran.calls.timedOut) { onRead?(note) }
        reading = fresh
        let lag = answers - read.asked
        if lastLag.map({ abs($0 - lag) > 0.0005 }) ?? true {
            onRead?(String(format: "\(Accessibility.traceName) answers in %.0fms", lag * 1000))
        }
        lastLag = lag
    }

    /// `read` made through `follower` of the host as it shows now, its calls timed from when it was asked for: what
    /// it read, what it did beyond following the bars, and its calls.
    private func run(_ read: Read, on follower: inout BarFollower)
        -> (reading: BarReading, change: BarFollower.Change?, calls: HostCalls) {
        accessibility.calls = HostCalls(from: read.asked, hungUntil: read.hungUntil)
        let (reading, change) = follower.read(
            session: read.session, subject: read.subject, remeasure: read.remeasure, force: read.force,
            follows: read.follows, at: read.asked + Self.queueDelay)
        return (reading, change, accessibility.calls)
    }

    /// What a read that landed did, for the trace, when it did more than follow the bars as measured: `reading` its
    /// reading, `timedOut` whether its last call timed out.
    private static func note(on change: BarFollower.Change?, of reading: BarReading, timedOut: Bool) -> String? {
        let host = Accessibility.traceName
        switch change {
        case nil: return nil
        case .shifted(let dx)?: return "\(host) moves the layout \(TraceLog.number(dx, 1))"
        case .followedThumbnails?: return "\(host) follows the thumbnails"
        case .measured? where timedOut: return "\(host) times out"
        case .measured? where reading.layouts.isEmpty: return "\(host) measures no bar"
        case .measured?: return "\(host) measures" + (reading.mismatch.map { ", " + $0 } ?? "")
        }
    }

    /// How long after it is asked for a read starts on the reader's queue, stamping its reading then: never in the
    /// same instant, invented.
    private static var queueDelay: TimeInterval { 0.000_001 }
}
