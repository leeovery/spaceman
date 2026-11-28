"""Compares native.mov and shown.mov frame by frame on the same clock: for every 10th native frame, the shown frame
presented at the same time, and where they differ by more than 24 levels.

    compare_films.py <run-folder>
"""
import sys

import numpy as np

import mc27

run = mc27.Run(sys.argv[1])
a, b = run.film('native'), run.film('shown')
ta, tb = run.frames['native'], run.frames['shown']
boxes, same, n = [], 0, 0
for i in range(0, len(ta), 10):
    j = run.frame_at('shown', ta[i] + 1e-4)
    if j < 0 or abs(tb[j] - ta[i]) > 0.002:
        continue
    n += 1
    d = np.abs(a[i].astype(np.int16) - b[j].astype(np.int16)) > 24
    if not d.any():
        same += 1
        continue
    ys, xs = np.where(d)
    boxes.append((i, xs.min() / 2, xs.max() / 2, ys.min() / 2, ys.max() / 2, int(d.sum())))
print(f'{run.name}: {n} frame pairs on the same clock; {same} identical within 24 levels')
regions = {}
for i, x0, x1, y0, y1, c in boxes:
    key = (round(x0, -1), round(y0, -1))
    regions.setdefault(key, []).append((i, x0, x1, y0, y1, c))
for k, v in sorted(regions.items(), key=lambda kv: -len(kv[1]))[:8]:
    i, x0, x1, y0, y1, c = v[0]
    print(f'  {len(v)} pairs differ around x {x0:.0f}-{x1:.0f}, y {y0:.0f}-{y1:.0f} (e.g. native frame {i}, {c} px)')
