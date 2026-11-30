//
//  WindowServerEvents.swift
//  Spaceman
//
//  Listens for the window server's private notifications, which it posts to every app with a
//  connection to it, with no polling. Registered through SkyLight's SLSRegisterNotifyProc, looked up
//  at run time; SIP can stay on. They reach the app through its event loop.
//
//  Measured on macOS 26.7: "Mission Control began" arrives 12-19ms after the key that opens
//  Mission Control, and as a swipe that opens it starts, 90-300ms before the Dock answers any
//  Accessibility request. "Mission Control ended" arrives once it has finished closing. Each
//  arrives twice, a few milliseconds apart. Both also come for App Exposé.
//
//  On macOS 27 neither comes. B0's probe found 1508 instead, once, with no payload, on every open and
//  every close, by `open -a` and by Ctrl+Up: on Ctrl+Up 39ms after the key, within 5ms of
//  WindowManager's Accessibility first reporting the bar; on a close, 2ms and 434ms after it reported
//  the bar closed. A trackpad swipe sends it 30-35ms after it begins, opening or closing, and a
//  closing one again 13ms after its lift (`runs/swipe1`).
//

import Foundation
import os

enum WindowServerEvents {

    static let missionControlBegan: Int32 = 1327
    static let missionControlEnded: Int32 = 1328
    /// macOS 27's, for Mission Control opening and closing alike.
    static let missionControlOpenedOrClosed: Int32 = 1508

    /// Called on the main thread with the event's type, the system uptime it arrived at and its
    /// payload's bytes.
    typealias Handler = (_ type: Int32, _ time: TimeInterval, _ payload: [UInt8]) -> Void

    private typealias NotifyProc = @convention(c) (Int32, UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?)
        -> Void
    private typealias RegisterNotifyProc = @convention(c) (NotifyProc, Int32, UnsafeMutableRawPointer?) -> Int32

    private static let log = Logger(subsystem: Constants.AppInfo.bundleId, category: "windowServerEvents")
    private static var handlers: [Int32: Handler] = [:]

    /// Calls `handler` for each `type` posted, from now on. Returns whether the window server took
    /// every registration. Main thread only; a type is registered once, later calls replace its handler.
    @discardableResult
    static func observe(_ types: [Int32], handler: @escaping Handler) -> Bool {
        guard let register = registerFunction() else {
            log.log("No SLSRegisterNotifyProc: Mission Control's start can't be seen")
            return false
        }
        var registered = true
        for type in types {
            let isNew = handlers[type] == nil
            handlers[type] = handler
            guard isNew else { continue }
            if register(notify, type, nil) != 0 {
                log.log("Window server refused event \(type)")
                registered = false
            }
        }
        return registered
    }

    private static let notify: NotifyProc = { type, data, length, _ in
        let time = ProcessInfo.processInfo.systemUptime
        let payload = data.map { Array(UnsafeRawBufferPointer(start: $0, count: Int(min(length, 64)))) } ?? []
        if Thread.isMainThread {
            handlers[type]?(type, time, payload)
        } else {
            DispatchQueue.main.async { handlers[type]?(type, time, payload) }
        }
    }

    private static func registerFunction() -> RegisterNotifyProc? {
        // AppKit loads SkyLight; open it by path in case that changes.
        _ = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        for name in ["SLSRegisterNotifyProc", "CGSRegisterNotifyProc"] {
            if let symbol = dlsym(defaultHandle, name) {
                return unsafeBitCast(symbol, to: RegisterNotifyProc.self)
            }
        }
        return nil
    }
}

/// The window server's events that announce a host's Mission Control, as its bar source has them: its start and its
/// end, or one event for both.
struct MissionControlEvents: Equatable {

    /// What one of them announces.
    enum Announced: Equatable {
        case began
        case ended
    }

    /// The event Mission Control starting is announced by.
    var began: Int32
    /// The event its end is announced by; nil where `began`'s announces both, told apart by whether Mission Control
    /// shows as it comes.
    var ended: Int32?
    /// How long after the event announcing an open the host's Accessibility has reported the bar, where it reports it
    /// as the open starts: a reading without one taken sooner says nothing of whether Mission Control is opening.
    /// WindowManager reports its bar within about 5ms of 1508, so 30ms; nil for the Dock, which answers an open only
    /// once its bar is in.
    var barReportedWithin: TimeInterval?
    /// Whether every way of opening Mission Control is announced, so that, with per-frame tracking, the poll looking
    /// for it is only a safety net.
    var announcesEveryOpen: Bool

    /// The Dock's on macOS 26: a start and an end, the start announced for the keyboard, a hot corner and a swipe.
    static let dock = MissionControlEvents(
        began: WindowServerEvents.missionControlBegan, ended: WindowServerEvents.missionControlEnded,
        barReportedWithin: nil, announcesEveryOpen: true)
    /// WindowManager's on macOS 27: one event for both, filmed for `open -a`, Ctrl+Up and a trackpad swipe, a hot
    /// corner's unfilmed.
    static let windowManager = MissionControlEvents(
        began: WindowServerEvents.missionControlOpenedOrClosed, ended: nil, barReportedWithin: 0.03,
        announcesEveryOpen: false)

    /// Whether one event announces Mission Control's start and its end alike. WindowManager's then comes as a close
    /// starts, within 2ms of its Accessibility reporting the bar closed, where the Dock's end comes once the close is
    /// over; and an event taken for a close's, by whether Mission Control showed, may yet have been an open's.
    var announcesBothAlike: Bool {
        ended == nil
    }

    /// Every event to listen for.
    var types: [Int32] {
        [began] + (ended.map { [$0] } ?? [])
    }

    /// What the event of `type` announces, Mission Control showing as it came or not; nil for none of these.
    func announced(by type: Int32, showing: Bool) -> Announced? {
        if type == ended { return .ended }
        guard type == began else { return nil }
        return ended == nil && showing ? .ended : .began
    }
}
