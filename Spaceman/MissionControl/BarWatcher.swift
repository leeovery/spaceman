//
//  BarWatcher.swift
//  Spaceman
//
//  Watches where macOS 27 has really drawn the Spaces Bar's names row, for the labels to correct their motion model
//  by where it can't know what WindowManager will do. With Screen Recording, it streams the top of the screen holding
//  the bar at a pixel a point, leaving out Spaceman's own windows, finds the names row in every frame off the main
//  thread, and hands each sighting to the main thread stamped with the frame's display time. Recording, it notes how
//  long the stream took to start and how it sends its frames, and keeps a few of the bands it read of each kind.
//

import AppKit
import ScreenCaptureKit

/// Where WindowManager's names row is on screen, frame by frame.
final class BarWatcher: NSObject, SCStreamDelegate, BarWatching {

    var onSighting: ((BarSighting) -> Void)?
    var onNote: ((String) -> Void)?

    /// How much of the screen's top is streamed: the names row's 40.5pt band and a little below its edge at rest.
    static let band: CGFloat = 50

    private var stream: SCStream?
    private var output: Output?
    private var isStarting = false
    /// Counts starts and stops, so a start that finishes after a stop is undone.
    private var generation = 0
    private let queue = DispatchQueue(label: "\(Constants.AppInfo.bundleId).barWatcher", qos: .userInteractive)
    /// The band's grey by caption window as last learned, and the captions whose windows they are, carried from one
    /// stream to the next of the same captions. Used only on `queue`.
    private var bandGreys: (captionXs: [CGFloat], greys: [Double])?
    /// The sightings on their way from `queue` to the main thread.
    private let sightings = SightingQueue()

    var isWatching: Bool { stream != nil || isStarting }

    func start(displayID: CGDirectDisplayID, screen: CGRect, captionXs: [CGFloat], options: BarStreamOptions) {
        guard !isWatching else { return }
        isStarting = true
        generation += 1
        let attempt = generation
        let keeper = MissionControlMotionRecorder.isEnabled ? MissionControlMotionRecorder.shared : nil
        let output = Output(finder: NamesRowFinder(captionXs: captionXs), frameRate: options.frameRate, watcher: self,
                            startedAt: ProcessInfo.processInfo.systemUptime, keeper: keeper)
        self.output = output
        Task { [weak self] in
            guard let self else { return }
            do {
                let (stream, size) = try await self.makeStream(
                    displayID: displayID, screen: screen, options: options, output: output)
                try await stream.startCapture()
                await MainActor.run {
                    guard attempt == self.generation else {
                        stream.stopCapture { _ in }
                        return
                    }
                    self.stream = stream
                    self.isStarting = false
                    self.onNote?("bar watcher started, \(size)")
                }
            } catch {
                await MainActor.run {
                    guard attempt == self.generation else { return }
                    self.isStarting = false
                    self.output = nil
                    self.onNote?("bar watcher failed: \(error.localizedDescription)")
                }
            }
        }
    }

    func retarget(captionXs: [CGFloat]) {
        guard let output else { return }
        let finder = NamesRowFinder(captionXs: captionXs)
        queue.async { output.look(with: finder) }
    }

    func handOnSightings(shownFrom expected: TimeInterval, waitingUpTo wait: TimeInterval) {
        for sighting in sightings.take(shownFrom: expected, waitingUpTo: wait) { onSighting?(sighting) }
    }

