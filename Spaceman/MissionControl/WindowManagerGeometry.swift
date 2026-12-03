//
//  WindowManagerGeometry.swift
//  Spaceman
//
//  WindowManager's Spaces Bar's geometry on macOS 27, as far as it has been measured.
//

import AppKit

/// WindowManager's Spaces Bar on macOS 27, as filmed at 15 and 16 desktops on a 2560x1440 primary
/// (`tools/measure/notes/macos27-bar.md`). Its frames are rects on screen, as its row normaliser makes them from
/// Accessibility's, whose origins are each button's centre; which row a bar shows is its `WindowManagerRow`'s.
///
/// `BarFeatures` keeps macOS 27 off the answers not yet measured. Should one be asked all the same, it is reported,
/// with the step that films it, and a fail-safe answer comes back. Each would misplace labels if reached: `grabOffset`,
/// `dragGap`, `plateCeiling`, `closeButton`, whose nil falls through to a thumbnail's click, and `predictedCentres`,
/// whose none leaves the labels put with no reflow.
struct WindowManagerGeometry: BarGeometry {

    /// Where the hidden tuning key `missionControlCaptionOffset` is read, which moves the captions off `captionDrop`.
    // Read from any thread: UserDefaults is thread-safe, as Apple documents, though not marked Sendable.
    nonisolated(unsafe) let tuning: UserDefaults
    /// Told of each answer asked for that isn't yet measured, and the step that films it: live, `flagUnmeasured`, as
    /// `BarSource.windowManager` has it.
    let reportUnmeasured: @Sendable (_ answer: String, _ step: String) -> Void

    /// How far below a name's centre its caption's label sits, measured by ActiveSpace on macOS 27.0. The tuning key
    /// moves every caption as far off its place as it is off this.
    static let captionDrop: CGFloat = 53
    /// How far above a caption's baseline its label's middle sits, on every row: where `captionDrop` puts it under a
    /// name, whose 129pt cell's bottom the film has 6.0pt below the baseline, and which cover.py passes at rest.
    static let labelAboveBaseline: CGFloat = 5.5
    /// How far the names row's labels rise as it closes: fitted on its band's edge over four closes, the end left free
    /// (inferred; the band shows until 38pt of rise).
    static let namesTravel: CGFloat = 44

    // MARK: Captions

    /// Each caption `labelAboveBaseline` above its baseline as the bar's row has it, across at its cell's middle, as
    /// far moved as the tuning key says, read each time a row is placed. The film has a name's caption within 0.2pt of
    /// its cell's middle, and a thumbnail's within 0.5pt of its picture's, which is its cell's once normalised.
    func captionCentres(below frames: [CGRect], on bar: CGRect, labelHeight: CGFloat) -> [CGPoint] {
        let row = WindowManagerRow(cells: frames, bar: bar)
        let tuned = (tuning.object(forKey: "missionControlCaptionOffset") as? Double).map { CGFloat($0) }
        let moved = (tuned ?? Self.captionDrop) - Self.captionDrop
        return frames.map { CGPoint(x: $0.midX, y: row.captionBaseline(under: $0) - Self.labelAboveBaseline + moved) }
    }

    /// No ceiling: a plate starts at the bar's top, as where its thumbnail isn't known.
    func plateCeiling(underThumbnailWidth thumbnailWidth: CGFloat, barHeight: CGFloat, screen: CGSize, current: Bool)
        -> CGFloat {
        notYetMeasured(until: "D1, the native look", answering: 0)
    }

    // MARK: The bar

    func showsThumbnails(_ bar: BarLayout) -> Bool {
        !WindowManagerRow.showsNames(bar.frame)
    }

    /// How far the bar's group has risen off `screen`, as a fraction of its travel: 0 at rest, where the film has the
    /// group's top at the screen's, 1 gone. What AX's group does as the bar closes is unfilmed (R28).
    func retraction(bar: CGRect, screen: CGRect) -> CGFloat {
        min(max((screen.minY - bar.minY) / travel(ofBar: bar), 0), 1)
    }

    /// The names row's `namesTravel`; the thumbnails' the bar's height, their band 146.5pt tall in the film, rising
    /// under the menu bar.
    func travel(ofBar bar: CGRect) -> CGFloat {
        WindowManagerRow.showsNames(bar) ? Self.namesTravel : bar.height
    }

    // MARK: Hover

    /// Over the bar while the pointer is within its height and width. On the thumbnails' row the hovered thumbnail is
    /// the one whose button's frame holds the pointer, across and down: the person sees macOS caption a thumbnail out
    /// to about the middle of the gap either side, and none in the sliver between two frames, which AX has wider than
    /// their pictures (the film's 0.840 × AX width + 1.47). Off every frame, as above the pictures or in that sliver,
    /// the one whose picture the pointer's x is over: the film's sweeps, the pointer at y 15, show the caption at 16
    /// only there, and none between two pictures or beside the end ones. A names row has none.
    func hover(on bar: BarLayout, pointer: CGPoint) -> BarHover {
        let top = bar.screen.minY
        guard (top...(top + bar.frame.height)).contains(pointer.y),
              (bar.frame.minX...bar.frame.maxX).contains(pointer.x)
        else { return .off }
        let pictures = pictures(on: bar)
        guard !pictures.isEmpty else { return .over(nil) }
        let cell = bar.buttons.firstIndex { $0.frame.contains(pointer) }
        return .over(cell ?? pictures.firstIndex { $0.contains(pointer.x) })
    }

    /// Each picture's edges, where the hover passes between it and the gap beside it above the pictures. On their row
    /// it passes at the buttons' frames' edges instead, which needs the pointer's y: left until `hoverCaptionDelay`,
    /// the only reason passes are asked for, is measured.
    func hoverPasses(on bar: BarLayout) -> [HoverPass] {
        pictures(on: bar).enumerated().flatMap { place, picture in
            [HoverPass(x: picture.lowerBound, from: nil, to: place),
             HoverPass(x: picture.upperBound, from: place, to: nil)]
        }
    }

    /// Not known: so no label is drawn beside the hovered one, as the films show the caption change desktop in one
    /// frame, until a 120fps film times it against the pointer's crossing (R19).
    var hoverCaptionDelay: Int? {
        nil
    }

    private func pictures(on bar: BarLayout) -> [Range<CGFloat>] {
        WindowManagerRow(bar).pictures(in: bar.buttons.map(\.frame))
    }

    // MARK: Buttons on the thumbnails

    func closeButton(on bar: BarLayout, clickedAt point: CGPoint) -> Int? {
        notYetMeasured(until: "E, desktops added and removed", answering: nil)
    }

    // MARK: Where WindowManager puts the thumbnails

    /// At 15, the row as Accessibility has it centred on the screen, as the film shows it slide back after the pointer
    /// leaves a row entered off centre, to Desktop 1 at 143.2. At 16 where they are, as the strip never slides; the
    /// names row where it is, its middle 1.75pt left of the screen's.
    func centred(_ bar: BarLayout) -> BarLayout {
        let row = WindowManagerRow(bar)
        guard row == .thumbnails, let first = bar.buttons.first?.frame, let last = bar.buttons.last?.frame
        else { return bar }
        let left = first.minX - row.filmShift(at: 0) - bar.screen.minX
        let right = bar.screen.maxX - (last.maxX - row.filmShift(at: bar.buttons.count - 1))
        return bar.offsetBy(dx: (right - left) / 2)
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
