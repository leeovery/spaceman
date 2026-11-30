"""How Spaceman's labels follow the trackpad's swipes, frame by frame: the native names row, the labels in labels.mov,
and the place the app means them to be (its model), at every refresh of each swipe in a `film27 --watch` run.

    swipe_follow.py <run-folder> [--frames]

At each refresh (each native or labels.mov frame's time), in points from rest, negative above it:
- native: the names row's offset in the native film (`mc27.names_row_offset`): the Desktop 1 and 2 captions'
  baseline where both show, else the band's bottom edge, which shows longer and sits 0.3-0.8pt from it in motion;
- label: Desktop 1's plate in labels.mov, its bottom edge (the column median over x 550-555pt, its left padding,
  where it crosses half the magenta's luma) less its place at rest; with the age of the labels.mov frame shown then;
- model: where the app means the labels to be in the frame reaching the screen then, worked out as the app does:
  fingers down, -G times the retraction its swipe trail has at (t - L), L 44ms opening and 60ms closing, the trail
  being the `changed` and `ended` events' progress, held at the start before the first; after the `ended` event, a
  critically damped spring (omega 24.25/s opening, 22.25/s closing) released at the lift from the trail's place at
  (lift - L). The log's times are when film27's tap got each event; the app uses the events' own timestamps, a few
  milliseconds earlier, so the app runs that much ahead of this model.

A hold is a refresh where a row stays where the refresh before had it, to 0.1pt, while the model moves more than
1pt: the native row's holds are WindowManager's frames not drawn, the plate's Spaceman's.

1. Each swipe's errors, fingers down and after the lift: label - native, model - native and label - model.
2. Spaceman's drawing against its model: the shift d that best fits label(t) = model(t - d).
3. The screen's lag behind the trackpad, fingers down, frame by frame: the native offset turned back into the
   progress the line gives for it (|p| = 1 + o/G opening, -o/G closing), and when the trackpad reached it.
4. The holds, native and Spaceman's, around each lift.
5. After the lift: the native row from 55ms after the `ended` event (past the holds), against springs released at
   the lift: from where the app starts its spring, with the measured omega, with omega free, released early or late
   (a shift), or with the finger's speed carried in; per swipe and pooled by how fast the fingers lifted.
"""
import math
import sys

import numpy as np

import mc27

G = 44.0
LAG = {True: 0.044, False: 0.060}  # opening, closing
OMEGA = {True: 24.25, False: 22.25}
PLATE_X = (1100, 1110)  # px: Desktop 1's plate, its left padding, at 16 desktops on a 2560pt display
MAGENTA = 73.0
FAST = 3.0  # |p|/s at the lift that counts as a fast swipe
AFTER = 0.055  # s after the lift from which section 5 fits

run = mc27.Run(sys.argv[1])
show_frames = '--frames' in sys.argv
native, labels = run.film('native'), run.film('labels')
TN, TL = np.array(run.frames['native']), np.array(run.frames['labels'])


def plate_bottom(n):
    prof = np.median(np.asarray(labels[n, :120, PLATE_X[0]:PLATE_X[1]], np.float32), axis=1)
    dark = np.where(prof < MAGENTA / 2)[0]
    if len(dark) < 2:
        return None
    i = int(dark[-1])
    a, b = prof[i], prof[i + 1]
    return (i + 0.5 + (MAGENTA / 2 - a) / (b - a)) / mc27.SCALE


swipes, cur = [], None
for t, line in run.lines:
    parts = line.split()
    if parts[0] == 'swipe' and 'hid' in parts and len(parts) >= 3:
        phase, raw = parts[1], float(parts[2])
        if phase == 'began':
            cur = dict(began=t, events=[], open=raw < 0)
            swipes.append(cur)
        if cur is not None:
            cur['events'].append((t, phase, abs(raw)))
            if phase in ('ended', 'cancelled'):
                cur['ended'] = t
                cur = None
swipes = [s for s in swipes if 'ended' in s]
for s, nxt in zip(swipes, swipes[1:] + [None]):
    s['next'] = nxt['began'] if nxt else math.inf
    s['et'] = np.array([e[0] for e in s['events']])
    s['ep'] = np.array([e[2] for e in s['events']])
    moved = [(t, p) for t, ph, p in s['events'] if ph != 'began']
    s['tt'], s['tp'] = np.array([m[0] for m in moved]), np.array([m[1] for m in moved])
    k = s['et'] >= s['ended'] - 0.05
    s['lift_speed'] = (s['ep'][-1] - s['ep'][k][0]) / max(s['et'][-1] - s['et'][k][0], 1e-3)

