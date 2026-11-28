"""Tracks the thumbnails and the captions under them in every frame of a run while the AX bar reports thumbnails,
and writes one CSV row per thumbnail per frame.

    track_thumbs.py <run-folder> [t0 t1] > thumbs.csv

Columns: frame, t (uptime), k (index of the thumbnail from the left in this frame), left, right, top, bottom
(the thumbnail's visible picture, pt; the current desktop's includes its ring), cap_left, cap_right, cap_top,
cap_base, cap_contrast (the caption under it, if any), px, py (pointer). Frames in a motion the detector can't
read give fewer or odd rows: filter downstream (e.g. on the count of thumbnails).
"""
import sys

import mc27

run = mc27.Run(sys.argv[1])
t0 = float(sys.argv[2]) if len(sys.argv) > 2 else 0
t1 = float(sys.argv[3]) if len(sys.argv) > 3 else 1e12
film = run.film('native')
times = run.frames['native']
print('frame,t,k,left,right,top,bottom,cap_left,cap_right,cap_top,cap_base,cap_contrast,px,py')
for n, t in enumerate(times):
    if t < t0 or t > t1:
        continue
    bar = run.bar_at(t)
    if bar is None or not bar.open or not bar.thumbnails():
        continue
    f = film[n]
    pb = mc27.pointer_box(run, t)
    p = run.pointer_at(t)
    for k, (l, r) in enumerate(mc27.find_thumbnails(f, mask_boxes=[pb] if pb else ())):
        rows = mc27.thumbnail_rows(f, l, r)
        top, bottom = rows if rows else (float('nan'), float('nan'))
        cap = mc27.find_text(f, l, r, bottom + 1, 143) if rows and bottom < 135 else None
        c = (f"{cap['left']:.2f},{cap['right']:.2f},{cap['cap_top']:.2f},{cap['baseline']:.2f},{cap['contrast']:.0f}"
             if cap else ',,,,')
        print(f'{n},{t:.6f},{k},{l:.2f},{r:.2f},{top:.2f},{bottom:.2f},{c},{p[1]:.1f},{p[2]:.1f}')
