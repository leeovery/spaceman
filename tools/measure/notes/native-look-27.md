# The native look on macOS 27: plan (2026-12-03, for the owner's decision)

Labels that read as WindowManager's own captions with the owner's names in them, drawn in Spaceman's overlay windows,
SIP on. Motion stays as locked in on 2026-12-03; this plan changes only what a label looks like.

Numbers are points, y down from the main display's top (2560x1440pt at 2x), levels are 0-255 per channel, as in
`macos27-bar.md`. "Measured" means read from pixels: the films r1, r2 and thumbs1 (2x colour, 2026-11-28 and
2026-12-01) and the watch's kept bands (1pt luma, today's in `~/Library/Caches/com.leeovery.Spaceman/bands/`). Every
film so far has the same wallpaper (the Golden Gate photo), so every band number below is one wallpaper's.

## Recommendation

Build the label as a **plate**: a patch of the band captured at rest with only the caption's ink (and the pill)
inpainted, carried by the label exactly as today's box is, with the name drawn on it in SF Pro Regular, white, on the
native baseline. It is 26's idea (a patch of bar with the text erased, moving with the label), rebuilt for 27 from
measured geometry instead of 26's text measuring. Start with stage 0, a mock-up on the films already taken: no build,
no screen takeover. Go on to stage 1 only if the mock-up shows the plates invisible at rest and no more glitches in
motion than today's boxes. Space colours stay the default.

Stage 0 has run and passed that gate: see 6, with what it changes for stage 1.

## 1. What "native" is on 27

### Measured

| | names row | thumbnails at 15 | hovered at 16 |
|---|---|---|---|
| font | SF Pro (system) Regular 14 | Regular 12 | Regular 12, never scales |
| why Regular | "Desktop 1" ink 61.0 (Regular 61.12, Medium 62.64); 2-9 63.5-64.5 (63.86-64.42); 10-16 67.5-70.9 (67.46-70.76) | "Desktop 1" 53.05 (53.42); 10-15 58.7-61.6 (58.99-61.58) | cap height 8.47 (8.46) |
| cap height | 9.91 (SF 14: 9.86) | 8.50 | 8.47 |
| baseline | 26.00 = AX button bottom − 6.00 | 124.97 = AX cell bottom − 6.94 | 0.267 × picture width + 91.65 |
| centre x | AX + 0.20 (−0.25 … +0.74) | picture centre ±0.5 (AX − (0.25 + 0.5·n)) | picture centre + 0.14 |
| ink box y | 16.09 – 28.48 | 116.47 – ~127.5 | ~123.3 – ~136.3 |
| room above | screen top | picture bottom 111.62 (4.85 to cap top); ring 4pt outside the picture | picture bottom + ~7.9 |
| room below | band edge 40.5 | band edge 146.5 | band edge 146.5 |

- **Colour:** opaque white. Every caption's ink core is (255,255,255) at 2x in r2, on bands of luma 78-92, the pill's
  caption too. No vibrancy tint shows on this wallpaper.
- **Shadow:** none. The 3px ring round the glyphs sits at the band's level (at most 3 levels under it, the encoder's
  noise), and the rows under the descenders equal the band.
