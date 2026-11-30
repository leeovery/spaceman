//
//  ThrowawayDefaults.swift
//  SpacemanTests
//
//  A `UserDefaults` suite of a test's own, kept in the temporary folder and deleted when the test is done with it.
//

import Foundation

/// A suite of a test's own, under a name no other test shares, so it starts empty.
///
/// The suite's name is a path in the temporary folder, so its plist lands there and not in `~/Library/Preferences`.
/// A suite named in the usual way leaves its plist in the preferences folder however it is cleared: the preferences
/// daemon writes it again, some while after the file is deleted and again when the test host exits, so every run left
/// one more file there for each suite. `discard()` deletes the file; a rewrite that follows it does no harm in the
/// temporary folder.
struct ThrowawayDefaults {

    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SpacemanTests-defaults")

    let suiteName: String
    let defaults: UserDefaults

    init(prefix: String) {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        suiteName = Self.folder.appendingPathComponent("\(prefix).\(UUID().uuidString)").path
        defaults = UserDefaults(suiteName: suiteName)!
    }

    func discard() {
        try? FileManager.default.removeItem(at: plistURL)
    }

    var plistExists: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    private var plistURL: URL {
        URL(fileURLWithPath: suiteName + ".plist")
    }
}
