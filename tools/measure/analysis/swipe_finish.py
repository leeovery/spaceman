"""What macOS 27's Spaces Bar does once a swipe's fingers lift, across `film27 --watch` runs: which way each swipe
finishes (or whether it snaps back), what AX and 1508 say meanwhile, and the curve of the finish.

    swipe_finish.py <run-folder>... [--frames]

Every dock swipe of motion 2 (motion 1 is a burst of whole-unit events, not fingers) is classed by the bar's state
on the native film just before it begins and by its way (negative progress opens):
- open: up from a closed bar;     close: down from an open bar;
- up while open: up from an open bar, the gesture that would open Mission Control, made while it is open;
- down while closed: down from a closed bar.
Its outcome is the bar's state on the film 400ms after the lift, or just before the next swipe if sooner: open (the
names row at rest), closed (no row), or moving.

The row is `mc27.names_row_offset`'s: the Desktop 1 and 2 captions' baseline where both show, else the band's
bottom edge, in points from rest, negative above it; on screen from 0 to about -38.5. The finish is fitted on the
native film's new pictures after the lift: frames whose row differs from the frame before by more than 0.1pt, so the
refreshes WindowManager doesn't draw (its holds) drop out, and the picture after a hold counts at its own time.

1. Every swipe: its class, |p| and speed at the lift, the outcome, and AX and 1508 against the start and the lift.
2. The closes: where the row is at the lift, when it first moves, and the holds after the lift.
3. The swipes up while open: the row, the events and AX.
4. The close's finish: per swipe and pooled, against springs released at the lift (from the row on screen at the
   lift, or from the app's trail at lift - 60ms; omega, delay and the finger's speed carried in, each fixed or free),
   against the ordinary close (section 4 of the notes) joined where the row is, or run from rest released at AX
   `bar closed`, with a release for each swipe, and against a fixed-duration curve.
5. The open's finish: omega per swipe against the speed at the lift, one omega for all, and a speed rule.
"""
import math
import sys

import numpy as np

import mc27

G = 44.0
LAG = {True: 0.044, False: 0.060}  # opening, closing: the screen behind the events, fingers down (section 7)
OMEGA = {True: 24.25, False: 22.25}  # the finish measured on swipe1
VISIBLE = (-38.5, -0.3)  # the row's offsets the film reads in motion
LATE = 0.4  # s after the lift at which the outcome is read
OMEGAS = np.arange(10, 80.01, 0.25)
DELAYS = np.arange(-0.03, 0.1201, 0.002)
WIDE = np.arange(-0.15, 0.1501, 0.002)

paths = [a for a in sys.argv[1:] if not a.startswith('--')]
show_frames = '--frames' in sys.argv


def parse(run):
    swipes, cur = [], None
    for t, line in run.lines:
        parts = line.split()
        if parts[0] != 'swipe' or 'hid' not in parts or len(parts) < 3:
            continue
        if parts[parts.index('motion') + 1] != '2':
            continue
        phase, raw = parts[1], float(parts[2])
        if phase == 'began':
            cur = dict(began=t, events=[], raw=[])
            swipes.append(cur)
        if cur is not None:
            cur['events'].append((t, phase, abs(raw)))
            cur['raw'].append(raw)
            if phase in ('ended', 'cancelled'):
                cur['ended'], cur['phase_end'] = t, phase
                cur = None
    swipes = [s for s in swipes if 'ended' in s]
    for s, nxt in zip(swipes, swipes[1:] + [None]):
        s['next'] = nxt['began'] if nxt else math.inf
        s['up'] = s['raw'][-1] < 0
        s['et'] = np.array([e[0] for e in s['events']])
        s['ep'] = np.array([e[2] for e in s['events']])
        moved = [(t, p) for t, ph, p in s['events'] if ph != 'began']
        s['tt'], s['tp'] = np.array([m[0] for m in moved]), np.array([m[1] for m in moved])
        k = s['et'] >= s['ended'] - 0.05
        s['lift_speed'] = (s['ep'][-1] - s['ep'][k][0]) / max(s['et'][-1] - s['et'][k][0], 1e-3)
        d = np.diff(s['ep']) / np.maximum(np.diff(s['et']), 1e-3)
        s['peak_speed'] = float(np.max(d)) if len(d) else 0.0
        s['reversed'] = float(np.max(s['ep']) - s['ep'][-1])  # how far the fingers turned back before the lift
    return swipes


