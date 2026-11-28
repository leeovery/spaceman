"""Resting geometry of the Spaces Bar in a run, measured from the native film against the AX centres.

    rest.py <run-folder>

Names row: every frame just before a `mark enter`, `mark click names` or `mark escape names` (the names row has
rested 0.6s by then, the pointer far below). For each desktop: the caption's text box against its AX centre, and the
pill behind the current desktop.

Thumbnails: the last frame before each `mark enter again` (the pointer rested 1s at 1300,700, off the bar) and the
frames at the end of the rests at the ends (`to right end`, `to left edge`, `to right edge`, `across a gap` marks:
the pointer has rested 1s on the first or last thumbnail). For each thumbnail: its picture against its AX cell, and
the caption under it (all of them at 15; only the hovered one at 16).

Everything is in points, y down from the top of the screen; AX positions are button centres.
"""
import statistics as st
import sys

import numpy as np

import mc27

run = mc27.Run(sys.argv[1])
film = run.film('native')


def frame_before(t, lead=0.02):
    n = run.frame_at('native', t - lead)
    return n, run.frames['native'][n]


def stats(values):
    v = [x for x in values if x is not None and not np.isnan(x)]
    if not v:
        return 'n/a'
    return f'{st.mean(v):7.2f} (min {min(v):7.2f}, max {max(v):7.2f}, n {len(v)})'


def find_pill(f, cap):
    """The lighter rounded rectangle behind a caption, in points, or None: left, right, top, bottom, radius."""
    s = mc27.SCALE
    cx = cap['cx']
    X0, X1 = int((cx - 70) * s), int((cx + 70) * s)
    win = f[:int(40 * s), max(X0, 0):X1].astype(np.float32)
    ox = max(X0, 0)
    band = float(np.median(win[2:8]))  # the band above any pill
    ty0, ty1 = int(cap['cap_top'] * s), int(cap['baseline'] * s)
    lx, rx = int(cap['left'] * s) - ox, int(cap['right'] * s) - ox
    above = win[ty0 - 6:ty0 - 2, lx:rx]
    pill = float(np.median(above))
    if pill - band < 6:
        return None
    level = (band + pill) / 2
    # horizontal extent on each text row, walking out from the text
    rows = []
    for y in range(ty0, ty1):
        row = win[y]
        l = lx
        while l > 0 and row[l - 1] > level:
            l -= 1
        r = rx
        while r < len(row) - 1 and row[r + 1] > level:
            r += 1
        rows.append((l, r))
    left = (min(l for l, _ in rows) + ox) / s
    right = (max(r for _, r in rows) + 1 + ox) / s
    # vertical extent on columns between the text box edges, walking out from above the caps and below the ink
    tops, bottoms = [], []
    by0 = int(cap['bottom'] * s) + 1
    for x in range(lx, rx):
        col = win[:, x]
        y = ty0 - 2
        while y > 0 and col[y - 1] > level:
            y -= 1
        tops.append(y)
        y = by0
        while y < len(col) - 1 and col[y + 1] > level:
            y += 1
        bottoms.append(y + 1)
    top, bottom = st.median(tops) / s, st.median(bottoms) / s
    # corner radius: the inset of the pill's left edge in the rows near its top, against a circle's
    insets = []
    L = int(left * s) - ox
    for y in range(int(top * s), int(top * s) + 16):
        row = win[y]
        x = L
        while x < len(row) and row[x] <= level:
            x += 1
        insets.append(((y + 0.5) / s - top, (x - L) / s))
    best = None
    for r in np.arange(1, 16, 0.25):
        err = 0
        for d, i in insets:
            pred = r - np.sqrt(max(r * r - (r - d) ** 2, 0)) if d < r else 0
            err += (pred - i) ** 2
        if best is None or err < best[0]:
            best = (err, r)
    return dict(left=left, right=right, top=top, bottom=bottom, radius=best[1], band=band, pill=pill)


print(f'# {run.name}: resting geometry\n')

# ---------------- names row ----------------
names_marks = [t for t, m in run.marks if m in ('enter', 'click names', 'escape names')]
print('## Names row at rest\n')
per = {}
pills = []
for mt in names_marks:
    n, t = frame_before(mt)
    bar = run.bar_at(t)
    if not bar or not bar.names_row():
        continue
    f = film[n]
    buttons = sorted(bar.buttons, key=lambda b: b.cx)
    for i, b in enumerate(buttons):
        lo = (buttons[i - 1].cx + b.cx) / 2 if i else b.cx - 50
        hi = (buttons[i + 1].cx + b.cx) / 2 if i + 1 < len(buttons) else b.cx + 50
        cap = mc27.find_text(f, lo, hi, 2, 38)
        if not cap:
            continue
        per.setdefault(b.number, []).append((b, cap))
        pill = find_pill(f, cap)
        if pill:
            pills.append((b, cap, pill, n))
