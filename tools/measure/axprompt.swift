// Asks macOS for Accessibility access for whatever app these tools run under, so it appears in System Settings.
import ApplicationServices
let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
let trusted = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
print(trusted ? "trusted" : "not trusted: macOS has been asked to list this app under Accessibility")
