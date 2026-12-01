//
//  ThrowawayDefaultsTests.swift
//  SpacemanTests
//
//  Tests that a throwaway suite keeps out of the preferences folder and leaves no plist behind once discarded.
//

import XCTest
@testable import Spaceman

final class ThrowawayDefaultsTests: XCTestCase {

    private let preferences = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Preferences")

    func testDiscardingASuiteDeletesItsPlist() {
        let suite = ThrowawayDefaults(prefix: "ThrowawayDefaultsTests")
        suite.defaults.set("value", forKey: "key")
        CFPreferencesAppSynchronize(suite.suiteName as CFString)
        XCTAssertTrue(suite.plistExists, "the write reached disk, so the test can fail")
        suite.discard()
        XCTAssertFalse(suite.plistExists)
    }

    func testASuiteWritesNoPlistToThePreferencesFolder() {
        let suite = ThrowawayDefaults(prefix: "ThrowawayDefaultsTests")
        addTeardownBlock { suite.discard() }
        suite.defaults.set("value", forKey: "key")
        CFPreferencesAppSynchronize(suite.suiteName as CFString)
        let name = URL(fileURLWithPath: suite.suiteName).lastPathComponent
        let inPreferences = preferences.appendingPathComponent("\(name).plist").path
        XCTAssertFalse(FileManager.default.fileExists(atPath: inPreferences))
    }

    func testTwoSuitesOfOnePrefixAreNotTheSame() {
        let first = ThrowawayDefaults(prefix: "ThrowawayDefaultsTests")
        let second = ThrowawayDefaults(prefix: "ThrowawayDefaultsTests")
        addTeardownBlock {
            first.discard()
            second.discard()
        }
        first.defaults.set(1, forKey: "key")
        XCTAssertNil(second.defaults.object(forKey: "key"))
    }
}
