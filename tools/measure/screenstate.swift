// Says whether the main display is asleep and the screen locked. Read-only.
import CoreGraphics
import Foundation

let main = CGMainDisplayID()
let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
print("main", main, "asleep", CGDisplayIsAsleep(main) != 0, "active", CGDisplayIsActive(main) != 0,
      "online", CGDisplayIsOnline(main) != 0,
      "locked", session["CGSSessionScreenIsLocked"] as? Bool ?? false,
      "onConsole", session["kCGSSessionOnConsoleKey"] as? Bool ?? false)
