# Troubleshooting: fixes for what you see

Each entry starts with what you see, then gives the cause and the fix. Most problems come from a setting that's off,
or a permission Spaceman lacks. [Permissions](permissions.md) shows where to allow each one.

## No names in Mission Control

You open Mission Control and the Spaces Bar shows "Desktop 1", "Desktop 2" as usual. Spaceman shows your names only
once three things are in place:

| If | Then |
|---|---|
| The setting is off | Turn it on in Preferences → Switching |
| Accessibility isn't allowed | Allow it in System Settings |
| No space has a name | Name some in Preferences → Spaces |

The setting is "Show space names in Mission Control", under Mission Control, and it's off until you turn it on. Spaceman
reads the Spaces Bar through Accessibility, and asks for it each time it starts until you allow it. To allow it later,
turn Spaceman on in System Settings → Privacy & Security → Device Control and Data Access. macOS 26 calls that list
Accessibility.

## Labels off for a moment

As Mission Control opens or closes, the labels can sit a few points away from the captions. That's expected: macOS
reports where the Spaces Bar ends up, never where it is while it moves. Spaceman moves the labels by motion measured
from film, and they settle onto the captions when the bar stops.

On macOS 27, Screen Recording keeps the labels closer. With it, Spaceman watches the top 50 points of the screen while
Mission Control is open. Allow it in System Settings → Privacy & Security → Screen & System Audio Recording, then
restart Spaceman. macOS tells Spaceman about the permission only after Spaceman restarts.

## Labels gone while thumbnails grow

You have 16 or more spaces on a display, and you move the pointer onto the names row. The labels disappear while
the row grows into thumbnails, then come back on the thumbnails. With 16 or more spaces, macOS cuts the names out as
the row grows, in a way Spaceman hasn't measured. The labels stay hidden for about two-thirds of a second instead of
riding down. With 15 or fewer, the labels come back about 0.4 seconds in, and ride the rest of the way down.

## Switching by number does nothing

You click a space in the menu bar and nothing happens, or a balloon says "No shortcut known". With smooth
transitions, or to another display, Spaceman switches by pressing the macOS shortcut "Switch to Desktop N". That
shortcut is off.

1. In Preferences → Switching, click "Open System Settings → Mission Control Shortcuts…".
2. Turn on "Switch to Desktop N" for each space you switch to. Any keys will do.

[Switching](switching.md) covers the shortcuts and the switching modes.

## An error asks for a permission

Switching shows "Please grant Automation permissions to Spaceman". Spaceman presses the shortcuts through System Events,
and macOS hasn't let it. In System Settings → Privacy & Security → Automation, turn on System Events under Spaceman.

If the alert names Device Control and Data Access, that's Accessibility, as macOS 27 names it. Turn Spaceman on in
System Settings → Privacy & Security → Device Control and Data Access. If the alert names another permission, allow
that one.

## Names lost after a display change

You plug in a display, close the lid or turn mirroring on, and some spaces lose their names. Spaceman keeps a display's
names while the display is away, and gives them back when its spaces return. On a change of displays, macOS
can give the spaces new identities, and then Spaceman matches each name by the position of the space.

- **Put the displays back** the way they were, then click Refresh in the Spaceman menu.
- **Name the space again** in Preferences → Spaces. The names of other spaces stay as they are.

[Names and colours](names-and-colours.md) explains how names last through reboots and display changes.

## Permissions off after an update

Spaceman stops switching or drawing labels after an update, though System Settings still lists it. macOS ties a
permission to the app's signature. If an update comes signed differently, macOS turns the permission off.

1. In System Settings → Privacy & Security → Device Control and Data Access, select Spaceman and remove it with −. On
   macOS 26 the list is called Accessibility.
2. Quit Spaceman, open it again, and allow Accessibility when it asks.

Allow it from that prompt, not with the + button. Added by hand, System Settings can record the permission against
the original Spaceman instead. [Permissions](permissions.md) covers the others.

## Related

- [Mission Control labels](mission-control-labels.md): what the labels do, and how they move.
- [Permissions](permissions.md): what each permission does, and where to allow it.
- [Glossary](glossary.md): the terms these pages use.
