"""Mission Control opened and closed without a swipe: the names row's slide in at every open, and its slide out at
every close from the names row, against the window server's event 1508 and AX.

    keyboard.py <run-folder>... [--frames]

Opens: every `open Mission Control` (film27's `open -a`) and `key ctrl-up` that opened it. Closes: every `key escape`
and `click down` that closed it from a resting names row. The names row's offset from its rest place is read in
every native frame with `mc27.names_row_offset` (the band's bottom edge, and the Desktop 1 and 2 captions).

1508 is logged only by runs since film27 registered for the window server's events (probe here); r1, r2 and e2
log none, so their opens are timed from AX's first open bar instead, which comes within 5ms of 1508 where both are
logged (AX is sampled every 10ms).

An open interrupted by a close within 0.6s (film27's warm-up) is left out.

Fits, every open pooled, from the bar's first showing to rest, from -44pt (the travel the swipes give), timed from
AX's first open bar (standing in for 1508) and from the command (the `open` line or the key):
- delay + duration + cubic Bezier, on the band edge and on the caption baseline;
- a damped spring released at rest from -44, critically damped and with its damping free (`mc27.fit_spring`).
Closes from the names row are checked against the notes' section 4 fit (from AX `bar closed`: delay 27ms, 243ms,
(0.222, 0.060, 0.270, 1.005), travel 44pt), then refitted, as a curve and as a spring.
"""
import sys

import numpy as np

import mc27

S4 = dict(delay=0.027, duration=0.243, curve=(0.222, 0.060, 0.270, 1.005), travel=44.0)
show_frames = '--frames' in sys.argv
opens, closes = [], []
for folder in [a for a in sys.argv[1:] if not a.startswith('--')]:
    run = mc27.Run(folder)
    film, T = run.film('native'), run.frames['native']
    ws1508 = [t for t, line in run.lines if line.startswith('ws 1508')]
    commands = [(t, 'open -a') for t, line in run.lines if line.startswith('open Mission Control, try')
                or line == 'open -a Mission Control']
    commands += [(t, 'ctrl-up') for t, e in run.events if e == 'key ctrl-up']
    for t, how in sorted(commands):
        ax = next((b for b in run.bars if b.t > t), None)
        if ax is None or not ax.open or ax.t - t > 1:
            continue
        if any(0 < et - t < 0.6 for et, e in run.events if e in ('key escape', 'click down')):
            continue  # the warm-up: Escape lands while the bar is still opening, so it never reaches rest
        xs = [ax.by_number()[k].cx for k in (1, 2)]
        frames = []
        for n in range(run.frame_at('native', ax.t) - 3, run.frame_at('native', ax.t + 0.45) + 1):
            band, cap = mc27.names_row_offset(film[n], xs)
            frames.append(dict(n=n, t=T[n], band=band, cap=cap))
        w = next((x for x in ws1508 if abs(x - ax.t) < 0.05), None)
        opens.append(dict(run=run.name, how=how, cmd=t, ax=ax.t, ws=w, frames=frames, count=len(ax.buttons)))
    for t, e in run.events:
        if e not in ('key escape', 'click down'):
            continue
        before = run.bar_at(t)
        nxt = next((b for b in run.bars if b.t > t and not b.open), None)
        if not (before and before.names_row()) or nxt is None or nxt.t - t > 1:
            continue
        if any(m == 'warm-up' and 0 < t - mt < 0.3 for mt, m in run.marks):
            continue  # the warm-up's Escape lands while the bar is still opening
        xs = [before.by_number()[k].cx for k in (1, 2)]
        frames = []
        for n in range(run.frame_at('native', t) - 1, run.frame_at('native', nxt.t + 0.4) + 1):
            band, cap = mc27.names_row_offset(film[n], xs)
            frames.append(dict(n=n, t=T[n], band=band, cap=cap))
        w = next((x for x in ws1508 if 0 <= x - t < 1), None)
        closes.append(dict(run=run.name, how=e, cmd=t, ax=nxt.t, ws=w, frames=frames))

print('# The opens and closes without a swipe\n')
print('## Opens\n')
print('run | how | desktops | AX first open bar, ms after the command | 1508 against AX | first frame with band '
      '(ms after AX, offset) | at rest (ms after AX)')
for o in opens:
    fr = o['frames']
    first = next((f for f in fr if f['band'] is not None and f['t'] > o['ax']), None)
    rest = next((f for f in fr if f['band'] is not None and abs(f['band']) < 0.1 and f['t'] > o['ax']), None)
    o['first'], o['rest'] = first, rest
    ws = f'{(o["ws"] - o["ax"]) * 1000:+.1f}ms' if o['ws'] else 'not logged'
    print(f'{o["run"]} | {o["how"]} | {o["count"]} | +{(o["ax"] - o["cmd"]) * 1000:.0f} | {ws} | '
          + (f'+{(first["t"] - o["ax"]) * 1000:.0f}, {first["band"]:+.1f}' if first else '-') + ' | '
          + (f'+{(rest["t"] - o["ax"]) * 1000:.0f}' if rest else '-'))
