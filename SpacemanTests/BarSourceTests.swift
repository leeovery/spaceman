//
//  BarSourceTests.swift
//  SpacemanTests
//

import ApplicationServices
import XCTest
@testable import Spaceman

/// WindowManager's facts, in the one value the tracker's environment carries them in, and the folders it keeps in.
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
        .fake(tunedBy: defaults)
    }

    func testTheSourceCarriesWindowManagersBundleIDMotionAndSwipe() {
        XCTAssertEqual(windowManager.bundleID, "com.apple.WindowManager")
        XCTAssertEqual(windowManager.motion, WindowManagerMotion.motion)
        XCTAssertEqual(windowManager.swipe, WindowManagerMotion.swipe)
    }

    /// The native look: plates once a row rests 0.35s, on the names and the thumbnails at their full size, and none
    /// where they magnify.
    func testTheSourceCarriesHowTheLabelsTakeTheNativeLook() throws {
        XCTAssertEqual(windowManager.nativeLook.settle, 0.35)
        func shape(_ bar: WindowManagerBar, desktops: Int) throws -> PlateShape? {
            windowManager.nativeLook.shape(try bar.layout(
                spaces: (1...desktops).map(String.init), labelsUnnamed: true, storedNames: [:]))
        }
        XCTAssertEqual(try shape(.names(15), desktops: 15), .names)
        XCTAssertEqual(try shape(.thumbnails(15), desktops: 15), .thumbnails)
        XCTAssertNil(try shape(.thumbnails(16), desktops: 16))
    }

    /// WindowManager's names row closes for labels in the spaces' colours 20ms later than its close, ending as it does,
    /// and for plates 12ms sooner, as long.
    func testWindowManagersKeyedCloseIsTimedForEachStyle() throws {
        let close = WindowManagerMotion.close, coloured = try XCTUnwrap(windowManager.keyedClose[.spaceColors])
        let plates = try XCTUnwrap(windowManager.keyedClose[.nativeLook])
        XCTAssertEqual(plates.delay, close.delay - 0.012, accuracy: 1e-9)
        XCTAssertEqual(plates.duration, close.duration, accuracy: 1e-9)
        XCTAssertEqual(plates.curve, close.curve)
        XCTAssertEqual(coloured.delay, close.delay + 0.02, accuracy: 1e-9)
        XCTAssertEqual(coloured.end(from: 0), close.end(from: 0), accuracy: 1e-9)
        XCTAssertEqual(coloured.curve, close.curve)
        XCTAssertEqual(windowManager.motion.close.timing, close)
    }

    // MARK: - Reader

    /// The reader measures the bars afresh twice a second while they rest.
    func testTheReaderMeasuresTheBarsAfreshTwiceASecond() {
        XCTAssertEqual(windowManager.measureInterval, 0.5)
    }

    /// The source looks for Mission Control through the one Accessibility it was made with, as the reader reads the
    /// bars through it.
    func testTheSourceLooksForMissionControlThroughItsOwnAccessibility() {
        let app = FakeSystem.element(4343), ax = NotingAccessibility()
        _ = BarSource.windowManager(tunedBy: defaults, through: ax).showsMissionControl(in: app)
        XCTAssertEqual(ax.childrenAsked.map { $0 === app }, [true])
    }

    /// WindowManager's frames are turned from centres, and moved at 15.
    func testTheSourceNormalisesItsFramesAsAccessibilityGivesThem() {
        let raw = CGRect(x: 144, y: 77.5, width: 160.27, height: 108.81)
        let bar = CGRect(x: 0, y: 0, width: 2560, height: 146)
        XCTAssertEqual(windowManager.normaliser.rects(of: [raw], on: bar),
                       RowNormaliser.windowManager.rects(of: [raw], on: bar))
        XCTAssertNotEqual(windowManager.normaliser.rects(of: [raw], on: bar), [raw])
    }

    // MARK: - What is kept

    /// The folders are those every run on macOS 27 has kept in, so an update loses nothing kept, and apart from each
    /// other.
    func testWhatIsKeptIsFiledWhereEveryRunHasFiledIt() {
        XCTAssertEqual(windowManager.keptFolders,
                       KeptFolders(bands: "WindowManager/CaptionLooks", magnification: "WindowManager/Bars"))
    }

    /// Everything a store read back, by kind.
    private struct Read {
        var magnification: [String: BarMagnification.Learned] = [:]
        var bands: [String: PlateLooks.ScreenBands] = [:]
    }

    /// What `store` reads back of each kind, once its reads have landed on the main thread.
    private func read(_ store: KeptStore) -> Read {
        var read = Read()
        let magnification = expectation(description: "magnification"), bands = expectation(description: "bands")
        store.loadMagnification {
            read.magnification = $0
            magnification.fulfill()
        }
        store.loadBands {
            read.bands = $0
            bands.fulfill()
        }
        wait(for: [magnification, bands], timeout: 5)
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
            KeptFolders(bands: "\(root)/\(name)/bands", magnification: "\(root)/\(name)/bars")
        }
        let row = CaptionRow(shape: .names, screen: FakeSystem.screen.frame, centre: 20.5, baseline: 26, places: [])
        let bands: PlateLooks.ScreenBands = [
            40: [PlateLooks.Kept(background: "hills", band: FakeCaptures.band(of: row))],
        ]
        let learned: [String: BarMagnification.Learned] = ["DISPLAY|2560|16": .magnifies]
        let one = KeptStore.live(in: folders("one"))
        one.saveMagnification(learned)
        one.saveBands(bands, "BANDS")

        let kept = read(one)
        XCTAssertEqual(kept.magnification, learned)
        XCTAssertEqual(Array(kept.bands.keys), ["BANDS"])
        let other = read(KeptStore.live(in: folders("two")))
        XCTAssertTrue(other.magnification.isEmpty && other.bands.isEmpty)
        for (folder, file) in [("bars", "magnification"), ("bands", "BANDS")] {
            for place in ["bars", "bands"] {
                let path = caches.appendingPathComponent("one/\(place)/\(file).plist").path
                XCTAssertEqual(FileManager.default.fileExists(atPath: path), place == folder, "\(file) in \(place)")
            }
        }
    }

    // MARK: - Where the app asks

    /// Only the tracker makes a reader or learns which bars magnify: both in `MissionControlLabels`, from its
    /// environment, which a test may change.
    func testNothingInTheAppButTheTrackerMakesAReaderOrLearnsWhichBarsMagnify() throws {
        XCTAssertEqual(try AppSources.lines(
            matching: [#"\bSpacesBarReader\("#, #"\bBarMagnification\("#],
            outside: ["MissionControlLabels.swift"]), [])
    }

    /// WindowManager's facts are made where the live environment is, and nowhere else: whatever else needs one asks an
    /// environment, which a test may change.
    func testNothingInTheAppButTheLiveEnvironmentMakesTheBarSource() throws {
        XCTAssertEqual(try AppSources.lines(
            matching: [#"\bBarSource\.windowManager\("#], outside: ["TrackerEnvironment.swift"]), [])
    }

    /// What earlier runs kept is read and written through the environment's store alone: only its live
    /// implementation calls the stores on disk.
    func testNothingInTheAppButTheLiveKeptStoreLoadsOrSavesWhatWasKept() throws {
        XCTAssertEqual(try AppSources.lines(
            matching: [#"\b(CaptionBandStore|BarMagnificationStore)\.(load|save)\b"#],
            outside: ["KeptStore.swift"]), [])
    }

    /// The system's Accessibility is made for the bars only as their source is: the poll and the reader read through
    /// their source's.
    func testNothingInTheAppButTheBarSourceMakesTheSystemsAccessibility() throws {
        XCTAssertEqual(try AppSources.lines(
            matching: [#"\bAX\(\)"#],
            outside: ["BarSource.swift"]), [])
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
