"""Fits the grow from grow.py's CSV: when it starts, and delay + duration + cubic Bézier for each part.

    grow_fit.py <run-folder> <grow.csv>

Only grows from a resting names row are fitted (AX switching under 100ms after the pointer); those that began while
Mission Control was still opening (the closes round) are listed apart. Delays count from the pointer's first
sample at or above y 40 (the names row is 40pt tall), which an app sees as a mouse-moved event; the AX switch is
given on the same clock. A frame that repeats the one before it (the compositor skipped a refresh) is left out.

Captions (15 desktops): x is the caption's left edge, which the outgoing names caption and the incoming thumbnail
caption share through their crossfade; y is the top and bottom of all their ink. The first frame of the grow throws
the captions 11pt up; the y fits start from there (the jump is a step at the start), the x fits from rest.
"""
import collections
import csv
import sys

import numpy as np

import mc27

run = mc27.Run(sys.argv[1])
rows = list(csv.DictReader(open(sys.argv[2])))
fl = lambda v: float(v) if v not in ('', None) else None

grows = [t for t, m in run.marks if m == 'enter' and run.bar_at(t) and run.bar_at(t).names_row()]
expected = len(run.bar_at(grows[0]).buttons)
by = collections.OrderedDict()
for r in rows:
    by.setdefault((int(r['grow']), int(r['frame'])), []).append(r)


def records(gi):
    out, prev = [], None
    for (g, n), rs in by.items():
        if g != gi:
            continue
        r0 = rs[0]
        caps = [dict(l=fl(r['all_left']), r=fl(r['all_right']), t=fl(r['all_top']), b=fl(r['all_bottom']),
                     sl=fl(r['cap_left']), sr=fl(r['cap_right']), st=fl(r['cap_top']), sb=fl(r['cap_bottom']),
                     hidden=r['under_pointer'] == '1', c=fl(r['cap_contrast']))
                for r in rs if r['all_left'] not in ('', None) and fl(r['all_right']) - fl(r['all_left']) >= 25]
        rec = dict(n=n, t=float(r0['t']), band=fl(r0['band_bottom']), pic_bottom=fl(r0['pic_bottom']),
                   pic_top=fl(r0['pic_top']), sl=fl(r0['strip_left']), sr=fl(r0['strip_right']), caps=caps)
        sig = (rec['band'], rec['pic_bottom'], rec['sl'], rec['sr'],
               tuple((c['l'], c['t'], c['b']) for c in caps if not c['hidden']))
        rec['repeat'] = sig == prev
        prev = sig
        out.append(rec)
    return out