# the plate's place at rest: Mission Control open, the native row at rest, no swipe within reach
rest_frames = [n for n in range(len(TL)) if run.bar_at(TL[n]) and run.bar_at(TL[n]).open
               and not any(s['began'] - 0.05 < TL[n] < s['ended'] + 0.25 for s in swipes)
               and abs(mc27.names_row_offset(native[run.frame_at('native', TL[n])], (586.5,))[0] or 9) < 0.1]
rest_b = [b for b in (plate_bottom(n) for n in rest_frames) if b is not None]
REST = float(np.median(rest_b))


def progress(s, t):
    """|p| at t, interpolated over every event; 0 before the swipe began."""
    return 0.0 if t < s['et'][0] else float(np.interp(t, s['et'], s['ep']))


def trail(s, t):
    """|p| the app's trail has at t: the `changed` and `ended` events, the start before the first."""
    if len(s['tt']) == 0 or t < s['tt'][0]:
        return 0.0
    return float(np.interp(t, s['tt'], s['tp']))


def offset_of(s, p):
    return -G * (1 - p) if s['open'] else -G * p


def end_of(s):
    return 0.0 if s['open'] else -G


def spring_from(s, tau, x0, omega, speed=0.0):
    """The row tau after a release from x0 toward the swipe's end, critically damped, at `speed` pt/s toward it."""
    end = end_of(s)
    return end + mc27.spring(tau, x0 - end, omega, 1.0, -speed if x0 > end else speed)


def app_start(s):
    return offset_of(s, trail(s, s['ended'] - LAG[s['open']]))


def model(s, t):
    if t < s['ended']:
        return offset_of(s, trail(s, t - LAG[s['open']]))
    return float(spring_from(s, t - s['ended'], app_start(s), OMEGA[s['open']]))


def native_at(t):
    band, cap = mc27.names_row_offset(native[run.frame_at('native', t)], (586.5, 674.5))
    return cap if cap is not None else band


cache = {}


def frames_of(s):
    """Every refresh from 50ms before the swipe to 600ms after its lift or the next swipe."""
    if id(s) in cache:
        return cache[id(s)]
    t0, t1 = s['began'] - 0.05, min(s['ended'] + 0.6, s['next'])
    times = list(TN[(TN >= t0) & (TN <= t1)])
    times = sorted(times + [t for t in TL[(TL >= t0) & (TL <= t1)] if np.min(np.abs(TN - t)) > 0.002])
    out, prev = [], None
    for t in times:
        t += 1e-6
        nl = run.frame_at('labels', t)
        b = plate_bottom(nl)
        f = dict(t=t, p=progress(s, t), native=native_at(t), label=None if b is None else b - REST, age=t - TL[nl],
                 nage=t - TN[run.frame_at('native', t)], model=model(s, t), down=t < s['ended'])
        moved = prev is not None and abs(f['model'] - prev['model']) > 1
        f['native_held'] = moved and None not in (f['native'], prev['native']) and \
            abs(f['native'] - prev['native']) < 0.1
        f['label_held'] = moved and None not in (f['label'], prev['label']) and abs(f['label'] - prev['label']) < 0.1
        out.append(f)
        prev = f
    cache[id(s)] = out
    return out


def way(s):
    return 'open' if s['open'] else 'close'


fmt = lambda v: f'{v:+6.2f}' if v is not None else '     -'
print(f'# {run.name}: Spaceman\'s labels against the swipes\n')
print(f'Plate bottom at rest {REST:.2f}pt, from {len(rest_b)} resting labels.mov frames.\n')
print('swipe | way | began | lift after | |p| at lift | speed over the last 50ms, |p|/s')
for i, s in enumerate(swipes):
    print(f'{i + 1} | {way(s)} | {s["began"]:.3f} | +{(s["ended"] - s["began"]) * 1000:.0f}ms | {s["ep"][-1]:.3f} | '
          f'{s["lift_speed"]:.2f}')
print()

if show_frames:
    for i, s in enumerate(swipes):
        print(f'## swipe {i + 1} ({way(s)}), began {s["began"]:.3f}, lift +{(s["ended"] - s["began"]) * 1000:.0f}ms\n')
        print('ms from began | from lift | |p| | native | native frame age ms | label | labels.mov frame age ms | '
              'model | label-native | model-native | holds')
        for f in frames_of(s):
            d1 = f['label'] - f['native'] if f['label'] is not None and f['native'] is not None else None
            d2 = f['model'] - f['native'] if f['native'] is not None else None
            held = ('native ' if f['native_held'] else '') + ('label' if f['label_held'] else '')
            print(f'{(f["t"] - s["began"]) * 1000:+5.0f} | {(f["t"] - s["ended"]) * 1000:+5.0f} | {f["p"]:.3f} | '
                  f'{fmt(f["native"])} | {f["nage"] * 1000:3.0f} | {fmt(f["label"])} | {f["age"] * 1000:3.0f} | '
                  f'{f["model"]:+6.2f} | {fmt(d1)} | {fmt(d2)} | {held}')
        print()


