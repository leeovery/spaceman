// Films the top of macOS 27's main display while driving Mission Control, to measure the Spaces Bar.
// Three ScreenCaptureKit films (native.mov without Spaceman and shown.mov with it, both with the cursor; labels.mov
// with Spaceman's label windows alone, on magenta, without it), a 10ms AX sampler of the bar, the window server's
// notifications, the pointer moves and the phase marks all log onto one systemUptime timeline in <out-dir>/log.txt.
// Every step checks Mission Control's state in WindowManager's AX tree; anything unexpected aborts cleanly, leaving
// Mission Control closed, no key held and the pointer where it was. The third film gives the capture and the encoder
// more to keep up with, a cost not yet measured: each film's `finished` line gives its average rate and each frame
// it couldn't keep is logged.
//
//   film27 <out-dir> <expected-desktop-count> [entry-x ...]
//   film27 <out-dir> <expected-desktop-count> --entries [entry-x ...]
//                                       maps where the thumbnails lay out for each entry x; no sweeps
//   film27 <out-dir> <expected-desktop-count> --opens [repeats]
//                                       opens Mission Control each way it can (5 times by default), closing each
//   film27 <out-dir> --probe            opens Mission Control twice, recording in both layouts the bar's AX on
//                                       every display, the windows over the bar and Spaceman's state
//   film27 <out-dir> --watch [seconds]  films for 20s (or `seconds`), or until Ctrl+C, while the owner swipes,
//                                       clicks and presses keys; drives nothing, and logs the trackpad's dock-swipe
//                                       events, the left button, every 1508, the windows on screen every 5ms and
//                                       WindowManager's top-level AX children too
//   film27 --selftest <out-dir>        films for 2s; never touches Mission Control or the pointer
//
// Any of them also takes:
//   --band <points>   films the top <points> of the display (default 200), for the thumbnails' whole close
//   --corners         reads AX positions as top-left corners; by default they're read as centres (see `onScreen`)
import AppKit
import ApplicationServices
import AVFoundation
import CoreMedia
import ScreenCaptureKit

// MARK: - Time and log

func up() -> Double { ProcessInfo.processInfo.systemUptime }
func rest(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }
func sleep(until time: Double) { let wait = time - up(); if wait > 0 { Thread.sleep(forTimeInterval: wait) } }

/// Each line to the log file and echoed to stdout. A write that fails is let go, never raised: a closed terminal
/// (a hang-up, a dead pipe) must not stop an abort from closing Mission Control. Nor may a stdout that blocks (a
/// `| less` not scrolled, a `| tee` stopped): it's echoed from a queue of its own, and once `echoLimit` lines wait
/// there, or a write fails, the echo stops for good. The file keeps every line.
final class Log: @unchecked Sendable {
    static let echoLimit = 1000

    private let lock = NSLock()
    private var file: FileHandle?
    private var echoing = true
    private var waiting = 0
    private let echo = DispatchQueue(label: "log echo")
    private let echoes = DispatchGroup()

    func open(_ url: URL) {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        file = try? FileHandle(forWritingTo: url)
    }
    func line(_ text: String, at time: Double = up()) {
        let data = Data((String(format: "%.6f ", time) + text + "\n").utf8)
        lock.withLock {
            try? file?.write(contentsOf: data)
            guard echoing else { return }
            guard waiting < Self.echoLimit else {
                echoing = false
                let note = String(format: "%.6f stdout fell %d lines behind: no more echoed\n", up(), Self.echoLimit)
                try? file?.write(contentsOf: Data(note.utf8))
                return
            }
            waiting += 1
            echo.async(group: echoes) { [self] in
                let written = (try? FileHandle.standardOutput.write(contentsOf: data)) != nil
                lock.withLock { waiting -= 1; if !written { echoing = false } }
            }
        }
    }
    func mark(_ name: String) { line("mark \(name)") }
    /// Closes the file once the echo has caught up, or has had half a second to.
    func close() {
        _ = echoes.wait(timeout: .now() + 0.5)
        lock.withLock { try? file?.close(); file = nil }
    }
}
let log = Log()

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private final class Slot<T>: @unchecked Sendable {
    var value: T?
    let filled = DispatchSemaphore(value: 0)
}

/// Blocks on a completion-handler API; throws if it hasn't answered within `timeout`.
func blocking<T>(_ what: String, timeout: Double = 5, _ call: (@escaping (T) -> Void) -> Void) throws -> T {
    let slot = Slot<T>()
    call { slot.value = $0; slot.filled.signal() }
    guard slot.filled.wait(timeout: .now() + timeout) == .success, let value = slot.value else {
        throw Failure("\(what): no answer within \(timeout)s")
    }
    return value
}

/// SCStream stamps frames in the host-time clock (mach_absolute_time); this maps that clock onto `systemUptime`.
/// The offset is measured, not assumed zero, taking the tightest of 50 brackets of one host-clock read.
enum HostClock {
    static let (offset, bracket): (Double, Double) = {
        var best = (offset: 0.0, bracket: Double.infinity)
        for _ in 0..<50 {
            let before = up()
            let host = CMClockGetTime(CMClockGetHostTimeClock()).seconds
            let after = up()
            if after - before < best.bracket { best = ((before + after) / 2 - host, after - before) }
        }
        return best
    }()
    static func uptime(_ time: CMTime) -> Double { time.seconds + offset }
    static func uptime(machTime: UInt64) -> Double { uptime(CMClockMakeHostTimeFromSystemUnits(machTime)) }
}

// MARK: - Films

/// Films one ScreenCaptureKit stream into an H.264 movie, logging each written frame at its uptime.
/// Frames the writer can't take yet wait in a backlog, in order and with their own times, so none are dropped;
/// they're copied first, since holding the stream's own buffers would starve its 8-deep pool.
final class Film: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private struct Frame {
        let pixels: CVPixelBuffer
        let time: CMTime
        let displayTime: UInt64?
    }
    private enum Offer { case taken, notReady, failed }

    static let backlogCap = 120
    let name: String
    private let queue: DispatchQueue
    private let writer: AVAssetWriter
    private let receiver: AVAssetWriterInput.PixelBufferReceiver
    private var stream: SCStream?
    // Touched only on `queue`.
    private var written = 0
    private var firstWritten: Double?
    private var lastWritten: Double?
    private var sessionStarted = false
    private var finishing = false
    private var finished = false
    private var backlog: [Frame] = []
    private var retryScheduled = false
    private var burstQueued = 0
    private var burstDeepest = 0
    private var copies: CVPixelBufferPool?

    init(name: String, url: URL, width: Int, height: Int) throws {
        self.name = name
        queue = DispatchQueue(label: "film27.\(name)", qos: .userInteractive)
        try? FileManager.default.removeItem(at: url)
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Int(40e6 * max(1, Double(height) / 400)),
                AVVideoExpectedSourceFrameRateKey: filmRate, AVVideoMaxKeyFrameIntervalKey: filmRate,
            ],
        ])
        guard writer.canAdd(input) else { throw Failure("\(name): the writer won't take a \(width)x\(height) input") }
        receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)
        super.init()
    }

    func start(filter: SCContentFilter, config: SCStreamConfiguration) throws {
        try writer.start()
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            let error: Error? = try blocking("\(name) start") { done in stream.startCapture { done($0) } }
            if let error { throw Failure("\(name): capture: \(error.localizedDescription)") }
        } catch {
            writer.cancelWriting()
            throw error
        }
        self.stream = stream
        log.line("\(name) filming \(config.width)x\(config.height) px, the top \(number(filmHeight))pt, "
                 + "at most \(filmRate) frames a second")
    }

    func stop() {
        guard let stream else { return }
        self.stream = nil
        log.line("\(name) stopping")
        do {
            let error: Error? = try blocking("\(name) stop") { done in stream.stopCapture { done($0) } }
            if let error { log.line("\(name) stop: \(error.localizedDescription)") }
        } catch { log.line("\(error)") }
        let started = queue.sync {
            finishing = true
            flushBacklog(within: 5)
            finished = true
            return sessionStarted
        }
        guard started else { writer.cancelWriting(); log.line("\(name) no frames written"); return }
        receiver.finish()
        let writer = writer
        _ = try? blocking("\(name) finish", timeout: 10) { done in writer.finishWriting { done(()) } }
        let (count, span) = queue.sync { (written, (lastWritten ?? 0) - (firstWritten ?? 0)) }
        let rate = span > 0 ? String(format: ", %.1f a second on average", Double(count - 1) / span) : ""
        log.line("\(name) finished: \(counted(count, "frame"))\(rate), writer status \(writer.status.rawValue) "
                 + describe(writer.error))
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !finishing, buffer.isValid, let info = FrameInfo(buffer), info.complete,
              let pixels = buffer.imageBuffer else { return }
        let frame = Frame(pixels: pixels, time: buffer.presentationTimeStamp, displayTime: info.displayTime)
        if !sessionStarted { writer.startSession(atSourceTime: frame.time); sessionStarted = true }
        drain()
        if backlog.isEmpty, offer(frame) != .notReady { return }
        enqueue(frame)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        log.line("\(name) stream stopped: \(error.localizedDescription)")
    }

    /// Appends without waiting, as a live source must; a failed append is logged and the frame lost.
    private func offer(_ frame: Frame) -> Offer {
        do {
            guard try receiver.appendImmediately(CVReadOnlyPixelBuffer(unsafeBuffer: frame.pixels), with: frame.time)
            else { return .notReady }
        } catch {
            log.line("\(name) append failed: \(error.localizedDescription)", at: HostClock.uptime(frame.time))
            return .failed
        }
        record(frame)
        return .taken
    }

    /// Logs a written frame; frames are written in order, so line n is frame n in the file.
    private func record(_ frame: Frame) {
        let uptime = HostClock.uptime(frame.time)
        if written == 0, let display = frame.displayTime {
            let gap = (uptime - HostClock.uptime(machTime: display)) * 1000
            log.line(String(format: "\(name) clock check: frame 0 pts minus displayTime %.3f ms", gap), at: uptime)
        }
        log.line("\(name) frame \(written)", at: uptime)
        written += 1
        if firstWritten == nil { firstWritten = uptime }
        lastWritten = uptime
    }

    private func enqueue(_ frame: Frame) {
        let uptime = HostClock.uptime(frame.time)
        guard backlog.count < Self.backlogCap else {
            log.line("\(name) backlog full at \(Self.backlogCap): dropped a complete frame", at: uptime)
            return
        }
        guard let pixels = copy(frame.pixels) else {
            log.line("\(name) couldn't copy a frame to queue it: dropped a complete frame", at: uptime)
            return
        }
        backlog.append(Frame(pixels: pixels, time: frame.time, displayTime: frame.displayTime))
        burstQueued += 1
        burstDeepest = max(burstDeepest, backlog.count)
        scheduleRetry()
    }

    /// Appends queued frames in order until the writer refuses one or the backlog is empty.
    private func drain() {
        while let next = backlog.first {
            if offer(next) == .notReady { return scheduleRetry() }
            backlog.removeFirst()
        }
        guard burstQueued > 0 else { return }
        log.line("\(name) queued \(burstQueued) frames in a burst, at most \(burstDeepest) waiting")
        burstQueued = 0
        burstDeepest = 0
    }

    private func scheduleRetry() {
        guard !retryScheduled else { return }
        retryScheduled = true
        queue.asyncAfter(deadline: .now() + 0.002) { [self] in
            retryScheduled = false
            if !finished { drain() }
        }
    }

    private func flushBacklog(within seconds: Double) {
        let end = up() + seconds
        while !backlog.isEmpty, up() < end {
            drain()
            if !backlog.isEmpty { rest(0.002) }
        }
        if !backlog.isEmpty { log.line("\(name) gave up on \(backlog.count) queued frames at stop") }
        backlog.removeAll()
    }

    /// A copy of a packed (BGRA) frame from a pool of the film's own.
    private func copy(_ source: CVPixelBuffer) -> CVPixelBuffer? {
        guard !CVPixelBufferIsPlanar(source) else { return nil }
        if copies == nil { copies = pool(like: source) }
        var made: CVPixelBuffer?
        guard let copies, CVPixelBufferPoolCreatePixelBuffer(nil, copies, &made) == kCVReturnSuccess,
              let target = made else { return nil }
        CVPixelBufferLockBaseAddress(source, .readOnly)
        CVPixelBufferLockBaseAddress(target, [])
        defer {
            CVPixelBufferUnlockBaseAddress(target, [])
            CVPixelBufferUnlockBaseAddress(source, .readOnly)
        }
        guard let from = CVPixelBufferGetBaseAddress(source), let to = CVPixelBufferGetBaseAddress(target) else {
            return nil
        }
        let fromStride = CVPixelBufferGetBytesPerRow(source), toStride = CVPixelBufferGetBytesPerRow(target)
        for row in 0..<CVPixelBufferGetHeight(source) {
            memcpy(to + row * toStride, from + row * fromStride, min(fromStride, toStride))
        }
        CVBufferPropagateAttachments(source, target)
        return target
    }

    private func pool(like source: CVPixelBuffer) -> CVPixelBufferPool? {
        let attributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: CVPixelBufferGetPixelFormatType(source),
            kCVPixelBufferWidthKey: CVPixelBufferGetWidth(source),
            kCVPixelBufferHeightKey: CVPixelBufferGetHeight(source),
            kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any](),
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
        return pool
    }
}