print()
if show_frames:
    for o in opens:
        print(f'### {o["run"]} {o["how"]} at {o["cmd"]:.3f}, AX {o["ax"]:.3f}')
        for f in o['frames']:
            b = f'{f["band"]:+6.2f}' if f['band'] is not None else '     -'
            c = f'{f["cap"]:+6.2f}' if f['cap'] is not None else '     -'
            print(f'f{f["n"]} | {(f["t"] - o["ax"]) * 1000:+5.0f} | {b} | {c}')
        print()


def open_tracks(ref, start, use='band'):
    out = []
    for o in opens:
        if o['first'] is None:
            continue
        pts, prev = [], None
        for f in o['frames']:
            v = f[use]
            if f['t'] < o['first']['t'] - 0.02:
                continue
            if v is None:
                # before the band shows, it is above the screen; after rest, it stays
                continue
            if prev is not None and v == prev:
                continue  # a repeated picture
            prev = v
            pts.append((f['t'], v))
            if abs(v) < 0.05 and len(pts) > 2:
                break
        out.append(dict(t=[p[0] for p in pts], v=[p[1] for p in pts], ref=o[ref], start=start, end=0.0))
    return out


print('### Fits, every open pooled\n')
# The open starts fast and has a long tail: the plain ease-in-outs fit_series starts its search from lose it, so
# the search starts from an ease-out instead.
EASE_OUT = [0.02, 0.32, 0.15, 0.6, 0.3, 1.0]
for ref, ref_name in (('ax', "AX's first open bar (1508)"), ('cmd', 'the command')):
    for use in ('band', 'cap'):
        tracks = [t for t in open_tracks(ref, -44.0, use) if len(t['t']) >= 3]
        fit = mc27.fit_robust(tracks, init=EASE_OUT)
        what = 'band edge' if use == 'band' else 'caption baseline'
        print('- ' + mc27.describe_fit(f'{what}, from -44', fit, ref_name) + f'; {len(tracks)} opens')
    tracks = [t for t in open_tracks(ref, -44.0, 'band') if len(t['t']) >= 3]
    for label, zs in (('critically damped', [1.0]), ('damping free', np.arange(0.7, 1.51, 0.05))):
        e, w, z, d, worst, n = mc27.fit_spring(tracks, zs, delays=np.arange(-0.04, 0.12, 0.002))
        print(f'- band edge, a spring from -44 at rest: {label}, w {w:.2f}/s, damping {z:.2f}, released '
              f'{d * 1000:.0f}ms after {ref_name}; {n} samples, rms {e:.2f}, worst {worst:.2f}')
print()

print('## Closes from the names row\n')
print('run | how | AX bar closed after it | 1508 against AX | section 4 fit on the band edge: rms / worst, n')
tracks = []
for c in closes:
    pts, prev = [], None
    for f in c['frames']:
        if f['band'] is None or f['t'] < c['cmd']:
            continue
        if prev is not None and f['band'] == prev:
            continue
        prev = f['band']
        pts.append((f['t'], f['band']))
    # keep from the last frame at rest to the last that shows the band
    moved = [i for i, p in enumerate(pts) if p[1] < -0.5]
    if not moved:
        continue
    pts = pts[max(moved[0] - 1, 0):moved[-1] + 1]
    t = np.array([p[0] for p in pts]) - c['ax']
    v = np.array([p[1] for p in pts])
    model = -S4['travel'] * mc27.bezier((t - S4['delay']) / S4['duration'], *S4['curve'])
    r = model - v
    ws = f'{(c["ws"] - c["ax"]) * 1000:+.1f}ms' if c['ws'] else 'not logged'
    print(f'{c["run"]} | {c["how"]} at {c["cmd"]:.3f} | +{(c["ax"] - c["cmd"]) * 1000:.0f}ms | {ws} | '
          f'{np.sqrt(np.mean(r * r)):.2f} / {np.max(np.abs(r)):.2f}, {len(r)}')
    tracks.append(dict(t=list(t + c['ax']), v=list(v), ref=c['ax'], start=0.0, end=-S4['travel']))
if tracks:
    fit = mc27.fit_robust(tracks)
    print('\n- refitted, travel 44: ' + mc27.describe_fit('band edge', fit, 'AX bar closed')
          + f'; {len(tracks)} closes')
    for label, zs in (('critically damped', [1.0]), ('damping free', np.arange(0.7, 1.51, 0.05))):
        e, w, z, d, worst, n = mc27.fit_spring(tracks, zs, delays=np.arange(-0.04, 0.12, 0.002))
        print(f'- band edge, a spring from rest to -44: {label}, w {w:.2f}/s, damping {z:.2f}, released '
              f'{d * 1000:.0f}ms after AX bar closed; {n} samples, rms {e:.2f}, worst {worst:.2f}')
print()
