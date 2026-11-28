"""Leaving the bar: what the thumbnails do after the pointer leaves them, from track_thumbs.py's CSV.

    leave.py <run-folder> <thumbs.csv>

For each `mark leave` (the pointer glides from the thumbnails' middle to 1300,700 over 0.25s, then rests 1s): per
frame, the first picture's left edge, the last one's right edge, the widest picture and how many captions show,
against the pointer leaving the band (its first sample below y 146) and the AX bar's changes. Fits the slide when
there is one. Also, for each session, where the strip sat during the sweeps (does it ever slide while hovering?).
"""
import collections
import csv
import sys

import numpy as np

import mc27

run = mc27.Run(sys.argv[1])
rows = list(csv.DictReader(open(sys.argv[2])))
frames = collections.OrderedDict()
for r in rows:
    frames.setdefault(int(r['frame']), []).append(r)
n_desk = max(len(b.buttons) for b in run.bars if b.open)


def state(rs):
    pics = [r for r in rs if float(r['right']) - float(r['left']) >= 40]
    if not pics:
        return None
    w = [float(p['right']) - float(p['left']) for p in pics]
    return dict(n=len(pics), left=float(pics[0]['left']), right=float(pics[-1]['right']), maxw=max(w),
                caps=sum(1 for p in rs if p['cap_left']), first_cx=(float(pics[0]['left']) + float(pics[0]['right'])) / 2)


print(f'# {run.name}: leaving the bar ({n_desk} desktops)\n')
pool = collections.defaultdict(list)
for t_leave in [t for t, m in run.marks if m == 'leave']:
    t_again = next(t for t, m in run.marks if t > t_leave and m == 'enter again')
    exit_t = next(p[0] for p in run.pointer if p[0] > t_leave and p[2] > 146)
    ax_changes = [b for b in run.bars if t_leave - 0.05 < b.t < t_again]
    seq = [(n, float(rs[0]['t']), state(rs)) for n, rs in frames.items() if t_leave - 0.1 <= float(rs[0]['t']) < t_again]
    seq = [s for s in seq if s[2]]
    ms = lambda t: (t - exit_t) * 1000
    print(f'## leave at {t_leave:.3f}: the pointer leaves the band (y > 146) at {exit_t:.3f}')
    for b in ax_changes:
        if b.open and b.buttons:
            bs = sorted(b.buttons, key=lambda x: x.cx)
            print(f'   AX {ms(b.t):+.0f}ms: first {bs[0].cx:.1f} w {bs[0].w:.2f}, last {bs[-1].cx:.1f}, widest '
                  f'{max(x.w for x in bs):.1f}')
        else:
            print(f'   AX {ms(b.t):+.0f}ms: {"closed" if not b.open else "open, no buttons"}')
    print('frame | ms after the pointer left | pictures | first left | last right | widest | captions | first cx')
    prev = None
    changed = []
    for n, t, s in seq:
        sig = (s['n'], s['left'], s['right'], s['maxw'], s['caps'])
        if sig != prev:
            print(f'f{n} | {ms(t):+5.0f} | {s["n"]} | {s["left"]:7.1f} | {s["right"]:7.1f} | {s["maxw"]:6.1f} | '
                  f'{s["caps"]} | {s["first_cx"]:7.1f}')
            changed.append((n, t, s))
        prev = sig
    last_change = changed[-1][1] if changed else None
    print(f'last change at {ms(last_change):+.0f}ms; the bar stays thumbnails until enter again '
          f'({ms(t_again):+.0f}ms): {"yes" if all(b.thumbnails() for b in ax_changes if b.open and b.buttons) else "no"}\n')
    # the slide: the first picture's centre, start and end from rest
    full = [(t, s) for n, t, s in seq if s['n'] >= n_desk - 3]
    if len(full) > 5:
        start, end = seq[0][2]['first_cx'], seq[-1][2]['first_cx']
        if abs(end - start) > 3:
            pts = [(t, s['first_cx']) for t, s in full if t >= exit_t - 0.05]
            ax_t = next((b.t for b in ax_changes if b.t > exit_t), exit_t)
            pool['first picture centre'].append(dict(t=[p[0] for p in pts], v=[p[1] for p in pts], ref=exit_t,
                                                     start=start, end=end, ax=ax_t))
        lw = [(t, s['maxw']) for t, s in full if t >= exit_t - 0.05]
        if lw and abs(lw[0][1] - lw[-1][1]) > 3:
            ax_t = next((b.t for b in ax_changes if b.t > exit_t), exit_t)
            pool['widest picture width'].append(dict(t=[p[0] for p in lw], v=[p[1] for p in lw], ref=exit_t,
                                                     start=lw[0][1], end=lw[-1][1], ax=ax_t))

for name, tracks in pool.items():
    fit = mc27.fit_robust(tracks)
    print('- ' + mc27.describe_fit(name, fit, 'the pointer leaving the band') + f'; {len(tracks)} leaves')
    fa = mc27.fit_robust([dict(s, ref=s["ax"]) for s in tracks])
    print('  ' + mc27.describe_fit('timed from the AX change', fa, 'AX'))

print('\n## Where the strip sat while hovering\n')
for t0, m in run.marks:
    if m != 'slow sweep':
        continue
    t1 = next(t for t, mm in run.marks if t > t0 and mm == 'leave')
    sts = [state(rs) for n, rs in frames.items() if t0 <= float(rs[0]['t']) <= t1]
    sts = [s for s in sts if s and s['n'] >= 10]
    fc = [s['first_cx'] for s in sts]
    print(f'sweeps from {t0:.1f}: {len(sts)} frames; first picture centre {min(fc):.1f}..{max(fc):.1f}; pictures '
          f'on screen {min(s["n"] for s in sts)}..{max(s["n"] for s in sts)}')
