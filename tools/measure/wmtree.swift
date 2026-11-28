// Prints WindowManager's and the Dock's accessibility trees: role, subrole, identifier, title/description, frame.
// Read-only: touches neither the pointer nor the keyboard. Usage: wmtree [maxDepth]
import AppKit
import ApplicationServices

let maxDepth = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 6 : 6
func attr(_ e: AXUIElement, _ n: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil
}
func frame(_ e: AXUIElement) -> String {
    var p = CGPoint.zero, s = CGSize.zero
    if let pv = attr(e, kAXPositionAttribute) { AXValueGetValue(pv as! AXValue, .cgPoint, &p) }
    if let sv = attr(e, kAXSizeAttribute) { AXValueGetValue(sv as! AXValue, .cgSize, &s) }
    return String(format: "%.1f,%.1f %.1fx%.1f", p.x, p.y, s.width, s.height)
}
func dump(_ e: AXUIElement, _ depth: Int) {
    let role = attr(e, kAXRoleAttribute) as? String ?? "?"
    let sub = attr(e, kAXSubroleAttribute) as? String ?? ""
    let ident = attr(e, kAXIdentifierAttribute) as? String ?? ""
    let title = attr(e, kAXTitleAttribute) as? String ?? ""
    let desc = attr(e, kAXDescriptionAttribute) as? String ?? ""
    let kids = attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
    print(String(repeating: "  ", count: depth)
          + "\(role) \(sub) id=\(ident) title=\(title) desc=\(desc) [\(frame(e))] kids=\(kids.count)")
    if depth < maxDepth { for k in kids.prefix(40) { dump(k, depth + 1) } }
}
guard AXIsProcessTrusted() else { print("no accessibility access"); exit(1) }
for bundle in ["com.apple.WindowManager", "com.apple.dock"] {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else {
        print("\(bundle): not running"); continue
    }
    print("== \(bundle) pid \(app.processIdentifier)")
    dump(AXUIElementCreateApplication(app.processIdentifier), 0)
}
