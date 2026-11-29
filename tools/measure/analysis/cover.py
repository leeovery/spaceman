"""The acceptance check for Spaceman's labels on macOS 27: at every refresh, each native "Desktop N" caption must be
hidden by a label, and no label may sit over nothing.

    cover.py <run-folder> [--from <uptime>] [--to <uptime>] [--phase <name>] [--worst <n>] [--tolerance <pt>]
    cover.py <run-folder> --noise       how much of a showing caption's ink the films' noise takes, at rest

Captions come from the native film. Each starts with the word "Desktop", drawn 14pt in the names row and 12pt under
the thumbnails. Both words are cut from the run's own resting frames, where AX says where to look, and the 12pt one
is resampled to the sizes the hovered caption at 16 grows through as it rides in with the grow (`RIDING_PT`). Every
frame of the bar's band is searched for them all by normalised cross-correlation: at 1px a point to find candidates,
then at the film's 2px a point to confirm them. A word cut off by the top of the screen, as the names row slides in
or out, is found by its lower part. Each confirmed word is measured with `mc27.find_text`, digits and all, as one ink
box, or kept as the word's own match box where that finds no text; boxes that overlap are one caption, their union
(the grow at 15 crossfades two captions sharing a left edge).

Labels come from labels.mov, Spaceman's label windows alone on magenta: each part of what isn't magenta, split along
the columns and rows where nothing is drawn, is a label, and Spaceman's ink in it is what stands out from its row, in
luma a pixel in from the part's edge, or in colour (the name) 3px in. The colour planes are 4:2:0, a sample to each
2x2 pixels, so the column a part's edge cuts through carries magenta into the plate's colour, and the encoder smears
a sample further: counted as ink, that would stretch the ink to the plate's edges, and a plate far too wide would
pass. film27 films labels.mov without the cursor, and logs `labels cursor: off`; in a run that doesn't, the cursor's
box is left out of labels.mov. Magenta is a colour a user can give a space: such a plate would vanish from
labels.mov, and its caption fail as bare, never pass. A run filmed before labels.mov falls back, with a warning, to
where the shown film differs from the native one by more than the films' noise, in luma or in colour, and knows
nothing of Spaceman's ink. A box is at least 2pt each way; where it was seen only in the colour planes, which are
half size and bleed, its edges are put at half the colour difference's peak.


A caption is hidden when the shown frame keeps none of its ink further inside it than the tolerance, but for
`KEPT_NOISE_PX`, and its word is no longer found where it was. Its ink is the native frame's pixels at half its peak
contrast or more; one is kept where the shown frame holds it to within `NOISE` and it still stands out there from its
row by more than `NOISE`, unless Spaceman drew ink there or the cursor is over it. The word is looked for again in
the shown frame with Spaceman's ink taken out, which finds a caption dimmed rather than hidden. So a label must hide
the caption, not just lie over it: a half-transparent plate shows. On the resting names rows of r1, r2 and e2
(`--noise`), a caption with no label keeps all its inner ink, 438px at the fewest, and one with its box erased as the
app's plate erases it keeps none: `KEPT_NOISE_PX`, 4px, a point's square, sits between with room for a real plate's
noise.

Labels pair one to one: each caption's cover is the label overlapping it most. A label that is no caption's cover is
over nothing, and one that is the cover of more than one fails too. These, and whether captions show, are the
check's own; size and place only catch the grossly wrong. A label is too big if it reaches further past its caption
and its own ink than a plate's padding (`PAD_PT`) and the tolerance. It is off its place (`offset`) if its centre
across is further than the tolerance from the centre of the caption's ink, or from anywhere between the centres of
the captions merged in it (a crossfade's label may follow either), or its centre down further than `VERTICAL_PT`
from the ink's, whatever the plate's style. Where the cursor touches the caption in the native film, its ink pulls
the caption's centre, so the place across isn't judged. Without labels.mov only the place across is judged: the
films' difference shows where a label changed the bar, not its plate. The pointer masks the pixels under it; it
never excuses a label.

A trap for D1, the native look on 27: the place is judged by centres because the app draws plates of more than one
style, each with its own edges. 26.7's native pill reaches 17pt above the caption's baseline and 7pt below, 27's 18
and 6; the spaces' colours box is 20pt tall, centred 53pt below the AX button's centre. A check of where one style
puts its edges belongs to D1, and must clip the top it expects at the app's plate ceiling (the picture's bottom and
the ring), as the screen's top clips it at y 0.

Time: the refreshes are the films' frames, all together; at each, each film shows its latest frame at or before it.
A refresh a film has no frame for yet, dropped one at, or comes after a film stopped, can't be judged, and carries
on a failure it falls in; nor can one where, as the bar moves (in the moving phases, or wherever AX's frames
changed), the films disagree on what is new (`one film`): native without shown or shown without native, or
labels.mov without shown. Each sees the bar move, so one of them is a refresh stale there. Shown new with labels.mov
still is normal: the bar moved, the labels didn't. But as the bar moves, a refresh where any film isn't new has its
labels' place left unjudged (`place unjudged`): a film a refresh stale there puts a label off a caption that moved,
or a caption off a label that did; whether its captions show is judged still. A refresh with fewer captions than AX
implies (`short`) is judged as far as it goes, and counts as unjudged.

Failing refreshes make runs over time, whatever the phase; a refresh unjudged or short carries a run on. The verdict
is per span: each open, close, grow and leave, and each unbroken stretch of rest, hover and closed, with each run
charged to every span it touches. A span fails if a run lasts longer than one refresh at the display's logged rate
(60 Hz in runs that don't log one), or two failing refreshes fall within any three. A span with nothing judged, or
with more than `UNJUDGED_MAX` of its refreshes unjudged, is not judged. A phase fails if any of its spans fails, and
is otherwise not judged if any of them is; a run passes only if every phase it has passes, and a check of part of a
run (`--phase`, `--from`, `--to`) says so: `PASS (partial: ...)`. The tolerance in space is 1pt: ink edges are
measured to 0.25pt, a label is drawn on the 0.5pt pixel grid, and ink 1pt out from a label's edge is at most a
half-lit column of an antialiased edge.

Phases, from the log, the first that applies: `close` from AX's `bar closed` to 0.4s after it; `grow` from 0.1s
before AX switches from the names row to the thumbnails to 0.75s after; `open` from 0.3s before AX first reports the
bar to 0.5s after; `leave` for 0.75s after the pointer leaves the thumbnails' band; `hover` while it is on
the thumbnails' band; `rest` the rest of the time Mission Control is open; `closed` otherwise, where any label is
over nothing.

Not checked, so not passed either:
- The hovered caption riding in at 16, for its first frames: small and drawn twice, it isn't found until about +91ms
  after AX switches to the thumbnails, where by eye it shows from +74ms (e2, entry 300).
- A word cut off by the top of the screen to less than the lowest 35% of it.
- A caption the cursor hides from the search.
Each phase's `short` column counts the refreshes with fewer captions than AX implies (one per button in the names
row, and at 15 desktops one per thumbnail too, whose caption fits on the display), which these and anything else
missed show up in. The check needs films at least `THUMBS_LIMIT_PT` tall, and refuses shorter ones.
"""
import argparse
import bisect
import collections
import math
import sys

