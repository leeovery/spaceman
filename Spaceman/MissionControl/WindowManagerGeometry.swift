//
//  WindowManagerGeometry.swift
//  Spaceman
//
//  WindowManager's Spaces Bar's geometry on macOS 27, as far as it has been measured.
//

import AppKit

/// WindowManager's Spaces Bar on macOS 27, its frames rects on screen as its reader turns them from Accessibility's,
/// whose origins are each button's centre. Only where the poll draws the labels of a bar at rest is answered yet.
/// Every other answer is not yet measured: asked, it is reported, and a fail-safe answer comes back that hides labels
/// rather than misplaces them. Only features off on WindowManager ask, and the step of the macOS 27 port that films
/// each turns it on and answers it here.
struct WindowManagerGeometry: BarGeometry {

    /// Where the hidden tuning key `missionControlCaptionOffset` is read, which moves the captions off `captionDrop`.
    let tuning: UserDefaults
    /// Told of each answer asked for that isn't yet measured, and the step that films it.
    var reportUnmeasured: (_ answer: String, _ step: String) -> Void = Self.flagUnmeasured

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
        notYetMeasured(until: "B1, the bar at rest, per frame", answering: false)
    }

    /// Gone, so the labels go with it.
    func retraction(bar: CGRect, screen: CGRect) -> CGFloat {
        notYetMeasured(until: "B2, the closes", answering: 1)
    }

    func travel(ofBar bar: CGRect) -> CGFloat {
        notYetMeasured(until: "B2, the closes", answering: bar.height)
    }

    // MARK: Hover

    func hoveredThumbnail(on bar: BarLayout, pointer: CGPoint) -> Int? {
        notYetMeasured(until: "B1, the bar at rest, per frame", answering: nil)
    }

    func hoverBoundaries(on bar: BarLayout) -> [CGFloat] {
        notYetMeasured(until: "B1, the bar at rest, per frame", answering: [])
    }

    // MARK: Buttons on the thumbnails

    func closesDesktop(clickedAt point: CGPoint, thumbnail: CGRect) -> Bool {
        notYetMeasured(until: "E, desktops added and removed", answering: false)
    }

    // MARK: Where WindowManager puts the thumbnails

    /// Where they are.
    func centred(_ bar: BarLayout) -> BarLayout {
        notYetMeasured(until: "B4, the grow and slide-back at 15", answering: bar)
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
