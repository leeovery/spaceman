"""Shared helpers for measuring macOS 27's Mission Control Spaces Bar from film27 runs.

Run every script here with numpy, e.g.:
    uv run --offline --no-project --with numpy python tools/measure/analysis/<script>.py tools/measure/runs/r2

A run folder holds log.txt, native.mov, shown.mov and, in runs since it was added, labels.mov (see film27.swift).
Films are the main display's top 200pt at 2x (5120x400 px) unless the run says otherwise in its
`<film> filming WxH px` line (`film27 --band`), one frame each time the screen changed, so frame n's time is the
log's `<film> frame n` line.
The first use of a film decodes its luma once into MC27_CACHE (default: the temp folder), about 2MB a frame,
and later uses memory-map it.
"""
import bisect
import os
import subprocess
import tempfile

import numpy as np

FFMPEG = '/opt/homebrew/bin/ffmpeg'
W, H = 5120, 400  # a film's size in px unless its log says otherwise
SCALE = 2.0  # px per pt
CACHE = os.environ.get('MC27_CACHE', os.path.join(tempfile.gettempdir(), 'mc27-cache'))


class Button:
    __slots__ = ('title', 'cx', 'cy', 'w', 'h')

    def __init__(self, title, cx, cy, w, h):
        self.title, self.cx, self.cy, self.w, self.h = title, cx, cy, w, h

    @property
    def number(self):
        return int(self.title.split('_')[-1])

    def __repr__(self):
        return f'{self.title}@{self.cx:.2f},{self.cy:.2f},{self.w:.2f},{self.h:.2f}'


class Bar:
    """One AX sample: open with buttons (centres, in points), or closed."""

    def __init__(self, t, buttons=None, group=None):
        self.t, self.buttons, self.group = t, buttons, group

    @property
    def open(self):
        return self.buttons is not None

    def by_number(self):
        return {b.number: b for b in self.buttons or []}

    def names_row(self):
        return bool(self.buttons) and all(b.h >= 120 and b.cy - b.h / 2 < 0 for b in self.buttons)

    def thumbnails(self):
        return bool(self.buttons) and all(60 < b.h < 200 and b.cy - b.h / 2 > 0 for b in self.buttons)


