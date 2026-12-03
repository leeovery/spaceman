//
//  TrackerEnvironment.swift
//  Spaceman
//
//  The world outside the Mission Control labels' tracker: the app that draws the Spaces Bar, what it reads of the
//  system, the screen captures it takes, the files it keeps, the debug recording it writes and the queues it hands
//  work to. `live` is the system's; a test hands in its own.
//

import AppKit
import ApplicationServices

struct TrackerEnvironment {

    /// System uptime. Any thread: the reader stamps its readings by it on its queue.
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
    /// A display's spaces, by its UUID, in the order Mission Control shows them. Any thread: the reader matches its
    /// captions by them on its queue.
    var spaceOrder: (String?) -> [String]
    /// The app that draws the Spaces Bar, as the tracker asks it, and the Accessibility its bars are read through.
    var source: BarSource
    /// Where the tracker's own settings are read: whether the labels show, and its hidden tuning and debug keys.
    var defaults: UserDefaults
    /// The style chosen for the labels, as Screen Recording grants it, whatever the host allows: `labelStyle()`
    /// gates it.
    var grantedStyle: () -> MissionControlLabelStyle
    /// The names and colours given to spaces, by ManagedSpaceID. Any thread, as `spaceOrder`.
    var storedNames: () -> [String: SpaceNameInfo]
    /// What each screen shows behind its bar, as `CaptionLooks.currentBackgrounds()` has it.
    var backgrounds: () -> [String: String]
    /// Captures each job's screen and matches its captions, off the main thread, then hands what was found, over
    /// the backgrounds given, to the completion on the main thread: live, as the host's native look has it.
    var captureLooks: MissionControlLabels.LookCapturing
    /// Captures a magnifying bar's caption row on a display and screen, at the depth of its hovered caption, over a
    /// background, off the main thread, then hands the shot to the completion on the main thread.
    var captureStrip: (
        CGDirectDisplayID, CGRect, CaptionToMatch, String,
        @escaping @Sendable (MissionControlCaptionLook.StripShot?) -> Void
    ) -> Void
    /// A watcher of Mission Control's own captions, for a dragged thumbnail.
    var makeCaptionWatcher: () -> CaptionWatching
    /// What earlier runs kept, and keeps it for later ones.
    var kept: KeptStore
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
    /// A window, by window ID, as the window server has it now, or nil when it lists none.
    var windowServerState: (CGWindowID) -> WindowServerState?
    /// Whether the native look's captures are being debugged.
    var isDebuggingLooks: () -> Bool
    /// Runs work on the main thread, after what is running there now.
    var onMain: @Sendable (@escaping () -> Void) -> Void
    /// Runs work off the main thread.
    var offMain: (@escaping @Sendable () -> Void) -> Void
    /// Calls the poll on the main thread every interval given, until the stop it hands back is called.
    var schedulePoll: (TimeInterval, @escaping () -> Void) -> () -> Void
    /// Runs work once on the main thread, the interval given from now.
    var runOnce: (TimeInterval, @escaping () -> Void) -> Void
    /// Hands the window server's events of the types given, those announcing Mission Control, to the handler from now
    /// on; whether the window server took them.
    var observeWindowServer: ([Int32], @escaping WindowServerEvents.Handler) -> Bool
    /// Whether the labels lack the Screen Recording their style needs, whatever the host allows:
    /// `needsScreenRecording()` gates it.
    var lacksScreenRecording: () -> Bool
    /// Whether Screen Recording is granted, as macOS reports it to this run.
    var screenRecordingGranted: () -> Bool
    /// Asks for Screen Recording.
    var requestScreenRecording: () -> Void
    /// Starts the debug motion recording, if it is on.
    var startRecorder: () -> Void
    /// Stops the debug motion recording.
    var stopRecorder: () -> Void
    /// How the labels measure text.
    var textMetrics: TextMetrics

    /// The pointer in Accessibility's coordinates.
    func axMouseLocation() -> CGPoint {
        axPoint(mouseLocation())
    }

    /// Whether the host lets the labels take the native look: decided here alone, for both the labels' style and the
    /// Screen Recording they ask for.
    var allowsNativeLook: Bool {
        source.features.contains(.nativeLook)
    }

    /// Whether the host's bar is watched on screen, which needs Screen Recording whatever the labels' style.
    var watchesTheBar: Bool {
        source.screenWatch != nil
    }

    /// The style labels are drawn in now: the one chosen and granted, the native look only where the host allows it.
    func labelStyle() -> MissionControlLabelStyle {
        allowsNativeLook ? grantedStyle() : .spaceColors
    }