func describe(_ error: Error?) -> String { error.map { "error \($0.localizedDescription)" } ?? "" }

struct FrameInfo {
    let complete: Bool
    let displayTime: UInt64?

    init?(_ buffer: CMSampleBuffer) {
        guard let all = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]], let info = all.first,
              let raw = info[.status] as? Int else { return nil }
        complete = SCFrameStatus(rawValue: raw) == .complete
        displayTime = info[.displayTime] as? UInt64
    }
}

nonisolated(unsafe) var filmHeight = 200.0
let filmRate = 60
/// labels.mov's ground, wherever Spaceman draws nothing: a colour no label is drawn in.
let labelsBackground = CGColor(red: 1, green: 0, blue: 1, alpha: 1)
let spacemanID = "com.leeovery.Spaceman"
let windowManagerID = "com.apple.WindowManager"
nonisolated(unsafe) var films: [Film] = []

func startFilms(in dir: URL) throws {
    let content: SCShareableContent = try blocking("shareable content") { done in
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { content, error in
            if let content { done(content) } else { log.line("shareable content: \(describe(error))") }
        }
    }
    guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
        throw Failure("no main display in the shareable content")
    }
    guard let spaceman = content.applications.first(where: { $0.bundleIdentifier == spacemanID }) else {
        throw Failure("\(spacemanID) isn't running")
    }
    // Its menu bar item and any other window it has now: a window it opens later would show in labels.mov too.
    let unlabelled = content.windows.filter {
        $0.owningApplication?.processID == spaceman.processID && $0.windowLayer != WindowCensus.labelLevel
    }
    log.line("labels: Spaceman's windows but \(counted(unlabelled.count, "window")) not at the labels' level "
             + "\(WindowCensus.labelLevel): " + unlabelled.map { "#\($0.windowID) layer \($0.windowLayer)" }
                 .joined(separator: ", "))
    let filters = [
        ("native", SCContentFilter(display: display, excludingApplications: [spaceman], exceptingWindows: [])),
        ("shown", SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])),
        ("labels", SCContentFilter(display: display, including: [spaceman], exceptingWindows: unlabelled)),
    ]
    for (name, filter) in filters {
        let config = filmConfig(display: display, scale: Double(filter.pointPixelScale))
        if name == "labels" {
            config.backgroundColor = labelsBackground
            config.showsCursor = false  // the pointer is no label: it would read as one over nothing
            log.line("labels cursor: off")
        }
        let film = try Film(name: name, url: dir.appendingPathComponent("\(name).mov"),
                            width: config.width, height: config.height)
        films.append(film)
        try film.start(filter: filter, config: config)
    }
}

func filmConfig(display: SCDisplay, scale: Double) -> SCStreamConfiguration {
    func even(_ points: Double) -> Int { Int(points * scale) / 2 * 2 }
    let config = SCStreamConfiguration()
    config.sourceRect = CGRect(x: 0, y: 0, width: Double(display.width), height: filmHeight)
    config.width = even(Double(display.width))
    config.height = even(filmHeight)
    config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(filmRate))
    config.pixelFormat = kCVPixelFormatType_32BGRA
    config.showsCursor = true
    config.queueDepth = 8
    return config
}

func stopFilms() { films.forEach { $0.stop() } }

// MARK: - Window-server events

/// The window server's notifications, each logged as it arrives: `ws <type> <length> <first bytes, hex>`, with a
/// name for the two the app listens for, Mission Control's began and ended (see the app's `WindowServerEvents`).
/// Every type in `types` the server takes is registered, so a run shows whatever else macOS posts around Mission
/// Control too. They arrive through AppKit's event loop, which the main thread runs: a bare run loop gets none.
enum WindowServer {
    static let names: [Int32: String] = [1327: "mission-control-began", 1328: "mission-control-ended"]
    static let types: ClosedRange<Int32> = 100...2000

    private typealias NotifyProc = @convention(c) (Int32, UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?)
        -> Void
    private typealias RegisterNotifyProc = @convention(c) (NotifyProc, Int32, UnsafeMutableRawPointer?) -> Int32

    /// How many of each type are logged; the rest only counted. Mission Control's two are logged every time.
    static let logged = 5

    /// WindowManager's 1508, which announces its Mission Control opening and closing alike: `--watch` logs it every
    /// time, as it times each close there.
    static let windowManagers: Int32 = 1508

    private static let lock = NSLock()
    nonisolated(unsafe) private static var counts: [Int32: Int] = [:]
    nonisolated(unsafe) private static var everyTime: Set<Int32> = []
    /// Touched only on the main thread.
    nonisolated(unsafe) private static var testWindow: NSWindow?

    private static let notify: NotifyProc = { type, data, length, _ in
        let time = up()
        let (count, always) = lock.withLock {
            counts[type, default: 0] += 1
            return (counts[type, default: 0], everyTime.contains(type))
        }
        guard count <= logged || names[type] != nil || always else { return }
        let bytes = data.map { Array(UnsafeRawBufferPointer(start: $0, count: Int(min(length, 16)))) } ?? []
        let hex = bytes.isEmpty ? "-" : bytes.map { String(format: "%02x", $0) }.joined()
        log.line("ws \(type) \(length) \(hex)" + (names[type].map { " " + $0 } ?? ""), at: time)
    }

    static func listen() {
        _ = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        let functions = ["SLSRegisterNotifyProc", "CGSRegisterNotifyProc"]
        guard let symbol = functions.lazy.compactMap({ dlsym(defaultHandle, $0) }).first else {
            return log.line("ws: no SLSRegisterNotifyProc, so no window-server events")
        }
        let register = unsafeBitCast(symbol, to: RegisterNotifyProc.self)
        let refused = types.filter { register(notify, $0, nil) != 0 }
        let named = names.keys.sorted().map { "\($0) \(refused.contains($0) ? "refused" : "taken")" }
        log.line("ws: registered \(types.count - refused.count) of types \(types.lowerBound)...\(types.upperBound); "
                 + named.joined(separator: ", "))
    }

    static var received: Int { lock.withLock { counts.values.reduce(0, +) } }

    /// Logs every event of `type` from now on, not only its first `logged`.
    static func logEveryTime(_ type: Int32) {
        lock.withLock { _ = everyTime.insert(type) }
        log.line("ws: \(type) logged every time from now")
    }

