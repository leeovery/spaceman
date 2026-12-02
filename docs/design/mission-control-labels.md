# Mission Control Labels

## The Problem

macOS Mission Control displays spaces as "Desktop 1", "Desktop 2", etc. There is no way to rename these captions — not in System Settings, not via AppleScript, not through any public API. This has been the most-requested Mission Control feature since 2011, with thousands of votes in Apple Community threads. As of macOS 27, it remains unsupported.

## Strategies Considered

### 1. Native API

**Does not exist.** There is no public or private API to rename Mission Control captions.

The SkyLight framework has `SLSSpaceCopyName`, but it returns the space's UUID — the internal identifier macOS uses to track the space. There is no `SLSSpaceSetName`. Changing the UUID would break every link macOS keeps to that space.

The `com.apple.spaces.plist` file contains space UUIDs and visual order, but no user-facing name field. Adding one has no effect — Mission Control generates "Desktop N" labels at runtime based on position.

### 2. DYLD Injection

**Requires SIP disabled — ruled out.**

This approach loads a dylib into WindowManager (macOS 27) or Dock (older) to hook the label-drawing function and rewrite "Desktop 1" to a custom name. The labels are modified at the source — no overlay windows needed.

Tools using this approach:
- [spaces-renamer (Quelaan1)](https://github.com/Quelaan1/spaces-renamer) — modern fork for macOS 26/27

Requirements:
- System Integrity Protection disabled or reduced
- `arm64e_preview_abi` boot argument on Apple Silicon
- Both require Recovery Mode boot

Risks:
- macOS updates silently drop boot arguments
- Corrupt injector can require Recovery boot to fix
- Apple can close this loophole at any time

**Conclusion:** Unacceptable for a user-facing app. Users should not disable SIP.

### 3. Vision OCR + Screen Capture

**Ruled out as the way to find the captions.**

This approach captures the screen where Mission Control draws, uses Apple's Vision framework to locate "Desktop N" text via OCR, then draws overlay windows at those positions.

Tool using this approach:
- [MySpaces](https://github.com/jozeta/MySpaces)

Requirements:
- Screen Recording permission (in addition to Accessibility)
- Polls up to 60× per second against pixel fingerprint

**Conclusion:** Making Screen Recording a requirement is a significant privacy ask, and OCR is fragile: it depends on text recognition and pixel matching.

Spaceman still finds the captions through Accessibility, but on macOS 27 it asks for Screen Recording as an option. Accessibility reports where the bar ends up, never where it is mid-motion, so the labels move by a model measured from film. With Screen Recording granted:

- `BarWatcher.swift` streams the top 50 points of the screen while Mission Control is open;
- `NamesRowFinder.swift` finds the names row in each frame, from the captions' ink, with no OCR;
- `ScreenCorrection.swift` keeps the labels to it.

If Screen Recording is declined, the labels follow the model only. macOS reports the grant only to a relaunched app.

### 4. Menu Bar Only (No Mission Control)

**Does not solve the problem.**

Some apps show space names only in the menu bar, explicitly stating they cannot show labels in Mission Control.

- [Desktop Space Renamer](https://apps.apple.com/us/app/desktop-space-renamer/id6745852577) (App Store)

Their own description: "The small desktop labels don't appear in the Mission Control screen — Apple doesn't allow this."

### 5. Accessibility API + Overlay

**The least invasive approach.**

This is what many successful Mission Control labeling apps use:

1. Notice Mission Control opening, by polling or from the window server's events
2. Read thumbnail positions via the Accessibility tree
3. Draw click-through windows with custom labels over the captions

Tools using this approach:
- [ActiveSpace](https://github.com/PerpetualBeta/ActiveSpace)
- [SpaceNames](https://github.com/jrp-git/SpaceNames)
- [SpaceJump](https://www.getspacejump.com/) (commercial)
- [MacSpaceLabeler](https://github.com/JohnSparham/MacSpaceLabeler) (original, macOS 26)

Requirements:
- Accessibility permission only
- Works with SIP enabled
- No screen capture needed

## Noticing Mission Control

The public notifications stay silent when Mission Control opens or closes. Tested on macOS 27:

- AXObserver notifications (AXCreated, AXUIElementDestroyed, AXFocusedUIElementChanged)
- Dock Expose notifications (AXExposeShowAllWindows, AXExposeShowDesktop, AXExposeExit)
- Distributed/Darwin notifications (com.apple.expose.awake, etc.)

The window server does announce it, through a private notification registered with SkyLight's `SLSRegisterNotifyProc` (`WindowServerEvents.swift`). SIP can stay on.

- **macOS 27:** event 1508 comes on every open and every close. It has been filmed for `open -a`, Ctrl+Up and a trackpad swipe.
- **macOS 26:** 1327 marks the start and 1328 the end.

Polling is the safety net. While the labels are on and Mission Control is closed, Spaceman looks for the bar every 50ms (`missionControlPollMs` in the defaults, at least 16). On macOS 26, where the events announce every way of opening, the poll drops to once a second. On macOS 27 a hot corner's open hasn't been filmed, so the poll stays at 50ms. Once Mission Control is open, the labels follow the display's refresh instead.

## How It Works

### Accessibility Tree Structure

**macOS 27+:** The Spaces Bar lives in `com.apple.WindowManager`:

```
AXApplication "WindowManager"
  # one per display
  AXGroup id=mc.display
    AXGroup "Spaces Bar" id=mc.spaces
      AXList id=mc.spaces.list
        # one per space
        AXButton "Desktop 1"
```

**macOS 26 and earlier:** The Spaces Bar was in `com.apple.dock` under a "Mission Control" AXGroup.

### Overlay Windows

```swift
let saver = CGWindowLevelForKey(.screenSaverWindow)
level = NSWindow.Level(rawValue: Int(saver) + 1)
ignoresMouseEvents = true
collectionBehavior = [
    .canJoinAllSpaces, .stationary,
    .ignoresCycle, .fullScreenAuxiliary,
]
```

### Coordinate Conversion

AX coordinates have origin at top-left of primary display. AppKit has origin at bottom-left, so a y flips against the primary display's top (`BarLayout.axFrame(of:)`):

```swift
let primary = NSScreen.screens.first
let primaryTop = primary?.frame.maxY ?? 0
let axY = primaryTop - appKitY
```

### macOS 27 Quirk

The AX "position" of each Spaces Bar button is the thumbnail's CENTER, not top-left. The caption sits ~53pt below this center (`WindowManagerGeometry.captionDrop`).

## Conclusion

To show custom space names in Mission Control without disabling SIP, there is one approach: **read the Accessibility tree, and draw overlay windows.**

Accessibility is the one permission the labels need, the same one Spaceman already needs for space switching. On macOS 27, Screen Recording is an option that keeps the moving labels on the bar, never a requirement. On macOS 26, the native look also needs Screen Recording.

## Implementation

Spaceman's implementation: `Spaceman/MissionControl/`, starting at `MissionControlLabels.swift`. How the labels move on macOS 27, and what was measured to model it, is in `CLAUDE.md` and `tools/measure/notes/macos27-bar.md`.

Adapted from ActiveSpace, which credits MacSpaceLabeler.

## References

- [ActiveSpace](https://github.com/PerpetualBeta/ActiveSpace)
- [SpaceNames](https://github.com/jrp-git/SpaceNames)
- [MacSpaceLabeler](https://github.com/JohnSparham/MacSpaceLabeler)
- [MySpaces](https://github.com/jozeta/MySpaces)
- [spaces-renamer](https://github.com/Quelaan1/spaces-renamer)
- [SpaceJump](https://www.getspacejump.com/)
- [DYLD injection deep dive](https://theevilbit.github.io/posts/dyld_insert_libraries_dylib_injection_in_macos_osx_deep_dive/)
- [MIP - Managed Injection Platform](https://github.com/LIJI32/MIP)
