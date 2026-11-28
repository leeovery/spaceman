# Measuring tools

Standalone tools that measure macOS 27's Mission Control Spaces Bar. They are not part of the app and change none of
its code. Findings live in `notes/`.

## Tools

| Tool | What it does | Touches the screen? |
|------|--------------|---------------------|
| `film27` | Films the top of the main display while driving Mission Control, with a 10ms AX sampler of the bar, all on one clock | Takes over the pointer and Mission Control |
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

## Analysis

Each script takes a run folder (what `film27` wrote) first; its docstring has the rest of its usage.

```bash
python3 tools/measure/analysis/check_films.py tools/measure/runs/<run>
python3 tools/measure/analysis/closes.py tools/measure/runs/<run>
python3 tools/measure/frameat.py <run>/log.txt native <uptime>...
```

Decoded films are cached in `MC27_CACHE` (default: the temp folder), about 2MB a frame.

## Runs

`runs/` holds the films and logs, hundreds of MB. It stays local and is not committed, like `bin/`.
