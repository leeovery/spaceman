# Three permissions, and what each one does

Spaceman asks macOS for up to three permissions. Accessibility is required. Automation of System Events is required
to switch in the default smooth mode, and to switch to another display in any mode. Screen Recording is optional.
You'd want this page if a switch or a label does nothing, or if you declined a prompt.

## Try it

Check all three in System Settings:

1. Open System Settings → Privacy & Security → Device Control and Data Access, and turn on Spaceman. That's
   Accessibility, as macOS 27 names it. On macOS 26 the list is called Accessibility.
2. Open Privacy & Security → Automation. Under Spaceman, turn on System Events.
3. If you want the labels in Mission Control to follow the screen, open Privacy & Security → Screen & System Audio
   Recording and turn on Spaceman.
4. If you changed Screen Recording, quit Spaceman from its menu and open it again.

Spaceman appears under Automation only once it has asked, at your first switch by shortcut.

## What happens

- **Each time Spaceman starts, macOS asks for Accessibility** until you allow it. Spaceman can't switch spaces or show
  labels without it.
- **At your first switch by shortcut, macOS asks** whether Spaceman may control System Events. The prompt says "This
  app uses AppleScript to switch desktops".
- **When you turn on "Show space names in Mission Control",** Spaceman asks for Screen Recording. If the setting is
  already on, Spaceman asks at launch.
- **If Spaceman can't press a shortcut,** it shows an alert that names the permission, with a System Settings button.

## Good to know

- **Accessibility does the work.** Spaceman uses it to press the Mission Control shortcuts, play the swipes that
  the fast and instant modes use, and read the Spaces Bar. Allowed later, it takes effect without a restart.
- **System Events presses the shortcuts.** The smooth mode needs it for every switch, and the fast and instant modes
  for a switch to another display. [Switching](switching.md) has the modes.
- **Screen Recording is optional on macOS 27.** With it, Spaceman watches the top 50 points of the screen while
  Mission Control is open. The labels then keep to where the screen shows the bar. Without it, the labels follow motion
  measured from film. macOS tells Spaceman about the permission only after Spaceman restarts.
- **On macOS 26, Screen Recording is needed for Native look.** Without it, the labels use Space colors.

## Reference

| Permission | Spaceman asks | Without it |
|---|---|---|
| Accessibility | Each launch, until allowed | No switching and no labels |
| Automation of System Events | At the first switch by shortcut | Switching by shortcut fails |
| Screen Recording, macOS 27 | When you turn on the labels | Labels follow measured motion |
| Screen Recording, macOS 26 | When the labels use Native look | Labels use Space colors |

A script that controls Spaceman needs a permission of its own: the app running the script asks for Automation of
Spaceman. [Scripting](scripting.md) covers it.

## Related

- [Switching](switching.md): the switching modes, and what each needs.
- [Mission Control labels](mission-control-labels.md): the labels, and what Screen Recording adds.
- [Troubleshooting](troubleshooting.md): what to check when something does nothing.
