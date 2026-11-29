"""The acceptance check for Spaceman's labels on macOS 27: frame by frame, every native "Desktop N" caption must lie
under a label, and no label may sit over no caption.

    cover.py <run-folder> [--from <uptime>] [--to <uptime>] [--phase <name>] [--worst <n>] [--tolerance <pt>]

Captions come from the native film. Each starts with the word "Desktop", drawn 14pt in the names row and 12pt under
the thumbnails. Both words are cut from the run's own resting frames, where AX says where to look, and the 12pt one
is resampled to the sizes the hovered caption at 16 grows through as it rides in with the grow (`RIDING_PT`). Every
frame of the bar's band is searched for them all by normalised cross-correlation: at 1px a point to find candidates,
then at the film's 2px a point to confirm them. A word cut off by the top of the screen, as the names row slides in
or out, is found by its lower part. Each confirmed word is measured with `mc27.find_text`, digits and all, as one ink
box; boxes that overlap are one caption, their union (the grow at 15 crossfades two captions sharing a left edge).

Labels come from the two films on the same refresh: the shown film is the native one with Spaceman's windows on it,
so where they differ, in luma or in colour, by more than the films' compression noise, a label is drawn. Each part
of that, split along the columns and rows where nothing differs, is a label's box (`label_boxes`). The colour planes
are half the size, so an edge seen only in colour, where a plate is as light as what it covers, is placed to 1pt.

A caption is covered when one label's box holds its ink box to within the tolerance on every side; otherwise it
shows, its offset being how far its ink sticks out of the label that touches it most ("bare": none touches it).
A label sits over nothing when it touches no caption, unless it touches the pointer, which can hide one.

Phases, from the log, the first that applies: `close` from AX's `bar closed` to 0.4s after it; `grow` from 0.1s
before AX switches from the names row to the thumbnails to 0.75s after; `open` from 0.3s before AX first reports the
bar to 0.5s after; `leave` for 0.75s after the pointer leaves the thumbnails' band; `hover` while it is on
the thumbnails' band; `rest` the rest of the time Mission Control is open; `closed` otherwise, where any label is
over nothing.

A phase passes when no failure lasts two frames or more. A failure of one frame is counted and listed but allowed:
the films show a layer of the native bar a refresh off in 10-25% of a fast motion's frames, and AX leads the film by
about 20ms, a frame, so no label can be held to the frame there (notes/macos27-bar.md). The tolerance in space is
1pt: ink edges are measured to 0.25pt, a label is drawn on the 0.5pt pixel grid, and ink 1pt out from a label's edge
is at most a half-lit column of an antialiased edge.
"""
import argparse
import bisect
import math

import numpy as np

import mc27

S = mc27.SCALE
NOISE = 30  # luma levels; on the same refresh the films differ by 15 at p99 and 45 at worst, in single pixels
COLOUR_NOISE = 24  # U or V levels; on the same refresh the films differ by 11-13 at p99 and 14 at worst
LABEL_MIN_PX = 30  # a label's box holds at least this many changed pixels; noise comes as single pixels
GAP_PT = 2  # unchanged columns or rows a label may have across it: a plate's colour can match the band in places
COARSE, FINE, CUT_FINE = 0.5, 0.65, 0.8  # correlation a word needs to be a candidate, to be confirmed, when cut off
CUT_PARTS = (0.6, 0.35)  # the lower parts of the resting words looked for where the top of the screen cuts them
RIDING_PT = (9.5, 10.25, 11, 11.5)  # the hovered caption at 16 rides in from about 9.5pt, growing to 12pt
SEARCH_PT = 160  # captions are looked for in the top 160pt: the thumbnails' band ends at 146.5
NAMES_LIMIT_PT, THUMBS_LIMIT_PT = 46, 150  # a caption's ink ends above these, below each band's bottom edge
DIGITS_PT = 26  # room after the word for the digits, short of the next caption (90pt on at the closest)
PAIR_S = 0.002  # a shown frame within 2ms of a native one is on the same refresh
PHASES = ('close', 'open', 'grow', 'leave', 'hover', 'rest', 'closed')
BAND_PT = 146.5  # the thumbnails' band's bottom edge: the pointer above it hovers them


