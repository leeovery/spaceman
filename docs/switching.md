# Switching spaces: one click from the menu bar

Click a space in the menu bar, and Spaceman takes you there. You can also pick a space from the menu, or press a
shortcut to go back to the space you were on before. You'd want it when you keep several spaces and swiping through
them one at a time takes too long.

## Try it

Spaceman switches by pressing the Mission Control shortcuts for you, and macOS ships most of them turned off. Turn
them on first:

1. In Preferences → Switching, click "Open System Settings → Mission Control Shortcuts…".
2. Under Mission Control, turn on "Switch to Desktop 1" and the shortcuts after it, one for each space.
3. Click a space in the menu bar. Spaceman switches to it.
4. Press Control-Command-Delete. Spaceman takes you back to the space you were on.

A right-click opens the menu, which shows each space with its shortcut beside the name.

## What happens

- **A click on a space switches to it,** on whichever display holds it.
- **The menu greys out a space it can't reach,** and the menu bar blinks if a switch fails.
- **A click on a space without a shortcut** opens a balloon, "No shortcut known", with a Configure button that opens
  the Mission Control shortcuts.
- **Control-Command-Delete goes back** to the space you were on before. Press it again to return. Spaceman remembers
  your last space only while it runs.
- **Control-Command-Up and Control-Command-Down** move up or down a row. "Nr. of columns in grid", in Preferences →
  General, sets how many spaces a row holds.
- **"Show HUD when switching spaces"** in Preferences → Switching shows a display's spaces briefly when you
  switch. It's off by default.

## Good to know

- **Switching by number needs the shortcuts.** With smooth transitions, if "Switch to Desktop 3" is off, a click on
  space 3 only shows the balloon. Turn the shortcut on with the steps above, then click again.
- **Fast and instant play a trackpad swipe** in place of the shortcuts. A swipe only moves the display you're working
  on, so a switch to another display still uses the shortcuts.
- **Without a direct shortcut, Spaceman steps there.** From the menu or a script, it presses "Move left a Space" or
  "Move right a Space" until it arrives.
- **macOS has shortcuts for 16 spaces at most.** Spaceman reaches a later space by stepping.

## Reference

You pick the switching mode in Preferences → Switching:

| Mode | In Preferences | Needs |
|---|---|---|
| Smooth, the default | Use smooth transitions | Mission Control shortcuts |
| Fast | Use fast animations (same display only) | No shortcuts on this display |
| Instant | Use instant switching (same display only) | No shortcuts on this display |

If you switch mostly on one display and would rather not set up shortcuts, pick fast or instant. Keep smooth if you
want the slide macOS plays, on every display alike.

Control-Command-Delete, Up and Down are Spaceman's own shortcuts. Change them in Preferences → Switching: "Shortcut to
switch to previous space", "…space above" and "…space below".

Every mode needs Accessibility, listed as Device Control and Data Access on macOS 27. A switch by shortcut also needs
Automation of System Events.
[Permissions](permissions.md) shows where to allow both. If a switch still does nothing,
[Troubleshooting](troubleshooting.md) covers the rest.

## Related

- [Scripting](scripting.md): switch spaces by name or number from AppleScript.
- [Menu bar](menu-bar.md): what the menu bar shows, and the menu.
- [Glossary](glossary.md): the terms these pages use.