class Film:
    def __init__(self, path):
        self.run = mc27.Run(path)
        self.native = self.run.film('native')
        self.TN = np.array(self.run.frames['native'])
        self.swipes = parse(self.run)
        self._row = {}
        self.ws = [(t, line) for t, line in self.run.lines if line.startswith('ws 1508')]
        for s in self.swipes:
            s['film'] = self
            s['state0'] = self.state(s['began'] - 0.02)
            # down from a bar still finishing an open counts as a close (marked), up from one finishing a close as
            # an open
            s['kind'] = {('closed', True): 'open', ('open', True): 'up while open', ('moving', True): 'open',
                         ('closed', False): 'down while closed'}.get((s['state0'], s['up']), 'close')
            s['mid'] = s['state0'] == 'moving'
            at = min(s['ended'] + LATE, s['next'] - 0.02)
            s['outcome'] = 'past the film\'s end' if at > self.TN[-1] else self.state(at, near=2.0)

    def row_n(self, n):
        if n not in self._row:
            band, cap = mc27.names_row_offset(self.native[n], (586.5, 674.5))
            self._row[n] = cap if cap is not None else band
        return self._row[n]

    def row_at(self, t):
        return self.row_n(self.run.frame_at('native', t))

    def state(self, t, near=0.5):
        o = self.row_at(t)
        if o is None:
            return 'closed'
        return 'open' if abs(o) < near else 'moving'

    def frames(self, t0, t1):
        """(time, row, new picture) for each native frame from t0 to t1."""
        out, prev = [], self.row_at(t0 - 1e-4)
        for n in np.where((self.TN >= t0) & (self.TN <= t1))[0]:
            o = self.row_n(n)
            new = o is not None and (prev is None or abs(o - prev) > 0.1)
            out.append((float(self.TN[n]), o, new))
            prev = o
        return out

    def ax(self, t0, t1):
        return [(b.t, 'open' if b.open else 'closed') for b in self.run.bars if t0 <= b.t < t1]


films = [Film(p) for p in paths]
swipes = [s for f in films for s in f.swipes]


def name(s):
    return f'{s["film"].run.name} {s["film"].swipes.index(s) + 1}' + (' (mid-finish)' if s['mid'] else '')


def ms(v):
    return f'{v * 1000:+.0f}'


# -- 1. every swipe --
print(f'# What the Spaces Bar does after a swipe\'s lift: {", ".join(f.run.name for f in films)}\n')
print('## 1. Every swipe\n')
print('Times in ms. AX: each change of the AX sample from 50ms before the start to the next swipe, from the start '
      '(s) and from the lift (l). 1508: the logged ones (the first 5 of a run) in the same window.\n')
print('swipe | class | outcome | lift after | |p| at lift | |p|/s at lift | peak |p|/s | turned back | AX | 1508')
for s in swipes:
    f = s['film']
    t1 = min(s['next'], s['ended'] + 1.0)
    ax = '; '.join(f'{w} s{ms(t - s["began"])} l{ms(t - s["ended"])}' for t, w in f.ax(s['began'] - 0.05, t1))
    ws = ', '.join(f's{ms(t - s["began"])} l{ms(t - s["ended"])}' for t, _ in f.ws if s['began'] - 0.05 <= t < t1)
    print(f'{name(s)} | {s["kind"]} | {s["outcome"]} | {ms(s["ended"] - s["began"])} | {s["ep"][-1]:.3f} | '
          f'{s["lift_speed"]:.2f} | {s["peak_speed"]:.2f} | {s["reversed"]:.3f} | {ax or "-"} | {ws or "-"}')
print()
for kind in ('close', 'open'):
    g = [s for s in swipes if s['kind'] == kind]
    done = [s for s in g if s['outcome'] == ('closed' if kind == 'close' else 'open')]
    if g:
        print(f'- {kind}s: {len(done)} of {len(g)} finished their way; |p| at the lift '
              f'{min(s["ep"][-1] for s in g):.3f}-{max(s["ep"][-1] for s in g):.3f}, speed '
              f'{min(s["lift_speed"] for s in g):.2f}-{max(s["lift_speed"] for s in g):.2f} |p|/s; turned back '
              f'up to {max(s["reversed"] for s in g):.3f}')
