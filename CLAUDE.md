# Spaceman

Spaceman is the person's own macOS menu bar app. It shows the Mac's spaces in the menu bar, names them, switches
between them, and on macOS 27 lays its own labels over Mission Control's Spaces Bar in place of "Desktop N". It is
Swift and SwiftUI, built from `Spaceman.xcodeproj`, whose two Swift packages, KeyboardShortcuts and
LaunchAtLogin-Modern, Xcode fetches on the first build. It ships as the Homebrew cask
`leeovery/tools/spaceman` with the bundle ID `com.leeovery.Spaceman`.

macOS 27 is the system that matters. The code still carries macOS 26's path, labels over the Dock's Spaces Bar: keep
it compiling and its tests green, and spend nothing improving it.

## Working on it

- **Tests:** `xcodebuild test -project Spaceman.xcodeproj -scheme Spaceman -destination platform=macOS`. Run the classes
  you changed with `-only-testing:SpacemanTests/<Class>`, and the whole suite once a PR is complete.
- **The test build's bundle ID** is `com.leeovery.Spaceman.debug`. Keep it apart from the app's: a test build carrying
  the app's ID, signed differently, makes macOS turn off the installed app's Accessibility permission every run.
  After a run, check no test copy is left running: `ps -axo pid,command | grep "[D]erivedData.*Spaceman.app"`.
- **Lines:** no `.swift` line over 120 characters, which SwiftLint flags (`.swiftlint.yml`).
- **Private APIs:** the app calls private Core Graphics functions (`CGSCopyManagedDisplaySpaces`,
  `_CGSDefaultConnection`) through `Spaceman-Bridging-Header.h`. SourceKit reports errors for them and for types across
  modules. They are false positives: xcodebuild compiles them. Don't "fix" them.

## Test builds

`scripts/build` builds Release, signs it with the Developer ID through `press sign --dev`, installs it over
`/Applications/Spaceman.app` and starts it. The signature stays the same from build to build, so macOS keeps
Spaceman's permissions.

- Run it yourself, with the sandbox off, once a change is merged and green. Ask first only where replacing the app the
  person is running carries a real risk. Afterwards, check the new process started.
- `brew reinstall --cask leeovery/tools/spaceman` puts the release back.
- Keep Spaceman running. The person uses it all day to switch spaces: quitting it to swap in a build is fine, but
  leaving it quit while you work is not.

## Releasing

mint and press release Spaceman together. mint versions, tags, writes the notes and makes the GitHub release; press
builds, signs, notarises, staples and ships. `.mint.toml`'s hooks join them:

1. **Before anything changes:** `press check`.
2. **Before the tag:** the tests, then `press run prepare`. That builds `scripts/bundle`'s unsigned universal Release
   build, signs, notarises and staples it, and keeps the zip.
3. **After the tag:** `press run publish` uploads the zip and moves the cask in `leeovery/homebrew-tools`, from
   `packaging/homebrew/spaceman.rb`. Then Homebrew upgrades Spaceman on this Mac.

- **press:** `.press.toml` holds press's side. Run `press agent` before changing how Spaceman builds, signs or ships.
- **The version** is `MARKETING_VERSION` in the Xcode project, which mint writes. `CURRENT_PROJECT_VERSION` follows it.
- **Entitlements:** `Spaceman/Spaceman.entitlements` holds the app's one entitlement,
  `com.apple.security.automation.apple-events`, for switching spaces through System Events. press checks that the
  signed app carries exactly that file's entitlements, so a new entitlement goes in that file.

## Releasing with mint

This repo releases with mint: `./release` runs `mint release` with the
flags you pass. Run `mint agent release` before releasing or suggesting a
release, and `mint agent` for mint's other guides.

The person releases this repo. When changes worth releasing have landed, say so and hand over
the release command. Release only when the person asks you to.

## Writing the docs

The README and `docs/` are written for Mac users who work across several spaces, often on more than one display.
They read on a phone, in the GitHub app, as often as at a desk. The tagline is settled, word for word: "Names for your
Mac's spaces, in the menu bar and in Mission Control." Every page follows these rules, and a reviewer checks them:

1. **One idea a sentence.** Fewer than 5% of a page's sentences run over 25 words.
2. **One topic a paragraph,** its point first, 3 to 5 sentences. No paragraph runs over 100 words.
3. **Example first, rule after.** Show the steps and what you'll see, then explain.
4. **No fact-chains.** Three or more items make a list. Conditions make an if-then table.
5. **Name the thing.** At most one "its" a sentence, and only for the subject. Repeat the noun rather than leave a
   pronoun to work out.
