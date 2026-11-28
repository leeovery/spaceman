// Asks macOS for Screen Recording access for whatever app these tools run under, so it appears in System Settings.
import CoreGraphics
let allowed = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
print(allowed ? "allowed" : "not allowed: macOS has been asked to list this app under Screen Recording")
