//
//  BarMotion.swift
//  Spaceman
//
//  How the host of Mission Control's Spaces Bar moves it where it reports only where the bar ends up, for the labels
//  to replay.
//

import Foundation

/// The motions of the Spaces Bar the tracker replays, as its host runs them: each one's timing, from the event the
/// tracker sees it start by, or nil where it isn't measured on the host. The tracker asks these of the environment's
/// motion and of nothing else.
///
/// A motion with no timing isn't replayed: the labels follow the reader's end state as it comes, as each one says.
/// That is safe only where the reader's end state trails the screen, as the Dock's does. Where it leads, as
/// WindowManager's does, following it puts labels over nothing: a host may leave a motion it has a feature for to the
/// reader only by listing it in `followed`, with why.
struct BarMotion: Equatable {

    // MARK: Opening and closing

    /// Opening, timed from the window server's "Mission Control began" event. Without it, the labels wait for the
    /// reader's first bar.
    var open: MotionTiming?
    /// Closing the bar of names, timed from the reader reporting the bar gone or fully up. Without it, the labels go
    /// with the bar as the reader reports it, and once it is gone, go.
    var close: MotionTiming?
    /// Closing the bar of thumbnails, timed the same way, and followed the same way without it.
    var closeExpanded: MotionTiming?
    /// Closing the bar of thumbnails by a click off the bars, timed from the click. Without it, the labels stay until
    /// the reader reports the close.
    var clickClose: MotionTiming?
    /// Closing into the current desktop by a click on its thumbnail, timed from the click. Without it, the labels stay
    /// until the reader reports the close.
    var choose: MotionTiming?
    /// Mission Control asked back while closing, the bar turned around from where it is, timed from the window server's
    /// event or the reader reporting the bar coming back in. Without it, the labels follow the reader.
    var reverse: MotionTiming?

    // MARK: The thumbnails moving

    /// The thumbnails of a bar sliding sideways, timed from the reader reporting them at their new places. Without it,
    /// the labels go straight there.
    var shift: MotionTiming?
    /// The bar of names growing into thumbnails, timed from the pointer entering it. Without it, the labels stay on the
    /// names until the reader reports the thumbnails.
    var grow: GrowMotion?
    /// A desktop added, the thumbnails gliding to make room, timed from the window server's "Mission Control began".
    /// Without it, the labels go straight to where the reader reports the thumbnails.
    var add: MotionTiming?
    /// A desktop removed, the others closing the gap, timed the same way, and followed the same way without it.
    var remove: MotionTiming?
    /// A thumbnail moving aside, one place along, for one dragged over its place. Without it, the labels move aside at
    /// once.
    var makeRoom: MotionTiming?
    /// Another desktop chosen by clicking its thumbnail, zooming out of it to fill the screen, timed from the click.
    /// Without it, the labels stay until the reader reports the close.
    var zoom: MotionTiming?
    /// How long after a dragged thumbnail is let go it has settled in its place and shows its caption. Without it, its
    /// label shows once the drag is over.
    var dropSettle: TimeInterval?

    // MARK: Left to the reader

    /// The motions with no timing the host leaves to the reader on purpose, each with why following it is safe there.
    var followed: [Replay: String] = [:]

    /// Each of the motions above, by name.
    enum Replay: String, CaseIterable {
        case open, close, closeExpanded, clickClose, choose, reverse
        case shift, grow, add, remove, makeRoom, zoom, dropSettle
    }
}

/// The bar of names growing into thumbnails, timed from the pointer entering it.
struct GrowMotion: Equatable {
    /// The thumbnails growing: when they start and are grown, and the labels' move with them onto a bar that doesn't
    /// magnify.
    var thumbnails: MoveTiming
    /// The captions riding the grow onto a bar that magnifies, from the names down to under the thumbnails.
    var captions: MoveTiming
    /// How long after the pointer enters the names the host's captions under a magnifying bar's thumbnails not hovered
    /// are gone, every label staying until then.
    var captionsGone: TimeInterval
    /// How far down its ride the current space's label riding onto a magnifying bar loses its pill.
    var pillGone: CGFloat
    /// How far, as a share of its travel, a label riding onto a magnifying bar reaches past its look either side.
    var rideSpread: CGFloat
}