print()


def trail(s, t):
    if len(s['tt']) == 0 or t < s['tt'][0]:
        return 0.0
    return float(np.interp(t, s['tt'], s['tp']))


def offset_of(s, p):
    return -G * (1 - p) if s['kind'] == 'open' else -G * p


def end_of(s):
    return 0.0 if s['kind'] == 'open' else -G


# -- 2. the closes --
closes = [s for s in swipes if s['kind'] == 'close']
print('## 2. The closes: the row at the lift, its first move, and the holds after\n')
print('row at lift: the frame on screen at the lift. trail: where the app\'s model has it then (-G times |p| 60ms '
      'before). first move: the first frame 0.3pt or more above rest, from the start and the lift. holds: '
      'frames from the lift to +200ms that repeat the row while it is off rest (marked = in the sequence). AX: '
      '`bar closed` from the start.\n')
print('swipe | |p| at lift | |p|/s | AX closed | row at lift | trail | first move s / l | holds after the lift, ms | '
      'row after the lift, every frame to +200ms')
for s in closes:
    f = s['film']
    at = f.row_at(s['ended'])
    first = next(((t, o) for t, o, _ in f.frames(s['began'], s['ended'] + 0.4) if o is None or o < -0.3), None)
    seq = f.frames(s['ended'], s['ended'] + 0.2)
    holds = [ms(t - s['ended']) for t, o, new in seq if not new and o is not None and o < -0.3]
    axc = next((t for t, w in f.ax(s['began'] - 0.05, s['next']) if w == 'closed'), None)
    s['ax_closed'] = axc
    print(f'{name(s)} | {s["ep"][-1]:.3f} | {s["lift_speed"]:.2f} | {ms(axc - s["began"]) if axc else "-"} | '
          f'{at:+.2f} | '
          f'{offset_of(s, trail(s, s["ended"] - LAG[False])):+.2f} | '
          f'{ms(first[0] - s["began"])} / {ms(first[0] - s["ended"])} | {", ".join(holds) or "none"} | '
          + ' '.join(f'{ms(t - s["ended"])}:{"off" if o is None else f"{o:.1f}"}{"" if new else "="}'
                     for t, o, new in seq))
print()

# -- 3. up while open --
ups = [s for s in swipes if s['kind'] == 'up while open']
print('## 3. Swipes up while the bar is open\n')
for s in ups:
    f = s['film']
    rows = [o for _, o, _ in f.frames(s['began'] - 0.05, min(s['ended'] + 0.6, s['next']))]
    moved = max((abs(o) for o in rows if o is not None), default=None)
    gone = sum(o is None for o in rows)
    print(f'- {name(s)}: began {s["began"]:.3f}, lift +{(s["ended"] - s["began"]) * 1000:.0f}ms at |p| '
          f'{s["ep"][-1]:.3f}, peak {np.max(s["ep"]):.3f}, first event {s["raw"][0]:+.4f}, last {s["raw"][-1]:+.4f}; '
          f'{len(s["events"])} events; the row over {len(rows)} frames to lift +600ms: furthest from rest '
          f'{moved if moved is None else f"{moved:.2f}pt"}, {gone} frames without it')
print()


# -- 4. the close's finish --
def spring_from(s, tau, x0, omega, speed=0.0):
    end = end_of(s)
    return end + mc27.spring(tau, x0 - end, omega, 1.0, -speed if x0 > end else speed)


POSTS = {}


def post(s, after=0.0, until=0.45):
    """New pictures of the row from `after` past the lift, on screen and moving."""
    key = (id(s), after, until)
    if key not in POSTS:
        POSTS[key] = _post(s, after, until)
    return POSTS[key]


def _post(s, after, until):
    f = s['film']
    return [(t - s['ended'], o) for t, o, new in f.frames(s['ended'] + after, min(s['ended'] + until, s['next']))
            if new and o is not None and VISIBLE[0] < o < VISIBLE[1]]


def screen_start(s):
    o = s['film'].row_at(s['ended'])
    return 0.0 if o is None else o


def app_start(s):
    return offset_of(s, trail(s, s['ended'] - LAG[s['kind'] == 'open']))


def finger_start(s):
    return offset_of(s, s['ep'][-1])


def finger_speed(s):
    return G * s['lift_speed']


