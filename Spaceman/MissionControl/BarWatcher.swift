//
//  BarWatcher.swift
//  Spaceman
//
//  Watches where macOS 27 has really drawn the Spaces Bar's names row, for the labels to correct their motion model
//  by where it can't know what WindowManager will do. With Screen Recording, it streams the top of the screen holding
//  the bar at a pixel a point, leaving out Spaceman's own windows, finds the names row in every frame off the main
//  thread, and hands each sighting to the main thread stamped with the frame's display time.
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

    var isWatching: Bool { stream != nil || isStarting }

    func start(displayID: CGDirectDisplayID, screen: CGRect, captionXs: [CGFloat]) {
        guard !isWatching else { return }
        isStarting = true
        generation += 1
        let attempt = generation
        Task { [weak self] in
            guard let self else { return }
            do {
                let (stream, output, size) = try await self.makeStream(
                    displayID: displayID, screen: screen, captionXs: captionXs)
                try await stream.startCapture()
                await MainActor.run {
                    guard attempt == self.generation else {
                        stream.stopCapture { _ in }
                        return
                    }
                    self.stream = stream
                    self.output = output
                    self.isStarting = false
                    self.onNote?("bar watcher started, \(size)px")
                }
            } catch {
                await MainActor.run {
                    guard attempt == self.generation else { return }
                    self.isStarting = false
                    self.onNote?("bar watcher failed: \(error.localizedDescription)")
                }
            }
        }
    }

    /// A stream of the top `band` of `screen`'s display, without Spaceman, and its frames' handler.
    private func makeStream(
        displayID: CGDirectDisplayID, screen: CGRect, captionXs: [CGFloat]
    ) async throws -> (SCStream, Output, String) {
        // Every app, not only those with windows on screen, so Spaceman can be left out before its labels show.
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw WatchFailure.noDisplay(displayID)
        }
        let own = MissionControlMotionRecorder.spaceman(among: content.applications) { $0.processID }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: 0, y: 0, width: screen.width, height: Self.band)
        config.width = Int(screen.width)
        config.height = Int(Self.band)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 120)
        config.queueDepth = 4
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        config.showsCursor = false
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        let output = Output(finder: NamesRowFinder(captionXs: captionXs), watcher: self)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: queue)
        return (stream, output, "\(config.width)x\(config.height)")
    }

    func stop() {
        generation += 1
        isStarting = false
        stream?.stopCapture { _ in }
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
    fileprivate func find(_ image: LumaImage, with finder: NamesRowFinder) -> CGFloat? {
        let known = bandGreys.flatMap { $0.captionXs == finder.captionXs ? $0.greys : nil }
        let finding = finder.find(in: image, bandGreys: known)
        if let greys = finding?.bandGreys { bandGreys = (finder.captionXs, greys) }
        return finding?.offset
    }

    /// Hands `sighting` to the main thread.
    fileprivate func deliver(_ sighting: BarSighting) {
        DispatchQueue.main.async { [weak self] in self?.onSighting?(sighting) }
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

/// Finds the names row in each new frame, and hands on what it found, again for a frame that shows no change.
private final class Output: NSObject, SCStreamOutput {
    private let finder: NamesRowFinder
    private weak var watcher: BarWatcher?
    /// Whether a frame has been read, and what it showed, for frames that show no change. Used only on the stream's
    /// queue.
    private var hasRead = false
    private var lastOffset: CGFloat?
    private static let timebase: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) / 1e9
    }()

    init(finder: NamesRowFinder, watcher: BarWatcher) {
        self.finder = finder
        self.watcher = watcher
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
        let offset: CGFloat?
        switch status {
        case .complete:
            guard let image = sampleBuffer.imageBuffer.flatMap(Self.luma) else { return }
            offset = watcher.find(image, with: finder)
            hasRead = true
            lastOffset = offset
        case .idle:
            guard hasRead else { return }
            offset = lastOffset
        default:
            return
        }
        watcher.deliver(BarSighting(offset: offset, shown: shown, delivered: delivered))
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