import numpy as np

import mc27

S = mc27.SCALE
NOISE = 30  # luma levels; on the same refresh the films differ by 15 at p99 and 45 at worst, in single pixels
COLOUR_NOISE = 24  # U or V levels; on the same refresh the films differ by 11-13 at p99 and 14 at worst
LABEL_MIN_PX = 30  # a label's part holds at least this many changed pixels; noise comes as single pixels
LABEL_MIN_PT = 2  # and is at least this big each way: a seam of the films' noise or the colour planes' bleed isn't
GAP_PT = 2  # unchanged columns or rows a label may have across it: a plate's colour can match the band in places
COARSE, FINE, CUT_FINE = 0.5, 0.65, 0.8  # correlation a word needs to be a candidate, to be confirmed, when cut off
CUT_PARTS = (0.6, 0.35)  # the lower parts of the resting words looked for where the top of the screen cuts them
RIDING_PT = (9.5, 10.25, 11, 11.5)  # the hovered caption at 16 rides in from about 9.5pt, growing to 12pt
SEARCH_PT = 160  # captions are looked for in the top 160pt: the thumbnails' band ends at 146.5
NAMES_LIMIT_PT, THUMBS_LIMIT_PT = 46, 150  # a caption's ink ends above these, below each band's bottom edge
DIGITS_PT = 26  # room after the word for the digits, short of the next caption (90pt on at the closest)
# How far a plate may reach past the ink it covers, across and down. The app's 26.7 plate is a native pill's: 11.5pt
# of padding either side of the wider of the caption and the name, 2px more, and rounded up a pixel; 17pt above the
# baseline and 7 below it, 2px more, over ink from the 8.5pt-high capitals' top to 3pt below the baseline.
PAD_PT = (13.0, 9.5)
VERTICAL_PT = 3  # how far a label's centre down may sit from its caption's ink's, whatever the plate's style
CAPTION_HALF_PT = 33  # half the widest caption, a names-row "Desktop 1N" at 64.5pt: AX implies one if it fits
KEPT_NOISE_PX = 4  # inner ink pixels a hidden caption may keep by noise: see the docstring
UNJUDGED_MAX = 0.2  # a phase with more of its refreshes unjudged than this is not judged, pass or no
DEFAULT_HZ = 60  # the display's refresh rate when the run doesn't log it: r1, r2 and e2's films come at 16.7ms
PHASES = ('close', 'open', 'grow', 'leave', 'hover', 'rest', 'closed')
MOVING = ('close', 'open', 'grow', 'leave')  # the phases the bar moves in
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

    def __init__(self, words, width_px, height_px):
        self.rows = min(int(SEARCH_PT * S), height_px)
        self.shape = (self.rows // 2, width_px // 2)
        self.spectra = []
        for word in words:
            for fine, coarse, cut in word.parts:
                z = (coarse - coarse.mean()) / np.linalg.norm(coarse - coarse.mean())
                self.spectra.append((word, fine, coarse.shape, cut, np.fft.rfft2(z[::-1, ::-1], s=self.shape)))

    def find(self, frame):
        """(word, part, cut, x, y, score) for each word found, the part (at 2px a point) at x, y px."""
        band = frame[:self.rows].astype(np.float64)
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
                    found.append((word, part, cut) + confirmed)
        return found

    @staticmethod
    def confirm(frame, part, cut, x, y):
        """The part's best place within 3px of x, y px, and its score, if it scores enough to be the word."""
        th, tw = part.shape
        y0, x0 = max(y - 3, 0), max(x - 3, 0)
        return Words.best(frame[y0:y + th + 3, x0:x + tw + 3], part, cut, x0, y0)

    @staticmethod
    def best(area, part, cut, x0, y0):
        """The part's best place in area, whose top left is at x0, y0 px, and its score, if it scores enough to be
        the word."""
        th, tw = part.shape
        if area.shape[0] < th or area.shape[1] < tw:
            return None
        score = ncc(area.astype(np.float64), part)
        if cut:
            score = score[:max(cut - y0, 1)]
        dy, dx = np.unravel_index(int(np.argmax(score)), score.shape)
        best = float(score[dy, dx])
        return (x0 + int(dx), y0 + int(dy), best) if best >= (CUT_FINE if cut else FINE) else None


def same_place(found, word, x, bottom):
    """Whether a word found already is `word` with its left edge at x and its bottom at `bottom`, give or take its
    size: a part of the word found again, or the word found again a pixel or two off."""
    other, part, _, fx, fy, _ = found
    h, w = part.shape
    return other is word and abs(fx - x) < w and abs(fy + h - bottom) < h


class Caption:
    """A caption's ink box (left, top, right, bottom) in points; the words matched in it, each (part, cut, x, y)
    with x, y the part's top left in px; and the ink boxes of the captions merged in it, its own alone if none
    were."""
    __slots__ = ('box', 'matches', 'parts')

    def __init__(self, box, matches=(), parts=None):
        self.box, self.matches = list(box), list(matches)
        self.parts = [list(p) for p in parts] if parts else [list(box)]

    def __repr__(self):
        return f'Caption({[round(v, 2) for v in self.box]})'


def captions(frame, found, limit_pt):
    """Each found word measured with its digits as an ink box, or its match box where no text is measured there;
    overlapping captions merged, keeping those whose ink ends above limit_pt."""
    out = []
    for _, part, cut, x, y, _ in found:
        th, tw = part.shape
        x0, y0 = x / S - 2, max(y / S - 2, 0)
        text = mc27.find_text(frame, x0, x0 + tw / S + DIGITS_PT, y0, (y + th) / S + 2)
        box = ([text['left'], text['top'], text['right'], text['bottom']] if text
               else [x / S, y / S, (x + tw) / S, (y + th) / S])
        if box[3] <= limit_pt:
            out.append(Caption(box, [(part, cut, x, y)]))
    return merge(out)


def merge(items):
    """The captions with any that overlap replaced by one, their union, until none do, keeping their parts."""
    out = []
    for item in items:
        item = Caption(item.box, item.matches, item.parts)
        while other := next((o for o in out if overlap(o.box, item.box)), None):
            out.remove(other)
            item = Caption(union([item.box, other.box]), item.matches + other.matches, item.parts + other.parts)
        out.append(item)
    return sorted(out, key=lambda c: c.box)


def overlap(a, b):
    return a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]