    /// Whether the host lets the labels take the native look under thumbnails too, not only on a names row.
    var allowsThumbnailLooks: Bool {
        allowsNativeLook && source.features.contains(.thumbnailLooks)
    }

    /// Whether `bar`'s labels take the native look in a session drawn in it: under thumbnails only where the host
    /// allows it there too, otherwise on a names row alone. Thumbnails keep their boxes, and the names row's labels
    /// are hidden at every grow into them, so a label changes from one to the other behind a hide.
    func looksNative(_ bar: BarLayout) -> Bool {
        allowsThumbnailLooks || !source.geometry.showsThumbnails(bar)
    }

    /// Whether to ask for Screen Recording now: for the native look, only where the host allows it; for the watch on
    /// the bar, while the labels are shown and it isn't granted.
    func needsScreenRecording() -> Bool {
        (allowsNativeLook && lacksScreenRecording())
            || (watchesTheBar && defaults.bool(forKey: MissionControlLabelStyle.namesShownKey)
                && !screenRecordingGranted())
    }

    /// Whether to ask for Screen Recording, with the labels shown or not as `namesShown` says, in the style `chosen`,
    /// Screen Recording granted or not: for the native look only where the host allows it, and for the watch on the
    /// bar whatever the style. For settings not yet read back, as Preferences holds them.
    func needsScreenRecording(
        namesShown: Bool, chosen: MissionControlLabelStyle, screenRecordingGranted: Bool
    ) -> Bool {
        let nativeLookLacks = MissionControlLabelStyle.lacksScreenRecording(
            namesShown: namesShown, chosen: chosen, screenRecordingGranted: screenRecordingGranted)
        return (allowsNativeLook && nativeLookLacks) || (watchesTheBar && namesShown && !screenRecordingGranted)
    }
}

extension TrackerEnvironment {

    static let live = live()

    /// The system's, its Spaces Bar drawn by `host`, with the host's features on, keeping what it keeps in the host's
    /// folders.
    static func live(on host: SpacesBarHost = .current) -> TrackerEnvironment {
        let defaults = UserDefaults.standard
        let source = host.source(tunedBy: defaults)
        return TrackerEnvironment(
            now: { ProcessInfo.processInfo.systemUptime },
            mouseLocation: { NSEvent.mouseLocation },
            axPoint: MissionControlLabels.axPoint,
            isTrusted: { AXIsProcessTrusted() },
            runningApp: AXApps.findRunningApp,
            screens: ScreenInfo.current,
            currentSpaceIDs: SpaceOrder.currentSpaceIDs,
            spaceOrder: SpaceOrder.orderedSpaceIDs,
            source: source,
            defaults: defaults,
            grantedStyle: { MissionControlLabelStyle.grantedNow(in: defaults) },
            storedNames: { SpaceNameStore.shared.loadAll() },
            backgrounds: CaptionLooks.currentBackgrounds,
            captureLooks: source.nativeLook.capture,
            captureStrip: MissionControlLabels.captureStrip,
            makeCaptionWatcher: { MissionControlCaptionWatcher() },
            kept: .live(in: source.keptFolders),
            spacesReordered: { NotificationCenter.default.post(name: autoRefreshTriggeredName, object: nil) },
            isRecording: { MissionControlMotionRecorder.isEnabled },
            note: { MissionControlMotionRecorder.shared.note($0, at: $1) },
            noteDrawn: { MissionControlMotionRecorder.shared.noteDrawn($0, at: $1) },
            windowsOnScreen: { ListedWindow.onScreen() },
            windowServerState: WindowServerState.of,
            isDebuggingLooks: { MissionControlCaptionLook.isDebugging },
            onMain: { DispatchQueue.main.async(execute: $0) },
            offMain: { DispatchQueue.global(qos: .userInteractive).async(execute: $0) },
            schedulePoll: MissionControlLabels.schedulePoll,
            runOnce: MissionControlLabels.runOnce,
            observeWindowServer: { WindowServerEvents.observe($0, handler: $1) },
            lacksScreenRecording: { MissionControlLabelStyle.lacksScreenRecordingNow(in: defaults) },
            screenRecordingGranted: { CGPreflightScreenCaptureAccess() },
            requestScreenRecording: { _ = CGRequestScreenCaptureAccess() },
            startRecorder: { MissionControlMotionRecorder.shared.start() },
            stopRecorder: { MissionControlMotionRecorder.shared.stop() },
            textMetrics: .system)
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
