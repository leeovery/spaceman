"""The trackpad's swipes in a `film27 --watch` run: where the names row is in every native frame against the dock
swipe's progress, while the fingers are down and after they lift.

    swipes.py <run-folder> [--frames]

The bar's offset from its rest place is read two ways in each frame, both in points, negative while it is above
rest:
- the band's bottom edge (`mc27.band_bottom` over x 400-540, a strip of the band with no caption and, on the owner's
  screen, no menu bar item), less its resting 40.53; seen from about 1.5pt on screen down to rest;
- the baseline of the Desktop 1 and 2 captions (`mc27.find_text`), less its resting 26.00; seen once they are on
  screen (baseline above 0.5).
The band is used where it shows (it shows longest); the captions are a check on it.

The progress is the dock swipe's field 124, from the log's `swipe <phase> <progress>` lines, linearly interpolated
between events, held at its last value after `ended`. An open has negative progress, a close positive; |p| is used.

Fingers down: offset = -G (1 - |p(t - L)|) for an open and -G |p(t - L)| for a close, with G (the travel) and L (the
screen's lag behind the event) fitted, on the frames from the bar's first showing to the lift (t - L before the
`ended` event). A second fit lets the line's intercept free too, to test that it is a straight line through the
rest place and the place off the screen.

After the lift: delay + duration + cubic Bezier from the `ended` event, from the offset the bar had at the lift
frame to rest (open) or to -G (close: off the film from -39, so the end is fixed at the fitted travel).

Then a damped spring (`mc27.fit_spring`), released at rest from the bar's place at the lift, one shared by the opens,
the closes, and all of them, critically damped and with its damping free.

With --frames, each frame's numbers are printed too.
"""
import sys

import numpy as np

import mc27

run = mc27.Run(sys.argv[1])
show_frames = '--frames' in sys.argv
film = run.film('native')
T = run.frames['native']

swipes, cur = [], None
ws1508 = []
for t, line in run.lines:
    parts = line.split()
    if parts[0] == 'swipe' and 'hid' in parts and len(parts) >= 3:
        phase, p = parts[1], float(parts[2])
        if phase == 'began':
            cur = dict(began=t, events=[])
            swipes.append(cur)
        if cur is not None:
            cur['events'].append((t, phase, p))
            if phase in ('ended', 'cancelled'):
                cur['ended'], cur['end_phase'], cur['end_p'] = t, phase, p
                cur = None
    elif parts[0] == 'ws' and parts[1] == '1508':
        ws1508.append(t)
for s in swipes:
    s['open'] = s['events'][-1][2] < 0
    ev = [(t, abs(p)) for t, ph, p in s['events']]
    s['et'] = np.array([e[0] for e in ev])
    s['ep'] = np.array([e[1] for e in ev])


def progress(s, t):
    """|p| at t, interpolated; 0 before the swipe began, its last value after it ended."""
    if t < s['et'][0]:
        return 0.0
    return float(np.interp(t, s['et'], s['ep']))


def measure(n):
    return mc27.names_row_offset(film[n], (586.5, 674.5))  # Desktop 1 and 2's AX centres at 16 desktops


print(f'# {run.name}: the trackpad swipes\n')
print('swipe | began | lift (ended) after | |p| at lift | speed at lift, |p|/s (last 50ms) | AX after began | '
      '1508s within the swipe and 0.6s after, ms from began')
for i, s in enumerate(swipes):
    s['frames'] = []
    end = s.get('ended', s['began'] + 3)
    for n in range(max(run.frame_at('native', s['began']) - 2, 0), min(run.frame_at('native', end + 0.8),
                                                                       len(T) - 1) + 1):
        band, cap = measure(n)
        s['frames'].append(dict(n=n, t=T[n], band=band, cap=cap))
    # repeated frames: the same picture as the one before
    prev = None
    for f in s['frames']:
        sig = (f['band'], f['cap'])
        f['repeat'] = sig == prev and f['band'] is not None
        prev = sig
    k = s['et'] >= end - 0.05
    speed = (s['ep'][-1] - s['ep'][k][0]) / max(s['et'][-1] - s['et'][k][0], 1e-3)
    s['speed'] = speed
    ax = next((b for b in run.bars if b.t > s['began']), None)
    w = [f'{(t - s["began"]) * 1000:+.0f}' for t in ws1508 if s['began'] - 0.05 < t < end + 0.6]
    print(f'{i + 1} {"open" if s["open"] else "close"} | {s["began"]:.3f} | +{(end - s["began"]) * 1000:.0f}ms | '
          f'{s.get("end_p", float("nan")):+.3f} | {speed:.2f} | '
          f'{"bar open" if ax and ax.open else "bar closed"} +{(ax.t - s["began"]) * 1000:.0f}ms | {", ".join(w)}')
