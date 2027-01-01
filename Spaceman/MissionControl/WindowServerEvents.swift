//
//  WindowServerEvents.swift
//  Spaceman
//
//  Listens for the window server's private notifications, which it posts to every app with a
//  connection to it, with no polling. Registered through SkyLight's SLSRegisterNotifyProc, looked up
//  at run time; SIP can stay on. They reach the app through its event loop.
//
//  Mission Control opening or closing posts 1508, once, with no payload: filmed by `open -a` and by Ctrl+Up, on Ctrl+Up
//  39ms after the key, within 5ms of WindowManager's Accessibility first reporting the bar; on a close, 2ms and 434ms
//  after it reported the bar closed. A trackpad swipe sends it 30-35ms after it begins, opening or closing, and a
//  closing one again 13ms after its lift (`runs/swipe1`).
//

import Foundation
import os

enum WindowServerEvents {

    /// Mission Control opening and closing alike.
    static let missionControlOpenedOrClosed: Int32 = 1508

    /// Called on the main thread with the event's type, the system uptime it arrived at and its
    /// payload's bytes.
    typealias Handler = (_ type: Int32, _ time: TimeInterval, _ payload: [UInt8]) -> Void

    private typealias NotifyProc = @convention(c) (Int32, UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?)
        -> Void
    private typealias RegisterNotifyProc = @convention(c) (NotifyProc, Int32, UnsafeMutableRawPointer?) -> Int32

    private static let log = Logger(subsystem: Constants.AppInfo.bundleId, category: "windowServerEvents")
    private static var handlers: [Int32: Handler] = [:]

    /// Calls `handler` for each of `types` posted, from now on. Main thread only; a type is registered once, later
    /// calls replace its handler.
    static func observe(_ types: [Int32], handler: @escaping Handler) {
        guard let register = registerFunction() else {
            log.log("No SLSRegisterNotifyProc: Mission Control's start can't be seen")
            return
        }
        for type in types {
            let isNew = handlers[type] == nil
            handlers[type] = handler
            guard isNew else { continue }
            if register(notify, type, nil) != 0 { log.log("Window server refused event \(type)") }
        }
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
