# Measuring tools

Standalone tools that measure macOS 27's Mission Control Spaces Bar. They are not part of the app and change none of
its code. Findings live in `notes/`.

## Tools

| Tool | What it does | Touches the screen? |
|------|--------------|---------------------|
| `film27` | Films the top of the main display while driving Mission Control, with a 10ms AX sampler of the bar and the window server's events, all on one clock | Every mode but `--selftest` takes over the pointer and Mission Control |
| `look27` | A first look at Mission Control's AX tree: opens it, dumps the tree, sweeps the pointer over the bar | Takes over the pointer and Mission Control |
| `wmtree` | Prints WindowManager's and the Dock's accessibility trees | Read-only |
| `displays` | Lists the displays Core Graphics, AppKit and ScreenCaptureKit each report | Read-only |
| `screenstate` | Says whether the display is asleep and the screen locked | Read-only |
| `axprompt` | Asks macOS for Accessibility access | Shows a permission prompt |
| `screenprompt` | Asks macOS for Screen Recording access | Shows a permission prompt |

`film27` and `look27` take over the screen. Run them only with the owner's go for that run.

`analysis/` holds Python scripts that measure a `film27` run; `frameat.py` maps logged times to film frames.

## Requirements

- Accessibility and Screen Recording for the terminal app the tools run under.
- Spaceman running, for `film27`'s shown film.
- Homebrew `ffmpeg` and `ffprobe` (`/opt/homebrew/bin`), plus Python 3 with `numpy`, for the analysis.

## Build

```bash
tools/measure/build
```

Compiles each `*.swift` into `tools/measure/bin/<name>`; works from any directory.

## film27

Every mode writes `log.txt`, `native.mov` (the screen without Spaceman) and `shown.mov` (with it) into its run
folder. The log's header gives the main display's size and refresh rate, and each film's size and frame rate (at
most 60 frames a second); each film's last line gives the rate it averaged.

| Mode | What it does | The screen |
|------|--------------|------------|
| `film27 <dir> <desktops> [entry-x ...]` | Sessions entered at each x (1280, 600 and 2000 by default): sweeps, leave, enter again, Escape or click close; then a round of closes | Takes over the pointer and Mission Control, about 25s an entry x |
| `film27 <dir> <desktops> --entries [entry-x ...]` | Where the thumbnails lay out for each entry x, no sweeps | Takes over both, about 4s an entry x |
| `film27 <dir> <desktops> --opens [repeats]` | Opens Mission Control each way this Mac can, `repeats` rounds (5 by default), each closed by Escape a second later | Takes over both, about 2.5s an open: 25s for two ways, 37s with a hot corner |
| `film27 <dir> --probe` | B0's read-only checks, below | Takes over both, about 9s |
| `film27 --selftest <dir>` | Films for 2s | Films only; never touches Mission Control or the pointer |

Any mode takes `--band <points>` to film a taller strip than the default 200pt, for the thumbnails' whole close
(`--band 300`, say), and `--corners` to read AX positions as top-left corners rather than centres.

### Window-server events

Each run registers for every window-server notification from 100 to 2000 and logs each one as it arrives, on the
run's clock: `ws <type> <length> <first 16 bytes, hex>`. Mission Control's began (1327) and ended (1328), which the
app listens for, are named. They reach the tool only through AppKit's event loop, so the main thread runs
`NSApplication`, with no Dock icon or menu. Before filming, the tool shows a 1pt window with nothing in it far off
every display, moves it and takes it away, and logs `ws: delivery check` with the events that came of it: a run
without 1327 and 1328 then means macOS didn't send them. The log ends with a count of each type.

### --opens

The ways, each logged as it starts, after a `mark open <way> <round>`:

- `ctrl-up`: Mission Control's keyboard shortcut, read from symbolic hot key 32 (Ctrl+Up unless changed; skipped if
  turned off), posted into the HID stream and logged `key ctrl-up`. If that hasn't opened it within 3s, it's pressed
  through System Events.
