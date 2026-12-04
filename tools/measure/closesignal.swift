// Looks for a signal another process can see, without capturing the screen, at the moment WindowManager's close of
// Mission Control's Spaces Bar starts to move. It listens to, or polls, every candidate at once and logs each event
// or change as it comes, one line each on film27's clock (systemUptime), so a run beside `film27 --watch` sets every
// candidate against the bar's real start. Read-only: it opens no window, posts no event, never touches Mission
// Control or the pointer and captures nothing.
//
//   closesignal [--seconds <s>] [--log <file>] [--types <lo>-<hi>] [--conn-types <lo>-<hi>] [--poll-ms <ms>]
//
//   --seconds      stop after <s> seconds; otherwise it runs until Ctrl+C or SIGTERM
//   --log          write every line to <file> as well as to stdout (unbuffered)
//   --types        the window-server notification types to register for the process (0-65535: the server takes
//                  about 1600 of them, in 58ms)
//   --conn-types   the types to register for the connection (0-3999: each costs the server a round trip, 0.3ms,
//                  and it takes any number)
//   --poll-ms      the fast poll's period (2); the slow candidates are spread over 50 periods
//
// What it logs, each line `<uptime> <kind> ...`:
//   ws <type> <len> <hex> [decoded]   a window-server notification to the process (SLSRegisterNotifyProc)
//   wsc <type> <len> <hex> [decoded]  one to the connection (SLSRegisterConnectionNotifyProc)
//   darwin <name> state <n>           a Darwin notification (notify(3)), of the names WindowManager, the Dock,
//                                     MenuBarAgent and SkyLight carry
//   dist <name>, dist-named <name>    a distributed notification: of any name, and of the names found
//   coord <name> <info>               SkyLight's coordinated distributed notifications (window-server type 1320)
//   workspace <name>                  NSWorkspace's notifications
//   poll <key> <old> -> <new>         a polled value that changed (`state <key> = <value>` gives each at the start)
//   cpu <who> burst <ms> <cpu>ms CPU  a CPU burst of WindowManager, its main thread, MenuBarAgent or the Dock,
//                                     stamped at its first poll; logged once 10ms still
//   upd <count> +<n>                  the window server's screen update count, as it changes
// The end gives each kind's counts and the polls' cost.
import AppKit
import CoreGraphics
import Darwin
import Foundation
import notify

// MARK: - Time and log

func up() -> Double { ProcessInfo.processInfo.systemUptime }

enum Log {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var file: UnsafeMutablePointer<FILE>?

    static func open(_ path: String) {
        file = fopen(path, "w")
        if let file { setvbuf(file, nil, _IOLBF, 0) }
    }
    static func line(_ text: String, at time: Double = up()) {
        let out = String(format: "%.6f ", time) + text + "\n"
        lock.withLock {
            fputs(out, stdout)
            if let file { fputs(out, file) }
        }
    }
}

func hex(_ data: UnsafeMutableRawPointer?, _ length: Int, limit: Int = 32) -> String {
    guard let data, length > 0 else { return "-" }
    let bytes = UnsafeRawBufferPointer(start: data, count: min(length, limit))
    return bytes.map { String(format: "%02x", $0) }.joined() + (length > limit ? "…" : "")
}

func fmt(_ value: Double) -> String { String(format: "%.4f", value) }
func fmt(_ rect: CGRect) -> String {
    String(format: "%.1f,%.1f,%.1f,%.1f", rect.origin.x, rect.origin.y, rect.width, rect.height)
}
func fmt(_ t: CGAffineTransform) -> String {
    String(format: "[%.4f %.4f %.4f %.4f %.2f %.2f]", t.a, t.b, t.c, t.d, t.tx, t.ty)
}
func oneLine(_ value: Any) -> String {
    String(describing: value).split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        .joined(separator: " ")
}

// MARK: - Arguments

struct Options {
    var seconds: Double?
    var logPath: String?
    var types: ClosedRange<Int32> = 0...65535
    var connectionTypes: ClosedRange<Int32> = 0...3999
    var pollMs = 2.0
}

func parse() -> Options {
    func range(_ text: String?) -> ClosedRange<Int32>? {
        let parts = (text ?? "").split(separator: "-").compactMap { Int32($0) }
        return parts.count == 2 && parts[0] <= parts[1] ? parts[0]...parts[1] : nil
    }
    var options = Options()
    var args = CommandLine.arguments.dropFirst().makeIterator()
    while let arg = args.next() {
        switch arg {
        case "--seconds": options.seconds = args.next().flatMap(Double.init)
        case "--log": options.logPath = args.next()
        case "--poll-ms": options.pollMs = args.next().flatMap(Double.init) ?? 2
        case "--types": options.types = range(args.next()) ?? options.types
        case "--conn-types": options.connectionTypes = range(args.next()) ?? options.connectionTypes
        default:
            FileHandle.standardError.write(Data("closesignal: unknown argument \(arg)\n".utf8))
            exit(2)
        }
    }
    return options
}

// MARK: - SkyLight

/// SkyLight's private functions, each found by name as it's first used; a missing one is logged and its candidate
/// skipped. Each signature was read from SkyLight's code on macOS 27 (`dyld_info -disassemble`).
enum Sky {
    static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
    nonisolated(unsafe) static var missing: [String] = []