    /// Whether events reach this tool at all: shows a 1pt window with nothing in it, far off every display, moves it
    /// and takes it away, and logs whether any event came of it. The window lives on the main thread alone, as
    /// AppKit's windows must.
    static func checkDelivery() {
        let before = received
        DispatchQueue.main.sync {
            let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1, height: 1),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            window.orderFrontRegardless()
            testWindow = window
        }
        rest(0.1)
        DispatchQueue.main.sync { testWindow?.setFrameOrigin(NSPoint(x: -20100, y: -20000)) }
        rest(0.1)
        DispatchQueue.main.sync {
            testWindow?.orderOut(nil)
            testWindow = nil
        }
        let end = up() + 1
        while received == before, up() < end { rest(0.01) }
        let count = received - before
        log.line(count > 0 ? "ws: delivery check: \(counted(count, "event")) from a window of the tool's own"
                 : "ws: delivery check FAILED: no event from a window of the tool's own in 1s")
    }

    static func logCounts() {
        let all = lock.withLock { counts }.sorted { $0.key < $1.key }
        log.line("ws: counts, each type's first \(logged) logged and \(names.keys.sorted()) every time: "
                 + (all.isEmpty ? "none" : all.map { "\($0.key):\($0.value)" }.joined(separator: " ")))
    }
}

// MARK: - Trackpad swipes

/// The trackpad's dock-control events (CGEvent type 30), which carry the swipe that opens and closes Mission
/// Control, from a listen-only tap. Each dock swipe (IOHID type 23) is logged as it arrives, on the run's clock:
/// `swipe <phase> <progress> motion <motion> hid <hid type>`, read from the fields the app's
/// `MissionControlSwipeTracker` reads. Every type-30 event is counted, a dock swipe or not, so a run with none
/// says so. The tap's events arrive on the main thread's run loop, which AppKit's event loop runs.
/// The left button's presses come through the same tap, each logged at the event's own time, which can be earlier
/// than the tap gets it: `mouse <down|up> <x> <y> arrived +<ms>ms`, its place in global points from the top left.
enum SwipeTap {
    // CGEventField(rawValue:) wraps any UInt32, so these never fail.
    // swiftlint:disable force_unwrapping
    private static let hidType = CGEventField(rawValue: 110)!
    private static let motion = CGEventField(rawValue: 123)!
    private static let progress = CGEventField(rawValue: 124)!
    private static let phase = CGEventField(rawValue: 132)!
    // swiftlint:enable force_unwrapping
    private static let dockControlType: UInt32 = 30
    private static let hidDockSwipe: Int64 = 23
    private static let phases: [Int64: String] = [1: "began", 2: "changed", 4: "ended", 8: "cancelled"]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var tap: CFMachPort?
    /// Every type-30 event, by its IOHID type.
    nonisolated(unsafe) private static var counts: [Int64: Int] = [:]
    nonisolated(unsafe) private static var presses = 0

    private static let callback: CGEventTapCallBack = { _, type, event, _ in
        let time = up()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            log.line("swipe: the tap was disabled (\(type == .tapDisabledByTimeout ? "timeout" : "user input")): "
                     + "enabling it again", at: time)
            if let tap = lock.withLock({ tap }) { CGEvent.tapEnable(tap: tap, enable: true) }
        } else if type.rawValue == dockControlType {
            record(event, at: time)
        } else if type == .leftMouseDown || type == .leftMouseUp {
            recordPress(event, down: type == .leftMouseDown, at: time)
        }
        return Unmanaged.passUnretained(event)
    }

    /// The event's own time, in host-clock ticks as the HID system stamps it, on the run's clock; the time the tap
    /// got it if the stamp is missing, later than that or more than a second before it.
    private static func sent(_ event: CGEvent, arrived: Double) -> Double {
        let sent = HostClock.uptime(machTime: event.timestamp)
        return event.timestamp > 0 && sent <= arrived && arrived - sent < 1 ? sent : arrived
    }

    private static func recordPress(_ event: CGEvent, down: Bool, at time: Double) {
        lock.withLock { presses += 1 }
        let when = sent(event, arrived: time)
        log.line(String(format: "mouse %@ %@ %@ arrived +%.1fms", down ? "down" : "up", number(event.location.x),
                        number(event.location.y), (time - when) * 1000), at: when)
    }

    private static func record(_ event: CGEvent, at time: Double) {
        let hid = event.getIntegerValueField(hidType)
        lock.withLock { counts[hid, default: 0] += 1 }
        guard hid == hidDockSwipe else { return }
        let raw = event.getIntegerValueField(phase)
        log.line(String(format: "swipe %@ %.6f motion %lld hid %lld", phases[raw] ?? "phase-\(raw)",
                        event.getDoubleValueField(progress), event.getIntegerValueField(motion), hid), at: time)
    }

    /// Starts the tap, or logs why it couldn't and lets the run carry on without it.
    static func listen() {
        let mask = CGEventMask(1) << CGEventMask(dockControlType)
            | CGEventMask(1) << CGEventMask(CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1) << CGEventMask(CGEventType.leftMouseUp.rawValue)
        guard let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                                              options: .listenOnly, eventsOfInterest: mask,
                                              callback: callback, userInfo: nil)
        else {
            return log.line("swipe: no event tap: CGEvent.tapCreate failed; Accessibility "
                            + "\(AXIsProcessTrusted() ? "granted" : "not granted"), Input Monitoring "
                            + "\(CGPreflightListenEventAccess() ? "granted" : "not granted")")
        }
        let source = CFMachPortCreateRunLoopSource(nil, created, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: created, enable: true)
        lock.withLock { tap = created }
        log.line("swipe: listening for type-\(dockControlType) events, dock swipes (hid \(hidDockSwipe)) logged, "
                 + "and the left button's presses")
    }

    /// Only if the tap was made, so other modes' logs are unchanged.
    static func logCounts() {
        guard lock.withLock({ tap }) != nil else { return }
        let (all, pressed) = lock.withLock { (counts, presses) }
        let total = all.values.reduce(0, +)
        let byType = all.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: " ")
        log.line("swipe: counts: \(total) type-\(dockControlType) events, \(all[hidDockSwipe, default: 0]) of them "
                 + "dock swipes; by hid type: " + (byType.isEmpty ? "none" : byType)
                 + "; \(counted(pressed, "left-button event"))")
    }
}

// MARK: - AX