def overlap_area(a, b):
    return max(min(a[2], b[2]) - max(a[0], b[0]), 0) * max(min(a[3], b[3]) - max(a[1], b[1]), 0)


def px(box, shape, margin=0):
    """A box in points as (x0, y0, x1, y1) px slices, `margin` px bigger each way, clipped to a frame's shape."""
    x0, y0 = max(int(box[0] * S) - margin, 0), max(int(box[1] * S) - margin, 0)
    x1 = min(int(math.ceil(box[2] * S)) + margin, shape[1])
    y1 = min(int(math.ceil(box[3] * S)) + margin, shape[0])
    return x0, y0, x1, y1


# -- labels --

class Label:
    """A label's box (left, top, right, bottom) in points, and the box of Spaceman's ink in it, or None."""
    __slots__ = ('box', 'ink')

    def __init__(self, box, ink=None):
        self.box, self.ink = list(box), ink

    def __repr__(self):
        return f'Label({[round(v, 2) for v in self.box]})'


def drawn_labels(luma, colour, cursor=None):
    """Spaceman's labels in a labels.mov frame, and its ink as a px mask: what isn't the frame's ground (its
    median, the magenta film27 asks for), in luma by more than `NOISE` or colour by more than `COLOUR_NOISE`, in
    parts; and within each part, what stands out from its row by as much, in luma a pixel in from the part's edge (an
    antialiased edge stands out from the plate too), or in colour 3px in (a name in one colour on a plate in another
    can match it in luma; the 4:2:0 sample the edge cuts through, and the encoder's smear a sample on, stand out
    too). The `cursor` box (points), if given, is left out."""
    y = luma.astype(np.int16)
    uv = np.stack([upsample(plane, luma.shape) for plane in colour]).astype(np.int16)
    luma_diff = np.abs(y - int(np.median(y)))
    colour_diff = np.abs(colour.astype(np.int16)
                         - np.median(colour, axis=(1, 2)).astype(np.int16)[:, None, None]).max(axis=0)
    labels, ink = [], np.zeros(luma.shape, bool)
    drawn = changed(luma_diff, colour_diff)
    if cursor is not None:
        cx0, cy0, cx1, cy1 = px(cursor, luma.shape)
        drawn[cy0:cy1, cx0:cx1] = False
    for x0, y0, x1, y1 in boxes(drawn, luma_diff, colour_diff):
        mask = drawn[y0:y1, x0:x1]
        inner = erode(mask)
        deep = erode(erode(inner))
        mine = (stands_out(y[y0:y1, x0:x1], mask) > NOISE) & inner
        for plane in uv[:, y0:y1, x0:x1]:
            mine |= (stands_out(plane, mask) > COLOUR_NOISE) & deep
        ink[y0:y1, x0:x1] |= mine
        labels.append(Label([x0 / S, y0 / S, x1 / S, y1 / S], extent(mine, x0, y0)))
    return labels, ink


def stands_out(region, mask):
    """How far each pixel of the region is from the median of its row's masked pixels."""
    rows = np.ma.median(np.ma.masked_array(region, ~mask), axis=1).filled(0)[:, None]
    return np.abs(region - rows)


def label_boxes(native, shown, native_colour=None, shown_colour=None):
    """For runs without labels.mov: where the shown film differs from the native one, as boxes in points. A pixel
    differs when its luma does by more than `NOISE`, or its colour (the films' U and V planes, at half size) by more
    than `COLOUR_NOISE`: a plate in a space's colour can be as light as the band."""
    luma_diff = np.abs(native.astype(np.int16) - shown.astype(np.int16))
    colour_diff = None
    if native_colour is not None:
        colour_diff = np.abs(native_colour.astype(np.int16) - shown_colour.astype(np.int16)).max(axis=0)
    return [[x0 / S, y0 / S, x1 / S, y1 / S]
            for x0, y0, x1, y1 in boxes(changed(luma_diff, colour_diff), luma_diff, colour_diff)]


def changed(luma_diff, colour_diff):
    """Where luma or colour differ by more than their noise, a pixel with fewer than two such neighbours left out."""
    mask = luma_diff > NOISE
    if colour_diff is not None:
        mask |= upsample(colour_diff > COLOUR_NOISE, mask.shape)
    return mask & (neighbours(mask) >= 2)


def upsample(half, shape):
    return np.repeat(np.repeat(half, 2, axis=0), 2, axis=1)[:shape[0], :shape[1]]


def boxes(mask, luma_diff, colour_diff):
    """The mask's parts (`parts`) at least `LABEL_MIN_PT` each way, as (x0, y0, x1, y1) px, each edge seen only in
    colour put where the colour difference crosses half its peak."""
    out = []
    for box in parts(mask, int(GAP_PT * S)):
        x0, y0, x1, y1 = box if colour_diff is None else colour_edges(box, luma_diff, colour_diff)
        if min(x1 - x0, y1 - y0) >= LABEL_MIN_PT * S:
            out.append((x0, y0, x1, y1))
    return out


