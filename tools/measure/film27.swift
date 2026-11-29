// Films the top of macOS 27's main display while driving Mission Control, to measure the Spaces Bar.
// Two ScreenCaptureKit films (native.mov without Spaceman, shown.mov with it), a 10ms AX sampler of the bar, the
// window server's notifications, the pointer moves and the phase marks all log onto one systemUptime timeline in
// <out-dir>/log.txt. Every step checks Mission Control's state in WindowManager's AX tree; anything unexpected
// aborts cleanly.
//
//   film27 <out-dir> <expected-desktop-count> [entry-x ...]
//   film27 <out-dir> <expected-desktop-count> --entries [entry-x ...]
//                                       maps where the thumbnails lay out for each entry x; no sweeps
//   film27 <out-dir> <expected-desktop-count> --opens [repeats]
//                                       opens Mission Control each way it can (5 times by default), closing each
//   film27 <out-dir> --probe            B0's read-only checks: the bar's AX, on every display, in both layouts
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

final class Log: @unchecked Sendable {
    private let lock = NSLock()
    private var file: FileHandle?

    func open(_ url: URL) {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        file = try? FileHandle(forWritingTo: url)
    }
    func line(_ text: String, at time: Double = up()) {
        let data = Data((String(format: "%.6f ", time) + text + "\n").utf8)
        lock.withLock {
            FileHandle.standardOutput.write(data)
            file?.write(data)
        }
    }
    func mark(_ name: String) { line("mark \(name)") }
    func close() { lock.withLock { try? file?.close(); file = nil } }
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
        log.line("\(name) finished: \(count) frames\(rate), writer status \(writer.status.rawValue) "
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
    let filters = [
        ("native", SCContentFilter(display: display, excludingApplications: [spaceman], exceptingWindows: [])),
        ("shown", SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])),
    ]
    for (name, filter) in filters {
        let config = filmConfig(display: display, scale: Double(filter.pointPixelScale))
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

    private static let lock = NSLock()
    nonisolated(unsafe) private static var counts: [Int32: Int] = [:]

    private static let notify: NotifyProc = { type, data, length, _ in
        let time = up()
        let bytes = data.map { Array(UnsafeRawBufferPointer(start: $0, count: Int(min(length, 16)))) } ?? []
        lock.withLock { counts[type, default: 0] += 1 }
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

    /// Whether events reach this tool at all: shows a 1pt window with nothing in it, far off every display, moves it
    /// and takes it away, and logs whether any event came of it. A run without the two Mission Control events then
    /// says macOS sent none, not that the tool missed them.
    static func checkDelivery() {
        let before = received
        let window = DispatchQueue.main.sync {
            let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1, height: 1),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.alphaValue = 0
            window.orderFrontRegardless()
            return window
        }
        rest(0.1)
        DispatchQueue.main.sync { window.setFrameOrigin(NSPoint(x: -20100, y: -20000)) }
        rest(0.1)
        DispatchQueue.main.sync { window.orderOut(nil) }
        let end = up() + 1
        while received == before, up() < end { rest(0.01) }
        let count = received - before
        log.line(count > 0 ? "ws: delivery check: \(count) events from a window of the tool's own"
                 : "ws: delivery check FAILED: no event from a window of the tool's own in 1s")
    }

    static func logCounts() {
        let all = lock.withLock { counts }.sorted { $0.key < $1.key }
        log.line("ws: counts " + (all.isEmpty ? "none" : all.map { "\($0.key):\($0.value)" }.joined(separator: " ")))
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
final class BarSampler: @unchecked Sendable {
    private let windowManager: AXUIElement
    private let mainBounds = CGDisplayBounds(CGMainDisplayID())
    private let lock = NSLock()
    private var latest = BarState.unread
    private var running = true
    // Touched only on the sampler thread.
    private var group: AXUIElement?
    private var list: AXUIElement?
    private var lastLine = ""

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
    func stop() { lock.withLock { running = false } }

    private func loop() {
        var next = up()
        while lock.withLock({ running }) {
            let state = sample()
            lock.withLock { latest = state }
            let line = state.logLine
            if line != lastLine { log.line(line, at: state.time); lastLine = line }
            next = max(next + 0.01, up())
            sleep(until: next)
        }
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

final class Pointer: @unchecked Sendable {
    let original = CGEvent(source: nil)?.location ?? CGPoint(x: 1280, y: 800)
    private(set) lazy var at = original
    static let lowestClickY: CGFloat = 300

    func jump(to point: CGPoint) {
        post(.mouseMoved, at: point)
        at = point
        log.line("p \(number(point.x)) \(number(point.y))")
    }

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
        post(.leftMouseDown, at: at)
        log.line("click down \(number(at.x)) \(number(at.y))")
        rest(0.04)
        post(.leftMouseUp, at: at)
        log.line("click up \(number(at.x)) \(number(at.y))")
    }

    /// Only if it moved, so a run that never drove the pointer leaves it alone.
    func restore() { if at != original { jump(to: original) } }

    private func post(_ type: CGEventType, at point: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }
}

func launch(_ args: [String]) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: args[0])
    process.arguments = Array(args.dropFirst())
    try? process.run()
    process.waitUntilExit()
}
func pressEscape() {
    log.line("key escape")
    launch(["/usr/bin/osascript", "-e", "tell application \"System Events\" to key code 53"])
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

    /// Posts the key down and up into the HID stream, where the window server matches shortcuts.
    func post() {
        log.line("key \(name)")
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
            if down { rest(0.03) }
        }
    }

    /// The same through System Events, as Escape is pressed.
    func pressThroughSystemEvents() {
        let held: [(CGEventFlags, String)] = [
            (.maskControl, "control down"), (.maskAlternate, "option down"), (.maskCommand, "command down"),
            (.maskShift, "shift down"),
        ]
        let using = held.filter { flags.contains($0.0) }.map(\.1).joined(separator: ", ")
        log.line("key \(name) through System Events")
        launch(["/usr/bin/osascript", "-e", "tell application \"System Events\" to key code \(keyCode)"
                    + (using.isEmpty ? "" : " using {\(using)}")])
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
            let open = {
                log.line("open -a Mission Control")
                launch(["/usr/bin/open", "-a", "Mission Control"])
            }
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

/// Closes Mission Control, puts the pointer back, logs why, finishes the films and exits 1.
/// The lock is never released: a second abort (an interrupt, say) waits while the first exits.
func abortRun(_ why: String) -> Never {
    abortLock.lock()
    if driving, sampler?.state.open ?? false {
        pressEscape()
        _ = waitFor("closed after abort", within: 2) { !$0.open }
    }
    pointer.restore()
    log.line("ABORT \(why)")
    WindowServer.logCounts()
    stopFilms()
    sampler?.stop()
    log.close()
    exit(1)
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
            abortRun("warm-up: \(state.buttons.count) desktops, expected \(expected)")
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

/// B0's checks: the bar at rest as a names row, then as thumbnails, recorded by `probe`; then closed by Escape and
/// opened once more by the keyboard, for the window server's events from a key.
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
    log.mark("open \(shortcut.name) 1")
    driver.openMissionControl(by: .shortcut(shortcut))
    driver.requireNamesRow("names row opened by \(shortcut.name)")
    rest(0.6)
    log.mark("escape names")
    driver.close(.escape)
}

// MARK: - Probe

/// B0's read-only checks, each line `probe <layout>: ...`: the windows over the bar (`WindowCensus`), the displays,
/// then every Spaces Bar WindowManager has, on any display: its group's frame, the attributes its group, list and
/// buttons offer, its list's AXSelectedChildren, every element under it, and the buttons outside its list, one of
/// which is the add button.
struct Probe {
    let windowManager: AXUIElement

    /// The windows alone, as before Mission Control opens.
    func recordWindows(_ point: String) {
        log.mark("probe \(point)")
        WindowCensus.record { log.line("probe \(point): \($0)") }
    }

    func record(_ layout: String) {
        log.mark("probe \(layout)")
        let say = { (text: String) in log.line("probe \(layout): \(text)") }
        WindowCensus.record(say)
        for display in activeDisplays() {
            let main = display == CGMainDisplayID() ? ", main" : ""
            say("display \(display) at \(numbers(CGDisplayBounds(display)))\(main)")
        }
        let groups = find(windowManager, id: "mc.spaces")
        say("\(groups.count) bars")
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

/// Whether Spaceman's labels can show over the bar: Spaceman's own state, every window on screen over the bar's band,
/// Spaceman's windows wherever they are, and a verdict line. The shown films have never held a label, and this tells
/// a Spaceman that drew nothing from labels that WindowManager's windows cover.
enum WindowCensus {
    /// The level the overlay's label windows take (`MissionControlLabelOverlay.defaultLevel`).
    static let labelLevel = Int(CGWindowLevelForKey(.screenSaverWindow)) + 1
    /// The thumbnails' band, the bar at its tallest, on the main display.
    static var band: CGRect {
        let main = CGDisplayBounds(CGMainDisplayID())
        return CGRect(x: main.minX, y: main.minY, width: main.width, height: 147)
    }

    static func record(_ say: (String) -> Void) {
        let spaceman = NSRunningApplication.runningApplications(withBundleIdentifier: spacemanID)
        if spaceman.isEmpty { say("Spaceman (\(spacemanID)) isn't running") }
        for app in spaceman {
            let version = app.bundleURL.flatMap { Bundle(url: $0) }?
                .object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
            say("Spaceman running: pid \(app.processIdentifier), version \(version), "
                + "at \(app.bundleURL?.path ?? "?")")
        }
        let spacemanPIDs = Set(spaceman.map(\.processIdentifier))
        let all = windows()
        let over = all.filter { $0.onScreen && $0.bounds.intersects(band) }
        say("\(over.count) windows on screen over the bar's band \(numbers(band)); the labels' level is \(labelLevel)")
        for window in over { say("window over the bar: \(window.logField)") }
        let own = all.filter { spacemanPIDs.contains($0.pid) }
        for window in own { say("Spaceman window: \(window.logField)") }
        say(verdict(over: over, spaceman: spacemanPIDs, ownCount: own.count))
    }

    /// Plainly, whether Spaceman has a window over the bar and at what level, against WindowManager's highest there.
    static func verdict(over: [ListedWindow], spaceman: Set<pid_t>, ownCount: Int) -> String {
        let windowManager = Set(NSRunningApplication.runningApplications(withBundleIdentifier: windowManagerID)
            .map(\.processIdentifier))
        let top = over.filter { windowManager.contains($0.pid) }.map(\.layer).max()
        let theirs = top.map { "WindowManager's highest window over the bar is at level \($0)" }
            ?? "WindowManager has no window over the bar"
        guard !spaceman.isEmpty else { return "verdict: Spaceman isn't running; \(theirs)" }
        let mine = over.filter { spaceman.contains($0.pid) }.map(\.layer)
        guard let highest = mine.max() else {
            return "verdict: Spaceman has no window on screen over the bar (\(ownCount) windows in all); \(theirs)"
        }
        let levels = Set(mine).sorted().map(String.init).joined(separator: ", ")
        let against = top.map { highest > $0 ? "above" : highest == $0 ? "level with" : "below" }
        return "verdict: Spaceman has \(mine.count) windows over the bar, at level \(levels); \(theirs)"
            + (against.map { "; Spaceman's highest is \($0) it" } ?? "")
    }

    /// Every window the window server lists, on screen or not, at any level.
    static func windows() -> [ListedWindow] {
        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap(ListedWindow.init)
    }
}

// MARK: - Main

enum Mode {
    case selftest
    case drive(expected: Int, entries: [CGFloat])
    case mapEntries(expected: Int, entries: [CGFloat])
    case opens(expected: Int, repeats: Int)
    case probe
}

func usage() -> Never {
    print("usage: film27 <out-dir> <expected-desktop-count> [entry-x ...] [--band <points>] [--corners]")
    print("       film27 <out-dir> <expected-desktop-count> --entries [entry-x ...] [--band <points>] [--corners]")
    print("       film27 <out-dir> <expected-desktop-count> --opens [repeats] [--band <points>] [--corners]")
    print("       film27 <out-dir> --probe [--band <points>] [--corners]")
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

func finish() -> Never {
    stopFilms()
    sampler?.stop()
    WindowServer.logCounts()
    log.line("done")
    pointer.restore()
    log.close()
    exit(0)
}

let (outDir, mode) = parse(Array(CommandLine.arguments.dropFirst()))
signal(SIGINT, SIG_IGN)
let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
interrupt.setEventHandler { abortRun("interrupted") }
interrupt.resume()

// The driver runs off the main thread, so ScreenCaptureKit's callbacks are free to use the main queue. The main
// thread runs AppKit's event loop, the only way the window server's events arrive; the tool shows nowhere.
let application = NSApplication.shared
application.setActivationPolicy(.prohibited)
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
    }
    finish()
}.start()
application.run()
