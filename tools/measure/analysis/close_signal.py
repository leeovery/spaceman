"""The closes of a `film27 --watch` run against the `closesignal` log beside it: does anything the app could see
without Screen Recording come with the names row's real start, and does any polled value follow the row through its
motion?

    close_signal.py <run-folder> <closesignal-log> [--all]

The closes, their 1508 and the row's start and offsets come from `close_probe.py` (the native film, through
`mc27.names_row_offset`): a keyboard or click close from a names row at rest, the row's start somewhere between its
last frame at rest and its first moved more than 1pt.

For each close:
- the row's last frame at rest and first moved, from the 1508, and whether it stalled (a first jump over 12pt);
- the poll's longest gap from 50ms before the 1508 to 0.3s after the row's start: the time between consecutive lines
  the poll logged (`upd`, `poll`, `cpu`), each stamped at the poll that read it. In Mission Control the screen
  updates every frame, so a gap well over a frame is the window server neither compositing nor answering the poll's
  calls promptly;
- every line of the closesignal log from 0.3s before the row's first moved frame to 0.3s after it, but the
  connection-level copies of the process's window-server events (`wsc`, which repeat `ws` line for line), with its
  time from that frame (the first 40; `--all` for every one).

Then, over all closes, each kind of line (a window's change by owner, layer and property, `ws <type>` with the
window's owner where it names one, a CPU burst by process, a notification by name), its first from the 1508 on
against the row's first moved frame: in how many closes it comes, the spread of its lead, and in how many it falls
within a frame of the start, the start being known only to between the row's last frame at rest and its first moved.

Then three derived candidates, each close's time against the row's first moved frame: WindowManager's main thread
starting the small per-frame bursts that follow the close's long one, MenuBarAgent's first burst of 20ms CPU or more
(the menu bar's reveal), and the end of the poll's first gap over 20ms around the 1508.

Last, every polled value that changed three or more times from the row's start to 0.3s after it in any close, the
only ones that could follow the row through its motion, with how often they changed.
"""
import os
import re
import sys
from collections import Counter, defaultdict

import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
import close_probe  # noqa: E402
import mc27  # noqa: E402

SHOWN = 40
WINDOW = 0.3
WIN = re.compile(r'win #(\d+) "([^"]*)" layer (-?\d+) ')


def read_signal(path):
    """The log's lines as (time, text), sorted, and each window id's owner and layer as the log names them."""
    lines, owners = [], {}
    with open(path) as log:
        for raw in log:
            parts = raw.rstrip('\n').split(' ', 1)
            if len(parts) < 2:
                continue
            try:
                t = float(parts[0])
            except ValueError:
                continue
            text = parts[1]
            for wid, owner, layer in WIN.findall(text + ' '):
                owners[int(wid)] = f'"{owner}" layer {layer}'
            lines.append((t, text))
    lines.sort(key=lambda tl: tl[0])
    return lines, owners


def kind(text, owners):
    """What sort of line it is: a window's change by owner, layer and property (`gone` when the window went), a
    window-server event by type and window owner, a CPU burst by process, a notification by name."""
    words = text.split()
    if words[0] == 'poll':
        m = WIN.search(text + ' ')
        if m:
            rest = text[m.end():]
            prop = rest.split(' [')[0].split(' -> ')[0]
            prop = re.sub(r' [-0-9.,]+$', '', prop)
            gone = ' gone' if '-> error' in text or (prop == 'alpha' and text.endswith('-> 0.0000')) else ''
            return f'poll {m.group(2)} layer {m.group(3)} {prop.split()[0] if prop else "?"}{gone}'
        return 'poll ' + text.split(' -> ')[0].rsplit(' ', 1)[0][5:]
    if words[0] == 'ws':
        m = re.search(r'wid (\d+)', text)
        owner = owners.get(int(m.group(1)), 'unwatched window') if m else ''
        return f'ws {words[1]}' + (f' {owner}' if owner else '')
    if words[0] == 'cpu' and len(words) > 2 and words[2] == 'burst':
        return f'cpu {words[1]}'
    if words[0] in ('darwin', 'dist', 'dist-named', 'coord', 'workspace'):
        return f'{words[0]} {words[1]}'
    return words[0]


def poll_gap(lines, start, end):
    """The poll's longest gap between `start` and `end`, from the lines it logged."""
    times = [t for t, text in lines if start <= t <= end and text.split()[0] in ('upd', 'poll', 'cpu')]
    if len(times) < 2:
        return None, None
    gaps = np.diff(times)
    i = int(np.argmax(gaps))
    return float(gaps[i]), times[i]


def first_burst(lines, who, after, keep):
    """When the first CPU burst of `who` starting at or after `after` whose CPU `keep` takes started, if any in
    0.4s."""
    for t, text in lines:
        words = text.split()
        if after <= t <= after + 0.4 and words[:3] == ['cpu', who, 'burst'] and keep(float(words[4][:-2])):
            return t
    return None


def gap_end(lines, start, end):
    """The end of the poll's first gap over 20ms between `start` and `end`, if any."""
    times = [t for t, text in lines if start <= t <= end and text.split()[0] in ('upd', 'poll', 'cpu')]
    return next((b for a, b in zip(times, times[1:]) if b - a > 0.02), None)