- **Spacing:** the names are laid out by their text, not on a pitch: 25.0-26.5pt of band between one caption's ink and
  the next across all 16 in r2 (one frame; AX's centres follow it). "Desktop 10"+ take more room.
- **Truncation:** never seen; "Desktop N" always fits.
- **The pill** (current desktop, names row only): 94x24, x = AX centre ± 47 (ink + 12.0 left, 11.75 right), y 8-32,
  radius ≈ 5. Its fill is **the band plus 34 levels in every channel**: r2 (67,84,118) → (100,118,152); the watch's
  luma +34, +35, +36 on 2026-12-01 and today. Additive, so it behaves like white at about 13% added, not a fixed
  colour (inferred from one wallpaper). On thumbnails there is no pill, only the 4pt ring round the picture.
- **The band behind the names:** a smooth colour field from the wallpaper. r2 runs (109,90,83) at x 0 to (43,62,99) at
  x 2480; across the captions it changes 1 level in 5-10pt. Vertically it is flat: rows at 5pt and 35pt agree within
  1-2 levels in r2, and the watch's kept bands give above − below a median of 0, p95 2.1 levels. Faint sharp detail
  passes through it: today's band shows the menu bar's app menus, status icons and clock at +5 to +6 luma levels
  (p99 +5, max +6). At 16 desktops on 2560pt none of it lies behind a caption (captions 553-2006, app menus end about
  360, status items start about 2030).
- **The band behind the thumbnails:** brighter going down, about 0.4 levels a point above the captions and 0.1 at their
  depth (r1 at x 20: (115,96,87) at y 57, (138,117,104) at y 114, (140,119,106) at y 135). The thumbnail captions' band
  is about 25-30 levels brighter than the names row's at the same x.
- **A fill from a patch's own border is invisible at rest.** Empty band rects of 80x18pt rebuilt from their border
  and compared with the real pixels: harmonic (Laplace) fill rms 0.28-0.54, worst 1.9-2.7 levels; per-row
  interpolation, 26's `paintBar`, rms 0.56-0.73, worst 2.0-2.7. Two to three levels is under what shows on a band
  this dark.
- **Opening:** the row slides down from −44 without fading; captions at full contrast throughout (sections 6, 8 of
  `macos27-bar.md`). The desktop under the band dims about 10% over the open ((64,85,124) → (57,76,111)). The band's
  first two frames, captions still off screen, are about 15 levels brighter than at rest; from offset −12 on, r2's
  band at caption depth equals rest within 2.
- **Through the motion** (thumbs1, one open and one close, the band's colour read band-relative at caption depth in
  the 17 gaps between captions, cursor and screen-edge columns dropped): mean within 1-5 levels of rest; but p75 5-14
  levels in the last 4 frames of the open and the first 3 of the close. That rests on a rough edge reading of mine and
  may be the reading, not the band: see the unknowns.
- **Closing:** straight up, no fade; from the thumbnails the bar goes under the menu bar, which comes back over the
  top 24pt in the same frames.
- **The grow at 15:** names (14pt) crossfade into thumbnail captions (12pt), sharing the left edge, both showing to
  about +241ms, riding up to 491pt across and 100pt down; the first frame jumps 11pt up.
- **The grow at 16:** names cut in one frame; the hovered caption rides in with the band, growing 10 → 12pt, drawn
  twice and crossfading at entry 300.
- **Magnification at 16:** the hovered caption keeps 12pt, follows the picture's bottom, changes thumbnail in one frame
  with no crossfade, and is gone between pictures and once the pointer leaves the picture.

### Unknown

- Text colour, pill delta and band smoothness on a light or busy wallpaper, in light appearance, with Reduce
  Transparency or Increase Contrast. All films share one wallpaper.
- Whether the 5-14 levels at the open's landing and the close's start are the band or my reading. Re-measure with
  `mc27.names_row_offset` on swipe1, b2-watch1/2, b3-watch1-3 and thumbs1 before stage 1 (no film needed). Settled
  in 6, on b3-watch1, b3-watch3 and thumbs1: the menu bar's, not the band's.
- Dynamic and aerial wallpapers: whether the band changes during a session.
- The ring's bottom edge at 15 (its top and sides are measured, 4-4.25pt).
- The band's grow at 15 along the captions' ride: whether its colour at the riding caption is a blend of the two rest
  colours (answerable from r1's grows, no film needed).
- The hovered caption's crossing timing at 16 (R19), and the thumbnails' close under the menu bar (R18).
- How our anti-aliased text compares with WindowManager's at 2x (stage 0 checks it offline).

## 2. Hiding "Desktop N" without a box

Overlay windows sit above WindowManager's window (level 1001, `runs/probe`); nothing can go between its band and its
text, and no API renames the captions. So the label has to paint band where the text was.

### What 26 did, and what carries over

- **Where:** `MissionControlCaptionLook.swift`: a screenshot excluding Spaceman's windows (`shoot`, :288), each
  caption's ink found by contrast in a window round the Dock's position (`measure`, :540-660), then a plain plate
  painted row by row from 3pt bands either side (`plainVariant` :666, `paintBar` :711), a pill variant (`pillVariant`
  :746), the name drawn at the measured size and colour (`finish` :796). `CaptionLooks.swift` keeps looks by
  screen | covers | name | bar height, on disk, dropped when `currentBackgrounds()` (:299: wallpaper, options,
  appearance, accent, Reduce Transparency, Increase Contrast) changes. `MissionControlLabels+Look.swift` captures once
  the bars rest 0.3s (`captureSettle` :48, `captureIfSettled` :71). Magnifying bars use one strip of the caption row
  with the hovered caption erased, cropped under any thumbnail (`CaptionStrip.swift`, `CaptionStrips.swift`). The
  overlay draws the look image as the label's contents (`MissionControlLabelOverlay.swift:691-705`), strips (:761),
  plates (:747). The tracker picks strip, captured, riding, awaited or fallback per label
  (`MissionControlLabels+Drawing.swift:201-245`).
- **Why it stops at the Dock:** the gate, not the method. `BarFeatures.nativeLook` (`BarFeatures.swift:40`) is in the
  Dock's source (`.all`, `BarSource.swift:70`) and not WindowManager's (`BarSource.swift:104`), so
  `TrackerEnvironment.allowsNativeLook` (:105) makes `labelStyle()` answer space colours on 27, and Preferences says
  "works only on macOS 26" (`PreferencesView.swift:511-522`, trap R8). The commit (in squash 4df611f, 2026-11-25) said
  the native look "can't apply" under WindowManager; the screenshot is process-agnostic, so only the wiring and the
  Dock's tuning stop it.
- **Dock-only tuning that would misfire on 27:** `captureSettle` 0.3s, shorter than 27's 650-700ms grow (R33); the
  measurement window (`searchAboveBottom` 40, `bandAbove` 17, `bandBelow` 7, pill probes at 5 and 17pt, :146-175);
  `plateCeiling` unmeasured (`WindowManagerGeometry.swift:50-53`, R10); the riding looks' Dock grow shape (R30-R32);
  "awaited" leaving the native caption up until a capture lands, which the owner rejected on 26 ("should be
  pre-rendered").
- **Carries over:** the patch carried by the label; the screenshot; the per-background store and its folder
  (`KeptStore.swift:24-25` already files WindowManager's apart); the look image path in the overlay; the style
  preference and its Screen Recording handling (already granted on 27 for the watch); the strip idea for 16; unnamed
  spaces left to their native caption (`MissionControlLabelStyle.swift:26`).
- **Not needed on 27:** finding the text in the pixels. 27's AX places every caption to 0.2-0.5pt and the font is
  known, so the plate's geometry comes from AX and the metrics above; pixels give only the fill.

### The options

**A. A plate captured at rest (recommended).** Once the row rests, a 2x colour screenshot without Spaceman's
windows. Per caption, a plate rect: the native ink ± 14pt across, y 6-34 on the names row (covers the 94x24 pill with
2pt to spare). Inside it, keep the captured pixels and inpaint only the ink, dilated 1.5pt, plus the pill where there
is one, by a harmonic fill from the mask's edge. The ink mask is "Desktop N" set at its AX place in SF 14 Regular,
unioned with pixels over band + 60. At rest this reproduces the band exactly outside the glyphs and to 1-3 levels
under them. Each caption gets two variants, as 26's did: plain, and current with our own pill (name ink + 12/11.75,
24 tall, y 8-32, radius 5, plate + the measured pill delta, white text). The plate rides with the label: no motion
change.
- *Cost:* one screenshot per session at rest; ≤16 images of about 200x56px a bar; kept on disk per background.
- *How it fails:* error past the plate's margins shows "Desktop" (white on dark, as today's box does, but with about
  twice the room, below); the plate's bottom past the band's edge shows a band-coloured sliver; a stale plate
  (wallpaper changing in a way the signature misses, aerials) shows as a faint rectangle; menu-bar detail behind a
  caption (≤6 levels) is frozen into the plate; the first open with no kept plate has nothing to draw.

| margin of the cover, names row | today's box | plate |
|---|---|---|
| label higher than the caption | 2.0 (descenders show) | 5.5 |
| label lower | 5.6 (cap tops show) | 10.1, but a sliver past the band's edge from 6.5 |
| sideways | about ±7 | ±14 |

Today's box: 13pt semibold, padding 6x2, 20pt tall, centred 5.5 above the baseline
(`MissionControlLabelOverlay.swift:641-645`, `WindowManagerGeometry.swift:32`), width the wider text + 16.

**B. A blurred copy of the band.** Captured: the same as A with a blur for the fill, no better than harmonic fill.
Live, through a private `CABackdropLayer` with a gaussian blur behind each label: the window server samples what is
beneath every frame, so the fill can't go stale or lag the bar, and needs no capture. But it samples the caption too:
at σ 30pt the row's ink smears to about +4-5 levels at the plate and about +14 under the pill; within σ of the band's
edge the brighter desktop below bleeds in (about +6 at the plate's bottom). Unknown whether the window server builds
backdrops for a level-1001 window over Mission Control. Worth a probe only if A's staleness proves real.

**C. Drawing the whole names row.** One full-width image of the band with every caption erased. No seams between
plates, but it freezes the menu-bar detail and the clock across the whole row, and any error shows the band's bottom
edge doubled across the screen, far more visible than a plate's. A wide plate where every caption is labelled is A
anyway. Rejected.

**D. Covering only the glyphs.** A band-coloured eraser 1pt round the native glyphs. The least frozen detail, but its
tolerance is about 1pt: every motion frame past that shows white glyph edges. Rejected for moving labels.

**E. Truncating or overlapping the text.** Any native glyph left showing reads wrong. Rejected.

**F. Predicting the band from the wallpaper.** Fit the band as a blur and tint of the wallpaper image (readable while
Mission Control is closed), so plates exist before the first open and along the grow's ride. Needs the material
measured over several wallpapers, and a 3-level fit is a tall order for a material that may not be linear. Keep as the
answer to "no kept plate" only if stage 3's live plates fall short.

**G. Plates from the watch's own stream.** The watch already streams the top 50pt in 420v full range at a pixel a
point (`BarWatcher.swift:105-110`); it copies only the luma plane (:321-332), but the chroma plane is there. From the
open's first frames the band's lower rows (29-40, under the captions' ink) show before the captions' ink enters the
screen (ink top at offset −28.5), and the band is flat vertically, so plates could be built live in the first open,
before any caption shows. Stage 3 material: it rests on the stream's first-frame time (R80) and a correct YCbCr
conversion.

**H. Renaming through Accessibility.** `AXUIElementIsAttributeSettable` on a button's title: a read-only, one-second
check. Expected no; if yes, WindowManager would draw the names itself and this plan shrinks to that.

**Decouple the eraser from the name** wherever timing is uncertain. A plate without text over band is nearly
invisible; a name over nothing is not. At a hover change at 16, keep the plates of the thumbnails just left and about
to be entered a frame or two longer, without names; at the grow at 16, cut the names with the native names and let
the plates go a few frames later (at 16 the pictures arrive about +150ms after the pointer). Today's box can't do
this: a box over nothing shows.

## 3. Runs needed

Each needs the owner's go. Stage 0 needs none.

1. **Wallpaper and settings survey** (before stage 1; the owner drives by hand, `film27 --watch 90`, nothing driven):
   Mission Control opened once by keyboard and one thumbnail hovered at 16 on each of: the current wallpaper, a
   light one, a busy photo, then Reduce Transparency on, then Increase Contrast on. Answers text colour, the pill's
   delta, the band's smoothness and the fill error on each: whether a plate can assume white text and an additive
   pill, or must read both from each capture. About 3 minutes of the owner's time.
2. **Stage 1 acceptance** (`film27 --watch 30` on the stage 1 build): 5 keyboard opens and closes, 10 swipes, at 16.
3. **Stage 2 acceptance** (driven `film27` at 15, entries 600, 1280, 2000, about 75s; then at 16, about 75s): the
   thumbnails, the ride's tail, hover changes, closes under the menu bar.
4. **Optional probe** (only if B or H is pursued; the owner opens Mission Control by hand): the AX title check, and
   one test window with a backdrop blur over the names row. About 10s.

## 4. Stages

**Stage 0: a mock-up on film (no build, no takeover).** Offline, from thumbs1, b3-watch3 and r2: plates built as in A
from one resting 2x frame; names rendered with CoreText; composited onto every native frame of the opens, closes and
swipes at the boxes' places in labels.mov, so the mock-up moves exactly as today's labels did. Scored per frame:
native ink left showing, against today's boxes over the same frames; contrast across each plate's border; slivers past
the band's edge. Also re-measure the band-relative colour through the motions (the unknown above), our text against
WindowManager's at 2x, and the band along r1's grow rides.
- *The owner sees:* stills and a side-by-side clip of his own Mission Control with his names in Apple's font.
- *Checked by:* the scores; go only if the plates are invisible at rest and native ink shows in no more frames than
  with today's boxes.

**Stage 1: the names row.** `.nativeLook` in WindowManager's features; the 27 plate builder beside, not inside, 26's
`MissionControlCaptionLook`; the screenshot once the reader and the watch both have the row at rest for 2 frames, not
26's 0.3s; plates kept per background in `WindowManager/CaptionLooks`; a fresh capture each session, replacing a kept
plate mid-session only where it differs by more than 3 levels. With no kept plate for the background, that session's
labels are boxes, never "Desktop N" awaited. Thumbnails keep boxes: the names row's labels are hidden at every grow
already, so the style changes behind a hide. Names wider than the room truncate with "…": a label's ink may reach to
12pt short of its neighbour's ink, native or ours (`CaptionMatcher.labelWidth`, :57, replaced on the names row).
Preferences' note goes (R8).
- *The owner sees:* the names row in his names, the current one in its pill, unnamed spaces as macOS draws them;
  boxes as before under the thumbnails, and on the first open after a wallpaper change (both gone since: section 7).
- *Checked by:* unit tests on colour fixtures cut from r1 and r2 (fill rms under 1 level on held-out band; plate
  geometry against the measured ink boxes); run 2 through `cover.py` plus a plate check in shown.mov (no "Desktop"
  ink outside a label, no plate border over 4 levels at rest); then the owner's eye.

**Stage 2: thumbnails and hover.** At 15, a plate under every picture: from picture bottom + 0.5 (112.1) to 140,
the current desktop's ring bottom kept from the capture; the grow's tail at 15 (riding from +420ms, as #29) on the
thumbnail plates. At 16, a strip of the caption row at rest with the hovered caption erased (y 118-143, 26's strip
idea), each hovered label cropped from it, its top following the magnified picture's bottom; the plate-name decoupling
at hover changes and at the grow's cut. Plates and labels clipped at the menu bar's bottom (24pt) while the thumbnails
close (R18), today's boxes included.
- *The owner sees:* every label in the native look; boxes only for a session with no kept plates.
- *Checked by:* run 3 through `cover.py` and the plate check; the owner's eye at 15 and 16.

**Stage 3: freshness.** Plates refreshed from the watch's stream at rest each frame it changes (chroma plane, or BGRA
if the conversion can't be matched to 3 levels); live plates in the first open from the band's lower rows (G); a
second display; per-desktop wallpapers. Box fallbacks then all but go.
- *Checked by:* a `--watch` film taken just after the owner changes wallpaper.

**Stage 4, optional: the whole grow at 15.** Ride from the grow's start with each plate's fill moving from its names
patch to its thumbnail patch along the ride, if r1 shows the band there is that blend; else the grow stays hidden
until +420ms.

## 5. Risks, and where it could look worse than coloured boxes

- **"Desktop" peeking in motion.** Same cause as with boxes, but a white word half out from under a perfect-looking
  caption reads as a fault, where a box sliding a little reads as an overlay. The plate's room (5.5 up, 10.1 down,
  ±14 across) is about twice the box's (2.0, 5.6, ±7), so it should happen less often. Stage 0 counts both.
- **Slivers past the band's edge** when a label sits more than 6.5pt below the row (a lagging close, a leading open):
  dark band colour over the 15-20 levels brighter desktop. With boxes the whole box shows anyway.
- **Stale plates.** A kept plate over a band that changed (aerial or dynamic wallpaper, a full-screen app's space, a
  setting the signature misses) is a faint rectangle on every open until refreshed. Stage 1 refreshes each session;
  stage 3 each frame at rest.
- **The open's landing and the close's start:** if the 5-14 levels measured are real, plates flicker faintly as the
  row lands. Settled in stage 0: the band holds its rest colour there, and the levels were the menu bar's (6).
- **Menu-bar detail behind a caption** (smaller screens, long app menus, more desktops): ≤6 levels erased inside the
  plate, a faintly cleaner rectangle.
- **Busy or light wallpapers:** fill error grows with detail; text may not be white on a light band. Run 1 decides.
- **The current desktop at 15:** its ring sits 0.85pt above the caption's cap top, so the plate has no room upward
  unless it carries the ring's bottom from the capture; a thumbnail moving under it would then show the ring doubled.
- **Colour management:** a plate drawn in another colour space than the capture's comes out tinted. 26 drew in the
  capture's space; keep that.
- **The pill:** additive +34 on one wallpaper; read the delta from each capture rather than assume it.
- **Long names:** WindowManager lays its row out for "Desktop N" widths, so long names truncate on the names row where
  boxes didn't (a box may be as wide as the distance to its nearest neighbour's centre, less a gap).
- **The space's colour is gone** in the native look: names only, as on 26. The owner picks the style.

The style stays the owner's choice in Preferences, space colours by default. A stage that can't beat boxes in its
film's scores, or looks worse to the owner, stops there and the native look stays off on 27.

## 6. Stage 0 results (2026-12-03)

Offline and read-only, from b3-watch3, b3-watch1 and thumbs1: every frame of 37 opens and 31 closes, by keyboard and
by swipe, and 220 frames at rest. r2 gives the hover. Thumbnail frames are left out, since thumbnails keep boxes.

- **The plates** are built as in A, from one resting 2x frame per run: y 6-34pt, and across, the ink's centre
  ± (wider ink / 2 + 14).
- **Placement:** each frame, the plate goes where that run's `motion.log` "ours" lines put the label, so it moves
  with the label's centre. Today's box is the "ours" rect.
- **Ink** is native caption pixels over 150 levels, in each caption's window at the row's offset, with the menu
  bar's own text and the pointer taken out. A frame counts as showing ink when 6px (1.5pt²) or more fall outside
  every cover.

The images, the per-frame scores and the scripts are in the session's scratchpad, `nl27/stage0/`, with an
`index.md`.

**Gate: pass.** The plates are invisible at rest, and native ink shows in fewer frames under plates than under
today's boxes, in every kind of motion.

At rest:

| Check | Result, levels |
|---|---|
| Native ink past a plate | 0 of 220 frames |
| Inpainted ink against the true band (42 masks, 2 runs) | luma rms 0.18, p99 1.0, max 1.7; RGB rms 0.27 |
| A plate's edge against the band, in its own session | 0.0: outside the ink, a plate is the band |
| A plate kept from a session 3.2h before or 2.6h after | mean 0.00, p95 0.4-0.6, max 4 |
| Our "Desktop 5" against WindowManager's | ink mass -0.1%, best fit at 0,0px, mean alpha diff 0.022 |
| The pill's lift over the band | +35.0, +35.0, +35.1 (R, G, B) |

Frames where native ink shows past each cover. "Frames" counts labelled frames with caption ink on screen, and the
number in brackets is the events of that kind:

| Motion | Frames | Past the box | Past the plate | Events with any, box / plate |
|---|---|---|---|---|
| Open, keyboard (10) | 158 | 5 | 1 | 1 / 1 |
| Open, swipe (27) | 607 | 38 | 20 | 8 / 5 |
| Close, keyboard (3) | 25 | 10 | 6 | 2 / 2 |
| Close, swipe (28) | 561 | 126 | 52 | 21 / 8 |
| All | 1351 | 179 | 79 | 32 / 16 |

- **Why ink shows: the motion, not the plate.** All 79 frames with ink past a plate have the label 5.2-44.5pt
  above the row, median 10, and so do 176 of the 179 past a box. Two misses cause most of them:
  - The close's start runs 1-2 frames early: in a keyboard close the labels leave at +42ms and the row at +76ms.
  - In some swipes, the labels go with the fingers while the row stays put: one rises 8-10pt for 150ms.

  The labels are within the box's room in 1128 of the 1351 frames, and within the plate's in 1246. In one frame
  the labels were hidden while ink showed (b3-watch1 1038), the same under either cover.
- **The band at the open's landing and the close's start is its rest colour.** The 5-14 levels in 1 were the menu
  bar and the pointer:
  - The open's last 4 moving frames (130): between captions, the band at caption depth is within 0.24 levels of
    rest (p95, worst column 3). A plate at the native row's own offset steps 0.34 at its edge (p95).
  - The close's first 3 moving frames (61): the plate's edge steps 0.92 (p95), max 3.0. Columns between captions
    reach 25 levels there. The cause is the menu bar's status items, Spaceman's own menu-bar labels among them,
    fading in over the row while the row is still at rest.
  - In one fast swipe open the menu bar's icons are still fading in the last frame (b3-watch1 700), 12 levels at a
    plate's edge.
- **Plate edges in motion,** at Spaceman's places: 1.2-2.0 levels (p95), max 5.1. The most is where the menu bar's
  background crosses the band.

Costs the gate doesn't count:

- **Slivers past the band's bottom:** 8 frames over 1pt (11 over 0.5pt), up to 7.5pt, against 1 frame for boxes.
  The desktop under the band is 14-34 levels brighter than the band (median 16).
- **The menu bar under the plates:**
  - **When:** in the open's first frames, the close's last, and the close's first while the menu bar's items fade
    in.
  - **What:** a plate covers the menu bar's text and icons with band: 223 frames with 30px or more under a plate,
    against 178 under a box, and 3x the pixels.
  - **How it looks:** a box covers the same frames, but where a box sits over the menu bar, a plate leaves a gap
    in it (image 4, row 2: "Help" cut).
- **Name centring:** WindowManager centres a caption's ink, not its AX frame, and the two differ by up to 0.73pt.

How tall a plate should be, from the same frames:

| Plate bottom | Ink past it | Slivers over 1pt |
|---|---|---|
| 34pt (built) | 79 | 8 |
| 36pt | 60 | 22 |
| 38pt | 39 | 41, median 3pt |
| 40pt | 34 | 107 |
| Today's box | 179 | 1 |

What stage 1 changes because of it:

- **Plate bottom at 38pt, not 34.** It halves the frames with ink showing again, from 79 to 39, for 41 frames with
  a 3pt strip about 16 levels darker than the desktop under it. That reads far less than a white "Desktop".
- **Place by the capture's ink:** the plate's rect and the name's centre come from the ink measured in the capture,
  not the AX frame.
- **Keep plates per background,** with the 3-level rule. On one wallpaper, kept plates held within 0.6 levels
  (p95) over 6 hours.
- **The menu bar:** accept it in stage 1 and judge it in run 2's film. Carrying the menu bar in a plate needs
  stage 3's live plates.
- **Run 2 adds a colour check.** Stage 0 composited in the film's own pixels (yuv420p, chroma at half resolution),
  so the app's drawing, its colour space included, is first checked in run 2's shown.mov.
- **The motion, outside this plan:** the close's early start and the swipes that run ahead of the row cause most
  of the ink showing, under boxes and under plates. They are worth their own measured fix, film first. Plates make
  those frames read worse: a white "Desktop" under a native-looking name.
- **Not covered by stage 0:**
  - r1's grow rides.
  - A side-by-side clip.
  - The hover in motion: the hover image is one still at rest, since r2 has no `motion.log`.

  All three go to stage 2.

## 7. Plates cut from a clean band (2027-01-01)

Stage 1 shipped a plate per caption, captured where the caption was. The owner's `motion.log` from 2026-12-28 to
2027-01-01 then had 12 of 45 openings in black boxes throughout: after a desktop was added or removed, as every plate
was 1pt or more from its caption; and after the background's signature read differently once, as every plate was
dropped. A caption drawn once as a box stayed one until Mission Control closed. Thumbnails had no plates at all.

- **One band for a row.** At rest, once a session, the whole row is captured and everything that isn't the bar filled
  in: each pixel 15 levels or more off its column's own colour in any channel, with 1.5pt round it. That takes the
  captions (150 off), the pill (35) and the ring, and leaves the menu bar's ghost (6 at most). The bar is fixed to the
  screen, so a plate for any name is cut from the band wherever its caption sits.
- **Never of anything else.** A capture whose captions, in the middle, sit over 1pt up or down from their rest, or that
  shows fewer than half of them, makes no band, and is tried again, 4 times at most. Titles taller than "Desktop N",
  with an emoji or an accented capital, are left out. A switch, with Mission Control open, to a space with another
  wallpaper drops a capture under way and waits 1s before the next: how long the bar takes to change isn't filmed. A row sliding along makes as good a band: the
  bar doesn't slide with it. `motion.log` notes how far along the captions sat from where they were laid out, which at
  other than 15 thumbnails nothing has filmed (`WindowManagerRow.filmShift`).
- **Kept past a change.** Each row of each display keeps its last 4 bands, each over its own background. Over a background never
  captured the latest is worn until this opening's capture lands. What changed is written to `motion.log`.
- **Thumbnails at full size,** checked on thumbs1, 15s in: the pictures end at 112.0, the current one's ring runs from
  112.5 to 116.0, and the ink from 116.0 to 127.0. A plate runs from 112 to 140; the current desktop's from 116,
  opaque at once.
- **On the films at rest,** a plate leaves nothing of its caption: every pixel under it, off its name, is within 4
  levels of the bar's, on the names row and under thumbnails (`CaptionBandTests`).
- **Cost,** optimised, at 2560pt and 15 desktops: a band 50-80ms, off the main thread; 15 plates 6-10ms, on it, when
  the row's names or places change; 40-50KB a band on disk.
- **Not covered:** thumbnails that magnify, from 16 desktops on 2560pt, whose one caption follows its picture. Their
  labels stay boxes.