    static func fn<T>(_ name: String, _ type: T.Type) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else {
            missing.append(name)
            return nil
        }
        return unsafeBitCast(pointer, to: type)
    }

    typealias NotifyProc = @convention(c) (Int32, UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?) -> Void
    typealias ConnectionProc = @convention(c) (UInt32, UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?,
                                               Int32) -> Void

    static let mainConnectionID = fn("SLSMainConnectionID", (@convention(c) () -> Int32).self)
    static let registerNotifyProc = fn("SLSRegisterNotifyProc",
                                       (@convention(c) (NotifyProc, Int32, UnsafeMutableRawPointer?) -> Int32).self)
    static let registerConnectionNotifyProc = fn(
        "SLSRegisterConnectionNotifyProc",
        (@convention(c) (Int32, ConnectionProc, Int32, UnsafeMutableRawPointer?) -> Int32).self)
    static let requestNotificationsForWindows = fn(
        "SLSRequestNotificationsForWindows", (@convention(c) (Int32, UnsafePointer<UInt32>?, Int32) -> Int32).self)
    static let coordinatedCenter = fn("SLSCoordinatedLocalNotificationCenter",
                                      (@convention(c) () -> Unmanaged<NotificationCenter>?).self)

    // Spaces and displays.
    static let getActiveSpace = fn("SLSGetActiveSpace", (@convention(c) (Int32) -> UInt64).self)
    static let copyManagedDisplaySpaces = fn("SLSCopyManagedDisplaySpaces",
                                             (@convention(c) (Int32) -> Unmanaged<CFArray>?).self)
    static let displayCurrentSpace = fn("SLSManagedDisplayGetCurrentSpace",
                                        (@convention(c) (Int32, CFString) -> UInt64).self)
    static let displayIsAnimating = fn("SLSManagedDisplayIsAnimating",
                                       (@convention(c) (Int32, CFString) -> Bool).self)
    static let copySpaces = fn("SLSCopySpaces", (@convention(c) (Int32, Int32) -> Unmanaged<CFArray>?).self)
    static let spaceGetType = fn("SLSSpaceGetType", (@convention(c) (Int32, UInt64) -> Int32).self)
    static let spaceGetLevel = fn("SLSSpaceGetAbsoluteLevel", (@convention(c) (Int32, UInt64) -> Int32).self)
    static let spaceGetAlpha = fn("SLSSpaceGetAlpha", (@convention(c) (Int32, UInt64) -> Float).self)
    static let spaceGetTransform = fn(
        "SLSSpaceGetTransform",
        (@convention(c) (Int32, UInt64, UnsafeMutablePointer<Int32>?) -> CGAffineTransform).self)
    static let spaceCopyValues = fn("SLSSpaceCopyValues",
                                    (@convention(c) (Int32, UInt64) -> Unmanaged<CFDictionary>?).self)
    static let copySpacesForWindows = fn(
        "SLSCopySpacesForWindows", (@convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?).self)

    // The menu bar.
    static let spaceMenuBarReveal = fn("SLSGetSpaceMenuBarReveal", (@convention(c) (UInt64) -> Double).self)
    static let menuBarVisibleOnSpace = fn("SLSIsMenuBarVisibleOnSpace",
                                          (@convention(c) (Int32, UInt64) -> Bool).self)
    static let revealedMenuBarBounds = fn("SLSGetRevealedMenuBarBounds",
                                          (@convention(c) (Int32, UInt32) -> CGRect).self)
    static let menuBarVisibilityOverride = fn("SLSGetMenuBarVisibilityOverrideOnDisplay",
                                              (@convention(c) (Int32, UInt32) -> Bool).self)
    static let privacyIndicatorInset = fn("SLSMenuBarPrivacyIndicatorInset",
                                          (@convention(c) (UInt32) -> Double).self)
    static let copyStatusBarMetrics = fn("SLSCopySystemStatusBarMetrics",
                                         (@convention(c) () -> Unmanaged<CFDictionary>?).self)

    // The screen and windows.
    static let updateCount = fn(
        "SLSGetPerformanceTotalUpdateCount",
        (@convention(c) (Int32, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<Double>) -> Int32).self)
    static let windowTransform = fn(
        "SLSGetWindowTransform",
        (@convention(c) (Int32, UInt32, UnsafeMutablePointer<CGAffineTransform>) -> Int32).self)
    static let windowAlpha = fn("SLSGetWindowAlpha",
                                (@convention(c) (Int32, UInt32, UnsafeMutablePointer<Float>) -> Int32).self)
    static let windowLevel = fn("SLSGetWindowLevel",
                                (@convention(c) (Int32, UInt32, UnsafeMutablePointer<Int32>) -> Int32).self)
    static let windowBounds = fn("SLSGetWindowBounds",
                                 (@convention(c) (Int32, UInt32, UnsafeMutablePointer<CGRect>) -> Int32).self)
    static let screenRectForWindow = fn("SLSGetScreenRectForWindow",
                                        (@convention(c) (Int32, UInt32, UnsafeMutablePointer<CGRect>) -> Int32).self)
    static let windowWorkspace = fn("SLSGetWindowWorkspace",
                                    (@convention(c) (Int32, UInt32, UnsafeMutablePointer<Int32>) -> Int32).self)
}

let options = parse()
setvbuf(stdout, nil, _IONBF, 0)
signal(SIGPIPE, SIG_IGN)
if let path = options.logPath { Log.open(path) }
_ = NSApplication.shared
NSApplication.shared.setActivationPolicy(.accessory)
let cid = Sky.mainConnectionID?() ?? 0

// MARK: - Window-server notifications

/// Every notification of `options.types` to the process and of `options.connectionTypes` to the connection, each
/// logged as it arrives with its first 32 bytes. Some are decoded: 1320 carries SkyLight's coordinated distributed
/// notifications (a subtype, a continuation and a property list), 1325 and 1326 a space and a window, 800 to 816
/// and 912 and 913 a window. They arrive through AppKit's event loop, on the main thread.
enum WindowServer {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var tally: [String: Int] = [:]
    static var counts: [String: Int] { lock.withLock { tally } }

    static func decode(_ type: UInt32, _ data: UnsafeMutableRawPointer?, _ length: Int) -> String {
        guard let data else { return "" }
        switch type {
        case 1320 where length >= 12:
            return " coordinated subtype \(data.loadUnaligned(as: UInt32.self))"
                + " continuation \(data.loadUnaligned(fromByteOffset: 4, as: UInt64.self))"
        case 1325, 1326:
            guard length >= 12 else { return "" }
            let window = data.loadUnaligned(fromByteOffset: 8, as: UInt32.self)
            return " space \(data.loadUnaligned(as: UInt64.self)) wid \(window)"
        case 800...816, 912, 913:
            guard length >= 4 else { return "" }
            return " wid \(data.loadUnaligned(as: UInt32.self))"
        default:
            return ""
        }
    }