def ordinary(tau, omega):
    """The ordinary close (notes, section 4): a critically damped spring from rest at 0 to -44."""
    return -G + mc27.spring(tau, G, omega, 1.0)


def joined(s, tau, x0, omega):
    """The ordinary close entered where the row is at the lift: run on from the point of its curve at x0."""
    t0 = np.interp(-x0, -ordinary(np.arange(0, 0.6, 0.0005), omega), np.arange(0, 0.6, 0.0005))
    return ordinary(tau + t0, omega)


def fit(group, model, omegas=(None,), delays=(0.0,), ks=(0.0,), per_swipe_delay=False, after=0.0):
    """Best (rms, worst, n, omega, delay, k) over the group's new pictures after the lift."""
    data = [(s, np.array([p[0] for p in post(s, after)]), np.array([p[1] for p in post(s, after)])) for s in group]
    data = [d for d in data if len(d[1])]
    if not data:
        return None
    best = None
    for w in omegas:
        for k in ks:
            if per_swipe_delay:
                rs, dl = [], []
                for s, tau, v in data:
                    e = [(float(np.sum(np.square(model(s, tau - d, w, k) - v))), d) for d in delays]
                    b = min(e)
                    rs.append(model(s, tau - b[1], w, k) - v)
                    dl.append(b[1])
                r = np.concatenate(rs)
                e = float(np.sqrt(np.mean(r * r)))
                if best is None or e < best[0]:
                    best = (e, float(np.max(np.abs(r))), len(r), w, dl, k)
                continue
            for d in delays:
                r = np.concatenate([model(s, tau - d, w, k) - v for s, tau, v in data])
                e = float(np.sqrt(np.mean(r * r)))
                if best is None or e < best[0]:
                    best = (e, float(np.max(np.abs(r))), len(r), w, d, k)
    return best


def desc(b):
    if b is None:
        return '-'
    extra = []
    if b[3] is not None:
        extra.append(f'omega {b[3]:.2f}')
    if isinstance(b[4], list):
        extra.append('delays ' + ', '.join(ms(d) for d in b[4]))
    elif b[4]:
        extra.append(f'delay {ms(b[4])}ms')
    if b[5]:
        extra.append(f'k {b[5]:.2f}')
    return f'{b[0]:.2f} / {b[1]:.2f} on {b[2]}' + (f'; {", ".join(extra)}' if extra else '')


def sp(start, omega=None):
    """A spring from `start` released at the lift (+ delay), omega fixed (the way's) unless fitted."""
    return lambda s, tau, w, k: spring_from(s, tau, start(s), OMEGA[s['kind'] == 'open'] if w is None else w,
                                            k * finger_speed(s))


CLOSE_MODELS = (
    ('screen, omega 22.25', sp(screen_start), dict()),
    ('screen, omega free', sp(screen_start), dict(omegas=OMEGAS)),
    ('screen, omega and delay free', sp(screen_start), dict(omegas=OMEGAS, delays=DELAYS)),
    ('screen, omega free, finger speed x k', sp(screen_start), dict(omegas=OMEGAS[::2], ks=np.arange(0, 3.01, 0.25))),
    ('app trail, omega 22.25', sp(app_start), dict()),
    ('app trail, omega and delay free', sp(app_start), dict(omegas=OMEGAS, delays=DELAYS)),
    ('finger at lift, omega and delay free', sp(finger_start), dict(omegas=OMEGAS, delays=DELAYS)),
    ('ordinary close joined at the screen, omega free', lambda s, tau, w, k: joined(s, tau, screen_start(s), w),
     dict(omegas=OMEGAS[::2])),
    ('ordinary close joined at the screen, omega and delay free',
     lambda s, tau, w, k: joined(s, tau, screen_start(s), w), dict(omegas=OMEGAS[::2], delays=DELAYS[::2])),
    ('screen, omega free, a delay for each swipe', sp(screen_start),
     dict(omegas=OMEGAS[::2], delays=WIDE, per_swipe_delay=True)),
    ('the ordinary close from rest, released at AX `bar closed` + delay, omega free and delay free',
     lambda s, tau, w, k: ordinary(tau + (s['ended'] - s['ax_closed']), w), dict(omegas=OMEGAS[::2], delays=WIDE)),
)