def colour_edges(box, luma_diff, colour_diff):
    """A part's box with each edge where luma doesn't move, within a colour pixel of it, moved in to where the colour
    difference's profile across it crosses half its peak: the colour planes are half size and their edges bleed a
    colour pixel out."""
    x0, y0, x1, y1 = box
    luma = luma_diff[y0:y1, x0:x1] > NOISE
    half = colour_diff[y0 // 2:(y1 + 1) // 2, x0 // 2:(x1 + 1) // 2]
    colour = upsample(half, (2 * half.shape[0], 2 * half.shape[1]))
    colour = colour[y0 % 2:y0 % 2 + y1 - y0, x0 % 2:x0 % 2 + x1 - x0].astype(np.float64)
    edges = list(box)
    for axis, (lo, hi) in ((0, (0, 2)), (1, (1, 3))):
        moving = np.where(luma.any(axis=axis))[0]
        profile = colour.max(axis=axis)
        strong = np.where(profile >= profile.max() / 2)[0]
        size = box[hi] - box[lo]
        if len(moving) and moving[0] <= 2:
            edges[lo] = box[lo] + int(moving[0])
        elif len(strong):
            edges[lo] = box[lo] + int(strong[0])
        if len(moving) and moving[-1] >= size - 3:
            edges[hi] = box[lo] + int(moving[-1]) + 1
        elif len(strong):
            edges[hi] = box[lo] + int(strong[-1]) + 1
    return tuple(edges)


def erode(mask):
    """The mask less every pixel with an unset neighbour."""
    return mask & (neighbours(mask) == 8)


def extent(mask, x0, y0):
    """The box in points of a px mask's set pixels, the mask's top left at x0, y0 px; None if none is set."""
    if not mask.any():
        return None
    cols, rows = np.where(mask.any(axis=0))[0], np.where(mask.any(axis=1))[0]
    return [(x0 + cols[0]) / S, (y0 + rows[0]) / S, (x0 + cols[-1] + 1) / S, (y0 + rows[-1] + 1) / S]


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
    if not mask.any():
        return []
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


# -- hidden or not --

def kept_ink(native, shown, caption, ink=None, cursor=None, tolerance=1.0):
    """The caption's ink deeper inside its box than `tolerance`, as a px mask, and the part of it the shown frame
    keeps: in the native frame, the pixels standing out from their row by half the caption's peak contrast or more,
    less those under Spaceman's `ink` mask or the `cursor` box (points); kept where the shown frame holds them to
    within `NOISE` and they still stand out there from their row by more than `NOISE`. Ink within the tolerance of
    the box's edge is left out: a label that close to the edge may leave it."""
    x0, y0, x1, y1 = px(caption.box, native.shape)
    nat = native[y0:y1, x0:x1].astype(np.float64)
    sh = shown[y0:y1, x0:x1].astype(np.float64)
    contrast = nat - np.median(nat, axis=1, keepdims=True)
    strong = contrast >= np.percentile(contrast, 99.7) / 2
    edge = int(round(tolerance * S))
    inner = np.zeros_like(strong)
    inner[edge:strong.shape[0] - edge, edge:strong.shape[1] - edge] = True
    strong &= inner
    if ink is not None:
        strong &= ~ink[y0:y1, x0:x1]
    if cursor is not None:
        cx0, cy0, cx1, cy1 = px(cursor, native.shape)
        strong[max(cy0 - y0, 0):max(cy1 - y0, 0), max(cx0 - x0, 0):max(cx1 - x0, 0)] = False
    stands = sh - np.median(sh, axis=1, keepdims=True) > NOISE
    return strong, strong & (np.abs(sh - nat) <= NOISE) & stands


def erased(frame, box):
    """The frame with the box (points) filled row by row with the band beside its left edge, as the app's plate
    erases a caption's text."""
    out = frame.copy()
    x0, y0, x1, y1 = px(box, frame.shape)
    rows = np.median(frame[y0:y1, max(x0 - 10, 0):max(x0, 1)].astype(np.float64), axis=1, keepdims=True)
    out[y0:y1, x0:x1] = np.repeat(rows, x1 - x0, axis=1).astype(frame.dtype)
    return out


def found_again(shown, caption, ink=None):
    """Whether any of the caption's words is still found in the shown frame where it was matched, with Spaceman's
    ink there replaced by its row's other pixels."""
    for part, cut, x, y in caption.matches:
        th, tw = part.shape
        y0, x0 = max(y - 3, 0), max(x - 3, 0)
        area = shown[y0:y + th + 3, x0:x + tw + 3].astype(np.float64)
        if ink is not None:
            area = erase(area, ink[y0:y + th + 3, x0:x + tw + 3])
        if Words.best(area, part, cut, x0, y0):
            return True
    return False


def erase(area, mask):
    """The area with its masked pixels set to the median of their row's unmasked ones (the area's, for a row with
    none)."""
    if not mask.any():
        return area
    out = area.copy()
    fill = np.median(area[~mask]) if (~mask).any() else float(np.median(area))
    for r in np.where(mask.any(axis=1))[0]:
        rest = area[r][~mask[r]]
        out[r][mask[r]] = np.median(rest) if len(rest) else fill
    return out


def hidden(native, shown, caption, ink=None, cursor=None, tolerance=1.0):
    """Whether the shown frame hides the caption: no more of its inner ink kept than `KEPT_NOISE_PX`, nor its word
    found."""
    _, kept = kept_ink(native, shown, caption, ink, cursor, tolerance)
    return kept.sum() <= KEPT_NOISE_PX and not found_again(shown, caption, ink)


def stick_out(caption, label):
    """How far the caption's ink reaches past the label's box, in points; 0 when the label holds it."""
    return max(label[0] - caption[0], caption[2] - label[2], label[1] - caption[1], caption[3] - label[3], 0.0)


def reach(label, held):
    """How far the label reaches past `held`, a box in points, across and down: its furthest side each way."""
    return (max(held[0] - label[0], label[2] - held[2], 0.0), max(held[1] - label[1], label[3] - held[3], 0.0))


def union(boxes):
    return [min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes)]


def covers(captions, labels):
    """Each caption's cover: the index of the label overlapping it most, or None if none does."""
    out = []
    for c in captions:
        areas = [overlap_area(c.box, label.box) for label in labels]
        best = int(np.argmax(areas)) if areas else None
        out.append(best if best is not None and areas[best] > 0 else None)
    return out


class Verdict(collections.namedtuple('Verdict', 'shows nothing oversized misplaced doubled')):
    """What fails in a frame: the captions that show, each (caption, how far its ink sticks out of its cover, inf if
    it has none); and the labels, each (box, how far or how many), over nothing, too big, off their place (how far
    across and down, as `offset` gives them), or the cover of more than one caption."""

    @property
    def failed(self):
        return any(self)


