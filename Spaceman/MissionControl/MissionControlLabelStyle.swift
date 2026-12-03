//
//  MissionControlLabelStyle.swift
//  Spaceman
//
//  How the Mission Control name labels are drawn: matching the native captions, from captures of the
//  screen, or as boxes in the spaces' colours.
//

import CoreGraphics
import Foundation

enum MissionControlLabelStyle: String, CaseIterable {
    case nativeLook
    case spaceColors

    static let defaultsKey = "missionControlLabelStyle"
    /// The hidden on/off default the style replaced, read once by `migrate(_:)`.
    static let legacyNativeLookKey = "missionControlLabelsNativeLook"
    /// The "Use color" toggle the style replaced, dropped by `migrate(_:)`.
    static let legacyColoredKey = "areMissionControlLabelsColored"
    /// Whether the labels are shown at all.
    static let namesShownKey = "showMissionControlLabels"

    /// Whether spaces never named get a label too: in the spaces' colours every space has one, while the
    /// native look leaves an unnamed space its native caption, which already looks right.
    var labelsUnnamed: Bool { self == .spaceColors }

    /// The style picked in Preferences: the spaces' colours until another is.
    static func chosen(in defaults: UserDefaults = .standard) -> MissionControlLabelStyle {
        defaults.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .spaceColors
    }

    /// The style `chosen`, as Screen Recording grants it: the native look only once it is granted, which macOS only
    /// reports to a relaunched app; otherwise the spaces' colours. Whatever the host allows, which
    /// `TrackerEnvironment.allowsNativeLook` decides.
    static func granted(_ chosen: MissionControlLabelStyle, screenRecordingGranted: Bool) -> MissionControlLabelStyle {
        chosen == .nativeLook && screenRecordingGranted ? .nativeLook : .spaceColors
    }

    /// The style chosen in the stored settings, as Screen Recording grants it now.
    static func grantedNow(
        in defaults: UserDefaults = .standard, screenRecordingGranted: Bool = CGPreflightScreenCaptureAccess()
    ) -> MissionControlLabelStyle {
        granted(chosen(in: defaults), screenRecordingGranted: screenRecordingGranted)
    }

    /// Whether the labels lack the Screen Recording their style needs: only while they are shown in the native look,
    /// and only while it is missing. Whatever the host allows.
    static func lacksScreenRecording(
        namesShown: Bool, chosen: MissionControlLabelStyle, screenRecordingGranted: Bool
    ) -> Bool {
        namesShown && chosen == .nativeLook && !screenRecordingGranted
    }

    /// Whether the labels lack Screen Recording now, from the stored settings.
    static func lacksScreenRecordingNow(
        in defaults: UserDefaults = .standard, screenRecordingGranted: Bool = CGPreflightScreenCaptureAccess()
    ) -> Bool {
        lacksScreenRecording(
            namesShown: defaults.bool(forKey: namesShownKey), chosen: chosen(in: defaults),
            screenRecordingGranted: screenRecordingGranted)
    }

    /// Starts the style from the hidden default it replaced, once: native if the native look was
    /// turned on, otherwise colours. The defaults it replaced are dropped.
    static func migrate(_ defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: defaultsKey) == nil else { return }
        let wasOn = defaults.object(forKey: legacyNativeLookKey) as? Bool == true
        defaults.set((wasOn ? nativeLook : spaceColors).rawValue, forKey: defaultsKey)
        defaults.removeObject(forKey: legacyNativeLookKey)
        defaults.removeObject(forKey: legacyColoredKey)
    }
}
