"""Tests of cover.py's rules on made-up frames and logs, and on one real caption; no run needed.

    uv run --offline --no-project --with numpy python tools/measure/analysis/test_cover.py

fixtures/names_caption.npy is the top 46pt of r2's native frame 130 (7794.495), at rest as the names row, from x 704
to 824pt: Desktop 3's caption.
"""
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


def search(frame):
    return cover.captions(frame, cover.Words([WORD], frame.shape[1], frame.shape[0]).find(frame),
                          cover.NAMES_LIMIT_PT)


def patch_box(pad=(8, 4)):
    """A plate's box around the fixture's caption, `pad` points past its ink across and down."""
    return [TEXT['left'] - pad[0], TEXT['top'] - pad[1], TEXT['right'] + pad[0], TEXT['bottom'] + pad[1]]


def app_plate(native, box):
    """The app's label: the band's own colour, row by row from beside the box, so the caption's text is erased, and
    a short name, the caption's own "Desk", drawn centred on it. The shown frame, and the plate's pixels."""
    shown = cover.erased(native, box)
    x0, y0, x1, y1 = cover.px(box, native.shape)
    nx0, ny0, ny1 = int((TEXT['left'] - 1) * S), int((TEXT['top'] - 1) * S), int((TEXT['bottom'] + 1) * S)
    name = native[ny0:ny1, nx0:nx0 + int(30 * S)]
    cx = (x0 + x1) // 2 - name.shape[1] // 2
    shown[ny0:ny1, cx:cx + name.shape[1]] = np.maximum(shown[ny0:ny1, cx:cx + name.shape[1]], name)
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


