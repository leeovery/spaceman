//
//  CloseStartWatch.swift
//  Spaceman
//
//  Tells when WindowManager starts moving the names row on a key's or a click's close, from its main thread's CPU
//  time, without Screen Recording: the rule, and the watch that samples the thread for it, on a thread of its own.
//
//  WindowManager reports the close in Accessibility and announces it (1508) as the close starts, and moves the row
//  22-92ms later in close3, sometimes holding it while the window server stalls and then jumping it onto its curve.
//  Nothing the window server answers moves with the row. WindowManager's main thread does: it spends 27-55ms of CPU
//  setting the close up, mostly before the 1508, and once the row moves it does about 1.4ms of work each frame. Its
//  first such burst came within 2ms of the row's first moved frame, or a frame before it, in 8 of close3's 9 closes
//  (`macos27-bar.md` section 7; `close_signal.py` and `close_start.py` on the `tools/close-signal` branch).
//

import Darwin
import Foundation

/// Reads the moment a close starts from the host's main thread: the first burst of its CPU time, begun after the
/// watch did and over once the thread has rested `quiet`, that took between `least` and `most` of CPU. That is the
/// first of the row's per-frame bursts. Sampled every `period`; the labels are let go `cap` after the close's event
/// with none seen.
struct CloseStartRule: Equatable {
    /// The least CPU a burst takes to count: the row's per-frame bursts took 1.3-1.7ms in close3, the thread's others
    /// with the row at rest 0.1-0.5ms.
    var least: TimeInterval
    /// The most: the close's setup took 27-55ms, and a burst of 7.7ms came 31ms before one close's row moved.
    var most: TimeInterval
    /// How long the thread rests before a burst is over: the row's bursts are a frame, about 15ms of rest, apart.
    var quiet: TimeInterval
    /// How often the thread is sampled.
    var period: TimeInterval
    /// How long after the close's event the labels are let go with no burst seen: past close3's latest start, 92ms,
    /// and about close2's, 102ms.
    var cap: TimeInterval
}

/// What a watch sees.
enum CloseStartEvent: Equatable {
    /// The thread's CPU time moving from `start` for `cpu` seconds of CPU over `span`; `running` where it was moving
    /// as the watch began, its start unknown.
    case burst(start: TimeInterval, cpu: TimeInterval, span: TimeInterval, running: Bool)
    /// The rule's burst, begun at the time given: the close has started.
    case fired(TimeInterval)
}

/// The rule applied to a thread's CPU time, sample by sample.
struct CloseStartDetector {
    let rule: CloseStartRule
    /// When the rule's burst began, once one has.
    private(set) var fired: TimeInterval?
    private var last: (time: TimeInterval, cpu: TimeInterval)?
    private var burst: Burst?
    private var samples = 0

    private struct Burst {
        var start: TimeInterval
        var moved: TimeInterval
        var cpu: TimeInterval
        var running: Bool
    }

    init(rule: CloseStartRule) {
        self.rule = rule
    }

    /// Takes the thread's CPU time, `cpu` seconds, sampled at `time`: the bursts that end with it, and the rule's
    /// firing if it does. Nothing more once it has fired.
    mutating func feed(at time: TimeInterval, cpu: TimeInterval) -> [CloseStartEvent] {
        guard fired == nil else { return [] }
        samples += 1
        defer { last = (time, cpu) }
        guard let last else { return [] }
        let moved = cpu - last.cpu
        if moved > 0 {
            if var going = burst {
                going.cpu += moved
                going.moved = time
                burst = going
            } else {
                // Moving between the first two samples: it may have begun before the watch.
                burst = Burst(start: time, moved: time, cpu: moved, running: samples == 2)
            }
            return []
        }
        // A rest of `quiet` itself ends it, whichever way the samples' times round.
        guard let ended = burst, time - ended.moved >= rule.quiet - 1e-9 else { return [] }
        burst = nil
        var seen = [CloseStartEvent.burst(
            start: ended.start, cpu: ended.cpu, span: ended.moved - ended.start, running: ended.running)]
        if !ended.running, (rule.least...rule.most).contains(ended.cpu) {
            fired = ended.start
            seen.append(.fired(ended.start))
        }
        return seen
    }