    /// A stream of the top `band` of `screen`'s display, without Spaceman's labels, as `options` has it, its frames
    /// handled by `output`, and what it is.
    private func makeStream(
        displayID: CGDirectDisplayID, screen: CGRect, options: BarStreamOptions, output: Output
    ) async throws -> (SCStream, String) {
        // Every app and window, not only those on screen, so Spaceman can be left out before its labels show.
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw WatchFailure.noDisplay(displayID)
        }
        let filter: SCContentFilter
        let leftOut: String
        if let windowIDs = options.excludedWindows {
            let windows = content.windows.filter { windowIDs.contains($0.windowID) }
            filter = SCContentFilter(display: display, excludingWindows: windows)
            leftOut = "\(windows.count) of \(windowIDs.count) label windows left out"
        } else {
            let own = MissionControlMotionRecorder.spaceman(among: content.applications) { $0.processID }
            filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
            leftOut = "Spaceman left out"
        }
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: 0, y: 0, width: screen.width, height: Self.band)
        config.width = Int(screen.width)
        config.height = Int(Self.band)
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.frameRate))
        config.queueDepth = 4
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        config.showsCursor = false
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: queue)
        return (stream, "\(config.width)x\(config.height)px at \(options.frameRate) a second, \(leftOut)")
    }

    func stop() {
        generation += 1
        isStarting = false
        stream?.stopCapture { _ in }
        queue.async { [output] in output?.finish() }
        stream = nil
        output = nil
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            guard self.stream === stream else { return }
            self.stream = nil
            self.output = nil
            self.onNote?("bar watcher stopped: \(error.localizedDescription)")
        }
    }

    /// What `image` shows, the band's grey learned from it where its captions showed. On `queue`.
    fileprivate func find(_ image: LumaImage, with finder: NamesRowFinder) -> NamesRowFinder.Finding? {
        let known = bandGreys.flatMap { $0.captionXs == finder.captionXs ? $0.greys : nil }
        let finding = finder.find(in: image, bandGreys: known)
        if let greys = finding?.bandGreys { bandGreys = (finder.captionXs, greys) }
        return finding
    }

    /// When an idle frame stamped `shown`, reaching Spaceman at `delivered`, stands for the row, the last frame shown
    /// at `lastShown`, the stream sending up to `frameRate` a second; nil where it stands for nothing newer.
    ///
    /// Unmeasured is whether ScreenCaptureKit stamps an idle frame with its own refresh's display time or the last
    /// complete frame's. Where its stamp isn't later than the last, it is taken at the latest of the stream's refreshes
    /// from the last frame that its delivery is past. Never the delivery itself: frames arrive about 4ms either side of
    /// their refresh, so a delivery's time can pass a newer refresh, end a frame's wait for that refresh's complete
    /// frame, and leash the labels to an older row. One within a refresh of the last frame tells nothing new.
    static func idleShown(
        stamped shown: TimeInterval, delivered: TimeInterval, after lastShown: TimeInterval, frameRate: Int
    ) -> TimeInterval? {
        guard shown <= lastShown else { return shown }
        let interval = 1 / Double(frameRate)
        let refreshes = ((delivered - lastShown) / interval).rounded(.down)
        return refreshes >= 1 ? lastShown + refreshes * interval : nil
    }

    /// Hands `sighting` to the main thread, where a frame waiting for it takes it at once.
    fileprivate func deliver(_ sighting: BarSighting) {
        sightings.add(sighting)
        DispatchQueue.main.async { [weak self] in self?.handOnSightings(shownFrom: -.infinity, waitingUpTo: 0) }
    }

    /// Hands `text` to the main thread for the debug recording.
    fileprivate func note(_ text: String) {
        DispatchQueue.main.async { [weak self] in self?.onNote?(text) }
    }

    private enum WatchFailure: LocalizedError {
        case noDisplay(CGDirectDisplayID)

        var errorDescription: String? {
            switch self {
            case .noDisplay(let displayID): return "no display \(displayID)"
            }
        }
    }
}

/// Sightings on their way from the stream's queue to the main thread, which may wait a little for the one it needs.
final class SightingQueue {

    private let condition = NSCondition()
    /// Guarded by `condition`, as below.
    private var waiting: [BarSighting] = []
    /// When the newest sighting added was shown.
    private var newestShown = -TimeInterval.infinity

    /// Adds `sighting`, the newest. Any thread.
    func add(_ sighting: BarSighting) {
        condition.lock()
        waiting.append(sighting)
        newestShown = max(newestShown, sighting.shown)
        condition.broadcast()
        condition.unlock()
    }

    /// The sightings added and not yet taken, oldest first, after waiting up to `wait` for one shown at `expected` or
    /// later, where none has been added.
    func take(shownFrom expected: TimeInterval, waitingUpTo wait: TimeInterval) -> [BarSighting] {
        condition.lock()
        defer { condition.unlock() }
        let deadline = Date(timeIntervalSinceNow: wait)
        while newestShown < expected, condition.wait(until: deadline) {}
        let taken = waiting
        waiting = []
        return taken
    }
}

