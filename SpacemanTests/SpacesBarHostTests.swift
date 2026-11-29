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
        for feature in [BarFeatures.perFrameTracking, .swipes, .windowServerEvents, .nativeLook, .backgroundReads] {
            XCTAssertTrue(SpacesBarHost.dock.features.contains(feature), "\(feature.rawValue) is off on the Dock")
        }
    }

    func testWindowManagerHasNoFeatureOnUntilEachIsFilmed() {
        XCTAssertEqual(SpacesBarHost.windowManager.features, [])
    }

    func testTheNativeLookIsAvailableWhereThisMacsHostHasIt() {
        XCTAssertEqual(
            MissionControlLabelStyle.nativeLookIsAvailable, SpacesBarHost.current.features.contains(.nativeLook))
    }
}
