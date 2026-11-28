"""Saves a crop of one film frame, in points, scaled up for viewing, with an optional pt grid.

    crop.py <run-folder> <native|shown> <frame|@uptime> <x0> <y0> <x1> <y1> <out.png> [zoom] [grid-pt]
"""
import sys

import numpy as np

import mc27

run = mc27.Run(sys.argv[1])
film = sys.argv[2]
which = sys.argv[3]
n = run.frame_at(film, float(which[1:])) if which.startswith('@') else int(which)
x0, y0, x1, y1 = (float(v) for v in sys.argv[4:8])
out = sys.argv[8]
zoom = int(sys.argv[9]) if len(sys.argv) > 9 else 4
grid = float(sys.argv[10]) if len(sys.argv) > 10 else 0
s = mc27.SCALE
img = np.array(run.film(film)[n, int(y0 * s):int(y1 * s), int(x0 * s):int(x1 * s)])
img = np.repeat(np.repeat(img, zoom, 0), zoom, 1)
rgb = np.stack([img] * 3, -1)
if grid:
    step = grid * s * zoom
    for k in np.arange(0, rgb.shape[1], step):
        rgb[:, int(k), :] = (255, 0, 0)
    for k in np.arange(0, rgb.shape[0], step):
        rgb[int(k), :, :] = (255, 0, 0)
mc27.save_png(out, rgb)
print(f'frame {n} at {run.frames[film][n]:.4f}')
