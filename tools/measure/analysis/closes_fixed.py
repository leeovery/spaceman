"""Refits the thumbnails' closes from closes.py's printed tables, with the travel fixed instead of solved: the bar
leaves the film within about 6 frames, too few to fit its end as well as its curve.

    closes_fixed.py <"thumbnails"|"names row"> <travel-pt|free> <closes-output.txt>...

Pools every close from the thumbnails (Escape and click alike) in the files given, on the band's bottom edge (rows
26pt down, so it shows longest) and on the bar's detail where it matched well (match > 0.75 on 25+ rows), and fits
delay + duration + cubic Bézier from AX's `bar closed`, from the key or click down, and for clicks from click up.
"""
import re
import sys

import mc27

where = sys.argv[1]
travel = None if sys.argv[2] == "free" else float(sys.argv[2])
closes = []
for path in sys.argv[3:]:
    cur = None
    first = len(closes)  # film27's first close is the warm-up's, Escape while Mission Control is still opening
    for line in open(path):
        m = re.match(r'## (\w+) close from the (.+?), (the key|click down) at ([\d.]+)(?:, click up \+(\d+)ms)?', line)
        if m:
            cur = dict(kind=m.group(1), where=m.group(2), t=float(m.group(4)),
                       up=float(m.group(5)) / 1000 if m.group(5) else None, rows=[], file=path)
            closes.append(cur)
            continue
        if cur is None:
            continue
        m = re.match(r'AX bar closed \+(\d+)ms', line)
        if m:
            cur['closed'] = float(m.group(1)) / 1000
        m = re.match(r'f(\d+) \| +([+-]\d+) \| +([\d.na-]+) \| ([\d.]+) \| ([\d.]+) \| (\d+) \| +([\d.na-]+)', line)
        if m:
            cur['rows'].append(dict(ms=float(m.group(2)) / 1000, detail=float(m.group(3)), match=float(m.group(4)),
                                    rows=int(m.group(6)), band=float(m.group(7))))
    if len(closes) > first:
        closes[first]['warm_up'] = True
closes = [c for c in closes if not c.get('warm_up')]

thumbs = [c for c in closes if c['where'] == where and c['rows'] and c['rows'][0]['match'] > 0.95]
print(f'# {where} closes, travel {travel or "solved"}: {len(thumbs)} closes\n')
for what in ('band', 'detail'):
    for ref_name in ('AX bar closed', 'the key or click down', 'click up'):
        tracks = []
        for c in thumbs:
            if ref_name == 'click up' and c['up'] is None:
                continue
            ref = {'AX bar closed': c['closed'], 'the key or click down': 0.0, 'click up': c['up'] or 0}[ref_name]
            rows = c['rows']
            if what == 'band':
                pts = [(r['ms'], r['band']) for r in rows if r['band'] == r['band'] and (travel is None or r['band'] < travel)]
                # keep from the last frame at rest onwards
                moved = [i for i, p in enumerate(pts) if p[1] > 1]
                if not moved:
                    continue
                pts = pts[max(moved[0] - 1, 0):moved[-1] + 1]
            else:
                pts = [(r['ms'], r['detail']) for r in rows if r['match'] > 0.75 and r['rows'] >= 25]
            if len(pts) >= 3:
                tracks.append(dict(t=[p[0] for p in pts], v=[p[1] for p in pts], ref=ref, start=0.0, end=travel))
        if not tracks:
            continue
        fit = mc27.fit_robust(tracks)
        print('- ' + mc27.describe_fit(f'{what}, timed from {ref_name}', fit, ref_name) + f'; {len(tracks)} closes')
