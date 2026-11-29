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

    /// The Dock files what it keeps in the folders every run filed it in before the host was known, so 26 reads back
    /// what it kept; WindowManager files apart, never in or under the Dock's, so 27 never reads it.
    func testTheDockFilesWhatItKeepsAsBeforeAndWindowManagerApart() {
        let dock = source(.dock).keptFolders
        XCTAssertEqual(dock, KeptFolders(strips: "CaptionStrips", looks: "CaptionLooks", magnification: "Bars"))
        let windowManager = source(.windowManager).keptFolders
        let docks = [dock.strips, dock.looks, dock.magnification]
        for folder in [windowManager.strips, windowManager.looks, windowManager.magnification] {
            XCTAssertFalse(docks.contains { folder == $0 || folder.hasPrefix($0 + "/") }, folder)
        }
        XCTAssertEqual(Set([windowManager.strips, windowManager.looks, windowManager.magnification]).count, 3)
    }

    /// The live store reads back what it kept from the folders it was handed, and from no other.
    func testTheLiveStoreKeepsInTheFoldersItIsHanded() throws {
        let root = "BarSourceTests-\(UUID().uuidString)"
        let caches = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent(Constants.AppInfo.bundleId, isDirectory: true)
            .appendingPathComponent(root, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: caches) }
        let folders = { (name: String) in
            KeptFolders(
                strips: "\(root)/\(name)/strips", looks: "\(root)/\(name)/looks", magnification: "\(root)/\(name)/bars")
        }
        let learned: [String: BarMagnification.Learned] = ["DISPLAY|2560|16": .magnifies]
        KeptStore.live(in: folders("one")).saveMagnification(learned)

        let read = { (store: KeptStore) -> [String: BarMagnification.Learned] in
            let loaded = self.expectation(description: "loaded")
            var found: [String: BarMagnification.Learned] = [:]
            store.loadMagnification {
                found = $0
                loaded.fulfill()
            }
            self.wait(for: [loaded], timeout: 5)
            return found
        }
        XCTAssertEqual(read(KeptStore.live(in: folders("one"))), learned)
        XCTAssertEqual(read(KeptStore.live(in: folders("two"))), [:])
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: caches.appendingPathComponent("one/bars/magnification.plist").path))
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
