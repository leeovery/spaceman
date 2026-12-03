"""The closes of a `film27 --watch` run against everything the app could see without Screen Recording: when the names
row really starts to move on a keyboard or click close, and which logged change, if any, comes with it.

    close_probe.py <run-folder> [--all]

A close here is AX's `bar closed` after a names row at rest, with no swipe in the 0.6s before it; a click close has a
`mouse up` within 0.4s before its 1508, and any other is taken for the keyboard's. Each close is timed from its 1508
(film27 logs every 1508 in `--watch`), or from AX's `bar closed` in a run before that.

For each close, from the native film (`mc27.names_row_offset`, the row positive up from rest, in points):
- the row's start: the last frame at rest and the first moved more than 1pt, after the 1508, and the jump to that
  frame; a jump of more than 12pt in one frame is a stall, WindowManager holding the row and then catching it up;
- its curve: the shift of the app's model of the close (19ms after the 1508, 261ms, (0.251, 0.010, 0.238, 1.025),
  44pt) that fits the frames best, and the fit's rms;
- every logged change from 0.3s before the row's first move to 0.1s after it, at its time from that first move:
  `win` (the window list), `wm top` (WindowManager's top-level AX children), `ws`, `mouse`, `bar`.

Then, over all closes:
- each kind of change (`win +`, `win ~`, `win -`, `win order`, each with the window's owner and layer; `wm top`;
  `ws 1508`; `mouse up`), its first time after the 1508 in each close against the row's first move: in how many
  closes it comes, and the spread of the lead it gives. A change that sits within a frame of the row's start in every
  close, stalls included, is the signal to hold the labels for; the start is known only to between its last frame at
  rest and its first moved, which the verdict allows for;
- button-up to 1508 for the click closes, split at its widest gap, and the row's start in each group.

`--all` prints every change of every close, not only the first 20.
"""
import os
import sys
from collections import defaultdict

import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
import mc27  # noqa: E402

FRAME = 1 / 60
MODEL = dict(delay=0.019, duration=0.261, curve=(0.251, 0.010, 0.238, 1.025), travel=44.0)
STALL_JUMP = 12.0
SHOWN_CHANGES = 20


def model(dt, shift=0.0):
    return MODEL['travel'] * mc27.bezier((dt - MODEL['delay'] - shift) / MODEL['duration'], *MODEL['curve'])


def fit_shift(rows):
    """The shift of the model, -60ms to +250ms, that fits the frames moved less than 38pt best, and its rms."""
    pts = [(dt, r) for dt, r in rows if r is not None and dt > -0.02 and r <= 38]
    if len(pts) < 3 or max(r for _, r in pts) < 5:
        return None
    t, r = np.array(pts).T
    best = min((float(np.sqrt(np.mean((r - model(t, s)) ** 2))), s) for s in np.arange(-0.06, 0.25, 0.001))
    return best[1], best[0]


def kind(line):
    """What sort of change a logged line is, owner and layer kept, the window's id dropped."""
    words = line.split()
    if words[0] == 'win' and words[1] in '+~':
        owner = line.split('"')[1] if '"' in line else '?'
        return f'win {words[1]} "{owner}" layer {words[4]}'
    if words[0] == 'win' and words[1] == '-':
        return f'win - "{line.split(chr(34))[1]}"' if '"' in line else 'win -'
    if words[0] == 'win':
        return 'win order'
    if words[:2] == ['wm', 'top']:
        return 'wm top'
    if words[0] == 'ws':
        return f'ws {words[1]}'
    if words[0] == 'mouse':
        return f'mouse {words[1]}'
    return words[0]


class Close:
    pass


def closes(run):
    film = run.film('native')
    times = np.array(run.frames['native'])
    ws1508 = [t for t, line in run.lines if line.startswith('ws 1508')]
    swipes = [t for t, line in run.lines if line.startswith('swipe ') and not line.startswith('swipe:')]
    ups = [t for t, line in run.lines if line.startswith('mouse up')]
    out = []
    for before, after in zip(run.bars, run.bars[1:]):
        if not (before.open and before.names_row() and not after.open):
            continue
        if any(after.t - 0.6 <= s <= after.t for s in swipes):
            continue
        near = [t for t in ws1508 if abs(t - after.t) < 0.05]
        c = Close()
        c.ax, c.t = after.t, (min(near, key=lambda t: abs(t - after.t)) if near else after.t)
        c.timed_from = '1508' if near else 'AX'
        click = [u for u in ups if c.t - 0.4 <= u <= c.t]
        c.kind, c.button_up = ('click', c.t - click[-1]) if click else ('key', None)
        if not (times[0] + 0.1 < c.t < times[-1] - 0.35):
            continue
        xs = tuple(b.cx for b in sorted(before.buttons, key=lambda b: b.cx)[:2])
        c.rows = []
        for n in np.where((times >= c.t - 0.06) & (times <= c.t + 0.35))[0]:
            band, cap = mc27.names_row_offset(film[n], xs)
            off = cap if cap is not None else band
            c.rows.append((float(times[n]) - c.t, None if off is None else -float(off)))
        c.rest = c.moved = c.jump = None
        last = 0.0
        for dt, r in c.rows:
            if dt < -0.02 or r is None:
                continue
            if r > 1.0:
                c.moved, c.jump = dt, r - last
                break
            c.rest, last = dt, r
        c.stall = c.jump is not None and c.jump > STALL_JUMP
        c.fit = fit_shift(c.rows)
        out.append(c)
    return out