def both(f):
    """Refreshes where the row and the plate both show and are off rest (the plate's bottom shows down to -30)."""
    return f['native'] is not None and f['label'] is not None and -29.5 < f['native'] < -0.3 and f['age'] < 0.02


def stats(v):
    v = np.asarray(v)
    if not len(v):
        return '-'
    return (f'{np.sqrt(np.mean(v * v)):.2f} / {np.max(np.abs(v)):.2f} / {np.mean(v):+.2f} / '
            f'{np.mean(np.abs(v) <= 1) * 100:.0f}%')


print('## 1. Each swipe\'s errors: rms / worst / mean / share within 1pt, pt (positive: the label or model below '
      'the native row)\n')
print('Refreshes where the row and the plate both show, the row between -29.5 and -0.3. `all` counts every one, '
      '`no holds` leaves out the native row\'s and the plate\'s holds.\n')
print('swipe | way | lift speed | fingers down, all: label-native | no holds: label-native | model-native | '
      'label-model | n || after the lift, all: label-native | no holds: label-native | model-native | label-model | n')
for i, s in enumerate(swipes):
    fs = [f for f in frames_of(s) if both(f)]
    row = []
    for down in (True, False):
        g = [f for f in fs if f['down'] == down]
        h = [f for f in g if not f['native_held'] and not f['label_held']]
        row += [stats([f['label'] - f['native'] for f in g]), stats([f['label'] - f['native'] for f in h]),
                stats([f['model'] - f['native'] for f in h]), stats([f['label'] - f['model'] for f in h]),
                f'{len(g)}']
    print(f'{i + 1} | {way(s)} | {s["lift_speed"]:.2f} | ' + ' | '.join(row[:5]) + ' || ' + ' | '.join(row[5:]))
print()

print('## 2. Spaceman\'s drawing against its model: label(t) = model(t - d), the plate\'s holds left out\n')
for name, group in (('all', swipes), (f'lifted at {FAST} |p|/s or faster', [s for s in swipes
                                                                           if s['lift_speed'] >= FAST]),
                    ('slower', [s for s in swipes if s['lift_speed'] < FAST])):
    best = None
    for d in np.arange(-0.04, 0.0501, 0.002):
        r = [f['label'] - model(s, f['t'] - d) for s in group for f in frames_of(s)
             if f['label'] is not None and -29.5 < f['label'] < -0.3 and f['age'] < 0.02 and not f['label_held']]
        e = float(np.sqrt(np.mean(np.square(r))))
        if best is None or e < best[0]:
            best = (e, d, len(r))
    print(f'- {name}: d {best[1] * 1000:+.0f}ms, rms {best[0]:.2f} on {best[2]}')
print()

print('## 3. The screen\'s lag behind the trackpad, fingers down, frame by frame\n')
print('Each new native frame before the lift, not a hold, the row between -38 and -1: the progress the line gives '
      'for its offset, when the trackpad first reached it (the log\'s times), and the lag. Speed is the '
      'progress\'s, |p|/s, then, over +-25ms. Near rest a few tenths of a point move the lag by tens of ms.\n')
lags = []
for i, s in enumerate(swipes):
    for f in frames_of(s):
        o = f['native']
        if o is None or not -38 < o < -1 or f['nage'] > 0.002 or f['native_held'] or not f['down']:
            continue
        want = 1 + o / G if s['open'] else -o / G
        tt = np.arange(s['began'], f['t'], 0.0005)
        pp = np.interp(tt, s['et'], s['ep'])
        k = np.where(pp >= want)[0]
        if len(k) == 0:
            continue
        tr = tt[k[0]]
        sp = (progress(s, tr + 0.025) - progress(s, tr - 0.025)) / 0.05
        lags.append(dict(swipe=i + 1, open=s['open'], lag=f['t'] - tr, speed=sp))
for opening in (True, False):
    g = [x for x in lags if x['open'] == opening]
    print(f'### {"opens" if opening else "closes"}: {len(g)} frames\n')
    print('speed |p|/s | frames | lag median ms | quartiles ms')
    for lo, hi in ((0, 0.5), (0.5, 1), (1, 2), (2, 3), (3, 10)):
        h = [x['lag'] * 1000 for x in g if lo <= x['speed'] < hi]
        if h:
            print(f'{lo}-{hi} | {len(h)} | {np.median(h):.0f} | {np.percentile(h, 25):.0f}-{np.percentile(h, 75):.0f}')
    if len(g) > 2:
        sp, lg = np.array([x['speed'] for x in g]), np.array([x['lag'] for x in g])
        a, b = np.polyfit(sp, lg, 1)
        print(f'\nleast squares: lag {b * 1000:.0f}ms + {a * 1000:.1f}ms per |p|/s; correlation '
              f'{np.corrcoef(sp, lg)[0, 1]:.2f}\n')
