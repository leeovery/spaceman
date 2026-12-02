<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="art/logo-dark.webp">
  <img src="art/logo-light.webp" alt="Spaceman" width="128">
</picture>

# Spaceman

**Names for your Mac's spaces, in the menu bar and in Mission Control.**

Lost track of what's on Desktop 3? Spaceman puts your own names on the Spaces Bar in Mission Control, and the labels move with the bar as it opens, closes and grows into thumbnails.

The same names sit in your menu bar, one box for each space in the colour you gave it, with the one you're on marked. Click a space to switch to it, or use a shortcut to go back to the last. The names stay with their spaces through reboots, reordering in Mission Control, and displays coming and going.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Swift](https://img.shields.io/badge/Swift-5-F05138.svg)](https://www.swift.org)
[![Platform: macOS 27](https://img.shields.io/badge/platform-macOS%2027-lightgrey.svg)](docs/README.md)

[Docs](docs/README.md) · [Mission Control labels](docs/mission-control-labels.md) · [Switching](docs/switching.md) · [Scripting](docs/scripting.md) · [Permissions](docs/permissions.md)

</div>

---

## Why Spaceman?

macOS calls every space "Desktop 1", "Desktop 2" and so on, and shows none of them in the menu bar.

- **Your names in Mission Control.** Each caption on the Spaces Bar shows the name you gave the space, in the
  colour you picked. A swipe on the trackpad moves the labels with your fingers. [Mission Control labels](docs/mission-control-labels.md)
- **See where you are at a glance.** The menu bar holds a box for each space, with the space you're on marked out.
  Each box shows a number, a name or both. [Menu bar](docs/menu-bar.md)
- **Names that stay put.** After a restart, macOS can give your spaces new identities, and Spaceman gives each name
  back to the space in the same place. [Names and colours](docs/names-and-colours.md)
- **Switch in one click.** Once the Mission Control shortcuts are on, click a box in the menu bar to go to that
  space. Control-Command-Delete takes you back to the one before. [Switching](docs/switching.md)
- **Script your spaces.** One `osascript` command takes you to the space named Mail, or prints the name of the space
  you're on. [Scripting](docs/scripting.md)
- **Built for several displays.** Each display gets a group in the menu bar and labels on its own Spaces Bar. You
  can also number the spaces on each display from 1. [Several displays](docs/displays.md)

Also: [a HUD as you switch](docs/switching.md) · [Control-Option-Command-N renames the space you're on](docs/names-and-colours.md) ·
[launch at login](docs/menu-bar.md)

## Install

Spaceman is built for macOS 27, and also runs on macOS 26.

```bash
brew install --cask leeovery/tools/spaceman
```

To remove it, run `brew uninstall --cask spaceman`. Add `--zap` to remove your names and settings too.

## Quick start

1. Open Spaceman, and allow Accessibility when macOS asks. On macOS 27, System Settings lists it as Device Control
   and Data Access.
2. Right-click the Spaceman icon in the menu bar, choose Preferences…, and name a few spaces in Spaces.
3. In Preferences → Switching, turn on "Show space names in Mission Control". If macOS asks for Screen Recording,
   allow it or decline: the labels work either way.
4. Open Mission Control.

Your names now cover the captions on the Spaces Bar. To switch by clicking, turn on the Mission Control shortcuts
first: [Switching](docs/switching.md) shows how.

## Questions you may have

- **Do I have to turn off SIP?** No. The labels are windows Spaceman draws over Mission Control, and Spaceman
  changes nothing in macOS. [Mission Control labels](docs/mission-control-labels.md)
- **Which permissions does it need, and why?** Accessibility, to switch spaces and read the Spaces Bar. macOS 27
  lists it as Device Control and Data Access. Automation of System Events presses the switching shortcuts, and
  Screen Recording is optional. [Permissions](docs/permissions.md)
- **Does it work on macOS 26?** Yes. There the labels sit over the Dock's Spaces Bar, and can match the captions
  macOS draws. [Mission Control labels](docs/mission-control-labels.md)
- **Why does switching by number do nothing?** Spaceman presses the macOS shortcut "Switch to Desktop N", and macOS
  ships most of those turned off. Turn them on in System Settings. [Troubleshooting](docs/troubleshooting.md)
- **Why isn't it in the App Store?** Spaceman reads your spaces through private Core Graphics calls, and switches
  through System Events. The App Store's sandbox allows neither.

## Where next

- [The docs](docs/README.md): a page for each question, grouped by what you came to do.
- [Names and colours](docs/names-and-colours.md): naming spaces, and how the names last.
- [Troubleshooting](docs/troubleshooting.md): what to do when labels, switching or names don't work.

To build Spaceman or run its tests, see [Contributing](CONTRIBUTING.md).

## Credits

Spaceman builds on the work of [Sasindu Jayasinghe](https://github.com/Jaysce/Spaceman) and
[René Uittenbogaard](https://github.com/ruittenb/Spaceman), and on [WhichSpace](https://github.com/gechr/WhichSpace).
Instant switching uses code from [iss](https://github.com/joshuarli/iss) and
[FasterSwiper](https://github.com/mgbowen/FasterSwiper). Spaceman also uses
[LaunchAtLogin](https://github.com/sindresorhus/LaunchAtLogin) and
[KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts).

## License

MIT. See [LICENSE](LICENSE).