def judge(native, shown, captions, labels, ink=None, cursor=None, tolerance=1.0, plates=True, placed=True):
    """The `Verdict` on a frame. A label over nothing covers no caption; one that covers a caption fails if it
    reaches past it and its own ink further than `PAD_PT` and the tolerance, if its centre sits further from the
    caption's than the tolerance across or `VERTICAL_PT` down (`offset`), or if it covers another caption too. Boxes
    in points; `ink` is Spaceman's, a px mask, if known; `plates` says the labels' boxes are their whole plates (from
    labels.mov); `placed` says to judge their place."""
    cover = covers(captions, labels)
    shows = [(c, stick_out(c.box, labels[k].box) if k is not None else math.inf)
             for c, k in zip(captions, cover) if not hidden(native, shown, c, ink, cursor, tolerance)]
    nothing, oversized, misplaced, doubled = [], [], [], []
    for k, label in enumerate(labels):
        mine = [c for c, j in zip(captions, cover) if j == k]
        if len(mine) != 1:
            (doubled.append((label.box, len(mine))) if mine else nothing.append((label.box, 0)))
            continue
        across, down = reach(label.box, union([mine[0].box] + ([label.ink] if label.ink else [])))
        over = max(across - PAD_PT[0], down - PAD_PT[1])
        if over > tolerance:
            oversized.append((label.box, over))
        if not placed:
            continue
        across, down = off = offset(label.box, mine[0], cursor, plates)
        if (across or 0.0) > tolerance or (down or 0.0) > VERTICAL_PT:
            misplaced.append((label.box, off))
    return Verdict(shows, nothing, oversized, misplaced, doubled)


def offset(label, caption, cursor=None, plates=True):
    """How far a label's centre sits from its caption's, in points, across and down: from the centre of the
    caption's ink, or from the nearest point between the centres of the captions merged in it. Across is None where
    the `cursor` box touches the caption, whose ink then holds the cursor's; down is None unless the label's box is
    its whole plate (`plates`)."""
    def off(a, b):
        return outside((label[a] + label[b]) / 2, *centres(caption, a, b))
    across = None if cursor is not None and overlap(cursor, caption.box) else off(0, 2)
    return across, off(1, 3) if plates else None


def centres(caption, a, b):
    """The lowest and highest centre of the caption's parts, between their sides a and b (0 and 2 across)."""
    mids = [(p[a] + p[b]) / 2 for p in caption.parts]
    return min(mids), max(mids)



def outside(value, low, high):
    return max(low - value, value - high, 0.0)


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


def resting_names(run, film):
    """Each native frame settled as the names row, with the measured captions clear of the pointer in it."""
    for n, t in enumerate(run.frames['native']):
        if not settled(run, t, mc27.Bar.names_row, 0.3):
            continue
        pointer = run.pointer_at(t)
        clear = [b for b in run.bar_at(t).buttons if not pointer or abs(pointer[1] - b.cx) > 60 or pointer[2] > 60]
        texts = [mc27.find_text(film[n], b.cx - 45, b.cx + 45, 2, 38) for b in clear]
        yield n, t, [x for x in texts if x and x['glyphs'] >= 8]


def names_word(run, film):
    for n, _, texts in resting_names(run, film):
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
        return self.span_at(t)[0]

    def span_at(self, t):
        """The phase at t, and when the span of it t falls in began: a moving phase's own span, the latest to begin
        of those holding t; None for the other phases, whose spans are their unbroken stretches (see `spans`)."""
        for name in ('close', 'grow', 'open', 'leave'):
            spans = self.spans[name]
            i = bisect.bisect_right(spans, (t, math.inf)) - 1
            began = next((a for a, b in reversed(spans[max(i - 2, 0):i + 1]) if a <= t <= b), None)
            if began is not None:
                return name, began
        bar = self.run.bar_at(t)
        if not bar or not bar.open:
            return 'closed', None
        p = self.run.pointer_at(t)
        return ('hover' if bar.thumbnails() and p and p[2] <= BAND_PT else 'rest'), None

    def limit(self, t, phase):
        """How low a caption's ink may reach at t: the band's bottom in the layout AX last reported."""
        if phase == 'grow':
            return THUMBS_LIMIT_PT
        i = bisect.bisect_right(self.run.bar_times, t) - 1
        while i >= 0 and not self.run.bars[i].open:
            i -= 1
        return NAMES_LIMIT_PT if i >= 0 and self.run.bars[i].names_row() else THUMBS_LIMIT_PT


def expected_captions(bar, width_pt):
    """How many captions AX implies on a display `width_pt` wide: one per button in the names row, and at 15
    desktops or fewer one per thumbnail, counting only buttons whose caption fits on the display (an entry off
    centre puts thumbnails off it); None where AX implies no count (at 16, where only the hovered thumbnail has
    one)."""
    if not bar or not bar.open or not bar.buttons:
        return None
    if bar.names_row() or (bar.thumbnails() and len(bar.buttons) <= 15):
        return sum(1 for b in bar.buttons if CAPTION_HALF_PT <= b.cx <= width_pt - CAPTION_HALF_PT)
    return None


def cursor_box(run, t):
    """The cursor's box at t in points, (left, top, right, bottom), or None."""
    box = mc27.pointer_box(run, t)
    return box and [box[0] / S, box[2] / S, box[1] / S, box[3] / S]


# -- the check --

class Refresh:
    """One refresh of the screen: when, its phase, the frame each film shows, and what failed there; `judged` is
    False where nothing is known (see `refreshes` and `one_film_new`), and `one_film` says it was for the latter;
    `placed` is False where its labels' place was left unjudged (see `classified`). `span` is when its span began,
    for a moving phase; None for the others, whose spans are their unbroken stretches."""
    __slots__ = ('t', 'phase', 'frames', 'judged', 'one_film', 'placed', 'span', 'captions', 'labels', 'verdict',
                 'short')

    def __init__(self, t, phase, frames, judged=True, captions=(), labels=(), verdict=None, short=False,
                 one_film=False, placed=True, span=None):
        self.t, self.phase, self.frames, self.judged, self.one_film = t, phase, frames, judged, one_film
        self.placed, self.span = placed, span
        self.captions, self.labels, self.short = list(captions), list(labels), short
        self.verdict = verdict or Verdict([], [], [], [], [])

    @property
    def failed(self):
        return self.verdict.failed

    @property
    def counted(self):
        """Whether it counts as judged: judged, and not short of captions, where one missed may show."""
        return self.judged and not self.short

    @property
    def worst(self):
        return max((s for _, s in self.verdict.shows), default=0.0)


def refreshes(run, films, start=-math.inf, end=math.inf):
    """(t, {film: frame index or -1}, judged) for each refresh in [start, end]: every time any film has a frame,
    those within 1ms one refresh. Not judged where a film has no frame at or before it, dropped one since the
    refresh before (or since `start`, for the first), or has stopped: film27 stops the films one after another, so
    for a moment the last keeps filming alone, and a film's stream can die mid-run. A run that doesn't log when it
    began to stop a film has it stopped after its last frame."""
    times = sorted(t for f in films for t in run.frames[f] if start <= t <= end)
    merged = [t for k, t in enumerate(times) if k == 0 or t - times[k - 1] > 0.001]
    drops = sorted(t for t, film in run.dropped if film in films)
    stopped = min(run.stopping.get(f, run.frames[f][-1] if run.frames[f] else -math.inf) for f in films)
    out, previous = [], start
    for t in merged:
        frames = {f: run.frame_at(f, t + 0.001) for f in films}
        dropped = bisect.bisect_right(drops, t + 0.001) > bisect.bisect_right(drops, previous + 0.001)
        out.append((t, frames, min(frames.values()) >= 0 and not dropped and t <= stopped + 0.001))
        previous = t
    return out