func attr(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}
func children(_ element: AXUIElement) -> [AXUIElement] { attr(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
func childCount(_ element: AXUIElement) -> Int {
    var count: CFIndex = 0
    return AXUIElementGetAttributeValueCount(element, kAXChildrenAttribute as CFString, &count) == .success ? count : 0
}
func find(_ element: AXUIElement, id: String, depth: Int = 0) -> [AXUIElement] {
    if attr(element, kAXIdentifierAttribute) as? String == id { return [element] }
    guard depth < 8 else { return [] }
    return children(element).flatMap { find($0, id: id, depth: depth + 1) }
}
/// Several attributes in one AX round trip; nil unless every one came back.
func values(_ element: AXUIElement, _ names: [String]) -> [CFTypeRef]? {
    var out: CFArray?
    guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &out) == .success,
          let values = out as? [CFTypeRef], values.count == names.count else { return nil }
    return values
}
/// A position and size pair as a rect; nil if either is an error value rather than a point or size.
func rect(position: CFTypeRef, size: CFTypeRef) -> CGRect? {
    guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
    var origin = CGPoint.zero, extent = CGSize.zero
    // swiftlint:disable force_cast
    guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
          AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
    // swiftlint:enable force_cast
    return CGRect(origin: origin, size: extent)
}
func frame(_ element: AXUIElement) -> CGRect? {
    guard let v = values(element, [kAXPositionAttribute, kAXSizeAttribute]) else { return nil }
    return rect(position: v[0], size: v[1])
}

// MARK: - The bar

/// One desktop button, its frame the raw AX position and size.
struct BarButton {
    let title: String
    let frame: CGRect
}

struct BarState {
    let time: Double
    let open: Bool
    let buttons: [BarButton]
    let group: CGRect?

    static let unread = BarState(time: 0, open: false, buttons: [], group: nil)
}

func number(_ value: CGFloat) -> String {
    let text = "\(Double(value))"
    return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
}
func numbers(_ r: CGRect) -> String { [r.minX, r.minY, r.width, r.height].map(number).joined(separator: ",") }
/// `1 window`, `2 windows`.
func counted(_ count: Int, _ noun: String) -> String { "\(count) \(noun)\(count == 1 ? "" : "s")" }

extension BarButton {
    /// `title@x,y,w,h` with the title's spaces swapped for underscores, so each button is one field.
    var logField: String { title.replacingOccurrences(of: " ", with: "_") + "@" + numbers(frame) }
}

extension BarState {
    var logLine: String {
        guard open else { return "bar closed" }
        let entries = buttons.map(\.logField)
        return (["bar \(buttons.count)"] + entries + [group.map { "group@" + numbers($0) } ?? "group@-"])
            .joined(separator: " ")
    }
}

/// Reads the main display's Spaces Bar every 10ms on its own thread, publishing the latest state and logging
/// each change. Only this thread reads the bar, so the driver's timed moves never wait on AX.
/// Once `watchTopLevel` is called it also reads WindowManager's top-level AX children each time, logging each change
/// of them as `wm top <count>: <role>/<subrole>/<identifier>@<frame> | ...`, and the reads' cost as it stops.
final class BarSampler: @unchecked Sendable {
    private let windowManager: AXUIElement
    private let mainBounds = CGDisplayBounds(CGMainDisplayID())
    private let lock = NSLock()
    private var latest = BarState.unread
    private var running = true
    private var watchingTopLevel = false
    private let loopEnded = DispatchSemaphore(value: 0)
    // Touched only on the sampler thread.
    private var group: AXUIElement?
    private var list: AXUIElement?
    private var lastLine = ""
    private var lastTopLevel = ""
    private var topLevelCost = SampleCost()

    init(windowManager: AXUIElement) {
        self.windowManager = windowManager
        AXUIElementSetMessagingTimeout(windowManager, 0.5)
    }

    var state: BarState { lock.withLock { latest } }

    func start() {
        let thread = Thread { [self] in loop() }
        thread.qualityOfService = .userInteractive
        thread.start()
    }
    /// Watching the top level, waits for the loop to log the reads' cost, a sample's time at most.
    func stop() {
        let watching = lock.withLock { running = false; return watchingTopLevel }
        if watching { _ = loopEnded.wait(timeout: .now() + 0.2) }
    }

    func watchTopLevel() { lock.withLock { watchingTopLevel = true } }

    private func loop() {
        var next = up()
        while lock.withLock({ running }) {
            let state = sample()
            lock.withLock { latest = state }
            let line = state.logLine
            if line != lastLine { log.line(line, at: state.time); lastLine = line }
            if lock.withLock({ watchingTopLevel }) { sampleTopLevel() }
            next = max(next + 0.01, up())
            sleep(until: next)
        }
        if lock.withLock({ watchingTopLevel }) { log.line(topLevelCost.summary("wm top: AX reads")) }
        loopEnded.signal()
    }

    private func sampleTopLevel() {
        let time = up()
        let line = topLevel()
        topLevelCost.note(at: time, took: up() - time)
        if line != lastTopLevel { log.line(line, at: time); lastTopLevel = line }
    }

    private func topLevel() -> String {
        let kids = children(windowManager)
        let described = kids.map { element -> String in
            let keys = [kAXRoleAttribute, kAXSubroleAttribute, kAXIdentifierAttribute, kAXPositionAttribute,
                        kAXSizeAttribute]
            guard let v = values(element, keys) else { return "unreadable" }
            let texts = v[0..<3].map { ($0 as? String).map { $0.replacingOccurrences(of: " ", with: "_") } ?? "-" }
            return texts.joined(separator: "/") + "@" + (rect(position: v[3], size: v[4]).map(numbers) ?? "-")
        }
        return "wm top \(kids.count)" + (described.isEmpty ? "" : ": " + described.joined(separator: " | "))
    }

    private func sample() -> BarState {
        let time = up()
        guard childCount(windowManager) > 0 else {
            group = nil; list = nil
            return BarState(time: time, open: false, buttons: [], group: nil)
        }
        if list == nil { locate() }
        guard let list, let kids = attr(list, kAXChildrenAttribute) as? [AXUIElement] else {
            list = nil
            return BarState(time: time, open: true, buttons: [], group: nil)
        }
        return BarState(time: time, open: true, buttons: kids.compactMap(button), group: group.flatMap(frame))
    }

    private func locate() {
        let groups = find(windowManager, id: "mc.spaces")
        group = groups.first { frame($0).map(mainBounds.intersects) ?? false } ?? groups.first
        list = group.flatMap { find($0, id: "mc.spaces.list").first }
    }

    private func button(_ element: AXUIElement) -> BarButton? {
        guard let v = values(element, [kAXRoleAttribute, kAXTitleAttribute, kAXPositionAttribute, kAXSizeAttribute]),
              v[0] as? String == kAXButtonRole, let frame = rect(position: v[2], size: v[3]) else { return nil }
        return BarButton(title: v[1] as? String ?? "", frame: frame)
    }
}

/// The bar's two resting shapes, from the frames first measured: names row 190x129 at y -32.5;
/// thumbnails 160x109 at y 78. Anything else (mid-animation, say) is neither.
enum BarShape {
    static func thumbnails(_ buttons: [BarButton]) -> Bool {
        !buttons.isEmpty && buttons.allSatisfy { $0.frame.height > 60 && $0.frame.height < 200 && $0.frame.minY > 0 }
    }
    static func namesRow(_ buttons: [BarButton]) -> Bool {
        !buttons.isEmpty && buttons.allSatisfy { $0.frame.height >= 120 && $0.frame.minY < 0 }
    }
}

nonisolated(unsafe) var readsCorners = false

/// Where a button sits on screen. AX may give centres or top-left corners; the names row's positions (x 634.5 to
/// 1922 for a row centred on 1280, y -32.5 for a row at the screen's top) read as centres, so that's the default.
func onScreen(_ frame: CGRect) -> CGRect {
    readsCorners ? frame : frame.offsetBy(dx: -frame.width / 2, dy: -frame.height / 2)
}

let leftLimit: CGFloat = 8
var rightLimit: CGFloat { CGDisplayBounds(CGMainDisplayID()).width - 8 }
func clampX(_ x: CGFloat) -> CGFloat { min(max(x, leftLimit), rightLimit) }

/// The thumbnails' row on screen, worked out from the AX frames by `onScreen`.
struct ThumbnailRow {
    let middleY: CGFloat
    let left: CGFloat
    let right: CGFloat
    let gapX: CGFloat
    let derivation: String

    init(_ buttons: [BarButton]) {
        let rects = buttons.map { onScreen($0.frame) }.sorted { $0.minX < $1.minX }
        let first = rects.first ?? .zero, last = rects.last ?? .zero
        middleY = (rects.map(\.midY).reduce(0, +) / CGFloat(max(rects.count, 1))).rounded()
        left = clampX(first.minX + 4)
        right = clampX(last.maxX - 4)
        let middle = (left + right) / 2
        let gaps = zip(rects, rects.dropFirst()).map { ($0.maxX + $1.minX) / 2 }
        gapX = clampX(gaps.min { abs($0 - middle) < abs($1 - middle) } ?? middle)
        derivation = "thumbnails read as \(readsCorners ? "top-left corners" : "centres"): "
            + "first AX \(numbers(buttons.first?.frame ?? .zero)) is on screen \(numbers(first)); "
            + "Y = mean on-screen midY = \(number(middleY)); span \(number(left))...\(number(right)) "
            + "(4pt inside the ends, clamped \(number(leftLimit))...\(number(rightLimit))); "
            + "gap nearest the middle at x \(number(gapX))"
    }
}

// MARK: - Pointer and keys

/// The driver's input: once a run aborts, none of it reaches the Mac, so only the abort's own Escape and pointer
/// restore do. The lock is held across each HID post, so `stop` waits out one under way, a key's or a click's down
/// and up whole; never across a child process, which could hang.
enum Input {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var stopped = false
    nonisolated(unsafe) private static var child: Process?

    /// Stops the driver's input: once it returns, nothing more is posted or started. The driver's command still
    /// running, if any, for the abort to end.
    static func stop() -> Process? { lock.withLock { stopped = true; return child } }

    static var aborting: Bool { lock.withLock { stopped } }

    /// Posts `post` unless the run is aborting; the time it began, nil if it didn't.
    @discardableResult
    static func unlessAborting(_ post: () -> Void) -> Double? {
        lock.withLock {
            guard !stopped else { return nil }
            let time = up()
            post()
            return time
        }
    }

    /// Starts `process`, the driver's (`gated`) only unless the run is aborting, and keeps it for `stop`; the time
    /// it started, nil if it didn't.
    static func start(_ process: Process, gated: Bool) throws -> Double? {
        guard gated else { let time = up(); try process.run(); return time }
        return try lock.withLock {
            guard !stopped else { return nil }
            let time = up()
            try process.run()
            child = process
            return time
        }
    }

    static func ended(_ process: Process) { lock.withLock { if child === process { child = nil } } }
}

final class Pointer: @unchecked Sendable {
    let original = CGEvent(source: nil)?.location ?? CGPoint(x: 1280, y: 800)
    private(set) lazy var at = original
    static let lowestClickY: CGFloat = 300

    func jump(to point: CGPoint) {
        if let time = Input.unlessAborting({ move(to: point) }) { logPosition(at: time) }
    }

    private func move(to point: CGPoint) {
        post(.mouseMoved, at: point)
        at = point
    }

    private func logPosition(at time: Double = up()) { log.line("p \(number(at.x)) \(number(at.y))", at: time) }

    /// Moves in a straight line at 120 steps a second, each step on its deadline.
    func glide(to point: CGPoint, over seconds: Double) {
        let from = at, start = up(), steps = max(1, Int((seconds * 120).rounded()))
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            sleep(until: start + seconds * t)
            jump(to: CGPoint(x: from.x + (point.x - from.x) * t, y: from.y + (point.y - from.y) * t))
        }
    }

    func click() {
        guard at.y >= Self.lowestClickY else { abortRun("refused a click at y \(number(at.y)), above y 300") }
        var times: (down: Double, up: Double)?
        Input.unlessAborting {
            let down = up()
            post(.leftMouseDown, at: at)
            rest(0.04)
            times = (down, up())
            post(.leftMouseUp, at: at)
        }
        // Logged once the button is up, so nothing between the down and the up can fail.
        guard let times else { return }
        log.line("click down \(number(at.x)) \(number(at.y))", at: times.down)
        log.line("click up \(number(at.x)) \(number(at.y))", at: times.up)
    }

    /// Only if it moved, so a run that never drove the pointer leaves it alone. Not the driver's: an abort's too.
    func restore() {
        guard at != original else { return }
        move(to: original)
        logPosition()
    }

    private func post(_ type: CGEventType, at point: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }
}

/// Runs a command to its end, or for `deadline` seconds and then terminates it, logging `what` as it starts; its
/// exit status, nil if it didn't start or end in time. The driver's commands (`gated`) start through `Input`: none
/// once the run is aborting, and an abort ends the one running. It has to: NSTask puts each in a process group of
/// its own, out of reach of `exit` and the terminal's signals, so an `open` or a key sent through System Events
/// could otherwise arrive after the abort had closed Mission Control.
@discardableResult
func launch(_ args: [String], logging what: String, gated: Bool = true, deadline: Double = 5) -> Int32? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: args[0])
    process.arguments = Array(args.dropFirst())
    let ended = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in ended.signal() }
    let started: Double?
    do { started = try Input.start(process, gated: gated) } catch {
        log.line("\(args[0]) didn't start: \(error.localizedDescription)")
        return nil
    }
    guard let started else { return nil }
    log.line(what, at: started)
    defer { if gated { Input.ended(process) } }
    guard ended.wait(timeout: .now() + deadline) == .success else {
        process.terminate()
        log.line("\(args[0]) still running after \(number(deadline))s: terminated")
        return nil
    }
    return process.terminationStatus
}

func pressEscape() { escapeThroughSystemEvents(gated: true) }

