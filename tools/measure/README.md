# Measuring tools

Standalone tools that measure macOS 27's Mission Control Spaces Bar. They are not part of the app and change none of
its code. Findings live in `notes/`.

## Tools

| Tool | What it does | Touches the screen? |
|------|--------------|---------------------|
| `film27` | Films the top of the main display while driving Mission Control, with a 10ms AX sampler of the bar and the window server's events, all on one clock | Every mode but `--selftest` and `--watch` takes over the pointer and Mission Control |
| `look27` | A first look at Mission Control's AX tree: opens it, dumps the tree, sweeps the pointer over the bar | Takes over the pointer and Mission Control |
| `closesignal` | Listens to and polls every candidate for a close's start that needs no Screen Recording, logging each change on film27's clock | Read-only |
| `wmtree` | Prints WindowManager's and the Dock's accessibility trees | Read-only |
| `displays` | Lists the displays Core Graphics, AppKit and ScreenCaptureKit each report | Read-only |
| `screenstate` | Says whether the display is asleep and the screen locked | Read-only |
| `axprompt` | Asks macOS for Accessibility access | Shows a permission prompt |
| `screenprompt` | Asks macOS for Screen Recording access | Shows a permission prompt |

`film27` and `look27` take over the screen. Run them only with the owner's go for that run.

`analysis/` holds Python scripts that measure a `film27` run; `frameat.py` maps logged times to film frames.

## Requirements

- Accessibility and Screen Recording for the terminal app the tools run under.
- Spaceman running, for `film27`'s shown and labels films.
- Homebrew `ffmpeg` and `ffprobe` (`/opt/homebrew/bin`), plus Python 3 with `numpy`, for the analysis.

## Build

```bash
tools/measure/build
```

Compiles each `*.swift` into `tools/measure/bin/<name>`; works from any directory.

## film27

Every mode writes `log.txt` and three films into its run folder: `native.mov` (the screen without Spaceman),
`shown.mov` (with it), both with the cursor, and `labels.mov` (Spaceman's label windows alone, on magenta, without
the cursor, which the log notes as `labels cursor: off`). `labels.mov` leaves out Spaceman's other windows as
filming starts, its menu bar item among them, and logs them on a `labels:` line; a window Spaceman opens later would
show in it. The log's header gives the main display's size and refresh rate, the tool's activation policy, and each
film's size and frame rate (at most 60 frames a second); each film's last line gives the rate it averaged, and each
frame it couldn't keep is logged, as is when each began to stop (the films stop one after another, so for a moment
the last films alone) or its stream died. A third film gives the capture and the encoder more to keep up with, a
cost no run has measured yet: compare a run's averages and drops with r1's and r2's two films.

A run that aborts (on anything unexpected, or on `SIGINT`, `SIGTERM`, `SIGHUP`, `SIGQUIT` or `SIGTSTP`, so Ctrl+Z
aborts rather than leave Mission Control open) first stops the driver's input, so a step under way posts nothing
more; a key's or a click's down and up are posted together, so neither is left held. It ends the `open` or
`osascript` the driver had running, which `exit` and the terminal's signals can't reach in its own process group:
the driver starts nothing more, and one it started that hasn't yet handed its open or key on is ended. An open or
key already handed to LaunchServices or System Events can still land, so it waits half a second, closes Mission
Control by Escape through System Events, and posts Escape itself only if Mission Control is still open 2s later.
Then it finishes the films, closes Mission Control again if it opened meanwhile (a late open lands there), and puts
the pointer back last. `osascript` and `open` get 5s before they're terminated, so neither can hang an abort. Nor
can a closed or blocked terminal or pipe: the log lets failed writes go, `SIGPIPE` is ignored, and stdout is echoed
from a queue of its own, which stops echoing after a failed write or once 1000 lines wait on it (a `| less` not
scrolled, say); `log.txt` keeps every line. An abort that comes once the run is finishing is logged, and the run
finishes.

