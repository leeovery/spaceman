# Spaceman

A macOS menu bar app that shows your Spaces, lets you name them, and puts those names on the Spaces Bar in
Mission Control in place of "Desktop 1", "Desktop 2" and so on.

This is a personal fork of [ruittenb/Spaceman](https://github.com/ruittenb/Spaceman), reshaped for one Mac. It
is for macOS 27 and later.

## What it does

- **Menu bar icon.** One box per space, showing its number or name, with the current space marked.
- **Names and colours.** Name and colour each space in Preferences → Spaces, or rename the current one with a
  shortcut. The names survive reboots, reordering in Mission Control, and displays coming and going.
- **Mission Control labels.** Each space's name replaces "Desktop N" on the Spaces Bar. The labels show in
  space colours, or in the native look, which matches macOS's own captions on the row of names and under
  thumbnails shown at full size. They follow the bar as it opens, closes, is swiped and grows.
- **Switching.** Click a space in the menu or menu bar, or use the shortcuts, to switch smoothly, fast or
  instantly.

## Installing

```sh
brew install --cask leeovery/tools/spaceman
```

## Setup

Spaceman needs these, all in System Settings → Privacy & Security:

1. **Device Control and Data Access** (the Accessibility permission): for switching spaces and reading the
   Spaces Bar.
2. **Screen & System Audio Recording** (with the Native look label style): for drawing the labels to match the
   native captions.
3. **Automation:** for switching spaces through System Events.

Switching to a space by number also needs its shortcut turned on in System Settings → Keyboard → Keyboard
Shortcuts → Mission Control: "Switch to Desktop N" for each space, and "Move left/right a space".

## How the labels work

macOS has no way to rename Mission Control's captions, public or private: it makes "Desktop N" from each
space's position as it draws. So Spaceman reads where each caption sits through Accessibility, and draws its
own label over it, in a window that lets clicks through.

Accessibility reports where the bar ends up, not where it is on the way, so the labels move on timings
measured from film. For the native look, Spaceman captures the bar once it is at rest and draws each name on a
matching patch of it.

Two other ways were ruled out. Changing the captions inside macOS's own process needs System Integrity
Protection turned off. Finding them by reading text off the screen needs Screen Recording for every style, and
breaks when a caption is misread.

The code is in `Spaceman/MissionControl/`, starting at `MissionControlLabels.swift`.

## Scripting

Spaceman answers AppleScript, so other tools can read and switch spaces:

```sh
osascript -e 'tell application "Spaceman" to get current space name'
osascript -e 'tell application "Spaceman" to get space names'
osascript -e 'tell application "Spaceman" to switch to space "Mail"'
osascript -e 'tell application "Spaceman" to switch to space 3 using instant'
osascript -e 'tell application "Spaceman" to switch back'
```

The full dictionary is in `Spaceman/Scriptable.sdef`: `refresh`, `open preferences`, `switch to space` (by
number or name, optionally `on display` and `using`), `switch left/right/up/down/back`, and the properties
`current space number`, `current space name`, `current display number`, `display count` and `space names`.

## Building

`scripts/build` builds Spaceman, signs it with the Developer ID that releases use, so macOS keeps its
permissions from build to build, and replaces the running copy in `/Applications`. Run the tests with:

```sh
xcodebuild test -project Spaceman.xcodeproj -scheme Spaceman -destination platform=macOS
```

The app uses private CoreGraphics and SkyLight calls, so it can't be sandboxed or shipped through the App
Store.

## Releasing

`./release` cuts a release with [mint](https://github.com/leeovery/mint): it runs the tests, writes the
notes, tags and pushes, and makes the GitHub release. Its hooks run press, which builds the app, signs it with
the Developer ID, notarises it, uploads the zip to the release and moves the Homebrew cask on. The first
release sets its version: `./release --set-version 2.0.0`.

## Credits

Spaceman was written by [Sasindu Jayasinghe](https://github.com/Jaysce/Spaceman) and
[René Uittenbogaard](https://github.com/ruittenb/Spaceman), with contributions from many others, and is based
on [WhichSpace](https://github.com/gechr/WhichSpace). Its instant switching uses code from
[iss](https://github.com/joshuarli/iss) and [FasterSwiper](https://github.com/mgbowen/FasterSwiper). It uses
[LaunchAtLogin](https://github.com/sindresorhus/LaunchAtLogin) and
[KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts). Its Mission Control labels are adapted
from [ActiveSpace](https://github.com/PerpetualBeta/ActiveSpace), which credits
[MacSpaceLabeler](https://github.com/JohnSparham/MacSpaceLabeler). MIT licensed; see [LICENSE](LICENSE).