def main():
    folder, path = sys.argv[1], sys.argv[2]
    run = mc27.Run(folder)
    lines, owners = read_signal(path)
    cs = [c for c in close_probe.closes(run) if c.moved is not None]
    print(f'{run.name}: {len(cs)} keyboard or click closes from a resting names row; '
          f'closesignal log {os.path.basename(path)}, {len(lines)} lines')
    for t, text in lines:
        if text.startswith(('poll:', 'closesignal: ended', 'cost:')):
            print(f'  {text}')

    leads = defaultdict(list)
    motion = defaultdict(list)
    for c in cs:
        origin = c.t + c.moved
        rest = c.t + (c.rest if c.rest is not None else c.moved - close_probe.FRAME)
        gap, at = poll_gap(lines, c.t - 0.05, origin + WINDOW)
        print(f'\n{c.kind} close, 1508 at {c.t:.3f}: row at rest at {(rest - c.t) * 1000:+.0f}ms, moved at '
              f'{c.moved * 1000:+.0f}ms' + (f', jumping {c.jump:.1f}pt' if c.jump is not None else '')
              + (' (a stall)' if c.stall else '')
              + (f'; poll longest gap {gap * 1000:.0f}ms from {(at - origin) * 1000:+.0f}ms' if gap else ''))
        print('    row ' + ' '.join(f'{(c.t + dt - origin) * 1000:+.0f}:{r:.1f}' for dt, r in c.rows
                                    if r is not None and -0.02 < dt))
        shown = [(t - origin, text) for t, text in lines
                 if origin - WINDOW <= t <= origin + WINDOW and not text.startswith(('wsc ', 'ws:', 'windows:'))]
        for dt, text in shown if '--all' in sys.argv else shown[:SHOWN]:
            print(f'    {dt * 1000:+7.1f}ms  {text[:160]}')
        if len(shown) > SHOWN and '--all' not in sys.argv:
            print(f'    ... {len(shown) - SHOWN} more (--all)')
        first = {}
        for dt, text in shown:
            if origin + dt >= c.t - 0.005:
                first.setdefault(kind(text, owners), dt)
            if text.startswith('poll ') and 0 <= dt <= WINDOW:
                motion[text.split(' -> ')[0].rsplit(' ', 1)[0]].append(c)
        for k, dt in first.items():
            leads[k].append((c, dt))

    print('\nEach kind of line, its first from the 1508 on against the row\'s first moved frame (negative: before it):')
    for k, seen in sorted(leads.items(), key=lambda kv: (-len(kv[1]), kv[0])):
        dts = np.array([dt for _, dt in seen]) * 1000
        near = sum(close_probe.within_a_frame(c, dt) for c, dt in seen)
        stalls = sum(1 for c, _ in seen if c.stall)
        print(f'  {k[:58]:58s} {len(seen)}/{len(cs)} ({stalls} stalls): {dts.min():+5.0f} to {dts.max():+5.0f}ms, '
              f'spread {np.ptp(dts):3.0f}ms; within a frame in {near}')
    every = [k for k, seen in leads.items()
             if len(seen) == len(cs) and all(close_probe.within_a_frame(c, dt) for c, dt in seen)]
    print('Within a frame of the start in every close: ' + (', '.join(every) if every else 'none'))

    print('\nDerived candidates, each close\'s time against the row\'s first moved frame '
          '(x: none, *: not within a frame):')
    derived = {
        'WindowManager main thread: first burst of under 5ms CPU from the 1508 on':
            lambda c: first_burst(lines, 'WindowManager-main-thread', c.t, lambda cpu: cpu < 5),
        'MenuBarAgent: first burst of 20ms CPU or more from 50ms before the 1508':
            lambda c: first_burst(lines, 'MenuBarAgent', c.t - 0.05, lambda cpu: cpu >= 20),
        'the poll\'s gap over 20ms from 50ms before the 1508: its end':
            lambda c: gap_end(lines, c.t - 0.05, c.t + c.moved + 0.02),
    }
    for name, find in derived.items():
        found = [(c, find(c)) for c in cs]
        hits = [(c, t - (c.t + c.moved)) for c, t in found if t is not None]
        cells = ' '.join('x' if t is None else f'{(t - c.t - c.moved) * 1000:+.0f}'
                         + ('' if close_probe.within_a_frame(c, t - c.t - c.moved) else '*') for c, t in found)
        near = [dt for c, dt in hits if close_probe.within_a_frame(c, dt)]
        spread = f', spread of those {np.ptp(near) * 1000:.0f}ms' if near else ''
        print(f'  {name}\n    {cells}\n    in {len(hits)}/{len(cs)}, within a frame in {len(near)}{spread}')

    print('\nPolled values that changed 3 or more times from the row\'s start to 0.3s after it:')
    busy = {k: v for k, v in motion.items() if max(Counter(map(id, v)).values()) >= 3}
    for k, v in sorted(busy.items(), key=lambda kv: -len(kv[1])):
        print(f'  {k}: {len(v)} changes over {len(set(map(id, v)))} closes')
    if not busy:
        print('  none')


if __name__ == '__main__':
    main()
