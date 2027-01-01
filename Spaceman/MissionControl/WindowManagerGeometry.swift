//
//  WindowManagerGeometry.swift
//  Spaceman
//
//  Where WindowManager puts what the labels follow in Mission Control's Spaces Bar: captions and thumbnails.
//

import AppKit

/// WindowManager's Spaces Bar in AX coordinates, origin at the top-left of the primary display, y down, as filmed at 15
/// and 16 desktops on a 2560x1440 primary (`tools/measure/notes/macos27-bar.md`). Where captions sit, which bar shows
/// thumbnails, how far the labels lift with the bar, and which thumbnail the pointer hovers. The tracker and the reader
/// ask these of the environment's geometry and of nothing else.
///
/// Every frame it is given is a rect on screen, as its row normaliser makes them from Accessibility's, whose origins
/// are each button's centre, before anything else sees them, so the shared middles, hit tests and containment are right
/// everywhere. Which row a bar shows is its `WindowManagerRow`'s.
struct WindowManagerGeometry: Sendable {

    /// Where the hidden tuning key `missionControlCaptionOffset` is read, which moves the captions off `captionDrop`.
    // Read from any thread: UserDefaults is thread-safe, as Apple documents, though not marked Sendable.
    nonisolated(unsafe) let tuning: UserDefaults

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

    /// Where the captions sit under a row of buttons with frames `frames`, left to right, one each, on a bar whose
    /// frame is `bar`: each `labelAboveBaseline` above its baseline as the bar's row has it, across at its cell's
    /// middle, as far moved as the tuning key says, read each time a row is placed. The film has a name's caption
    /// within 0.2pt of its cell's middle, and a thumbnail's within 0.5pt of its picture's, which is its cell's once
    /// normalised.
    func captionCentres(below frames: [CGRect], on bar: CGRect) -> [CGPoint] {
        let row = WindowManagerRow(cells: frames, bar: bar)
        let tuned = (tuning.object(forKey: "missionControlCaptionOffset") as? Double).map { CGFloat($0) }
        let moved = (tuned ?? Self.captionDrop) - Self.captionDrop
        return frames.map { CGPoint(x: $0.midX, y: row.captionBaseline(under: $0) - Self.labelAboveBaseline + moved) }
    }

    // MARK: The bar

    /// Whether `bar` shows thumbnails, not the row of names.
    func showsThumbnails(_ bar: BarLayout) -> Bool {
        !WindowManagerRow.showsNames(bar.frame)
    }

    /// How far the bar's group has risen off `screen`, as a fraction of its travel: 0 at rest, where the film has the
    /// group's top at the screen's, 1 gone. What AX's group does as the bar closes is unfilmed (R28).
    func retraction(bar: CGRect, screen: CGRect) -> CGFloat {
        min(max((screen.minY - bar.minY) / travel(ofBar: bar), 0), 1)
    }

    /// How far the labels of a bar with frame `bar` rise as it slides from rest to gone: the names row's `namesTravel`;
    /// the thumbnails' the bar's height, their band 146.5pt tall in the film, rising under the menu bar.
    func travel(ofBar bar: CGRect) -> CGFloat {
        WindowManagerRow.showsNames(bar) ? Self.namesTravel : bar.height
    }

    // MARK: Hover

    /// Whether the pointer at `pointer` is over `bar`, and on which thumbnail there, if any: the one whose caption
    /// shows on a bar that magnifies.
    ///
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

    private func pictures(on bar: BarLayout) -> [Range<CGFloat>] {
        WindowManagerRow(bar).pictures(in: bar.buttons.map(\.frame))
    }
}