/// Escape through System Events, as the driver closes Mission Control (`gated`) and as an abort does; its exit
/// status, nil if osascript didn't start or end in time.
@discardableResult
func escapeThroughSystemEvents(gated: Bool) -> Int32? {
    launch(["/usr/bin/osascript", "-e", "tell application \"System Events\" to key code 53"], logging: "key escape",
           gated: gated)
}

/// A keyboard shortcut: a key, pressed with its modifiers held.
struct Shortcut {
    let name: String
    let keyCode: CGKeyCode
    let flags: CGEventFlags

    /// Control and the up arrow, which carries the function-key flag as the arrow keys do.
    static let ctrlUp = Shortcut(name: "ctrl-up", keyCode: 126, flags: CGEventFlags(rawValue: 0x840000))

    /// Mission Control's shortcut as System Settings keeps it, symbolic hot key 32: Ctrl+Up unless it was changed,
    /// nil if it's turned off. Its parameters are the character, the key code and the modifiers, as event flags.
    static func missionControl() -> Shortcut? {
        let keys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
        guard let entry = keys?["32"] as? [String: Any] else { return .ctrlUp }
        guard entry["enabled"] as? Bool ?? true else { return nil }
        guard let parameters = (entry["value"] as? [String: Any])?["parameters"] as? [Int], parameters.count == 3
        else { return .ctrlUp }
        let keyCode = CGKeyCode(parameters[1]), flags = CGEventFlags(rawValue: UInt64(parameters[2]))
        if keyCode == ctrlUp.keyCode, flags == ctrlUp.flags { return .ctrlUp }
        return Shortcut(name: "key-\(keyCode)-" + String(flags.rawValue, radix: 16), keyCode: keyCode, flags: flags)
    }

    static let escape = Shortcut(name: "escape", keyCode: 53, flags: [])

    /// Posts the key down and up into the HID stream, where the window server matches shortcuts.
    func post() { if let time = Input.unlessAborting(stroke) { log.line("key \(name)", at: time) } }

    /// The same whether or not the run is aborting, as an abort closes Mission Control.
    func press() {
        log.line("key \(name)")
        stroke()
    }

    private func stroke() {
        send(down: true)
        rest(0.03)
        send(down: false)
    }

    private func send(down: Bool) {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }

    /// The same through System Events, as Escape is pressed.
    func pressThroughSystemEvents() {
        let held: [(CGEventFlags, String)] = [
            (.maskControl, "control down"), (.maskAlternate, "option down"), (.maskCommand, "command down"),
            (.maskShift, "shift down"),
        ]
        let using = held.filter { flags.contains($0.0) }.map(\.1).joined(separator: ", ")
        launch(["/usr/bin/osascript", "-e", "tell application \"System Events\" to key code \(keyCode)"
                    + (using.isEmpty ? "" : " using {\(using)}")], logging: "key \(name) through System Events")
    }
}

/// A corner of the main display that opens Mission Control, as the Dock keeps its hot corners.
enum HotCorner: String, CaseIterable {
    case topLeft = "tl", topRight = "tr", bottomLeft = "bl", bottomRight = "br"

    static let missionControlAction = 2

    /// The first corner set to Mission Control with no modifier key, logging what every corner holds.
    static func missionControl() -> HotCorner? {
        let dock = UserDefaults(suiteName: "com.apple.dock")
        let corners = allCases.map { corner in
            (corner, action: dock?.integer(forKey: "wvous-\(corner.rawValue)-corner") ?? 0,
             modifier: dock?.integer(forKey: "wvous-\(corner.rawValue)-modifier") ?? 0)
        }
        log.line("hot corners, action/modifier: "
                 + corners.map { "\($0.0.rawValue) \($0.action)/\($0.modifier)" }.joined(separator: ", "))
        return corners.first { $0.action == missionControlAction && $0.modifier == 0 }?.0
    }

    /// The corner's own point on the main display.
    var point: CGPoint {
        let bounds = CGDisplayBounds(CGMainDisplayID())
        let left = self == .topLeft || self == .bottomLeft, top = self == .topLeft || self == .topRight
        return CGPoint(x: left ? bounds.minX : bounds.maxX - 1, y: top ? bounds.minY : bounds.maxY - 1)
    }
}

/// A way of opening Mission Control, with the tries it makes in turn until one opens it.
enum OpenWay {
    case app
    case shortcut(Shortcut)
    case hotCorner(HotCorner)

    var name: String {
        switch self {
        case .app: "open-a"
        case let .shortcut(shortcut): shortcut.name
        case let .hotCorner(corner): "hot-corner-\(corner.rawValue)"
        }
    }

    var tries: [() -> Void] {
        switch self {
        case .app:
            let open = { _ = launch(["/usr/bin/open", "-a", "Mission Control"], logging: "open -a Mission Control") }
            return [open, open]
        case let .shortcut(shortcut): return [shortcut.post, shortcut.pressThroughSystemEvents]
        case let .hotCorner(corner): return [{ pointer.glide(to: corner.point, over: 0.25) }]
        }
    }

    /// Every way this Mac can open it, logging the ones it can't.
    static func available() -> [OpenWay] {
        var ways: [OpenWay] = []
        if let shortcut = Shortcut.missionControl() {
            ways.append(.shortcut(shortcut))
        } else {
            log.line("opens: Mission Control's keyboard shortcut is off: skipped")
        }
        ways.append(.app)
        if let corner = HotCorner.missionControl() {
            ways.append(.hotCorner(corner))
        } else {
            log.line("opens: no hot corner opens Mission Control without a modifier key: skipped")
        }
        log.line("opens: trackpad swipe skipped: no public API posts a trackpad gesture")
        log.line("opens: " + ways.map(\.name).joined(separator: ", "))
        return ways
    }
}

// MARK: - Abort

let pointer = Pointer()
nonisolated(unsafe) var sampler: BarSampler?
nonisolated(unsafe) var driving = false
private let abortLock = NSLock()

/// Stops the driver's input and ends the command it had running, logs why, closes Mission Control, finishes the
/// films, closes Mission Control again if it opened meanwhile and puts the pointer back, then exits 1. No key or
/// button can be left held: `Input` keeps each down and its up whole, and has posted or started its last by the
/// time `stop` returns.

/// The lock is never released: a second abort (an interrupt, say), or the run's end, waits while the first exits.
func abortRun(_ why: String) -> Never {
    let running = Input.stop().flatMap { $0.isRunning ? $0 : nil }
    running?.terminate()
    abortLock.lock()
    log.line("ABORT \(why)")
    if let running { log.line("ended the driver's \(running.executableURL?.lastPathComponent ?? "command")") }

    if driving {
        rest(0.5)  // an open posted just before the abort can take this long to show
        closeAfterAbort()
    }
    stopFilms()
    if driving { closeAfterAbort() }
    sampler?.stop()
    windowSampler?.stop()
    WindowServer.logCounts()
    SwipeTap.logCounts()
    pointer.restore()
    log.close()
    exit(1)
}

/// Closes Mission Control if it's open: Escape through System Events, then, only if Mission Control is still open
/// whatever osascript said, Escape posted straight, so an Escape that did arrive isn't sent on to the front app.
private func closeAfterAbort() {
    guard sampler?.state.open ?? false else { return }
    let status = escapeThroughSystemEvents(gated: false)
    if waitFor("closed after abort", within: 2, { !$0.open }) != nil { return }
    log.line("Escape through System Events ended \(status.map { "with \($0)" } ?? "unfinished") and Mission Control "
             + "is still open: posting Escape")
    Shortcut.escape.press()
    _ = waitFor("closed after a posted Escape", within: 2) { !$0.open }
}

// MARK: - Driver

/// The first sampled state taken after `since` for which `holds` is true, or nil after `within` seconds.
func waitFor(_ what: String, within seconds: Double, since: Double = up(),
             _ holds: (BarState) -> Bool) -> BarState? {
    let end = since + seconds
    repeat {
        if let state = sampler?.state, state.time >= since, holds(state) {
            log.line(String(format: "wait %@: ok after %.3fs", what, up() - since))
            return state
        }
        rest(0.005)
    } while up() < end
    log.line("wait \(what): failed after \(seconds)s")
    return nil
}

enum CloseWay: String { case escape, click }

struct Driver {
    let expected: Int
    static let clickPoint = CGPoint(x: 1280, y: 800)

    func isNamesRow(_ state: BarState) -> Bool {
        state.open && state.buttons.count == expected && BarShape.namesRow(state.buttons)
    }
    func isThumbnails(_ state: BarState) -> Bool {
        state.open && state.buttons.count == expected && BarShape.thumbnails(state.buttons)
    }
    func current() -> BarState { sampler?.state ?? .unread }

    func requireOpen(after phase: String) {
        if !current().open { abortRun("Mission Control closed during \(phase)") }
    }

    func openMissionControl(by way: OpenWay = .app) {
        guard waitFor("Mission Control closed before opening", within: 1, { !$0.open }) != nil else {
            abortRun("Mission Control is already open")
        }
        for (index, open) in way.tries.enumerated() {
            log.line("open Mission Control by \(way.name), try \(index + 1)")
            let since = up()
            open()
            if waitFor("Mission Control open", within: 3, since: since, { $0.open }) != nil { return }
        }
        abortRun("Mission Control didn't open by \(way.name) in \(way.tries.count) tries")
    }

    func requireNamesRow(_ what: String) {
        if waitFor(what, within: 2, isNamesRow) == nil {
            abortRun("\(what): no names row of \(expected) desktops; bar is \(current().logLine)")
        }
    }

    func close(_ way: CloseWay) {
        switch way {
        case .escape: pressEscape()
        case .click: pointer.glide(to: Self.clickPoint, over: 0.3); pointer.click()
        }
        let since = up()
        if waitFor("closed by \(way.rawValue)", within: 2, since: since, { !$0.open }) != nil { return settle() }
        if way == .click {
            log.line("the click didn't close Mission Control: Escape")
            pressEscape()
            if waitFor("closed by escape", within: 2, { !$0.open }) != nil { return settle() }
        }
        abortRun("Mission Control didn't close")
    }