    static func record(_ kind: String, _ type: UInt32, _ data: UnsafeMutableRawPointer?, _ length: UInt32) {
        let time = up()
        lock.withLock { tally["\(kind) \(type)", default: 0] += 1 }
        // The input events' notifications (710 to 738) are logged without their bytes, which could hold a key.
        let bytes = (710...738).contains(type) ? "-" : hex(data, Int(length))
        Log.line("\(kind) \(type) \(length) \(bytes)" + decode(type, data, Int(length)), at: time)
    }

    static let process: Sky.NotifyProc = { type, data, length, _ in
        record("ws", UInt32(bitPattern: type), data, length)
    }
    static let connection: Sky.ConnectionProc = { type, data, length, _, _ in record("wsc", type, data, length) }

    static func listen() {
        if let register = Sky.registerNotifyProc {
            let start = up()
            let refused = options.types.filter { register(process, $0, nil) != 0 }
            Log.line(String(format: "ws: registered %d of process types %d...%d in %.0fms; refused: %@",
                            options.types.count - refused.count, options.types.lowerBound,
                            options.types.upperBound, (up() - start) * 1000, ranges(refused) as NSString))
        }
        if let register = Sky.registerConnectionNotifyProc {
            let start = up()
            let types = options.connectionTypes
            let refused = types.filter { register(cid, connection, $0, nil) != 0 }
            Log.line(String(format: "wsc: registered %d of connection types %d...%d on connection %d in %.0fms; "
                            + "refused: %@", types.count - refused.count, types.lowerBound, types.upperBound, cid,
                            (up() - start) * 1000, ranges(refused) as NSString))
        }
    }

    /// Asks for the per-window notifications (800 to 816, 912, 913) of `windows`, which replace the last set: all
    /// but the Window Server's cursor, which moves with the pointer.
    static func request(_ windows: [Watched]) {
        guard let request = Sky.requestNotificationsForWindows else { return }
        let list = Array(windows.filter { !$0.isCursor }.map(\.id).prefix(1024))
        let error = list.withUnsafeBufferPointer { request(cid, $0.baseAddress, Int32($0.count)) }
        Log.line("ws: requested window notifications for \(list.count) windows, error \(error)")
    }

    static func ranges(_ values: [Int32]) -> String {
        guard var low = values.first else { return "none" }
        var high = low
        var parts: [String] = []
        for value in values.dropFirst() {
            if value == high + 1 {
                high = value
                continue
            }
            parts.append(low == high ? "\(low)" : "\(low)-\(high)")
            low = value
            high = value
        }
        parts.append(low == high ? "\(low)" : "\(low)-\(high)")
        return parts.joined(separator: ",")
    }
}

// MARK: - Darwin, distributed, coordinated and workspace notifications

