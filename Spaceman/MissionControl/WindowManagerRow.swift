//
//  WindowManagerRow.swift
//  Spaceman
//
//  The rows WindowManager's Spaces Bar shows on macOS 27, told apart from its Accessibility, and where each shows its
//  pictures and captions against the cells Accessibility gives.
//

import CoreGraphics

/// A row of WindowManager's Spaces Bar on macOS 27, as filmed at 15 and 16 desktops on a 2560x1440 primary
/// (`tools/measure/notes/macos27-bar.md`), told from the bar's frame and its cells' widths, which a cell's rect keeps
/// from its Accessibility frame. Its cells are the buttons' rects on screen, as the normaliser makes them.
enum WindowManagerRow: Equatable {
    /// The names, in the band at the screen's top: never magnified, every name captioned.
    case names
    /// Thumbnails at their full size, every one captioned, none magnified: 15's.
    case thumbnails
    /// Thumbnails too many to show at their full size, magnified about the pointer, only the hovered one captioned:
    /// 16's.
    case magnifying

    /// A bar this tall or less shows names: midway between the names row's group, 40 tall, and the thumbnails', 146.
    static let namesHeightLimit: CGFloat = 93
    /// A thumbnail's cell at its full size, as at 15. Inferred from one count either side on one screen: a row of cells
    /// all this wide doesn't magnify, and one with any narrower, as 16's at 150, does (R71).
    static let fullCellWidth: CGFloat = 160.27
    /// How far a cell's width may be off another's, or the full size, and count as the same.
    static let widthTolerance: CGFloat = 2

    /// The row on a bar whose frame is `bar`, its cells `cells`, left to right: their widths alone count, so their
    /// Accessibility frames and their rects tell the same row.
    init(cells: [CGRect], bar: CGRect) {
        let widths = cells.map(\.width)
        if Self.showsNames(bar) {
            self = .names
        } else if let narrowest = widths.min(), let widest = widths.max(),
                  widest - narrowest > Self.widthTolerance || narrowest < Self.fullCellWidth - Self.widthTolerance {
            self = .magnifying
        } else {
            self = .thumbnails
        }
    }

    /// The row `bar` shows.
    init(_ bar: BarLayout) {
        self.init(cells: bar.buttons.map(\.frame), bar: bar.frame)
    }

    /// Whether a bar whose frame is `bar` shows the names row.
    static func showsNames(_ bar: CGRect) -> Bool {
        bar.height <= namesHeightLimit
    }

    /// How far across from its Accessibility cell the row shows the picture at `place`, counting from 0. At 15 the
    /// film has Desktop n at AX − (0.25 + 0.5·n), 7.5pt off at Desktop 15, filmed at 15 desktops on 2560pt alone
    /// (R71); the names and 16's thumbnails at rest show within 0.25pt of AX.
    func filmShift(at place: Int) -> CGFloat {
        self == .thumbnails ? -(0.25 + 0.5 * CGFloat(place + 1)) : 0
    }

    /// The span across of the picture in each of `cells`, left to right: centred in its cell, 0.839 of its width at 15
    /// (134.5 of 160.27), and 0.840 of it and 1.47pt at 16, magnified or not (rms 2.0pt). None on a names row.
    func pictures(in cells: [CGRect]) -> [Range<CGFloat>] {
        guard self != .names else { return [] }
        return cells.map { cell in
            let half = pictureWidth(inCellOf: cell.width) / 2
            return (cell.midX - half)..<(cell.midX + half)
        }
    }

    /// Where the caption's baseline sits under `cell`: 6.0pt above a name's cell's bottom, 6.94pt above a thumbnail's
    /// at 15; at 16, where the hovered caption follows its picture down as it magnifies, 14.15pt below the cell's
    /// middle and 0.267 of the picture's width further (filmed as 0.267 × width + 91.65, the cells' middles at 77.5).
    func captionBaseline(under cell: CGRect) -> CGFloat {
        switch self {
        case .names: return cell.maxY - 6.0
        case .thumbnails: return cell.maxY - 6.94
        case .magnifying: return cell.midY + 14.15 + 0.267 * pictureWidth(inCellOf: cell.width)
        }
    }

    /// How plates cover the captions of `bar`'s row: none on a magnifying one, whose one caption follows its picture as
    /// it grows and shrinks.
    static func plateShape(of bar: BarLayout) -> PlateShape? {
        switch WindowManagerRow(bar) {
        case .names: return .names
        case .thumbnails: return .thumbnails
        case .magnifying: return nil
        }
    }

    private func pictureWidth(inCellOf width: CGFloat) -> CGFloat {
        self == .thumbnails ? 0.839 * width : 0.840 * width + 1.47
    }
}

extension RowNormaliser {

    /// WindowManager's: each button's Accessibility frame is centred on its origin, and at 15 each thumbnail moved
    /// across to where the film has it. The shift hangs on the place alone, so a row's rects move with its frames as it
    /// slides across. The bar's own frame is a top-left rect, and taken as it is.
    static let windowManager = RowNormaliser(
        row: { raw, bar in
            let row = WindowManagerRow(cells: raw, bar: bar)
            return raw.enumerated().map { place, frame in
                frame.centredOnOrigin().offsetBy(dx: row.filmShift(at: place), dy: 0)
            }
        },
        button: { raw, _ in raw.centredOnOrigin() })
}
