//
//  TraceCore.swift
//  SpacemanTests
//
//  What every golden trace of the Mission Control labels shares, whichever macOS's Spaces Bar its harness drives: the
//  trace and how it is written, the overlay and reader that write to it, and the golden files it is checked against.
//

import AppKit
import XCTest
@testable import Spaceman

// MARK: - Trace

/// A trace being written: a line for each moment driven, its time from the start in seconds, with what the tracker
/// did then. Short calls go on the moment's line; a render whose labels changed lists them under it.
final class TraceLog {
    /// The longest line short calls are gathered into.
    static let width = 110

    private(set) var lines: [String] = []
    private let origin: TimeInterval
    /// The line short calls go on, and whether it has any yet.
    private var open: Int?
    private var openHasCalls = false

    init(origin: TimeInterval) {
        self.origin = origin
    }

    var text: String { lines.joined(separator: "\n") }

    func moment(_ time: TimeInterval, _ what: String) {
        lines.append("\(seconds(time)) \(what)")
        open = lines.count - 1
        openHasCalls = false
    }

    func call(_ text: String) {
        if let open, lines[open].count + 2 + text.count <= Self.width {
            lines[open] += (openHasCalls ? ", " : ": ") + text
        } else {
            lines.append("  " + text)
            open = lines.count - 1
        }
        openHasCalls = true
    }

    func block(_ header: String, _ body: [String]) {
        lines.append("  " + header)
        lines += body.map { "    " + $0 }
        open = nil
    }

    /// A moment in the trace, in seconds from its start.
    func seconds(_ time: TimeInterval) -> String {
        Self.number(time - origin, 4)
    }

    /// `value` to `digits` decimals, never as -0.
    static func number(_ value: CGFloat, _ digits: Int) -> String {
        let scale = pow(10, CGFloat(digits))
        let rounded = (value * scale).rounded() / scale
        return String(format: "%.\(digits)f", rounded == 0 ? 0 : rounded)
    }

    static func number(_ value: Double, _ digits: Int) -> String {
        number(CGFloat(value), digits)
    }

    static func point(_ point: CGPoint) -> String {
        "\(number(point.x, 2)),\(number(point.y, 2))"
    }

    static func size(_ size: CGSize) -> String {
        "\(number(size.width, 2))x\(number(size.height, 2))"
    }

    static func rect(_ rect: CGRect) -> String {
        "\(point(rect.origin)) \(size(rect.size))"
    }

    static func color(_ color: CGColor) -> String {
        (color.components ?? []).map { number($0, 3) }.joined(separator: ",")
    }
}

/// How a trace writes what the overlay is asked to draw: every part of a label that changes what is on the screen.
struct TraceFormat {
    let log: TraceLog
    /// The style the labels are drawn in, which tells a box in its space's colour from the native look's fallback.
    let style: () -> MissionControlLabelStyle

    func timing(_ timing: MotionTiming) -> String {
        let curve = timing.curve
        let points = [curve.x1, curve.y1, curve.x2, curve.y2].map { TraceLog.number($0, 3) }.joined(separator: ",")
        return "[\(TraceLog.number(timing.delay, 3))+\(TraceLog.number(timing.duration, 3)) c\(points)]"
    }

    func slide(_ slide: TimedSlide) -> String {
        "\(TraceLog.number(slide.from, 4))>\(TraceLog.number(slide.to, 4)) at \(log.seconds(slide.reference)) "
            + timing(slide.timing)
    }

    func label(_ label: MissionControlLabel) -> [String] {
        var head = "\(label.key) \"\(label.name)\""
        if label.covers != label.name { head += " over \"\(label.covers)\"" }
        head += " at \(TraceLog.point(label.centre)) max \(TraceLog.number(label.maxWidth, 2))"
            + " bar \(TraceLog.number(label.barHeight, 0))"
        var lines: [String] = []
        let face = look(of: label)
        if !face.isEmpty {
            lines = [head] + face.map { "  " + $0 }
        } else {
            let kind = style() == .nativeLook ? "fallback" : "colour"
            lines = [head + " \(kind) \(label.colorHex ?? "none")"]
        }
        if let padding = label.lookPadding {
            lines.append("  padded \(TraceLog.number(padding.width, 2)) in \(TraceLog.color(padding.fill))")
        }
        if let shift = label.shift {
            lines.append("  shift \(TraceLog.number(shift.from, 2)) at \(log.seconds(shift.reference)) "
                         + timing(shift.timing))
        }
        if let grow = label.grow {
            lines.append("  move \(TraceLog.number(grow.from.dx, 2)),\(TraceLog.number(grow.from.dy, 2))"
                         + " at \(log.seconds(grow.reference)) " + timing(grow.timing))
        }
        return lines
    }

