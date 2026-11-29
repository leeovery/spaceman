"""Tests of cover.py's rules on made-up frames and logs; no run needed.

    uv run --offline --no-project --with numpy python tools/measure/analysis/test_cover.py
"""
import math
import os
import tempfile
import unittest

import numpy as np

import cover
import mc27


def band(seed=0):
    """A film frame of the bar's band: luma 85, with the films' compression noise."""
    rng = np.random.default_rng(seed)
    return np.clip(85 + rng.integers(-6, 7, (mc27.H, mc27.W)), 0, 255).astype(np.uint8)


def grey():
    """The colour planes of a grey frame: U and V at 128, half the size each way."""
    return np.full((2, mc27.H // 2, mc27.W // 2), 128, np.uint8)


def plate(frame, box, value=200, scale=mc27.SCALE):
    """The frame (or colour plane) with a label's plate drawn over box (points)."""
    out = frame.copy()
    x0, y0, x1, y1 = (int(v * scale) for v in box)
    out[..., y0:y1, x0:x1] = value
    return out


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

    def test_a_plate_as_light_as_the_band_shows_by_its_colour(self):
        native = band()
        shown_colour = plate(grey(), (100, 10, 170, 30), value=190, scale=mc27.SCALE / 2)
        self.assertEqual(cover.label_boxes(native, native.copy(), grey(), shown_colour), [[100, 10, 170, 30]])


class Merge(unittest.TestCase):
    def test_two_captions_drawn_over_each_other_are_one_their_union(self):
        names, thumbnail = [604, 15.7, 665, 28.5], [604, 18, 657, 29]
        self.assertEqual(cover.merge([names, thumbnail]), [[604, 15.7, 665, 29]])

    def test_a_union_takes_in_what_it_comes_to_overlap(self):
        boxes = [[0, 0, 10, 10], [20, 0, 30, 10], [8, 5, 22, 8]]
        self.assertEqual(cover.merge(boxes), [[0, 0, 30, 10]])

    def test_captions_apart_stay_apart(self):
        boxes = [[690, 15, 755, 28], [604, 15, 665, 28]]
        self.assertEqual(cover.merge(boxes), sorted(boxes))


class Judge(unittest.TestCase):
    caption = [604.3, 15.7, 665.2, 28.5]

    def test_a_label_holding_the_caption_covers_it(self):
        shows, nothing = cover.judge([self.caption], [[600, 12, 670, 32]], None, 1.0)
        self.assertEqual((shows, nothing), ([], []))

    def test_ink_out_by_the_tolerance_still_counts_as_covered(self):
        shows, _ = cover.judge([self.caption], [[605.3, 15.7, 665.2, 28.5]], None, 1.0)
        self.assertEqual(shows, [])

    def test_ink_out_past_the_tolerance_shows_by_how_far(self):
        shows, _ = cover.judge([self.caption], [[607.3, 15.7, 668.2, 28.5]], None, 1.0)
        self.assertEqual(len(shows), 1)
        self.assertAlmostEqual(shows[0][1], 3.0, places=3)

    def test_a_caption_no_label_touches_is_bare(self):
        shows, nothing = cover.judge([self.caption], [], None, 1.0)
        self.assertEqual(shows, [(self.caption, math.inf)])
        self.assertEqual(nothing, [])

    def test_the_label_touching_most_is_the_one_judged(self):
        shows, _ = cover.judge([self.caption], [[590, 10, 610, 30], [603.8, 15, 666, 29]], None, 1.0)
        self.assertEqual(shows, [])

    def test_a_label_touching_no_caption_is_over_nothing(self):
        label = [1000, 12, 1070, 32]
        self.assertEqual(cover.judge([self.caption], [label], None, 1.0)[1], [label])

    def test_a_label_under_the_pointer_may_hide_a_caption(self):
        self.assertEqual(cover.judge([], [[1000, 12, 1070, 32]], [1020, 10, 1040, 40], 1.0)[1], [])


class Stretches(unittest.TestCase):
    @staticmethod
    def frames(pattern, phases=None):
        """A frame per character: x fails, . doesn't."""
        out = []
        for n, (c, phase) in enumerate(zip(pattern, phases or 'r' * len(pattern))):
            shows = [([0, 0, 1, 1], math.inf)] if c == 'x' else []
            out.append(cover.Frame(n, n / 60, phase, [], [], shows, []))
        return out

    def test_consecutive_failures_are_one_stretch(self):
        self.assertEqual([len(s) for s in cover.stretches(self.frames('.xx.x..xxx'))], [2, 1, 3])

    def test_a_stretch_ends_with_its_phase(self):
        self.assertEqual([len(s) for s in cover.stretches(self.frames('xxxx', 'rrgg'))], [2, 2])

    def test_a_stretch_ends_where_a_frame_was_left_out(self):
        frames = self.frames('xxxx')
        del frames[2]
        self.assertEqual([len(s) for s in cover.stretches(frames)], [2, 1])


class Phases(unittest.TestCase):
    names = 'bar 2 Desktop_1@600,-32.5,190,129 Desktop_2@790,-32.5,190,129 group@0,0,2560,40'
    thumbnails = 'bar 2 Desktop_1@144,77.5,160,109 Desktop_2@306,77.5,160,109 group@0,0,2560,146'

    def phases(self, log):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        with open(os.path.join(folder.name, 'log.txt'), 'w') as out:
            out.writelines(f'{t:.6f} {line}\n' for t, line in log)
        return cover.Phases(mc27.Run(folder.name))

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