def within_a_frame(c, dt):
    """Whether a change `dt` from the row's first moved frame is within a frame of the row's start, which came
    somewhere between its last frame at rest and that first moved one."""
    rest = c.rest if c.rest is not None else c.moved - FRAME
    return -(c.moved - rest) - FRAME <= dt <= FRAME


def changes(run, c, origin):
    """Every logged change from 0.3s before `origin` to 0.1s after it, at its time from `origin`."""
    keep = ('win ', 'wm top', 'ws ', 'mouse ', 'bar')
    lines = [(t, line) for t, line in run.lines if line.startswith(keep) and not line.startswith(('ws:', 'win:'))]
    lines += [(b.t, 'bar closed' if not b.open else 'bar open') for b in run.bars]
    return sorted((t - origin, line) for t, line in lines if origin - 0.3 <= t <= origin + 0.1)


def main():
    folder = sys.argv[1]
    run = mc27.Run(folder)
    cs = closes(run)
    print(f'{run.name}: {len(cs)} keyboard or click closes from a resting names row')
    leads = defaultdict(list)
    for c in cs:
        ms = lambda x: '-' if x is None else f'{x * 1000:+.0f}'  # noqa: E731
        fit = f'shift {c.fit[0] * 1000:+.0f}ms rms {c.fit[1]:.1f}pt' if c.fit else 'no fit'
        up = f', button up {c.button_up * 1000:.0f}ms before' if c.button_up is not None else ''
        print(f'\n{c.kind} close at {c.t:.3f} (timed from its {c.timed_from}{up}): row at rest at {ms(c.rest)}ms, '
              f'moved at {ms(c.moved)}ms' + (f', jumping {c.jump:.1f}pt' if c.jump is not None else '')
              + (' (a stall)' if c.stall else '') + f'; {fit}')
        print('    row ' + ' '.join(f'{dt * 1000:.0f}:{r:.1f}' for dt, r in c.rows if r is not None and dt > -0.02))
        if c.moved is None:
            continue
        origin = c.t + c.moved
        shown = changes(run, c, origin)
        for dt, line in shown if '--all' in sys.argv else shown[:SHOWN_CHANGES]:
            print(f'    {dt * 1000:+7.1f}ms  {line[:150]}')
        if len(shown) > SHOWN_CHANGES and '--all' not in sys.argv:
            print(f'    ... {len(shown) - SHOWN_CHANGES} more (--all)')
        first = {}
        for dt, line in shown:
            if dt + c.moved >= -0.005:  # from the 1508 on
                first.setdefault(kind(line), dt)
        for k, dt in first.items():
            leads[k].append((c, dt))

    if not cs:
        return
    print('\nEach kind of change, its first after the 1508 against the row\'s first move (negative: before it):')
    usable = [c for c in cs if c.moved is not None]
    for k, seen in sorted(leads.items(), key=lambda kv: -len(kv[1])):
        dts = np.array([dt for _, dt in seen]) * 1000
        near = [within_a_frame(c, dt) for c, dt in seen]
        stalls = sum(1 for c, _ in seen if c.stall)
        print(f'  {k:42s} in {len(seen)}/{len(usable)} ({stalls} stalls): {dts.min():+.0f} to {dts.max():+.0f}ms, '
              f'spread {dts.max() - dts.min():.0f}ms; within a frame of the start in {sum(near)}')
    consistent = [k for k, seen in leads.items() if len(seen) == len(usable) and
                  np.ptp([dt for _, dt in seen]) <= 2 * FRAME]
    print('A change in every close whose lead varies by no more than two frames: '
          + (', '.join(consistent) if consistent else 'none'))

    clicks = sorted((c for c in usable if c.button_up is not None), key=lambda c: c.button_up)
    if len(clicks) >= 2:
        gaps = [b.button_up - a.button_up for a, b in zip(clicks, clicks[1:])]
        cut = int(np.argmax(gaps)) + 1
        for name, group in (('quick', clicks[:cut]), ('slow', clicks[cut:])):
            ups = [c.button_up * 1000 for c in group]
            starts = [c.moved * 1000 for c in group]
            shifts = [c.fit[0] * 1000 for c in group if c.fit]
            print(f'button up to 1508, {name}: {min(ups):.0f}-{max(ups):.0f}ms, {len(group)} closes; row moved '
                  f'{min(starts):.0f}-{max(starts):.0f}ms after the 1508; shifts '
                  + (' '.join(f'{s:+.0f}' for s in shifts) or '-')
                  + f'; stalls {sum(c.stall for c in group)}')


if __name__ == '__main__':
    main()