/// The Darwin notification names WindowManager, the Dock, MenuBarAgent, WindowManager.framework,
/// WindowManagement.framework and SkyLight carry (`strings`, `dyld_info -section`), less entitlements, queue
/// labels and defaults keys.
let darwinNames = """
    com.apple.appkit.FullScreen.TileResizeFailure com.apple.apps.launcher com.apple.aquaappearancehelper
    com.apple.backup.launcher com.apple.CoreAnimation.RenderImage com.apple.CoreAnimation.RenderSurface
    com.apple.CoreGraphics com.apple.coregraphics.eventTapAdded com.apple.coregraphics.eventTapRemoved
    com.apple.coregraphics.GUIConsoleSessionChanged com.apple.coregraphics.GUISessionUserChanged
    com.apple.CoreGraphics.RemoteContexts com.apple.coreprocesses.primary-connection com.apple.desktop.ready
    com.apple.display.presets com.apple.display.reconfig com.apple.dock com.apple.dock.add-item
    com.apple.dock.animation com.apple.dock.appstore com.apple.dock.autohide com.apple.dock.bounce-app-tile
    com.apple.dock.cas com.apple.dock.controls com.apple.dock.desktoppicture com.apple.dock.drag.ended
    com.apple.dock.drag.started com.apple.dock.extra com.apple.dock.fullscreen com.apple.dock.helper
    com.apple.dock.hotcorner.updated com.apple.dock.iconcache com.apple.dock.notificationcenter com.apple.dock.ppt
    com.apple.dock.prefchanged com.apple.dock.server com.apple.dock.sidecar com.apple.dock.spaces
    com.apple.dock.spotlight com.apple.dock.windowdrag.ended com.apple.dock.windowdrag.started com.apple.DockPPT
    com.apple.DownloadFileChanged com.apple.DownloadFileFinished com.apple.expose.awake com.apple.expose.front.awake
    com.apple.exposelauncher com.apple.eyecandy.analytics com.apple.finder
    com.apple.HIToolbox.beginMenuTrackingNotification com.apple.HIToolbox.cancelMenuTrackingNotification
    com.apple.HIToolbox.endMenuTrackingNotification com.apple.hmd.deinitialize com.apple.iohid
    com.apple.launchpad.toggle com.apple.LaunchServices.applicationRegistered com.apple.mouse.doubleClickThreshold
    com.apple.notification.exdisplaypipe com.apple.notificationcenterui com.apple.PKGCore
    com.apple.runtime-issues com.apple.screen_watcher_notification com.apple.screenIsLocked com.apple.screenIsUnlocked
    com.apple.screensaver.action com.apple.selectivesharing com.apple.selectivesharing.session_system
    com.apple.selectivesharing.system com.apple.showdesktop.awake com.apple.siri.launcher com.apple.skylight
    com.apple.SkyLight com.apple.skylight.AppearanceTransition com.apple.skylight.device-set
    com.apple.SkyLight.display.events com.apple.SkyLight.DisplayPresent com.apple.skylight.dw
    com.apple.skylight.elsewhere com.apple.skylight.elsewhere.server com.apple.SkyLight.gamepolicy
    com.apple.skylight.HitchesTailspinRequest com.apple.SkyLight.HMD com.apple.SkyLight.iopm com.apple.SkyLight.legacy
    com.apple.skylight.LSNotifications com.apple.SkyLight.PKGCoreUI com.apple.skylight.powerdaemon.init
    com.apple.skylight.prefs.update com.apple.skylight.prefs.watch com.apple.SkyLight.processes
    com.apple.SkyLight.SelectiveSharing.manager com.apple.SkyLight.SLWindowMirroringShieldWindowChanged
    com.apple.skylight.stats com.apple.SkyLight.SystemStatusCoalescing com.apple.skylight.telemetry
    com.apple.SkyLight.windowDrag com.apple.skylight.windowmirroring com.apple.spaces com.apple.SpacesTouchBarAgent
    com.apple.spotlight com.apple.springing.delay com.apple.springing.enabled com.apple.springing.prefchanged
    com.apple.swipescrolldirection com.apple.system.loginwindow.logoutNoReturn
    com.apple.system.sessionagent.sessionstatechanged com.apple.systemappearance com.apple.SystemGestures
    com.apple.trackpad.fourFingerHorizSwipeGesture com.apple.trackpad.threeFingerHorizSwipeGesture
    com.apple.usernoted.dock com.apple.wallpaper com.apple.wallpaper.agent com.apple.window_proxies
    com.apple.windowmanagement com.apple.windowmanager com.apple.WindowManager com.apple.WindowManager.analytics
    com.apple.windowmanager.app-service com.apple.WindowManager.controls com.apple.windowmanager.external
    com.apple.windowmanager.horizontalEdgeShow com.apple.windowmanager.persistence com.apple.windowmanager.server
    com.apple.windowmanager.stagemanager com.apple.WindowManager.StageManagerEnablement
    com.apple.windowmanager.systemGesture com.apple.windowmanager.SystemUIModeMonitor com.apple.windowserver
    com.apple.WindowServer com.apple.windowserver.active com.apple.WindowServer.CGSWindow
    com.apple.windowserver.displayarrangement.v4 com.apple.windowserver.displays com.apple.windowserver.performance
    com.apple.windowserver.session com.apple.windowserver.session.check-in com.apple.windowserver.session.console.change
    com.apple.windowserver.session.display.change com.apple.windowserver.session.menubar.report
    com.apple.windowserver.session.spaces.fullscreen.begin com.apple.windowserver.session.spaces.fullscreen.end
    com.apple.windowserver.session.spaces.user.usage-change com.apple.windowserver.spaces.tile
    com.apple.windowserver.throttling.counts com.apple.windowserver.watchdog com.apple.workspaces.awake
    com.apple.ec.appearance com.apple.ec.Dock.appExposeShown com.apple.ec.Dock.desktopShown
    com.apple.ec.MissionControl.preferences com.apple.ec.MissionControl.shown com.apple.ec.WindowManager.preferences
    com.apple.ec.WindowManager.stageManagerDesktopShown com.apple.ec.WindowManager.stageManagerStripRevealed
    com.apple.ec.MenuBar.revealed com.apple.ec.MenuBar.menu.opened com.apple.menubar com.apple.MenuBar
    com.apple.MenuBar.BackgroundAnimation com.apple.MenuBarAgent com.apple.sessionagent.screenLockUIIsHidden
    com.apple.sessionagent.screenLockUIIsShowing com.apple.sessionagent.screenLockUIIsShown com.apple.controlcenter
    """.split(whereSeparator: \.isWhitespace).map(String.init)

/// Distributed notification names found in the same binaries. The observer for every name gets them too, where
/// macOS delivers notifications of any name, so a pair of lines says it does.
let distributedNames = [
    "AppleInterfaceMenuBarHidingChangedNotification", "AppleInterfaceThemeChangedNotification",
    "ApplePrivateInterfaceThemeChangedNotification", "com.apple.HIToolbox.beginMenuTrackingNotification",
    "com.apple.HIToolbox.endMenuTrackingNotification", "com.apple.HIToolbox.cancelMenuTrackingNotification",
    "com.apple.expose.awake", "com.apple.expose.front.awake", "com.apple.showdesktop.awake",
    "com.apple.workspaces.awake", "com.apple.dock.spaces", "com.apple.spaces", "com.apple.desktop.ready",
    "SwipeScrollDirectionDidChangeNotification", "com.apple.ec.MissionControl.shown",
    "com.apple.ec.MenuBar.revealed",
]