- `open-a`: `open -a "Mission Control"`, logged `open -a Mission Control`.
- `hot-corner-<corner>`: only if one of the Dock's hot corners opens Mission Control with no modifier key (the log
  lists what each corner holds). The pointer glides into the corner, then jumps back once Mission Control is open.
- A trackpad swipe isn't posted: no public API posts a trackpad gesture. The log says so.

Each open starts from rest with the pointer at (1280, 800), and Escape closes it, marked `escape names` (or
`escape thumbnails`), so `closes.py` reads these closes too.

### --probe: B0's read-only checks

```bash
tools/measure/bin/film27 tools/measure/runs/b0 --probe
```

It opens Mission Control with `open -a`, records the checks with the names row at rest, moves the pointer up to the
bar at x 1280 and down onto the thumbnails, records them again, and closes with Escape. Then it opens Mission Control
once more with the keyboard shortcut, for the window server's events from a key, and closes it with Escape. The
pointer goes back where it was. Each record is a set of `probe <layout>: ...` lines:

- whether Spaceman (`com.leeovery.Spaceman`) is running, with its pid, version and bundle path;
- every window on screen over the bar's band (the main display's top 147pt), from `CGWindowListCopyWindowInfo`: its
  layer, owner, pid, alpha and bounds;
- Spaceman's windows anywhere, at any level, on screen or off;
- a `verdict:` line that says plainly whether Spaceman has a window over the bar, at what level (its labels' level
  is the screen saver's + 1), and the highest level of WindowManager's windows there;
- every display's id and bounds;
- every Spaces Bar WindowManager has, on any display (a second display's too): its group's frame and display;
- the attribute names of its group, its list and a button;
- `AXSelectedChildren` on its list;
- every element under its group, depth-first, with role, subrole, identifier, title, description and frame;
- the buttons outside the list, one of which is the add button, with its identifier and frame.

The window lines and the verdict are also recorded once before the first open, as `probe before opening: ...`. They
tell apart the two reasons the shown films have never held a label: Spaceman drew nothing, or WindowManager's windows
sit over its labels. The window-server events come in the same log.

## Analysis

Each script takes a run folder (what `film27` wrote) first; its docstring has the rest of its usage.

```bash
python3 tools/measure/analysis/check_films.py tools/measure/runs/<run>
python3 tools/measure/analysis/closes.py tools/measure/runs/<run>
python3 tools/measure/analysis/cover.py tools/measure/runs/<run> [--from <uptime>] [--to <uptime>] [--phase <name>]
python3 tools/measure/frameat.py <run>/log.txt native <uptime>...
```

Decoded films are cached in `MC27_CACHE` (default: the temp folder): about 2MB a frame for luma, and 0.5MB a frame
for colour, which only `cover.py` decodes.

### cover.py: the acceptance check

Each macOS 27 step is accepted on a film of it by `cover.py`. Frame by frame, it finds where the native "Desktop N"
captions are drawn (in the native film) and where Spaceman's labels are (where the shown film differs from the
native one on the same refresh), then reports per phase (`open`, `rest`, `grow`, `hover`, `leave`, `close`, and
`closed` after Mission Control has gone):

- the frames where a caption shows: its ink reaches more than 1pt past every label, or no label touches it ("bare");
- the frames where a label sits over no caption;
- the worst frames, how far the ink shows, and where each label sits against the caption it touches.

A phase passes when no failure lasts two frames or more; a failure of a single frame is listed but allowed, since the
native bar itself shows a refresh off in 10-25% of a fast motion's frames. The docstring gives the reasoning and the
detectors. Its rules are tested on made-up frames, with no run needed:

```bash
uv run --offline --no-project --with numpy python tools/measure/analysis/test_cover.py
```

## Runs

`runs/` holds the films and logs, hundreds of MB. It stays local and is not committed, like `bin/`.
