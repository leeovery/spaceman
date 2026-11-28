// A first look at macOS 27's Mission Control, through WindowManager's accessibility tree.
// Opens Mission Control, dumps WindowManager's tree, then checks whether a synthetic pointer move over the Spaces Bar
// makes it expand, sampling the bar's buttons every 50ms; closes with Escape and puts the pointer back.
// Every step is verified from the tree; anything unexpected closes Mission Control and stops.
import AppKit
import ApplicationServices

func up() -> Double { ProcessInfo.processInfo.systemUptime }
func mark(_ s: String) { print(String(format: "%.4f %@", up(), s)); fflush(stdout) }
func rest(_ s: Double) { usleep(UInt32(s * 1_000_000)) }
func move(_ x: CGFloat, _ y: CGFloat) {
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: x, y: y),
            mouseButton: .left)?.post(tap: .cghidEventTap)
}
func run(_ args: [String]) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: args[0]); p.arguments = Array(args.dropFirst())
    try? p.run(); p.waitUntilExit()
}
func escape() { run(["/usr/bin/osascript", "-e", "tell application \"System Events\" to key code 53"]) }
func attr(_ e: AXUIElement, _ n: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil
}
func kids(_ e: AXUIElement) -> [AXUIElement] { attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
func frame(_ e: AXUIElement) -> CGRect {
    var p = CGPoint.zero, s = CGSize.zero
    if let pv = attr(e, kAXPositionAttribute) { AXValueGetValue(pv as! AXValue, .cgPoint, &p) }
    if let sv = attr(e, kAXSizeAttribute) { AXValueGetValue(sv as! AXValue, .cgSize, &s) }
    return CGRect(origin: p, size: s)
}
func str(_ e: AXUIElement, _ n: String) -> String { attr(e, n) as? String ?? "" }
func dump(_ e: AXUIElement, _ depth: Int, max: Int) {
    let f = frame(e)
    print(String(repeating: "  ", count: depth) + "\(str(e, kAXRoleAttribute)) \(str(e, kAXSubroleAttribute)) "
          + "id=\(str(e, kAXIdentifierAttribute)) title=\(str(e, kAXTitleAttribute)) "
          + "desc=\(str(e, kAXDescriptionAttribute)) "
          + String(format: "[%.1f,%.1f %.1fx%.1f]", f.minX, f.minY, f.width, f.height) + " kids=\(kids(e).count)")
    if depth < max { for k in kids(e).prefix(30) { dump(k, depth + 1, max: max) } }
}
guard AXIsProcessTrusted(),
      let wmApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first
else { print("ABORT: no accessibility access or no WindowManager"); exit(1) }
let wm = AXUIElementCreateApplication(wmApp.processIdentifier)
func open() -> Bool { !kids(wm).isEmpty }
func find(_ e: AXUIElement, id: String, depth: Int = 0) -> [AXUIElement] {
    if str(e, kAXIdentifierAttribute) == id { return [e] }
    guard depth < 8 else { return [] }
    return kids(e).flatMap { find($0, id: id, depth: depth + 1) }
}
/// The main display's Spaces Bar buttons: within the main screen's 2560pt width.
func buttons() -> [CGRect] {
    find(wm, id: "mc.spaces.list").flatMap { kids($0) }
        .filter { str($0, kAXRoleAttribute) == "AXButton" }.map(frame)
        .filter { $0.midX > -600 && $0.midX < 3200 && $0.midY < 400 }
        .sorted { $0.minX < $1.minX }
}
func waitFor(_ what: String, seconds: Double, _ holds: () -> Bool) -> Bool {
    let end = up() + seconds
    while up() < end { if holds() { mark("ok: \(what)"); return true }; rest(0.05) }
    mark("FAILED: \(what)"); return false
}
let original = CGEvent(source: nil)?.location ?? CGPoint(x: 1280, y: 800)
func finish(_ code: Int32) -> Never {
    if open() { escape(); _ = waitFor("closed", seconds: 2) { !open() } }
    move(original.x, original.y); mark("done"); exit(code)
}
func describe(_ b: [CGRect]) -> String {
    let h = b.map(\.height).max() ?? 0
    return "\(b.count) buttons, tallest \(Int(h)), first " + (b.first.map { String(format: "%.0f,%.0f %.0fx%.0f",
        $0.minX, $0.minY, $0.width, $0.height) } ?? "-") + ", widths " + b.prefix(16).map { "\(Int($0.width))" }
        .joined(separator: ",")
}

if open() { print("ABORT: Mission Control already open"); exit(1) }
move(1280, 800); rest(0.3)
mark("open")
run(["/usr/bin/open", "-a", "Mission Control"])
guard waitFor("Mission Control open", seconds: 3, open) else { finish(1) }
rest(0.8)
mark("tree"); dump(wm, 0, max: 7)
mark("at rest: " + describe(buttons()))
// Hover the names row by a synthetic move, then look for the bar expanding.
mark("pointer to the names row (synthetic move)")
for i in 0...12 { move(1280, 800 - CGFloat(i) * 65.8); rest(0.02) }
move(1280, 15)
for _ in 0..<40 { mark("sample: " + describe(buttons())); rest(0.05) }
mark("pointer onto the thumbnails' row")
move(1280, 70)
for _ in 0..<20 { mark("sample: " + describe(buttons())); rest(0.05) }
mark("sweep right 400pt over 1s")
for i in 0...60 {
    move(1280 + CGFloat(i) * 400 / 60, 70)
    rest(1.0 / 60)
    if i % 6 == 0 { mark("sample: " + describe(buttons())) }
}
rest(0.5)
mark("expanded? " + describe(buttons()))
finish(0)