print('## 4. The close\'s finish, from the lift\n')
print('rms / worst, pt, on n new pictures of the row after the lift; fitted values after. "screen": released from '
      'the row on screen at the lift; "app trail": from -G x |p| 60ms before the lift, as the app does; "finger": '
      'from -G x |p| at the lift. A positive delay is a release after the lift.\n')
if show_frames:
    for s in closes:
        print(f'- {name(s)}: ' + ' '.join(f'{t * 1000:+.0f}:{o:.1f}' for t, o in post(s)))
    print()
groups = [('all closes', closes)]
groups += [(f.run.name, [s for s in closes if s['film'] is f]) for f in films]
groups += [('let go at 3 |p|/s or more', [s for s in closes if s['lift_speed'] >= 3]),
           ('let go slower', [s for s in closes if s['lift_speed'] < 3]),
           ('row moved before the lift', [s for s in closes if screen_start(s) < -0.3]),
           ('row at rest at the lift', [s for s in closes if screen_start(s) >= -0.3])]
for label, g in groups:
    if not any(post(s) for s in g):
        continue
    print(f'### {label}: {len(g)} swipes\n')
    for mname, model, kw in CLOSE_MODELS:
        print(f'- {mname}: {desc(fit(g, model, **kw))}')
    print()

print('### Each close alone\n')
print('swipe | |p|/s | row at lift | n | screen, omega 22.25 | screen, omega free | screen, omega and delay free | '
      'ordinary joined, omega 24.75, delay free | the ordinary close from rest (omega 24.75): its release from the '
      'lift and from AX `bar closed`')
for s in closes:
    if not post(s):
        continue
    a = fit([s], sp(screen_start))
    b = fit([s], sp(screen_start), omegas=OMEGAS)
    c = fit([s], sp(screen_start), omegas=OMEGAS, delays=DELAYS)
    d = fit([s], lambda s, tau, w, k: joined(s, tau, screen_start(s), 24.75), delays=DELAYS)
    e = fit([s], lambda s, tau, w, k: ordinary(tau, 24.75), delays=WIDE)
    print(f'{name(s)} | {s["lift_speed"]:.2f} | {screen_start(s):+.2f} | {a[2]} | {desc(a)} | {desc(b)} | {desc(c)} | '
          f'{desc(d)} | {e[0]:.2f} / {e[1]:.2f}: l{ms(e[4])}, AX{ms(s["ended"] + e[4] - s["ax_closed"])}')
print()

print('### A fixed-duration curve from the lift, pooled (cubic Bézier, from the screen\'s row at the lift to -44)\n')
series = [dict(t=[s['ended'] + p[0] for p in post(s)], v=[p[1] for p in post(s)], ref=s['ended'],
               start=screen_start(s), end=-G) for s in closes if post(s)]
fs = mc27.fit_series(series, delays=np.arange(-0.03, 0.12, 0.004), durations=np.arange(0.06, 0.5, 0.01))
print('- ' + mc27.describe_fit('all closes', fs, 'the lift'))
print()

# -- 5. the open's finish --
opens = [s for s in swipes if s['kind'] == 'open']
print('## 5. The open\'s finish: one omega, or one set by the speed at the lift\n')
print('Released at the lift from the app\'s trail at lift - 44ms, as the app does, on new pictures from 55ms after the '
      'lift (past the holds at the lift) and, second, from the lift.\n')
print('swipe | |p| at lift | |p|/s at lift | from +55ms: n, omega free (rms) | delay free too | from the lift: '
      'omega free (rms)')
per = []
for s in opens:
    a = fit([s], sp(app_start), omegas=OMEGAS, after=0.055)
    if a is None:
        continue
    b = fit([s], sp(app_start), omegas=OMEGAS, delays=DELAYS, after=0.055)
    c = fit([s], sp(app_start), omegas=OMEGAS)
    per.append((s, a[3]))
    print(f'{name(s)} | {s["ep"][-1]:.3f} | {s["lift_speed"]:.2f} | {a[2]}, {a[3]:.2f} ({a[0]:.2f}) | '
          f'{b[3]:.2f}, {ms(b[4])}ms ({b[0]:.2f}) | {c[3]:.2f} ({c[0]:.2f})')
print()


