// Lists the displays Core Graphics, AppKit and ScreenCaptureKit each report, before and after connecting as an app.
// Read-only.
import AppKit
import ScreenCaptureKit

var ids = [CGDirectDisplayID](repeating: 0, count: 8)
var n: UInt32 = 0
print("before app: err", CGGetActiveDisplayList(8, &ids, &n).rawValue, "n", n)
_ = NSApplication.shared
print("screens", NSScreen.screens.map { "\($0.frame)" })
print("after app: err", CGGetActiveDisplayList(8, &ids, &n).rawValue, "n", n)
print("online err", CGGetOnlineDisplayList(8, &ids, &n).rawValue, "n", n)
let sem = DispatchSemaphore(value: 0)
SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { c, e in
    print("sc displays", c?.displays.map { "\($0.displayID) \($0.frame)" } ?? [], e as Any)
    sem.signal()
}
sem.wait()