class Run:
    def __init__(self, folder):
        self.folder = folder.rstrip('/')
        self.name = os.path.basename(self.folder)
        self.frames = {'native': [], 'shown': [], 'labels': []}
        self.size = {}  # film: (width, height) px
        self.refresh_hz = None  # the main display's, from runs that log it
        self.stopping = {}  # film: when film27 began to stop it, from runs that log it
        self.bars, self.marks, self.pointer, self.events, self.dropped, self.lines = [], [], [], [], [], []
        with open(os.path.join(self.folder, 'log.txt')) as log:
            lines = log.readlines()
        for line in lines:
            parts = line.split()
            if len(parts) < 2:
                continue
            t = float(parts[0])
            rest = parts[1:]
            if len(rest) == 3 and rest[1] == 'frame' and rest[2].isdigit():
                film = self.frames[rest[0]]
                assert int(rest[2]) == len(film), line
                film.append(t)
            elif rest[0] == 'p' and len(rest) == 3:
                self.pointer.append((t, float(rest[1]), float(rest[2])))
            elif rest[0] == 'bar' and len(rest) >= 2 and rest[1] == 'closed':
                self.bars.append(Bar(t))
            elif rest[0] == 'bar' and rest[1].isdigit():
                buttons, group = [], None
                for field in rest[2:]:
                    name, _, nums = field.partition('@')
                    if name == 'group':
                        group = tuple(float(v) for v in nums.split(',')) if nums != '-' else None
                    else:
                        x, y, w, h = (float(v) for v in nums.split(','))
                        buttons.append(Button(name, x, y, w, h))
                self.bars.append(Bar(t, buttons, group))
            elif rest[0] in self.frames and len(rest) >= 3 and rest[1] == 'filming':
                self.size[rest[0]] = tuple(int(v) for v in rest[2].split('x'))
            elif rest[0] == 'mark':
                self.marks.append((t, ' '.join(rest[1:])))
            elif rest[0] in ('key', 'click'):
                self.events.append((t, ' '.join(rest[:2]) if rest[0] == 'click' else ' '.join(rest)))
            elif rest[0] in self.frames and ('dropped' in rest or rest[1:3] == ['append', 'failed:']):
                self.dropped.append((t, rest[0]))
            elif rest[0] in self.frames and (rest[1:] == ['stopping'] or rest[1:3] == ['stream', 'stopped:']):
                # film27 stopping it, or its stream dying mid-run: the first of them
                self.stopping[rest[0]] = min(self.stopping.get(rest[0], t), t)
            elif rest[:2] == ['main', 'display'] and 'refreshing' in rest:
                self.refresh_hz = float(rest[rest.index('refreshing') + 2])  # 0 when macOS gave no rate
            else:
                self.lines.append((t, ' '.join(rest)))
        self.bar_times = [b.t for b in self.bars]
        self.pointer_times = [p[0] for p in self.pointer]
        self._films = {}

    # -- time lookups --
    def frame_at(self, film, t):
        """Index of the last frame presented at or before t."""
        return bisect.bisect_right(self.frames[film], t) - 1

    def bar_at(self, t):
        """The AX sample in force at t (the last one logged at or before it)."""
        i = bisect.bisect_right(self.bar_times, t) - 1
        return self.bars[i] if i >= 0 else None

    def pointer_at(self, t):
        i = bisect.bisect_right(self.pointer_times, t) - 1
        return self.pointer[i] if i >= 0 else None

    def mark_times(self, name):
        return [t for t, m in self.marks if m == name]

    def next_mark_after(self, t):
        for mt, m in self.marks:
            if mt > t:
                return mt, m
        return None

    def sessions(self):
        """(start, end, label) for each Mission Control session, from the open to the close."""
        out, start = [], None
        for b in self.bars:
            if b.open and start is None:
                start = b.t
            elif not b.open and start is not None:
                out.append((start, b.t))
                start = None
        return out

    # -- frames --
    def film(self, film='native'):
        """The film's luma as a memory map of shape (frames, height, width), uint8: (n, 400, 5120) by default."""
        w, h = self.size.get(film, (W, H))
        return self._decoded(film, 'y8', (h, w), self._decode_luma)

    def chroma(self, film='native'):
        """The film's colour, its U and V planes at half the size each way (the films are 4:2:0), as a memory map
        of shape (frames, 2, height / 2, width / 2), uint8. About 1MB a frame in the cache."""
        w, h = self.size.get(film, (W, H))
        return self._decoded(film, 'uv8', (2, h // 2, w // 2), self._decode_chroma)

    def _decoded(self, film, kind, shape, decode):
        if (film, kind) in self._films:
            return self._films[film, kind]
        os.makedirs(CACHE, exist_ok=True)
        path = os.path.join(CACHE, f'{self.name}_{film}_{os.path.getsize(self.movie(film))}.{kind}')
        if not os.path.exists(path):
            with open(path + '.part', 'wb') as out:
                decode(film, out)
            os.rename(path + '.part', path)
        n = os.path.getsize(path) // int(np.prod(shape))
        assert n == len(self.frames[film]), f'{film}: decoded {n} frames, logged {len(self.frames[film])}'
        m = np.memmap(path, dtype=np.uint8, mode='r', shape=(n,) + shape)
        self._films[film, kind] = m
        return m

    def _ffmpeg(self, film, pix_fmt):
        return [FFMPEG, '-v', 'error', '-i', self.movie(film), '-fps_mode', 'passthrough', '-f', 'rawvideo',
                '-pix_fmt', pix_fmt, '-']

    def _decode_luma(self, film, out):
        subprocess.run(self._ffmpeg(film, 'gray'), stdout=out, check=True)

    def _decode_chroma(self, film, out):
        """Decodes 4:2:0 frames and keeps each one's U and V planes, which follow its luma."""
        w, h = self.size.get(film, (W, H))
        luma, frame = w * h, w * h * 3 // 2
        with subprocess.Popen(self._ffmpeg(film, 'yuv420p'), stdout=subprocess.PIPE) as decoder:
            while chunk := decoder.stdout.read(frame):
                out.write(chunk[luma:])
        if decoder.returncode:
            raise subprocess.CalledProcessError(decoder.returncode, FFMPEG)

    def movie(self, film):
        return os.path.join(self.folder, f'{film}.mov')


def save_png(path, image):
    """Writes a uint8 gray (h, w) or RGB (h, w, 3) array as PNG through ffmpeg."""
    image = np.ascontiguousarray(image, dtype=np.uint8)
    fmt = 'gray' if image.ndim == 2 else 'rgb24'
    h, w = image.shape[:2]
    subprocess.run([FFMPEG, '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', fmt, '-s', f'{w}x{h}', '-i', '-',
                    path], input=image.tobytes(), check=True)


# -- cubic Bézier, as CSS cubic-bezier() and Spaceman's CubicBezier --

def bezier(x, x1, y1, x2, y2):
    """The curve's height x of the way across, vectorised; 0 before 0 and 1 after 1."""
    x = np.asarray(x, dtype=float)
    s = np.clip(x, 0, 1).copy()
    lo, hi = np.zeros_like(s), np.ones_like(s)
    for _ in range(26):
        mid = (lo + hi) / 2
        u = 1 - mid
        bx = 3 * u * u * mid * x1 + 3 * u * mid * mid * x2 + mid ** 3
        below = bx < s
        lo = np.where(below, mid, lo)
        hi = np.where(below, hi, mid)
    p = (lo + hi) / 2
    u = 1 - p
    y = 3 * u * u * p * y1 + 3 * u * p * p * y2 + p ** 3
    return np.where(x <= 0, 0.0, np.where(x >= 1, 1.0, y))


def fit_timing(times, progress, reference, delays=None, durations=None, weights=None):
    """Fits progress (0 at the start, 1 at the end) against time with delay + duration + cubic Bézier, from
    `reference`. A coarse grid over delay and duration, then over the control points, refined by a local search.
    Returns (delay, duration, (x1, y1, x2, y2), rms, worst) with errors in progress units."""
    t = np.asarray(times, float) - reference
    p = np.asarray(progress, float)
    w = np.ones_like(p) if weights is None else np.asarray(weights, float)
    if delays is None:
        delays = np.arange(-0.05, 0.3, 0.004)
    if durations is None:
        durations = np.arange(0.1, 0.8, 0.005)

    def err(params):
        d, du, x1, y1, x2, y2 = params
        if du <= 0.02 or not (0 <= x1 <= 1 and 0 <= x2 <= 1):
            return 1e9
        r = bezier((t - d) / du, x1, y1, x2, y2) - p
        return float(np.sum(w * r * r))

    # Coarse: with a plain ease-in-out, find delay and duration.
    best = None
    for x1, y1, x2, y2 in [(0.42, 0, 0.58, 1), (0.25, 0.1, 0.25, 1), (0, 0, 0.58, 1), (0.42, 0, 1, 1), (0, 0, 1, 1)]:
        for d in delays:
            for du in durations[::4]:
                e = err((d, du, x1, y1, x2, y2))
                if best is None or e < best[0]:
                    best = (e, [d, du, x1, y1, x2, y2])
    params = best[1]
    # Local pattern search over all six.
    steps = [0.004, 0.005, 0.05, 0.05, 0.05, 0.05]
    current = err(params)
    for _ in range(12):
        improved = True
        while improved:
            improved = False
            for i in range(6):
                for sign in (1, -1):
                    trial = list(params)
                    trial[i] += sign * steps[i]
                    e = err(trial)
                    if e < current - 1e-12:
                        params, current, improved = trial, e, True
        steps = [s / 2 for s in steps]
    d, du, x1, y1, x2, y2 = params
    r = bezier((t - d) / du, x1, y1, x2, y2) - p
    return d, du, (x1, y1, x2, y2), float(np.sqrt(np.mean(r * r))), float(np.max(np.abs(r)))


def fmt_bezier(c):
    return 'CubicBezier(' + ', '.join(f'{v:.3f}' for v in c) + ')'


def fit_robust(series, **kw):
    """fit_series, then again without the samples more than 3 robust sigmas (and over 2pt) off the first fit: frames
    whose picture came a refresh early or late (the compositor stalls and catches up). Returns the second fit with
    `dropped` (how many samples it left out) and `first` (the fit on everything)."""
    first = fit_series(series, **kw)
    params = [first['delay'], first['duration']] + list(first['curve'])
    r = first['residuals']
    mad = 1.4826 * float(np.median(np.abs(r - np.median(r))))
    keep = np.abs(r) <= max(3 * mad, 2.0)
    if keep.all():
        first['dropped'] = 0
        first['first'] = first
        return first
    out, i = [], 0
    for s in series:
        k = keep[i:i + len(s['t'])]
        i += len(s['t'])
        if k.sum() >= 2:
            out.append(dict(s, t=list(np.asarray(s['t'])[k]), v=list(np.asarray(s['v'])[k])))
    second = fit_series(out, init=params, **{k: v for k, v in kw.items() if k != 'init'})
    second['dropped'] = int((~keep).sum())
    second['first'] = first
    return second


def fit_series(series, delays=None, durations=None, curves=None, init=None):
    """One delay + duration + cubic Bézier shared by several tracks, in points. Each track is a dict with t (uptimes),
    v (values, pt), ref (the uptime its delay counts from), end (its resting value after) and start (its resting value
    before, or None to fit it too: a thing that comes from off the screen). Returns a dict: delay, duration, curve,
    rms and worst error in pt, n samples, and the fitted starts and ends. Either start or end (not both) may be None:
    a thing that comes from, or goes, off the screen."""
    T = np.concatenate([np.asarray(s['t'], float) - s['ref'] for s in series])
    V = np.concatenate([np.asarray(s['v'], float) for s in series])
    idx = np.concatenate([np.full(len(s['t']), i) for i, s in enumerate(series)])
    m = len(series)
    free_start = np.array([s.get('start') is None for s in series])
    free_end = np.array([s.get('end') is None for s in series])
    start0 = np.array([0.0 if s.get('start') is None else s['start'] for s in series], float)
    end0 = np.array([0.0 if s.get('end') is None else s['end'] for s in series], float)
    if delays is None:
        delays = np.arange(-0.05, 0.35, 0.006)
    if durations is None:
        durations = np.arange(0.06, 0.9, 0.015)

    def residuals(params):
        d, du, x1, y1, x2, y2 = params
        b = bezier((T - d) / du, x1, y1, x2, y2)
        starts, ends = start0.copy(), end0.copy()
        if free_start.any():  # v - end = (start - end)(1 - b)
            left = 1 - b
            num = np.bincount(idx, (V - end0[idx]) * left, m)
            den = np.bincount(idx, left * left, m)
            starts = np.where(free_start, end0 + num / np.maximum(den, 1e-9), starts)
        if free_end.any():  # v - start = (end - start) b
            num = np.bincount(idx, (V - start0[idx]) * b, m)
            den = np.bincount(idx, b * b, m)
            ends = np.where(free_end, start0 + num / np.maximum(den, 1e-9), ends)
        return starts[idx] + (ends[idx] - starts[idx]) * b - V, list(starts), list(ends)

    def err(params):
        d, du, x1, y1, x2, y2 = params
        if du <= 0.02 or not (0 <= x1 <= 1 and 0 <= x2 <= 1):
            return 1e18
        r = residuals(params)[0]
        return float(np.sum(r * r))

    if init is not None:
        params = list(init)
    else:
        best = None
        for c in curves or [(0.42, 0, 0.58, 1), (0.25, 0.1, 0.25, 1), (0, 0, 0.58, 1), (0.42, 0, 1, 1), (0, 0, 1, 1),
                            (0.2, 0.8, 0.4, 1)]:
            for d in delays:
                for du in durations[::3]:
                    e = err((d, du) + tuple(c))
                    if best is None or e < best[0]:
                        best = (e, [d, du] + list(c))
        params = best[1]
    steps = [0.004, 0.01, 0.05, 0.05, 0.05, 0.05]
    current = err(params)
    for _ in range(14):
        improved = True
        while improved:
            improved = False
            for i in range(6):
                for sign in (1, -1):
                    trial = list(params)
                    trial[i] += sign * steps[i]
                    e = err(trial)
                    if e < current - 1e-12:
                        params, current, improved = trial, e, True
        steps = [s / 2 for s in steps]
    r, starts, ends = residuals(params)
    return dict(delay=params[0], duration=params[1], curve=tuple(params[2:]), rms=float(np.sqrt(np.mean(r * r))),
                worst=float(np.max(np.abs(r))), n=len(r), starts=starts, ends=ends, residuals=r)


def describe_fit(name, fit, reference_name):
    text = (f'{name}: delay {fit["delay"] * 1000:.0f}ms after {reference_name}, '
            f'duration {fit["duration"] * 1000:.0f}ms, {fmt_bezier(fit["curve"])}; {fit["n"]} samples, '
            f'rms {fit["rms"]:.2f}pt, worst {fit["worst"]:.2f}pt')
    if fit.get('dropped'):
        f0 = fit['first']
        text += (f' (after leaving out {fit["dropped"]} samples off by a refresh; on all {f0["n"]}: rms '
                 f'{f0["rms"]:.2f}pt, worst {f0["worst"]:.2f}pt)')
    return text


# -- detectors, on one luma frame (H, W) uint8, in px unless named _pt --

def _crossing(profile, level, start, step):
    """Index (fractional) where profile first crosses level walking from start by step (+1/-1), interpolated."""
    i = start
    n = len(profile)
    while 0 <= i + step < n:
        a, b = profile[i], profile[i + step]
        if (a < level) != (b < level):
            return i + step * (level - a) / (b - a)
        i += step
    return float(start)


def find_text(frame, x0, x1, y0, y1, min_contrast=35, bright=True):
    """The caption text (light glyphs on a smooth background) in a box given in points. Returns a dict in points:
    left, right, cx (text box), cap_top and baseline (from the first glyph, a capital), bottom (lowest ink, the
    descender), contrast (peak text minus background, luma levels), glyphs; or None when there is no text.
    Edges are where the ink profile crosses half its peak, interpolated."""
    X0, X1, Y0, Y1 = (int(round(v * SCALE)) for v in (x0, x1, y0, y1))
    X0, Y0 = max(X0, 0), max(Y0, 0)
    X1, Y1 = min(X1, frame.shape[1]), min(Y1, frame.shape[0])
    if X1 - X0 < 8 or Y1 - Y0 < 6:
        return None
    img = frame[Y0:Y1, X0:X1].astype(np.float32)
    bg = np.median(img, axis=1, keepdims=True)
    ink = (img - bg) if bright else (bg - img)
    peak = float(np.percentile(ink, 99.7))
    if peak < min_contrast:
        return None
    half = peak / 2
    cols = ink.max(axis=0)
    on = np.where(cols > half)[0]
    if len(on) == 0:
        return None
    # glyph runs: columns with ink, split where a column has none
    runs, start = [], on[0]
    for a, b in zip(on, on[1:]):
        if b != a + 1:
            runs.append((start, a))
            start = b
    runs.append((start, on[-1]))
    # Drop specks far from the main text (more than 12pt from the nearest big run).
    sizes = [(b - a + 1) for a, b in runs]
    if max(sizes) < 2:
        return None
    left = _crossing(cols, half, int(on[0]), -1) if on[0] > 0 else 0.0
    right = _crossing(cols, half, int(on[-1]), 1) if on[-1] < len(cols) - 1 else float(len(cols) - 1)
    a, b = runs[0]
    first = ink[:, a:b + 1].max(axis=1)
    rows_on = np.where(first > half)[0]
    cap_top = _crossing(first, half, int(rows_on[0]), -1)
    base = _crossing(first, half, int(rows_on[-1]), 1)
    allrows = ink[:, on[0]:on[-1] + 1].max(axis=1)
    rows_all = np.where(allrows > half)[0]
    bottom = _crossing(allrows, half, int(rows_all[-1]), 1)
    top = _crossing(allrows, half, int(rows_all[0]), -1)
    # The crossing walks outwards from the last inked index, so an edge lies half a pixel out from it.
    to_pt = lambda v, o: (v + o) / SCALE
    res = dict(left=to_pt(left + 0.5, X0), right=to_pt(right + 0.5, X0), cap_top=to_pt(cap_top + 0.5, Y0),
               baseline=to_pt(base + 0.5, Y0), bottom=to_pt(bottom + 0.5, Y0), top=to_pt(top + 0.5, Y0),
               contrast=peak, glyphs=len(runs), background=float(np.median(bg)))
    res['cx'] = (res['left'] + res['right']) / 2
    res['width'] = res['right'] - res['left']
    res['cap_height'] = res['baseline'] - res['cap_top']
    return res


def gap_columns(frame, y0, y1, x0=0, x1=None, grad=5, mask_boxes=()):
    """For each column in [x0, x1) px, whether the rows y0..y1 px there are the bar's blurred band: no step of more
    than grad levels down the column, nor to either neighbouring column. A thumbnail's edge columns therefore mark
    their gap neighbours too, so a run of non-gap columns s..e is a thumbnail covering px s+1..e-1. mask_boxes are
    (x0, x1, y0, y1) px boxes to ignore (the pointer). Returns a bool array over the columns."""
    x1 = frame.shape[1] if x1 is None else x1
    img = frame[y0:y1, x0:x1].astype(np.float32)
    for bx0, bx1, by0, by1 in mask_boxes:
        cx0, cx1 = max(bx0 - x0, 0), min(bx1 - x0, img.shape[1])
        cy0, cy1 = max(by0 - y0, 0), min(by1 - y0, img.shape[0])
        if cx0 < cx1 and cy0 < cy1:
            img[cy0:cy1, cx0:cx1] = np.nan
    with np.errstate(all='ignore'):
        dy = np.nan_to_num(np.nanmax(np.abs(np.diff(img, axis=0)), axis=0), nan=0.0)
        dx = np.nan_to_num(np.nanmax(np.abs(np.diff(img, axis=1)), axis=0), nan=0.0)
    near = np.zeros(img.shape[1])
    near[1:] = dx
    near[:-1] = np.maximum(near[:-1], dx)
    return (dy <= grad) & (near <= grad)


def pointer_box(run, t, film_scale=SCALE):
    """The cursor's box in px at time t (the arrow's hot spot at top-left, about 14x22pt), or None."""
    p = run.pointer_at(t)
    if p is None:
        return None
    _, x, y = p
    return (int((x - 4) * film_scale), int((x + 16) * film_scale), int((y - 4) * film_scale),
            int((y + 24) * film_scale))


def find_thumbnails(frame, y0_pt=50, y1_pt=95, min_width_pt=20, mask_boxes=(), ref_top_pt=(3, 10),
                    ref_bottom_pt=(137, 141), band_tolerance=10):
    """Thumbnails along the bar, as (left, right) in points: runs of non-background columns in rows y0..y1 pt.
    A background column is smooth (gap_columns) and, row by row, within band_tolerance levels of the band there,
    predicted by interpolating down the column between the band's rows above the thumbnails (ref_top_pt) and
    below them (ref_bottom_pt): that keeps smooth stretches inside a thumbnail (a dark window, a white page, the
    sky) from passing for gaps."""
    Y0, Y1 = int(y0_pt * SCALE), int(y1_pt * SCALE)
    gaps = gap_columns(frame, Y0, Y1, mask_boxes=mask_boxes)
    if ref_top_pt and ref_bottom_pt:
        ta, tb = (int(v * SCALE) for v in ref_top_pt)
        ba, bb = (int(v * SCALE) for v in ref_bottom_pt)
        top = np.median(frame[ta:tb].astype(np.float32), axis=0)
        bottom = np.median(frame[ba:bb].astype(np.float32), axis=0)
        yt, yb = (ta + tb) / 2, (ba + bb) / 2
        mid = np.median(frame[Y0:Y1], axis=0).astype(np.float32)  # a median, so the pointer can't sway it
        w = ((Y0 + Y1) / 2 - yt) / (yb - yt)
        predicted = top * (1 - w) + bottom * w
        gaps &= np.abs(mid - predicted) <= band_tolerance
    out, x = [], 0
    n = len(gaps)
    while x < n:
        if not gaps[x]:
            s = x
            while x < n and not gaps[x]:
                x += 1
            if (x - s) / SCALE >= min_width_pt:
                out.append(((s + 1) / SCALE, (x - 1) / SCALE))
        else:
            x += 1
    return out


def thumbnail_rows(frame, left_pt, right_pt, y_from_pt=2, y_to_pt=170, flat=8, inset_pt=3):
    """A thumbnail's top and bottom in points: the rows within its columns that differ from the background beside
    it (interpolated between the gaps left and right of it) in over a quarter of its columns."""
    L, R = int(round((left_pt + inset_pt) * SCALE)), int(round((right_pt - inset_pt) * SCALE))
    Y0, Y1 = int(y_from_pt * SCALE), int(y_to_pt * SCALE)
    gl = int(round(left_pt * SCALE)) - 3
    gr = int(round(right_pt * SCALE)) + 3
    if gl < 0 or gr >= frame.shape[1]:
        side = frame[Y0:Y1, gr if gl < 0 else gl].astype(np.float32)
        bg = np.repeat(side[:, None], R - L, 1)
    else:
        a = frame[Y0:Y1, gl].astype(np.float32)
        b = frame[Y0:Y1, gr].astype(np.float32)
        w = np.linspace(0, 1, R - L)[None, :]
        bg = a[:, None] * (1 - w) + b[:, None] * w
    dev = np.abs(frame[Y0:Y1, L:R].astype(np.float32) - bg) > flat
    frac = dev.mean(axis=1)
    rows = np.where(frac > 0.25)[0]
    if len(rows) == 0:
        return None
    # the longest run of such rows is the thumbnail (captions below are a separate, thinner run)
    runs, s = [], rows[0]
    for a, b in zip(rows, rows[1:]):
        if b > a + 2:
            runs.append((s, a))
            s = b
    runs.append((s, rows[-1]))
    s, e = max(runs, key=lambda r: r[1] - r[0])
    top = _crossing(frac, 0.25, int(s), -1) + 0.5
    bottom = _crossing(frac, 0.25, int(e), 1) + 0.5
    return (Y0 + top) / SCALE, (Y0 + bottom) / SCALE


def band_bottom(frame, x0_pt, x1_pt, y_from_pt=2, y_to_pt=199):
    """The bar's band bottom in points within columns x0..x1: the biggest upward luma step in the column medians
    (the band is darker than what is under it)."""
    X0, X1 = int(x0_pt * SCALE), int(x1_pt * SCALE)
    prof = np.median(frame[int(y_from_pt * SCALE):int(y_to_pt * SCALE), X0:X1].astype(np.float32), axis=1)
    d = np.diff(prof)
    i = int(np.argmax(d))
    # centre of the step: where the profile crosses the middle of the step's levels
    lo, hi = prof[max(i - 3, 0)], prof[min(i + 4, len(prof) - 1)]
    mid = (lo + hi) / 2
    j = _crossing(prof, mid, max(i - 3, 0), 1)
    return (int(y_from_pt * SCALE) + j + 0.5) / SCALE, float(hi - lo)


NAMES_BAND_REST, NAMES_BASELINE_REST = 40.53, 26.00  # the names row at rest (section 1 of the notes)


def names_row_offset(frame, caption_xs, band_x=(400, 540)):
    """How far the names row sits from its rest place in one frame, in points, negative above it, read two ways:
    (band, caption). band is the band's bottom edge (`band_bottom` over band_x, a strip of band with no caption and
    no menu bar item) less its resting 40.53, or None when no edge shows (under about 1.5pt of band on screen, or
    none). caption is the mean baseline of the captions centred at caption_xs (AX centres) less its resting 26.00,
    or None until every one of them shows with its baseline on screen."""
    bb, step = band_bottom(frame, band_x[0], band_x[1], 1, 49)
    band = bb - NAMES_BAND_REST if step >= 10 else None
    caps = [find_text(frame, x - 35, x + 35, 0, 40) for x in caption_xs]
    caps = [c for c in caps if c and c['contrast'] > 100 and 50 < c['width'] < 75]
    if len(caps) < len(caption_xs) or min(c['baseline'] for c in caps) <= 0.5:
        return band, None
    return band, float(np.mean([c['baseline'] for c in caps])) - NAMES_BASELINE_REST


# -- springs, for motions macOS plays from wherever the bar is --

def spring(tau, x0, w, z, v0=0.0):
    """A damped spring's distance from its target, from x0 at rest (velocity v0) at tau 0: natural frequency w
    (rad/s), damping ratio z."""
    tau = np.maximum(tau, 0)
    if abs(z - 1) < 1e-6:
        return (x0 + (v0 + w * x0) * tau) * np.exp(-w * tau)
    if z < 1:
        wd = w * np.sqrt(1 - z * z)
        return np.exp(-z * w * tau) * (x0 * np.cos(wd * tau) + (v0 + z * w * x0) / wd * np.sin(wd * tau))
    r1, r2 = -w * (z - np.sqrt(z * z - 1)), -w * (z + np.sqrt(z * z - 1))
    b = (v0 - r1 * x0) / (r2 - r1)
    return (x0 - b) * np.exp(r1 * tau) + b * np.exp(r2 * tau)


def fit_spring(tracks, dampings, delays=None):
    """One spring (w, z) and delay shared by fit_series-style tracks (t, v, ref, start, end), each released from
    rest at its own start, at its ref + the delay, towards its own end. Returns (rms, w, z, delay, worst, n)."""
    if delays is None:
        delays = np.arange(-0.03, 0.06, 0.002)
    best = None
    for z in dampings:
        for w in np.arange(8, 60, 0.25):
            for d in delays:
                r = np.concatenate([spring(np.asarray(tr['t']) - tr['ref'] - d, tr['start'] - tr['end'], w, z)
                                    - (np.asarray(tr['v']) - tr['end']) for tr in tracks])
                e = float(np.sqrt(np.mean(r * r)))
                if best is None or e < best[0]:
                    best = (e, w, z, d, float(np.max(np.abs(r))), len(r))
    return best
