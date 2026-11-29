//
//  FakeWindowManager.swift
//  SpacemanTests
//
//  WindowManager of macOS 27 as a tracker test has it: its Spaces Bars as its Accessibility reports them, from
//  `tools/measure/notes/macos27-bar.md`, read through its bar source's finding with nothing sent to Accessibility.
//

import AppKit
import XCTest
@testable import Spaceman

/// A Spaces Bar on one of the fake system's screens as WindowManager's Accessibility reports it on macOS 27, measured
/// on the owner's 2560x1440 primary: a row of names, `Desktop 1` on. A button's position is its thumbnail's centre,
/// where the Dock's is a corner; the bar's own frame, a group's, is its top-left corner.
struct WindowManagerBar: CustomStringConvertible {
    let screen: ScreenInfo
    let count: Int

    /// The names row's band at the screen's top (measured: AX's group is 0,0 2560x40).
    static let namesHeight: CGFloat = 40
    /// A name's button, its centre 32.5pt above the screen's top (measured, at 15 and 16 alike).
    static let nameSize = CGSize(width: 190, height: 129)
    static let nameCentreY: CGFloat = -32.5
    /// The first and last names' centres on the 2560-point primary, from its left, by how many there are (measured).
    static let measuredEnds: [Int: (first: CGFloat, last: CGFloat)] = [15: (634.5, 1922), 16: (586.5, 1970)]
    /// For any other number, or any other screen, the names 92 apart about a middle 1.75pt left of the screen's, as
    /// both measured rows' middles are (extrapolated).
    static let extrapolatedPitch: CGFloat = 92
    static let middleOffCentre: CGFloat = -1.75

    static func names(_ count: Int, on screen: ScreenInfo = FakeSystem.screen) -> WindowManagerBar {
        WindowManagerBar(screen: screen, count: count)
    }

    /// The bar's frame, as Accessibility gives it: its top-left corner and its size.
    var frame: CGRect {
        CGRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: Self.namesHeight)
    }

    /// The ends measured for this row, if it was measured.
    private var measured: (first: CGFloat, last: CGFloat)? {
        screen.frame.width == 2560 ? Self.measuredEnds[count] : nil
    }

    /// The first and last names' centres across the screen.
    private var ends: (first: CGFloat, last: CGFloat) {
        if let measured { return (screen.frame.minX + measured.first, screen.frame.minX + measured.last) }
        let middle = screen.frame.midX + Self.middleOffCentre
        let half = CGFloat(count - 1) / 2 * Self.extrapolatedPitch
        return (middle - half, middle + half)
    }

    /// Each name's button's frame, as Accessibility gives it: its origin the button's centre. The names are evenly
    /// spaced between the ends (assumed: only the ends were measured, and AX's thumbnails at 15 alternate 162 and
    /// 162.5 apart).
    var buttonFrames: [CGRect] {
        let (first, last) = ends
        let pitch = count > 1 ? (last - first) / CGFloat(count - 1) : 0
        return (0..<count).map { place in
            let centre = CGPoint(x: first + CGFloat(place) * pitch, y: screen.frame.minY + Self.nameCentreY)
            return CGRect(origin: centre, size: Self.nameSize)
        }
    }

    var titles: [String] {
        (0..<count).map { "Desktop \($0 + 1)" }
    }

    var description: String {
        let place = screen.displayID == FakeSystem.screen.displayID ? "" : " on display \(screen.displayID)"
        let extrapolated = measured == nil ? ", extrapolated" : ""
        return "names row of \(count)" + place + " in " + TraceLog.rect(frame) + extrapolated
    }
}

/// WindowManager's Accessibility as the macOS 27 poll reads it, through its bar source's finding: the Spaces Bars it
/// shows, their lists and their buttons, each an element of a process that doesn't exist, so nothing reaches
/// Accessibility. Each read is handed to `onRead`.
final class FakeWindowManager {
    static let pid: pid_t = 4343

    var onRead: ((String) -> Void)?
    private var shown: [(element: AXUIElement, list: AXUIElement, buttons: [AXButton])] = []

    /// WindowManager showing `bars` from now; each bar, and its list, a new element, as when Mission Control opens
    /// again.
    func show(_ bars: [WindowManagerBar]) {
        shown = bars.map { bar in
            let buttons = zip(bar.buttonFrames, bar.titles).map { frame, title -> AXButton in
                (FakeSystem.element(Self.pid), frame, title)
            }
            return (FakeSystem.element(Self.pid), FakeSystem.element(Self.pid), buttons)
        }
    }

    /// The bars shown, looked for in WindowManager's element `app`: fails the test if `app` is another process's.
    func spacesBars(in app: AXUIElement) -> [AXUIElement] {
        var pid: pid_t = 0
        AXUIElementGetPid(app, &pid)
        if pid != Self.pid { XCTFail("WindowManager's bars looked for in process \(pid)") }
        switch shown.count {
        case 0: onRead?("finds no bar")
        case 1: onRead?("finds a bar")
        default: onRead?("finds \(shown.count) bars")
        }
        return shown.map(\.element)
    }

    /// The list of `bar`, by its element, and its buttons; none once it is no longer shown, as Accessibility has a bar
    /// that's gone.
    func list(in bar: AXUIElement) -> (element: AXUIElement, buttons: [AXButton])? {
        guard let place = shown.firstIndex(where: { $0.element === bar }) else {
            onRead?("reads a bar no longer shown")
            return nil
        }
        onRead?("reads bar \(place + 1)'s \(shown[place].buttons.count) buttons")
        return (shown[place].list, shown[place].buttons)
    }
}
