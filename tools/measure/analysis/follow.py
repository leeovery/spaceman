"""Stacks crops that follow one caption through a motion, from grow.py's CSV, scaled up, for checking a crossfade.

    follow.py <run-folder> <grow.csv> <grow-index> <caption-index k> <frame0> <frame1> <out.png> [zoom=4]
"""
import csv
import sys

import numpy as np

import mc27

run = mc27.Run(sys.argv[1])
rows = [r for r in csv.DictReader(open(sys.argv[2])) if r['grow'] == sys.argv[3] and r['k'] == sys.argv[4]]
f0, f1 = int(sys.argv[5]), int(sys.argv[6])
out = sys.argv[7]
zoom = int(sys.argv[8]) if len(sys.argv) > 8 else 4
film = run.film('native')
tiles = []
for r in rows:
    n = int(r['frame'])
    if not f0 <= n <= f1:
        continue
    cx = (float(r['cap_left']) + float(r['cap_right'])) / 2
    cy = (float(r['cap_top']) + float(r['cap_bottom'])) / 2
    x0, y0 = int((cx - 45) * 2), int(max(cy - 14, 0) * 2)
    img = np.array(film[n, y0:y0 + 56, max(x0, 0):max(x0, 0) + 180])
    img = np.repeat(np.repeat(img, zoom, 0), zoom, 1)
    tiles.append(img)
    tiles.append(np.full((3, img.shape[1]), 255, np.uint8))
    print(n, r['t'], f'cx {cx:.1f} cy {cy:.1f} box {float(r["cap_right"]) - float(r["cap_left"]):.1f}x'
          f'{float(r["cap_bottom"]) - float(r["cap_top"]):.1f} contrast {r["cap_contrast"]}')
mc27.save_png(out, np.vstack(tiles))