def verdict(native, shown, labels_luma, labels_colour, cursor=None):
    labels, ink = cover.drawn_labels(labels_luma, labels_colour)
    return cover.judge(native, shown, search(native), labels, ink, cursor)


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
        self.box = patch_box()

    def test_the_apps_plate_with_the_caption_erased_and_a_short_name_hides_it(self):
        shown, pixels = app_plate(self.native, self.box)
        luma, colour = labels_frame(self.native.shape, [(self.box, pixels, (128, 128))])
        self.assertEqual(verdict(self.native, shown, luma, colour), ([], [], []))

    def test_a_half_transparent_plate_shows_the_caption(self):
        shown = self.native.copy()
        x0, y0, x1, y1 = cover.px(self.box, shown.shape)
        shown[y0:y1, x0:x1] = (shown[y0:y1, x0:x1].astype(int) + 200) // 2
        half = np.full((y1 - y0, x1 - x0), (MAGENTA[0] + 200) // 2, np.uint8)
        luma, colour = labels_frame(self.native.shape, [(self.box, half, ((MAGENTA[1] + 128) // 2,) * 2)])
        shows, nothing, oversized = verdict(self.native, shown, luma, colour)
        self.assertEqual(len(shows), 1)
        self.assertEqual(shows[0][1], 0.0)  # it lies wholly under the plate, and shows through it
        self.assertEqual((nothing, oversized), ([], []))

    def test_a_dark_half_transparent_plate_shows_the_caption_by_its_word(self):
        shown = self.native.copy()
        x0, y0, x1, y1 = cover.px(self.box, shown.shape)
        shown[y0:y1, x0:x1] //= 2
        _, kept = cover.kept_ink(self.native, shown, search(self.native)[0])
        self.assertEqual(kept.sum(), 0)  # no pixel of it is where it was: only the word is
        half = np.full((y1 - y0, x1 - x0), MAGENTA[0] // 2, np.uint8)
        luma, colour = labels_frame(self.native.shape, [(self.box, half, (128, 128))])
        self.assertEqual(len(verdict(self.native, shown, luma, colour)[0]), 1)

    def test_a_label_drawing_the_captions_own_text_over_it_hides_it(self):
        x0, y0, x1, y1 = cover.px(self.box, self.native.shape)
        luma, colour = labels_frame(self.native.shape, [(self.box, self.native[y0:y1, x0:x1], (128, 128))])
        self.assertEqual(verdict(self.native, self.native.copy(), luma, colour), ([], [], []))

    def test_no_label_leaves_the_caption_bare(self):
        luma, colour = labels_frame(self.native.shape, [])
        shows, nothing, oversized = verdict(self.native, self.native.copy(), luma, colour)
        self.assertEqual([out for _, out in shows], [math.inf])

    def test_a_plate_short_of_the_caption_by_the_tolerance_hides_it(self):
        box = patch_box()
        box[2] = TEXT['right'] - 1.0
        shown, pixels = app_plate(self.native, box)
        luma, colour = labels_frame(self.native.shape, [(box, pixels, (128, 128))])
        self.assertEqual(verdict(self.native, shown, luma, colour)[0], [])

    def test_a_plate_short_of_the_caption_by_more_shows_it(self):
        box = patch_box()
        box[2] = TEXT['right'] - 4.0
        shown, pixels = app_plate(self.native, box)
        luma, colour = labels_frame(self.native.shape, [(box, pixels, (128, 128))])
        self.assertEqual(len(verdict(self.native, shown, luma, colour)[0]), 1)

    def test_the_ink_under_the_cursor_is_left_out(self):
        shown, pixels = app_plate(self.native, self.box)
        cursor = [TEXT['right'] - 14, 4, TEXT['right'] + 6, 32]
        x0, y0, x1, y1 = cover.px(cursor, shown.shape)
        shown[y0:y1, x0:x1] = self.native[y0:y1, x0:x1]  # the caption's end shows under the cursor in both films
        luma, colour = labels_frame(self.native.shape, [(self.box, pixels, (128, 128))])
        self.assertEqual(len(verdict(self.native, shown, luma, colour)[0]), 1)
        self.assertEqual(verdict(self.native, shown, luma, colour, cursor)[0], [])


class Pairing(unittest.TestCase):
    def setUp(self):
        self.native = wide(FIXTURE)

    def test_a_second_label_beside_the_right_one_is_over_nothing(self):
        box = patch_box()
        beside = [box[2] + 4, box[1], box[2] + 4 + box[2] - box[0], box[3]]
        shown, pixels = app_plate(self.native, box)
        shown = cover.erased(shown, beside)
        x0, y0, x1, y1 = cover.px(beside, shown.shape)
        plates = [(box, pixels, (128, 128)), (beside, shown[y0:y1, x0:x1], (128, 128))]
        luma, colour = labels_frame(self.native.shape, plates)
        shows, nothing, oversized = verdict(self.native, shown, luma, colour)
        self.assertEqual(shows, [])
        self.assertEqual([[round(v) for v in b] for b in nothing], [[round(v) for v in beside]])

    def test_of_two_labels_touching_one_caption_the_lesser_is_over_nothing(self):
        middle = (TEXT['left'] + TEXT['right']) / 2
        left, right = patch_box(), patch_box()
        left[2], right[0] = middle + 4, middle + 8
        shown = cover.erased(cover.erased(self.native, left), right)
        plates = []
        for box in (left, right):
            x0, y0, x1, y1 = cover.px(box, shown.shape)
            plates.append((box, shown[y0:y1, x0:x1], (128, 128)))
        luma, colour = labels_frame(self.native.shape, plates)
        _, nothing, _ = verdict(self.native, shown, luma, colour)
        self.assertEqual([round(b[0]) for b in nothing], [round(right[0])])

    def test_a_plate_reaching_past_its_padding_is_too_big(self):
        box = patch_box((cover.PAD_PT[0] + 3, 4))
        shown, pixels = app_plate(self.native, box)
        luma, colour = labels_frame(self.native.shape, [(box, pixels, (128, 128))])
        shows, nothing, oversized = verdict(self.native, shown, luma, colour)
        self.assertEqual((shows, nothing), ([], []))
        self.assertEqual(len(oversized), 1)
        self.assertAlmostEqual(oversized[0][1], 3.0, delta=0.6)

    def test_the_cursor_never_excuses_a_label_over_nothing(self):
        box = [10, 30, 40, 44]
        luma, colour = labels_frame(self.native.shape, [(box, np.full((28, 60), 200, np.uint8), (128, 128))])
        labels, ink = cover.drawn_labels(luma, colour)
        _, nothing, _ = cover.judge(self.native, self.native.copy(), [], labels, ink, cursor=[5, 25, 45, 50])
        self.assertEqual(nothing, [labels[0].box])

    def test_the_label_overlapping_a_caption_most_is_its_cover(self):
        caption = cover.Caption([604, 15, 665, 28])
        labels = [cover.Label([590, 10, 610, 30]), cover.Label([603, 13, 667, 30])]
        self.assertEqual(cover.covers([caption], labels), [1])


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
            shows = [(cover.Caption([0, 0, 1, 1]), math.inf)] if c == 'x' else []
            out.append(cover.Refresh(times[k] if times else k / 60, phase, {}, judged=c != '?', shows=shows))
        return out

    def failing(self, pattern, phases=None, times=None):
        return set(cover.failing_phases(self.refreshes(pattern, phases, times), 60))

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

    def test_each_film_shows_its_latest_frame_at_or_before_each_refresh(self):
        got = [(round(t, 4), frames['native'], frames['shown']) for t, frames, _ in
               cover.refreshes(self.run, ('native', 'shown'))]
        self.assertEqual(got, [(1.0, 0, 0), (1.0333, 1, 0), (1.05, 1, 1), (1.0834, 2, 2), (1.1, 2, 3), (1.13, 2, 4)])

    def test_a_refresh_after_a_dropped_frame_is_not_judged(self):
        judged = [ok for _, _, ok in cover.refreshes(self.run, ('native', 'shown'))]
        self.assertEqual(judged[:5], [True, True, True, False, True])

    def test_a_refresh_after_a_film_began_to_stop_is_not_judged(self):
        self.assertFalse(cover.refreshes(self.run, ('native', 'shown'))[-1][2])

    def test_without_its_stop_logged_a_film_stops_after_its_last_frame(self):
        folder, run = run_from([(1.0, 'native frame 0'), (1.0, 'shown frame 0'), (1.02, 'shown frame 1')])
        self.addCleanup(folder.cleanup)
        self.assertEqual([ok for _, _, ok in cover.refreshes(run, ('native', 'shown'))], [True, False])

    def test_one_film_alone_new_while_the_bar_moves_is_not_judged_and_carries_a_run_on(self):
        # At 1.0333 only native is new, at 1.05 only shown: while the bar moves, neither is judged.
        moving = list(cover.classified(cover.refreshes(self.run, ('native', 'shown')), lambda t: 'grow'))
        self.assertEqual([(judged, one_film) for _, _, _, judged, one_film in moving][:3],
                         [(True, False), (False, True), (False, True)])
        runs = cover.failure_runs([
            cover.Refresh(t, phase, frames, judged, shows=[(cover.Caption([0, 0, 1, 1]), math.inf)] if k == 0 else [],
                          one_film=one_film)
            for k, (t, phase, frames, judged, one_film) in enumerate(moving[:4])])
        self.assertEqual([len(r) for r in runs], [4])  # the drop at 1.0834 carries it on too

    def test_one_film_alone_new_at_rest_is_judged(self):
        still = list(cover.classified(cover.refreshes(self.run, ('native', 'shown')), lambda t: 'rest'))
        self.assertEqual([judged for _, _, _, judged, _ in still][:3], [True, True, True])

    def test_both_films_new_while_the_bar_moves_is_judged(self):
        self.assertFalse(cover.one_film_new('grow', {'native': 1, 'shown': 1}, {'native': 2, 'shown': 2}))
        self.assertTrue(cover.one_film_new('close', {'native': 1, 'shown': 1}, {'native': 1, 'shown': 2}))

    def test_a_refresh_a_film_has_no_frame_for_yet_is_not_judged(self):
        folder, run = run_from([(1.0, 'native frame 0'), (1.02, 'shown frame 0'), (1.1, 'native stopping'),
                                (1.1, 'shown stopping')])
        self.addCleanup(folder.cleanup)
        self.assertEqual([ok for _, _, ok in cover.refreshes(run, ('native', 'shown'))], [False, True])


class Expected(unittest.TestCase):
    @staticmethod
    def bar(count, names=True):
        y, h = (-32.5, 129) if names else (77.5, 109)
        return mc27.Bar(0, [mc27.Button(f'Desktop_{k}', 100 * k, y, 90, h) for k in range(1, count + 1)])

    def test_ax_implies_a_caption_per_button_in_the_names_row_and_per_thumbnail_at_15(self):
        self.assertEqual(cover.expected_captions(self.bar(16)), 16)
        self.assertEqual(cover.expected_captions(self.bar(15, names=False)), 15)

    def test_at_16_the_thumbnails_imply_no_count(self):
        self.assertIsNone(cover.expected_captions(self.bar(16, names=False)))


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

    def test_each_phase_from_the_log(self):
        expect = {10.5: 'closed', 10.8: 'open', 11.4: 'open', 12.0: 'rest', 12.5: 'grow', 13.2: 'grow',
                  13.5: 'hover', 14.5: 'hover', 15.2: 'leave', 16.0: 'rest', 17.2: 'close', 17.6: 'closed'}
        self.assertEqual({t: self.session.at(t) for t in expect}, expect)

    def test_a_grow_as_mission_control_opens_is_a_grow(self):
        phases = self.phases([(10.0, 'bar closed'), (11.0, self.names), (11.3, self.thumbnails)])
        self.assertEqual([phases.at(t) for t in (11.1, 11.25, 11.4)], ['open', 'grow', 'grow'])

    def test_captions_are_looked_for_down_to_the_band_ax_reported_last(self):
        self.assertEqual(self.session.limit(12.0, 'rest'), cover.NAMES_LIMIT_PT)
        self.assertEqual(self.session.limit(14.5, 'hover'), cover.THUMBS_LIMIT_PT)
        self.assertEqual(self.session.limit(17.2, 'close'), cover.THUMBS_LIMIT_PT)


if __name__ == '__main__':
    unittest.main()
