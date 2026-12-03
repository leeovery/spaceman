"""The test fixtures of Spaceman's names-row finder (`NamesRowFinder`): native frames of the top 50pt, halved to one
pixel a point as the app's watcher streams them, written as grey PNGs, with the film's own reading of each
(`mc27.names_row_offset` on the 2x frame: the captions' baseline where they show, else the band's edge).

    watch_fixtures.py <runs-folder> <out-folder>

Each fixture is the native frame nearest its time in its run.
"""
import os
import subprocess
import sys

import numpy as np

import mc27

BAND = 50  # pt
FIXTURES = [
    ('rest', 'b2-watch2', 182130.0955),  # at rest, before swipe 7's close
    ('closing-8', 'b2-watch2', 182130.1955),  # swipe 7, untracked, drawn as it went
    ('closing-15', 'b2-watch2', 182130.2289),
    ('closing-31', 'b2-watch2', 182130.2622),  # the captions off the top: the band alone
    ('opening-35', 'b2-watch2', 182133.0955),  # swipe 12's open, after its lift: the band alone
    ('off', 'b2-watch2', 182146.8954),  # Mission Control closed: the menu bar and windows
    ('rest-cursor', 'r2', 7795.0954),  # at rest, the pointer on Desktop 9's caption, before the grow
    # a close at 15 desktops, the captions' last rows over a menu bar item under the band, which the app's finder
    # once read as one caption's ink: the row at -16.2 where the band's edge has it at -24.1
    ('closing-24-menu-bar', 'b3-watch3', 265910.8714),
]


def frame(run, n, vf, width, height):
    out = subprocess.run([mc27.FFMPEG, '-v', 'error', '-i', run.movie('native'), '-vf',
                          f'select=eq(n\\,{n}),{vf}', '-frames:v', '1', '-f', 'rawvideo', '-pix_fmt', 'gray', '-'],
                         capture_output=True, check=True).stdout
    return np.frombuffer(out, np.uint8).reshape(height, width)


def main():
    runs, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    for name, run_name, t in FIXTURES:
        run = mc27.Run(os.path.join(runs, run_name))
        times = np.array(run.frames['native'])
        n = int(np.argmin(np.abs(times - t)))
        full = np.zeros((mc27.H, mc27.W), np.uint8)
        full[:100] = frame(run, n, 'crop=5120:100:0:0', 5120, 100)
        names = [b for b in run.bars if b.names_row()]
        xs = sorted(b.cx for b in names[0].buttons)
        band, caption = mc27.names_row_offset(full, xs[:2])
        small = frame(run, n, f'crop=5120:{BAND * 2}:0:0,scale=2560:{BAND}:flags=area', 2560, BAND)
        mc27.save_png(os.path.join(out, name + '.png'), small)
        print(f'{name}: {run_name} frame {n} at {times[n]:.4f}, film reads band {band}, captions {caption}')


main()
