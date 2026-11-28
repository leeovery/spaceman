"""The crossfade in the grow at 15 desktops: how strong the outgoing names caption still is, frame by frame.

    crossfade.py <run-folder> <grow.csv> [grow-index=0]

The two captions share their left edge, and the outgoing one (14pt) is about 8pt wider than the incoming one (12pt),
so its last digit sticks out past the incoming caption's right edge. The peak ink there, against the names caption's
contrast at rest, is the outgoing caption's opacity. Uses every caption not under the pointer; prints the median.
"""
import collections
import csv
import sys

import numpy as np

import mc27

run = mc27.Run(sys.argv[1])
gi = sys.argv[3] if len(sys.argv) > 3 else '0'
rows = [r for r in csv.DictReader(open(sys.argv[2])) if r['grow'] == gi and r['cap_left']]
film = run.film('native')
S = mc27.SCALE
grows = [t for t, m in run.marks if m == 'enter' and run.bar_at(t).names_row()]
t_enter = grows[int(gi)]
cross = next(p[0] for p in run.pointer if p[0] >= t_enter and p[2] <= 40)
by = collections.OrderedDict()
for r in rows:
    by.setdefault(int(r['frame']), []).append(r)
rest_contrast = None
print(f'# {run.name} grow {gi}: the outgoing names caption\'s opacity (ink past the incoming caption / names ink)\n')
print('frame | ms after the pointer | median opacity of the outgoing caption | captions')
for n, rs in by.items():
    rs = [r for r in rs if r['under_pointer'] != '1' and float(r['cap_right']) - float(r['cap_left']) > 40]
    if not rs:
        continue
    f = film[n].astype(np.float32)
    if rest_contrast is None:
        rest_contrast = np.median([float(r['cap_contrast']) for r in rs])
    ops = []
    for r in rs:
        l, rr = float(r['cap_left']), float(r['cap_right'])
        top, bot = float(r['all_top']), float(r['all_bottom'])
        y0, y1 = int((top - 1) * S), int((bot + 1) * S)
        x0, x1 = int((rr + 1.0) * S), int((l + 72) * S)
        if x1 - x0 < 4 or y1 - y0 < 4:
            continue
        strip = f[y0:y1, x0:x1]
        bg = np.median(f[y0:y1, int((l + 75) * S):int((l + 95) * S)], axis=1, keepdims=True)
        ops.append(float((strip - bg).max()) / rest_contrast)
    if ops:
        print(f'f{n} | {(float(rs[0]["t"]) - cross) * 1000:+5.0f} | {np.median(ops):.2f} | {len(ops)}')
