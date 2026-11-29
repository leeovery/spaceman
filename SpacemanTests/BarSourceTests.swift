//
//  BarSourceTests.swift
//  SpacemanTests
//

import XCTest
@testable import Spaceman

/// Each host's facts, in the one value the tracker's environment carries them in.
final class BarSourceTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "BarSourceTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func source(_ host: SpacesBarHost) -> BarSource {
        BarSource(host: host, tunedBy: defaults) { _, _ in }
    }

    func testEachHostsSourceCarriesItsBundleIDFeaturesGeometryAndMotion() {
        for host in [SpacesBarHost.dock, .windowManager] {
            let bar = source(host)
            XCTAssertEqual(bar.bundleID, host.bundleID)
            XCTAssertEqual(bar.features, host.features)
            XCTAssertEqual(bar.motion, host.motion)
        }
        XCTAssertTrue(source(.dock).geometry is DockGeometry)
        XCTAssertTrue(source(.windowManager).geometry is WindowManagerGeometry)
    }

    /// Each host's reader measures its bars afresh twice a second while they rest, as the Dock's always has.
    func testEachHostsReaderMeasuresTheBarsAfreshTwiceASecond() {
        XCTAssertEqual(source(.dock).measureInterval, 0.5)
        XCTAssertEqual(source(.windowManager).measureInterval, 0.5)
    }

    /// The Dock's source makes the Dock's reader; WindowManager's makes none until B1 gives it one.
    func testTheDocksSourceMakesTheDockReaderAndWindowManagersNone() throws {
        let make = try XCTUnwrap(source(.dock).makeReader)
        XCTAssertTrue(make(FakeSystem(defaults: defaults).environment()) is DockReader)
        XCTAssertNil(source(.windowManager).makeReader)
    }

    /// Both hosts learn which bars magnify, telling bars of thumbnails by the very geometry handed over.
    func testEachHostsMagnificationIsLearnedByTheGeometryHandedIt() {
        let geometry = SpyGeometry()
        for host in [SpacesBarHost.dock, .windowManager] {
            let policy = source(host).makeMagnification(geometry) as? BarMagnification
            XCTAssertIdentical(policy?.geometry as? SpyGeometry, geometry, "\(host)")
        }
    }
}
