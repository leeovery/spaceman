"""Checks a run's films against its log: frame counts, each frame's pts against its logged time, dropped frames,
and how alike native and shown are. Decodes the films into the cache on the way.

    check_films.py <run-folder> [--decode]
"""
import subprocess
import sys

import numpy as np

import mc27

run = mc27.Run(sys.argv[1])
for film in ('native', 'shown'):
    pts = subprocess.run(['/opt/homebrew/bin/ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries',
                          'packet=pts_time', '-of', 'csv=p=0', run.movie(film)], stdout=subprocess.PIPE,
                         text=True, check=True).stdout.split()
    pts = sorted(float(p) for p in pts)
    log = run.frames[film]
    n = min(len(pts), len(log))
    diff = [(log[i] - log[0]) - pts[i] for i in range(n)]
    gaps = np.diff(log)
    print(f'{film}: {len(pts)} frames in the film, {len(log)} logged; '
          f'max |logged - pts| {max(abs(d) for d in diff) * 1000:.3f} ms; '
          f'frame gaps: median {np.median(gaps) * 1000:.2f} ms, {np.sum(gaps > 0.025)} gaps over 25ms')
    drops = [t for t, f in run.dropped if f == film]
    if drops:
        bursts = []
        for t in drops:
            if bursts and t - bursts[-1][1] < 0.2:
                bursts[-1][1] = t
                bursts[-1][2] += 1
            else:
                bursts.append([t, t, 1])
        for a, b, c in bursts:
            print(f'   dropped {c} frames between {a:.3f} and {b:.3f}')

if '--decode' in sys.argv:
    a, b = run.film('native'), run.film('shown')
    n = min(len(a), len(b))
    worst = []
    for i in range(0, n, 25):
        d = np.abs(a[i].astype(np.int16) - b[i].astype(np.int16))
        worst.append((int(d.max()), float(d.mean()), i))
    worst.sort(reverse=True)
    print('native vs shown, every 25th frame: worst max-diff', worst[:5])