print(f'frames: {len(names_marks)} (just before each mark enter / click names / escape names)')
b0 = per[1][0][0]
print(f'AX buttons: {b0.w:g} x {b0.h:g}, centre y {b0.cy:g} (top {b0.cy - b0.h / 2:g}, bottom {b0.cy + b0.h / 2:g})\n')
print('desktop | AX cx | text left-cx | text right-cx | text cx-AX cx | width | cap top | baseline | ink bottom | '
      'cap height | contrast')
allc = []
for k in sorted(per):
    items = per[k]
    d = lambda key: st.mean(c[key] - b.cx for b, c in items)
    a = lambda key: st.mean(c[key] for b, c in items)
    allc += [c['cx'] - b.cx for b, c in items]
    print(f'{k:3d} | {items[0][0].cx:7.1f} | {d("left"):7.2f} | {d("right"):7.2f} | {d("cx"):+6.2f} | {a("width"):6.2f} | '
          f'{a("cap_top"):6.2f} | {a("baseline"):6.2f} | {a("bottom"):6.2f} | {a("cap_height"):5.2f} | {a("contrast"):4.0f}')
print(f'\ntext centre minus AX centre, all desktops and frames: {stats(allc)}')
caps = [c for items in per.values() for b, c in items]
print(f'cap top {stats([c["cap_top"] for c in caps])}')
print(f'baseline {stats([c["baseline"] for c in caps])}')
print(f'ink bottom (descender) {stats([c["bottom"] for c in caps])}')
print(f'cap height {stats([c["cap_height"] for c in caps])}')
print(f'baseline relative to the AX bottom edge (cy + h/2): '
      f'{stats([c["baseline"] - (b.cy + b.h / 2) for items in per.values() for b, c in items])}')
if pills:
    print('\npill (current desktop):')
    for b, cap, p, n in pills:
        print(f'  frame {n} {b.title}: left {p["left"]:.2f} right {p["right"]:.2f} (width {p["right"] - p["left"]:.2f}) '
              f'top {p["top"]:.2f} bottom {p["bottom"]:.2f} (height {p["bottom"] - p["top"]:.2f}) radius ~{p["radius"]:.2f}; '
              f'pill centre x - AX cx {(p["left"] + p["right"]) / 2 - b.cx:+.2f}; left pad {cap["left"] - p["left"]:.2f}, '
              f'right pad {p["right"] - cap["right"]:.2f}; luma band {p["band"]:.0f} pill {p["pill"]:.0f}')

# ---------------- thumbnails ----------------
print('\n## Thumbnails at rest\n')
rest_frames = []
for t, m in run.marks:
    if m == 'enter again':
        rest_frames.append(('pointer off the bar (before enter again)', frame_before(t)))
    if m in ('to right end', 'to left edge', 'to right edge', 'across a gap'):
        p = run.pointer_at(t - 0.02)
        rest_frames.append((f'pointer resting at x {p[1]:.0f} y {p[2]:.0f} (before {m})', frame_before(t)))

for label, (n, t) in rest_frames:
    bar = run.bar_at(t)
    if not bar or not bar.thumbnails():
        print(f'{label}: frame {n}: AX not thumbnails, skipped')
        continue
    f = film[n]
    pb = mc27.pointer_box(run, t)
    found = mc27.find_thumbnails(f, mask_boxes=[pb] if pb else ())
    print(f'### frame {n} at {t:.3f}: {label}; AX sample {bar.t:.3f}; {len(found)} picture runs found\n')
    print('desktop | AX cx | AX w | film left | film right | film w | w/AX w | film cx-AX cx | top | bottom | h | '
          'film cy-AX cy | caption: cx-AX cx | width | cap top | baseline | baseline-pic bottom | cap h')
    buttons = sorted(bar.buttons, key=lambda b: b.cx)
    for l, r in found:
        c = (l + r) / 2
        b = min(buttons, key=lambda b: abs(b.cx - c))
        if abs(b.cx - c) > 40:
            print(f'  (unmatched picture {l:.1f}-{r:.1f}: the add button?)')
            continue
        rows = mc27.thumbnail_rows(f, l, r)
        if not rows:
            continue
        top, bottom = rows
        cap = mc27.find_text(f, l, r, bottom + 1, 143)
        cs = (f'{cap["cx"] - b.cx:+6.2f} | {cap["width"]:6.2f} | {cap["cap_top"]:6.2f} | {cap["baseline"]:6.2f} | '
              f'{cap["baseline"] - bottom:5.2f} | {cap["cap_height"]:5.2f}') if cap else '-'
        print(f'{b.number:3d} | {b.cx:7.2f} | {b.w:6.2f} | {l:7.2f} | {r:7.2f} | {r - l:6.2f} | {(r - l) / b.w:.4f} | '
              f'{c - b.cx:+6.2f} | {top:6.2f} | {bottom:6.2f} | {bottom - top:5.2f} | {(top + bottom) / 2 - b.cy:+5.2f} | {cs}')
    bb = mc27.band_bottom(f, 2, 30)
    print(f'\nband bottom (x 2-30): {bb[0]:.2f} (step {bb[1]:.0f} levels); AX group {bar.group}\n')