def pool(img):
    """2x2 means: the film at 1px a point."""
    h, w = img.shape[0] // 2 * 2, img.shape[1] // 2 * 2
    return img[:h, :w].reshape(h // 2, 2, w // 2, 2).mean(axis=(1, 3))


def window_sums(img, th, tw):
    """Sums and sums of squares of img over every th x tw window, indexed by the window's top left."""
    def box(a):
        c = np.pad(a.cumsum(0).cumsum(1), ((1, 0), (1, 0)))
        return c[th:, tw:] - c[:-th, tw:] - c[th:, :-tw] + c[:-th, :-tw]
    return box(img), box(img * img)


def ncc(img, template):
    """Normalised cross-correlation of template at every placement in img (top left), directly: for small img."""
    th, tw = template.shape
    t = template - template.mean()
    t = t / np.linalg.norm(t)
    win = np.lib.stride_tricks.sliding_window_view(img, (th, tw))
    num = np.einsum('ijkl,kl->ij', win, t)
    s1, s2 = window_sums(img, th, tw)
    var = s2 - s1 * s1 / (th * tw)
    return np.where(var > 1e-6, num / np.sqrt(np.maximum(var, 1e-6)), 0.0)


class Word:
    """'Desktop' at one size, whole and in the lower parts `cuts` the top of the screen may leave of it: each part
    at 2px a point, at 1px a point for the coarse search, and how many rows of the word lie above it (0 for the whole
    word)."""

    def __init__(self, name, fine, cuts=()):
        self.name, self.fine = name, fine
        self.parts = []
        for part in (1.0,) + cuts:
            cut = int(round(fine.shape[0] * (1 - part)))
            self.parts.append((fine[cut:], pool(fine[cut:]), cut))


class Words:
    """Finds the words in a frame's band: the coarse search by FFT at 1px a point, each candidate confirmed by a
    direct correlation at 2px a point within a pixel or two of it."""

    def __init__(self, words, width_px):
        self.shape = (int(SEARCH_PT), width_px // 2)
        self.spectra = []
        for word in words:
            for fine, coarse, cut in word.parts:
                z = (coarse - coarse.mean()) / np.linalg.norm(coarse - coarse.mean())
                self.spectra.append((word, fine, coarse.shape, cut, np.fft.rfft2(z[::-1, ::-1], s=self.shape)))

    def find(self, frame):
        """(word, part, x, y, score) for each word found, the part (at 2px a point) at x, y px."""
        band = frame[:int(SEARCH_PT * S)].astype(np.float64)
        img = pool(band)
        spectrum = np.fft.rfft2(img, s=self.shape)
        h, w = img.shape
        found = []
        for word, part, (th, tw), cut, tspec in self.spectra:
            corr = np.fft.irfft2(spectrum * tspec, s=self.shape)[th - 1:h, tw - 1:w]
            s1, s2 = window_sums(img, th, tw)
            var = s2 - s1 * s1 / (th * tw)
            score = np.where(var > 20 * th * tw, corr / np.sqrt(np.maximum(var, 1e-6)), 0.0)
            if cut:
                score[(cut + 1) // 2:] = 0  # only where the top of the screen cuts the rest of the word off
            ys, xs = np.where(score > COARSE)
            for k in np.argsort(-score[ys, xs]):
                x, y = 2 * int(xs[k]), 2 * int(ys[k])
                if any(same_place(f, word, x, y + part.shape[0]) for f in found):
                    continue
                confirmed = self.confirm(band, part, cut, x, y)
                if confirmed:
                    found.append((word, part) + confirmed)
        return found

    @staticmethod
    def confirm(band, part, cut, x, y):
        """The part's best place within 3px of x, y px, and its score, if it scores enough to be the word."""
        th, tw = part.shape
        y0, x0 = max(y - 3, 0), max(x - 3, 0)
        area = band[y0:y + th + 3, x0:x + tw + 3]
        if area.shape[0] < th or area.shape[1] < tw:
            return None
        score = ncc(area, part)
        if cut:
            score = score[:max(cut - y0, 1)]
        dy, dx = np.unravel_index(int(np.argmax(score)), score.shape)
        best = float(score[dy, dx])
        return (x0 + int(dx), y0 + int(dy), best) if best >= (CUT_FINE if cut else FINE) else None


def same_place(found, word, x, bottom):
    """Whether a word found already is `word` with its left edge at x and its bottom at `bottom`, give or take its
    size: a part of the word found again, or the word found again a pixel or two off."""
    other, part, fx, fy, _ = found
    h, w = part.shape
    return other is word and abs(fx - x) < w and abs(fy + h - bottom) < h


def caption_boxes(frame, found, limit_pt):
    """Each found word measured with its digits as an ink box (left, top, right, bottom) in points, overlapping
    boxes merged, keeping those whose ink ends above limit_pt."""
    boxes = []
    for _, part, x, y, _ in found:
        th, tw = part.shape
        x0, y0 = x / S - 2, max(y / S - 2, 0)
        text = mc27.find_text(frame, x0, x0 + tw / S + DIGITS_PT, y0, (y + th) / S + 2)
        if text and text['bottom'] <= limit_pt:
            boxes.append([text['left'], text['top'], text['right'], text['bottom']])
    return merge(boxes)


def merge(boxes):
    """The boxes with any that overlap replaced by their union, until none do."""
    out = []
    for box in boxes:
        box = list(box)
        while other := next((o for o in out if overlap(o, box)), None):
            out.remove(other)
            box = [min(box[0], other[0]), min(box[1], other[1]), max(box[2], other[2]), max(box[3], other[3])]
        out.append(box)
    return sorted(out)


def overlap(a, b):
    return a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]


def label_boxes(native, shown, native_colour=None, shown_colour=None):
    """Where the shown film differs from the native one, as boxes in points. A pixel differs when its luma does by
    more than `NOISE`, or its colour (the films' U and V planes, at half size) by more than `COLOUR_NOISE`: a plate
    in a space's colour can be as light as the band. A changed pixel with fewer than two changed neighbours is
    noise. What's left is split into parts along unchanged columns and rows (`GAP_PT` bridged), each a label."""
    changed = np.abs(native.astype(np.int16) - shown.astype(np.int16)) > NOISE
    if native_colour is not None:
        colour = (np.abs(native_colour.astype(np.int16) - shown_colour.astype(np.int16)) > COLOUR_NOISE).any(axis=0)
        changed |= np.repeat(np.repeat(colour, 2, axis=0), 2, axis=1)[:changed.shape[0], :changed.shape[1]]
    changed &= neighbours(changed) >= 2
    if not changed.any():
        return []
    return [[x0 / S, y0 / S, x1 / S, y1 / S] for x0, y0, x1, y1 in parts(changed, int(GAP_PT * S))]


def neighbours(mask):
    """How many of each pixel's eight neighbours are set."""
    padded = np.pad(mask, 1).astype(np.uint8)
    h, w = mask.shape
    return sum(padded[1 + dy:1 + dy + h, 1 + dx:1 + dx + w] for dy in (-1, 0, 1) for dx in (-1, 0, 1)
               if dy or dx)


def parts(mask, gap):
    """The boxes (x0, y0, x1, y1) px of the mask's parts: split along its empty columns, then each part along its
    empty rows, and so on until neither splits any part, bridging gaps of up to `gap`. Parts with fewer than
    `LABEL_MIN_PX` pixels set are left out."""
    out, todo = [], [(0, 0, mask)]
    while todo:
        x, y, part = todo.pop()
        columns = runs(np.where(part.any(axis=0))[0], gap)
        rows = runs(np.where(part.any(axis=1))[0], gap)
        if len(columns) > 1:
            todo += [(x + a, y, part[:, a:b + 1]) for a, b in columns]
        elif len(rows) > 1:
            todo += [(x, y + a, part[a:b + 1]) for a, b in rows]
        elif part.sum() >= LABEL_MIN_PX:
            (left, right), (top, bottom) = columns[0], rows[0]
            out.append((x + left, y + top, x + right + 1, y + bottom + 1))
    return sorted(out)


def runs(indices, gap):
    """(first, last) of each run of sorted indices, bridging gaps of up to `gap`."""
    out, start = [], indices[0]
    for a, b in zip(indices, indices[1:]):
        if b - a > gap:
            out.append((start, a))
            start = b
    out.append((start, indices[-1]))
    return out


def stick_out(caption, label):
    """How far the caption's ink reaches past the label's box, in points; 0 when the label holds it."""
    return max(label[0] - caption[0], caption[2] - label[2], label[1] - caption[1], caption[3] - label[3], 0.0)


# -- the words, from the run's own resting frames --

def word_of(frame, text):
    """The word 'Desktop' of a measured caption, at 2px a point: its ink up to the widest gap between glyphs, the
    space before the digits, with 2px around it."""
    x0, x1 = int(text['left'] * S) - 2, int(math.ceil(text['right'] * S)) + 2
    y0, y1 = int(text['top'] * S) - 2, int(math.ceil(text['bottom'] * S)) + 2
    img = frame[y0:y1, x0:x1].astype(np.float64)
    cols = (img - np.median(img, axis=1, keepdims=True)).max(axis=0)
    ink = np.where(cols > cols.max() / 2)[0]
    space = int(np.argmax(np.diff(ink)))
    return img[:, :ink[space] + 3]


def settled(run, t, layout, since):
    """Whether AX held `layout` from `since` seconds before t to 0.05s after it: long enough before for the motion
    that brought it (the open's slide, 185ms at most; the grow's ride, 700ms) to have finished."""
    times = (t - since, t, t + 0.05)
    return all(b is not None and b.open and layout(b) for b in map(run.bar_at, times))


def names_word(run, film):
    for n, t in enumerate(run.frames['native']):
        if not settled(run, t, mc27.Bar.names_row, 0.3):
            continue
        pointer = run.pointer_at(t)
        clear = [b for b in run.bar_at(t).buttons if not pointer or abs(pointer[1] - b.cx) > 60 or pointer[2] > 60]
        texts = [mc27.find_text(film[n], b.cx - 45, b.cx + 45, 2, 38) for b in clear]
        texts = [x for x in texts if x and x['glyphs'] >= 8]
        if texts:
            return Word('names', word_of(film[n], min(texts, key=lambda x: x['background'])), CUT_PARTS)
    return None


def thumbnails_word(run, film):
    for n, t in enumerate(run.frames['native']):
        if not settled(run, t, mc27.Bar.thumbnails, 0.8):
            continue
        f = film[n]
        box = mc27.pointer_box(run, t)
        for left, right in mc27.find_thumbnails(f, mask_boxes=[box] if box else ()):
            rows = mc27.thumbnail_rows(f, left, right)
            if not rows or rows[1] > 135:
                continue
            text = mc27.find_text(f, left, right, rows[1] + 1, 143)
            if text and text['glyphs'] >= 8 and 50 < text['width'] < 66 and 7.9 < text['cap_height'] < 9:
                return Word('thumbnails', word_of(f, text), CUT_PARTS)
    return None


def scaled(word, factor, name, cuts=()):
    """The word resampled by factor."""
    h, w = word.fine.shape
    ys, xs = np.linspace(0, h - 1, round(h * factor)), np.linspace(0, w - 1, round(w * factor))
    rows = np.array([np.interp(xs, np.arange(w), r) for r in word.fine])
    return Word(name, np.array([np.interp(ys, np.arange(h), c) for c in rows.T]).T, cuts)


def words(run, film):
    names, thumbnails = names_word(run, film), thumbnails_word(run, film)
    notes = []
    if names is None and thumbnails is None:
        raise SystemExit(f'{run.name}: no resting caption to learn "Desktop" from')
    if names is None:
        names = scaled(thumbnails, 14 / 12, 'names', CUT_PARTS)
        notes.append('the 14pt word scaled from the 12pt one')
    if thumbnails is None:
        thumbnails = scaled(names, 12 / 14, 'thumbnails', CUT_PARTS)
        notes.append('the 12pt word scaled from the 14pt one')
    riding = [scaled(thumbnails, size / 12, f'{size:g}pt') for size in RIDING_PT]
    return [names, thumbnails] + riding, notes


# -- phases --

class Phases:
    def __init__(self, run):
        self.run = run
        self.spans = {name: [] for name in PHASES}
        opened = None
        for before, bar in zip([None] + run.bars, run.bars):
            if bar.open and opened is None:
                opened = bar.t
                self.spans['open'].append((bar.t - 0.3, bar.t + 0.5))
            elif not bar.open and opened is not None:
                opened = None
                self.spans['close'].append((bar.t, bar.t + 0.4))
            if before and before.open and bar.open and before.names_row() and bar.thumbnails():
                self.spans['grow'].append((bar.t - 0.1, bar.t + 0.75))
        on = False
        for t, x, y in run.pointer:
            bar = run.bar_at(t)
            thumbnails = bool(bar and bar.open and bar.thumbnails())
            if on and thumbnails and y > BAND_PT:
                self.spans['leave'].append((t, t + 0.75))
            on = thumbnails and y <= BAND_PT
        for spans in self.spans.values():
            spans.sort()

    def at(self, t):
        for name in ('close', 'grow', 'open', 'leave'):
            spans = self.spans[name]
            i = bisect.bisect_right(spans, (t, math.inf)) - 1
            if any(a <= t <= b for a, b in spans[max(i - 2, 0):i + 1]):
                return name
        bar = self.run.bar_at(t)
        if not bar or not bar.open:
            return 'closed'
        p = self.run.pointer_at(t)
        return 'hover' if bar.thumbnails() and p and p[2] <= BAND_PT else 'rest'

    def limit(self, t, phase):
        """How low a caption's ink may reach at t: the band's bottom in the layout AX last reported."""
        if phase == 'grow':
            return THUMBS_LIMIT_PT
        i = bisect.bisect_right(self.run.bar_times, t) - 1
        while i >= 0 and not self.run.bars[i].open:
            i -= 1
        return NAMES_LIMIT_PT if i >= 0 and self.run.bars[i].names_row() else THUMBS_LIMIT_PT


# -- the check --

class Frame:
    __slots__ = ('n', 't', 'phase', 'captions', 'labels', 'shows', 'nothing')

    def __init__(self, n, t, phase, captions, labels, shows, nothing):
        self.n, self.t, self.phase = n, t, phase
        self.captions, self.labels, self.shows, self.nothing = captions, labels, shows, nothing

    @property
    def failed(self):
        return bool(self.shows or self.nothing)

    @property
    def worst(self):
        return max((s for _, s in self.shows), default=0.0)


def check(run, words_found, start, end, only, tolerance):
    native, shown = run.film('native'), run.film('shown')
    native_colour, shown_colour = run.chroma('native'), run.chroma('shown')
    finder = Words(words_found, native.shape[2])
    phases = Phases(run)
    shown_times = run.frames['shown']
    frames, unpaired = [], 0
    for n, t in enumerate(run.frames['native']):
        if not start <= t <= end:
            continue
        phase = phases.at(t)
        if only and phase != only:
            continue
        j = min((k for k in (bisect.bisect_left(shown_times, t) - 1, bisect.bisect_left(shown_times, t))
                 if 0 <= k < len(shown_times)), key=lambda k: abs(shown_times[k] - t))
        if abs(shown_times[j] - t) > PAIR_S:
            unpaired += 1
            continue
        f = native[n]
        captions = [] if phase == 'closed' else caption_boxes(f, finder.find(f), phases.limit(t, phase))
        labels = label_boxes(f, shown[j], native_colour[n], shown_colour[j])
        pointer = mc27.pointer_box(run, t)
        pointer = pointer and [v / S for v in (pointer[0], pointer[2], pointer[1], pointer[3])]
        frames.append(Frame(n, t, phase, captions, labels, *judge(captions, labels, pointer, tolerance)))
    return frames, unpaired


def judge(captions, labels, pointer, tolerance):
    """The captions that show, each with how far it sticks out of the label touching it most (inf: none does), and
    the labels over nothing: touching no caption, nor the pointer, which can hide one. Boxes in points."""
    shows = []
    for c in captions:
        out = min((stick_out(c, label) for label in labels if overlap(c, label)), default=math.inf)
        if out > tolerance:
            shows.append((c, out))
    nothing = [label for label in labels
               if not any(overlap(label, c) for c in captions) and not (pointer and overlap(label, pointer))]
    return shows, nothing


def stretches(frames):
    """Runs of failing frames, each the next frame of the film and in the same phase, as lists."""
    out, current = [], []
    for frame in frames:
        if frame.failed and current and frame.n == current[-1].n + 1 and frame.phase == current[-1].phase:
            current.append(frame)
        elif frame.failed:
            current = [frame]
            out.append(current)
        else:
            current = []
    return out


def describe(frame):
    """What failed in a frame: the bare captions as one span, the two that show furthest, the labels over nothing."""
    bare = [c for c, out in frame.shows if out == math.inf]
    out = sorted(((c, o) for c, o in frame.shows if o != math.inf), key=lambda co: -co[1])
    parts = [f'{len(bare)} bare caption{"s" * (len(bare) != 1)} in {span(bare)}'] if bare else []
    parts += [f'caption {span([c])} shows {o:.1f}pt' for c, o in out[:2]]
    parts += [f'{len(out) - 2} more showing'] if len(out) > 2 else []
    parts += [f'label {span([b])} over nothing' for b in frame.nothing[:2]]
    parts += [f'{len(frame.nothing) - 2} more labels over nothing'] if len(frame.nothing) > 2 else []
    return '; '.join(parts)


def span(boxes):
    return (f'x {min(b[0] for b in boxes):.1f}-{max(b[2] for b in boxes):.1f} '
            f'y {min(b[1] for b in boxes):.1f}-{max(b[3] for b in boxes):.1f}')


def report(run, frames, unpaired, notes, tolerance, worst):
    print(f'# {run.name}: cover check\n')
    print(f'{len(frames)} native frames checked, {unpaired} left out with no shown frame within '
          f'{PAIR_S * 1000:.0f}ms; labels drawn in {sum(1 for f in frames if f.labels)} of them'
          + (f'; {", ".join(notes)}' if notes else ''))
    print(f'tolerance {tolerance:g}pt; a failure of one frame is allowed, of two or more frames fails the phase\n')
    print('phase  | frames | with captions | captions | caption shows | bare | label over nothing | '
          'one-frame | 2+ frames (longest) | worst shows | result')
    print('-------|--------|---------------|----------|---------------|------|--------------------|'
          '-----------|---------------------|-------------|-------')
    failures = stretches(frames)
    verdicts = [phase_row(phase, [f for f in frames if f.phase == phase],
                          [s for s in failures if s[0].phase == phase]) for phase in PHASES]
    offsets(frames)
    failing = sorted((f for f in frames if f.failed), key=lambda f: (-len(f.shows) - len(f.nothing), -f.worst))
    if failing:
        print('\nworst frames (most captions showing or labels over nothing, then furthest out):')
        for f in failing[:worst]:
            print(f'  native frame {f.n} at {f.t:.3f} ({f.phase}): {describe(f)}')
    longest = max(failures, key=len, default=None)
    if longest:
        print(f'\nlongest failure: {len(longest)} frames ({longest[0].phase}), native frames {longest[0].n}-'
              f'{longest[-1].n}, {longest[0].t:.3f}-{longest[-1].t:.3f}')
    print(f'\n{run.name}: {"FAIL" if "FAIL" in verdicts else "PASS"}')


def phase_row(phase, mine, failures):
    """Prints a phase's line of the table; its verdict, or None with no frames in it."""
    if not mine:
        return None
    long = [s for s in failures if len(s) >= 2]
    bare = sum(1 for f in mine if any(out == math.inf for _, out in f.shows))
    finite = [out for f in mine for _, out in f.shows if out != math.inf]
    worst_out = 'bare' if bare else (f'{max(finite):.1f}pt' if finite else '-')
    verdict = 'FAIL' if long else 'pass'
    print(f'{phase:6s} | {len(mine):6d} | {sum(1 for f in mine if f.captions):13d} | '
          f'{sum(len(f.captions) for f in mine):8d} | {sum(1 for f in mine if f.shows):13d} | {bare:4d} | '
          f'{sum(1 for f in mine if f.nothing):18d} | {len(failures) - len(long):9d} | '
          f'{len(long):9d} ({max((len(s) for s in long), default=0):3d}) | {worst_out:>11s} | {verdict}')
    return verdict


def offsets(frames):
    """Each phase's label against the caption it touches: the centres' offset, median and worst."""
    lines = []
    for phase in PHASES:
        dx, dy = [], []
        for f in frames:
            if f.phase != phase:
                continue
            for c in f.captions:
                for label in f.labels:
                    if overlap(c, label):
                        dx.append((label[0] + label[2] - c[0] - c[2]) / 2)
                        dy.append((label[1] + label[3] - c[1] - c[3]) / 2)
        if dx:
            far = int(np.argmax(np.hypot(dx, dy)))
            lines.append(f'  {phase}: {len(dx)} pairs, centre offset median x {np.median(dx):+.1f} y '
                         f'{np.median(dy):+.1f}, worst x {dx[far]:+.1f} y {dy[far]:+.1f}')
    print('\nlabel centre minus caption centre, in points, where they touch:')
    print('\n'.join(lines) if lines else '  no label touches a caption in any frame')


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('run')
    parser.add_argument('--from', dest='start', type=float, default=-math.inf)
    parser.add_argument('--to', dest='end', type=float, default=math.inf)
    parser.add_argument('--phase', choices=PHASES)
    parser.add_argument('--worst', type=int, default=10)
    parser.add_argument('--tolerance', type=float, default=1.0)
    args = parser.parse_args()
    run = mc27.Run(args.run)
    found, notes = words(run, run.film('native'))
    frames, unpaired = check(run, found, args.start, args.end, args.phase, args.tolerance)
    report(run, frames, unpaired, notes, args.tolerance, args.worst)


if __name__ == '__main__':
    main()