def films_of(run):
    """The films a run is judged on: with labels.mov where it has one."""
    return ('native', 'shown', 'labels') if run.frames['labels'] else ('native', 'shown')


def check(run, words_found, start=-math.inf, end=math.inf, tolerance=1.0):
    """Every refresh in [start, end], judged; and a warning when the run has no labels.mov."""
    height = run.size.get('native', (mc27.W, mc27.H))[1]
    if height / S < THUMBS_LIMIT_PT:
        raise SystemExit(f'{run.name}: the films are {height / S:g}pt tall, short of the thumbnails\' band '
                         f'({THUMBS_LIMIT_PT}pt): film it with --band {THUMBS_LIMIT_PT} or more')
    native, shown = run.film('native'), run.film('shown')
    films = films_of(run)
    filmed = 'labels' in films
    warning = None if filmed else (
        'no labels.mov: labels found where the shown film differs from the native one, with no ink of Spaceman\'s '
        'known, so a label drawing its caption\'s own text over it reads as showing it, and with no plate seen, so '
        'only where a label sits across is judged')
    find_labels = film_labels(run, cursor_in_labels(run)) if filmed else diff_labels(run)
    finder = Words(words_found, native.shape[2], native.shape[1])
    width_pt = native.shape[2] / S
    phases = Phases(run)
    out, seen, last = [], {}, None
    for t, phase, frames, judged, one_film, placed in classified(refreshes(run, films, start, end), phases.at,
                                                                  lambda a, b: run.bar_at(a) is not run.bar_at(b)):
        span = phases.span_at(t)[1]
        if not judged:
            out.append(Refresh(t, phase, frames, judged=False, one_film=one_film, span=span))
            continue
        cursor = cursor_box(run, t)
        key = (phase, placed) + tuple(frames.values()) + (tuple(cursor or ()),)
        if key != last:
            n, j = frames['native'], frames['shown']
            limit = None if phase == 'closed' else phases.limit(t, phase)
            if (n, limit) not in seen:
                seen = {(n, limit): [] if limit is None else captions(native[n], finder.find(native[n]), limit)}
            found = seen[n, limit]
            labels, ink = find_labels(frames, cursor)
            verdict = judge(native[n], shown[j], found, labels, ink, cursor, tolerance, plates=filmed,
                            placed=placed)
            want = expected_captions(run.bar_at(t), width_pt)
            result = (found, [label.box for label in labels], verdict, want is not None and len(found) < want)
            last = key
        out.append(Refresh(t, phase, frames, True, *result, placed=placed, span=span))
    return out, warning


def classified(refreshes, phase_at, moved=None):
    """(t, phase, frames, judged, one_film, placed) for each of `refreshes`: not judged where `refreshes` says so,
    nor where the bar moves and `one_film_new`, which `one_film` marks; `placed` False where the bar moves and any
    film's frame isn't new, which leaves its labels' place unjudged. The bar moves in the moving phases, and
    wherever `moved(before, t)` says AX's frames changed since the refresh before (as the bar magnifies at 16)."""
    before = None
    for t, frames, judged in refreshes:
        phase = phase_at(t)
        moving = phase in MOVING or bool(before and moved and moved(before[0], t))
        one_film = judged and moving and one_film_new(before and before[1], frames)
        placed = not moving or bool(before) and all(frames[f] != before[1][f] for f in frames)
        before = (t, frames)
        yield t, phase, frames, judged and not one_film, one_film, placed


def one_film_new(before, frames):
    """Whether, at a refresh while the bar moves, the films disagree on whether anything changed since the frames
    shown at the one `before` it: one of native and shown has a new frame and the other hasn't, or labels.mov has
    one and shown hasn't (shown holds every label labels.mov does). Both see the bar move, so one of them is a
    refresh stale: a mismatch is the capture's, not the label's. A label a refresh late still fails, by its place,
    where all are new. Shown new with labels.mov still is normal: the bar moved under labels that didn't."""
    if not before:
        return False
    new = {f: frames[f] != before[f] for f in frames}
    return new['native'] != new['shown'] or (new.get('labels', False) and not new['shown'])


def cursor_in_labels(run):
    """Whether the run's labels.mov may hold the cursor: film27 logs `labels cursor: off` as it films it without."""
    return not any(text == 'labels cursor: off' for _, text in run.lines)


def film_labels(run, masked=True):
    """Labels from labels.mov, with Spaceman's ink; the cursor's box left out where `masked`."""
    luma, colour = run.film('labels'), run.chroma('labels')
    return lambda frames, cursor=None: drawn_labels(luma[frames['labels']], colour[frames['labels']],
                                                    cursor if masked else None)


def diff_labels(run):
    """Labels from where the shown film differs from the native one, with no ink known."""
    native, shown = run.film('native'), run.film('shown')
    native_colour, shown_colour = run.chroma('native'), run.chroma('shown')

    def find(frames, cursor=None):
        n, j = frames['native'], frames['shown']
        return [Label(b) for b in label_boxes(native[n], shown[j], native_colour[n], shown_colour[j])], None
    return find


# -- runs of failures, and the verdict --

def failure_runs(refreshes):
    """Runs of failing refreshes, as lists in time order, whatever their phase: a run goes on through the refreshes
    that don't count as judged, and ends at the next that passes and does."""
    out, current = [], None
    for r in refreshes:
        if r.failed or (current is not None and not r.counted):
            if current is None:
                current = []
                out.append(current)
            current.append(r)
        else:
            current = None
    return out


def run_length(run, refreshes, period):
    """How long a run is on screen: from its first refresh to the next refresh after it, or one refresh at the end."""
    times = [r.t for r in refreshes]
    i = bisect.bisect_right(times, run[-1].t)
    return (times[i] if i < len(times) else run[-1].t + period) - run[0].t


