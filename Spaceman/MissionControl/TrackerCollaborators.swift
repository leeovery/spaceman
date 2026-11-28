//
//  TrackerCollaborators.swift
//  Spaceman
//
//  What the Mission Control labels' tracker drives: the reader of the Spaces Bars, the labels' windows, the
//  trackpad's swipes and the display's frames.
//

import AppKit

/// Reads the Spaces Bars off the main thread, for the tracker to take the latest reading each frame.
protocol BarReader: AnyObject {
    func begin(dockPID: pid_t, screens: [ScreenInfo], labelsUnnamed: Bool)
    func end()
    func latest(waitingUpTo timeout: TimeInterval) -> DockReader.Reading
    func request(remeasure: Bool, magnification: BarMagnification)
    func remeasureSoon()
}

/// Draws the labels over Mission Control.
protocol LabelDrawing: AnyObject {
    var isShowing: Bool { get }
    var debugState: String { get }
    func render(_ labels: [MissionControlLabel], retraction: CGFloat, slide: TimedSlide?, redrawing: Bool)
    func prepare(screens: [CGRect])
    func hide()
    func close()
    func showOnEveryDesktop(_ every: Bool)
    func layerState(for screen: CGRect) -> String
    func drawnLabels(at time: TimeInterval) -> [DrawnLabel]
}

/// Follows the trackpad's swipes that open and close Mission Control, and the clicks and drops in it.
protocol SwipeSource: AnyObject {
    var state: MissionControlSwipeTracker.State { get }
    var gesture: Int { get }
    var gestureStart: CGFloat { get }
    var isGestureActive: Bool { get }
    var pressedAt: CGPoint? { get }
    var onSwipe: (() -> Void)? { get set }
    var onClick: ((CGPoint) -> Void)? { get set }
    var onDrop: ((CGPoint) -> Void)? { get set }
    var currentRetraction: () -> CGFloat { get set }
    func start()
    func stop()
    func settle()
}

/// Calls back once per display frame while running.
protocol FrameTicking: AnyObject {
    var targetTime: TimeInterval? { get }
    var frameDuration: TimeInterval { get }
    func start()
    func stop()
}
