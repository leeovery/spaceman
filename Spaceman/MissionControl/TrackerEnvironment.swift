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
    /// The style labels are drawn in now: the one chosen, as Screen Recording grants it.
    var labelStyle: () -> MissionControlLabelStyle
    /// The names and colours given to spaces, by ManagedSpaceID. Any thread, as `spaceOrder`.
    var storedNames: () -> [String: SpaceNameInfo]
    /// What each screen shows behind its bar, as `ScreenBackgrounds.current()` has it.
    var backgrounds: () -> [String: String]
    /// Captures each job's row and makes its band, off the main thread, then hands the shots to the completion on the
    /// main thread.
    var captureBands: MissionControlLabels.BandCapturing
    /// What earlier runs kept, and keeps it for later ones.
    var kept: KeptStore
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
    /// Hands the window server's events of the types given to the handler from now on.
    var observeWindowServer: ([Int32], @escaping WindowServerEvents.Handler) -> Void
    /// Whether the labels lack the Screen Recording their style needs.
    var needsScreenRecording: () -> Bool
    /// Asks for Screen Recording.
    var requestScreenRecording: () -> Void
    /// Starts the debug motion recording, if it is on.
    var startRecorder: () -> Void
    /// Stops the debug motion recording.
    var stopRecorder: () -> Void

    /// The pointer in Accessibility's coordinates.
    func axMouseLocation() -> CGPoint {
        axPoint(mouseLocation())
    }

    /// Whether `bar`'s labels take the native look in a session drawn in it: only on a row plates have a shape for.
    /// WindowManager's names row's labels are hidden at every grow into thumbnails, so a label changes from a plate to
    /// a box there behind a hide.
    func looksNative(_ bar: BarLayout) -> Bool {
        source.nativeLook.shape(bar) != nil
    }
}

extension TrackerEnvironment {

    /// The system's.
    static let live: TrackerEnvironment = {
        let defaults = UserDefaults.standard
        let source = BarSource.windowManager(tunedBy: defaults)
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
            labelStyle: { MissionControlLabelStyle.grantedNow(in: defaults) },
            storedNames: { SpaceNameStore.shared.loadAll() },
            backgrounds: ScreenBackgrounds.current,
            captureBands: { MissionControlLabels.captureBands($0, then: $1) },
            kept: .live(in: source.keptFolders),
            isRecording: { MissionControlMotionRecorder.isEnabled },
            note: { MissionControlMotionRecorder.shared.note($0, at: $1) },
            noteDrawn: { MissionControlMotionRecorder.shared.noteDrawn($0, at: $1) },
            windowsOnScreen: { ListedWindow.onScreen() },
            windowServerState: WindowServerState.of,
            isDebuggingLooks: { Screenshot.isDebugging },
            onMain: { DispatchQueue.main.async(execute: $0) },
            offMain: { DispatchQueue.global(qos: .userInteractive).async(execute: $0) },
            schedulePoll: MissionControlLabels.schedulePoll,
            runOnce: MissionControlLabels.runOnce,
            observeWindowServer: { WindowServerEvents.observe($0, handler: $1) },
            needsScreenRecording: { MissionControlLabelStyle.needsScreenRecordingNow(in: defaults) },
            requestScreenRecording: { _ = CGRequestScreenCaptureAccess() },
            startRecorder: { MissionControlMotionRecorder.shared.start() },
            stopRecorder: { MissionControlMotionRecorder.shared.stop() })
    }()
}
