"""Magnification while hovering (the sweeps), from track_thumbs.py's CSV and the AX log.

    magnify.py <run-folder> <thumbs.csv>

1. AX against the film: for each lag L, each film frame is compared with the AX sample in force at (frame time + L):
   every thumbnail's filmed width against its AX width (through a straight line fitted at that lag) and its filmed
   centre against its AX centre. The L with the least error is how far AX runs behind the film.
2. The caption under the hovered thumbnail: where it sits against its picture, whether it scales with it, and how it
   comes and goes as the pointer moves from one thumbnail to the next.
3. The ends: the first picture's left edge and the last one's right edge through every phase, to see whether the
   strip slides.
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

# sweep windows: slow sweep .. leave, per session
windows = []
for t, m in run.marks:
    if m == 'slow sweep':
        end = next((mt for mt, mm in run.marks if mt > t and mm == 'leave'), None)
        windows.append((t, end))
in_sweep = lambda t: any(a <= t <= b for a, b in windows)

n_desk = max(len(b.buttons) for b in run.bars if b.open)
film = []  # (t, [(left, right, top, bottom, cap...)] sorted) with exactly n_desk pictures
for n, rs in frames.items():
    t = float(rs[0]['t'])
    pics = [r for r in rs if float(r['right']) - float(r['left']) >= 60]
    if len(pics) != n_desk or not in_sweep(t):
        continue
    film.append((n, t, pics))
print(f'# {run.name}: magnification while hovering ({n_desk} desktops)\n')
print(f'{len(film)} film frames in the sweeps with all {n_desk} pictures found; '
      f'{sum(1 for b in run.bars if b.open and in_sweep(b.t))} AX samples logged in them\n')

ft = np.array([f[1] for f in film])
fw = np.array([[float(p['right']) - float(p['left']) for p in f[2]] for f in film])
fc = np.array([[(float(p['right']) + float(p['left'])) / 2 for p in f[2]] for f in film])


def ax_at(times):
    w, c = [], []
    for t in times:
        b = run.bar_at(t)
        bs = sorted(b.buttons, key=lambda x: x.cx) if b and b.open and b.buttons else None
        if not bs or len(bs) != n_desk:
            w.append([np.nan] * n_desk)
            c.append([np.nan] * n_desk)
        else:
            w.append([x.w for x in bs])
            c.append([x.cx for x in bs])
    return np.array(w), np.array(c)


print('## 1. How far AX runs behind the film\n')
print('lag ms | width rms pt | width worst | centre rms pt | centre worst | hovered-width rms | line film = a*AX + b')
best = None
results = []
for lag in range(-60, 161, 4):
    aw, ac = ax_at(ft + lag / 1000)
    ok = ~np.isnan(aw)
    a, b = np.polyfit(aw[ok], fw[ok], 1)
    rw = fw[ok] - (a * aw[ok] + b)
    rc = (fc - ac)[ok]
    rc = rc - np.median(rc)
    hov = np.nanargmax(aw, axis=1)
    hw = fw[np.arange(len(fw)), hov] - (a * aw[np.arange(len(aw)), hov] + b)
    hw = hw[~np.isnan(hw)]
    results.append((lag, float(np.sqrt(np.mean(rw ** 2))), float(np.max(np.abs(rw))), float(np.sqrt(np.mean(rc ** 2))),
                    float(np.max(np.abs(rc))), float(np.sqrt(np.mean(hw ** 2))), a, b))
for r in results:
    if r[0] % 12 == 0 or r == min(results, key=lambda x: x[1]):
        print(f'{r[0]:4d} | {r[1]:5.2f} | {r[2]:6.2f} | {r[3]:5.2f} | {r[4]:6.2f} | {r[5]:5.2f} | {r[6]:.4f}, {r[7]:+.2f}')
bw = min(results, key=lambda x: x[1])
bc = min(results, key=lambda x: x[3])
# finer around the best
fine = []
for lag in np.arange(bw[0] - 6, bw[0] + 6.1, 1):
    aw, ac = ax_at(ft + lag / 1000)
    ok = ~np.isnan(aw)
    a, b = np.polyfit(aw[ok], fw[ok], 1)
    rw = fw[ok] - (a * aw[ok] + b)
    rc = (fc - ac)[ok]
    rc = rc - np.median(rc)
    fine.append((lag, float(np.sqrt(np.mean(rw ** 2))), float(np.sqrt(np.mean(rc ** 2))), a, b, float(np.median((fc - ac)[ok]))))
fw_best = min(fine, key=lambda x: x[1])
fc_best = min(fine, key=lambda x: x[2])
print(f'\nbest lag by widths: {fw_best[0]:.0f}ms (rms {fw_best[1]:.2f}pt; film width = {fw_best[3]:.4f} x AX width '
      f'{fw_best[4]:+.2f}); by centres: {fc_best[0]:.0f}ms (rms {fc_best[2]:.2f}pt, median film-AX centre '
      f'{fc_best[5]:+.2f}pt); at lag 0: width rms {results[[r[0] for r in results].index(0)][1]:.2f}pt, centre rms '
      f'{results[[r[0] for r in results].index(0)][3]:.2f}pt')

# AX update cadence while magnifying
ts = [b.t for b in run.bars if b.open and in_sweep(b.t)]
gaps = np.diff(ts) * 1000
print(f'AX samples while sweeping: {len(ts)}, gap between logged changes median {np.median(gaps):.1f}ms, '
      f'p10 {np.percentile(gaps, 10):.1f}, p90 {np.percentile(gaps, 90):.1f}')

print('\n## 2. The caption under the hovered thumbnail\n')
caps = []
for n, t, pics in film:
    for k, p in enumerate(pics):
        if p['cap_left']:
            l, r, top, bot = (float(p[x]) for x in ('left', 'right', 'top', 'bottom'))
            cl, cr, ct, cb = (float(p[x]) for x in ('cap_left', 'cap_right', 'cap_top', 'cap_base'))
            caps.append(dict(n=n, t=t, k=k, w=r - l, pcx=(l + r) / 2, bottom=bot, ccx=(cl + cr) / 2, cw=cr - cl,
                             top=ct, base=cb, contrast=float(p['cap_contrast'])))
print(f'{len(caps)} captions found in {len(film)} frames ({len(set(c["n"] for c in caps))} frames with one)')
if caps:
    w = np.array([c['w'] for c in caps])
    dx = np.array([c['ccx'] - c['pcx'] for c in caps])
    db = np.array([c['base'] - c['bottom'] for c in caps])
    ch = np.array([c['base'] - c['top'] for c in caps])
    base = np.array([c['base'] for c in caps])
    print(f'picture widths with a caption: {w.min():.1f}..{w.max():.1f}pt')
    print(f'caption centre minus picture centre: median {np.median(dx):+.2f}, p5 {np.percentile(dx, 5):+.2f}, '
          f'p95 {np.percentile(dx, 95):+.2f}pt')
    print(f'baseline minus picture bottom: median {np.median(db):.2f}, p5 {np.percentile(db, 5):.2f}, '
          f'p95 {np.percentile(db, 95):.2f}pt; baseline itself {np.median(base):.2f} '
          f'(p5 {np.percentile(base, 5):.2f}, p95 {np.percentile(base, 95):.2f})')
    a, b = np.polyfit(w, base, 1)
    print(f'baseline against picture width: baseline = {a:.4f} x width {b:+.2f}')
    a2, b2 = np.polyfit(w, ch, 1)
    print(f'cap height against picture width: cap height = {a2:.4f} x width {b2:+.2f} (median {np.median(ch):.2f}pt: '
          f'{"scales" if abs(a2) * (w.max() - w.min()) > 0.75 else "does not scale"})')
    for lo, hi in ((126, 135), (135, 145), (145, 152), (152, 160)):
        sel = (w >= lo) & (w < hi)
        if sel.any():
            print(f'  pictures {lo}-{hi}pt wide: {sel.sum()} captions, baseline {np.median(base[sel]):.2f}, '
                  f'baseline-bottom {np.median(db[sel]):.2f}, cap height {np.median(ch[sel]):.2f}, '
                  f'text width "Desktop N" median {np.median(np.array([c["cw"] for c in caps])[sel]):.2f}')
    # hover changes: the caption's desktop changing from one frame to the next
    print('\nhover changes (frame, ms since the previous frame, desktop before -> after, contrast after):')
    by_n = collections.OrderedDict()
    for c in caps:
        by_n.setdefault(c['n'], []).append(c)
    film_n = [f[0] for f in film]
    prev = None
    shown = 0
    for n in film_n:
        cur = by_n.get(n)
        ks = tuple(c['k'] for c in cur) if cur else ()
        if prev is not None and ks != prev and shown < 30:
            t = run.frames['native'][n]
            p = run.pointer_at(t)
            print(f'  f{n} {prev} -> {ks} contrast {[round(c["contrast"]) for c in cur] if cur else "-"} '
                  f'pointer x {p[1]:.0f}')
            shown += 1
        prev = ks
    cs = np.array([c['contrast'] for c in caps])
    print(f'caption contrast: median {np.median(cs):.0f}, p5 {np.percentile(cs, 5):.0f}, min {cs.min():.0f}')

print('\n## 3. The ends: does the strip slide?\n')
for (a, b) in windows:
    for (pt, pm) in [(t, m) for t, m in run.marks if a <= t <= b]:
        nxt = next((t for t, m in run.marks if t > pt), b)
        seg = [(n, t, pics) for n, t, pics in film if pt <= t < nxt]
        if not seg:
            continue
        L = [float(p[0]['left']) for _, _, p in [(n, t, pics) for n, t, pics in seg] for p in [pics]]
        R = [float(p[-1]['right']) for _, _, p in [(n, t, pics) for n, t, pics in seg] for p in [pics]]
        print(f'session at {a:.1f}, {pm}: {len(seg)} frames: first picture left edge {min(L):.1f}..{max(L):.1f}, '
              f'last picture right edge {min(R):.1f}..{max(R):.1f}')
