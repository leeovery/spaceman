"""Tests of cover.py's rules on made-up frames and logs, and on one real caption; no run needed.

    uv run --offline --no-project --with numpy python tools/measure/analysis/test_cover.py

fixtures/names_caption.npy is the top 46pt of r2's native frame 130 (7794.495), at rest as the names row, from x 704
to 824pt: Desktop 3's caption.
"""
import argparse
import math
import os

import tempfile
import unittest
from unittest import mock

import numpy as np

import cover
import mc27

S = mc27.SCALE
FIXTURE = np.load(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'fixtures', 'names_caption.npy'))
TEXT = mc27.find_text(FIXTURE, 10, 110, 2, 38)
WORD = cover.Word('names', cover.word_of(FIXTURE, TEXT), cover.CUT_PARTS)
MAGENTA = (78, 212, 230)  # labels.mov's ground, Y U V


def band(seed=0):
    """A film frame of the bar's band: luma 85, with the films' compression noise."""
    rng = np.random.default_rng(seed)
    return np.clip(85 + rng.integers(-6, 7, (mc27.H, mc27.W)), 0, 255).astype(np.uint8)


def grey(shape=(mc27.H, mc27.W)):
    """The colour planes of a grey frame: U and V at 128, half the size each way."""
    return np.full((2, shape[0] // 2, shape[1] // 2), 128, np.uint8)


def plate(frame, box, value=200, scale=S):
    """The frame (or colour plane) with a label's plate drawn over box (points)."""
    out = frame.copy()
    x0, y0, x1, y1 = (int(v * scale) for v in box)
    out[..., y0:y1, x0:x1] = value
    return out


def wide(frame, extra_pt=120):
    """The frame with plain band added on its right: its own leftmost 20pt, repeated."""
    plain = frame[:, :int(20 * S)]
    return np.hstack([frame] + [plain] * int(extra_pt / 20))


def centred(frame=None, margin_pt=120):
    """The fixture with plain band `margin_pt` either side, and its caption's measures there."""
    frame = FIXTURE if frame is None else frame
    plain = frame[:, :int(20 * S)]
    side = [plain] * int(margin_pt / 20)
    text = dict(TEXT, left=TEXT['left'] + margin_pt, right=TEXT['right'] + margin_pt)
    return np.hstack(side + [frame] + side), text


def search(frame):
    return cover.captions(frame, cover.Words([WORD], frame.shape[1], frame.shape[0]).find(frame),
                          cover.NAMES_LIMIT_PT)


def app_box(name_pt=0.0, shift=(0.0, 0.0), widen=(0.0, 0.0), text=None, strip=True):
    """The app's plate over a caption (the fixture's by default), in the app's own numbers (MissionControlCaptionLook,
    CaptionStrip): 11.5pt of pill padding either side of the wider of the caption's ink and the name, centred on the
    caption's ink, and from 17pt above its baseline to 7pt below; drawn from a strip, 5px more across; without one
    (StripFallback), 2px more all round. `widen` points more each side, across and down; moved by `shift`."""
    text = text or TEXT
    more = (2.5, 0.0) if strip else (2.0, 1.0)
    width = max(text['right'] - text['left'], name_pt) + 2 * 11.5 + more[0] + 2 * widen[0]
    mid = (text['left'] + text['right']) / 2 + shift[0]
    return [mid - width / 2, text['baseline'] - 17 - more[1] - widen[1] + shift[1], mid + width / 2,
            text['baseline'] + 7 + more[1] + widen[1] + shift[1]]


def app_plate(native, box, name_pt=None, name_luma=230, text=None):
    """The app's label over `box`: the band's own colour, row by row from beside the box, so the caption's text is
    erased, and a name centred on it: the caption's own "Desk", or with `name_pt`, strokes `name_luma` bright every
    2pt over that width on the caption's rows. The shown frame, and the plate's pixels."""
    text = text or TEXT
    shown = cover.erased(native, box)
    x0, y0, x1, y1 = cover.px(box, native.shape)
    ny0, ny1 = int((text['top'] - 1) * S), int((text['bottom'] + 1) * S)
    centre = (x0 + x1) // 2
    if name_pt is None:
        nx0 = int((text['left'] - 1) * S)
        name = native[ny0:ny1, nx0:nx0 + int(30 * S)]
        cx = centre - name.shape[1] // 2
        shown[ny0:ny1, cx:cx + name.shape[1]] = np.maximum(shown[ny0:ny1, cx:cx + name.shape[1]], name)
    else:
        a, b = centre - int(name_pt * S) // 2, centre + int(name_pt * S) // 2
        for x in list(range(a, b - 2, 4)) + [b - 2]:
            shown[ny0:ny1, x:x + 2] = name_luma
    return shown, shown[y0:y1, x0:x1].copy()


def labels_frame(shape, plates):
    """A labels.mov frame: magenta, with each (box, luma pixels, U and V) plate drawn on it."""
    luma = np.full(shape, MAGENTA[0], np.uint8)
    colour = np.stack([np.full((shape[0] // 2, shape[1] // 2), v, np.uint8) for v in MAGENTA[1:]])
    for box, pixels, uv in plates:
        x0, y0, x1, y1 = cover.px(box, shape)
        luma[y0:y1, x0:x1] = pixels
        colour[0, y0 // 2:y1 // 2, x0 // 2:x1 // 2] = uv[0]
        colour[1, y0 // 2:y1 // 2, x0 // 2:x1 // 2] = uv[1]
    return luma, colour


def labels_frame_420(shape, plates):
    """`labels_frame` as H.264's 4:2:0 gives it: each colour sample the mean of its 2x2 pixels, so a plate's edge on
    an odd pixel mixes its colour with magenta's."""
    luma = np.full(shape, MAGENTA[0], np.uint8)
    full = np.stack([np.full(shape, v, np.float64) for v in MAGENTA[1:]])
    for box, pixels, uv in plates:
        x0, y0, x1, y1 = cover.px(box, shape)
        luma[y0:y1, x0:x1] = pixels
        full[:, y0:y1, x0:x1] = np.array(uv, np.float64)[:, None, None]
    h, w = shape[0] // 2 * 2, shape[1] // 2 * 2
    return luma, full[:, :h, :w].reshape(2, h // 2, 2, w // 2, 2).mean(axis=(2, 4)).round().astype(np.uint8)


def capsule(shape, box, fill, name):
    """A labels.mov frame, 4:2:0, of a capsule over `box` (points) in `fill` (Y, U, V), its rounded ends
    antialiased by coverage, with dark name strokes from `name`'s (left, right) across over its text's rows."""
    h, w = shape
    yy, xx = np.mgrid[0:h, 0:w] + 0.5
    x0, y0, x1, y1 = (v * S for v in box)
    r = (y1 - y0) / 2
    cover_px = np.clip(r - np.hypot(xx - np.clip(xx, x0 + r, x1 - r), yy - (y0 + y1) / 2) + 0.5, 0, 1)
    planes = [np.full(shape, m, np.float64) * (1 - cover_px) + f * cover_px for m, f in zip(MAGENTA, fill)]
    left, right, text = name
    for x in range(int(left * S), int(right * S), 4):
        planes[0][int(text['top'] * S):int(text['bottom'] * S), x:x + 2] = 40
    hh, ww = h // 2 * 2, w // 2 * 2
    uv = np.stack(planes[1:])[:, :hh, :ww].reshape(2, hh // 2, 2, ww // 2, 2).mean(axis=(2, 4))
    return planes[0].round().astype(np.uint8), uv.round().astype(np.uint8)


def plated(native, box, **name):
    """The shown frame and labels.mov frame of the app's label over `box`, on a grey plate."""
    shown, pixels = app_plate(native, box, **name)  # name: app_plate's name_pt, name_luma and text
    return (shown,) + labels_frame(native.shape, [(box, pixels, (128, 128))])


def verdict(native, shown, labels_luma, labels_colour, cursor=None):
    labels, ink = cover.drawn_labels(labels_luma, labels_colour, cursor)
    return cover.judge(native, shown, search(native), labels, ink, cursor)


def failing():
    return cover.Verdict([(cover.Caption([0, 0, 1, 1]), math.inf)], [], [], [], [])


class LabelBoxes(unittest.TestCase):
    def test_a_plate_is_one_label_where_it_is_drawn(self):
        native = band()
        self.assertEqual(cover.label_boxes(native, plate(native, (100, 10, 170, 30))), [[100, 10, 170, 30]])

    def test_plates_apart_are_labels_apart(self):
        native = band()
        shown = plate(plate(native, (100, 10, 170, 30)), (175, 10, 245, 30))
        self.assertEqual(cover.label_boxes(native, shown), [[100, 10, 170, 30], [175, 10, 245, 30]])

    def test_plates_one_above_the_other_are_two_labels(self):
        native = band()
        shown = plate(plate(native, (100, 10, 170, 30)), (110, 110, 160, 130))
        self.assertEqual(cover.label_boxes(native, shown), [[100, 10, 170, 30], [110, 110, 160, 130]])

    def test_a_plate_matching_the_band_in_a_column_is_still_one_label(self):
        native = band()
        shown = plate(plate(native, (100, 10, 170, 30)), (130, 10, 131, 30), value=85)
        self.assertEqual(cover.label_boxes(native, shown), [[100, 10, 170, 30]])

    def test_compression_noise_is_no_label(self):
        native = band()
        shown = native.copy()
        shown[40, 400] = min(int(native[40, 400]) + 45, 255)  # the worst single pixel measured between the films
        shown[100:104, 900] = np.minimum(native[100:104, 900].astype(int) + cover.NOISE + 1, 255)
        colour = grey()
        colour[0, 30, 300] += cover.COLOUR_NOISE + 10
        self.assertEqual(cover.label_boxes(native, shown, grey(), colour), [])

    def test_a_lone_changed_pixel_is_no_label(self):
        native = band()
        shown = native.copy()
        shown[40, 400] = 255
        self.assertEqual(cover.label_boxes(native, shown), [])

    def test_a_sliver_under_2pt_either_way_is_no_label(self):
        native = band()
        self.assertEqual(cover.label_boxes(native, plate(native, (100, 10, 170, 11.5))), [])
        self.assertEqual(cover.label_boxes(native, plate(native, (100, 10, 101.5, 30))), [])

    def test_a_plate_as_light_as_the_band_shows_by_its_colour(self):
        native = band()
        shown_colour = plate(grey(), (100, 10, 170, 30), value=190, scale=S / 2)
        self.assertEqual(cover.label_boxes(native, native.copy(), grey(), shown_colour), [[100, 10, 170, 30]])

    def test_a_colour_only_edge_is_put_at_half_the_colours_peak_not_where_it_bleeds(self):
        native = band()
        bled = plate(grey(), (100, 9, 170, 31), value=128 + cover.COLOUR_NOISE + 6, scale=S / 2)
        shown_colour = plate(bled, (100, 10, 170, 30), value=190, scale=S / 2)
        self.assertEqual(cover.label_boxes(native, native.copy(), grey(), shown_colour), [[100, 10, 170, 30]])

    def test_where_luma_moves_it_places_the_edge(self):
        native = band()
        shown = plate(native, (100, 10, 170, 30))
        shown_colour = plate(grey(), (100, 9, 170, 31), value=190, scale=S / 2)
        self.assertEqual(cover.label_boxes(native, shown, grey(), shown_colour), [[100, 10, 170, 30]])


class Merge(unittest.TestCase):
    @staticmethod
    def merged(boxes):
        return [c.box for c in cover.merge([cover.Caption(b) for b in boxes])]

    def test_a_union_keeps_the_captions_merged_in_it_as_its_parts(self):
        names, thumbnail = [604, 15.7, 665, 28.5], [604, 18, 657, 29]
        self.assertEqual(sorted(cover.merge([cover.Caption(names), cover.Caption(thumbnail)])[0].parts),
                         [names, thumbnail])
        self.assertEqual(cover.Caption(names).parts, [names])

    def test_two_captions_drawn_over_each_other_are_one_their_union(self):
        names, thumbnail = [604, 15.7, 665, 28.5], [604, 18, 657, 29]
        self.assertEqual(self.merged([names, thumbnail]), [[604, 15.7, 665, 29]])

    def test_a_union_takes_in_what_it_comes_to_overlap(self):
        self.assertEqual(self.merged([[0, 0, 10, 10], [20, 0, 30, 10], [8, 5, 22, 8]]), [[0, 0, 30, 10]])

    def test_captions_apart_stay_apart(self):
        boxes = [[690, 15, 755, 28], [604, 15, 665, 28]]
        self.assertEqual(self.merged(boxes), sorted(boxes))

    def test_a_union_keeps_every_word_matched_in_it(self):
        a, b = cover.Caption([0, 0, 10, 10], ['a']), cover.Caption([5, 0, 15, 10], ['b'])
        self.assertEqual(sorted(cover.merge([a, b])[0].matches), ['a', 'b'])


class Search(unittest.TestCase):
    def test_the_caption_is_found_as_its_ink_box(self):
        found = search(FIXTURE)
        self.assertEqual(len(found), 1)
        for got, want in zip(found[0].box, (TEXT['left'], TEXT['top'], TEXT['right'], TEXT['bottom'])):
            self.assertAlmostEqual(got, want, places=2)

    def test_a_word_cut_off_by_the_top_of_the_screen_is_found_by_its_lower_part(self):
        cut = int((TEXT['top'] + 0.4 * (TEXT['bottom'] - TEXT['top'])) * S)
        frame = np.vstack([FIXTURE[cut:], np.repeat(FIXTURE[-1:], cut, axis=0)])
        found = search(frame)
        self.assertEqual(len(found), 1)
        self.assertAlmostEqual(found[0].box[3], TEXT['bottom'] - cut / S, delta=0.5)

    def test_where_no_text_is_measured_the_words_match_box_is_kept(self):
        finder = cover.Words([WORD], FIXTURE.shape[1], FIXTURE.shape[0])
        matched = finder.find(FIXTURE)
        with mock.patch.object(cover.mc27, 'find_text', return_value=None):
            found = cover.captions(FIXTURE, matched, cover.NAMES_LIMIT_PT)
        _, part, _, x, y, _ = matched[0]
        self.assertEqual(found[0].box, [x / S, y / S, (x + part.shape[1]) / S, (y + part.shape[0]) / S])
        self.assertAlmostEqual(found[0].box[0], TEXT['left'], delta=1.5)


class Hidden(unittest.TestCase):
    def setUp(self):
        self.native = wide(FIXTURE)

    def test_the_apps_plate_with_the_caption_erased_and_a_short_name_passes(self):
        self.assertFalse(verdict(self.native, *plated(self.native, app_box())).failed)

    def test_a_half_transparent_plate_shows_the_caption(self):
        box = app_box()
        shown = self.native.copy()
        x0, y0, x1, y1 = cover.px(box, shown.shape)
        shown[y0:y1, x0:x1] = (shown[y0:y1, x0:x1].astype(int) + 200) // 2
        half = np.full((y1 - y0, x1 - x0), (MAGENTA[0] + 200) // 2, np.uint8)
        luma, colour = labels_frame(self.native.shape, [(box, half, ((MAGENTA[1] + 128) // 2,) * 2)])
        v = verdict(self.native, shown, luma, colour)
        self.assertEqual([out for _, out in v.shows], [0.0])  # wholly under the plate, and showing through it

    def test_a_dark_half_transparent_plate_shows_the_caption_by_its_word(self):
        box = app_box()
        shown = self.native.copy()
        x0, y0, x1, y1 = cover.px(box, shown.shape)
        shown[y0:y1, x0:x1] //= 2
        _, kept = cover.kept_ink(self.native, shown, search(self.native)[0])
        self.assertEqual(kept.sum(), 0)  # no pixel of it is where it was: only the word is
        half = np.full((y1 - y0, x1 - x0), MAGENTA[0] // 2, np.uint8)
        luma, colour = labels_frame(self.native.shape, [(box, half, (128, 128))])
        self.assertEqual(len(verdict(self.native, shown, luma, colour).shows), 1)

    def test_a_plate_as_light_as_the_captions_ink_hides_it(self):
        box = app_box()
        shown = self.native.copy()
        x0, y0, x1, y1 = cover.px(box, shown.shape)
        shown[y0:y1, x0:x1] = 250
        cx = (x0 + x1) // 2
        shown[int(16 * S):int(26 * S), cx - 20:cx + 20:4] = 40  # a dark name
        luma, colour = labels_frame(self.native.shape, [(box, shown[y0:y1, x0:x1].copy(), (128, 128))])
        self.assertFalse(verdict(self.native, shown, luma, colour).failed)

    def test_a_label_drawing_the_captions_own_text_over_it_hides_it(self):
        box = app_box()
        x0, y0, x1, y1 = cover.px(box, self.native.shape)
        luma, colour = labels_frame(self.native.shape, [(box, self.native[y0:y1, x0:x1], (128, 128))])
        self.assertFalse(verdict(self.native, self.native.copy(), luma, colour).failed)

    def test_no_label_leaves_the_caption_bare(self):
        luma, colour = labels_frame(self.native.shape, [])
        self.assertEqual([out for _, out in verdict(self.native, self.native.copy(), luma, colour).shows], [math.inf])

    def test_a_1pt_sliver_of_the_caption_left_showing_shows_it(self):
        shown, luma, colour = plated(self.native, app_box())
        x0, y0, x1, y1 = cover.px([TEXT['left'] + 20, TEXT['top'], TEXT['left'] + 21, TEXT['bottom']], shown.shape)
        shown[y0:y1, x0:x1] = self.native[y0:y1, x0:x1]
        _, kept = cover.kept_ink(self.native, shown, search(self.native)[0])
        self.assertGreater(kept.sum(), 4)
        self.assertEqual(len(verdict(self.native, shown, luma, colour).shows), 1)

    def test_ink_at_the_captions_very_edge_may_show(self):
        shown, luma, colour = plated(self.native, app_box())
        x0, y0, x1, y1 = cover.px([TEXT['right'] - 0.75, TEXT['top'], TEXT['right'], TEXT['bottom']], shown.shape)
        shown[y0:y1, x0:x1] = self.native[y0:y1, x0:x1]
        self.assertEqual(verdict(self.native, shown, luma, colour).shows, [])

    def test_the_ink_under_the_cursor_is_left_out(self):
        shown, luma, colour = plated(self.native, app_box())
        cursor = [TEXT['right'] - 14, 4, TEXT['right'] + 6, 32]
        x0, y0, x1, y1 = cover.px(cursor, shown.shape)
        shown[y0:y1, x0:x1] = self.native[y0:y1, x0:x1]  # the caption's end shows under the cursor in both films
        self.assertEqual(len(verdict(self.native, shown, luma, colour).shows), 1)
        self.assertEqual(verdict(self.native, shown, luma, colour, cursor).shows, [])


class Pairing(unittest.TestCase):
    def setUp(self):
        self.native = wide(FIXTURE)

    def test_a_second_label_beside_the_right_one_is_over_nothing(self):
        box = app_box()
        beside = [box[2] + 4, box[1], box[2] + 4 + box[2] - box[0], box[3]]
        shown, pixels = app_plate(self.native, box)
        shown = cover.erased(shown, beside)
        x0, y0, x1, y1 = cover.px(beside, shown.shape)
        plates = [(box, pixels, (128, 128)), (beside, shown[y0:y1, x0:x1], (128, 128))]
        v = verdict(self.native, shown, *labels_frame(self.native.shape, plates))
        self.assertEqual(v.shows, [])
        self.assertEqual([round(b[0]) for b, _ in v.nothing], [round(beside[0])])

    def test_of_two_labels_touching_one_caption_the_lesser_is_over_nothing(self):
        middle = (TEXT['left'] + TEXT['right']) / 2
        left, right = app_box(), app_box()
        left[2], right[0] = middle + 4, middle + 8
        shown = cover.erased(cover.erased(self.native, left), right)
        plates = []
        for box in (left, right):
            x0, y0, x1, y1 = cover.px(box, shown.shape)
            plates.append((box, shown[y0:y1, x0:x1], (128, 128)))
        v = verdict(self.native, shown, *labels_frame(self.native.shape, plates))
        self.assertEqual([round(b[0]) for b, _ in v.nothing], [round(right[0])])

    def test_one_label_over_two_captions_fails(self):
        one = FIXTURE[:, :int(90 * S)]
        native = wide(np.hstack([one, one]))
        found = search(native)
        self.assertEqual(len(found), 2)
        box = [found[0].box[0] - 12.75, TEXT['baseline'] - 17, found[1].box[2] + 12.75, TEXT['baseline'] + 7]
        shown = cover.erased(native, box)
        x0, y0, x1, y1 = cover.px(box, native.shape)
        v = verdict(native, shown, *labels_frame(native.shape, [(box, shown[y0:y1, x0:x1], (128, 128))]))
        self.assertEqual(v.shows, [])
        self.assertEqual([n for _, n in v.doubled], [2])

    def test_a_short_frame_records_no_label_over_nothing_but_the_rest(self):
        box = [10, 30, 40, 44]
        luma, colour = labels_frame(self.native.shape, [(box, np.full((28, 60), 200, np.uint8), (128, 128))])
        labels, ink = cover.drawn_labels(luma, colour)
        self.assertEqual(len(cover.judge(self.native, self.native.copy(), [], labels, ink).nothing), 1)
        self.assertEqual(cover.judge(self.native, self.native.copy(), [], labels, ink, short=True).nothing, [])
        one = FIXTURE[:, :int(90 * S)]
        native = wide(np.hstack([one, one]))
        found = search(native)
        over = [found[0].box[0] - 12.75, TEXT['baseline'] - 17, found[1].box[2] + 12.75, TEXT['baseline'] + 7]
        shown = cover.erased(native, over)
        x0, y0, x1, y1 = cover.px(over, native.shape)
        labels, ink = cover.drawn_labels(*labels_frame(native.shape, [(over, shown[y0:y1, x0:x1], (128, 128))]))
        self.assertEqual(len(cover.judge(native, shown, found, labels, ink, short=True).doubled), 1)

    def test_the_cursor_never_excuses_a_label_over_nothing(self):

        box = [10, 30, 40, 44]
        luma, colour = labels_frame(self.native.shape, [(box, np.full((28, 60), 200, np.uint8), (128, 128))])
        labels, ink = cover.drawn_labels(luma, colour)
        v = cover.judge(self.native, self.native.copy(), [], labels, ink, cursor=[5, 25, 45, 46])
        self.assertEqual([b for b, _ in v.nothing], [labels[0].box])

    def test_the_label_overlapping_a_caption_most_is_its_cover(self):
        caption = cover.Caption([604, 15, 665, 28])
        labels = [cover.Label([590, 10, 610, 30]), cover.Label([603, 13, 667, 30])]
        self.assertEqual(cover.covers([caption], labels), [1])


class Place(unittest.TestCase):
    def setUp(self):
        self.native, self.text = centred()
        self.middle = ((self.text['left'] + self.text['right']) / 2, (self.text['top'] + self.text['bottom']) / 2)

    def box(self, name_pt=0.0, **change):
        return app_box(name_pt, text=self.text, **change)

    def centred_box(self, half_width, height, down=0.0):
        """A box on the caption's ink centre across, its centre `down` from the ink's."""
        mx, my = self.middle
        return [mx - half_width, my + down - height / 2, mx + half_width, my + down + height / 2]

    def judged(self, box, uv=(128, 128), **name):
        shown, pixels = app_plate(self.native, box, text=self.text, **name)
        return verdict(self.native, shown, *labels_frame(self.native.shape, [(box, pixels, uv)]))

    def test_a_long_name_centred_on_its_caption_passes(self):
        self.assertFalse(self.judged(self.box(150), name_pt=150).failed)

    def test_a_long_name_off_its_captions_centre_is_off_its_place(self):
        v = self.judged(self.box(150, shift=(5, 0)), name_pt=150)
        self.assertEqual((v.shows, v.oversized), ([], []))
        self.assertAlmostEqual(v.misplaced[0][1][0], 4, delta=0.6)  # 5pt off, 4 past the tolerance

    def test_a_plate_moved_past_the_tolerance_across_is_off_its_place(self):
        for shift in (1.5, -1.5, 3):
            self.assertEqual(len(self.judged(self.box(shift=(shift, 0))).misplaced), 1, shift)

    def test_a_plate_moved_by_the_tolerance_passes(self):
        for shift in ((0.5, 0), (0, 0.5), (0, -0.5)):
            self.assertFalse(self.judged(self.box(shift=shift)).failed, shift)

    def test_at_rest_a_label_may_sit_from_3_5pt_above_its_captions_ink_centre_to_0_5pt_below(self):
        for down in (-3.0, -1.5, 0.0):
            self.assertFalse(self.judged(self.centred_box(45, 24, down)).failed, down)
        for down, past in ((-4.5, 1.0), (1.5, 1.0)):
            v = self.judged(self.centred_box(45, 24, down))
            self.assertEqual(v.oversized, [], down)
            self.assertAlmostEqual(v.misplaced[0][1][1], past, delta=0.3)

    def test_the_spaces_colours_box_4pt_low_is_off_its_place(self):
        mx = self.middle[0]
        box = [mx - 38.5, -32.5 + 53 + 4 - 10, mx + 38.5, -32.5 + 53 + 4 + 10]
        v = self.judged(box, uv=(90, 170))
        self.assertEqual((v.shows, v.oversized, len(v.misplaced)), ([], [], 1))

    def test_the_spaces_colours_box_27_draws_passes(self):
        # LabelLayer's box: 20pt tall, its centre 53pt below the AX button's centre, -32.5 in the names row
        # (WindowManagerGeometry.captionDrop); 77pt wide over "Desktop 3", on a space's colour.
        mx = self.middle[0]
        box = [mx - 38.5, -32.5 + 53 - 10, mx + 38.5, -32.5 + 53 + 10]
        self.assertFalse(self.judged(box, uv=(90, 170)).failed)

    def test_27s_own_pill_passes(self):
        self.assertFalse(self.judged([self.box()[0], self.text['baseline'] - 18, self.box()[2],
                                      self.text['baseline'] + 6]).failed)

    def test_a_plate_the_app_draws_without_a_strip_2px_bigger_all_round_passes(self):
        self.assertFalse(self.judged(self.box(strip=False)).failed)

    def test_a_plate_3pt_wider_each_side_is_too_big(self):
        v = self.judged(self.box(widen=(3, 0)))
        self.assertEqual(v.misplaced, [])
        self.assertAlmostEqual(v.oversized[0][1], 2.75, delta=0.6)  # 11.5 + 1.25 + 3 past the ink, less 13

    def test_a_plate_6pt_taller_each_way_is_too_big(self):
        self.assertEqual(len(self.judged(self.box(widen=(0, 6))).oversized), 1)

    def test_from_the_films_difference_only_its_place_across_is_judged(self):
        caption = cover.Caption([100, 15, 160, 28])  # its centre 21.5 down: a label may sit from 18 to 22
        self.assertEqual(cover.offset([97, 2, 167, 24], caption, plates=False), (1.0, None))
        self.assertEqual(cover.offset([97, 2, 167, 24], caption, plates=True), (1.0, 5.0))

    def test_a_plate_cut_off_by_the_top_of_the_screen_is_placed_by_its_centre(self):
        caption = cover.Caption([100, 0, 160, 9])  # cut off too
        self.assertEqual(cover.offset([87, 0, 173, 7], caption), (0.0, 0.0))

    def test_a_crossfades_label_may_sit_anywhere_between_its_parts_centres(self):
        names, thumbnail = cover.Caption([600, 15, 660, 28]), cover.Caption([600, 19, 650, 30])
        caption = cover.merge([names, thumbnail])[0]  # centres 625-630 across, 21.5-24.5 down: 624-631, 18-25 ok
        self.assertEqual(cover.offset([585, 13, 669, 33], caption), (0.0, 0.0))
        self.assertEqual(cover.offset([589, 13, 669, 31], caption), (0.0, 0.0))
        self.assertEqual(cover.offset([590, 3, 680, 27], caption), (4.0, 3.0))
        self.assertEqual(cover.offset([575, 14, 665, 40], caption), (4.0, 2.0))

    def test_in_motion_a_label_keeps_to_where_it_sat_at_rest_within_the_tolerance(self):
        caption = cover.Caption([100, 15, 160, 28])  # centre (130, 21.5)
        self.assertEqual(cover.offset([88, 6, 172, 31], caption, expected=(0.0, -3.0)), (0.0, 0.0))
        self.assertEqual(cover.offset([88, 5, 172, 30], caption, expected=(0.0, -1.5)), (0.0, 1.5))

        self.assertEqual(cover.offset([91, 8, 175, 31], caption, expected=(0.0, -1.5)), (2.0, 0.0))

    def test_where_the_cursor_touches_the_caption_its_place_across_is_not_judged(self):
        box = self.box(shift=(5, 0))
        shown, luma, colour = plated(self.native, box, text=self.text)
        labels, ink = cover.drawn_labels(luma, colour)
        touching = [self.text['right'] - 2, 20, self.text['right'] + 18, 48]
        apart = [self.text['right'] + 30, 20, self.text['right'] + 50, 48]
        caption = search(self.native)
        self.assertEqual(cover.judge(self.native, shown, caption, labels, ink, touching).misplaced, [])
        self.assertEqual(len(cover.judge(self.native, shown, caption, labels, ink, apart).misplaced), 1)
        self.assertEqual(cover.offset(box, caption[0], touching)[0], None)

    def test_a_label_whose_place_is_left_unjudged_is_still_judged_for_the_rest(self):
        shown, luma, colour = plated(self.native, self.box(150, shift=(5, 0)), text=self.text, name_pt=150)
        labels, ink = cover.drawn_labels(luma, colour)
        v = cover.judge(self.native, shown, search(self.native), labels, ink, placed=False)
        self.assertFalse(v.failed)
        bare = cover.judge(self.native, self.native.copy(), search(self.native), [], placed=False)
        self.assertEqual([out for _, out in bare.shows], [math.inf])
        box = self.box(shift=(5, 0))
        shown = self.native.copy()
        x0, y0, x1, y1 = cover.px(box, shown.shape)
        shown[y0:y1, x0:x1] = (shown[y0:y1, x0:x1].astype(int) + 200) // 2
        half = np.full((y1 - y0, x1 - x0), (MAGENTA[0] + 200) // 2, np.uint8)
        labels, ink = cover.drawn_labels(*labels_frame(self.native.shape, [(box, half, (128, 128))]))
        v = cover.judge(self.native, shown, search(self.native), labels, ink, placed=False)
        self.assertEqual((len(v.shows), v.misplaced), (1, []))  # half-transparent: it shows


class LabelsFilm(unittest.TestCase):
    def setUp(self):
        self.native = wide(FIXTURE)

    def arrow(self):
        """A labels.mov frame holding only the cursor: white, outlined black, its tip at the hot spot, (30, 10)."""
        luma, colour = labels_frame(self.native.shape, [])
        tip = (int(30 * S), int(10 * S))
        for row in range(44):
            luma[tip[1] + row, tip[0]:tip[0] + row // 2 + 1] = 255
            luma[tip[1] + row, tip[0] + row // 2 + 1] = 0
        return luma, colour

    def test_the_cursor_is_no_label(self):
        luma, colour = self.arrow()
        self.assertEqual(len(cover.drawn_labels(luma, colour)[0]), 1)
        self.assertEqual(cover.drawn_labels(luma, colour, cursor=[26, 6, 46, 34])[0], [])

    def test_the_cursor_is_left_out_of_labels_mov_only_where_it_may_be_filmed(self):
        luma, colour = self.arrow()
        run = mock.Mock()
        run.film.return_value, run.chroma.return_value = luma[None], colour[None]
        cursor = [26, 6, 46, 34]
        self.assertEqual(cover.film_labels(run, masked=True)({'labels': 0}, cursor)[0], [])
        self.assertEqual(len(cover.film_labels(run, masked=False)({'labels': 0}, cursor)[0]), 1)

    def test_a_name_seen_only_in_colour_is_spacemans_ink(self):
        native, text = centred()
        box = app_box(150, text=text)
        shown = cover.erased(native, box)
        x0, y0, x1, y1 = cover.px(box, native.shape)
        luma, colour = labels_frame(native.shape, [(box, shown[y0:y1, x0:x1].copy(), (128, 128))])
        centre = (x0 + x1) // 4
        colour[0, int(16 * S) // 2:int(26 * S) // 2, centre - int(75 * S) // 2:centre + int(75 * S) // 2:2] = 60
        labels, ink = cover.drawn_labels(luma, colour)
        self.assertGreater(labels[0].ink[2] - labels[0].ink[0], 140)
        self.assertFalse(cover.judge(native, shown, search(native), labels, ink).failed)

    def test_a_colour_plate_10pt_too_wide_each_side_on_odd_pixels_in_4_2_0_is_too_big(self):
        # Its edges in the middle of a 2x2 colour sample, which mixes the plate's colour with magenta's. On a
        # space's colour as dark as magenta, the edges are seen in colour alone, so the part takes in the mixed
        # sample's magenta pixel too; a pixel in, the mix stands out from the plate's row, and counted as ink would
        # make the ink as wide as the plate.
        native, text = centred()
        box = app_box(30, widen=(10, 0), text=text)
        box = [math.floor(v * S / 2) * 2 / S + 0.5 for v in box]
        self.assertEqual([v % 2 for v in cover.px(box, native.shape)], [1, 1, 1, 1])
        shown, pixels = app_plate(native, box, name_pt=30, text=text)
        pixels = np.where(pixels > 200, pixels, MAGENTA[0] + 13).astype(np.uint8)
        labels, ink = cover.drawn_labels(*labels_frame_420(native.shape, [(box, pixels, (90, 170))]))
        self.assertLess(labels[0].ink[2] - labels[0].ink[0], 40)
        self.assertEqual(len(cover.judge(native, shown, search(native), labels, ink).oversized), 1)

    def test_the_apps_colour_plate_in_4_2_0_passes(self):
        native, text = centred()
        box = app_box(text=text)
        shown, pixels = app_plate(native, box, text=text)
        labels, ink = cover.drawn_labels(*labels_frame_420(native.shape, [(box, pixels, (90, 170))]))
        self.assertFalse(cover.judge(native, shown, search(native), labels, ink).failed)

    def test_pale_capsules_8pt_too_wide_each_side_are_too_big_and_the_apps_width_isnt(self):
        # Rounded ends, antialiased: along their curves the plate's edge stands out in luma for more than a pixel.
        native, text = centred()
        mid = (text['left'] + text['right']) / 2
        for name, fill in (('yellow', (200, 60, 140)), ('light green', (200, 100, 100)),
                           ('light blue', (190, 150, 100))):
            for widen, too_big in ((8, 1), (0, 0)):
                for nudge in (0, 0.25, 0.5, 0.75):
                    half = (text['right'] - text['left']) / 2 + 12.75 + widen
                    box = [mid - half + nudge, text['baseline'] - 17, mid + half + nudge, text['baseline'] + 7]
                    labels, ink = cover.drawn_labels(*capsule(native.shape, box, fill, (mid - 15, mid + 15, text)))
                    v = cover.judge(native, cover.erased(native, box), search(native), labels, ink)
                    self.assertEqual(len(v.oversized), too_big, (name, widen, nudge))

    def test_a_run_whose_log_says_labels_mov_has_no_cursor_has_none_masked(self):
        folder, run = run_from([(1.0, 'labels cursor: off')])
        self.addCleanup(folder.cleanup)
        self.assertFalse(cover.cursor_in_labels(run))
        older, run = run_from([(1.0, 'labels filming 5120x400 px')])
        self.addCleanup(older.cleanup)
        self.assertTrue(cover.cursor_in_labels(run))

    def test_a_plates_antialiased_edge_is_not_spacemans_ink(self):
        box = app_box(widen=(3, 0))
        shown, _ = app_plate(self.native, box)
        x0, y0, x1, y1 = cover.px(box, self.native.shape)
        pixels = np.full((y1 - y0, x1 - x0), 200, np.uint8)
        pixels[:, [0, -1]] = (MAGENTA[0] + 200) // 2
        pixels[[0, -1], :] = (MAGENTA[0] + 200) // 2
        labels, ink = cover.drawn_labels(*labels_frame(self.native.shape, [(box, pixels, (128, 128))]))
        self.assertIsNone(labels[0].ink)
        self.assertEqual(len(cover.judge(self.native, shown, search(self.native), labels, ink).oversized), 1)


class StaleLabels(unittest.TestCase):
    """labels.mov with no new frame as the bar moves, through a leave after a hover, as `check` judges it."""

    def setUp(self):
        self.native, self.text = centred()
        self.box = app_box(text=self.text)

    def films(self, shift, label_at, labels_at):
        """The native frame with its caption moved `shift` points across; the shown frame with the app's label
        `label_at` across from its place; and the labels.mov frame with it `labels_at` across."""
        def moved(pt):
            return [self.box[0] + pt, self.box[1], self.box[2] + pt, self.box[3]]
        native = np.roll(self.native, int(round(shift * S)), axis=1)
        text = dict(self.text, left=self.text['left'] + shift, right=self.text['right'] + shift)
        shown, pixels = app_plate(native, moved(label_at), text=text)  # the same window in both films
        return native, shown, labels_frame(native.shape, [(moved(labels_at), pixels, (128, 128))])

    def refresh(self, k, phase, shift, label_at, labels_at, stale):
        native, shown, (luma, colour) = self.films(shift, label_at, labels_at)
        locate = stale and (lambda: cover.located(shown, grey(shown.shape), luma, colour))
        labels, ink, placed = cover.where_held(*cover.drawn_labels(luma, colour), locate)
        found = search(native)
        v = cover.judge(native, shown, found, labels, ink, placed=placed and phase not in cover.MOVING)
        return cover.Refresh(k / 60, phase, {}, True, found, [label.box for label in labels], v, placed=placed,
                             span=1.0 if phase in cover.MOVING else None)

    def leave(self, moves):
        """A hover of four refreshes, then a leave of one refresh per (shift, label_at, labels_at, stale) in
        `moves`: its verdict."""
        refreshes = [self.refresh(k, 'hover', 0, 0, 0, False) for k in range(4)]
        refreshes += [self.refresh(4 + k, 'leave', *move) for k, move in enumerate(moves)]
        cover.place_in_motion(refreshes)
        return cover.phase_verdict('leave', cover.span_verdicts(refreshes, cover.failing_spans(refreshes, 60)))

    def test_a_plate_with_nothing_to_place_it_by_is_held_where_it_is(self):
        shown, box = band(), [130, 8, 230, 32]  # the band's own pixels, matching it anywhere
        x0, y0, x1, y1 = cover.px(box, shown.shape)
        luma, colour = labels_frame(shown.shape, [(box, shown[y0:y1, x0:x1], (128, 128))])
        self.assertEqual(cover.located(shown, grey(shown.shape), luma, colour), [(0, 0)])

    def test_the_shown_films_cursor_over_a_label_is_left_out(self):
        _, shown, (luma, colour) = self.films(0, 0, 0)
        cursor = [self.box[0] + 10, self.box[1] - 4, self.box[0] + 30, self.box[1] + 24]
        x0, y0, x1, y1 = cover.px(cursor, shown.shape)
        shown[y0:y1, x0:x1] = 255
        self.assertIsNone(cover.located(shown, grey(shown.shape), luma, colour))
        self.assertEqual(cover.located(shown, grey(shown.shape), luma, colour, cursor), [(0, 0)])

    def test_labels_found_nowhere_leave_the_refresh_unjudged(self):
        _, _, (luma, colour) = self.films(0, 0, 0)
        labels, ink = cover.drawn_labels(luma, colour)
        self.assertIsNone(cover.where_held(labels, ink, lambda: None)[2])
        self.assertIs(cover.where_held(labels, ink, lambda: [(0, 0)])[2], True)
        self.assertIs(cover.where_held(labels, ink, lambda: [(2, 0)])[2], False)

    def test_a_label_is_found_in_the_shown_frame_where_it_moved_to(self):
        _, shown, (luma, colour) = self.films(0, 0, 0)
        self.assertEqual(cover.located(shown, grey(shown.shape), luma, colour), [(0, 0)])
        for at in (1.5, -6, 11.5):
            _, moved, _ = self.films(0, at, 0)
            self.assertEqual(cover.located(moved, grey(shown.shape), luma, colour), [(int(at * S), 0)], at)
        _, far, _ = self.films(0, 40, 0)
        self.assertIsNone(cover.located(far, grey(shown.shape), luma, colour))

    def test_a_label_moved_takes_its_box_and_ink_along(self):
        _, _, (luma, colour) = self.films(0, 0, 0)
        labels, ink = cover.drawn_labels(luma, colour)
        moved, moved_ink = cover.relocated(labels, ink, [(6, -2)])
        self.assertEqual(moved[0].box, [labels[0].box[0] + 3, labels[0].box[1] - 1, labels[0].box[2] + 3,
                                        labels[0].box[3] - 1])
        self.assertEqual(moved_ink.sum(), ink.sum())
        self.assertTrue(np.array_equal(moved_ink[:-2, 6:], ink[2:, :-6]))

    def test_a_label_frozen_through_a_leave_fails(self):
        # The slide-back's last 12pt over 18 refreshes, the label left where it was: labels.mov has nothing new.
        self.assertEqual(self.leave([(round(12 * k / 18 * 2) / 2, 0, 0, True) for k in range(1, 19)]), 'FAIL')

    def test_a_label_redrawn_every_other_refresh_fails(self):
        moves = [(1.5 * k, 1.5 * (k - k % 2), 1.5 * (k - k % 2), k % 2 == 1) for k in range(1, 13)]
        self.assertEqual(self.leave(moves), 'FAIL')

    def test_a_label_following_its_caption_with_one_labels_frame_missed_passes(self):
        moves = [(1.5 * k, 1.5 * k, 1.5 * (k - (k == 5)), k == 5) for k in range(1, 13)]
        self.assertEqual(self.leave(moves), 'pass')

    def test_where_labels_mov_missed_the_frame_its_labels_are_judged_where_shown_has_them(self):
        native, shown, (luma, colour) = self.films(8, 8, 0)
        labels, ink = cover.drawn_labels(luma, colour)
        stale = cover.judge(native, shown, search(native), labels, ink, placed=False)
        self.assertTrue(stale.shows and stale.oversized)  # its name read as the caption's ink, its box too far
        moved = cover.relocated(labels, ink, cover.located(shown, grey(shown.shape), luma, colour))
        self.assertFalse(cover.judge(native, shown, search(native), *moved, placed=False).failed)

    def test_a_labels_mov_stuck_through_a_leave_is_not_judged(self):

        self.assertEqual(self.leave([(1.5 * k, 1.5 * k, 0, True) for k in range(1, 13)]), 'not judged')


class Motion(unittest.TestCase):
    """Labels in motion against where they sat in the adjoining rest (`place_in_motion`), on boxes alone."""
    caption = [100, 16, 160, 28.5]  # its centre down 22.25
    rest_dy = -1.6  # the spaces' colours box's centre against the names row's ink centre, from r1

    def refresh(self, k, phase, rise, lag=0.0, label_dy=None, clip=False):
        """A refresh with the caption `rise` points up, and a 20pt label `lag` points behind it (lower)."""
        c = [self.caption[0], self.caption[1] - rise, self.caption[2], self.caption[3] - rise]
        cy = (c[1] + c[3]) / 2 + (self.rest_dy if label_dy is None else label_dy) + lag
        box = [91.5, cy - 10, 168.5, cy + 10]
        if clip:
            c[1], box[1] = max(c[1], 0.0), max(box[1], 0.0)
        return cover.Refresh(k / 60, phase, {}, True, [cover.Caption(c)], [box],
                             span=1.0 if phase in cover.MOVING else None)

    def verdict(self, close, rest=True):
        refreshes = [self.refresh(k, 'rest', 0) for k in range(5)] if rest else []
        refreshes += [self.refresh(5 + k, 'close', *move) for k, move in enumerate(close)]
        cover.place_in_motion(refreshes)
        return cover.phase_verdict('close', cover.span_verdicts(refreshes, cover.failing_spans(refreshes, 60)))

    def test_a_label_half_a_refresh_late_in_the_names_rows_close_fails(self):
        rises, close, at = (3.5, 6.0, 6.7, 6.3, 5.3, 4.2, 3.5, 2.5), [], 0.0
        for rise in rises:
            at += rise
            close.append((at, rise / 2))
        self.assertEqual(self.verdict(close), 'FAIL')
        self.assertEqual(self.verdict([(at, 0.0) for at, _ in close]), 'pass')

    def test_a_label_off_where_it_sat_at_rest_fails_in_motion_though_the_resting_window_would_pass_it(self):
        close = [(k, 0.0, self.rest_dy - 1.5) for k in range(1, 6)]
        self.assertEqual(self.verdict(close), 'FAIL')
        self.assertEqual(self.verdict(close, rest=False), 'pass')

    def test_a_correct_label_cut_off_by_the_top_of_the_screen_passes(self):
        self.assertEqual(self.verdict([(k, 0.0, None, True) for k in (12, 16, 20, 24, 26)]), 'pass')

    def test_the_rest_offset_is_the_median_of_the_pairs_it_can_follow(self):
        rest = [self.refresh(k, 'rest', 0, 5.0 if k < 2 else 0.0) for k in range(4)] + [self.refresh(4, 'rest', 0, 3)]
        rest[0].cursor = [95, 10, 115, 38]  # on the caption: left out
        rest[1].placed = False
        for got, want in zip(cover.rest_offset(rest), (0.0, self.rest_dy)):
            self.assertAlmostEqual(got, want)


class CheckRun(unittest.TestCase):
    """`check` end to end on a made-up run: the names row at rest, then a close in which its caption rises 1pt a
    refresh, filmed in three films, labels.mov with no frame after the rest."""

    def films(self, follows):
        """The run, its films patched in, and what `check` makes of it; the shown film's label follows the caption
        where `follows`, and stays where it was otherwise."""
        frame, text = centred()
        frame = np.vstack([frame, np.repeat(frame[-1:], 400 - frame.shape[0], axis=0)])
        box = app_box(text=text)
        _, pixels = app_plate(frame, box, text=text)  # the label's window, the same throughout
        log, native, shown = [(1.0, 'p 1280 800'), (1.0, 'bar closed')], [], []
        log.append((1.2, f'bar 1 Desktop_1@{(text["left"] + text["right"]) / 2},-32.5,190,129'))
        times = [1.8 + k / 60 for k in range(5)] + [2.0 + k / 60 for k in range(6)]
        for k, t in enumerate(times):
            rise = max(k - 4, 0)
            moved = np.roll(frame, -int(rise * S), axis=0)
            x0, y0, x1, y1 = cover.px([box[0], box[1] - rise, box[2], box[3] - rise] if follows else box, frame.shape)
            plate = moved.copy()
            plate[y0:y1, x0:x1] = pixels
            native.append(moved)
            shown.append(plate)
            log += [(t, f'native frame {k}'), (t, f'shown frame {k}')]
        labels = labels_frame(frame.shape, [(box, pixels, (128, 128))])
        log += [(1.8, 'labels frame 0'), (1.99, 'bar closed'), (2.2, 'native stopping'), (2.2, 'shown stopping'),
                (2.2, 'labels stopping')]
        folder, run = run_from(sorted(log, key=lambda line: line[0]))
        self.addCleanup(folder.cleanup)
        films = {'native': np.stack(native), 'shown': np.stack(shown), 'labels': labels[0][None]}
        colours = {'native': np.stack([grey(frame.shape)] * len(times)), 'shown': np.stack([grey(frame.shape)] *
                   len(times)), 'labels': labels[1][None]}
        with mock.patch.object(run, 'film', side_effect=films.get), \
                mock.patch.object(run, 'chroma', side_effect=colours.get):
            out, _ = cover.check(run, [WORD])
        return cover.span_verdicts(out, cover.failing_spans(out, 60))

    def test_a_label_frozen_through_a_close_fails_by_its_place(self):
        verdicts = self.films(follows=False)
        self.assertEqual(cover.phase_verdict('close', verdicts), 'FAIL')
        self.assertEqual(cover.phase_verdict('rest', verdicts), 'pass')

    def test_labels_mov_stuck_through_a_close_while_the_label_follows_is_not_judged(self):
        verdicts = self.films(follows=True)
        self.assertEqual(cover.phase_verdict('close', verdicts), 'not judged')
        self.assertEqual(cover.phase_verdict('rest', verdicts), 'pass')


class Cursor(unittest.TestCase):
    def test_the_cursor_box_is_in_points_left_top_right_bottom(self):
        run = mock.Mock()
        run.pointer_at.return_value = (1.0, 100, 20)
        self.assertEqual(cover.cursor_box(run, 1.0), [96, 16, 116, 44])


class Timing(unittest.TestCase):
    @staticmethod
    def refreshes(pattern, phases=None, times=None):
        """A refresh per character, at 60 Hz unless `times` says: x fails, . passes, ? can't be judged."""
        out = []
        for k, (c, phase) in enumerate(zip(pattern, phases or ['rest'] * len(pattern))):
            out.append(cover.Refresh(times[k] if times else k / 60, phase, {}, judged=c != '?',
                                     verdict=failing() if c == 'x' else None))
        return out

    def failing(self, pattern, phases=None, times=None):
        return {phase for phase, _ in cover.failing_spans(self.refreshes(pattern, phases, times), 60)}

    def test_a_failure_of_one_refresh_passes(self):
        self.assertEqual(self.failing('...x...'), set())

    def test_a_failure_of_two_refreshes_fails(self):
        self.assertEqual(self.failing('...xx..'), {'rest'})

    def test_a_failure_left_on_screen_for_two_refreshes_fails(self):
        self.assertEqual(self.failing('.x.', times=[0, 1 / 60, 3 / 60]), {'rest'})

    def test_two_failing_refreshes_in_three_fail(self):
        self.assertEqual(self.failing('..x.x..'), {'rest'})

    def test_failures_further_apart_pass(self):
        self.assertEqual(self.failing('.x..x..'), set())

    def test_a_run_across_a_phase_edge_fails_both_phases(self):
        self.assertEqual(self.failing('.xx.', ['grow', 'grow', 'hover', 'hover']), {'grow', 'hover'})

    def test_a_refresh_not_judged_carries_a_run_on(self):
        self.assertEqual([len(r) for r in cover.failure_runs(self.refreshes('.x?x.'))], [3])
        self.assertEqual(self.failing('.x?..'), {'rest'})

    def test_a_refresh_not_judged_starts_no_run(self):
        self.assertEqual(self.failing('.?.?.'), set())

    def test_a_short_refresh_carries_a_run_on(self):
        refreshes = self.refreshes('.x..')
        refreshes[2].short = True
        self.assertEqual([len(r) for r in cover.failure_runs(refreshes)], [2])

    def test_a_run_fails_only_the_spans_it_touches(self):
        refreshes = self.refreshes('.xx...', ['close'] * 6)
        for k, r in enumerate(refreshes):
            r.span = 1.0 if k < 3 else 2.0
        self.assertEqual(set(cover.failing_spans(refreshes, 60)), {('close', 1.0)})


class Verdicts(unittest.TestCase):
    @staticmethod
    def refreshes(pattern, phase='rest', start=0.0, span=None):
        """A refresh per character at 60 Hz: ? can't be judged, s is short, - has its place unjudged, . passes."""
        return [cover.Refresh(start + k / 60, phase, {}, judged=c != '?', short=c == 's', placed=c != '-',
                              span=span) for k, c in enumerate(pattern)]

    def verdict(self, refreshes, phase='rest'):
        return cover.phase_verdict(phase, cover.span_verdicts(refreshes, cover.failing_spans(refreshes, 60)))

    def test_a_span_with_nothing_judged_is_not_judged(self):
        self.assertEqual(self.verdict(self.refreshes('???')), 'not judged')

    def test_a_span_is_not_judged_for_fewer_than_3_unjudged_nor_for_a_fifth_or_less(self):
        self.assertEqual(self.verdict(self.refreshes('?')), 'pass')
        self.assertEqual(self.verdict(self.refreshes('s?.')), 'pass')
        self.assertEqual(self.verdict(self.refreshes('s??.')), 'not judged')
        self.assertEqual(self.verdict(self.refreshes('s??' + '.' * 12)), 'pass')

    def test_place_unjudged_twice_running_counts_as_unjudged_and_once_doesnt(self):
        self.assertEqual(self.verdict(self.refreshes('.-.-.-.-..')), 'pass')
        self.assertEqual(self.verdict(self.refreshes('..--.--...')), 'not judged')
        self.assertEqual(cover.missed(self.refreshes('.-.--?---')), 5)

    def test_a_span_more_than_a_fifth_unjudged_or_short_is_not_judged(self):
        self.assertEqual(self.verdict(self.refreshes('????......')), 'not judged')
        self.assertEqual(self.verdict(self.refreshes('ss?.......')), 'not judged')
        self.assertEqual(self.verdict(self.refreshes('?s........')), 'pass')

    def test_ten_closes_one_wholly_unjudged_are_not_judged(self):
        refreshes = []
        for k in range(10):
            refreshes += self.refreshes('?' * 12 if k == 3 else '.' * 12, 'close', 100 + k, span=100 + k)
            refreshes += self.refreshes('.' * 30, 'closed', 100.5 + k)
        self.assertEqual(self.verdict(refreshes, 'close'), 'not judged')
        self.assertEqual(self.verdict(refreshes, 'closed'), 'pass')
        self.assertEqual(cover.run_verdict(['not judged', 'pass']), 'NO VERDICT')

    def test_each_unbroken_stretch_of_a_resting_phase_is_a_span(self):
        refreshes = (self.refreshes('..', 'rest') + self.refreshes('.', 'grow', 1, span=1)
                     + self.refreshes('..', 'rest', 2) + self.refreshes('.', 'grow', 3, span=1))
        self.assertEqual(cover.spans(refreshes), [('rest', 0), ('rest', 0), ('grow', 1), ('rest', 2), ('rest', 2),
                                                  ('grow', 1)])

    def test_a_failing_span_fails_its_phase_whatever_its_others(self):
        why = {('rest', 0): ['a run'], ('rest', 5): []}
        self.assertEqual(cover.phase_verdict('rest', {('rest', 0): 'FAIL', ('rest', 5): 'not judged'}), 'FAIL')
        self.assertEqual(cover.span_verdicts(self.refreshes('...'), why), {('rest', 0): 'FAIL'})

    def test_a_run_passes_only_if_every_phase_passes(self):
        self.assertEqual(cover.run_verdict(['pass', 'pass']), 'PASS')
        self.assertEqual(cover.run_verdict(['pass', 'not judged']), 'NO VERDICT')
        self.assertEqual(cover.run_verdict([]), 'NO VERDICT')
        self.assertEqual(cover.run_verdict(['not judged', 'FAIL']), 'FAIL')

    def test_a_check_of_part_of_a_run_says_so(self):
        self.assertEqual(cover.run_verdict(['pass'], '--phase close'), 'PASS (partial: --phase close)')
        args = argparse.Namespace(phase=None, start=10.5, end=math.inf)
        self.assertEqual(cover.partial(args), '--from 10.5')
        self.assertIsNone(cover.partial(argparse.Namespace(phase=None, start=-math.inf, end=math.inf)))


def run_from(log):
    folder = tempfile.TemporaryDirectory()
    with open(os.path.join(folder.name, 'log.txt'), 'w') as out:
        out.writelines(f'{t:.6f} {line}\n' for t, line in log)
    return folder, mc27.Run(folder.name)


class Refreshes(unittest.TestCase):
    def setUp(self):
        folder, self.run = run_from([
            (1.0, 'native frame 0'), (1.0, 'shown frame 0'),
            (1.0333, 'native frame 1'),
            (1.05, 'shown frame 1'),
            (1.0667, 'native backlog full at 120: dropped a complete frame'),
            (1.0834, 'native frame 2'), (1.0834, 'shown frame 2'),
            (1.1, 'shown frame 3'),
            (1.12, 'native stopping'),
            (1.13, 'shown frame 4'),
            (1.14, 'shown stopping'),
        ])
        self.addCleanup(folder.cleanup)

    def judged(self, run, films=('native', 'shown'), **span):
        return [ok for _, _, ok in cover.refreshes(run, films, **span)]

    def test_each_film_shows_its_latest_frame_at_or_before_each_refresh(self):
        got = [(round(t, 4), frames['native'], frames['shown']) for t, frames, _ in
               cover.refreshes(self.run, ('native', 'shown'))]
        self.assertEqual(got, [(1.0, 0, 0), (1.0333, 1, 0), (1.05, 1, 1), (1.0834, 2, 2), (1.1, 2, 3), (1.13, 2, 4)])

    def test_a_refresh_after_a_dropped_frame_is_not_judged(self):
        self.assertEqual(self.judged(self.run)[:5], [True, True, True, False, True])

    def test_a_drop_before_the_span_checked_leaves_its_first_refresh_judged(self):
        self.assertEqual(self.judged(self.run, start=1.07)[:2], [True, True])

    def test_a_refresh_after_a_film_began_to_stop_is_not_judged(self):
        self.assertFalse(self.judged(self.run)[-1])

    def test_without_its_stop_logged_a_film_stops_after_its_last_frame(self):
        folder, run = run_from([(1.0, 'native frame 0'), (1.0, 'shown frame 0'), (1.02, 'shown frame 1')])
        self.addCleanup(folder.cleanup)
        self.assertEqual(self.judged(run), [True, False])

    def test_a_refresh_a_film_has_no_frame_for_yet_is_not_judged(self):
        folder, run = run_from([(1.0, 'native frame 0'), (1.02, 'shown frame 0'), (1.1, 'native stopping'),
                                (1.1, 'shown stopping')])
        self.addCleanup(folder.cleanup)
        self.assertEqual(self.judged(run), [False, True])

    def labels_run(self, *extra):
        folder, run = run_from([(1.0, 'native frame 0'), (1.0, 'shown frame 0'), (1.0, 'labels frame 0'),
                                (1.02, 'native frame 1'), (1.02, 'shown frame 1'), (1.02, 'labels frame 1'),
                                (1.04, 'native frame 2'), (1.04, 'shown frame 2'), (1.04, 'labels frame 2'),
                                (1.1, 'native stopping'), (1.1, 'shown stopping'), (1.1, 'labels stopping'),
                                *extra])
        self.addCleanup(folder.cleanup)
        return run

    def test_a_run_with_labels_mov_is_judged_on_it(self):
        self.assertEqual(cover.films_of(self.labels_run()), ('native', 'shown', 'labels'))
        self.assertEqual(cover.films_of(self.run), ('native', 'shown'))

    def test_a_dropped_or_stopped_labels_frame_leaves_its_refresh_unjudged(self):
        films = ('native', 'shown', 'labels')
        self.assertEqual(self.judged(self.labels_run((1.01, 'labels backlog full at 120: dropped a complete frame')),
                                     films), [True, False, True])
        self.assertEqual(self.judged(self.labels_run((1.03, 'labels stream stopped: gone')), films),
                         [True, True, False])


class Parsing(unittest.TestCase):
    def run_of(self, *lines):
        folder, run = run_from(list(lines))
        self.addCleanup(folder.cleanup)
        return run

    def test_the_displays_refresh_rate_from_the_header(self):
        line = 'main display 0,0,2560,1440 pt, refreshing at 120 Hz; filming its top 200pt at most 60 frames a second'
        self.assertEqual(self.run_of((1.0, line)).refresh_hz, 120)
        self.assertEqual(self.run_of((1.0, line.replace('120 Hz', '0 Hz'))).refresh_hz, 0)
        self.assertIsNone(self.run_of((1.0, 'native filming 5120x400 px')).refresh_hz)

    def test_a_failed_append_is_a_dropped_frame(self):
        self.assertEqual(self.run_of((1.5, 'shown append failed: the writer failed')).dropped, [(1.5, 'shown')])

    def test_a_film_stops_when_film27_stops_it_or_its_stream_dies(self):
        run = self.run_of((2.0, 'labels stream stopped: gone'), (3.0, 'labels stopping'), (3.0, 'native stopping'))
        self.assertEqual(run.stopping, {'labels': 2.0, 'native': 3.0})


class OneFilm(unittest.TestCase):
    def setUp(self):
        folder, self.run = run_from([
            (1.0, 'native frame 0'), (1.0, 'shown frame 0'),
            (1.0333, 'native frame 1'),
            (1.05, 'shown frame 1'),
            (1.2, 'native stopping'), (1.2, 'shown stopping'),
        ])
        self.addCleanup(folder.cleanup)

    def classified(self, phase, moved=None):
        return [(judged, one) for _, _, _, judged, one, _ in
                cover.classified(cover.refreshes(self.run, ('native', 'shown')), lambda t: phase, moved)]

    def test_as_the_bar_moves_a_refresh_without_a_new_labels_frame_is_stale(self):
        frames = [{'native': 0, 'shown': 0, 'labels': 0}, {'native': 1, 'shown': 1, 'labels': 1},
                  {'native': 2, 'shown': 2, 'labels': 1}]
        refreshes = [(k / 60, f, True) for k, f in enumerate(frames)]
        self.assertEqual([s for *_, s in cover.classified(refreshes, lambda t: 'grow')], [True, False, True])
        self.assertEqual([s for *_, s in cover.classified(refreshes, lambda t: 'rest')], [False] * 3)
        two = [(t, {'native': f['native'], 'shown': f['shown']}, True) for t, f, _ in refreshes]
        self.assertEqual([s for *_, s in cover.classified(two, lambda t: 'grow')], [False] * 3)

    def test_one_film_alone_new_while_the_bar_moves_is_not_judged_and_carries_a_run_on(self):
        moving = self.classified('grow')
        self.assertEqual(moving, [(True, False), (False, True), (False, True)])
        runs = cover.failure_runs([cover.Refresh(k / 60, 'grow', {}, judged, verdict=failing() if k == 0 else None,
                                                 one_film=one) for k, (judged, one) in enumerate(moving)])
        self.assertEqual([len(r) for r in runs], [3])

    def test_one_film_alone_new_at_rest_is_judged(self):
        self.assertEqual(self.classified('rest'), [(True, False)] * 3)

    def test_where_ax_says_the_bar_moved_it_moves_whatever_the_phase(self):
        self.assertEqual(self.classified('hover', moved=lambda a, b: True)[1:], [(False, True)] * 2)

    def test_labels_new_and_shown_not_is_one_film_and_the_reverse_is_normal(self):
        before = {'native': 1, 'shown': 1, 'labels': 1}
        self.assertTrue(cover.one_film_new(before, {'native': 1, 'shown': 1, 'labels': 2}))
        self.assertFalse(cover.one_film_new(before, {'native': 2, 'shown': 2, 'labels': 1}))
        self.assertFalse(cover.one_film_new(before, {'native': 2, 'shown': 2, 'labels': 2}))


class Expected(unittest.TestCase):
    @staticmethod
    def bar(xs, names=True):
        y, h = (-32.5, 129) if names else (77.5, 109)
        return mc27.Bar(0, [mc27.Button(f'Desktop_{k}', x, y, 90, h) for k, x in enumerate(xs, 1)])

    def test_ax_implies_a_caption_per_button_in_the_names_row_and_per_thumbnail_at_15(self):
        self.assertEqual(cover.expected_captions(self.bar(range(100, 1700, 100)), 2560), 16)
        self.assertEqual(cover.expected_captions(self.bar(range(100, 1600, 100), names=False), 2560), 15)

    def test_a_button_whose_caption_is_off_the_display_implies_none(self):
        self.assertEqual(cover.expected_captions(self.bar([-40, 20, 40, 2500, 2540], names=False), 2560), 2)

    def test_at_16_the_thumbnails_imply_no_count(self):
        self.assertIsNone(cover.expected_captions(self.bar(range(100, 1700, 100), names=False), 2560))


class Phases(unittest.TestCase):
    names = 'bar 2 Desktop_1@600,-32.5,190,129 Desktop_2@790,-32.5,190,129 group@0,0,2560,40'
    thumbnails = 'bar 2 Desktop_1@144,77.5,160,109 Desktop_2@306,77.5,160,109 group@0,0,2560,146'

    def phases(self, log):
        folder, run = run_from(log)
        self.addCleanup(folder.cleanup)
        return cover.Phases(run)

    def setUp(self):
        self.session = self.phases([
            (10.0, 'p 1280 800'),
            (10.0, 'bar closed'),
            (11.0, self.names),
            (12.5, 'p 1280 15'),
            (12.53, self.thumbnails),
            (14.0, 'p 1280 78'),
            (15.0, 'p 1300 700'),
            (17.0, 'bar closed'),
        ])

    def test_a_moving_phase_has_the_span_it_falls_in_and_a_resting_one_none(self):
        self.assertEqual(self.session.span_at(13.2), ('grow', 12.43))
        self.assertEqual(self.session.span_at(12.0), ('rest', None))

    def test_each_phase_from_the_log(self):
        expect = {10.5: 'closed', 10.8: 'open', 11.4: 'open', 12.0: 'rest', 12.5: 'grow', 13.2: 'grow',
                  13.5: 'hover', 14.5: 'hover', 15.2: 'leave', 16.0: 'rest', 17.2: 'close', 17.6: 'closed'}
        self.assertEqual({t: self.session.at(t) for t in expect}, expect)

    def test_a_grow_as_mission_control_opens_is_a_grow(self):
        phases = self.phases([(10.0, 'bar closed'), (11.0, self.names), (11.3, self.thumbnails)])
        self.assertEqual([phases.at(t) for t in (11.1, 11.25, 11.4)], ['open', 'grow', 'grow'])

    def test_a_slow_close_swipe_is_the_close_until_its_finish_has_ended(self):
        phases = self.phases([
            (10.0, 'bar closed'), (11.0, self.names),
            (13.0, 'swipe began 0.01 motion 2 hid 23'), (13.05, 'bar closed'),
            (13.3, 'swipe changed 0.2 motion 2 hid 23'), (13.7, 'swipe ended 0.5 motion 2 hid 23'),
        ])
        self.assertEqual([phases.span_at(t) for t in (12.9, 13.02, 13.6, 14.05)],
                         [('rest', None), ('close', 13.0), ('close', 13.0), ('close', 13.0)])
        self.assertEqual(phases.at(14.15), 'closed')

    def test_a_slow_open_swipe_is_the_open_while_its_fingers_are_down(self):
        phases = self.phases([
            (10.0, 'bar closed'),
            (11.0, 'swipe began -0.01 motion 2 hid 23'), (11.03, self.names),
            (11.5, 'swipe changed -0.3 motion 2 hid 23'), (12.0, 'swipe ended -0.6 motion 2 hid 23'),
        ])
        self.assertEqual([phases.span_at(t) for t in (11.02, 11.6, 12.35)],
                         [('open', 11.0), ('open', 11.0), ('open', 11.0)])
        self.assertEqual([phases.at(t) for t in (10.9, 12.45)], ['closed', 'rest'])

    def test_a_swipe_begun_during_anothers_finish_takes_the_phase_and_sideways_swipes_none(self):
        phases = self.phases([
            (10.0, 'bar closed'), (11.0, self.names),
            (13.0, 'swipe began 0.01 motion 2 hid 23'), (13.02, 'bar closed'),
            (13.1, 'swipe ended 0.3 motion 2 hid 23'),
            (13.3, 'swipe began -0.01 motion 2 hid 23'), (13.33, self.names),
            (13.4, 'swipe ended -0.3 motion 2 hid 23'),
            (16.0, 'swipe began 0.01 motion 1 hid 23'), (16.2, 'swipe ended 0.3 motion 1 hid 23'),
        ])
        self.assertEqual(phases.span_at(13.2), ('close', 13.0))
        self.assertEqual(phases.span_at(13.35), ('open', 13.3))
        self.assertEqual(phases.at(16.1), 'rest')

    def test_a_swipe_up_begun_with_mission_control_open_is_rest_through_axs_close_and_open(self):
        phases = self.phases([
            (10.0, 'bar closed'), (11.0, self.names),
            (13.0, 'swipe began -0.004 motion 2 hid 23'), (13.019, 'swipe changed -0.021 motion 2 hid 23'),
            (13.066, 'bar closed'), (13.2, 'swipe ended -0.33 motion 2 hid 23'), (13.236, self.names),
        ])
        self.assertEqual([phases.span_at(t) for t in (13.03, 13.1, 13.22, 13.3, 13.7)], [('rest', None)] * 5)
        self.assertEqual(phases.limit(13.1, 'rest'), cover.NAMES_LIMIT_PT)

    def test_captions_are_looked_for_down_to_the_band_ax_reported_last(self):
        self.assertEqual(self.session.limit(12.0, 'rest'), cover.NAMES_LIMIT_PT)
        self.assertEqual(self.session.limit(14.5, 'hover'), cover.THUMBS_LIMIT_PT)
        self.assertEqual(self.session.limit(17.2, 'close'), cover.THUMBS_LIMIT_PT)


if __name__ == '__main__':
    unittest.main()
