"""The grow: the names row turning into thumbnails when the pointer reaches the top of the screen, frame by frame.

    grow.py <run-folder> [--csv out.csv]

For each `mark enter` that starts from the names row, from 0.05s before the pointer's first move to 0.9s after
`mark thumbnails`, each frame gets:
  - the rows with detail in them (mean |dI/dx| across the bar, the pointer masked): the caption row(s) and the
    pictures' rows, as runs of rows, in points;
  - the band's bottom edge (x 2-30pt, always band);
  - each caption: the ink box of every word group in the caption row, matched to desktops left to right
    (during the crossfade a group is the union of the outgoing and incoming captions), with its peak ink
    contrast (luma levels above the band: opacity times the text's brightness);
  - the pictures' bottom edge and the strip's two ends (the first picture's left edge and the last one's right).
Then, per grow: when things start moving relative to `mark enter`, to the pointer crossing y 40 and to the AX
switch, and fits of delay + duration + cubic Bézier, from `mark enter`, to each caption's x and baseline, to the
pictures' bottom edge and the strip ends, and to the band's bottom.
"""
import sys

import numpy as np

import mc27

run = mc27.Run(sys.argv[1])
film = run.film('native')
times = run.frames['native']
S = mc27.SCALE
csv_out = open(sys.argv[sys.argv.index('--csv') + 1], 'w') if '--csv' in sys.argv else None
if csv_out:
    csv_out.write('grow,frame,t,band_bottom,pic_bottom,pic_top,strip_left,strip_right,k,cap_left,cap_right,'
                  'cap_top,cap_bottom,cap_contrast,all_left,all_right,all_top,all_bottom,under_pointer\n')


def detail_rows(f, mask):
    """Mean |dI/dx| per px row over x 40..2520pt, pointer masked."""
    img = f[:, int(40 * S):int(2520 * S)].astype(np.float32)
    d = np.abs(np.diff(img, axis=1))
    if mask:
        x0, x1, y0, y1 = mask
        x0 -= int(40 * S)
        x1 -= int(40 * S)
        d[max(y0, 0):max(y1, 0), max(x0, 0):max(x1, 0)] = np.nan
    return np.nanmean(d, axis=1)


def runs_of(flags, min_len=1):
    out, y = [], 0
    n = len(flags)
    while y < n:
        if flags[y]:
            s = y
            while y < n and flags[y]:
                y += 1
            if y - s >= min_len:
                out.append((s, y))
        else:
            y += 1
    return out


def caption_groups(f, y0, y1, expected, mask):
    """Word groups of ink in px rows y0..y1, left to right: (left, right, top, bottom, contrast) in points."""
    img = f[y0:y1].astype(np.float32)
    bg = np.median(img, axis=1, keepdims=True)  # the band: captions cover well under half of each row
    ink = img - bg
    if mask:
        x0, x1, my0, my1 = mask
        ink[max(my0 - y0, 0):max(my1 - y0, 0), max(x0, 0):max(x1, 0)] = 0
    col = ink.max(axis=0)
    peak = np.percentile(col[col > 0], 99.5) if np.any(col > 0) else 0
    if peak < 20:
        return []
    on = col > max(peak * 0.3, 15)
    # close gaps narrower than 8pt (the space inside "Desktop N"), keep wider ones (between captions)
    groups = runs_of(on)
    merged = []
    for a, b in groups:
        if merged and a - merged[-1][1] < 8 * S:
            merged[-1] = (merged[-1][0], b)
        else:
            merged.append((a, b))
    out = []
    for a, b in merged:
        if (b - a) / S < 12:
            continue
        a2, b2 = max(a - int(10 * S), 0), min(b + int(10 * S), ink.shape[1])
        # the band's brightness drifts along the bar, so measure this caption against the band right around it
        wa, wb = max(a - int(40 * S), 0), min(b + int(40 * S), ink.shape[1])
        local = np.median(img[:, wa:wb], axis=1, keepdims=True)
        sub = img[:, a2:b2] - local
        if mask:
            mx0, mx1, my0, my1 = mask
            sub[max(my0 - y0, 0):max(my1 - y0, 0), max(mx0 - a2, 0):max(mx1 - a2, 0)] = 0
        c = float(sub.max())
        if c < 15:
            continue
        boxes = []
        for level in (c / 2, max(c * 0.12, 12)):  # the strong copy's ink, then all ink (a fading copy too)
            cols = np.where(sub.max(axis=0) > level)[0]
            rows = np.where(sub.max(axis=1) > level)[0]
            boxes.append(((a2 + cols[0]) / S, (a2 + cols[-1] + 1) / S, (y0 + rows[0]) / S, (y0 + rows[-1] + 1) / S))
        hidden = bool(mask) and mask[0] / S < boxes[1][1] + 2 and mask[1] / S > boxes[1][0] - 2 and \
            mask[2] / S < boxes[1][3] and mask[3] / S > boxes[1][2]
        out.append(boxes[0] + (c,) + boxes[1] + (hidden,))
    return out


def strip_ends(f, y0, y1, mask):
    """The first picture's left edge and the last one's right edge, from smooth-band columns in px rows y0..y1."""
    if y1 - y0 < 6:
        return None, None
    gaps = mc27.gap_columns(f, y0, y1, mask_boxes=[mask] if mask else ())
    busy = np.where(~gaps[int(30 * S):int(2545 * S)])[0] + int(30 * S)
    if len(busy) == 0:
        return None, None
    return (busy[0] + 1) / S, busy[-1] / S


