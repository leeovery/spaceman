//
//  TrackerEnvironment.swift
//  Spaceman
//
//  The world outside the Mission Control labels' tracker: what it reads of the system, the screen captures it
//  takes and the files it keeps. `live` is the system's; a test hands in its own.
//

import AppKit
import ApplicationServices

struct TrackerEnvironment {

    /// System uptime.
    var now: () -> TimeInterval
    /// The pointer as AppKit has it, and a point of AppKit's screen coordinates in Accessibility's.
    var mouseLocation: () -> NSPoint
    var axPoint: (NSPoint) -> CGPoint
    /// Whether Spaceman may use Accessibility.
    var isTrusted: () -> Bool
    /// A running app's process and Accessibility element, by bundle ID.
    var runningApp: (String) -> (pid: pid_t, element: AXUIElement)?
    var screens: () -> [ScreenInfo]
    /// Each display's current space, as ManagedSpaceIDs.
    var currentSpaceIDs: () -> Set<String>
    /// A display's spaces, by its UUID, in the order Mission Control shows them.
    var spaceOrder: (String?) -> [String]
    var displaysShareSpaces: () -> Bool
    /// Whether the Spaces Bar is the Dock's, as it is up to macOS 26.
    var spacesBarIsInDock: Bool
    var defaults: UserDefaults
    /// The style labels are drawn in now.
    var labelStyle: () -> MissionControlLabelStyle
    /// The names and colours given to spaces, by ManagedSpaceID.
    var storedNames: () -> [String: SpaceNameInfo]
    /// What each screen shows behind its bar, as `CaptionLooks.currentBackgrounds()` has it.
    var backgrounds: () -> [String: String]
    /// Screen captures matching captions, and a magnifying bar's caption row, as `MissionControlCaptionLook` takes
    /// them.
    var captureLooks: @Sendable (CGDirectDisplayID, CGRect, [CaptionToMatch]) async
        -> MissionControlCaptionLook.Captured?
    var captureStrip: @Sendable (CGDirectDisplayID, CGRect, CaptionToMatch, String) async
        -> MissionControlCaptionLook.StripShot?
    /// Keeps what was learned of bars magnifying, a caption strip by its key, and a screen's looks in their file.
    var saveMagnification: ([String: BarMagnification.Learned]) -> Void
    var saveStrip: (CaptionStrip, String) -> Void
    var saveLooks: (CaptionLooks.ScreenLooks, String) -> Void
    /// Has the space names keep the places a dragged thumbnail left them in.
    var spacesReordered: () -> Void

    /// The pointer in Accessibility's coordinates.
    func axMouseLocation() -> CGPoint {
        axPoint(mouseLocation())
    }
}

extension TrackerEnvironment {

    static let live = TrackerEnvironment(
        now: { ProcessInfo.processInfo.systemUptime },
        mouseLocation: { NSEvent.mouseLocation },
        axPoint: MissionControlLabels.axPoint,
        isTrusted: { AXIsProcessTrusted() },
        runningApp: runningApp,
        screens: ScreenInfo.current,
        currentSpaceIDs: MissionControlLabels.currentSpaceIDs,
        spaceOrder: MissionControlLabels.orderedSpaceIDs,
        displaysShareSpaces: MissionControlLabels.displaysShareSpaces,
        spacesBarIsInDock: MissionControlLabels.spacesBarIsInDock,
        defaults: .standard,
        labelStyle: { MissionControlLabelStyle.current() },
        storedNames: { SpaceNameStore.shared.loadAll() },
        backgrounds: CaptionLooks.currentBackgrounds,
        captureLooks: { await MissionControlCaptionLook.capture(displayID: $0, screen: $1, captions: $2) },
        captureStrip: {
            await MissionControlCaptionLook.captureStrip(displayID: $0, screen: $1, hovered: $2, background: $3)
        },
        saveMagnification: BarMagnificationStore.save,
        saveStrip: { CaptionStripStore.save($0, key: $1) },
        saveLooks: { CaptionLookStore.save($0, file: $1) },
        spacesReordered: { NotificationCenter.default.post(name: autoRefreshTriggeredName, object: nil) })

    /// The running app's process, and its element, answering within `MissionControlLabels.axMessagingTimeout`.
    private static func runningApp(_ bundleID: String) -> (pid: pid_t, element: AXUIElement)? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            return nil
        }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, MissionControlLabels.axMessagingTimeout)
        return (app.processIdentifier, element)
    }
}