    /// Lets the close animation finish before anything else starts.
    func settle() { rest(1.0) }

    func warmUp() {
        log.mark("warm-up")
        openMissionControl()
        guard let state = waitFor("names row", within: 2, { $0.open && BarShape.namesRow($0.buttons) }) else {
            abortRun("warm-up: no names row; bar is \(current().logLine)")
        }
        guard state.buttons.count == expected else {
            abortRun("warm-up: \(counted(state.buttons.count, "desktop")), expected \(expected)")
        }
        log.line("warm-up: \(expected) desktops")
        close(.escape)
    }

    /// Sweeps up to the names row, waits for the thumbnails (nudging once), then drops to their middle.
    @discardableResult
    func enterThumbnails(at x: CGFloat) -> ThumbnailRow {
        reachThumbnails(at: x)
        rest(0.4)
        return dropToThumbnails(at: x)
    }

    /// Sweeps up to the names row and waits for the thumbnails, nudging once.
    func reachThumbnails(at x: CGFloat) {
        pointer.glide(to: CGPoint(x: x, y: 15), over: 0.25)
        if waitFor("thumbnails", within: 2, isThumbnails) == nil {
            log.line("nudge")
            pointer.glide(to: CGPoint(x: x, y: 30), over: 0.1)
            pointer.glide(to: CGPoint(x: x, y: 15), over: 0.1)
            if waitFor("thumbnails after nudge", within: 2, isThumbnails) == nil {
                abortRun("thumbnails never showed; bar is \(current().logLine)")
            }
        }
        log.mark("thumbnails")
    }

    /// Moves straight down to the thumbnails' middle, worked out from the bar as it is now.
    func dropToThumbnails(at x: CGFloat) -> ThumbnailRow {
        let row = ThumbnailRow(requireThumbnails().buttons)
        log.line(row.derivation)
        pointer.glide(to: CGPoint(x: x, y: row.middleY), over: 0.15)
        return row
    }

    func requireThumbnails() -> BarState {
        let state = current()
        guard isThumbnails(state) else { abortRun("thumbnails didn't hold; bar is \(state.logLine)") }
        return state
    }

    func sweeps(from x: CGFloat, along row: ThumbnailRow) {
        let y = row.middleY
        log.mark("slow sweep")
        let slow = clampX(x + 250)
        pointer.glide(to: CGPoint(x: slow, y: y), over: 1.25)
        pointer.glide(to: CGPoint(x: clampX(slow + 500), y: y), over: 1.25)
        requireOpen(after: "slow sweep")
        log.mark("fast sweep")
        pointer.glide(to: CGPoint(x: clampX(x - 400), y: y), over: 0.4)
        requireOpen(after: "fast sweep")
        log.mark("to left end")
        pointer.glide(to: CGPoint(x: row.left, y: y), over: 1)
        rest(1)
        requireOpen(after: "to left end")
        log.mark("to right end")
        pointer.glide(to: CGPoint(x: row.right, y: y), over: 2)
        rest(1)
        requireOpen(after: "to right end")
        log.mark("to left edge")
        pointer.glide(to: CGPoint(x: leftLimit, y: y), over: 1.5)
        rest(1)
        requireOpen(after: "to left edge")
        log.mark("to right edge")
        pointer.glide(to: CGPoint(x: rightLimit, y: y), over: 2.5)
        rest(1)
        requireOpen(after: "to right edge")
        log.mark("across a gap")
        wiggle(across: row.gapX, y: y)
        requireOpen(after: "across a gap")
    }

    /// Six back-and-forth wiggles of ±30pt across the gap, each 0.3s.
    func wiggle(across x: CGFloat, y: CGFloat) {
        pointer.glide(to: CGPoint(x: clampX(x - 30), y: y), over: 0.3)
        for _ in 0..<6 {
            pointer.glide(to: CGPoint(x: clampX(x + 30), y: y), over: 0.15)
            pointer.glide(to: CGPoint(x: clampX(x - 30), y: y), over: 0.15)
        }
    }

    func session(entry x: CGFloat, close way: CloseWay) {
        log.line("session at entry x \(number(x)), closing by \(way.rawValue)")
        pointer.jump(to: CGPoint(x: x, y: 800))
        openMissionControl()
        log.mark("names row at rest")
        requireNamesRow("names row at rest")
        rest(0.6)
        log.mark("enter")
        let row = enterThumbnails(at: x)
        sweeps(from: x, along: row)
        log.mark("leave")
        pointer.glide(to: CGPoint(x: 1300, y: 700), over: 0.25)
        rest(1.0)
        requireOpen(after: "leave")
        log.line("leave: bar back to the names row: \(isNamesRow(current()) ? "yes" : "no"), \(current().logLine)")
        log.mark("enter again")
        enterThumbnails(at: 1300)
        rest(1)
        log.mark("\(way.rawValue) close")
        close(way)
    }

    func closesRound() {
        let kinds: [(name: String, way: CloseWay, thumbnails: Bool)] = [
            ("click names", .click, false), ("escape names", .escape, false),
            ("click thumbnails", .click, true), ("escape thumbnails", .escape, true),
        ]
        for kind in kinds {
            pointer.jump(to: Self.clickPoint)
            openMissionControl()
            if kind.thumbnails {
                log.mark("enter")
                enterThumbnails(at: 1280)
            } else {
                requireNamesRow("names row before \(kind.name)")
            }
            rest(0.6)
            log.mark(kind.name)
            close(kind.way)
        }
    }

    func run(entries: [CGFloat]) {
        warmUp()
        for (index, x) in entries.enumerated() { session(entry: x, close: index.isMultiple(of: 2) ? .escape : .click) }
        closesRound()
    }

    /// Maps where the thumbnails lay out for each entry point: no sweeps, one Escape-closed session per x.
    func mapEntries(_ entries: [CGFloat]) {
        for x in entries {
            log.mark("entry x \(number(x))")
            pointer.jump(to: CGPoint(x: x, y: 800))
            openMissionControl()
            requireNamesRow("names row at entry x \(number(x))")
            reachThumbnails(at: x)
            rest(0.6)
            logEnds(entry: x, requireThumbnails())
            _ = dropToThumbnails(at: x)
            rest(0.6)
            logEnds(entry: x, requireThumbnails(), suffix: " after drop")
            log.mark("escape close")
            close(.escape)
        }
    }

    func logEnds(entry x: CGFloat, _ state: BarState, suffix: String = "") {
        let first = state.buttons.first?.logField ?? "-", last = state.buttons.last?.logField ?? "-"
        log.line("entry x \(number(x)): first \(first) last \(last)\(suffix)")
    }

    /// Opens Mission Control every way this Mac can, `repeats` rounds of them in turn. Each opens from rest with the
    /// pointer parked off the bar, marked `open <way> <round>` just before, and closes by Escape a second later.
    func runOpens(repeats: Int) {
        let ways = OpenWay.available()
        warmUp()
        for round in 1...repeats {
            for way in ways {
                pointer.jump(to: Self.clickPoint)
                log.mark("open \(way.name) \(round)")
                openMissionControl(by: way)
                if case .hotCorner = way { pointer.jump(to: Self.clickPoint) }
                rest(1)
                requireOpen(after: "open \(way.name) \(round)")
                log.mark(isNamesRow(current()) ? "escape names" : "escape thumbnails")
                close(.escape)
            }
        }
    }
}

/// The probe: the windows before Mission Control opens, then the bar at rest as a names row and as thumbnails,
/// recorded by `probe`; then closed by Escape and opened once more by the keyboard, for the window server's events
/// from a key.
func runProbe(_ probe: Probe) {
    let opener = Driver(expected: 0)
    pointer.jump(to: Driver.clickPoint)
    probe.recordWindows("before opening")
    opener.openMissionControl()
    guard let state = waitFor("names row", within: 2, { $0.open && BarShape.namesRow($0.buttons) }) else {
        abortRun("probe: no names row; bar is \(opener.current().logLine)")
    }
    let driver = Driver(expected: state.buttons.count)
    rest(0.6)
    probe.record("names row")
    log.mark("enter")
    driver.enterThumbnails(at: Driver.clickPoint.x)
    rest(0.6)
    probe.record("thumbnails")
    log.mark("escape thumbnails")
    driver.close(.escape)
    guard let shortcut = Shortcut.missionControl() else { return log.line("probe: the keyboard shortcut is off") }
    pointer.jump(to: Driver.clickPoint)
    log.mark("open \(shortcut.name) 1")
    driver.openMissionControl(by: .shortcut(shortcut))
    driver.requireNamesRow("names row opened by \(shortcut.name)")
    rest(0.6)
    log.mark("escape names")
    driver.close(.escape)
}

// MARK: - Probe

/// What the probe records, each line `probe <layout>: ...`: the windows over the main display's bar and Spaceman's
/// state (`WindowCensus`), the displays, then every Spaces Bar WindowManager has, on any display: its group's frame,
/// the attributes its group, list and buttons offer, its list's AXSelectedChildren, every element under it, and the
/// buttons outside its list, one of which is the add button.
struct Probe {
    let windowManager: AXUIElement

    /// The windows alone, as before Mission Control opens.
    func recordWindows(_ point: String) {
        log.mark("probe \(point)")
        WindowCensus.record(over: nil, open: false) { log.line("probe \(point): \($0)") }
    }

    func record(_ layout: String) {
        log.mark("probe \(layout)")
        let say = { (text: String) in log.line("probe \(layout): \(text)") }
        let groups = find(windowManager, id: "mc.spaces")
        let main = CGDisplayBounds(CGMainDisplayID())
        let mainBar = groups.lazy.compactMap(frame).first(where: main.intersects)
        WindowCensus.record(over: mainBar, open: sampler?.state.open ?? !groups.isEmpty, say)
        for display in activeDisplays() {
            let main = display == CGMainDisplayID() ? ", main" : ""
            say("display \(display) at \(numbers(CGDisplayBounds(display)))\(main)")
        }
        say(counted(groups.count, "bar"))
        for (index, group) in groups.enumerated() {
            bar(group) { say("bar \(index): \($0)") }
        }
    }