grows = []
for t, m in run.marks:
    if m != 'enter':
        continue
    bar = run.bar_at(t)
    if not bar or not bar.names_row():
        continue
    end = run.next_mark_after(t)
    grows.append((t, end[0] if end else t + 0.5))

results = []
for gi, (t_enter, t_thumbs) in enumerate(grows):
    p_moves = [p for p in run.pointer if t_enter <= p[0] <= t_thumbs]
    first_move = p_moves[0][0] if p_moves else t_enter
    cross40 = next((p[0] for p in p_moves if p[2] <= 40), None)
    at_top = next((p[0] for p in p_moves if p[2] <= 15.01), None)
    ax_switch = next((b.t for b in run.bars if b.t > t_enter and b.open and b.thumbnails()), None)
    ax_first_change = next((b.t for b in run.bars if b.t > t_enter and b.open and not b.names_row()), None)
    names = sorted(run.bar_at(t_enter).buttons, key=lambda b: b.cx)
    expected = len(names)
    rows = []
    for n, t in enumerate(times):
        if t < first_move - 0.05 or t > t_thumbs + 0.9:
            continue
        f = film[n]
        mask = mc27.pointer_box(run, t)
        e = detail_rows(f, mask)
        flags = e > 1.6
        rr = [(a / S, b / S) for a, b in runs_of(flags, 2)]
        bb, _ = mc27.band_bottom(f, 2, 30)
        # caption row: the lowest run of rows above the band bottom that is under 20pt tall
        cap_run = next((r for r in reversed(rr) if r[1] <= bb + 1 and r[1] - r[0] < 20 and r[0] > 1), None)
        pic_run = max((r for r in rr if r[1] - r[0] >= 20 or (r[0] < 1 and r[1] > 3)), key=lambda r: r[1] - r[0],
                      default=None)
        caps = []
        if cap_run:
            caps = caption_groups(f, int(cap_run[0] * S) - 3, int(cap_run[1] * S) + 3, expected, mask)
        sl = sr = None
        if pic_run:
            sl, sr = strip_ends(f, int(pic_run[0] * S) + 4, int(pic_run[1] * S) - 4, mask)
        rows.append(dict(n=n, t=t, band=bb, runs=rr, cap_run=cap_run, pic=pic_run, caps=caps, sl=sl, sr=sr))
        if csv_out:
            pb = f'{pic_run[1]:.2f},{pic_run[0]:.2f}' if pic_run else ','
            se = f'{sl if sl is not None else ""},{sr if sr is not None else ""}'
            if caps:
                for k, c in enumerate(caps):
                    csv_out.write(f'{gi},{n},{t:.6f},{bb:.2f},{pb},{se},{k},{c[0]:.2f},{c[1]:.2f},{c[2]:.2f},'
                                  f'{c[3]:.2f},{c[4]:.0f},{c[5]:.2f},{c[6]:.2f},{c[7]:.2f},{c[8]:.2f},{int(c[9])}\n')
            else:
                csv_out.write(f'{gi},{n},{t:.6f},{bb:.2f},{pb},{se},,,,,,,,,,,\n')
    results.append(dict(t_enter=t_enter, t_thumbs=t_thumbs, first_move=first_move, cross40=cross40, at_top=at_top,
                        ax_switch=ax_switch, ax_first_change=ax_first_change, names=names, rows=rows))

# ---------------- report ----------------
print(f'# {run.name}: the grow, {len(results)} from the names row\n')
for gi, g in enumerate(results):
    te = g['t_enter']
    rel = lambda t: f'{(t - te) * 1000:+.0f}ms' if t is not None else '-'
    print(f'## grow {gi}: mark enter {te:.3f}; pointer first move {rel(g["first_move"])}, crosses y 40 '
          f'{rel(g["cross40"])}, reaches y 15 {rel(g["at_top"])}; AX first not names row {rel(g["ax_first_change"])}, '
          f'AX thumbnails {rel(g["ax_switch"])}\n')
    print('frame | t-enter ms | t-cross40 ms | band bottom | detail runs (pt) | captions found | first caption box '
          '(l r top bottom contrast) | last caption | strip ends')
    for r in g['rows']:
        c0 = r['caps'][0] if r['caps'] else None
        c1 = r['caps'][-1] if r['caps'] else None
        fc = lambda c: f'{c[0]:7.1f} {c[1]:7.1f} {c[2]:6.1f} {c[3]:6.1f} {c[4]:4.0f}' if c else '-'
        runs = ' '.join(f'{a:.1f}-{b:.1f}' for a, b in r['runs'])
        ends = f'{r["sl"]:.1f}..{r["sr"]:.1f}' if r['sl'] is not None else '-'
        c40 = (r['t'] - g['cross40']) * 1000 if g['cross40'] else float('nan')
        print(f'{r["n"]:5d} | {(r["t"] - te) * 1000:6.0f} | {c40:6.0f} | {r["band"]:6.2f} | {runs} | {len(r["caps"]):2d} | '
              f'{fc(c0)} | {fc(c1)} | {ends}')
    print()