| Mode | What it does | The screen |
|------|--------------|------------|
| `film27 <dir> <desktops> [entry-x ...]` | Sessions entered at each x (1280, 600 and 2000 by default): sweeps, leave, enter again, Escape or click close; then a round of closes | Takes over the pointer and Mission Control, about 25s an entry x |
| `film27 <dir> <desktops> --entries [entry-x ...]` | Where the thumbnails lay out for each entry x, no sweeps | Takes over both, about 4s an entry x |
| `film27 <dir> <desktops> --opens [repeats]` | Opens Mission Control each way this Mac can, `repeats` rounds (5 by default), each closed by Escape a second later | Takes over both, about 2.5s an open: 25s for two ways, 37s with a hot corner |
| `film27 <dir> --probe` | Opens Mission Control twice, recording the bar's AX, the windows over it and Spaceman's state, below | Takes over both, about 9s |
| `film27 <dir> --watch [seconds]` | Films while the owner swipes, clicks and presses keys, for 20s by default or until Ctrl+C, logging the trackpad's swipes, the left button, the windows on screen and WindowManager's top-level AX too (below) | Films only; drives nothing |
| `film27 --selftest <dir>` | Films for 2s | Films only; never touches Mission Control or the pointer |

Any mode takes `--band <points>` to film a taller strip than the default 200pt, for the thumbnails' whole close
(`--band 300`, say), and `--corners` to read AX positions as top-left corners rather than centres.

### Window-server events

Each run registers for every window-server notification from 100 to 2000 and logs the first 5 of each type as they
arrive, on the run's clock: `ws <type> <length> <first 16 bytes, hex>`. Mission Control's began (1327) and ended
(1328), which the app listens for, are named and logged every time. The log ends with a count of each type, the
unlogged ones included. They reach the tool only through AppKit's event loop, so the main thread runs
`NSApplication`, as an accessory: no Dock icon or menu. Before filming, the tool shows a 1pt window with nothing in
it far off every display, moves it and takes it away, all on the main thread, and logs `ws: delivery check` with the
events that came of it. That says the tool got its own window's events; compare with Spaceman's own record before
concluding that a run without 1327 and 1328 means macOS didn't send them.

### --watch

```bash
tools/measure/bin/film27 tools/measure/runs/<run> --watch [seconds]
```

Films the three films and logs the bar's AX sampler and the window-server events as every mode does, but drives
nothing: no pointer, no keys, no Mission Control. Spaceman must be running, as for every mode. Once filming, it logs
`watch: swipe now: filming for <seconds>s`, and the owner swipes on the trackpad. It ends after `seconds` (20 by
default) or on Ctrl+C, either way finishing the films and logging `watch: ended after <s> by its time` (or `by
Ctrl+C`); in this mode alone Ctrl+C ends the run rather than aborting it. The other signals still abort.

A listen-only event tap takes the trackpad's dock-control events (CGEvent type 30), those the app's
`MissionControlSwipeTracker` follows on macOS 26, and logs each dock swipe (IOHID type 23) on the run's clock as it
arrives:

```
<uptime> swipe <phase> <progress> motion <motion> hid 23
```

- `phase`: field 132, named `began` (1), `changed` (2), `ended` (4) or `cancelled` (8), otherwise `phase-<n>`;
- `progress`: field 124, a double; on macOS 26 it runs from 0 towards -1 as a swipe up opens Mission Control and
  towards 1 as a swipe down closes it;
- `motion`: field 123, 2 for vertical, the only motion the tracker follows;
- `hid`: field 110, the IOHID type.

