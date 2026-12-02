# Scripting Spaceman: switch spaces by name

Spaceman answers AppleScript, so a script can take you to the space named Mail, or ask which space you're on. You'd
want it if you drive your Mac from scripts or Shortcuts, and want to reach a space by name rather than by number.

## Try it

1. In Preferences → Spaces, name a space Mail.
2. In Terminal, run:

   ```sh
   osascript \
     -e 'tell application "Spaceman"' \
     -e 'switch to space "Mail"' \
     -e 'end tell'
   ```

3. If macOS asks whether Terminal may control Spaceman, allow it.
4. Ask Spaceman where you are:

   ```sh
   osascript \
     -e 'tell application "Spaceman"' \
     -e 'current space name' \
     -e 'end tell'
   ```

The first command takes you to Mail. The second prints `Mail`.

In Script Editor, or in a Run AppleScript action in Shortcuts, the same commands go in a `tell` block:

```applescript
tell application "Spaceman"
    switch to space 2 on display 2
    switch to space "Code" using instant
    switch back
end tell
```

## What happens

- **A name matches in any case:** "mail" finds Mail. If two spaces share a name, the first one wins.
- **An unnamed space reads as `---`** in `current space name` and `space names`.
- **A switch uses your switching mode** from Preferences → Switching, unless you add `using smooth`, `using fast` or
  `using instant`.
- **A switch to the space you're on** does nothing, and raises no error.
- **A space that doesn't exist** raises the error "Space not found", which stops the script.
- **A space Spaceman can't reach** raises "Space cannot be reached". The usual cause is a Mission Control shortcut
  that's turned off.

## Good to know

- **Script switches need the same shortcuts as clicks.** [Switching](switching.md) shows how to turn them on.
- **The app running the script needs Automation of Spaceman.** macOS asks the first time a script runs. If you
  declined, allow it in System Settings → Privacy & Security → Automation.
- **Space numbers count across every display,** in order, and count full-screen spaces too. The numbers in the menu
  bar skip full-screen spaces, so the two can differ. "Restart space numbering by display" in Preferences →
  Displays changes only the numbers Spaceman shows. Add `on display 2` to count from the first space on display 2.

## Reference

The commands:

| Command | What it does |
|---|---|
| `switch to space 3` | Switches to space 3 |
| `switch to space "Mail"` | Switches to the space named Mail |
| `… on display 2` | Counts from the first space on display 2 |
| `switch left`, `switch right` | Switches one space that way |
| `switch up`, `switch down` | Switches one row of the menu grid |
| `switch back` | Switches to the space you were on before |
| `refresh` | Reads the spaces again |
| `open preferences` | Opens Preferences |

Every switch command takes `using smooth`, `using fast` or `using instant`.

What you can read:

| Property | Gives |
|---|---|
| `current space name` | The name of the current space on the frontmost display |
| `current space number` | The number of that space |
| `current display number` | The number of the frontmost display, from 1 |
| `display count` | How many displays are connected |
| `space names` | The name of every space, in order |

## Related

- [Switching](switching.md): the switching modes, and the shortcuts they need.
- [Permissions](permissions.md): what each permission does, and where to allow it.
- [Glossary](glossary.md): the terms these pages use.