print(f'\n1508s logged one by one: {len(ws1508)}; the counts line gives the rest.\n')

if show_frames:
    for i, s in enumerate(swipes):
        print(f'## swipe {i + 1} ({"open" if s["open"] else "close"}), began {s["began"]:.3f}, ended '
              f'+{(s.get("ended", 0) - s["began"]) * 1000:.0f}ms')
        print('frame | ms from began | |p| then | band offset | caption offset | repeat')
        for f in s['frames']:
            b = f'{f["band"]:+6.2f}' if f['band'] is not None else '     -'
            c = f'{f["cap"]:+6.2f}' if f['cap'] is not None else '     -'
            print(f'f{f["n"]} | {(f["t"] - s["began"]) * 1000:+5.0f} | {progress(s, f["t"]):.3f} | {b} | {c} | '
                  f'{"r" if f["repeat"] else ""}')
        print()


def down_samples(s, lag, use='band'):
    """(|p| at t - lag, offset) on the frames with the fingers down, from the bar's first showing."""
    out = []
    for f in s['frames']:
        v = f[use]
        if v is None or f['repeat']:
            continue
        tp = f['t'] - lag
        if tp < s['began'] or tp > s.get('ended', 1e18):
            continue
        if not s['open'] and f['t'] < s['began']:
            continue
        out.append((progress(s, tp), v))
    return out


def fit_down(group, use='band', free_intercept=False):
    """The best fit of the line over the lags tried; None where no lag has a frame with the fingers down, as a fast
    close's may not: the bar doesn't move until after its lift."""
    best = None
    for lag in np.arange(0.0, 0.2001, 0.002):
        P, V = [], []
        for s in group:
            for p, v in down_samples(s, lag, use):
                P.append(p)
                V.append(v)
        if not V:
            continue
        P, V = np.array(P), np.array(V)
        x = (1 - P) if group[0]['open'] else P  # offset = -G x (+ c)
        if free_intercept:
            A = np.stack([-x, np.ones_like(x)], 1)
            (g, c), *_ = np.linalg.lstsq(A, V, rcond=None)
        else:
            g, c = float(-(x @ V) / (x @ x)), 0.0
        r = -g * x + c - V
        rms = float(np.sqrt(np.mean(r * r)))
        if best is None or rms < best['rms']:
            best = dict(lag=lag, gain=g, intercept=c, rms=rms, worst=float(np.max(np.abs(r))), n=len(V))
    return best


print('## Fingers down: offset against progress\n')
for kind, group in (('opens', [s for s in swipes if s['open']]), ('closes', [s for s in swipes if not s['open']])):
    for use in ('band', 'cap'):
        for free in (False, True):
            f = fit_down(group, use, free)
            if f is None:
                print(f'- {kind}, {"band edge" if use == "band" else "caption baseline"}: no frames with the fingers '
                      f'down')
                continue
            line = (f'{kind}, {"band edge" if use == "band" else "caption baseline"}: lag {f["lag"] * 1000:.0f}ms, '
                    f'travel G {f["gain"]:.2f}pt')
            if free:
                line += f', intercept {f["intercept"]:+.2f}pt (free)'
            print(f'- {line}; {f["n"]} frames, rms {f["rms"]:.2f}, worst {f["worst"]:.2f}')
    # each swipe alone, band, through the rest place
    for s in group:
        f = fit_down([s])
        if f is None:
            print(f'  - swipe at {s["began"]:.3f} alone: no frames with the fingers down')
            continue
        print(f'  - swipe at {s["began"]:.3f} alone: lag {f["lag"] * 1000:.0f}ms, G {f["gain"]:.2f}, '
              f'rms {f["rms"]:.2f} on {f["n"]}')
    # lag profile, pooled
    prof = []
    for lag in (0, 0.017, 0.033, 0.05, 0.067, 0.083, 0.1, 0.133):
        samples = [sv for s in group for sv in down_samples(s, lag)]
        if not samples:
            continue
        P, V = (np.array(v) for v in zip(*samples))
        x = (1 - P) if group[0]['open'] else P
        g = float(-(x @ V) / (x @ x))
        prof.append(f'{lag * 1000:.0f}ms {np.sqrt(np.mean((-g * x - V) ** 2)):.2f}')
    print('  - rms against lag (G refitted at each): ' + ', '.join(prof))