print()

print('## 4. Holds around each lift, ms from the `ended` event\n')
for i, s in enumerate(swipes):
    fs = [f for f in frames_of(s) if f['t'] > s['ended'] - 0.1]
    nh = [f'{(f["t"] - s["ended"]) * 1000:+.0f}' for f in fs if f['native_held'] and f['t'] < s['ended'] + 0.2]
    lh = [f'{(f["t"] - s["ended"]) * 1000:+.0f}' for f in fs if f['label_held'] and f['t'] < s['ended'] + 0.2]
    print(f'- {i + 1} {way(s)} at {s["lift_speed"]:.2f}|p|/s: native {", ".join(nh) or "none"}; '
          f'Spaceman {", ".join(lh) or "none"}')
print()

print(f'## 5. After the lift: the native row from {AFTER * 1000:.0f}ms on, against springs released at the lift\n')
print('Each from the app\'s start (the trail at lift - L) unless it says the finger\'s (the progress at the lift). '
      'rms / worst, pt, and n; fitted values after them.\n')


def post(s, after=AFTER):
    return [f for f in frames_of(s) if s['ended'] + after <= f['t'] < min(s['ended'] + 0.45, s['next'])
            and f['native'] is not None and f['nage'] < 0.002 and -38.5 < f['native'] < -0.3]


def fit(group, x0=app_start, omegas=None, shifts=(0.0,), speeds=lambda s: 0.0, scale=(1.0,)):
    """Best (rms, worst, n, omega, shift, scale) over the group's frames after the lift, one of each shared."""
    data = [(s, np.array([f['t'] - s['ended'] for f in post(s)]), np.array([f['native'] for f in post(s)]))
            for s in group]
    data = [d for d in data if len(d[1])]
    if not data:
        return None
    best = None
    for w in (omegas if omegas is not None else [None]):
        for d in shifts:
            for k in scale:
                r = np.concatenate([spring_from(s, tau - d, x0(s), OMEGA[s['open']] if w is None else w,
                                                k * speeds(s)) - v for s, tau, v in data])
                e = float(np.sqrt(np.mean(r * r)))
                if best is None or e < best[0]:
                    best = (e, float(np.max(np.abs(r))), len(r), w, d, k)
    return best


def finger(s):
    return offset_of(s, progress(s, s['ended']))


def finger_speed(s):
    return G * s['lift_speed']


FITS = (('measured omega', dict()),
        ('omega free', dict(omegas=np.arange(12, 60.01, 0.25))),
        ('measured omega, released early or late', dict(shifts=np.arange(-0.1, 0.1001, 0.002))),
        ('measured omega, the finger\'s speed carried in', dict(speeds=finger_speed)),
        ('measured omega, k x the finger\'s speed', dict(speeds=finger_speed, scale=np.arange(0, 8.01, 0.25))),
        ('the finger\'s place, measured omega', dict(x0=finger)),
        ('the finger\'s place, omega free', dict(x0=finger, omegas=np.arange(12, 60.01, 0.25))))


def describe(b):
    extra = []
    if b[3] is not None:
        extra.append(f'omega {b[3]:.2f}')
    if b[4]:
        extra.append(f'shift {b[4] * 1000:+.0f}ms')
    if b[5] != 1.0:
        extra.append(f'k {b[5]:.2f}')
    return f'{b[0]:.2f} / {b[1]:.2f} on {b[2]}' + (f'; {", ".join(extra)}' if extra else '')


for opening in (True, False):
    for name, group in (('lifted fast', [s for s in swipes if s['open'] == opening and s['lift_speed'] >= FAST]),
                        ('lifted slower', [s for s in swipes if s['open'] == opening and s['lift_speed'] < FAST])):
        if not any(post(s) for s in group):
            continue
        print(f'### {"opens" if opening else "closes"} {name}: swipes '
              f'{", ".join(f"{swipes.index(s) + 1} ({s["lift_speed"]:.2f})" for s in group)}\n')
        for label, kw in FITS:
            print(f'- {label}: {describe(fit(group, **kw))}')
        print()
print('### Each swipe alone: measured omega; omega free; measured omega shifted\n')
for i, s in enumerate(swipes):
    if not post(s):
        continue
    a, b, c = (fit([s], **kw) for _, kw in FITS[:3])
    print(f'- {i + 1} {way(s)} at {s["lift_speed"]:.2f}|p|/s: {describe(a)} | {describe(b)} | {describe(c)}')
print()
