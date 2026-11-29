//
//  SpacesBarHostTests.swift
//  SpacemanTests
//

import XCTest
@testable import Spaceman

/// The app drawing the Spaces Bar on each macOS, and the tracker's features it has on.
final class SpacesBarHostTests: XCTestCase {

    func testTheDockHostsTheBarUpToMacOS26AndWindowManagerFrom27() {
        XCTAssertEqual(SpacesBarHost.host(onMajorVersion: 15), .dock)
        XCTAssertEqual(SpacesBarHost.host(onMajorVersion: 26), .dock)
        XCTAssertEqual(SpacesBarHost.host(onMajorVersion: 27), .windowManager)
        XCTAssertEqual(SpacesBarHost.host(onMajorVersion: 28), .windowManager)
    }

    func testThisMacsHostIsItsMacOSs() {
        XCTAssertEqual(
            SpacesBarHost.current,
            SpacesBarHost.host(onMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion))
    }

    func testEachHostKnowsItsAppsBundleID() {
        XCTAssertEqual(SpacesBarHost.dock.bundleID, "com.apple.dock")
        XCTAssertEqual(SpacesBarHost.windowManager.bundleID, "com.apple.WindowManager")
    }

    func testTheDockHasEveryFeatureOn() {
        XCTAssertEqual(SpacesBarHost.dock.features, .all)
        for feature in [BarFeatures.perFrameTracking, .swipes, .windowServerEvents, .nativeLook] {
            XCTAssertTrue(SpacesBarHost.dock.features.contains(feature), "\(feature.rawValue) is off on the Dock")
        }
    }

    func testWindowManagerHasNoFeatureOnUntilEachIsFilmed() {
        XCTAssertEqual(SpacesBarHost.windowManager.features, [])
    }

    /// Every feature follows the bar every frame: a host with any on has per-frame tracking on.
    func testNoHostHasAFeatureOnWithoutPerFrameTracking() {
        for host in [SpacesBarHost.dock, .windowManager] where !host.features.isEmpty {
            XCTAssertTrue(host.features.contains(.perFrameTracking), "\(host) has features on without tracking")
        }
    }

    func testWindowManagerNeverSaysItShowsMissionControl() {
        XCTAssertFalse(SpacesBarHost.windowManager.showsMissionControl(in: FakeSystem.element(FakeWindowManager.pid)))
    }

    func testTheNativeLookIsAvailableUpToMacOS26AsBefore() {
        XCTAssertEqual(
            MissionControlLabelStyle.nativeLookIsAvailable,
            ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27)
    }
}