    private func bar(_ group: AXUIElement, _ say: (String) -> Void) {
        let place = frame(group)
        let display = place.flatMap { place in
            activeDisplays().first { CGDisplayBounds($0).contains(CGPoint(x: place.midX, y: place.midY)) }
        }
        say("group at \(place.map(numbers) ?? "-") on display \(display.map { "\($0)" } ?? "-")")
        say("group attributes \(attributeNames(group))")
        guard let list = find(group, id: "mc.spaces.list").first else { return say("no list") }
        say("list attributes \(attributeNames(list))")
        let selected = attr(list, kAXSelectedChildrenAttribute) as? [AXUIElement]
        say("AXSelectedChildren " + (selected.map { $0.isEmpty ? "none" : $0.map(describe).joined(separator: " | ") }
                                     ?? "unreadable"))
        let listed = children(list)
        if let first = listed.first { say("button attributes \(attributeNames(first))") }
        var elements: [Element] = []
        collect(group, depth: 0, into: &elements)
        for (depth, element) in elements { say("tree " + String(repeating: ". ", count: depth) + describe(element)) }
        let outside = elements.map(\.element).filter { element in
            attr(element, kAXRoleAttribute) as? String == kAXButtonRole && !listed.contains { CFEqual($0, element) }
        }
        for element in outside { say("button outside the list: \(describe(element))") }
        if outside.isEmpty { say("no button outside the list") }
    }

    private typealias Element = (depth: Int, element: AXUIElement)

    private func collect(_ element: AXUIElement, depth: Int, into elements: inout [Element]) {
        elements.append((depth, element))
        guard depth < 8 else { return }
        for child in children(element) { collect(child, depth: depth + 1, into: &elements) }
    }

    private func describe(_ element: AXUIElement) -> String {
        let keys = [kAXRoleAttribute, kAXSubroleAttribute, kAXIdentifierAttribute, kAXTitleAttribute,
                    kAXDescriptionAttribute, kAXPositionAttribute, kAXSizeAttribute]
        guard let found = values(element, keys) else { return "unreadable" }
        let texts = zip(["role", "subrole", "id", "title", "description"], found).compactMap { key, value in
            (value as? String).map { "\(key)=\"\($0)\"" }
        }
        return (texts + ["frame=" + (rect(position: found[5], size: found[6]).map(numbers) ?? "-")])
            .joined(separator: " ")
    }

    private func attributeNames(_ element: AXUIElement) -> String {
        var names: CFArray?
        guard AXUIElementCopyAttributeNames(element, &names) == .success, let names = names as? [String] else {
            return "unreadable"
        }
        return names.joined(separator: ",")
    }
}

func activeDisplays() -> [CGDirectDisplayID] {
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(0, nil, &count) == .success else { return [] }
    var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
    guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return [] }
    return Array(displays.prefix(Int(count)))
}

// MARK: - Windows over the bar

/// One window from the window server's list.
struct ListedWindow {
    let id: Int
    let layer: Int
    let owner: String
    let pid: pid_t
    let alpha: Double
    let bounds: CGRect
    let onScreen: Bool

    init?(_ entry: [String: Any]) {
        guard let layer = entry[kCGWindowLayer as String] as? Int, let pid = entry[kCGWindowOwnerPID as String] as? Int,
              let box = entry[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: box)
        else { return nil }
        id = entry[kCGWindowNumber as String] as? Int ?? 0
        self.layer = layer
        owner = entry[kCGWindowOwnerName as String] as? String ?? "?"
        self.pid = pid_t(pid)
        alpha = entry[kCGWindowAlpha as String] as? Double ?? 1
        self.bounds = bounds
        onScreen = entry[kCGWindowIsOnscreen as String] as? Bool ?? false
    }

    var logField: String {
        "#\(id) layer \(layer) \"\(owner)\" pid \(pid) alpha \(number(CGFloat(alpha))) at \(numbers(bounds)) "
            + (onScreen ? "on screen" : "off screen")
    }
}

/// Whether Spaceman's labels are in front over the bar: Spaceman's own state and windows, every window showing over
/// the bar front to back, and a verdict line. Only the overlay's label windows count as Spaceman's side; against them
/// is every other process's window on screen and not fully transparent over the bar's AX frame, the Dock's included.
/// Which is in front is the window server's own front-to-back order, so windows at one level are told apart too.
/// A label window is in front whether or not it has drawn anything.
enum WindowCensus {
    /// The level the overlay's label windows take (`MissionControlLabelOverlay.defaultLevel`).
    static let labelLevel = Int(CGWindowLevelForKey(.screenSaverWindow)) + 1

    /// Records it all against `bar`, the bar's frame from AX; with no bar, Spaceman's state and windows alone, and
    /// whether Mission Control was `open` with its bar's frame unreadable.
    static func record(over bar: CGRect?, open: Bool, _ say: (String) -> Void) {
        let spaceman = NSRunningApplication.runningApplications(withBundleIdentifier: spacemanID)
        if spaceman.isEmpty { say("Spaceman (\(spacemanID)) isn't running") }
        for app in spaceman {
            let version = app.bundleURL.flatMap { Bundle(url: $0) }?
                .object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
            say("Spaceman running: pid \(app.processIdentifier), version \(version), "
                + "at \(app.bundleURL?.path ?? "?")")
        }
        let pids = Set(spaceman.map(\.processIdentifier))
        for window in windows([.optionAll]) where pids.contains(window.pid) {
            say((window.layer == labelLevel ? "Spaceman label window: " : "Spaceman other window: ") + window.logField)
        }
        guard let bar else {
            let why = open ? "bar frame unreadable" : "no bar open"
            return say("verdict: \(why), so nothing to set the labels against")
        }
        let over = windows([.optionOnScreenOnly]).filter { $0.alpha > 0 && $0.bounds.intersects(bar) }
        say("\(counted(over.count, "window")) showing over the bar at \(numbers(bar)), front to back; "
            + "the labels' level is \(labelLevel)")
        for (index, window) in over.enumerated() { say("over the bar \(index + 1): \(window.logField)") }
        say(verdict(over: over, spaceman: pids))
    }

    /// Plainly, whether the front one of Spaceman's label windows over the bar is in front of every other process's
    /// window there, and if not, whose are in front of it. `over` is front to back.
    static func verdict(over: [ListedWindow], spaceman: Set<pid_t>) -> String {
        let isLabel = { (window: ListedWindow) in spaceman.contains(window.pid) && window.layer == labelLevel }
        guard let front = over.firstIndex(where: isLabel) else {
            return "verdict: Spaceman has no label window showing over the bar"
        }
        let what = "Spaceman's front label window over the bar (\(over.filter(isLabel).count) in all) is"
        let ahead = over[..<front].filter { !spaceman.contains($0.pid) && $0.pid != getpid() }
        guard !ahead.isEmpty else { return "verdict: \(what) in front of every other window there" }
        return "verdict: \(what) behind "
            + ahead.map { "\"\($0.owner)\" #\($0.id) at layer \($0.layer)" }.joined(separator: ", ")
    }

    /// The windows the window server lists with `options`, front to back.
    static func windows(_ options: CGWindowListOption) -> [ListedWindow] {
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap(ListedWindow.init)
    }
}

// MARK: - Windows during a close, for --watch

/// How a sampler's reads went: how many, how far apart at worst, and what each cost.
struct SampleCost {
    private var costs: [Double] = []
    private var last: Double?
    private var longestGap = 0.0

    mutating func note(at time: Double, took cost: Double) {
        costs.append(cost)
        if let last { longestGap = max(longestGap, time - last) }
        last = time
    }

    func summary(_ what: String) -> String {
        guard !costs.isEmpty else { return "\(what): none taken" }
        let sorted = costs.sorted()
        let mean = costs.reduce(0, +) / Double(costs.count)
        let p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))], most = sorted[sorted.count - 1]
        return String(format: "%@: %d, each %.3fms on average, %.3fms at the 95th percentile, %.3fms at most; "
                      + "longest gap %.1fms", what, costs.count, mean * 1000, p95 * 1000, most * 1000,
                      longestGap * 1000)
    }
}

/// Every `interval`, on its own thread, the windows on screen that WindowManager or the Dock own, or that sit above
/// the normal level, Spaceman's and this tool's aside, from `CGWindowListCopyWindowInfo`. It reads no window's
/// title, the one thing in the list that needs Screen Recording, so the app could read the same. Logs only changes:
/// `win + <window>` as one comes on screen, `win ~ <window>` as its layer, bounds or alpha change, `win - #<id>
/// "<owner>"` as it leaves the screen, and `win order #<id> ...` as the ones on screen in both reads change places,
/// front to back. As it stops, the reads' cost.
final class WindowSampler: @unchecked Sendable {
    static let interval = 0.005

    private let watchedOwners: Set<pid_t>
    private let ignoredOwners: Set<pid_t>
    private let lock = NSLock()
    private var running = true
    private let loopEnded = DispatchSemaphore(value: 0)
    // Touched only on the sampler thread.
    private var shown: [Int: ListedWindow] = [:]
    private var order: [Int] = []
    private var cost = SampleCost()

    init() {
        let owners = [windowManagerID, "com.apple.dock"].flatMap(NSRunningApplication.runningApplications)
        watchedOwners = Set(owners.map(\.processIdentifier))
        let spaceman = NSRunningApplication.runningApplications(withBundleIdentifier: spacemanID)
        ignoredOwners = Set(spaceman.map(\.processIdentifier) + [getpid()])
        log.line("win: every \(number(CGFloat(Self.interval * 1000)))ms, the windows on screen of pids "
                 + "\(watchedOwners.sorted()) (WindowManager, the Dock) and any above layer 0, but pids "
                 + "\(ignoredOwners.sorted()) (Spaceman, this tool); no titles read")
    }