6. **No possessive chains.** One possessive a noun phrase, and under 1.5 per 100 words on a page. A single possessive
   that reads naturally ("the bar's motion") beats "the motion of the bar"; a verb ("the bar moves") beats both. Never
   drop the verb from a second clause. The limit is a ceiling, not a target.
7. **Plain words in their usual sense:** "if", not "where"; "only", not "alone"; "because" and "for example", not
   "as".
8. **One term, one meaning.** Each term is defined once, in `docs/glossary.md`, and never used for anything else.
9. **Headings that inform,** the first two words carrying it. H3 at most.
10. **The main path on the page.** Edge cases go one level down, in Reference or Troubleshooting, behind a clear link.
11. **Link to whole pages.** Never link to a heading in another file: the GitHub phone app opens such a link at the top
    of the page.
12. **Benefits first, and specific:** a number or something you'll see, never praise.
13. **"You" and the active voice.** Give a condition before the instruction it governs.

On a phone's width:

- **Code lines run 52 columns at most,** and a comment goes on a line of its own, above its command.
- **Tables run 4 columns at most,** with short cells.
- **No forced line breaks,** such as `<br>`.

A feature page runs 300 to 700 words, with headings no deeper than H2, in this order:

- **Title:** the benefit in your words, its first two words carrying it.
- **Opening:** 40 to 60 words on what it does for you and when you'd want it.
- **The moment:** one still or clip of the real app, with a one-line caption, once one exists in `art/`.
- **Try it:** two to four steps, before any rule. Spaceman is an app, so these are clicks and settings, with an
  `osascript` line only on the scripting page.
- **What happens:** 3 to 6 one-sentence bullets on what you'll notice.
- **Good to know:** 2 to 4 bullets of limits, costs and objections.
- **Reference:** a table of 8 rows at most, or links to the permissions and troubleshooting pages.
- **Related:** 2 or 3 links to other pages.

On every page:

- **Check every claim against the code,** and let the code win. Name a setting as Preferences shows it.
- **Nothing personal:** no account, email, machine name or token, and no other project of the person's. Use generic
  space names such as Mail, Code and Music.
- **Measure** every page with the readme-and-docs skill's script, and fix what it flags in the prose, never by bending
  prose to pass: `python3 -I ~/.claude/skills/readme-and-docs/scripts/measure.py --root .`

## Mission Control labels on macOS 27

On macOS 27 WindowManager draws the Spaces Bar. Its accessibility tree reports where the bar ends up, never where it is
mid-motion, so the labels move by a model measured from film: the fingers' progress through a swipe, then springs.
Where Screen Recording is granted, a stream of the top of the screen reads where the names row really is and keeps the
model to it.

- **The tracker:** `Spaceman/MissionControl/MissionControlLabels*.swift`, for readings, placement, drawing and the
  screen watch.
- **The motion:** `WindowManagerMotion.swift` and `BarMotion.swift` hold the measured springs and timings, and
  `MissionControlSwipeTracker.swift` the swipes.
- **The screen watch:** `BarWatcher.swift`, `NamesRowFinder.swift` and `ScreenCorrection.swift`.
- **What's measured,** with the numbers the model uses: `tools/measure/notes/macos27-bar.md`. The plan and its
  decisions: `tools/measure/notes/port-plan.md`.

Labels follow the real motion and never fade. Measure before changing how they move: film it, and check the result
against the film before the person looks.

## Measuring tools

`tools/measure/` holds standalone tools that film and measure Mission Control; its README covers them. `film27` and
`look27` take over the pointer and Mission Control, so run either only with the person's go for that run, every time.
The other tools only read.

## Space names and ManagedSpaceIDs

Read this before touching `SpaceObserver`, `SpaceNameStore`, `PreferencesViewModel` or `SpaceNameInfo`. A mistake here
corrupts or loses the person's space names, and only shows after a reboot, a sleep or a change of displays.

macOS identifies spaces by `ManagedSpaceID`, an integer from `CGSCopyManagedDisplaySpaces`, and Spaceman stores each
space's name and colour under it. Nothing tells the app when or why the IDs change: it has to infer that from
context. What macOS does:

| Event | IDs | Positions | Spaces move between displays? |
|-------|-----|-----------|-------------------------------|
| Reboot, or wake from sleep | Reassigned, may swap | Stable on each display | No |
| Reordering in Mission Control | Stable | Changed | No |
| Lid closed | Mostly stable | Changed: spaces gather on the remaining display | Yes |
| Lid opened | Partly reassigned, at least on the external display | Changed: spaces move back | Yes |
| Mirroring on or off | May be reassigned | Changed | Yes |
| Sleep, then mirroring, then wake | May be reassigned | Unstable while the displays reconfigure | Yes |