def spans(refreshes):
    """Each refresh's span, in order, as (phase, when it began): a moving phase's own (`Refresh.span`), or the
    unbroken stretch of a resting phase it falls in, from its first refresh."""
    out, stretch = [], None
    for r in refreshes:
        if r.span is not None:
            out.append((r.phase, r.span))
            stretch = None
            continue
        if stretch is None or stretch[0] != r.phase:
            stretch = (r.phase, r.t)
        out.append(stretch)
    return out


def by_span(refreshes):
    """The refreshes grouped by span (see `spans`), in time order."""
    out = {}
    for r, span in zip(refreshes, spans(refreshes)):
        out.setdefault(span, []).append(r)
    return out


def failing_spans(refreshes, hz):
    """The spans that fail, each with why: a run longer than one refresh, or two failing refreshes within three,
    charged to every span the run (or both runs) touched."""
    period = 1 / hz
    span_of = {id(r): s for r, s in zip(refreshes, spans(refreshes))}
    runs = failure_runs(refreshes)
    why = {}

    def charge(touched, reason):
        for span in {span_of[id(r)] for r in touched}:
            why.setdefault(span, []).append(reason)
    for run in runs:
        length = run_length(run, refreshes, period)
        if length > 1.5 * period:
            charge(run, f'{length * 1000:.0f}ms from {run[0].t:.3f}')
    for a, b in zip(runs, runs[1:]):
        if b[0].t - a[-1].t <= 2.5 * period:
            charge(a + b, f'failing again at {b[0].t:.3f}, {(b[0].t - a[-1].t) * 1000:.0f}ms after {a[-1].t:.3f}')
    return why


def describe(r):
    """What failed at a refresh: the bare captions as one span, the two that show furthest, and the labels that
    fail, two of each kind."""
    v = r.verdict
    bare = [c.box for c, out in v.shows if out == math.inf]
    out = sorted(((c.box, o) for c, o in v.shows if o != math.inf), key=lambda co: -co[1])
    parts = [f'{len(bare)} bare caption{"s" * (len(bare) != 1)} in {span(bare)}'] if bare else []
    parts += [f'caption {span([c])} shows, {o:.1f}pt out of its label' for c, o in out[:2]]
    parts += [f'{len(out) - 2} more showing'] if len(out) > 2 else []
    for kind, say in (('nothing', lambda _: 'over nothing'), ('oversized', '{:.1f}pt too big'.format),
                      ('misplaced', off_place), ('doubled', 'covers {}'.format)):
        labels = getattr(v, kind)
        parts += [f'label {span([b])} {say(o)}' for b, o in labels[:2]]
        parts += [f'{len(labels) - 2} more like it'] if len(labels) > 2 else []
    return '; '.join(parts)


def off_place(off):
    """A label's place as `offset` gives it, across and down: what of it was judged."""
    sides = [f'{v:.1f}pt {way}' for v, way in zip(off, ('across', 'down')) if v is not None]
    return f'off its place by {" and ".join(sides)}'


def span(boxes):
    return (f'x {min(b[0] for b in boxes):.1f}-{max(b[2] for b in boxes):.1f} '
            f'y {min(b[1] for b in boxes):.1f}-{max(b[3] for b in boxes):.1f}')


def span_verdicts(refreshes, why):
    """Each span's verdict, by span in time order: FAIL where `why` (from `failing_spans`) has a reason; with more
    than `UNJUDGED_MAX` of its refreshes not counted as judged (so with none counted), not judged; else pass."""
    out = {}
    for span, mine in by_span(refreshes).items():
        unjudged = sum(1 for r in mine if not r.counted)
        if why.get(span):
            out[span] = 'FAIL'
        else:
            out[span] = 'not judged' if unjudged / len(mine) > UNJUDGED_MAX else 'pass'
    return out



def phase_verdict(phase, verdicts):
    """A phase's verdict from its spans' (`span_verdicts`): FAIL if any fails, not judged if any is, else pass."""
    mine = [v for (p, _), v in verdicts.items() if p == phase]
    return 'FAIL' if 'FAIL' in mine else 'not judged' if 'not judged' in mine else 'pass'


def run_verdict(verdicts, partial=None):
    """The run's verdict from its phases': FAIL if any fails; a PASS only if every phase passed. A check of part of
    the run says which part (`partial`)."""
    if 'FAIL' in verdicts:
        verdict = 'FAIL'
    else:
        verdict = 'PASS' if verdicts and all(v == 'pass' for v in verdicts) else 'NO VERDICT'
    return f'{verdict} (partial: {partial})' if partial else verdict



def rate_note(run):
    if run.refresh_hz is None:
        return f'{DEFAULT_HZ} Hz (not logged: assumed)'
    if not run.refresh_hz:
        return f'{DEFAULT_HZ} Hz (logged as 0: assumed)'
    return f'{run.refresh_hz:g} Hz'


def report(run, refreshes, warning, notes, tolerance, worst, only=None, partial=None):
    hz = run.refresh_hz or DEFAULT_HZ
    print(f'# {run.name}: cover check\n')
    if warning:
        print(f'WARNING: {warning}\n')
    judged = [r for r in refreshes if r.judged]
    print(f'{len(refreshes)} refreshes, {len(refreshes) - len(judged)} not judged (a film had no frame yet, had '
          f'dropped one or had stopped, or as the bar moved the films disagreed on what was new: `one film`); labels '
          f'in {sum(1 for r in judged if r.labels)}' + (f'; {", ".join(notes)}' if notes else ''))
    print(f'tolerance {tolerance:g}pt, {VERTICAL_PT}pt for a label\'s centre down; judged per span (each open, close, '
          f'grow and leave, each stretch of rest, hover and closed): a span fails on a failure lasting longer than a '
          f'refresh at {rate_note(run)}, or two failing refreshes within three, and is not judged with nothing '
          f'judged or more than {UNJUDGED_MAX:.0%} of it unjudged or short; a phase fails if a span fails, and is '
          f'not judged if a span is\n')
    print('phase  | spans | refreshes | unjudged | one film | captions | short | shows | bare | over nothing | '
          'too big | place unjudged | off place | covers 2+ | failing | result')
    print('-------|-------|-----------|----------|----------|----------|-------|-------|------|--------------|'
          '---------|----------------|-----------|-----------|---------|-------')
    why = failing_spans(refreshes, hz)
    of_spans = span_verdicts(refreshes, why)
    verdicts = []
    for phase in PHASES if only is None else (only,):
        mine = [r for r in refreshes if r.phase == phase]
        if mine:
            verdicts.append(phase_verdict(phase, of_spans))
            phase_row(phase, mine, sum(1 for p, _ in of_spans if p == phase), verdicts[-1])
    offsets(judged)
    unjudged_spans(refreshes, of_spans, only)

    for phase in PHASES:
        reasons = [reason for (p, _), why_span in why.items() if p == phase for reason in why_span]
        if reasons and (only is None or phase == only):
            print(f'\n{phase} fails: {len(reasons)} times, the first {"; ".join(reasons[:3])}')
    failing = sorted((r for r in judged if r.failed), key=lambda r: (-sum(map(len, r.verdict)), -r.worst))
    failing = [r for r in failing if only is None or r.phase == only]
    if failing:
        print('\nworst refreshes (most captions showing or labels failing, then furthest out):')
        for r in failing[:worst]:
            print(f'  {r.t:.3f} ({r.phase}, native frame {r.frames["native"]}): {describe(r)}')
    print(f'\n{run.name}: {run_verdict(verdicts, partial)}')


