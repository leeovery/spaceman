//
//  BarSourceTests.swift
//  SpacemanTests
//

import ApplicationServices
import XCTest
@testable import Spaceman

/// Each host's facts, in the one value the tracker's environment carries them in, and the folders it keeps in.
final class BarSourceTests: XCTestCase {

    private var throwaway: ThrowawayDefaults!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        throwaway = ThrowawayDefaults(prefix: "BarSourceTests")
        defaults = throwaway.defaults
    }

    override func tearDown() {
        throwaway.discard()
        super.tearDown()
    }

    private var windowManager: BarSource {
        .windowManager(tunedBy: defaults) { _, _ in }
    }

    func testEachHostsSourceCarriesItsBundleIDGeometryAndMotion() {
        XCTAssertEqual(BarSource.dock().bundleID, SpacesBarHost.dock.bundleID)
        XCTAssertEqual(windowManager.bundleID, SpacesBarHost.windowManager.bundleID)
        XCTAssertTrue(BarSource.dock().geometry is DockGeometry)
        XCTAssertTrue(windowManager.geometry is WindowManagerGeometry)
        XCTAssertEqual(BarSource.dock().motion, DockMotion.motion)
        XCTAssertEqual(windowManager.motion, WindowManagerMotion.motion)
    }

    /// A host's source is the one its constructor makes.
    func testEachHostMakesItsOwnSource() {
        XCTAssertEqual(SpacesBarHost.dock.source(tunedBy: defaults).bundleID, SpacesBarHost.dock.bundleID)
        XCTAssertEqual(SpacesBarHost.windowManager.source(tunedBy: defaults).bundleID,
                       SpacesBarHost.windowManager.bundleID)
        XCTAssertTrue(SpacesBarHost.windowManager.source(tunedBy: defaults).geometry is WindowManagerGeometry)
    }

    // MARK: - Features

    func testTheDockHasEveryFeatureOn() {
        XCTAssertEqual(BarSource.dock().features, .all)
        for feature in [BarFeatures.perFrameTracking, .swipes, .clicks, .windowServerEvents, .nativeLook,
                        .thumbnailLooks] {
            XCTAssertTrue(BarSource.dock().features.contains(feature), "\(feature.rawValue) is off on the Dock")
        }
    }

    /// WindowManager is tracked every frame, listened for and swiped, as `runs/swipe1` filmed, and its names row takes
    /// the native look, as stage 0 measured it; its clicks, drags and the native look under thumbnails wait for their
    /// films.
    func testWindowManagerHasTrackingItsEventsSwipesAndNamesRowsLookOnUntilTheRestIsFilmed() {
        XCTAssertEqual(windowManager.features, [.perFrameTracking, .swipes, .windowServerEvents, .nativeLook])
    }

    /// Each host's native look: the Dock's captions found in the pixels once its bars rest 0.3s, a caption with none
    /// yet leaving its own showing; WindowManager's plates once its row rests 0.35s, on its names and its thumbnails at
    /// their full size, and none where they magnify.
    func testEachHostsSourceCarriesHowItsLabelsTakeTheNativeLook() throws {
        XCTAssertEqual(BarSource.dock().nativeLook.settle, 0.3)
        XCTAssertNil(BarSource.dock().nativeLook.plates)
        XCTAssertEqual(windowManager.nativeLook.settle, 0.35)
        let plates = try XCTUnwrap(windowManager.nativeLook.plates)
        func shape(_ bar: WindowManagerBar, desktops: Int) throws -> PlateShape? {
            plates.shape(try bar.layout(spaces: (1...desktops).map(String.init), labelsUnnamed: true,
                                        storedNames: [:], tunedBy: .standard))
        }
        XCTAssertEqual(try shape(.names(15), desktops: 15), .names)
        XCTAssertEqual(try shape(.thumbnails(15), desktops: 15), .thumbnails)
        XCTAssertNil(try shape(.thumbnails(16), desktops: 16))
    }

    /// WindowManager's names row closes for labels in the spaces' colours 20ms later than its close, ending as it does,
    /// and for plates 12ms sooner, as long; the Dock's closes alike in every look.
    func testWindowManagersKeyedCloseIsTimedForEachStyle() throws {
        let close = WindowManagerMotion.close, coloured = try XCTUnwrap(windowManager.keyedClose[.spaceColors])
        let plates = try XCTUnwrap(windowManager.keyedClose[.nativeLook])
        XCTAssertEqual(plates.delay, close.delay - 0.012, accuracy: 1e-9)
        XCTAssertEqual(plates.duration, close.duration, accuracy: 1e-9)
        XCTAssertEqual(plates.curve, close.curve)
        XCTAssertEqual(coloured.delay, close.delay + 0.02, accuracy: 1e-9)
        XCTAssertEqual(coloured.end(from: 0), close.end(from: 0), accuracy: 1e-9)
        XCTAssertEqual(coloured.curve, close.curve)
        XCTAssertEqual(windowManager.motion.close?.timing, close)
        XCTAssertTrue(BarSource.dock().keyedClose.isEmpty)
    }

    /// The swipe tracker's tap listens for swipes, clicks or both.
    func testTheTrackpadIsListenedToForSwipesOrClicks() {
        XCTAssertTrue(BarFeatures.swipes.listensToTheTrackpad)
        XCTAssertTrue(BarFeatures.clicks.listensToTheTrackpad)
        XCTAssertFalse(BarFeatures.all.subtracting([.swipes, .clicks]).listensToTheTrackpad)
    }

    /// Every feature follows the bar every frame: a host with any on has per-frame tracking on.
    func testNoHostHasAFeatureOnWithoutPerFrameTracking() {
        for source in [BarSource.dock(), windowManager] where !source.features.isEmpty {
            XCTAssertTrue(source.features.contains(.perFrameTracking), "\(source.bundleID) has features without it")
        }
    }

    // MARK: - Mission Control's events

    /// The Dock announces Mission Control's start and its end, every open among them, and answers an open only once
    /// its bar is in; WindowManager one event for both, filmed for some opens only, its bar reported within 30ms of
    /// it.
    func testEachHostsSourceCarriesTheEventsItsMissionControlIsAnnouncedBy() {
        XCTAssertEqual(BarSource.dock().events.types, [1327, 1328])
        XCTAssertTrue(BarSource.dock().events.announcesEveryOpen)
        XCTAssertFalse(BarSource.dock().events.announcesBothAlike)
        XCTAssertNil(BarSource.dock().events.barReportedWithin)
        XCTAssertEqual(windowManager.events.types, [1508])
        XCTAssertFalse(windowManager.events.announcesEveryOpen)
        XCTAssertTrue(windowManager.events.announcesBothAlike)
        XCTAssertEqual(windowManager.events.barReportedWithin, 0.03)
    }

    /// The Dock's events say what they announce whether Mission Control shows or not.
    func testAStartAndAnEndAreAnnouncedByTheirOwnEvents() {
        let dock = MissionControlEvents.dock
        for showing in [false, true] {
            XCTAssertEqual(dock.announced(by: 1327, showing: showing), .began)
            XCTAssertEqual(dock.announced(by: 1328, showing: showing), .ended)
            XCTAssertNil(dock.announced(by: 1508, showing: showing))
        }
    }

    /// WindowManager's one event announces Mission Control opening while it doesn't show, and closing while it does.
    func testOneEventForBothIsToldApartByWhetherMissionControlShows() {
        let windowManager = MissionControlEvents.windowManager
        XCTAssertEqual(windowManager.announced(by: 1508, showing: false), .began)
        XCTAssertEqual(windowManager.announced(by: 1508, showing: true), .ended)
        XCTAssertNil(windowManager.announced(by: 1327, showing: false))
        XCTAssertNil(windowManager.announced(by: 1328, showing: true))
    }

    // MARK: - Reader

    /// Each host's reader measures its bars afresh twice a second while they rest, as the Dock's always has.
    func testEachHostsReaderMeasuresTheBarsAfreshTwiceASecond() {
        XCTAssertEqual(BarSource.dock().measureInterval, 0.5)
        XCTAssertEqual(windowManager.measureInterval, 0.5)
    }

    /// Each host's source looks for Mission Control through the one Accessibility it was made with, as the reader
    /// reads the bars through it.
    func testEachHostsSourceLooksForMissionControlThroughItsOwnAccessibility() {
        let app = FakeSystem.element(4343)
        let makers: [(AXClient) -> BarSource] = [
            { BarSource.dock(through: $0) }, { BarSource.windowManager(tunedBy: self.defaults, through: $0) },
        ]
        for make in makers {
            let ax = NotingAccessibility()
            let source = make(ax)
            _ = source.showsMissionControl(in: app)
            XCTAssertEqual(ax.childrenAsked.map { $0 === app }, [true], source.bundleID)
        }
    }

    /// Each host's source makes the one reader, which reads its bars as the source has them.
    func testEachHostsSourceMakesTheSpacesBarReader() throws {
        for source in [BarSource.dock(), windowManager] {
            let make = try XCTUnwrap(source.makeReader, source.bundleID)
            XCTAssertTrue(make(FakeSystem(defaults: defaults).environment()) is SpacesBarReader, source.bundleID)
        }
    }

    /// The Dock's frames are rects already; WindowManager's are turned from centres, and moved at 15.
    func testEachHostsSourceNormalisesItsFramesAsItsAccessibilityGivesThem() {
        let raw = CGRect(x: 144, y: 77.5, width: 160.27, height: 108.81)
        let bar = CGRect(x: 0, y: 0, width: 2560, height: 146)
        XCTAssertEqual(BarSource.dock().normaliser.rects(of: [raw], on: bar), [raw])
        XCTAssertEqual(windowManager.normaliser.rects(of: [raw], on: bar),
                       RowNormaliser.windowManager.rects(of: [raw], on: bar))
        XCTAssertNotEqual(windowManager.normaliser.rects(of: [raw], on: bar), [raw])
    }

    /// Tracking never begins without a reader, so a host with per-frame tracking on and no reader would never track.
    func testEveryHostThatTracksPerFrameHasAReader() {
        for source in [BarSource.dock(), windowManager] where source.features.contains(.perFrameTracking) {
            XCTAssertNotNil(source.makeReader, "\(source.bundleID) tracks every frame with no reader")
        }
    }

    // MARK: - Magnification

    /// Both hosts learn which bars magnify, telling bars of thumbnails by the very geometry handed over.
    func testEachHostsMagnificationIsLearnedByTheGeometryHandedIt() {
        let geometry = SpyGeometry()
        for source in [BarSource.dock(), windowManager] {
            let policy = source.makeMagnification(geometry) as? BarMagnification
            XCTAssertIdentical(policy?.geometry as? SpyGeometry, geometry, source.bundleID)
        }
    }

    // MARK: - What is kept

    /// Each host's source files what it keeps in the host's folders: the Dock in those every run filed it in before
    /// the host was known, so 26 reads back what it kept; WindowManager apart, never in or under the Dock's, so 27
    /// never reads it.
    func testTheDockFilesWhatItKeepsAsBeforeAndWindowManagerApart() {
        let dock = BarSource.dock().keptFolders
        XCTAssertEqual(dock, .dock)
        XCTAssertEqual(dock, KeptFolders(strips: "CaptionStrips", looks: "CaptionLooks", magnification: "Bars"))
        let windowManager = self.windowManager.keptFolders
        XCTAssertEqual(windowManager, .windowManager)
        let docks = [dock.strips, dock.looks, dock.magnification]
        for folder in [windowManager.strips, windowManager.looks, windowManager.magnification] {
            XCTAssertFalse(docks.contains { folder == $0 || folder.hasPrefix($0 + "/") }, folder)
        }
        XCTAssertEqual(Set([windowManager.strips, windowManager.looks, windowManager.magnification]).count, 3)
    }

    /// Everything a store read back, by kind.
    private struct Read {
        var strips: [String: CaptionStrip] = [:]
        var magnification: [String: BarMagnification.Learned] = [:]
        var looks: [String: CaptionLooks.ScreenLooks] = [:]
    }

    /// What `store` reads back of each kind, once its reads have landed on the main thread.
    private func read(_ store: KeptStore) -> Read {
        var read = Read()
        let strips = expectation(description: "strips"), magnification = expectation(description: "magnification"),
            looks = expectation(description: "looks")
        store.loadStrips {
            read.strips = $0
            strips.fulfill()
        }
        store.loadMagnification {
            read.magnification = $0
            magnification.fulfill()
        }
        store.loadLooks {
            read.looks = $0
            looks.fulfill()
        }
        wait(for: [strips, magnification, looks], timeout: 5)
        return read
    }

    /// The live store keeps each kind in its own folder of those it was handed, and reads each back from there alone.
    func testTheLiveStoreKeepsEachKindInItsOwnFolder() throws {
        let root = "BarSourceTests-\(UUID().uuidString)"
        let caches = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent(Constants.AppInfo.bundleId, isDirectory: true)
            .appendingPathComponent(root, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: caches) }
        let folders = { (name: String) in
            KeptFolders(
                strips: "\(root)/\(name)/strips", looks: "\(root)/\(name)/looks", magnification: "\(root)/\(name)/bars")
        }
        let strip = try XCTUnwrap(FakeCaptures.strip(background: "hills"))
        let looks = CaptionLooks.ScreenLooks(background: "hills", entries: [
            CaptionLooks.ScreenLooks.Entry(exact: "101", name: "Mail|40", look: try XCTUnwrap(FakeCaptures.look())),
        ])
        let learned: [String: BarMagnification.Learned] = ["DISPLAY|2560|16": .magnifies]
        let one = KeptStore.live(in: folders("one"))
        one.saveStrip(strip, "STRIP")
        one.saveMagnification(learned)
        one.saveLooks(looks, "LOOKS")

        let kept = read(one)
        XCTAssertEqual(Array(kept.strips.keys), ["STRIP"])
        XCTAssertEqual(kept.magnification, learned)
        XCTAssertEqual(Array(kept.looks.keys), ["LOOKS"])
        let other = read(KeptStore.live(in: folders("two")))
        XCTAssertTrue(other.strips.isEmpty && other.magnification.isEmpty && other.looks.isEmpty)
        for (folder, file) in [("strips", "STRIP"), ("bars", "magnification"), ("looks", "LOOKS")] {
            for place in ["strips", "bars", "looks"] {
                let path = caches.appendingPathComponent("one/\(place)/\(file).plist").path
                XCTAssertEqual(FileManager.default.fileExists(atPath: path), place == folder, "\(file) in \(place)")
            }
        }
    }

    // MARK: - Where the app asks

    /// Only the hosts' bar sources make a reader or a magnification policy: nowhere else in the app is the Dock's
    /// reader or the learned policy made, so the tracker reads and learns through those its bar source makes.
    func testNothingInTheAppButTheBarSourceMakesAReaderOrAMagnificationPolicy() throws {
        XCTAssertEqual(try AppSources.lines(
            matching: [#"\bSpacesBarReader\("#, #"\bBarMagnification\("#],
            outside: ["BarSource.swift", "SpacesBarReader.swift", "BarMagnification.swift"]), [])
    }

    /// This Mac's host is read where the live environment is made, and nowhere else: whatever else needs a host's
    /// fact asks an environment, which a test may change.
    func testNothingInTheAppButTheLiveEnvironmentReadsThisMacsHost() throws {
        XCTAssertEqual(try AppSources.lines(
            matching: [#"SpacesBarHost\.current\b"#, #"SpacesBarHost\s*=\s*\.current\b"#],
            outside: ["SpacesBarHost.swift", "TrackerEnvironment.swift"]), [])
    }

    /// No other code asks `contains(.nativeLook)` directly: the environment's gate decides it, for the labels' style
    /// and the Screen Recording they ask for. What is read back by feature is R50's.
    func testNothingInTheAppButTheEnvironmentAsksWhetherTheNativeLookIsOn() throws {
        XCTAssertEqual(try AppSources.lines(
            matching: [#"contains\(\.nativeLook\)"#], outside: ["TrackerEnvironment.swift"]), [])
    }

    /// What earlier runs kept is read and written through the environment's store alone: only its live
    /// implementation calls the stores on disk.
    func testNothingInTheAppButTheLiveKeptStoreLoadsOrSavesWhatWasKept() throws {
        XCTAssertEqual(try AppSources.lines(
            matching: [#"\b(CaptionStripStore|CaptionLookStore|BarMagnificationStore)\.(load|save)\b"#],
            outside: ["KeptStore.swift"]), [])
    }

    /// The system's Accessibility is made for the bars only as the hosts' sources are, and by the debug recording's
    /// probes of both hosts' buttons: the poll, its drawing at rest and the reader read through their source's.
    func testNothingInTheAppButTheBarSourceAndTheDebugProbesMakeTheSystemsAccessibility() throws {
        XCTAssertEqual(try AppSources.lines(
            matching: [#"\bAX\(\)"#],
            outside: ["BarSource.swift", "SpacesBarProbe.swift"]), [])
    }
}

/// Accessibility that answers nothing, noting each element whose children are asked for, in turn.
private final class NotingAccessibility: AXClient {
    private(set) var childrenAsked: [AXUIElement] = []

    func element(ofProcess pid: pid_t) -> AXUIElement { FakeSystem.element(pid) }
    func children(of element: AXUIElement) -> [AXUIElement] {
        childrenAsked.append(element)
        return []
    }
    func title(of element: AXUIElement) -> String? { nil }
    func identifier(of element: AXUIElement) -> String? { nil }
    func childCount(of element: AXUIElement) -> Int? { nil }
    func selectedChild(of list: AXUIElement) -> AXUIElement? { nil }
    func position(of element: AXUIElement) -> CGPoint? { nil }
    func frame(of element: AXUIElement) -> CGRect? { nil }
    func frames(of elements: [AXUIElement]) -> [CGRect]? { nil }
}