print(f'# {run.name}: grow fits ({expected} desktops)\n')
pool = collections.defaultdict(list)
timing = []
for gi, t_enter in enumerate(grows):
    recs = records(gi)
    moves = [p for p in run.pointer if p[0] >= t_enter]
    cross = next(p[0] for p in moves if p[2] <= 40)
    ax = next(b.t for b in run.bars if b.t > t_enter and b.open and not b.names_row())
    ms = lambda t, ref=cross: (t - ref) * 1000
    if ax - cross > 0.1:
        print(f'grow {gi} (mark enter {t_enter:.3f}): AX switched {ms(ax):.0f}ms after the pointer: Mission Control '
              f'was still opening; not fitted\n')
        continue
    rest = recs[0]
    # the first frame where a visible caption or the band moved (not the pointer's own masking)
    def moved(r):
        if abs(r['band'] - rest['band']) > 0.4:
            return True
        vis = [(a, b) for a, b in zip(r['caps'], rest['caps']) if not a['hidden'] and not b['hidden']]
        return any(abs(a['t'] - b['t']) > 0.6 or abs(a['l'] - b['l']) > 0.6 for a, b in vis)
    first = next(r for r in recs if moved(r))
    before = recs[recs.index(first) - 1]
    band_first = next(r for r in recs if abs(r['band'] - rest['band']) > 0.4)
    band_before = recs[recs.index(band_first) - 1]
    settle = recs[-1]
    timing.append((gi, ms(ax), ms(before['t']), ms(first['t']), ms(band_before['t']), ms(band_first['t'])))
    use = [r for r in recs if not r['repeat']]
    print(f'grow {gi} (mark enter {t_enter:.3f}): pointer y<=40 at {ms(cross, t_enter):.0f}ms after mark enter; '
          f'AX switch +{ms(ax):.0f}ms; captions first move between +{ms(before["t"]):.0f} and +{ms(first["t"]):.0f}ms; '
          f'band between +{ms(band_before["t"]):.0f} and +{ms(band_first["t"]):.0f}ms; repeated frames in the motion: '
          f'{[r["n"] for r in recs if r["repeat"] and first["t"] < r["t"] < first["t"] + 0.7]}')
    pool['band bottom'].append(dict(t=[r['t'] for r in use], v=[r['band'] for r in use], ref=cross,
                                    start=rest['band'], end=settle['band'], g=gi, ax=ax))
    pics = [r for r in use if r['pic_bottom'] and r['t'] >= first['t'] and r['pic_bottom'] > 3 and
            r['pic_top'] is not None and r['pic_top'] < 60]
    if pics:
        pool['pictures bottom edge'].append(dict(t=[r['t'] for r in pics], v=[r['pic_bottom'] for r in pics],
                                                 ref=cross, start=None, end=settle['pic_bottom'], g=gi, ax=ax))
        sl = [r for r in pics if r['sl'] is not None]
        pool['strip left end (first picture)'].append(dict(t=[r['t'] for r in sl], v=[r['sl'] for r in sl],
                                                           ref=cross, start=None, end=settle['sl'], g=gi, ax=ax))
        if expected == 16:
            sr = [r for r in pics if r['sr'] is not None]
            pool['strip right end (last picture)'].append(dict(t=[r['t'] for r in sr], v=[r['sr'] for r in sr],
                                                               ref=cross, start=None, end=settle['sr'], g=gi, ax=ax))
    if expected == 16:
        # the names row's captions: when they go, and whether they fade or cut
        # a names caption is a group where one was at rest (left edge and top within 2pt), whatever its contrast
        rest_boxes = [(c['l'], c['t']) for c in rest['caps'] if not c['hidden']]
        at_rest = lambda r: [c for c in r['caps'] if not c['hidden'] and
                             any(abs(c['l'] - l) <= 2 and abs(c['t'] - t) <= 2 for l, t in rest_boxes)]
        named = [r for r in recs if len(at_rest(r)) >= 12]
        last = named[-1]
        after = recs[recs.index(last) + 1]
        cons = [c['c'] for c in at_rest(last)]
        rest_cons = [c['c'] for c in at_rest(rest)]
        left = at_rest(after)
        print(f'   names captions: last shown in frame {last["n"]} at +{ms(last["t"]):.0f}ms (contrast median '
              f'{np.median(cons):.0f}, at rest {np.median(rest_cons):.0f}; top {np.median([c["t"] for c in at_rest(last)]):.1f}'
              f'), gone in frame {after["n"]} at +{ms(after["t"]):.0f}ms ({len(left)} caption-like groups left in the '
              f'top 30pt); AX switch +{ms(ax):.0f}ms')
    if expected == 15:
        n_end = len(settle['caps'])
        for k in range(min(len(rest['caps']), n_end, expected)):
            r0, r1 = rest['caps'][k], settle['caps'][k]
            if r0['hidden'] or r1['hidden']:
                continue
            pts = [(r['t'], r['caps'][k]) for r in use if len(r['caps']) >= n_end and k < len(r['caps'])
                   and not r['caps'][k]['hidden'] and len(r['caps']) == len(rest['caps'][:n_end]) or
                   (len(r['caps']) == n_end and r['t'] >= first['t'] and not r['caps'][k]['hidden'])]
            pts = [(t, c) for t, c in pts if c['l'] is not None]
            if len(pts) < 8:
                continue
            pool['caption left edge (x)'].append(dict(t=[p[0] for p in pts], v=[p[1]['l'] for p in pts], ref=cross,
                                                      start=r0['l'], end=r1['l'], g=gi, ax=ax, k=k))
            jump = first['caps'][k]
            ypts = [(t, c) for t, c in pts if t >= first['t']]
            pool['caption ink top (y)'].append(dict(t=[p[0] for p in ypts], v=[p[1]['t'] for p in ypts], ref=cross,
                                                    start=jump['t'], end=r1['t'], g=gi, ax=ax, k=k))
            pool['caption ink bottom (y)'].append(dict(t=[p[0] for p in ypts], v=[p[1]['b'] for p in ypts],
                                                       ref=cross, start=jump['b'], end=r1['b'], g=gi, ax=ax, k=k))
        # crossfade: where both captions show, the faint ink runs past the strong ink's right edge
        cf = []
        for r in recs:
            if r['t'] < first['t'] or len(r['caps']) < n_end:
                continue
            extra = [c['r'] - c['sr'] for c in r['caps'] if not c['hidden']]
            wide = [c['r'] - c['l'] for c in r['caps'] if not c['hidden']]
            cf.append(f'{ms(r["t"]):.0f}ms: +{np.median(extra):.1f}pt (width {np.median(wide):.1f})')
        print('   ink past the strong caption\'s right edge (median over captions): ' + '; '.join(cf[:20]))
    print()

print('## When the grow starts (ms after the pointer reached y <= 40)\n')
print('grow | AX switch | captions: last still frame, first moved | band: last still, first moved')
for g, a, b, c, d, e in timing:
    print(f'{g} | {a:.0f} | {b:.0f}, {c:.0f} | {d:.0f}, {e:.0f}')

print('\n## Fits, the grows pooled, from the pointer reaching y <= 40\n')
for name in ('band bottom', 'pictures bottom edge', 'strip left end (first picture)', 'strip right end (last picture)',
             'caption left edge (x)', 'caption ink top (y)', 'caption ink bottom (y)'):
    tracks = pool.get(name)
    if not tracks:
        continue
    fit = mc27.fit_robust(tracks)
    print('- ' + mc27.describe_fit(name, fit, 'the pointer') + f' ({len(tracks)} tracks)')
    starts = sorted(set(round(s, 1) for s in fit['starts']))
    print(f'  starts {starts[:8]}{"..." if len(starts) > 8 else ""}; ends '
          f'{sorted(set(round(s["end"], 1) for s in tracks))[:8]}')
    # the same with each grow timed from its AX switch instead
    alt = [dict(s, ref=s['ax']) for s in tracks]
    fa = mc27.fit_robust(alt)
    print('  ' + mc27.describe_fit('timed from the AX switch instead', fa, 'AX'))
