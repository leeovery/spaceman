//
//  SpyGeometry.swift
//  SpacemanTests
//
//  A host's Spaces Bar geometry, each question asked of it noted.
//

import AppKit
@testable import Spaceman

/// `answering`'s geometry, every question put to it noted by name in `asked`, in turn, and its answer passed on
/// unchanged; save the hover's, where `hover` and `hoverPasses` are set, which stand in for `answering`'s.
final class SpyGeometry: BarGeometry, @unchecked Sendable {
    let answering: BarGeometry
    var hover: ((BarLayout, CGPoint) -> BarHover)?
    var hoverPasses: ((BarLayout) -> [HoverPass])?
    private let lock = NSLock()
    private var questions: [String] = []

    init(answering: BarGeometry = DockGeometry()) {
        self.answering = answering
    }

    /// The questions asked so far, by their names, in turn.
    var asked: [String] {
        lock.lock()
        defer { lock.unlock() }
        return questions
    }

    private func noted<Answer>(_ question: String = #function, _ answer: () -> Answer) -> Answer {
        lock.lock()
        questions.append(question)
        lock.unlock()
        return answer()
    }

    func captionCentres(below frames: [CGRect], on bar: CGRect, labelHeight: CGFloat) -> [CGPoint] {
        noted { answering.captionCentres(below: frames, on: bar, labelHeight: labelHeight) }
    }

    func plateCeiling(underThumbnailWidth thumbnailWidth: CGFloat, barHeight: CGFloat, screen: CGSize, current: Bool)
        -> CGFloat {
        noted {
            answering.plateCeiling(
                underThumbnailWidth: thumbnailWidth, barHeight: barHeight, screen: screen, current: current)
        }
    }

    func showsThumbnails(_ bar: BarLayout) -> Bool {
        noted { answering.showsThumbnails(bar) }
    }

    func retraction(bar: CGRect, screen: CGRect) -> CGFloat {
        noted { answering.retraction(bar: bar, screen: screen) }
    }

    func travel(ofBar bar: CGRect) -> CGFloat {
        noted { answering.travel(ofBar: bar) }
    }

    func hover(on bar: BarLayout, pointer: CGPoint) -> BarHover {
        noted { hover?(bar, pointer) ?? answering.hover(on: bar, pointer: pointer) }
    }

    func hoverPasses(on bar: BarLayout) -> [HoverPass] {
        noted { hoverPasses?(bar) ?? answering.hoverPasses(on: bar) }
    }

    var hoverCaptionDelay: Int? {
        noted { answering.hoverCaptionDelay }
    }

    func closeButton(on bar: BarLayout, clickedAt point: CGPoint) -> Int? {
        noted { answering.closeButton(on: bar, clickedAt: point) }
    }

    func centred(_ bar: BarLayout) -> BarLayout {
        noted { answering.centred(bar) }
    }

    func predictedCentres(
        count: Int, shown: Int, screenMinX: CGFloat, screenWidth: CGFloat, width: CGFloat, spacing: CGFloat
    ) -> [CGFloat] {
        noted {
            answering.predictedCentres(
                count: count, shown: shown, screenMinX: screenMinX, screenWidth: screenWidth, width: width,
                spacing: spacing)
        }
    }

    func grabOffset(pointerX: CGFloat, thumbnailMidX: CGFloat) -> CGFloat {
        noted { answering.grabOffset(pointerX: pointerX, thumbnailMidX: thumbnailMidX) }
    }

    func dragGap(from gap: Int, centres: [CGFloat], middleX: CGFloat) -> Int {
        noted { answering.dragGap(from: gap, centres: centres, middleX: middleX) }
    }
}