final class Observers: NSObject, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [Int32: String] = [:]
    private var tally: [String: Int] = [:]
    var counts: [String: Int] { lock.withLock { tally } }

    func count(_ key: String) { lock.withLock { tally[key, default: 0] += 1 } }

    func listen() {
        let queue = DispatchQueue(label: "darwin", qos: .userInteractive)
        var refused: [String] = []
        for name in darwinNames {
            var token: Int32 = 0
            let status = notify_register_dispatch(name, &token, queue) { [weak self] token in
                let time = up()
                guard let self else { return }
                let name = self.lock.withLock { self.tokens[token] } ?? "?"
                var state: UInt64 = 0
                notify_get_state(token, &state)
                self.count("darwin \(name)")
                Log.line("darwin \(name) state \(state)", at: time)
            }
            if status == NOTIFY_STATUS_OK { lock.withLock { tokens[token] = name } } else { refused.append(name) }
        }
        Log.line("darwin: registered \(darwinNames.count - refused.count) of \(darwinNames.count) names"
                 + (refused.isEmpty ? "" : "; refused \(refused.joined(separator: " "))"))

        let distributed = DistributedNotificationCenter.default()
        distributed.suspended = false
        distributed.addObserver(self, selector: #selector(anyDistributed(_:)), name: nil, object: nil,
                                suspensionBehavior: .deliverImmediately)
        for name in distributedNames {
            distributed.addObserver(self, selector: #selector(namedDistributed(_:)), name: Notification.Name(name),
                                    object: nil, suspensionBehavior: .deliverImmediately)
        }
        Log.line("dist: observing every name, and \(distributedNames.count) by name")

        if let center = Sky.coordinatedCenter?()?.takeUnretainedValue() {
            center.addObserver(self, selector: #selector(coordinated(_:)), name: nil, object: nil)
            Log.line("coord: observing SkyLight's coordinated local notification center, every name")
        } else {
            Log.line("coord: no SLSCoordinatedLocalNotificationCenter")
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(workspace(_:)), name: nil,
                                                          object: nil)
    }

    @objc func anyDistributed(_ note: Notification) { distributed("dist", note) }
    @objc func namedDistributed(_ note: Notification) { distributed("dist-named", note) }
    private func distributed(_ kind: String, _ note: Notification) {
        let time = up()
        count("\(kind) \(note.name.rawValue)")
        let object = (note.object as? String).map { " object \($0)" } ?? ""
        Log.line("\(kind) \(note.name.rawValue)\(object)", at: time)
    }
    @objc func coordinated(_ note: Notification) {
        let time = up()
        count("coord \(note.name.rawValue)")
        Log.line("coord \(note.name.rawValue)" + (note.userInfo.map { " " + oneLine($0) } ?? ""), at: time)
    }
    @objc func workspace(_ note: Notification) {
        let time = up()
        count("workspace \(note.name.rawValue)")
        Log.line("workspace \(note.name.rawValue)", at: time)
    }
}

// MARK: - Windows to poll

/// The windows WindowManager, MenuBarAgent, the Dock and the Window Server own, from the window list every 100ms on
/// a thread of its own (a read costs about 2ms).
struct Watched: Equatable {
    let id: UInt32
    let owner: String
    let layer: Int
    let onScreen: Bool
    var label: String { "win #\(id) \"\(owner)\" layer \(layer)" }
    /// The Window Server's window 2, the pointer, which moves with it.
    var isCursor: Bool { owner == "Window Server" && id == 2 }
    /// Polled every period: those on screen, but the cursor and the Window Server's below layer 0 (the desktop's).
    var isFast: Bool { onScreen && !isCursor && !(owner == "Window Server" && layer < 0) }
}

final class WindowSet: @unchecked Sendable {
    private let lock = NSLock()
    private var windows: [Watched] = []
    private let owners = ["WindowManager", "MenuBarAgent", "Dock", "Window Server"]

    var current: [Watched] { lock.withLock { windows } }

    func refresh() -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        let found = list.compactMap { info -> Watched? in
            guard let owner = info[kCGWindowOwnerName as String] as? String, owners.contains(owner),
                  let id = info[kCGWindowNumber as String] as? Int else { return nil }
            return Watched(id: UInt32(id), owner: owner, layer: info[kCGWindowLayer as String] as? Int ?? 0,
                           onScreen: info[kCGWindowIsOnscreen as String] as? Bool ?? false)
        }.sorted { $0.id < $1.id }
        return lock.withLock {
            guard found != windows else { return false }
            windows = found
            return true
        }
    }
}

// MARK: - Process activity

/// A process's or a thread's CPU bursts, sampled each poll: a burst starts at the poll that sees its CPU time move
/// and ends once it has been still for 10ms; it's logged then, stamped at its start.
struct Burst {
    let who: String
    var last: UInt64?
    var start: Double?
    var lastMove = 0.0
    var used: UInt64 = 0

    mutating func sample(_ total: UInt64, at time: Double, nanosPerUnit: Double) {
        defer { last = total }
        guard let last else { return }
        if total > last {
            if start == nil {
                start = time
                used = 0
            }
            used += total - last
            lastMove = time
        } else if let begun = start, time - lastMove >= 0.010 {
            Log.line(String(format: "cpu %@ burst %.1fms %.2fms CPU", who as NSString, (lastMove - begun) * 1000,
                            Double(used) * nanosPerUnit / 1e6), at: begun)
            start = nil
        }
    }
}

func pid(named name: String) -> pid_t? {
    var pids = [pid_t](repeating: 0, count: 4096)
    let bytes = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    for pid in pids.prefix(Int(bytes)) where pid > 0 {
        guard proc_name(pid, &path, UInt32(path.count)) > 0 else { continue }
        if String(cString: path) == name { return pid }
    }
    return nil
}

/// A process's CPU time, in Mach ticks.
func cpuTicks(_ pid: pid_t) -> UInt64? {
    var info = rusage_info_v0()
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V0, $0) }
    }
    return status == 0 ? info.ri_user_time + info.ri_system_time : nil
}

/// The CPU time of a process's first thread, its main thread, in nanoseconds.
func mainThreadNanos(_ pid: pid_t) -> UInt64? {
    var threads = [UInt64](repeating: 0, count: 64)
    guard proc_pidinfo(pid, PROC_PIDLISTTHREADS, 0, &threads, Int32(threads.count * 8)) > 0 else { return nil }
    var info = proc_threadinfo()
    let size = Int32(MemoryLayout<proc_threadinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTHREADINFO, threads[0], &info, size) == size else { return nil }
    return info.pth_user_time + info.pth_system_time
}

// MARK: - The poll

/// Every period, the fast candidates: the alpha, transform and menu-bar reveal of each display's current space, of
/// the system spaces (type 3) WindowManager (`window-manager-<display>`), the menu bar (`menubar-<display>`) and the
/// Dock (`dock`) keep, and of any space that wasn't there at the start; each display's current space, whether it's
/// animating and its revealed menu bar; the windows on screen's transform and alpha; the screen update count; the
/// CPU bursts. The slow candidates, spread over `spread` periods so no period takes long: the spaces' and displays'
/// layout, every space's type, level, values and menu-bar visibility, the other spaces' alpha, transform and
/// reveal, every watched window's bounds, screen rect, level and workspace (or, off screen, its transform and
/// alpha), the status bar's metrics and the menu bar's override and privacy indicator inset. Only changes are
/// logged.
final class Poller: @unchecked Sendable {
    static let spread = 50
    /// 7 gives the desktops, 0xF the system spaces too.
    static let spaceMasks: [Int32] = [7, 0xF, 0x10007, 0x1000F]