A reboot looks like a change of displays but needs the opposite handling. Sleep, mirroring and wake together is both
at once, and the change of displays must win, because positions are unstable while the displays reconfigure. Across a
lid close and open, one display's IDs may survive while another's are reassigned, so a single update must handle both.

### The three matching strategies

`SpaceNameMatchingStrategy` is chosen for each display, on each update:

- **`.positionOnly`:** matches stored names by display UUID and position. It's used after wake or launch with the same
  displays, and it's the only strategy that copes with swapped IDs: after a reboot, space 1 may get space 2's old ID,
  and since both IDs are in the store, matching by ID would confidently give each space the other's name.
- **`.idWithPositionFallback`:** matches by ID, and an unknown ID by position, falling back to disconnected displays.
  It's used through a change of displays and its grace period, and for a display UUID with no stored entries. An entry
  found by its ID keeps its stored display and position (see below).
- **`.idOnly`:** matches by ID and updates positions. This is normal operation: IDs are stable and follow spaces the
  person reorders in Mission Control.

`performSpaceInformationUpdate()` chooses:

```
if _needsPositionRevalidation and not inTopologyTransition:     .positionOnly
else if inTopologyTransition or _needsPositionRevalidation
        or the display UUID has no stored entries:              .idWithPositionFallback
else:                                                           .idOnly
```

- **`_needsPositionRevalidation`** starts true at launch, and `handleWake()` sets it on `NSWorkspace.didWakeNotification`,
  which arrives before the space-change notification. Each `updateSpaceInformation()` reads it and clears it.
- **`topologyChanged`** compares the connected display UUIDs with `_lastKnownDisplayIDs`, on the worker queue.
  `NSApplication.didChangeScreenParametersNotification` triggers an update, so a change of displays is noticed even
  when no space changes.
- **`inTopologyTransition`** is `topologyChanged || _topologyChangeGracePeriod > 0`. A change of displays sets the grace
  period to 5 updates. macOS fires several notifications in quick succession, and an `.idOnly` update among them would
  overwrite the kept positions with unstable ones.

### Keeping positions through a change of displays

When `.idWithPositionFallback` finds an entry by its ID, the updated entry keeps the stored `displayUUID` and
`positionOnDisplay`, not the current ones. `currentDisplayIndex` and `currentSpaceNumber`, which the UI shows, always
take the current values.

The case that shaped this: a laptop with 9 named spaces, and an external display with one space named "2ND". Closing
the lid gathers all 10 on the external display, with "2ND" at position 10.

- **Matching by position alone** gives position 1 the name "2ND", but position 1 now holds a laptop space. "2ND" is
  overwritten and lost.
- **Matching by ID, storing position 10:** "2ND" is found while the lid is closed. When the lid opens, macOS gives it a
  new ID, position matching looks for position 1, finds nothing, and the name is lost.
- **Matching by ID, keeping position 1** (what the code does): when the lid opens and the ID changes, position
  matching finds "2ND" at position 1.

### Keeping entries for other displays

`mergeSpaceNames()` combines the newly matched names with the store, and keeps a stored entry that wasn't updated
when:

1. its display isn't connected, so unplugging a monitor never erases its names; or
2. it holds a name or colour (`hasUserData`), its ID was reassigned, and no updated entry has taken its display and
   position yet. It's a safety net until position matching recovers the name.

`findSpaceByPosition()`, given `connectedDisplayIDs`, falls back to an entry from any disconnected display at the same
position. That's deliberately loose: it only runs for a display UUID with no stored entries, which is when macOS has
given a reconnected display a new identity.

### Rules

1. **Never call `nameStore.save()` with only some of the entries:** it replaces the whole store and erases the other
   displays' names. Use `nameStore.update()`, which merges. `PreferencesViewModel` loads only the active spaces, so its
   `persistChanges()` and `updateSpaceColor()` must use `update()`.
2. **Match by position alone only after wake or launch with the same displays.** A change of displays matches by ID
   first, even when a wake comes with it.
3. **Keep the stored position of an entry found by ID during a change of displays.**
4. **Keep the grace period.**
5. **Keep the merge's `hasUserData` rule.** Don't reduce the merge to checking connected displays alone.

The matching lives in static methods on `SpaceObserver`, so tests call it without a Core Graphics connection:
`resolveSpaceNameInfo(managedSpaceID:displayID:position:storedNames:strategy:connectedDisplayIDs:)`,
`findSpaceByPosition(in:displayID:position:connectedDisplayIDs:)` and
`mergeSpaceNames(updatedNames:storedNames:connectedDisplayIDs:)`.