    /// The burst still going as the watch ends, if any.
    mutating func finish() -> [CloseStartEvent] {
        guard let going = burst else { return [] }
        burst = nil
        return [.burst(start: going.start, cpu: going.cpu, span: going.moved - going.start, running: going.running)]
    }
}

/// Samples the host's main thread for a close's start on a thread of its own, from the close's event until the rule
/// fires or its cap passes, and is silent otherwise. Read-only: the thread's CPU time through `proc_pidinfo`, which
/// needs no permission for a process of the same user.
final class CloseStartWatch: CloseStartWatching, @unchecked Sendable {

    private let rule: CloseStartRule
    private let lock = NSLock()
    /// Counts the watches started and stopped: a sampling thread whose count is no longer current stops.
    private var generation = 0
    private var seen: [CloseStartEvent] = []
    /// Each process's main thread, as `proc_pidinfo` names it, found once. Main thread only.
    private var mainThreads: [pid_t: UInt64] = [:]

    init(rule: CloseStartRule) {
        self.rule = rule
    }

    func start(watching pid: pid_t, from time: TimeInterval) -> Bool {
        guard let thread = mainThread(of: pid) else { return false }
        lock.lock()
        generation += 1
        let current = generation
        seen = []
        lock.unlock()
        let sampler = Thread { [self] in sample(thread, of: pid, until: time + rule.cap, generation: current) }
        sampler.qualityOfService = .userInteractive
        sampler.name = "Spaceman close start watch"
        sampler.start()
        return true
    }

    func take() -> [CloseStartEvent] {
        lock.lock()
        defer { lock.unlock() }
        let taken = seen
        seen = []
        return taken
    }

    func stop() {
        lock.lock()
        generation += 1
        seen = []
        lock.unlock()
    }

    /// The main thread of process `pid`, as found before or found now; nil where it can't be read.
    private func mainThread(of pid: pid_t) -> UInt64? {
        if let known = mainThreads[pid], Self.cpu(of: known, in: pid) != nil { return known }
        mainThreads[pid] = nil
        guard let found = Self.firstThread(of: pid), Self.cpu(of: found, in: pid) != nil else { return nil }
        mainThreads = [pid: found]
        return found
    }

    /// Samples `thread` of `pid` every `period` until `deadline` (system uptime), the rule fires, or the watch is
    /// stopped or started afresh.
    private func sample(_ thread: UInt64, of pid: pid_t, until deadline: TimeInterval, generation current: Int) {
        var detector = CloseStartDetector(rule: rule)
        while true {
            let now = ProcessInfo.processInfo.systemUptime
            guard now < deadline, let cpu = Self.cpu(of: thread, in: pid) else { break }
            let events = detector.feed(at: now, cpu: cpu)
            guard hand(events, generation: current), detector.fired == nil else { return }
            Thread.sleep(forTimeInterval: rule.period)
        }
        _ = hand(detector.finish(), generation: current)
    }

    /// Hands `events` to the main thread's next `take`, while the watch that saw them is current: whether it is.
    private func hand(_ events: [CloseStartEvent], generation current: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard current == generation else { return false }
        seen += events
        return true
    }

    /// The first thread `proc_pidinfo` lists for `pid`, its main thread.
    static func firstThread(of pid: pid_t) -> UInt64? {
        var threads = [UInt64](repeating: 0, count: 256)
        let size = Int32(threads.count * MemoryLayout<UInt64>.size)
        guard proc_pidinfo(pid, PROC_PIDLISTTHREADS, 0, &threads, size) >= Int32(MemoryLayout<UInt64>.size)
        else { return nil }
        return threads[0]
    }

    /// The CPU time `thread` of `pid` has used, user and system, in seconds; nil where it can't be read.
    static func cpu(of thread: UInt64, in pid: pid_t) -> TimeInterval? {
        var info = proc_threadinfo()
        let size = Int32(MemoryLayout<proc_threadinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTHREADINFO, thread, &info, size) == size else { return nil }
        return TimeInterval(info.pth_user_time + info.pth_system_time) / 1_000_000_000
    }
}