    /// A label drawn to match a native caption: its look, its strip face or its plate, and where its top-left goes.
    private func look(of label: MissionControlLabel) -> [String] {
        let origin = label.lookOrigin.map { " from \(TraceLog.point($0))" } ?? ""
        if let look = label.look {
            return ["look \(TraceLog.rect(look.frame)) top \(TraceLog.number(look.top, 2))"
                    + " base \(TraceLog.number(look.baseline, 2))" + origin]
        }
        if let strip = label.strip {
            let crop = [strip.crop.minX, strip.crop.minY, strip.crop.width, strip.crop.height]
                .map { TraceLog.number($0, 4) }.joined(separator: ",")
            return ["strip \(TraceLog.size(strip.layout.size)) cut \(TraceLog.number(strip.layout.cut, 2))" + origin,
                    "  crop \(crop), name at \(TraceLog.rect(strip.layout.nameFrame))"]
        }
        if let plate = label.plate {
            return ["plate \(TraceLog.size(plate.size)) base \(TraceLog.number(plate.baseline, 2))"
                    + " fill \(TraceLog.color(plate.fill)) text \(TraceLog.color(plate.text))" + origin]
        }
        return []
    }
}

// MARK: - Collaborators that write the trace

/// The fake overlay, each call written to the trace as it is made.
final class TracingOverlay: LabelDrawing {
    let fake = FakeLabelDrawing()
    private let format: TraceFormat
    private var lastLabels: [String]?
    private var lastSlide: TimedSlide?

    init(format: TraceFormat) {
        self.format = format
    }

    var isShowing: Bool { fake.isShowing }
    var debugState: String { fake.debugState }

    func render(_ labels: [MissionControlLabel], retraction: CGFloat, slide: TimedSlide?, redrawing: Bool) {
        fake.render(labels, retraction: retraction, slide: slide, redrawing: redrawing)
        var header = "render r" + TraceLog.number(retraction, 4)
        if let slide { header += slide == lastSlide ? ", same slide" : ", slide " + format.slide(slide) }
        if redrawing { header += ", redrawing" }
        let lines = labels.flatMap(format.label)
        if labels.isEmpty {
            format.log.call(header + ", no labels")
        } else if lines == lastLabels {
            format.log.call(header + ", same labels")
        } else {
            format.log.block(header + ":", lines)
        }
        lastLabels = lines
        lastSlide = slide
    }

    func prepare(screens: [CGRect]) {
        fake.prepare(screens: screens)
        format.log.call("prepare " + screens.map(TraceLog.rect).joined(separator: " "))
    }

    func hide() {
        fake.hide()
        format.log.call("hide")
    }

    func close() {
        fake.close()
        format.log.call("close")
    }

    func showOnEveryDesktop(_ every: Bool) {
        fake.showOnEveryDesktop(every)
        format.log.call(every ? "on every desktop" : "on this desktop only")
    }

    func layerState(for screen: CGRect) -> String { fake.layerState(for: screen) }

    func drawnLabels(at time: TimeInterval) -> [DrawnLabel] { fake.drawnLabels(at: time) }
}

/// The fake reader, each call but the frame's look at its latest reading written to the trace.
final class TracingReader: BarReader {
    let fake = FakeBarReader()
    private let log: TraceLog
    /// Whether this session's readings label spaces never named, as the tracker asked at `begin`.
    private(set) var labelsUnnamed = true

    init(log: TraceLog) {
        self.log = log
    }