def unjudged_spans(refreshes, verdicts, only=None):
    """Prints the spans not judged, each with when it began and how much of it was unjudged or short."""
    groups = by_span(refreshes)
    lines = [f'  {phase} from {began:.3f}: {sum(1 for r in groups[phase, began] if not r.judged)} unjudged and '
             f'{sum(1 for r in groups[phase, began] if r.judged and r.short)} short of '
             f'{len(groups[phase, began])} refreshes'
             for (phase, began), verdict in verdicts.items() if verdict == 'not judged' and only in (None, phase)]
    print('\nspans not judged:')
    print('\n'.join(lines) if lines else '  none')


def phase_row(phase, mine, spans_of_it, verdict):
    """Prints a phase's line of the table, from all its refreshes and how many spans they make."""
    judged = [r for r in mine if r.judged]
    unjudged = len(mine) - len(judged)

    def count(kind):
        return sum(1 for r in judged if getattr(r.verdict, kind))
    bare = sum(1 for r in judged if any(out == math.inf for _, out in r.verdict.shows))
    share = f'{unjudged:4d} {unjudged / len(mine):3.0%}'
    print(f'{phase:6s} | {spans_of_it:5d} | {len(mine):9d} | {share:>8s} | {sum(1 for r in mine if r.one_film):8d} | '
          f'{sum(len(r.captions) for r in judged):8d} | {sum(1 for r in judged if r.short):5d} | '
          f'{count("shows"):5d} | {bare:4d} | {count("nothing"):12d} | {count("oversized"):7d} | '
          f'{sum(1 for r in judged if not r.placed):14d} | {count("misplaced"):9d} | {count("doubled"):9d} | '
          f'{sum(1 for r in judged if r.failed):7d} | {verdict}')


def offsets(judged):
    """Each phase's labels against the captions they cover: the centres' offset, median and worst."""
    lines = []
    for phase in PHASES:
        dx, dy = [], []
        for r in judged:
            if r.phase != phase:
                continue
            for c, k in zip(r.captions, covers(r.captions, [Label(b) for b in r.labels])):
                if k is not None:
                    label = r.labels[k]
                    dx.append((label[0] + label[2] - c.box[0] - c.box[2]) / 2)
                    dy.append((label[1] + label[3] - c.box[1] - c.box[3]) / 2)
        if dx:
            far = int(np.argmax(np.hypot(dx, dy)))
            lines.append(f'  {phase}: {len(dx)} pairs, centre offset median x {np.median(dx):+.1f} y '
                         f'{np.median(dy):+.1f}, worst x {dx[far]:+.1f} y {dy[far]:+.1f}')
    print('\nlabel centre minus its caption\'s centre, in points:')
    print('\n'.join(lines) if lines else '  no label covers a caption in any refresh')


def noise(run, found, tolerance):
    """On the frames settled as the names row, each caption against the shown film's same refresh, as it is (no
    label: the caption shows) and with its box erased as the app's plate erases it, 4pt past its ink (hidden): how
    much inner ink each keeps, against `KEPT_NOISE_PX`."""
    native, shown = run.film('native'), run.film('shown')
    finder = Words(found, native.shape[2], native.shape[1])
    showing, covered = [], []
    for n, t, _ in resting_names(run, native):
        j = run.frame_at('shown', t + 0.001)
        if j < 0 or abs(run.frames['shown'][j] - t) > 0.001:
            continue
        cursor = cursor_box(run, t)
        for c in captions(native[n], finder.find(native[n]), NAMES_LIMIT_PT):
            strong, kept = kept_ink(native[n], shown[j], c, cursor=cursor, tolerance=tolerance)
            if strong.sum():
                showing.append((int(kept.sum()), kept.sum() / strong.sum()))
                plate = [c.box[0] - 4, c.box[1] - 4, c.box[2] + 4, c.box[3] + 4]
                covered.append(int(kept_ink(native[n], erased(shown[j], plate), c, cursor=cursor,
                                            tolerance=tolerance)[1].sum()))
    if not showing:
        raise SystemExit(f'{run.name}: no resting names row to measure')
    fewest = min(showing)
    print(f'{run.name}: {len(showing)} resting captions. Showing, each keeps at least {fewest[0]} px of inner ink '
          f'({min(s for _, s in showing):.1%} of it at worst); erased, at most {max(covered)} px '
          f'(in {sum(1 for k in covered if k)} of them any); hidden allows {KEPT_NOISE_PX} px')


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('run')
    parser.add_argument('--from', dest='start', type=float, default=-math.inf)
    parser.add_argument('--to', dest='end', type=float, default=math.inf)
    parser.add_argument('--phase', choices=PHASES)
    parser.add_argument('--worst', type=int, default=10)
    parser.add_argument('--tolerance', type=float, default=1.0)
    parser.add_argument('--noise', action='store_true')
    args = parser.parse_args()
    run = mc27.Run(args.run)
    found, notes = words(run, run.film('native'))
    if args.noise:
        return noise(run, found, args.tolerance)
    checked, warning = check(run, found, args.start, args.end, args.tolerance)
    if warning:
        print(f'{run.name}: {warning}', file=sys.stderr)
    report(run, checked, warning, notes, args.tolerance, args.worst, args.phase, partial(args))


def partial(args):
    """What part of the run `--phase`, `--from` and `--to` check, or None for all of it."""
    parts = ([f'--phase {args.phase}'] if args.phase else []) + (
        [f'--from {args.start:g}'] if args.start != -math.inf else []) + (
        [f'--to {args.end:g}'] if args.end != math.inf else [])
    return ', '.join(parts) or None


if __name__ == '__main__':

    main()
