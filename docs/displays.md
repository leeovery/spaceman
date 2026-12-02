# Several displays: every space named on every screen

Spaceman shows every display's spaces in the menu bar, one group for each display, and labels each Spaces Bar in
Mission Control. You'd want it with a laptop and an external display, or a desk of several. Your names stay with the
right spaces when you unplug a display, close the lid or turn on mirroring.

## Try it

1. Connect a second display, and give a space on each display a name in Preferences → Spaces.
2. Look at the Spaceman icon in the menu bar: a wider gap parts the spaces of one display from the next.
3. In Preferences → Displays, turn on "Restart space numbering by display".
4. Unplug the second display, then plug it back in.

The spaces on each display now count from 1. When the display returns, its spaces get their names back.

## What happens

- **The displays show in the order they sit on your desk,** in the icon and in the Spaceman menu. Side by side, they
  run left to right. Stacked, the bottom display comes first.
- **Space numbers run on from one display to the next** unless you restart the numbering by display.
- **Preferences → Spaces shows which display holds each space,** such as "Display 2  Space 3".
- **With "Displays have separate Spaces" on, every display gets labels** on its own Spaces Bar in Mission Control.
- **Closing the lid gathers the laptop spaces onto the external display.** Their names go with them, and go back with
  them when you open the lid.
- **Turning mirroring on or off keeps your names,** even though macOS moves the spaces between displays.

## Good to know

- **Names for an unplugged display wait for it.** Spaceman keeps them, but Preferences lists only the spaces on
  displays you have connected.
- **A display may come back under a new identity.** Spaceman then gives the names back by place: the first name to the
  first space on that display, and so on.
- **Show main display only saves room** in the menu bar. The icon and the menu then show only the spaces on the main
  display, the one macOS treats as main.
- **If macOS shares one set of spaces across every display,** Spaceman shows one group. To give each display spaces of
  its own, turn on "Displays have separate Spaces" in System Settings → Desktop & Dock.

## Reference

The settings in Preferences → Displays, which work only with more than one display:

| Setting | Default |
|---|---|
| Restart space numbering by display | Off |
| Show main display only | Off |
| When displays are side by side | Use macOS order, left to right |
| When displays are stacked | Show bottom display first |

If the order of the displays looks wrong, check how they line up side to side in System Settings → Displays →
Arrange. The button "Open System Settings → Displays…" in Preferences → Displays takes you there.

## Related

- [Names and colours](names-and-colours.md): how names last through restarts and reordering too.
- [The menu bar](menu-bar.md): what the icon shows for each space.
- [Mission Control labels](mission-control-labels.md): your names on each Spaces Bar.
