//
//  TrackerEnvironment.swift
//  Spaceman
//
//  The world outside the Mission Control labels' tracker: what it reads of the system, the screen captures it
//  takes, the files it keeps, the debug recording it writes and the queues it hands work to. `live` is the
//  system's; a test hands in its own.
//

import AppKit
import ApplicationServices

struct TrackerEnvironment {

    /// System uptime.
    var now: () -> TimeInterval
    /// The pointer, in AppKit's screen coordinates.
    var mouseLocation: () -> NSPoint
    /// A point in AppKit's screen coordinates, in Accessibility's.
    var axPoint: (NSPoint) -> CGPoint
    /// Whether Spaceman may use Accessibility.
    var isTrusted: () -> Bool
    /// A running app's process and Accessibility element, by bundle ID.
    var runningApp: (String) -> (pid: pid_t, element: AXUIElement)?
    /// The screens, in Accessibility's coordinates.
    var screens: () -> [ScreenInfo]
    /// Each display's current space, as ManagedSpaceIDs.
    var currentSpaceIDs: () -> Set<String>
    /// A display's spaces, by its UUID, in the order Mission Control shows them.
    var spaceOrder: (String?) -> [String]
    /// Whether every display shows the same spaces, as when mirrored.
    var displaysShareSpaces: () -> Bool
    /// The app that draws the Spaces Bar.
    var host: SpacesBarHost
    /// Which of the tracker's features are on.
    var features: BarFeatures
    /// Where the host puts the bar's captions, thumbnails and buttons. It reads its tuning live from the defaults it
    /// was made with; give it other defaults by making it again.
    var geometry: BarGeometry
    /// How the host moves the bar where it reports only where the bar ends up, for the labels to replay.
    var motion: BarMotion
    /// The host's Spaces Bars, by its app's element, as the poll draws them at rest.
    var spacesBars: (AXUIElement) -> [AXUIElement]
    /// A Spaces Bar's thumbnails, by its element, as Accessibility lists them.
    var barButtons: (AXUIElement) -> [AX.Button]
    /// Where the tracker's own settings are read: whether the labels show, and its hidden tuning and debug keys.
    var defaults: UserDefaults
    /// The style labels are drawn in now.
    var labelStyle: () -> MissionControlLabelStyle
    /// The names and colours given to spaces, by ManagedSpaceID.
    var storedNames: () -> [String: SpaceNameInfo]
    /// What each screen shows behind its bar, as `CaptionLooks.currentBackgrounds()` has it.
    var backgrounds: () -> [String: String]
    /// Captures each job's screen and matches its captions, off the main thread, then hands what was found, over
    /// the backgrounds given, to the completion on the main thread.
    var captureLooks: (
        [MissionControlLabels.LookJob], [String: String],
        @escaping @Sendable (CaptionLooks.Result, [MissionControlLabels.LookReport]) -> Void
    ) -> Void
    /// Captures a magnifying bar's caption row on a display and screen, at the depth of its hovered caption, over a
    /// background, off the main thread, then hands the shot to the completion on the main thread.
    var captureStrip: (
        CGDirectDisplayID, CGRect, CaptionToMatch, String,
        @escaping @Sendable (MissionControlCaptionLook.StripShot?) -> Void
    ) -> Void
    /// A watcher of Mission Control's own captions, for a dragged thumbnail.
    var makeCaptionWatcher: () -> CaptionWatching
    /// Keeps what was learned of bars magnifying.
    var saveMagnification: ([String: BarMagnification.Learned]) -> Void
    /// Keeps a caption strip, by its key.
    var saveStrip: (CaptionStrip, String) -> Void
    /// Keeps a screen's looks, in the file named.
    var saveLooks: (CaptionLooks.ScreenLooks, String) -> Void
    /// Has the space names keep the places a dragged thumbnail left them in.
    var spacesReordered: () -> Void
    /// Whether the debug motion recording is on.
    var isRecording: () -> Bool
    /// Notes a line in the debug motion recording, at a moment (system uptime).
    var note: (String, TimeInterval) -> Void
    /// Notes in the debug motion recording where the labels drawn are at a moment (system uptime).
    var noteDrawn: ([DrawnLabel], TimeInterval) -> Void
    /// The windows on screen, as the window server lists them, or nil when it won't. Any thread.
    var windowsOnScreen: @Sendable () -> [ListedWindow]?
    /// Whether the native look's captures are being debugged.
    var isDebuggingLooks: () -> Bool
    /// Runs work on the main thread, after what is running there now.
    var onMain: @Sendable (@escaping () -> Void) -> Void
    /// Runs work off the main thread.
    var offMain: (@escaping @Sendable () -> Void) -> Void
    /// Calls the poll on the main thread every interval given, until the stop it hands back is called.
    var schedulePoll: (TimeInterval, @escaping () -> Void) -> () -> Void
    /// Hands the window server's Mission Control events, its start and its end, to the handler from now on; whether
    /// the window server took them.
    var observeWindowServer: (@escaping WindowServerEvents.Handler) -> Bool
    /// Whether to ask for the Screen Recording the native look needs.
    var needsScreenRecording: () -> Bool
    /// Asks for Screen Recording.
    var requestScreenRecording: () -> Void
    /// Starts the debug motion recording, if it is on.
    var startRecorder: () -> Void
    /// Stops the debug motion recording.
    var stopRecorder: () -> Void
    /// Whether the Dock, by its element, shows Mission Control.
    var showsMissionControl: (AXUIElement) -> Bool
    /// How the labels measure text.
    var textMetrics: TextMetrics

