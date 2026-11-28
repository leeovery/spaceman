"""The closes: Escape and a click, from the names row and from the thumbnails, frame by frame.

    closes.py <run-folder>

For each `key escape` and each `click down` that closed Mission Control: the frame before the key (or the click) is
the template. In every later frame, the bar's detail (|dI/dx| + |dI/dy|, so a brightening background doesn't
matter) is matched against the template moved up by s points, s from -4 to 200 in half points, on the rows that are
still on the film and below the menu bar's 26pt (which comes back over the top of the screen as Mission Control
closes). The best s is how far the bar has gone up; the gain (frame detail / template detail at that s) near 1 means
the bar went without fading. Then: time from the key, or the click's down and up, to the first frame that moved;
when AX said `bar closed`; and delay + duration + cubic Bézier fits of the rise, with the end left free when the bar
leaves the film before it stops.
"""
import sys

import numpy as np

import mc27

run = mc27.Run(sys.argv[1])
film = run.film('native')
times = run.frames['native']
S = mc27.SCALE
XS = 4  # px step along x, for speed


def detail(f, y0, y1):
    img = f[y0:y1, ::XS].astype(np.float32)
    gx = np.abs(np.diff(img, axis=1))[:-1]
    gy = np.abs(np.diff(img, axis=0))[:, :-1]
    return gx + gy


def track(n0, n1, height_pt, mask_x=None, floor_pt=26):
    tpl_f = film[n0]
    Y1 = int(height_pt * S)
    tpl = detail(tpl_f, 0, Y1 + 1)  # rows 0..Y1-1
    if mask_x:
        tpl[:, mask_x[0] // XS:mask_x[1] // XS] = 0
    out = []
    for n in range(n0 + 1, n1 + 1):
        f = film[n]
        cur = detail(f, 0, Y1 + 1)
        best = None
        for s2 in range(-8, int(200 * S) + 1):  # shift in px, up
            # template row y lands at frame row y - s2; keep frame rows >= floor and < Y1
            floor = int(floor_pt * S)
            ys = np.arange(max(floor + s2, 0), Y1)
            ys = ys[(ys - s2 >= floor) & (ys - s2 < Y1)]
            if len(ys) < 12:
                continue
            a = tpl[ys]
            b = cur[ys - s2]
            na, nb = np.linalg.norm(a), np.linalg.norm(b)
            if na < 1e-6 or nb < 1e-6:
                continue
            score = float(np.sum(a * b) / (na * nb))
            if best is None or score > best[0]:
                gain = float(np.sum(a * b) / np.sum(a * a))
                best = (score, s2 / S, gain, len(ys))
        out.append((n, times[n]) + (best if best else (0, float('nan'), 0, 0)))
    return out


events = []
for t, e in run.events:
    if e == 'key escape' or e == 'click down':
        nxt = next((b for b in run.bars if b.t > t and not b.open), None)
        if nxt is None or nxt.t - t > 1:
            continue
        bar = run.bar_at(t)
        kind = 'names row' if bar and bar.names_row() else 'thumbnails' if bar and bar.thumbnails() else '?'
        up = next((tt for tt, ee in run.events if ee == 'click up' and tt > t), None) if e == 'click down' else None
        events.append((t, e, kind, up, nxt.t))

print(f'# {run.name}: the closes\n')
pool = {}
for t, e, kind, up, closed in events:
    n0 = run.frame_at('native', t)
    n1 = run.frame_at('native', t + 0.6)
    height = 42 if kind == 'names row' else 148
    pb = mc27.pointer_box(run, t)
    tr = track(n0, n1, height, (pb[0], pb[1]) if pb and pb[2] < height * S else None,
               0 if kind == 'names row' else 26)
    rest = [r for r in tr if abs(r[3]) < 0.25]
    first = next((r for r in tr if r[3] >= 0.75), None)
    prev = tr[tr.index(first) - 1] if first and tr.index(first) > 0 else (n0, times[n0])
    ref_name = 'the key' if e == 'key escape' else 'click down'
    ms = lambda x, ref=t: (x - ref) * 1000
    print(f'## {e.split()[1]} close from the {kind}, {ref_name} at {t:.3f}' + (f', click up +{ms(up):.0f}ms' if up else ''))
    print(f'AX bar closed +{ms(closed):.0f}ms' + (f' (+{ms(closed, up):.0f}ms after click up)' if up else ''))
    if first:
        print(f'first frame moved: f{first[0]} at +{ms(first[1]):.0f}ms (the frame before it +{ms(prev[1]):.0f}ms)'
              + (f'; from click up: +{ms(first[1], up):.0f}ms' if up else ''))
    # The band's bottom edge, in a strip at the left that is always band (x 2-30pt): it stays on the film longer
    # than the captions do. Searched from 26pt down for the thumbnails (the menu bar comes back over the top).
    rest_bb = mc27.band_bottom(film[n0], 2, 30, 1, height + 2)[0]
    floor = 1 if kind == 'names row' else 27
    band = {}
    for r in tr:
        bb, step = mc27.band_bottom(film[r[0]], 2, 30, floor, height + 2)
        band[r[0]] = (rest_bb - bb) if step >= 12 else float('nan')
    print('frame | ms | up by pt (bar detail) | match | gain | rows | band bottom up by pt')
    for r in tr:
        print(f'f{r[0]} | {ms(r[1]):+5.0f} | {r[3]:6.1f} | {r[2]:.3f} | {r[4]:.2f} | {r[5]} | {band[r[0]]:6.1f}')
    # fit the rise: the detail match while it holds, then the band edge while it shows
    if first:
        good = [r for r in tr if r[2] > 0.75 and r[5] >= 25 and not np.isnan(r[3])]
        bandpts = [(r[1], band[r[0]]) for r in tr if not np.isnan(band[r[0]]) and r[1] >= prev[1]
                   and (band[r[0]] > 1 or r[1] <= first[1])]
        key = (kind, e)
        pool.setdefault(key, []).append(dict(t=[r[1] for r in good], v=[r[3] for r in good], ref=t, start=0.0,
                                             end=None, up=up, band=bandpts, closed=closed))
    print()

print('## Fits (rise in pt, up; the end solved when the bar leaves the film)\n')
for (kind, e), tracks in pool.items():
    label = f'{e.split()[1]} from the {kind}'
    ref = 'the key' if e == 'key escape' else 'click down'
    for what, tr in (('bar detail', tracks),
                     ('band bottom edge', [dict(s, t=[p[0] for p in s['band']], v=[p[1] for p in s['band']])
                                           for s in tracks])):
        tr = [s for s in tr if len(s['t']) >= 3]
        if not tr:
            continue
        fit = mc27.fit_robust(tr)
        ends = ', '.join(f'{x:.0f}' for x in fit['ends'])
        print('- ' + mc27.describe_fit(f'{label}, {what}', fit, ref) + f'; {len(tr)} closes; travel solved {ends}pt')
        if e == 'click down':
            fa = mc27.fit_robust([dict(s, ref=s['up']) for s in tr])
            print('  ' + mc27.describe_fit('timed from click up', fa, 'click up'))
        fa = mc27.fit_robust([dict(s, ref=s['closed']) for s in tr])
        print('  ' + mc27.describe_fit('timed from AX bar closed', fa, 'bar closed'))