print()

print('## After the lift: delay + duration + cubic Bezier from the `ended` event\n')
G = 44.0
springs = []
for kind, group in (('opens', [s for s in swipes if s['open']]), ('closes', [s for s in swipes if not s['open']])):
    tracks = []
    for s in group:
        if 'ended' not in s:
            continue
        lift = s['ended']
        pre = [f for f in s['frames'] if f['t'] <= lift and f['band'] is not None]
        post = [f for f in s['frames'] if f['t'] > lift and f['band'] is not None and not f['repeat']]
        if not pre or len(post) < 3:
            print(f'- swipe at {s["began"]:.3f}: {len(post)} frames after the lift, not fitted')
            continue
        start = pre[-1]['band']
        end = 0.0 if s['open'] else -G
        if s['open']:
            settle = next((f['t'] for f in post if abs(f['band']) < 0.1), None)
        else:
            settle = None
        # closes: keep the frames while the band shows; the end (-G) lies off the film
        pts = [(f['t'], f['band']) for f in post]
        pts = [(lift, start)] + pts
        track = dict(t=[p[0] for p in pts], v=[p[1] for p in pts], ref=lift, start=start, end=end)
        tracks.append(track)
        fit = mc27.fit_series([track], delays=np.arange(-0.04, 0.1, 0.004), durations=np.arange(0.08, 0.6, 0.01))
        p_lift = s['end_p']
        print(f'- swipe at {s["began"]:.3f}: lift at |p| {abs(p_lift):.3f}, {s["speed"]:.2f}/s; bar at {start:+.1f}pt'
              f' at the lift' + (f', at rest +{(settle - lift) * 1000:.0f}ms after it' if settle else '') +
              f'; fit: delay {fit["delay"] * 1000:.0f}ms, {fit["duration"] * 1000:.0f}ms, '
              f'{mc27.fmt_bezier(fit["curve"])}, rms {fit["rms"]:.2f}, worst {fit["worst"]:.2f} on {fit["n"]}')
        # its speed just after the lift against the finger's, in pt/ms
        f1 = [p for p in pts if lift < p[0] <= lift + 0.06]
        if f1:
            v_bar = (f1[-1][1] - start) / (f1[-1][0] - lift) / 1000
            print(f'  bar speed over the first {(f1[-1][0] - lift) * 1000:.0f}ms after the lift '
                  f'{abs(v_bar):.3f}pt/ms; the finger\'s, G x |p|/s, {G * s["speed"] / 1000:.3f}pt/ms')
    if len(tracks) >= 2:
        # pooled, normalised: each from its own start
        fit = mc27.fit_robust(tracks, delays=np.arange(-0.04, 0.1, 0.004), durations=np.arange(0.08, 0.6, 0.01))
        print('- ' + mc27.describe_fit(f'{kind} pooled', fit, 'the lift'))
    springs.extend((kind, tr) for tr in tracks)
print()


print('## After the lift: a spring from where the bar is at the lift, starting at rest\n')
for name, group in (('opens', [t for k, t in springs if k == 'opens']),
                    ('closes', [t for k, t in springs if k == 'closes']), ('all', [t for k, t in springs])):
    for label, zs in (('critically damped', [1.0]), ('damping free', np.arange(0.5, 2.01, 0.05))):
        e, w, z, d, worst, n = mc27.fit_spring(group, zs)
        settle = next(t for t in np.arange(0, 2, 0.001) if abs(mc27.spring(t, 1.0, w, z)) < 0.01)
        print(f'- {name}, {label}: w {w:.2f}/s, damping {z:.2f}, delay {d * 1000:.0f}ms; {n} samples, rms {e:.2f}, '
              f'worst {worst:.2f}; 40pt comes within 0.4pt of the end {(settle + d) * 1000:.0f}ms after the lift')
    for tr in group:
        e, w, z, d, worst, n = mc27.fit_spring([tr], [1.0])
        print(f'  - lift at {tr["ref"]:.3f}, from {tr["start"]:+.1f}pt: critically damped w {w:.2f}/s, delay '
              f'{d * 1000:.0f}ms, rms {e:.2f} on {n}')
print()
