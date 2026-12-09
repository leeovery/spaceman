"""The app's watched close (`WindowManagerMotion.watchedClose`) against a `film27 --watch` run and the `closesignal`
log beside it: when the rule fires on each close, and how far the labels are from the row in every frame, held and
let go, against replaying the close from its 1508 as before.

    close_start.py <run-folder> <closesignal-log>

The closes, their 1508 and the row's offsets come from `close_probe.py`; WindowManager's main-thread bursts from the
log, as `close_signal.py` reads them. closesignal's poll stamped each burst's start and its CPU, but its length only to
the poll's gaps, so each burst here uses its CPU flat out from its start, sampled every millisecond from the 1508, as
the app's watch samples it (and as `CloseStartRuleTests` does on the same bursts).

The rule: the first burst begun after the watch did, over once the thread has rested 5ms, that took 0.8-5ms of CPU.
The labels are let go from the first frame drawn after the watch knew (the frame reaching the screen a refresh after
that), or from the frame at the cap, 100ms after the 1508, and go where the close's curve, timed from the 1508, has
the row. Compared over each close's frames from the 1508 until the row first reads 37.5pt:

- `close`: section 4's close from 19ms after the 1508, over 261ms, no hold (the native look before);
- `closeInColours`: 39ms over 241ms (the spaces' colours before);
- the watched close, its curve from 0, 5, 10 and 19ms after the 1508;
- the close replayed from the rule's moment instead, at offsets from it, held until then.

Each line: rms, frames leading the row by more than 4.5 and 7.5pt, frames trailing it by more than 4.5 and 7.5pt, and
the worst of each. Then each close's frames for the watched close as the app has it.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
import close_probe  # noqa: E402
import close_signal  # noqa: E402
import mc27  # noqa: E402

FRAME = 1 / 60
CURVE = close_probe.MODEL['curve']
TRAVEL = close_probe.MODEL['travel']
LEAST, MOST, QUIET, PERIOD, CAP = 0.0008, 0.005, 0.005, 0.001, 0.1
WHO = 'WindowManager-main-thread'


def curve(dt, duration=0.261):
    return TRAVEL * mc27.bezier(np.asarray(dt, dtype=float) / duration, *CURVE)


def bursts(lines, event):
    """The main thread's bursts from 60ms before `event` to 200ms after it: (start, CPU), from the event."""
    out = []
    for t, text in lines:
        words = text.split()
        if event - 0.06 <= t <= event + 0.2 and words[:3] == ['cpu', WHO, 'burst']:
            out.append((t - event, float(words[4][:-2]) / 1000))
    return out


def watch(flat):
    """The rule on `flat` bursts, sampled every millisecond from the event: (fired, known), from the event, or
    (None, None) by the cap."""
    def cpu(t):
        return sum(0 if t - s < 1e-9 else min(t - s, c) for s, c in flat)

    last, burst, n = None, None, 0
    while n * PERIOD < CAP:
        t = n * PERIOD
        used = cpu(t)
        if last is not None:
            moved = used - last
            if moved > 0:
                if burst:
                    burst = (burst[0], t, burst[2] + moved, burst[3])
                else:
                    burst = (t, t, moved, n == 1)
            elif burst and t - burst[1] >= QUIET - 1e-9:
                start, _, spent, running = burst
                burst = None
                if not running and LEAST <= spent <= MOST:
                    return start, t
        last = used
        n += 1
    return None, None


def frames(c):
    out = []
    for dt, r in c.rows:
        if dt < 0 or r is None:
            continue
        out.append((dt, r))
        if r >= 37.5:
            break
    return np.array(out)


def errors(c, fired, known, delay, duration=0.261, hold=True, from_rule=None):
    fr = frames(c)
    if not hold:
        label = curve(fr[:, 0] - delay, duration)
    else:
        # A frame on the film was drawn a refresh before it showed: the first drawn once the watch knew, or the
        # first reaching the screen at the cap.
        release = min(known + FRAME, CAP) if fired is not None else CAP
        ref = delay if from_rule is None else (fired if fired is not None else CAP) + from_rule
        label = np.where(fr[:, 0] >= release - 1e-9, curve(fr[:, 0] - ref, duration), 0.0)
    return label - fr[:, 1]


def report(name, es):
    e = np.concatenate(es)
    print(f'  {name:44s} rms {np.sqrt(np.mean(e ** 2)):5.2f}  lead >4.5 {int((e > 4.5).sum()):2d} >7.5 '
          f'{int((e > 7.5).sum()):2d} worst {max(e.max(), 0):4.1f}  trail >4.5 {int((e < -4.5).sum()):2d} >7.5 '
          f'{int((e < -7.5).sum()):2d} worst {min(e.min(), 0):5.1f}  ({len(e)} frames)')


def main():
    run = mc27.Run(sys.argv[1])
    lines, _ = close_signal.read_signal(sys.argv[2])
    cs = [c for c in close_probe.closes(run) if c.moved is not None]
    print(f'{run.name}: {len(cs)} keyboard or click closes from a resting names row')
    seen = []
    for c in cs:
        fired, known = watch(bursts(lines, c.t))
        seen.append((fired, known))
        at = '  never, let go at the cap' if fired is None else (
            f'  fires {fired * 1000:+.0f}ms, known {known * 1000:+.0f}ms, '
            f'{(fired - c.moved) * 1000:+.0f}ms from the first moved frame')
        print(f'  {c.kind:5s} {"stall" if c.stall else "     "} at rest {c.rest * 1000:+5.1f}ms, moved '
              f'{c.moved * 1000:+5.1f}ms{at}')
    print('Against the row, every frame from the 1508 to 37.5pt:')
    report('close (19ms, 261ms), no hold', [errors(c, *s, 0.019, hold=False) for c, s in zip(cs, seen)])
    report('closeInColours (39ms, 241ms), no hold',
           [errors(c, *s, 0.039, 0.241, hold=False) for c, s in zip(cs, seen)])
    for delay in (0, 0.005, 0.010, 0.019):
        report(f'watched, curve {delay * 1000:.0f}ms after the 1508',
               [errors(c, *s, delay) for c, s in zip(cs, seen)])
    for offset in (-0.06, -0.04, -0.02, 0):
        report(f'held, curve {offset * 1000:+.0f}ms from the rule',
               [errors(c, *s, 0, from_rule=offset) for c, s in zip(cs, seen)])
    print('The watched close, 5ms after the 1508, each close (label minus row, pt, a frame each):')
    for c, s in zip(cs, seen):
        e = errors(c, *s, 0.005)
        print(f'  {c.kind:5s} moved {c.moved * 1000:+4.0f}ms  ' + ' '.join(f'{x:+.0f}' for x in e))


if __name__ == '__main__':
    main()