    /// The pointer in Accessibility's coordinates.
    func axMouseLocation() -> CGPoint {
        axPoint(mouseLocation())
    }
}

extension TrackerEnvironment {

    static let live = live()

    /// The system's, its Spaces Bar drawn by `host`, with the host's features on: the labels' style and the Screen
    /// Recording they ask for follow whether the native look is one of them.
    static func live(on host: SpacesBarHost = .current) -> TrackerEnvironment {
        let nativeLookAvailable = host.features.contains(.nativeLook)
        let defaults = UserDefaults.standard
        return TrackerEnvironment(
            now: { ProcessInfo.processInfo.systemUptime },
            mouseLocation: { NSEvent.mouseLocation },
            axPoint: MissionControlLabels.axPoint,
            isTrusted: { AXIsProcessTrusted() },
            runningApp: findRunningApp,
            screens: ScreenInfo.current,
            currentSpaceIDs: MissionControlLabels.currentSpaceIDs,
            spaceOrder: MissionControlLabels.orderedSpaceIDs,
            displaysShareSpaces: MissionControlLabels.displaysShareSpaces,
            host: host,
            features: host.features,
            geometry: host.geometry(tunedBy: defaults),
            motion: host.motion,
            spacesBars: host.bars(in:),
            barButtons: AX.buttons(in:),
            defaults: defaults,
            labelStyle: { MissionControlLabelStyle.current(nativeLookAvailable: nativeLookAvailable) },
            storedNames: { SpaceNameStore.shared.loadAll() },
            backgrounds: CaptionLooks.currentBackgrounds,
            captureLooks: MissionControlLabels.captureLooks,
            captureStrip: MissionControlLabels.captureStrip,
            makeCaptionWatcher: { MissionControlCaptionWatcher() },
            saveMagnification: BarMagnificationStore.save,
            saveStrip: { CaptionStripStore.save($0, key: $1) },
            saveLooks: { CaptionLookStore.save($0, file: $1) },
            spacesReordered: { NotificationCenter.default.post(name: autoRefreshTriggeredName, object: nil) },
            isRecording: { MissionControlMotionRecorder.isEnabled },
            note: { MissionControlMotionRecorder.shared.note($0, at: $1) },
            noteDrawn: { MissionControlMotionRecorder.shared.noteDrawn($0, at: $1) },
            windowsOnScreen: { ListedWindow.onScreen() },
            isDebuggingLooks: { MissionControlCaptionLook.isDebugging },
            onMain: { DispatchQueue.main.async(execute: $0) },
            offMain: { DispatchQueue.global(qos: .userInteractive).async(execute: $0) },
            schedulePoll: MissionControlLabels.schedulePoll,
            observeWindowServer: {
                WindowServerEvents.observe(
                    [WindowServerEvents.missionControlBegan, WindowServerEvents.missionControlEnded], handler: $0)
            },
            needsScreenRecording: {
                MissionControlLabelStyle.needsScreenRecordingNow(nativeLookAvailable: nativeLookAvailable)
            },
            requestScreenRecording: { _ = CGRequestScreenCaptureAccess() },
            startRecorder: { MissionControlMotionRecorder.shared.start() },
            stopRecorder: { MissionControlMotionRecorder.shared.stop() },
            showsMissionControl: host.showsMissionControl(in:),
            textMetrics: .system)
    }

    /// The running app's process, and its element, answering within `MissionControlLabels.axMessagingTimeout`.
    private static func findRunningApp(_ bundleID: String) -> (pid: pid_t, element: AXUIElement)? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            return nil
        }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, MissionControlLabels.axMessagingTimeout)
        return (app.processIdentifier, element)
    }
}

/// How the labels measure text: the height of a label in its box, which places a caption's centre below its thumbnail,
/// and, for the strips, the native captions' ink and the names drawn in their text. `system` measures the system's
/// fonts; a test hands in fixed metrics, so a font revision moves nothing it checks.
struct TextMetrics {

    /// The height of one label.
    var labelHeight: CGFloat
    /// A native caption's ink, its text at a size in points.
    var ink: (String, CGFloat) -> StripNames.Ink
    /// A name drawn on clear in a caption's text, at a scale in pixels to the point.
    var name: (String, CaptionStrip.TextStyle, CGFloat) -> NameImage?

    /// The system's fonts, measured on the main thread.
    static var system: TextMetrics {
        TextMetrics(
            labelHeight: MissionControlLabelOverlay.labelHeight,
            ink: { text, size in
                StripNames.Ink(width: MissionControlCaptionLook.inkBounds(of: text, size: size).width,
                               offset: MissionControlCaptionLook.inkOffset(of: text, size: size))
            },
            name: { NameImage.render($0, style: $1, scale: $2) })
    }
}
