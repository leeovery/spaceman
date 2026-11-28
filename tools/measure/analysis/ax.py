"""Prints the AX bar in force at each given uptime: each button's centre, size and left/right edges, in points.

    ax.py <run-folder> <uptime>...
"""
import sys

import mc27

run = mc27.Run(sys.argv[1])
for t in (float(v) for v in sys.argv[2:]):
    bar = run.bar_at(t)
    p = run.pointer_at(t)
    print(f'{t}: sample at {bar.t:.4f}, pointer {p[1:] if p else "-"}, group {bar.group}')
    for b in bar.buttons or []:
        print(f'   {b.title:11s} cx {b.cx:8.2f} cy {b.cy:6.2f} w {b.w:7.2f} h {b.h:7.2f}  '
              f'left {b.cx - b.w / 2:8.2f} right {b.cx + b.w / 2:8.2f} top {b.cy - b.h / 2:6.2f} bottom {b.cy + b.h / 2:6.2f}')
