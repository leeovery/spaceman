//
//  AXAppsTests.swift
//  SpacemanTests
//
//  The tracker's cache of running apps' Accessibility elements.
//

import ApplicationServices
import XCTest
@testable import Spaceman

final class AXAppsTests: XCTestCase {

    private var found: [String] = []
    private var running: [String: pid_t] = ["dock": 10, "wm": 20]

    private func apps() -> AXApps {
        AXApps { [unowned self] bundleID in
            self.found.append(bundleID)
            return self.running[bundleID].map { ($0, AXUIElementCreateApplication($0)) }
        }
    }

    func testARunningAppIsFoundOnceAndThenKept() {
        var apps = apps()
        XCTAssertNotNil(apps.appElement("dock"))
        XCTAssertEqual(apps.pid(of: "dock"), 10)
        XCTAssertEqual(found, ["dock"])
    }

    func testAnAppNotRunningIsLookedForAgain() {
        var apps = apps()
        XCTAssertNil(apps.appElement("finder"))
        XCTAssertNil(apps.pid(of: "finder"))
        XCTAssertEqual(found, ["finder", "finder"])
    }

    func testTheKeptPIDFindsNothing() {
        var apps = apps()
        XCTAssertNil(apps.keptPID(of: "dock"))
        _ = apps.appElement("dock")
        XCTAssertEqual(apps.keptPID(of: "dock"), 10)
        XCTAssertEqual(found, ["dock"])
    }

    func testAnEndedProcessForgetsOnlyItsApp() {
        var apps = apps()
        _ = apps.appElement("dock")
        _ = apps.appElement("wm")
        apps.appTerminated(10)
        XCTAssertNil(apps.keptPID(of: "dock"))
        XCTAssertEqual(apps.keptPID(of: "wm"), 20)
    }

    func testRemovingAllForgetsEveryApp() {
        var apps = apps()
        _ = apps.appElement("dock")
        _ = apps.appElement("wm")
        apps.removeAll()
        XCTAssertNil(apps.keptPID(of: "dock"))
        XCTAssertNil(apps.keptPID(of: "wm"))
    }
}