    private var values: [String: String] = [:]
    private let windows: WindowSet
    private var displays: [(uuid: String, id: UInt32)] = []
    private var spaces: [UInt64] = []
    private var fastSpaces: Set<UInt64> = []
    /// Each space's `uuid` from its values, which names a system space.
    private var spaceNames: [UInt64: String] = [:]
    private var firstSpaces: Set<UInt64>?
    private var slowJobs: [(Double) -> Void] = []
    private var slowCursor = 0
    private var lastUpdates: UInt64 = 0
    private var bursts: [(pid: pid_t, burst: Burst, thread: Bool)] = []
    private let nanosPerTick: Double
    private var logging = false
    var cycles: [Double] = []
    var fastCycles: [Double] = []
    var longestGap = 0.0
    var changes = 0
    var running = true

    init(windows: WindowSet) {
        self.windows = windows
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        nanosPerTick = Double(timebase.numer) / Double(timebase.denom)
        for name in ["WindowManager", "MenuBarAgent", "Dock"] {
            guard let pid = pid(named: name) else {
                Log.line("cpu: no \(name)")
                continue
            }
            bursts.append((pid, Burst(who: name), false))
            if name == "WindowManager" { bursts.append((pid, Burst(who: "WindowManager-main-thread"), true)) }
        }
        Log.line("cpu: following " + bursts.map { "\($0.burst.who) pid \($0.pid)" }.joined(separator: ", "))
    }

    private func set(_ key: String, _ value: String, at time: Double) {
        let old = values[key]
        guard old != value else { return }
        values[key] = value
        guard let old, logging else { return }
        changes += 1
        Log.line("poll \(key) \(old) -> \(value)", at: time)
    }

    // MARK: Fast

    private func readDisplays(at time: Double) {
        if let active = Sky.getActiveSpace { set("active space", "\(active(cid))", at: time) }
        for display in displays {
            let key = "display \(display.uuid.prefix(8))"
            if let current = Sky.displayCurrentSpace {
                set("\(key) current space", "\(current(cid, display.uuid as CFString))", at: time)
            }
            if let animating = Sky.displayIsAnimating {
                set("\(key) animating", "\(animating(cid, display.uuid as CFString))", at: time)
            }
            if let bounds = Sky.revealedMenuBarBounds {
                set("\(key) revealed menubar", fmt(bounds(cid, display.id)), at: time)
            }
        }
    }

    private func readSpace(_ space: UInt64, at time: Double) {
        let key = "space \(space)"
        if let alpha = Sky.spaceGetAlpha { set("\(key) alpha", fmt(Double(alpha(cid, space))), at: time) }
        if let transform = Sky.spaceGetTransform {
            var error: Int32 = 0
            set("\(key) transform", fmt(transform(cid, space, &error)), at: time)
        }
        if let reveal = Sky.spaceMenuBarReveal { set("\(key) menubar reveal", fmt(reveal(space)), at: time) }
    }

    private func readWindow(_ window: Watched, at time: Double) {
        var transform = CGAffineTransform.identity
        if let get = Sky.windowTransform {
            let error = get(cid, window.id, &transform)
            set("\(window.label) transform", error == 0 ? fmt(transform) : "error \(error)", at: time)
        }
        var alpha: Float = 0
        if let get = Sky.windowAlpha {
            let error = get(cid, window.id, &alpha)
            set("\(window.label) alpha", error == 0 ? fmt(Double(alpha)) : "error \(error)", at: time)
        }
    }

    private func readUpdates(at time: Double) {
        guard let get = Sky.updateCount else { return }
        var count: UInt64 = 0
        var when = 0.0
        guard get(cid, &count, &when) == 0 else { return }
        if logging, lastUpdates != 0, count != lastUpdates {
            Log.line("upd \(count) +\(count &- lastUpdates)", at: time)
        }
        lastUpdates = count
    }

    private func readCPU(at time: Double) {
        for index in bursts.indices {
            let entry = bursts[index]
            if entry.thread {
                if let nanos = mainThreadNanos(entry.pid) {
                    bursts[index].burst.sample(nanos, at: time, nanosPerUnit: 1)
                }
            } else if let ticks = cpuTicks(entry.pid) {
                bursts[index].burst.sample(ticks, at: time, nanosPerUnit: nanosPerTick)
            }
        }
    }

    private func fast(at time: Double) {
        readDisplays(at: time)
        for space in spaces where fastSpaces.contains(space) { readSpace(space, at: time) }
        for window in windows.current where window.isFast { readWindow(window, at: time) }
        readUpdates(at: time)
        readCPU(at: time)
    }

    // MARK: Slow

    /// The displays and spaces, from the managed display spaces (whose digest is a value of its own) and from
    /// `SLSCopySpaces`, whose mask 0xF adds the system spaces (type 3) to the desktops.
    private func readLayout(at time: Double) {
        guard let copy = Sky.copyManagedDisplaySpaces,
              let list = copy(cid)?.takeRetainedValue() as? [[String: Any]] else { return }
        var digest: [String] = []
        var found: [(uuid: String, id: UInt32)] = []
        var current: Set<UInt64> = []
        for display in list {
            let uuid = display["Display Identifier"] as? String ?? "?"
            let space = (display["Current Space"] as? [String: Any])?["id64"] as? UInt64 ?? 0
            current.insert(space)
            let ids = (display["Spaces"] as? [[String: Any]] ?? []).map { "\($0["id64"] as? UInt64 ?? 0)" }
            digest.append("\(uuid.prefix(8)) current \(space) spaces \(ids.joined(separator: ","))")
            found.append((uuid, displayID(uuid)))
        }
        set("managed display spaces", digest.joined(separator: " | "), at: time)
        displays = found
        var all = current
        for mask in Poller.spaceMasks {
            let ids = (Sky.copySpaces?(cid, mask)?.takeRetainedValue() as? [NSNumber] ?? []).map(\.uint64Value)
            set("spaces mask \(String(mask, radix: 16))", ids.sorted().map(String.init).joined(separator: ","),
                at: time)
            all.formUnion(ids)
        }
        spaces = all.sorted()
        if firstSpaces == nil { firstSpaces = all }
        let named = spaces.filter { space in
            let name = spaceNames[space] ?? ""
            return name.hasPrefix("window-manager-") || name.hasPrefix("menubar-") || name == "dock"
        }
        fastSpaces = current.union(named).union(all.subtracting(firstSpaces ?? []))
    }

