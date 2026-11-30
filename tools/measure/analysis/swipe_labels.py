"""What Spaceman's labels did during a swipe, frame by frame, against the native names row: the baseline for the
labels' own motion.

    swipe_labels.py <run-folder> <swipe-began-uptime>... [--x0 549 --x1 556]

For each swipe that began at one of the uptimes given (a `swipe began` line's time, to the ms), every `labels.mov`
frame from 50ms before it to 900ms after: the dock swipe's |progress| then, the native names row's offset from rest
(`mc27.names_row_offset` on the native frame shown at that time: the band edge, and the Desktop 1 and 2 captions),
and Desktop 1's label plate in `labels.mov`: its top and bottom (rows darker than the magenta by more than 6 levels,
in a strip of the plate's left padding, x0..x1 pt, clear of its text) and its opacity (1 - plate luma / magenta luma;
the plate is black at full opacity, the magenta luma 73). At rest the plate runs from y 11 to 31, over a caption
whose baseline is at 26.
"""
import sys

import numpy as np

import mc27

args = sys.argv[1:]
x0 = float(args[args.index('--x0') + 1]) if '--x0' in args else 549
x1 = float(args[args.index('--x1') + 1]) if '--x1' in args else 556
run = mc27.Run(args[0])
begins = [float(a) for a in args[1:] if a[0].isdigit() and a.count('.') == 1 and float(a) > 1000]
native, labels = run.film('native'), run.film('labels')
TL = run.frames['labels']
MAGENTA = 73.0
sw = []
for t, line in run.lines:
    p = line.split()
    if p[0] == 'swipe' and 'hid' in p:
        sw.append((t, p[1], abs(float(p[2]))))


def plate(n):
    prof = np.median(np.asarray(labels[n, :120, int(x0 * 2):int(x1 * 2)], float), axis=1)
    rows = np.where(prof < MAGENTA - 6)[0]
    if len(rows) == 0:
        return None
    return rows[0] / 2, (rows[-1] + 1) / 2, 1 - float(np.median(prof[rows])) / MAGENTA


for b in begins:
    s0 = next(s for s in sw if s[1] == 'began' and abs(s[0] - b) < 0.002)
    events = []
    for s in sw[sw.index(s0):]:
        events.append(s)
        if s[1] in ('ended', 'cancelled'):
            break
    et, ep = np.array([e[0] for e in events]), np.array([e[2] for e in events])
    print(f'## swipe began {s0[0]:.3f}, {events[-1][1]} +{(events[-1][0] - s0[0]) * 1000:.0f}ms at '
          f'|p| {events[-1][2]:.3f}\n')
    print('labels frame | ms | |p| | native band offset | native caption offset | plate top | plate bottom | opacity')
    for n in range(run.frame_at('labels', b - 0.05), run.frame_at('labels', b + 0.9) + 1):
        t = TL[n]
        p = float(np.interp(t, et, ep)) if t >= et[0] else 0.0
        band, cap = mc27.names_row_offset(native[run.frame_at('native', t)], (586.5, 674.5))
        pl = plate(n)
        fmt = lambda v: f'{v:+6.2f}' if v is not None else '     -'
        print(f'f{n} | {(t - b) * 1000:+5.0f} | {p:.3f} | {fmt(band)} | {fmt(cap)} | '
              + (f'{pl[0]:5.1f} | {pl[1]:5.1f} | {pl[2]:.2f}' if pl else '- | - | 0'))
    print()