    func begin(dockPID: pid_t, screens: [ScreenInfo], labelsUnnamed: Bool) {
        self.labelsUnnamed = labelsUnnamed
        fake.begin(dockPID: dockPID, screens: screens, labelsUnnamed: labelsUnnamed)
        log.call("reader begins" + (labelsUnnamed ? " labelling unnamed spaces" : ""))
    }

    func end() {
        fake.end()
        log.call("reader ends")
    }

    func latest(waitingUpTo timeout: TimeInterval) -> BarReading {
        fake.latest(waitingUpTo: timeout)
    }

    func request(remeasure: Bool, magnification: BarMagnification) {
        fake.request(remeasure: remeasure, magnification: magnification)
        log.call(remeasure ? "request remeasure" : "request")
    }

    func remeasureSoon() {
        fake.remeasureSoon()
        log.call("remeasure soon")
    }
}

// MARK: - Golden traces

/// The golden traces, kept as files in `Traces` beside this one, each named for its test. With
/// SPACEMAN_RECORD_TRACES=1 in the tests' environment (through xcodebuild, TEST_RUNNER_SPACEMAN_RECORD_TRACES=1), each
/// test writes its trace over its golden instead, and fails, so a recording never passes for a check: the files'
/// diff is the review.
enum GoldenTraces {

    static let recordKey = "SPACEMAN_RECORD_TRACES"

    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Traces")

    /// Where `test`'s golden trace is kept: `test` is its function, as `#function` names it.
    static func url(of test: String) -> URL {
        folder.appendingPathComponent(test.replacingOccurrences(of: "()", with: "") + ".trace")
    }

    /// Checks `trace` against `test`'s golden, failing with where they first part; or, recording, writes it there and
    /// fails.
    static func check(_ trace: TraceLog, test: String, file: StaticString, line: UInt) {
        let url = url(of: test)
        if ProcessInfo.processInfo.environment[recordKey] == "1" {
            do {
                try (trace.text + "\n").write(to: url, atomically: true, encoding: .utf8)
                XCTFail("Recorded \(url.lastPathComponent): review its diff", file: file, line: line)
            } catch {
                XCTFail("Couldn't record \(url.path): \(error)", file: file, line: line)
            }
            return
        }
        guard let golden = try? String(contentsOf: url, encoding: .utf8) else {
            XCTFail("No golden trace at \(url.path): record it with \(recordKey)=1", file: file, line: line)
            return
        }
        let expected = golden.hasSuffix("\n") ? String(golden.dropLast()) : golden
        if let difference = firstDifference(expected: expected.components(separatedBy: "\n"), actual: trace.lines) {
            XCTFail(difference, file: file, line: line)
        }
    }

    /// Where `actual` first parts from `expected`, and in the moment at what time, with the lines around it in each;
    /// nil when they agree.
    static func firstDifference(expected: [String], actual: [String]) -> String? {
        let count = max(expected.count, actual.count)
        guard let first = (0..<count).first(where: { line($0, of: expected) != line($0, of: actual) }) else {
            return nil
        }
        let shown = max(0, first - 2)..<min(count, first + 6)
        let excerpt = { (lines: [String]) in
            shown.map { index in
                (index == first ? "> " : "  ") + "\(index + 1): " + (line(index, of: lines) ?? "(none)")
            }.joined(separator: "\n")
        }
        let at = (moment(of: first, in: actual) ?? moment(of: first, in: expected)).map { ", at \($0)s" } ?? ""
        return "Trace differs from line \(first + 1)\(at) (\(expected.count) lines expected, \(actual.count) traced)\n"
            + "expected:\n\(excerpt(expected))\ntraced:\n\(excerpt(actual))"
    }

    private static func line(_ index: Int, of lines: [String]) -> String? {
        lines.indices.contains(index) ? lines[index] : nil
    }

    /// The time of the moment that line `index` of `lines` is in: the first word of the last line at or before it
    /// that isn't indented.
    private static func moment(of index: Int, in lines: [String]) -> String? {
        lines.prefix(index + 1).last { !$0.hasPrefix(" ") }?.split(separator: " ").first.map(String.init)
    }
}