    private func displayID(_ uuid: String) -> UInt32 {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        for id in ids.prefix(Int(count)) {
            guard let cf = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { continue }
            if (CFUUIDCreateString(nil, cf) as String).caseInsensitiveCompare(uuid) == .orderedSame { return id }
        }
        return uuid == "Main" ? CGMainDisplayID() : 0
    }

    private func readSpaceSlowly(_ space: UInt64, at time: Double) {
        let key = "space \(space)"
        if !fastSpaces.contains(space) { readSpace(space, at: time) }
        if let visible = Sky.menuBarVisibleOnSpace { set("\(key) menubar visible", "\(visible(cid, space))", at: time) }
        if let type = Sky.spaceGetType { set("\(key) type", "\(type(cid, space))", at: time) }
        if let level = Sky.spaceGetLevel { set("\(key) level", "\(level(cid, space))", at: time) }
        if let copy = Sky.spaceCopyValues {
            let values = copy(cid, space)?.takeRetainedValue()
            if let name = (values as? [String: Any])?["uuid"] as? String { spaceNames[space] = name }
            set("\(key) values", values.map { oneLine($0) } ?? "nil", at: time)
        }
    }

    private func readDisplaysSlowly(at time: Double) {
        for display in displays {
            let key = "display \(display.uuid.prefix(8))"
            if let override = Sky.menuBarVisibilityOverride {
                set("\(key) menubar override", "\(override(cid, display.id))", at: time)
            }
            if let inset = Sky.privacyIndicatorInset {
                set("\(key) privacy indicator inset", fmt(inset(display.id)), at: time)
            }
        }
        if let metrics = Sky.copyStatusBarMetrics {
            set("status bar metrics", metrics().map { oneLine($0.takeRetainedValue()) } ?? "nil", at: time)
        }
    }

    private func readWindowSlowly(_ window: Watched, at time: Double) {
        guard window.isFast else { return readWindow(window, at: time) }
        var rect = CGRect.zero
        if let get = Sky.screenRectForWindow, get(cid, window.id, &rect) == 0 {
            set("\(window.label) screen rect", fmt(rect), at: time)
        }
        if let get = Sky.windowBounds, get(cid, window.id, &rect) == 0 {
            set("\(window.label) bounds", fmt(rect), at: time)
        }
        var level: Int32 = 0
        if let get = Sky.windowLevel, get(cid, window.id, &level) == 0 {
            set("\(window.label) level", "\(level)", at: time)
        }
        var workspace: Int32 = 0
        if let get = Sky.windowWorkspace, get(cid, window.id, &workspace) == 0 {
            set("\(window.label) workspace", "\(workspace)", at: time)
        }
        if window.owner == "WindowManager", let copy = Sky.copySpacesForWindows {
            let ids = copy(cid, 0xF, [NSNumber(value: window.id)] as CFArray)?.takeRetainedValue() as? [NSNumber]
            set("\(window.label) spaces", (ids ?? []).map { "\($0)" }.joined(separator: ","), at: time)
        }
    }

    /// The next sweep's jobs, from the layout and windows as they stand.
    private func planSweep() -> [(Double) -> Void] {
        var jobs: [(Double) -> Void] = [{ self.readLayout(at: $0) }, { self.readDisplaysSlowly(at: $0) }]
        for space in spaces { jobs.append { self.readSpaceSlowly(space, at: $0) } }
        for window in windows.current where !window.isCursor { jobs.append { self.readWindowSlowly(window, at: $0) } }
        return jobs
    }

    /// This period's share of the slow jobs; a new sweep starts once the last is done.
    private func slow(at time: Double) {
        if slowCursor >= slowJobs.count {
            slowJobs = planSweep()
            slowCursor = 0
        }
        let share = (slowJobs.count + Poller.spread - 1) / Poller.spread
        let end = min(slowJobs.count, slowCursor + share)
        for job in slowJobs[slowCursor..<end] { job(time) }
        slowCursor = end
    }

    // MARK: Run

    /// Reads everything once, logging nothing, and lists it as `state` lines.
    func start() {
        let time = up()
        readLayout(at: time)
        for job in planSweep() { job(time) }
        readLayout(at: time)  // again, now the system spaces' names are known
        fast(at: time)
        for key in values.keys.sorted() { Log.line("state \(key) = \(values[key] ?? "")") }
        let fastWindows = windows.current.filter(\.isFast).map { "#\($0.id) \($0.owner)" }.joined(separator: ", ")
        Log.line("state: \(displays.count) displays, \(spaces.count) spaces, fast: "
                 + "\(spaces.filter(fastSpaces.contains).map(String.init).joined(separator: ",")); "
                 + "\(windows.current.count) windows, fast: \(fastWindows)")
    }

    func run(period: Double) {
        for index in bursts.indices { bursts[index].burst.last = nil }
        logging = true
        var next = up()
        var lastStart = next
        while running {
            let start = up()
            longestGap = max(longestGap, start - lastStart)
            lastStart = start
            fast(at: start)
            let fastEnd = up()
            slow(at: start)
            fastCycles.append(fastEnd - start)
            cycles.append(up() - start)
            next += period
            let wait = next - up()
            if wait > 0 { Thread.sleep(forTimeInterval: wait) } else { next = up() }
        }
    }
}

