# Mission Control labels: your names, not "Desktop 3"

Spaceman puts the names you give your spaces on the Spaces Bar in Mission Control, over the "Desktop 1", "Desktop 2"
captions macOS draws. You'd want it when you keep more than a few spaces and lose track of which is which. The labels
move with the bar as it opens, closes and grows, so they stay on the captions they cover.

## Try it

Spaceman reads the Spaces Bar through Accessibility, and asks for it each time it starts until you allow it. On macOS
27, System Settings lists it as Device Control and Data Access.

1. In Preferences → Spaces, give a few spaces names, such as Mail, Code and Music.
2. In Preferences → Switching, under Mission Control, turn on "Show space names in Mission Control".
3. If Spaceman asks for Screen Recording, allow it and restart Spaceman, or decline. On macOS 27 the labels work
   either way.
4. Open Mission Control, from the keyboard or with a swipe up on the trackpad.

Each space you named shows its name on the Spaces Bar.

## What happens

- **Your names cover the captions.** On macOS 27 each label is a box in the colour you gave the space, or black for a
  space without one.
- **On macOS 27 every space gets a label.** A space you haven't named shows the caption macOS gave it, so every
  caption on the bar looks alike.
- **The labels drop in with the bar** as Mission Control opens, and rise with the names row as it closes.
- **A swipe on the trackpad moves them with your fingers,** and they finish open or closed with the bar.
- **When your pointer moves onto the names row,** the labels ride down with the captions as the row grows into
  thumbnails. If the thumbnails slide back to the middle as the pointer leaves, the labels slide with them.
- **Every display gets labels** on its own Spaces Bar.

## Good to know

- **No need to turn off SIP.** The labels are windows Spaceman draws over Mission Control, where it finds the bar.
  Spaceman changes nothing in macOS.
- **Screen Recording is optional on macOS 27.** With it, Spaceman watches the top 50 points of the screen while
  Mission Control is open. The labels then keep to where the screen shows the bar. Without it, the labels follow
  motion measured from film of the bar. macOS tells Spaceman about the permission only after a restart.
- **The labels can be a few points off for a moment** while the bar moves. They settle onto the captions when the bar
  stops.
- **On macOS 26 the labels sit over the Dock's Spaces Bar.** There the default label style is Native look, which
  draws each name to match the captions macOS draws. A space you haven't named keeps the caption macOS gave it. Native
  look needs Screen Recording: without it, the labels use Space colors. On macOS 27 Spaceman uses Space colors, whichever
  style you pick.

## Reference

How the labels answer each motion of the bar on macOS 27:

| Motion | The labels |
|---|---|
| Mission Control opens | Drop in with the bar |
| The names row closes | Rise with the bar |
| A swipe on the trackpad | Move with your fingers |
| The names row grows | Hide for under half a second, then ride down. With many spaces, hide for about two-thirds of a second |
| Thumbnails slide back | Slide with them |
| The thumbnails close, or you click one | Disappear just before the bar moves |
| A space added or removed | Hide for about a second |
| A thumbnail dragged | Jump to the new places |

If the labels don't show, check that Spaceman is allowed in System Settings → Privacy & Security → Device Control and
Data Access, which macOS 26 calls Accessibility. [Permissions](permissions.md) has the details.
[Troubleshooting](troubleshooting.md) covers the rest.

## Related

- [Names and colours](names-and-colours.md): naming spaces, and how the names last through reboots and display changes.
- [Permissions](permissions.md): what each permission does, and where to allow it.
- [Glossary](glossary.md): the terms these pages use.