    func start() {
        let thread = Thread { [self] in loop() }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Waits for the loop to log the reads' cost, a read's time at most.
    func stop() {
        lock.withLock { running = false }
        _ = loopEnded.wait(timeout: .now() + 0.2)
    }

    private func loop() {
        var next = up()
        while lock.withLock({ running }) {
            let time = up()
            let listed = windows()
            cost.note(at: time, took: up() - time)
            compare(listed, at: time)
            next = max(next + Self.interval, up())
            sleep(until: next)
        }
        log.line(cost.summary("win: reads"))
        loopEnded.signal()
    }

    private func windows() -> [ListedWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap(ListedWindow.init).filter {
            !ignoredOwners.contains($0.pid) && (watchedOwners.contains($0.pid) || $0.layer > 0)
        }
    }

    private func compare(_ listed: [ListedWindow], at time: Double) {
        let now = Dictionary(listed.map { ($0.id, $0) }) { first, _ in first }
        for window in listed {
            guard let before = shown[window.id] else { log.line("win + \(window.logField)", at: time); continue }
            if before.layer != window.layer || before.bounds != window.bounds || before.alpha != window.alpha {
                log.line("win ~ \(window.logField)", at: time)
            }
        }
        for (id, window) in shown where now[id] == nil { log.line("win - #\(id) \"\(window.owner)\"", at: time) }
        let ids = listed.map(\.id)
        let kept = ids.filter { shown[$0] != nil }
        if kept != order.filter({ now[$0] != nil }) {
            log.line("win order " + ids.map { "#\($0)" }.joined(separator: " "), at: time)
        }
        shown = now
        order = ids
    }
}

// MARK: - Main

enum Mode {
    case selftest
    case drive(expected: Int, entries: [CGFloat])
    case mapEntries(expected: Int, entries: [CGFloat])
    case opens(expected: Int, repeats: Int)
    case probe
    case watch(seconds: Double)
}

func usage() -> Never {
    print("usage: film27 <out-dir> <expected-desktop-count> [entry-x ...] [--band <points>] [--corners]")
    print("       film27 <out-dir> <expected-desktop-count> --entries [entry-x ...] [--band <points>] [--corners]")
    print("       film27 <out-dir> <expected-desktop-count> --opens [repeats] [--band <points>] [--corners]")
    print("       film27 <out-dir> --probe [--band <points>] [--corners]")
    print("       film27 <out-dir> --watch [seconds] [--band <points>] [--corners]")
    print("       film27 --selftest <out-dir> [--band <points>]")
    exit(2)
}

func parse(_ arguments: [String]) -> (dir: URL, mode: Mode) {
    var args = arguments
    readsCorners = take("--corners", from: &args)
    if let band = takeValue(of: "--band", from: &args) {
        guard let height = Double(band), (40...CGDisplayBounds(CGMainDisplayID()).height).contains(height) else {
            usage()
        }
        filmHeight = height
    }
    if args.first == "--selftest" {
        guard args.count == 2 else { usage() }
        return (URL(fileURLWithPath: args[1]), .selftest)
    }
    guard let first = args.first else { usage() }
    let dir = URL(fileURLWithPath: first)
    if args.count == 2, args[1] == "--probe" { return (dir, .probe) }
    if args.count > 1, args[1] == "--watch" {
        guard args.count <= 3, let seconds = args.count == 3 ? Double(args[2]) : 20, seconds > 0 else { usage() }
        return (dir, .watch(seconds: seconds))
    }
    guard args.count >= 2, let expected = Int(args[1]), expected > 0 else { usage() }
    if args.count > 2, args[2] == "--entries" {
        let entries = entryXs(args.dropFirst(3), default: [300, 600, 900, 1280, 1700, 2000, 2300])
        return (dir, .mapEntries(expected: expected, entries: entries))
    }
    if args.count > 2, args[2] == "--opens" {
        guard args.count <= 4, let repeats = args.count == 4 ? Int(args[3]) : 5, repeats > 0 else { usage() }
        return (dir, .opens(expected: expected, repeats: repeats))
    }
    return (dir, .drive(expected: expected, entries: entryXs(args.dropFirst(2), default: [1280, 600, 2000])))
}

/// Whether `flag` was given, taking it out of `args`.
func take(_ flag: String, from args: inout [String]) -> Bool {
    let given = args.contains(flag)
    args.removeAll { $0 == flag }
    return given
}

/// The value given after `option`, taking both out of `args`; a missing value is a usage error.
func takeValue(of option: String, from args: inout [String]) -> String? {
    guard let index = args.firstIndex(of: option) else { return nil }
    guard index + 1 < args.count else { usage() }
    let value = args[index + 1]
    args.removeSubrange(index...index + 1)
    return value
}

/// The given entry xs, each within the clamp, or the default if none are given.
func entryXs(_ args: ArraySlice<String>, default fallback: [CGFloat]) -> [CGFloat] {
    let given = args.map { Double($0).map { CGFloat($0) } }
    guard given.allSatisfy({ $0.map { (leftLimit...rightLimit).contains($0) } ?? false }) else { usage() }
    return given.isEmpty ? fallback : given.compactMap { $0 }
}

nonisolated(unsafe) var windowManager: AXUIElement?

func prepare(_ dir: URL) {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    log.open(dir.appendingPathComponent("log.txt"))
    log.line(String(format: "host clock offset to uptime %.9fs, bracket %.0fns", HostClock.offset,
                    HostClock.bracket * 1e9))
    log.line("AX positions read as \(readsCorners ? "top-left corners" : "centres")")
    let policy = DispatchQueue.main.sync { NSApplication.shared.activationPolicy() }
    log.line("activation policy \(policy == .accessory ? "accessory" : policy == .regular ? "regular" : "prohibited")")
    let main = CGMainDisplayID()
    let refresh = CGDisplayCopyDisplayMode(main)?.refreshRate ?? 0
    log.line("main display \(numbers(CGDisplayBounds(main))) pt, refreshing at \(number(refresh)) Hz; "
             + "filming its top \(number(filmHeight))pt at most \(filmRate) frames a second")
    guard AXIsProcessTrusted() else { abortRun("no Accessibility access") }
    let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
    if CGDisplayIsAsleep(main) != 0 || session["CGSSessionScreenIsLocked"] as? Bool == true {
        abortRun("the screen is asleep or locked: there's nothing to film")
    }
    guard let wm = NSRunningApplication.runningApplications(withBundleIdentifier: windowManagerID).first
    else { abortRun("WindowManager isn't running") }
    WindowServer.listen()
    WindowServer.checkDelivery()
    let element = AXUIElementCreateApplication(wm.processIdentifier)
    windowManager = element
    let bar = BarSampler(windowManager: element)
    sampler = bar
    bar.start()
    do { try startFilms(in: dir) } catch { abortRun("films: \(error)") }
    rest(0.5)
}

nonisolated(unsafe) var windowSampler: WindowSampler?

/// Films and logs while the owner swipes, clicks and presses keys, driving nothing, until `seconds` have passed or
/// Ctrl+C: the trackpad's swipes and the left button's presses, WindowManager's top-level AX children, and the
/// windows on screen (`WindowSampler`), for when a close's row starts against everything the app could see.
func watch(for seconds: Double) {
    log.mark("watch")
    SwipeTap.listen()
    WindowServer.logEveryTime(WindowServer.windowManagers)
    sampler?.watchTopLevel()
    let windows = WindowSampler()
    windowSampler = windows
    windows.start()
    let start = up()
    watching = true
    log.line("watch: swipe now: filming for \(number(CGFloat(seconds)))s, Ctrl+C ends it sooner")
    let byCtrlC = watchEnded.wait(timeout: .now() + seconds) == .success
    watching = false
    log.line(String(format: "watch: ended after %.3fs by %@", up() - start, byCtrlC ? "Ctrl+C" : "its time"))
}

func finish() -> Never {
    abortLock.lock()
    stopFilms()
    sampler?.stop()
    windowSampler?.stop()
    WindowServer.logCounts()
    SwipeTap.logCounts()
    // An abort that came once this had the lock waits for good; the driver had finished, so the run ends as it would.
    if Input.aborting { log.line("an abort came as the run was finishing: it finished as it would have") }
    log.line("done")
    pointer.restore()
    log.close()
    exit(0)
}

let (outDir, mode) = parse(Array(CommandLine.arguments.dropFirst()))
// A closed terminal or pipe mustn't end the run: writes to it fail instead (see `Log`). Ctrl+Z aborts it, as being
// stopped would leave Mission Control open.
signal(SIGPIPE, SIG_IGN)
let aborts = [
    (SIGINT, "interrupted"), (SIGTERM, "terminated"), (SIGHUP, "hung up"), (SIGQUIT, "quit"), (SIGTSTP, "suspended"),
]

/// Signalled by Ctrl+C while watching, which ends the watch as its time running out would.
let watchEnded = DispatchSemaphore(value: 0)
nonisolated(unsafe) var watching = false

let signals = aborts.map { signo, why in
    signal(signo, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: signo, queue: .global())
    source.setEventHandler { if signo == SIGINT, watching { watchEnded.signal() } else { abortRun(why) } }
    source.resume()
    return source
}

// The driver runs off the main thread, so ScreenCaptureKit's callbacks are free to use the main queue. The main
// thread runs AppKit's event loop, the only way the window server's events arrive. As an accessory the tool has no
// Dock icon or menu bar, but may have the delivery check's window.
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
Thread {
    prepare(outDir)
    switch mode {
    case .selftest:
        log.mark("selftest")
        rest(2)
    case let .drive(expected, entries):
        driving = true
        Driver(expected: expected).run(entries: entries)
    case let .mapEntries(expected, entries):
        driving = true
        Driver(expected: expected).mapEntries(entries)
    case let .opens(expected, repeats):
        driving = true
        Driver(expected: expected).runOpens(repeats: repeats)
    case .probe:
        driving = true
        guard let windowManager else { abortRun("WindowManager isn't readable") }
        runProbe(Probe(windowManager: windowManager))
    case let .watch(seconds):
        watch(for: seconds)
    }
    finish()
}.start()
application.run()