func stats(_ values: [Double]) -> String {
    guard !values.isEmpty else { return "none" }
    let sorted = values.sorted()
    let mean = values.reduce(0, +) / Double(values.count)
    return String(format: "%d, each %.3fms on average, %.3fms at the 95th percentile, %.3fms at most", values.count,
                  mean * 1000, sorted[Int(Double(sorted.count - 1) * 0.95)] * 1000, sorted[sorted.count - 1] * 1000)
}

/// What each candidate call costs, timed over 200 calls.
func measureCosts(windows: [Watched]) {
    func time(_ name: String, _ call: () -> Void) -> String {
        let start = up()
        for _ in 0..<200 { call() }
        return String(format: "%@ %.1fus", name as NSString, (up() - start) / 200 * 1e6)
    }
    var parts: [String] = []
    let space = Sky.getActiveSpace?(cid) ?? 0
    var transform = CGAffineTransform.identity
    var alpha: Float = 0
    var count: UInt64 = 0
    var when = 0.0
    if let get = Sky.getActiveSpace { parts.append(time("active space") { _ = get(cid) }) }
    if let get = Sky.spaceMenuBarReveal { parts.append(time("menubar reveal") { _ = get(space) }) }
    if let get = Sky.spaceGetTransform {
        var error: Int32 = 0
        parts.append(time("space transform") { _ = get(cid, space, &error) })
    }
    if let get = Sky.spaceGetAlpha { parts.append(time("space alpha") { _ = get(cid, space) }) }
    if let get = Sky.revealedMenuBarBounds {
        parts.append(time("revealed menubar") { _ = get(cid, CGMainDisplayID()) })
    }
    if let get = Sky.updateCount { parts.append(time("update count") { _ = get(cid, &count, &when) }) }
    let uuid = (Sky.copyManagedDisplaySpaces?(cid)?.takeRetainedValue() as? [[String: Any]])?.first?[
        "Display Identifier"] as? String ?? "Main"
    if let get = Sky.displayIsAnimating { parts.append(time("display animating") { _ = get(cid, uuid as CFString) }) }
    if let get = Sky.displayCurrentSpace {
        parts.append(time("display current space") { _ = get(cid, uuid as CFString) })
    }
    if let get = Sky.menuBarVisibleOnSpace { parts.append(time("menubar visible") { _ = get(cid, space) }) }
    if let get = Sky.spaceCopyValues { parts.append(time("space values") { _ = get(cid, space)?.release() }) }
    if let window = windows.first(where: \.isFast) {
        if let get = Sky.windowTransform {
            parts.append(time("window transform") { _ = get(cid, window.id, &transform) })
        }
        if let get = Sky.windowAlpha { parts.append(time("window alpha") { _ = get(cid, window.id, &alpha) }) }
    }
    if let get = Sky.copyStatusBarMetrics { parts.append(time("status bar metrics") { _ = get()?.release() }) }
    if let get = Sky.copyManagedDisplaySpaces {
        parts.append(time("managed display spaces") { _ = get(cid)?.release() })
    }
    parts.append(time("rusage") { _ = cpuTicks(getpid()) })
    parts.append(time("main thread info") { _ = mainThreadNanos(getpid()) })
    Log.line("cost: " + parts.joined(separator: ", "))
}

// MARK: - Run

Log.line("closesignal: connection \(cid), main display \(CGMainDisplayID()), fast poll every \(options.pollMs)ms, "
         + "slow ones spread over \(Poller.spread)" + (options.seconds.map { ", for \($0)s" } ?? ", until Ctrl+C"))

let windowSet = WindowSet()
_ = windowSet.refresh()
let poller = Poller(windows: windowSet)
poller.start()
measureCosts(windows: windowSet.current)

WindowServer.listen()
WindowServer.request(windowSet.current)
let observers = Observers()
observers.listen()
// Each function is looked up as it's first used, so only now are the missing all known.
if !Sky.missing.isEmpty { Log.line("missing: \(Sky.missing.joined(separator: " "))") }

let windowThread = Thread {
    while poller.running {
        Thread.sleep(forTimeInterval: 0.1)
        guard windowSet.refresh() else { continue }
        let list = windowSet.current
        Log.line("windows: now \(list.count) watched, fast: "
                 + list.filter(\.isFast).map { "#\($0.id) \($0.owner)" }.joined(separator: ", "))
        WindowServer.request(list)
    }
}
windowThread.qualityOfService = .utility
windowThread.start()

let pollThread = Thread { poller.run(period: options.pollMs / 1000) }
pollThread.qualityOfService = .userInteractive
pollThread.start()

let started = up()
func finish(_ why: String) -> Never {
    poller.running = false
    Thread.sleep(forTimeInterval: 0.05)
    Log.line("closesignal: ended \(why) after \(String(format: "%.1f", up() - started))s")
    Log.line("poll: \(stats(poller.cycles)); the fast part of each \(stats(poller.fastCycles))")
    Log.line(String(format: "poll: longest gap %.1fms, %d changes logged", poller.longestGap * 1000, poller.changes))
    let ws = WindowServer.counts.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }
    Log.line("ws: counts " + (ws.isEmpty ? "none" : ws.joined(separator: " ")))
    let other = observers.counts.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }
    Log.line("notifications: counts " + (other.isEmpty ? "none" : other.joined(separator: " | ")))
    exit(0)
}

var signalSources: [DispatchSourceSignal] = []
for signo in [SIGINT, SIGTERM, SIGHUP] {
    signal(signo, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: signo, queue: .main)
    source.setEventHandler { finish(signo == SIGINT ? "by Ctrl+C" : "by signal \(signo)") }
    source.resume()
    signalSources.append(source)
}
if let seconds = options.seconds {
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { finish("by its time") }
}
Log.line("closesignal: listening")
NSApplication.shared.run()
