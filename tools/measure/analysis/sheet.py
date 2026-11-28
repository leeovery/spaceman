"""Stacks a region of consecutive frames into one image, each labelled by frame index on its left in a grey bar,
for eyeballing a motion.

    sheet.py <run-folder> <native|shown> <t0> <t1> <x0> <y0> <x1> <y1> <out.png> [every-nth=1] [px-per-pt=1]
"""
import sys

import numpy as np

import mc27

run = mc27.Run(sys.argv[1])
film = sys.argv[2]
t0, t1 = float(sys.argv[3]), float(sys.argv[4])
x0, y0, x1, y1 = (float(v) for v in sys.argv[5:9])
out = sys.argv[9]
every = int(sys.argv[10]) if len(sys.argv) > 10 else 1
ppp = float(sys.argv[11]) if len(sys.argv) > 11 else 1.0
f = run.film(film)
a, b = run.frame_at(film, t0), run.frame_at(film, t1)
rows = []
step = int(round(2 / ppp)) if ppp < 2 else 1
for n in range(max(a, 0), b + 1, every):
    img = np.array(f[n, int(y0 * 2):int(y1 * 2):step, int(x0 * 2):int(x1 * 2):step])
    # a frame-index tick bar: n mod 10 as a run of bright pixels on the left
    bar = np.zeros((img.shape[0], 24), np.uint8)
    bar[:, :] = 40
    bar[: min(img.shape[0], (n % 10 + 1) * 3), :12] = 255
    bar[: min(img.shape[0], (n // 10 % 10 + 1) * 3), 12:] = 160
    rows.append(np.hstack([bar, img]))
    rows.append(np.full((2, img.shape[1] + 24), 255, np.uint8))
mc27.save_png(out, np.vstack(rows))
print('frames', a, b, [f'{run.frames[film][n] - t0:.3f}' for n in range(max(a, 0), b + 1, every)])