/// Finds the names row in each new frame and hands on what it found, and for a frame with nothing new what the last
/// one found. Notes the stream's first frame and how it sends them, and keeps bands for the recording.
private final class Output: NSObject, SCStreamOutput {
    /// How near rest a band must show the row to be kept as one at rest, in points.
    private static let restSlack: CGFloat = 1
    /// Used only on the stream's queue, as all below.
    private var finder: NamesRowFinder
    /// What the last frame found of the row, its offset or nil where it couldn't tell; nil before the first frame.
    private var lastOffset: CGFloat??
    /// When the last frame was shown, an idle one as stamped.
    private var lastShown = -TimeInterval.infinity
    /// The most frames the stream sends a second.
    private let frameRate: Int
    private weak var watcher: BarWatcher?
    /// When the stream was asked to start, for how long its first frame took.
    private let startedAt: TimeInterval
    /// Keeps a few of the bands read, of each kind, where recording.
    private let keeper: MissionControlMotionRecorder?
    private var firstFrameNoted = false
    private var tally = FrameTally(name: "bar watch", interval: 1)
    private static let timebase: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) / 1e9
    }()

    init(
        finder: NamesRowFinder, frameRate: Int, watcher: BarWatcher, startedAt: TimeInterval,
        keeper: MissionControlMotionRecorder?
    ) {
        self.finder = finder
        self.frameRate = frameRate
        self.watcher = watcher
        self.startedAt = startedAt
        self.keeper = keeper
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        let delivered = ProcessInfo.processInfo.systemUptime
        guard type == .screen, sampleBuffer.isValid, let watcher,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let info = attachments.first,
              let status = (info[.status] as? Int).flatMap(SCFrameStatus.init(rawValue:))
        else { return }
        let shown = (info[.displayTime] as? UInt64).map { Double($0) * Self.timebase } ?? delivered
        noteFirstFrame(at: delivered)
        switch status {
        case .complete:
            note(tally.count(.complete(shown: shown, written: true), at: delivered))
            lastShown = shown
            guard let image = sampleBuffer.imageBuffer.flatMap(Self.luma) else {
                // The screen changed to something unread: no idle frame after it may stand for the row last found.
                lastOffset = nil
                return
            }
            let finding = watcher.find(image, with: finder)
            keeper?.keepBand(image, kind: Self.kind(of: finding), shownAt: shown)
            lastOffset = .some(finding?.offset)
            watcher.deliver(BarSighting(offset: finding?.offset, shown: shown, delivered: delivered))
        case .idle:
            note(tally.count(.idle, at: delivered))
            // Nothing changed on screen: the row is where the last frame had it, as of this frame.
            guard let lastOffset,
                  let stamped = BarWatcher.idleShown(
                    stamped: shown, delivered: delivered, after: lastShown, frameRate: frameRate)
            else { return }
            lastShown = stamped
            watcher.deliver(BarSighting(offset: lastOffset, shown: stamped, delivered: delivered, idle: true))
        default:
            note(tally.count(.other, at: delivered))
        }
    }

    /// Looks for the names row with `finder` from the next frame on, forgetting what the last one found.
    func look(with finder: NamesRowFinder) {
        self.finder = finder
        lastOffset = nil
    }

    /// Notes what the stream sent since the last tally. On the stream's queue, once it is stopped.
    func finish() {
        note(tally.summary(at: ProcessInfo.processInfo.systemUptime))
    }

    private func noteFirstFrame(at time: TimeInterval) {
        guard !firstFrameNoted else { return }
        firstFrameNoted = true
        note(String(format: "bar watch's first frame %.1fms after its start", (time - startedAt) * 1000))
    }

    private func note(_ line: String?) {
        if let line { watcher?.note(line) }
    }

    /// What a frame showed, for the bands kept: the row at rest or moving by its captions, by the band alone, or
    /// nothing found.
    private static func kind(of finding: NamesRowFinder.Finding?) -> String {
        guard let finding else { return "nothing" }
        guard finding.bandGreys != nil else { return "band" }
        return abs(finding.offset) < restSlack ? "rest" : "moving"
    }

    /// The luma plane of a frame, a byte a pixel.
    private static func luma(_ buffer: CVPixelBuffer) -> LumaImage? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBufferPointer { out in
            guard let destination = out.baseAddress else { return }
            for row in 0..<height {
                (destination + row * width).update(from: bytes + row * stride, count: width)
            }
        }
        return LumaImage(width: width, height: height, pixels: pixels)
    }
}
