# Contributing to Spaceman

Spaceman is Swift and SwiftUI, built from `Spaceman.xcodeproj`. Xcode fetches its two Swift packages, KeyboardShortcuts
and LaunchAtLogin-Modern, on the first build. macOS 27 is the system that matters. The code still carries the path for
macOS 26, where the labels sit over the Dock. Keep that path compiling, and its tests passing.

## Building and testing

Open `Spaceman.xcodeproj` in Xcode and run the Spaceman scheme, or run the tests from the terminal:

```bash
xcodebuild test \
  -project Spaceman.xcodeproj \
  -scheme Spaceman \
  -destination platform=macOS
```

To run one test class while you work, add `-only-testing:SpacemanTests/<Class>`. Run the whole suite before you open
a pull request.

The tests run in a Debug build, with the bundle ID `com.leeovery.Spaceman.debug`. The installed app has the bundle ID
`com.leeovery.Spaceman`. Keep the two apart. A test build with the app's ID is signed differently, and macOS then
turns off Accessibility for the installed app each time the tests run.

## Code style

- **No `.swift` line over 120 characters.** SwiftLint flags them, through `.swiftlint.yml`.
- **Private Core Graphics APIs:** the app calls `CGSCopyManagedDisplaySpaces` and `_CGSDefaultConnection` through
  `Spaceman-Bridging-Header.h`. They have no public documentation.
- **SourceKit errors** on those APIs, and on types across modules, are false positives: xcodebuild compiles them. Leave
  them be.

## Where things are

| What | Where |
|---|---|
| The app | `Spaceman/` |
| Mission Control labels | `Spaceman/MissionControl/` |
| How the labels work | [The design note](docs/design/mission-control-labels.md) |
| Measuring tools | [`tools/measure/`](tools/measure/README.md) |
| What was measured | `tools/measure/notes/` |
| Docs for people using Spaceman | [docs](docs/README.md) |

The design note covers the approaches tried for labels in Mission Control, and why Spaceman reads Accessibility and
draws windows over the bar. The measuring tools film and measure Mission Control on macOS 27. `film27` and `look27`
take over the pointer and Mission Control while they run, so save your work and keep your hands off the Mac.

Before you change how Spaceman stores space names, read the section on space names in `CLAUDE.md`. A mistake there
loses names, and shows only after a reboot, a sleep or a change of displays.