def speeds(s):
    """The speed at the lift measured several ways, |p|/s."""
    et, ep = s['et'], s['ep']
    out = dict(last50=s['lift_speed'], peak=s['peak_speed'])
    out['last event'] = (ep[-1] - ep[-2]) / max(et[-1] - et[-2], 1e-3) if len(ep) > 1 else 0.0
    for w in (0.02, 0.03, 0.08):
        k = et >= s['ended'] - w
        out[f'last{w * 1000:.0f}'] = (ep[-1] - ep[k][0]) / max(et[-1] - et[k][0], 1e-3)
    out['mean'] = ep[-1] / max(s['ended'] - s['began'], 1e-3)
    return out


if len(per) > 2:
    stiff = [o >= 30 for _, o in per]
    print('Which speed tells the stiff opens (omega 30 or more from +55ms) from the rest:\n')
    print('measure | stiff | the rest | correlation with omega')
    for key in speeds(per[0][0]):
        v = np.array([speeds(s)[key] for s, _ in per])
        w = np.array([o for _, o in per])
        print(f'{key} | {", ".join(f"{x:.2f}" for x, st in zip(v, stiff) if st)} | '
              f'{", ".join(f"{x:.2f}" for x, st in zip(v, stiff) if not st)} | {np.corrcoef(v, w)[0, 1]:+.2f}')
    print()
    v, w = np.array([s['lift_speed'] for s, _ in per]), np.array([o for _, o in per])
    a, b = np.polyfit(v, w, 1)
    print(f'- omega against the speed at the lift, {len(per)} opens: correlation {np.corrcoef(v, w)[0, 1]:+.2f}; '
          f'least squares omega {b:.1f} + {a:.2f} per |p|/s; omega median {np.median(w):.2f}, quartiles '
          f'{np.percentile(w, 25):.2f}-{np.percentile(w, 75):.2f}, range {w.min():.2f}-{w.max():.2f}')
    for f in films:
        g = [o for s, o in per if s['film'] is f]
        if g:
            print(f'  - {f.run.name}: {len(g)} opens, omega median {np.median(g):.2f}, range {min(g):.2f}-{max(g):.2f}')
print()


def rule(lo, hi, w_lo, w_hi):
    """omega w_lo up to lo |p|/s, w_hi from hi, on the line between: the app's stiffening."""
    def model(s, tau, w, k):
        x = np.clip((s['lift_speed'] - lo) / max(hi - lo, 1e-6), 0, 1)
        return spring_from(s, tau, app_start(s), w_lo + (w_hi - w_lo) * x)
    return model


print('Pooled over every open, from +55ms:\n')
print(f'- the measured omega 24.25: {desc(fit(opens, sp(app_start), after=0.055))}')
print(f'- one omega, free: {desc(fit(opens, sp(app_start), omegas=OMEGAS, after=0.055))}')
print(f'- one omega and one delay, free: '
      f'{desc(fit(opens, sp(app_start), omegas=OMEGAS, delays=DELAYS, after=0.055))}')
print(f'- the app\'s rule (24.25 to 2.1 |p|/s, 36.5 from 3.2): '
      f'{desc(fit(opens, rule(2.1, 3.2, 24.25, 36.5), after=0.055))}')
best = None
for lo in np.arange(1.0, 4.51, 0.25):
    for hi in np.arange(lo, 5.01, 0.25):
        for wl in np.arange(18, 30.01, 1):
            for wh in np.arange(wl, 50.01, 2):
                r = fit(opens, rule(lo, hi, wl, wh), after=0.055)
                if best is None or r[0] < best[0][0]:
                    best = (r, lo, hi, wl, wh)
r, lo, hi, wl, wh = best
print(f'- the best rule of that shape: omega {wl:.0f} to {lo:.2f} |p|/s, {wh:.0f} from {hi:.2f}: {desc(r)}')
own = []
for s, o in per:
    tau, v = np.array([p[0] for p in post(s, 0.055)]), np.array([p[1] for p in post(s, 0.055)])
    own.append(sp(app_start)(s, tau, o, 0) - v)
print(f'- each open its own omega (the floor any rule can reach): rms '
      f'{np.sqrt(np.mean(np.square(np.concatenate(own)))):.2f}')
for f in films:
    g = [s for s in opens if s['film'] is f]
    if any(post(s, 0.055) for s in g):
        print(f'  - {f.run.name} alone, one omega: {desc(fit(g, sp(app_start), omegas=OMEGAS, after=0.055))}')
print()
