//
//  MissionControlLabelStyleTests.swift
//  SpacemanTests
//
//  Tests which style the Mission Control labels are drawn in, as Screen Recording grants it, when they lack it,
//  and the one-time start of the style from the hidden default it replaced. Whether the host allows the native look
//  is the environment's, which `MissionControlTrackerTests` covers.
//

import XCTest
@testable import Spaceman

final class MissionControlLabelStyleTests: XCTestCase {

    /// A fixed name: the preferences daemon leaves an empty plist behind for every domain a test writes.
    private let suite = "MissionControlLabelStyleTests"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        defaults = nil
        super.tearDown()
    }

    // MARK: - Granted style

    private func granted(_ chosen: MissionControlLabelStyle, granted: Bool) -> MissionControlLabelStyle {
        MissionControlLabelStyle.granted(chosen, screenRecordingGranted: granted)
    }

    func testNativeLookWithScreenRecordingIsDrawnNative() {
        XCTAssertEqual(granted(.nativeLook, granted: true), .nativeLook)
    }

    func testNativeLookWithoutScreenRecordingIsDrawnInSpaceColors() {
        XCTAssertEqual(granted(.nativeLook, granted: false), .spaceColors)
    }

    func testSpaceColorsAreDrawnInSpaceColorsWhateverTheGrant() {
        for screenRecording in [true, false] {
            XCTAssertEqual(granted(.spaceColors, granted: screenRecording), .spaceColors)
        }
    }

    func testTheGrantedStyleReadsTheStoredStyle() {
        defaults.set(MissionControlLabelStyle.spaceColors.rawValue, forKey: MissionControlLabelStyle.defaultsKey)
        XCTAssertEqual(MissionControlLabelStyle.grantedNow(in: defaults, screenRecordingGranted: true), .spaceColors)
        defaults.set(MissionControlLabelStyle.nativeLook.rawValue, forKey: MissionControlLabelStyle.defaultsKey)
        XCTAssertEqual(MissionControlLabelStyle.grantedNow(in: defaults, screenRecordingGranted: true), .nativeLook)
    }

    // MARK: - Lacking Screen Recording

    private func lacksScreenRecording(
        namesShown: Bool = true, chosen: MissionControlLabelStyle, granted: Bool
    ) -> Bool {
        MissionControlLabelStyle.lacksScreenRecording(
            namesShown: namesShown, chosen: chosen, screenRecordingGranted: granted)
    }

    private func lacksScreenRecordingNow() -> Bool {
        MissionControlLabelStyle.lacksScreenRecordingNow(in: defaults, screenRecordingGranted: false)
    }

    func testLackingScreenRecordingNowReadsTheNamesShownAndStyleSettings() {
        XCTAssertFalse(lacksScreenRecordingNow(), "names are off until turned on")
        defaults.set(true, forKey: MissionControlLabelStyle.namesShownKey)
        XCTAssertTrue(lacksScreenRecordingNow(), "the style defaults to the native look")
        defaults.set(MissionControlLabelStyle.spaceColors.rawValue, forKey: MissionControlLabelStyle.defaultsKey)
        XCTAssertFalse(lacksScreenRecordingNow())
    }

    func testOnlyTheNativeLookWithoutScreenRecordingLacksIt() {
        XCTAssertTrue(lacksScreenRecording(chosen: .nativeLook, granted: false))
        XCTAssertFalse(lacksScreenRecording(chosen: .nativeLook, granted: true))
        XCTAssertFalse(lacksScreenRecording(chosen: .spaceColors, granted: false))
        XCTAssertFalse(lacksScreenRecording(chosen: .spaceColors, granted: true))
    }

    func testLabelsTurnedOffNeverLackScreenRecording() {
        for chosen in MissionControlLabelStyle.allCases {
            for granted in [true, false] {
                XCTAssertFalse(lacksScreenRecording(namesShown: false, chosen: chosen, granted: granted))
            }
        }
    }

    // MARK: - Chosen style

    func testChosenStyleDefaultsToNativeLook() {
        XCTAssertEqual(MissionControlLabelStyle.chosen(in: defaults), .nativeLook)
    }

    func testChosenStyleReadsTheStoredStyle() {
        defaults.set(MissionControlLabelStyle.spaceColors.rawValue, forKey: MissionControlLabelStyle.defaultsKey)
        XCTAssertEqual(MissionControlLabelStyle.chosen(in: defaults), .spaceColors)
    }

    func testUnknownStoredStyleReadsAsNativeLook() {
        defaults.set("plaid", forKey: MissionControlLabelStyle.defaultsKey)
        XCTAssertEqual(MissionControlLabelStyle.chosen(in: defaults), .nativeLook)
    }

    // MARK: - Migration

    func testNativeLookTurnedOffStartsAsSpaceColors() {
        defaults.set(false, forKey: MissionControlLabelStyle.legacyNativeLookKey)
        MissionControlLabelStyle.migrate(defaults)
        XCTAssertEqual(MissionControlLabelStyle.chosen(in: defaults), .spaceColors)
    }

    func testNativeLookTurnedOnStartsAsNativeLook() {
        defaults.set(true, forKey: MissionControlLabelStyle.legacyNativeLookKey)
        MissionControlLabelStyle.migrate(defaults)
        XCTAssertEqual(defaults.string(forKey: MissionControlLabelStyle.defaultsKey), "nativeLook")
    }

    func testNativeLookNeverSetStartsAsNativeLook() {
        MissionControlLabelStyle.migrate(defaults)
        XCTAssertEqual(defaults.string(forKey: MissionControlLabelStyle.defaultsKey), "nativeLook")
    }

    func testMigrationDropsTheOldKeys() {
        defaults.set(false, forKey: MissionControlLabelStyle.legacyNativeLookKey)
        defaults.set(true, forKey: MissionControlLabelStyle.legacyColoredKey)
        MissionControlLabelStyle.migrate(defaults)
        XCTAssertNil(defaults.object(forKey: MissionControlLabelStyle.legacyNativeLookKey))
        XCTAssertNil(defaults.object(forKey: MissionControlLabelStyle.legacyColoredKey))
    }

    func testMigrationRunsOnce() {
        defaults.set(MissionControlLabelStyle.nativeLook.rawValue, forKey: MissionControlLabelStyle.defaultsKey)
        defaults.set(false, forKey: MissionControlLabelStyle.legacyNativeLookKey)
        MissionControlLabelStyle.migrate(defaults)
        XCTAssertEqual(MissionControlLabelStyle.chosen(in: defaults), .nativeLook)
    }
}
