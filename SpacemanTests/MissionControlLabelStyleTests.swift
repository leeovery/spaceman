//
//  MissionControlLabelStyleTests.swift
//  SpacemanTests
//
//  Tests which style the Mission Control labels are drawn in, as Screen Recording grants it, when they lack it, and the
//  one-time start of the style from the hidden default it replaced.
//

import XCTest
@testable import Spaceman

final class MissionControlLabelStyleTests: XCTestCase {

    private var throwaway: ThrowawayDefaults!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        throwaway = ThrowawayDefaults(prefix: "MissionControlLabelStyleTests")
        defaults = throwaway.defaults
    }

    override func tearDown() {
        throwaway.discard()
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

    private func needsScreenRecording(
        namesShown: Bool = true, chosen: MissionControlLabelStyle, granted: Bool
    ) -> Bool {
        MissionControlLabelStyle.needsScreenRecording(
            namesShown: namesShown, chosen: chosen, screenRecordingGranted: granted)
    }

    private func needsScreenRecordingNow() -> Bool {
        MissionControlLabelStyle.needsScreenRecordingNow(in: defaults, screenRecordingGranted: false)
    }

    func testLackingScreenRecordingNowReadsTheNamesShownAndStyleSettings() {
        XCTAssertFalse(needsScreenRecordingNow(), "names are off until turned on")
        defaults.set(true, forKey: MissionControlLabelStyle.namesShownKey)
        XCTAssertFalse(needsScreenRecordingNow(), "the style defaults to the spaces' colours")
        defaults.set(MissionControlLabelStyle.nativeLook.rawValue, forKey: MissionControlLabelStyle.defaultsKey)
        XCTAssertTrue(needsScreenRecordingNow())
    }

    func testOnlyTheNativeLookWithoutScreenRecordingLacksIt() {
        XCTAssertTrue(needsScreenRecording(chosen: .nativeLook, granted: false))
        XCTAssertFalse(needsScreenRecording(chosen: .nativeLook, granted: true))
        XCTAssertFalse(needsScreenRecording(chosen: .spaceColors, granted: false))
        XCTAssertFalse(needsScreenRecording(chosen: .spaceColors, granted: true))
    }

    func testLabelsTurnedOffNeverLackScreenRecording() {
        for chosen in MissionControlLabelStyle.allCases {
            for granted in [true, false] {
                XCTAssertFalse(needsScreenRecording(namesShown: false, chosen: chosen, granted: granted))
            }
        }
    }

    // MARK: - Chosen style

    /// Space colours are the default: the native look is the owner's to choose.
    func testChosenStyleDefaultsToSpaceColors() {
        XCTAssertEqual(MissionControlLabelStyle.chosen(in: defaults), .spaceColors)
    }

    func testChosenStyleReadsTheStoredStyle() {
        defaults.set(MissionControlLabelStyle.spaceColors.rawValue, forKey: MissionControlLabelStyle.defaultsKey)
        XCTAssertEqual(MissionControlLabelStyle.chosen(in: defaults), .spaceColors)
    }

    func testUnknownStoredStyleReadsAsSpaceColors() {
        defaults.set("plaid", forKey: MissionControlLabelStyle.defaultsKey)
        XCTAssertEqual(MissionControlLabelStyle.chosen(in: defaults), .spaceColors)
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

    func testNativeLookNeverSetStartsAsSpaceColors() {
        MissionControlLabelStyle.migrate(defaults)
        XCTAssertEqual(defaults.string(forKey: MissionControlLabelStyle.defaultsKey), "spaceColors")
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
