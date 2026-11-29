//
//  FakeWindowManager.swift
//  SpacemanTests
//
//  WindowManager of macOS 27 as a tracker test has it: its Spaces Bars as its Accessibility reports them, from
//  `tools/measure/notes/macos27-bar.md`, read through the environment with nothing sent to Accessibility.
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
    /// The names' pitch, and how far left of the screen's middle they are centred: within 0.25pt of the rows of 15 and
    /// 16 measured, 634.5 to 1922 and 586.5 to 1970.
    static let namesPitch: CGFloat = 92
    static let namesOffCentre: CGFloat = -1.75

    static func names(_ count: Int, on screen: ScreenInfo = FakeSystem.screen) -> WindowManagerBar {
        WindowManagerBar(screen: screen, count: count)
    }

    /// The bar's frame, as Accessibility gives it: its top-left corner and its size.
    var frame: CGRect {
        CGRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: Self.namesHeight)
    }

    /// Each name's button's frame, as Accessibility gives it: its origin the button's centre.
    var buttonFrames: [CGRect] {
        (0..<count).map { place in
            let fromMiddle = (CGFloat(place) - CGFloat(count - 1) / 2) * Self.namesPitch
            let centre = CGPoint(x: screen.frame.midX + Self.namesOffCentre + fromMiddle,
                                 y: screen.frame.minY + Self.nameCentreY)
            return CGRect(origin: centre, size: Self.nameSize)
        }
    }

    var titles: [String] {
        (0..<count).map { "Desktop \($0 + 1)" }
    }

    var description: String {
        let place = screen.displayID == FakeSystem.screen.displayID ? "" : " on display \(screen.displayID)"
        return "names row of \(count)" + place + " in " + TraceLog.rect(frame)
    }
}

/// WindowManager's Accessibility as the macOS 27 poll reads it, through the environment: the Spaces Bars it shows, and
/// their buttons, each an element of a process that doesn't exist, so nothing reaches Accessibility. Each read is
/// handed to `onRead`.
final class FakeWindowManager {
    static let pid: pid_t = 4343

    var onRead: ((String) -> Void)?
    private var shown: [(element: AXUIElement, buttons: [AX.Button])] = []

    /// WindowManager showing `bars` from now; each bar a new element, as when Mission Control opens again.
    func show(_ bars: [WindowManagerBar]) {
        shown = bars.map { bar in
            let buttons = zip(bar.buttonFrames, bar.titles).map { frame, title -> AX.Button in
                (FakeSystem.element(Self.pid), frame, title)
            }
            return (FakeSystem.element(Self.pid), buttons)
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

    /// The buttons of `bar`, by its element; none once it is no longer shown, as Accessibility has a bar that's gone.
    func buttons(in bar: AXUIElement) -> [AX.Button] {
        guard let place = shown.firstIndex(where: { $0.element === bar }) else {
            onRead?("reads a bar no longer shown")
            return []
        }
        onRead?("reads bar \(place + 1)'s \(shown[place].buttons.count) buttons")
        return shown[place].buttons
    }
}
