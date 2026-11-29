//
//  WindowManagerGeometry.swift
//  Spaceman
//
//  WindowManager's Spaces Bar's geometry on macOS 27, as far as it has been measured.
//

import AppKit

/// WindowManager's Spaces Bar on macOS 27, its frames rects on screen as its row normaliser is to turn them from
/// Accessibility's, whose origins are each button's centre. Only where the poll draws the labels of a bar at rest is
/// answered yet.
///
/// `BarFeatures` keeps macOS 27 off the answers not yet measured. Should one be asked all the same, it is reported,
/// with the step that films it, and a fail-safe answer comes back. Some fail-safes hide labels: `hover` and
/// `hoverPasses`, and `retraction` with `travel`. `hoverCaptionDelay`'s draws none beside the hovered one. The rest
/// would misplace them if reached: `showsThumbnails` false, `centred`, `grabOffset`, `dragGap`, `plateCeiling`,
/// `closeButton`, whose nil falls through to a thumbnail's click, and `predictedCentres`, whose none leaves the labels
/// put with no reflow.
struct WindowManagerGeometry: BarGeometry {

    /// Where the hidden tuning key `missionControlCaptionOffset` is read, which moves the captions off `captionDrop`.
    // Read from any thread: UserDefaults is thread-safe, as Apple documents, though not marked Sendable.
    nonisolated(unsafe) let tuning: UserDefaults
    /// Told of each answer asked for that isn't yet measured, and the step that films it: live, `flagUnmeasured`, as
    /// `BarSource.windowManager` has it.
    let reportUnmeasured: @Sendable (_ answer: String, _ step: String) -> Void

    /// How far below a button's centre its caption sits, measured by ActiveSpace on macOS 27.0.
    static let captionDrop: CGFloat = 53

    // MARK: Captions

    /// `captionDrop` below each button's centre, or as far as the tuning key says, read each time a row is placed.
    func captionCentres(below frames: [CGRect], labelHeight: CGFloat) -> [CGPoint] {
        let offset = tuning.object(forKey: "missionControlCaptionOffset") as? Double
        let drop = offset.map { CGFloat($0) } ?? Self.captionDrop
        return frames.map { CGPoint(x: $0.midX, y: $0.midY + drop) }
    }

    /// No ceiling: a plate starts at the bar's top, as where its thumbnail isn't known.
    func plateCeiling(underThumbnailWidth thumbnailWidth: CGFloat, barHeight: CGFloat, screen: CGSize, current: Bool)
        -> CGFloat {
        notYetMeasured(until: "D1, the native look", answering: 0)
    }

    // MARK: The bar

    /// The names row, which never magnifies, grows or closes as thumbnails do.
    func showsThumbnails(_ bar: BarLayout) -> Bool {
        notYetMeasured(until: "B1a, the bar at rest, per frame", answering: false)
    }

    /// Gone, so the labels go with it.
    func retraction(bar: CGRect, screen: CGRect) -> CGFloat {
        notYetMeasured(until: "B1a, the bar at rest, per frame", answering: 1)
    }

    func travel(ofBar bar: CGRect) -> CGFloat {
        notYetMeasured(until: "B1a, the bar at rest, per frame", answering: bar.height)
    }

    // MARK: Hover

    func hover(on bar: BarLayout, pointer: CGPoint) -> BarHover {
        notYetMeasured(until: "B1a, the bar at rest, per frame", answering: .off)
    }

    func hoverPasses(on bar: BarLayout) -> [HoverPass] {
        notYetMeasured(until: "B1a, the bar at rest, per frame", answering: [])
    }

    /// Unmeasured: none, so no label is drawn beside the hovered one, until a 120fps film times the caption against
    /// the pointer's crossing. The films so far show it change in one frame, not when.
    var hoverCaptionDelay: Int? {
        notYetMeasured(until: "B0's 120fps film", answering: nil)
    }

    // MARK: Buttons on the thumbnails

    func closeButton(on bar: BarLayout, clickedAt point: CGPoint) -> Int? {
        notYetMeasured(until: "E, desktops added and removed", answering: nil)
    }

    // MARK: Where WindowManager puts the thumbnails

    /// Where they are.
    func centred(_ bar: BarLayout) -> BarLayout {
        notYetMeasured(until: "B1a, the bar at rest, per frame", answering: bar)
    }

    /// None, so no move is predicted.
    func predictedCentres(
        count: Int, shown: Int, screenMinX: CGFloat, screenWidth: CGFloat, width: CGFloat, spacing: CGFloat
    ) -> [CGFloat] {
        notYetMeasured(until: "E, desktops added and removed", answering: [])
    }

    // MARK: A thumbnail dragged

    func grabOffset(pointerX: CGFloat, thumbnailMidX: CGFloat) -> CGFloat {
        notYetMeasured(until: "E, drags", answering: 0)
    }

    /// The place it had, so no thumbnail moves aside.
    func dragGap(from gap: Int, centres: [CGFloat], middleX: CGFloat) -> Int {
        notYetMeasured(until: "E, drags", answering: gap)
    }

    // MARK: Not yet measured

    /// `failSafe`, for the answer to `question` that no film of WindowManager has given yet, once it is reported that
    /// `step` films it.
    private func notYetMeasured<Answer>(
        _ question: String = #function, until step: String, answering failSafe: Answer
    ) -> Answer {
        reportUnmeasured(question, step)
        return failSafe
    }

    /// Logs an answer not yet measured the first time it is asked for this run, and fails the assertion every time:
    /// tests and Debug builds stop at it, a release build carries on with the fail-safe answer.
    static func flagUnmeasured(_ answer: String, step: String) {
        let message = "WindowManager's \(answer) is not yet measured: step \(step) films it"
        if asked.isFirst(answer) {
            MissionControlLabels.log.error("\(message, privacy: .public)")
        }
        assertionFailure(message)
    }

    private static let asked = AskedOnce()

    /// Which answers have been asked for this run, from any thread.
    final class AskedOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var asked: Set<String> = []

        /// Whether `answer` is asked for the first time, noting it.
        func isFirst(_ answer: String) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return asked.insert(answer).inserted
        }
    }
}
