//
//  AXApps.swift
//  Spaceman
//
//  Running apps' Accessibility elements, each answering within a messaging timeout, and the tracker's cache of
//  them by bundle ID.
//

import AppKit
import ApplicationServices

/// The running apps' processes and Accessibility elements, by bundle ID: each found once and kept until its process
/// ends or the cache is cleared.
struct AXApps {

    typealias App = (pid: pid_t, element: AXUIElement)

    /// Timeout for AX calls, so a busy or hung process cannot stall Spaceman for long.
    static let axMessagingTimeout: Float = 0.1

    private let find: (String) -> App?
    private var apps: [String: App] = [:]

    /// A cache of the apps `find` finds by bundle ID.
    init(finding find: @escaping (String) -> App?) {
        self.find = find
    }

    /// The running app's element, found once and then kept.
    mutating func appElement(_ bundleID: String) -> AXUIElement? {
        if let cached = apps[bundleID] { return cached.element }
        let app = find(bundleID)
        apps[bundleID] = app
        return app?.element
    }

    /// The running app's process, kept as `appElement` keeps its element.
    mutating func pid(of bundleID: String) -> pid_t? {
        appElement(bundleID).flatMap { _ in apps[bundleID]?.pid }
    }

    /// The app's process as kept, finding nothing; nil while it isn't.
    func keptPID(of bundleID: String) -> pid_t? {
        apps[bundleID]?.pid
    }

    /// Forgets the app whose process `pid` has ended.
    mutating func appTerminated(_ pid: pid_t) {
        apps = apps.filter { $0.value.pid != pid }
    }

    /// Forgets every app.
    mutating func removeAll() {
        apps = [:]
    }

    /// The running app's process, and its element, answering within `axMessagingTimeout`.
    static func findRunningApp(_ bundleID: String) -> App? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            return nil
        }
        return (app.processIdentifier, element(ofProcess: app.processIdentifier))
    }

    /// The element of the app whose process is `pid`, answering within `axMessagingTimeout`.
    static func element(ofProcess pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, axMessagingTimeout)
        return element
    }
}