The log's end counts every type-30 event, dock swipes or not, so a run that got none says so: `swipe: counts: <n>
type-30 events, <m> of them dock swipes; by hid type: <type>:<count> ...`. If the tap can't be made, the log says
`swipe: no event tap`, with whether the terminal has Accessibility and Input Monitoring, and the run films on
without it. The tap is re-enabled if macOS disables it, which is logged.

For when a keyboard or click close's names row really starts, against what the app could see without Screen
Recording, `--watch` also logs:

- **The left button**, from the same tap: `mouse <down|up> <x> <y> arrived +<ms>ms`, at the event's own time, its
  place in global points from the top left, and how much later the tap got it. The end counts them.
- **Every 1508**, WindowManager's event for Mission Control opening and closing alike, not only the first 5
  (`ws: 1508 logged every time from now`).
- **The windows on screen**, every 5ms from a thread of their own: those WindowManager and the Dock own, and any
  other above layer 0, Spaceman's and the tool's own aside, from `CGWindowListCopyWindowInfo`. No title is read,
  the one thing in the list that needs Screen Recording. Only changes are logged: `win + <window>` as one comes on
  screen, `win ~ <window>` as its layer, bounds or alpha change, `win - #<id> "<owner>"` as it leaves, and `win
  order #<id> ...` as windows on screen in both reads change places, front to back; each `<window>` is `#<id> layer
  <layer> "<owner>" pid <pid> alpha <alpha> at <x,y,w,h> on screen`. The first read lists them all. The end gives
  the reads' cost: `win: reads: <n>, each <ms> on average, ... longest gap <ms>`.
- **WindowManager's top-level AX children**, read by the 10ms bar sampler: `wm top <count>: <role>/<subrole>/<id>@
  <x,y,w,h> | ...` as they change, and their reads' cost at the end (`wm top: AX reads: ...`).

`analysis/close_probe.py` reads a `--watch` run's closes against all of it.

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
`escape thumbnails`). `closes.py` reads these closes too, from their `key escape` lines.

### --probe

```bash
tools/measure/bin/film27 tools/measure/runs/probe --probe
```

It takes over the pointer and Mission Control like every other mode. It opens Mission Control with `open -a`,
records the checks with the names row at rest, moves the pointer up to the bar at x 1280 and down onto the
thumbnails, records them again, and closes with Escape. Then, with the pointer back at (1280, 800), it opens Mission
Control once more with the keyboard shortcut, for the window server's events from a key, and closes it with Escape.
The pointer goes back where it was. Each record is a set of `probe <layout>: ...` lines:

- whether Spaceman (`com.leeovery.Spaceman`) is running, with its pid, version and bundle path;
- Spaceman's windows anywhere, at any level, on screen or off, each a `label window` (at its labels' level, the
  screen saver's + 1) or an `other window`;
- every window showing over the bar, front to back as the window server orders them: on screen, not fully
  transparent, and meeting the main display's bar group's frame as AX gives it at that record. Each has its layer,
  owner, pid, alpha and bounds, from `CGWindowListCopyWindowInfo`;
- a `verdict:` line: whether the front one of Spaceman's label windows over the bar is in front of every other
  process's window there, the Dock's and WindowManager's included, and if not, the owner and layer of each in front
  of it. The order decides, so windows at the same level are told apart too. It says nothing of what a label window
  holds: one that has drawn nothing reads as in front all the same. With Mission Control open but the bar's frame
  unreadable, it says `bar frame unreadable`;
- every display's id and bounds;
- every Spaces Bar WindowManager has, on any display (a second display's too): its group's frame and display;
- the attribute names of its group, its list and a button;
- `AXSelectedChildren` on its list;
- every element under its group, depth-first, with role, subrole, identifier, title, description and frame;
- the buttons outside the list, one of which is the add button, with its identifier and frame.

Spaceman's state and windows are also recorded once before the first open, as `probe before opening: ...`, with no
bar to set them against. Together they tell apart two reasons the shown films have never held a label: Spaceman has
no label window over the bar, or another window is in front of it. The window-server events come in the same log.

## closesignal

```bash
tools/measure/bin/closesignal --log tools/measure/runs/<run>/signal.txt
```

Run beside `film27 --watch`, which gives the bar's real start, it looks for something the app could see at that
moment without Screen Recording. Read-only: no window, no event posted, no capture. It runs until Ctrl+C or `SIGTERM`
(`--seconds` sets a time), writing every line to stdout unbuffered and to `--log`, each stamped with systemUptime,
film27's clock. Its header lists every candidate and the kind of line each logs:

- **Window-server notifications:** every type the server takes for the process (about 1600 of 0 to 65535) and 0 to
  3999 for the connection, with the per-window ones asked for on WindowManager's, MenuBarAgent's, the Dock's and the
  Window Server's windows. 1320 carries SkyLight's coordinated distributed notifications, which it also logs by name.
- **Darwin and distributed notifications:** the names WindowManager, the Dock, MenuBarAgent and SkyLight carry, and
  every distributed name.
- **Polled every 2ms:** each display's current and system spaces' (WindowManager's `window-manager-<display>`, the
  menu bar's `menubar-<display>`, the Dock's) alpha, transform and menu-bar reveal, whether the display is animating,
  its revealed menu bar, the on-screen windows' transform and alpha, the screen update count, and CPU bursts of
  WindowManager, its main thread, MenuBarAgent and the Dock. Every other space and window is read over 100ms.

Only changes are logged; `state` lines give each value at the start. At rest it logs only `upd` (about 40 a second)
and `cpu` (about 35, WindowManager's and the Dock's timers). The polls make about 24,000 window-server calls a second.

## Analysis

Each script takes a run folder (what `film27` wrote) first; its docstring has the rest of its usage.

```bash
python3 tools/measure/analysis/check_films.py tools/measure/runs/<run>
python3 tools/measure/analysis/closes.py tools/measure/runs/<run>
python3 tools/measure/analysis/close_probe.py tools/measure/runs/<run> [--all]
python3 tools/measure/analysis/cover.py tools/measure/runs/<run> [--from <uptime>] [--to <uptime>] [--phase <name>]
python3 tools/measure/analysis/cover.py tools/measure/runs/<run> --noise
python3 tools/measure/frameat.py <run>/log.txt native <uptime>...
```

Decoded films are cached in `MC27_CACHE` (default: the temp folder): about 2MB a frame for luma, and 1MB a frame
for colour, which only `cover.py` decodes.

### cover.py: the acceptance check

Each macOS 27 step is accepted on a film of it by `cover.py`, which needs films at least 150pt tall (the thumbnails'
band) and refuses shorter ones. At every refresh, any film's frame, it finds where the native "Desktop N" captions
are (in the native film) and where Spaceman's labels and their ink are (in `labels.mov`), and asks of each caption
whether the shown film hides it. It reports per phase (`open`, `rest`, `grow`, `hover`, `leave`, `close`, and
`closed` after Mission Control has gone):

- the refreshes where a caption shows: the shown film keeps its ink further inside it than 1pt, or its word is still
  found there, a half-transparent plate's caption included; "bare" where no label covers it;
- the refreshes where a label covers no caption (each caption's cover is the label overlapping it most, so a second
  label beside the right one is over nothing) or covers two. These and the captions that show are the check's own;
  size and place only catch the grossly wrong;
- the refreshes where a label reaches more than a plate's padding and 1pt past its caption and its own ink (too big),
  or sits off its caption (off place). At rest, its centre may sit within 1pt across of the centre of the caption's
  ink (or of anywhere between the centres of the captions a crossfade merged), and from 3.5pt above it to 0.5pt
  below, whatever the plate's style: every style sits above it, 27's pill the furthest at 2.7pt (the docstring
  gives each style's margins). In motion, its centre less its caption's must keep within 1pt each way of where it
  sat in the adjoining rest or hover of the same session (before a close or leave, after an open or grow), but
  where a box is cut by the screen's top or the cursor touches the caption; where that rest has no label, the window
  at rest applies. Where the cursor touches a caption in the native film, its ink pulls the caption's centre, so the
  place across isn't judged there. Spaceman's ink in `labels.mov` stands out from its row in luma or in colour 3px in
  from the label's edge, past a pill's antialiased rounded ends, the 4:2:0 colour sample the edge cuts through and
  the encoder's smear;
- the refreshes with fewer captions than AX implies (`short`), where the search missed one; only buttons whose
  caption fits on the display count. A short refresh counts as unjudged, and records no label over nothing;
- the refreshes left unjudged, and those of them left so because, as the bar moved, the films disagreed on what was
  new (`one film`): native without shown, shown without native, or `labels.mov` without shown. One of them is a
  refresh stale there, so a mismatch is the capture's. An unjudged or short refresh carries a run of failures on;
- the refreshes with their place unjudged (`place unjudged`), where, as the bar moved, `labels.mov` had no new
  frame and the shown film held its labels elsewhere: `labels.mov` missed a frame, so its labels are judged where
  the shown film has them, all but their place. Where the shown film holds them just where `labels.mov` does, they
  didn't move, and are judged as they are, so a frozen label fails, and one redrawn every other refresh; where it
  holds them nowhere within 24pt, the refresh is unjudged;
- the spans not judged, and the worst refreshes, and where each label sits against the caption it covers.

The verdict is per span: each open, close, grow and leave, and each unbroken stretch of rest, hover and closed. A
span fails if a failure lasts longer than a refresh at the display's logged rate, or two failing refreshes fall
within any three, each run of failures charged to every span it touches. On a display refreshing faster than the
films' 60 frames a second, any failure lasts longer than a refresh. A span is not judged where at least 3, and more
than a fifth, of its refreshes are unjudged: short, or with their place unjudged two or more in a row (one alone
isn't counted: fast motion repeats about one film frame in five). A phase fails if any of its spans fails, and is
otherwise not judged if any of them is; a run passes only if every phase passes, and otherwise reads FAIL or NO
VERDICT. A check of part of a run (`--phase`, `--from`, `--to`) says so: `PASS (partial: --phase close)`. A run
filmed before `labels.mov` falls back, with a warning, to where the shown film differs from the native one, knowing
none of Spaceman's ink, and judges a label's place across only. Magenta is a colour a user can give a space: such a
plate vanishes in `labels.mov`, so its caption fails as bare, never passes. In any run whose log lacks `labels
cursor: off`, whatever filmed it, the cursor's box is masked in `labels.mov`.

The first run filmed with `labels.mov` (B1b) checks `cover.py`'s own numbers before its verdict is trusted: how
often `labels.mov` has no new frame as the bar moves, and how many of those are missed frames or labels not found,
against the one-in-five repeat rate; how much a label's two films differ where it is unmoved, against the 5% that
only made-up frames have set; that labels and their ink are found on real plates, the ink 3px in short of the
plate's edges by more than the padding's 4pt; each style's centre against the ink's at rest, against the margins;
and how far a correct label wanders from its rest offset in motion, against the 1pt tolerance.

A trap for D1, the native look on 27: the place is judged by centres because the app draws plates of more than one
style. 26.7's native pill reaches 17pt above the caption's baseline and 7pt below, 27's 18 and 6, and the spaces'
colours box is 20pt tall, centred 53pt below the AX button's centre. Where one style puts its edges is D1's to
check, and that check must clip the top it expects at the app's plate ceiling (the picture's bottom and the ring),
as the screen's top clips it at y 0.

The docstring gives the reasoning, the detectors and what isn't checked: the hovered caption's first frames as it
rides in at 16, words cut off at the top past their lowest 35%, and captions the cursor hides from the search.
`--noise` measures, on a run's resting names rows, how much ink a showing and an erased caption keep, which the
hidden test's threshold is set from. Its rules are tested on made-up frames and on one real caption
(`analysis/fixtures/`), with no run needed:

```bash
uv run --offline --no-project --with numpy python tools/measure/analysis/test_cover.py
```

## Runs

`runs/` holds the films and logs, hundreds of MB. It stays local and is not committed, like `bin/`.
