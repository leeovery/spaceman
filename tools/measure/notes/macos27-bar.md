# macOS 27's Spaces Bar, measured from film

Measured on 2026-11-28 from two filmed runs on macOS 27 (Darwin 27.2): `runs/r1` with 15 desktops and `runs/r2` with
16, plus the entry log of `runs/e2`. All from `native.mov`. Every number is in points, y down from the top of the
main display (2560x1440pt at 2x), and every AX position is a button's centre.

Sections 7 and 8 were added on 2026-11-30 from `runs/swipe1` (a `film27 --watch` film of the owner's own trackpad
swipes, 16 desktops, Spaceman 2.1.0 running) and from the opens in r1, r2, e2 and `runs/probe`.

On 2026-12-03 the screen watch was removed from Spaceman at the owner's decision: he wants no stream of the screen,
which had macOS show its recording indicator at every open and added load, and the labels look as good or better on
the motion model alone. Section 7's watch notes are kept as history.

The scripts are in `tools/measure/analysis/`; how to rerun them is at the end. "Measured" means read from pixels.
"Inferred" is marked as such.

## The short version

- **15 and 16 desktops are different bars.** At 15, every thumbnail has a caption under it, and the bar doesn't
  magnify. At 16, the thumbnails have **no captions**. Only the thumbnail under the pointer shows one, and the bar
  magnifies around the pointer.
- **The names row** sits in a 40.5pt band at the top. Each caption is centred on its AX centre to within 0.2pt, and
  its baseline is 6.0pt above the AX button's bottom edge (y 26.0). This is the same at 15 and 16.
- **The grow at 15:** the names captions (about 14pt) crossfade into the thumbnail captions (about 12pt). The two
  share their left edge. The captions ride down from y 16 to y 116 and across, moving up to 491pt.
  - The first frame throws them **11pt up**.
  - Motion starts 41–55ms after the pointer reaches y 40, and settles about 650ms after it.
- **The grow at 16:** the names captions **cut out in one frame**, with no fade, 35-68ms after the pointer reaches
  y 40. With the pointer still at y 15 over a desktop, that desktop's caption then rides in with the band and rests
  under its picture (corrected on 2026-11-29; this said nothing takes their place: section 2).
- **AX at 16** leads the film by about **20ms** while the bar magnifies. At that lag, the AX centres match the film to
  0.28pt rms.
- **AX at 15** puts the thumbnails too far apart. The error grows by 0.5pt a desktop, reaching 7.5pt at Desktop 15.
- **Every close slides the bar straight up, without fading.** The first moved frame comes 31–61ms after AX reports
  `bar closed` (99ms once, across a gap in the film).
- **Leaving the bar** keeps it expanded until Mission Control closes or the pointer comes back, at both counts.
  - At 16, the magnification relaxes and the strip draws in 28pt at each end.
  - At 15 nothing moves, unless the strip was off centre: entered at x 600, it slides back after the pointer leaves.
- **The films drop or repeat frames in every fast motion.** Of the frames in a motion, 10-25% showed what belonged a
  refresh earlier or later. Each fit below is given on the on-time frames, with the error on all of them alongside.
- **A swipe moves the names row in proportion to its progress, as on 26** (section 7). Its offset from rest is
  −44·(1 − |p|) while opening and −44·|p| while closing, 44–60ms behind the progress events. The 44pt travel is the
  band's 40.5pt and 3.5pt more: the bar starts 44pt above rest, so nothing shows until |p| reaches about 0.12.
- **After the fingers lift, the bar finishes on a spring.** Critically damped, ω ≈ 23/s, released at rest from
  wherever the bar is at the lift, with no delay. It settles about 290ms after the lift, whatever the distance left
  or the finger's speed. All 7 swipes finished the way they were going; none snapped back. A close let go slower
  than about 0.5 |p|/s springs back (section 7, lee-clip-1400's log). A close's finish holds a refresh or three,
  then catches up ahead of that spring, furthest after a flick: the app's is fitted to the owner's logs and the films
  together (section 7, the model alone against the row).
- **The keyboard open is the same spring** (section 8), from 44pt above rest, released about 10ms after 1508. The
  bar first shows 31–62ms after 1508, already at −35, and rests 298–329ms after it. The close from the names row
  fits the same spring as well as section 4's curve.
- **1508 comes at the start of every open and close**, within 5ms of AX's jump, and again about 13ms after the
  lift of a swipe that closes.

## 1. Resting geometry

### Names row (15 and 16 alike)

Measured over 7 frames a run, each just before a `mark enter`, `click names` or `escape names`: 75 captions at 15
and 80 at 16.

- **AX buttons:** 190x129 at centre y -32.5, so the top is at -97 and the bottom at 32. The centres sit at
  634.5 ... 1922 at 15, and 586.5 ... 1970 at 16.
- **Band:** y 0 to 40.5. AX's group is (0, 0, 2560, 40).

The caption text box:

| | value |
|---|---|
| text centre x − AX centre x | +0.20 (−0.25 … +0.74) |
| width, "Desktop 1" | 61.0 |
| width, "Desktop 2"–"Desktop 9" | 63.5–64.5 |
| width, "Desktop 10"–"Desktop 16" | 67.5–70.9 |
| cap top / baseline / descender bottom | 16.09 / 26.00 / 28.48 (0.01 spread) |
| cap height | 9.91 (≈ 14pt SF Pro) |
| baseline − AX bottom | −6.00 |
| ink contrast at rest | 162–175 luma levels (138 on the pill) |

The pill behind the current desktop was Desktop 15 in both runs:

| | value |
|---|---|
| x | AX centre ± 47.0 (94 wide); centre exactly on the AX centre |
| y | 8.0 to 32.0 (24 tall); its bottom is the AX bottom |
| corner radius | ≈ 5 (fitted to the edge's inset row by row) |
| padding beside the text | 12.0 left, 11.75 right |
| brightness | luma 115–118 on a band of 80–83 |

At 15 only, an add-desktop "+" sits at x 2524–2544, y 15–27.5 in the names row.

### Thumbnails at 15

Measured on 10 resting frames from r1: the pointer at rest off the bar, or at rest on the end thumbnails. Every
frame agreed to 0.5pt.

- **AX cells:** 160.27x108.81 at centre y 77.5. The centres run 144, 306.5, 468.5, … 2416, a pitch of 162 and
  162.5 in turn.
- **Pictures:** 134.5x76.24, with the top at 35.38 and the bottom at 111.62. That is 0.839 of the cell's width and
  0.701 of its height. A picture's centre y is 73.5, which is AX centre y − 4.0.
- **Ring around the current desktop:** 4.25pt outside the picture at the sides and 4pt at the top, so 143 wide.
- **Band:** its bottom is at 146.5. AX's group is (0, 0, 2560, 146).
- **The "+":** at x 2524–2544, level with the middle of the pictures.

A picture's centre x against its AX centre x:

| desktop | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| film − AX | −0.75 | −1.0 | −1.25 | −2.0 | −2.5 | −3.25 | −3.75 | −4.25 | −4.75 | −5.25 | −5.75 | −6.25 | −6.75 | −7.25 | −7.5 |

So the filmed pitch is 161.8 against AX's 162.3, and the film's row is centred 4pt left of AX's.

The same rows fit a uniform scale as well as the per-place rule. The inputs are the AX centres `ax.py runs/r1 2243.7`
prints (the sample at 2243.2278: 144, 306.5, 468.5, 631, 793, 955.5, 1117.5, 1280, 1442.5, 1604.5, 1767, 1929,
2091.5, 2253.5, 2416) and the film − AX row above. A least-squares line gives film ≈ 0.99683·AX − 0.09: rms 0.14pt,
worst 0.33. The per-place rule, film = AX − (0.25 + 0.5·n), has rms 0.18pt, worst 0.50. With one count (15) at one
width (2560pt) the two can't be told apart: a scale would hang on where the row sits, a per-place step wouldn't.

The caption under every picture:

| | value |
|---|---|
| caption centre x | the picture's centre to within 0.5pt; AX centre − 0.49 (Desktop 1) … − 7.14 (Desktop 15) |
| cap top / baseline | 116.47 / 124.97 |
| cap height | 8.50 (≈ 12pt SF Pro) |
| baseline − picture bottom | 13.35 |
| baseline − AX cell bottom (131.91) | −6.94 |
| width, "Desktop 1" | 53.05 |
| width, "Desktop 2"–"Desktop 9" | 55.3–56.2 |
| width, "Desktop 10"–"Desktop 15" | 58.7–61.6 |

Hovering a thumbnail at 15 shows a white close button, about 22pt across, over the picture's top-left corner, at
y 26–48. The captions don't change.

### Thumbnails at 16

Measured on 14 resting frames from r2, and on 2752 frames of the sweeps (section 3).

- **AX cells:** 150x101.84 at centre y 77.5 when not magnified. Every entry x lays them out the same way: the e2 log
  for x 300, 600, 900, 1280, 1700, 2000 and 2300 puts Desktop 1 at 111 and Desktop 16 at 2449, with only the
  magnification differing. Their span is 36…2524 AX, which puts the pictures at 48.0…2512.5.
- **Pictures:** 127x71.23 when not magnified, with centre y 74.0, which is AX centre y − 3.5. A picture's centre x
  matches its AX centre to within 0.25 at rest.
- **Magnified pictures:**
  - an AX width of 171 gives a picture 144x81.2, from y 32.9 to 114.1;
  - 178 gives 150x84.8, from 30.9 to 115.6;
  - 185 gives 156x87.7, from 29.5 to 117.1;
  - in general, film width = 0.840 × AX width + 1.5, with an rms of 2.0pt (section 3).
- **Ring:** the same 4pt as at 15, so 135 wide around a 127 picture.
- **No "+" button.**
- **Captions:** none, except under the thumbnail the pointer is over. That caption shows while the pointer's x is
  over the picture itself, at both heights filmed: on the pictures' rows, and at y 15, above them, where the caption
  under the pointer's x shows as the bar grows (section 2). Resting at x 40, left of Desktop 1's picture, Desktop 1
  magnifies but has no caption.

The hovered thumbnail's caption, measured on 1979 captions:

| | value |
|---|---|
| caption centre x − picture centre x | +0.14 (p5 −0.54, p95 +0.71) |
| baseline, pictures 152–160 wide (most hovers) | 133.78 |
| baseline, pictures 145–152 wide | 131.70 |
| baseline against picture width | 0.267 × width + 91.65 |
| baseline − picture bottom | 16.4 (p5 15.4, p95 17.2) |
| baseline − AX cell bottom | ≈ −6.5 (inferred from a 185-wide cell: bottom 140.3) |
| cap height | 8.47, at every magnification |
| width, "Desktop N" | median 56.2 |

### Agreement between AX and the film

| | AX against the film |
|---|---|
| names row, x | caption centre = AX centre + 0.2 (worst 0.74) |
| names row, y | baseline = AX bottom − 6.00 exactly |
| 15, thumbnails, x | film = AX − (0.25 + 0.5·n) for Desktop n: worst 7.5pt at Desktop 15 |
| 15, thumbnails, y | picture centre = AX centre − 4.0; caption baseline = AX bottom − 6.94 |
| 16, thumbnails at rest, x | within 0.25 |
| 16, while magnifying | AX leads the film by 20ms; at that lag, centres 0.28 rms (worst 8) and widths 2.0 rms |
| 16, y | picture centre = AX centre − 3.5 (−4.0 magnified); hovered caption baseline ≈ AX bottom − 6.5 |

Inferred: the caption's baseline sits 6.0–6.9pt above the AX button's bottom in all three layouts. So one rule,
baseline ≈ AX bottom − 6.5 ± 0.5, places it from AX. At 15, x needs the per-desktop correction in the table above.

## 2. The grow: the pointer reaching the names row

The driver glides the pointer up x = entry at 120Hz; one step takes it from y 41.2 to y 15. Times below count from
that step, the pointer's first sample at or above y 40.

Three grows a run started from a resting names row: entries 1280, 600 and 2000. The closes round's two grows began
while Mission Control was still opening (AX switched 184–195ms after the pointer). They are not fitted.

### When it starts

| run | grow | AX names → thumbnails | captions: last still frame, first moved | band: last still, first moved |
|---|---|---|---|---|
| 15 | entry 1280 | +41 | +41, +57 | +57, +74 |
| 15 | entry 600 | +28 | +38, +55 | +55, +71 |
| 15 | entry 2000 | +34 | +37, +71 | +71, +87 |
| 16 | entry 1280 | +37 | names cut between +45 and +62 | +78, +95 |
| 16 | entry 600 | +27 | names cut between +35 and +52 | +52, +68 |
| 16 | entry 2000 | +27 | names cut between +35 and +68 | +68, +85 |

- **AX switches in one step**, from the names-row layout straight to the final thumbnail layout, 27–41ms after the
  pointer. No AX sample is logged mid-move. At 16 the first layout is already magnified around the pointer.
- **At 15, the captions start** 41–55ms after the pointer: the interval common to all three grows. Against AX, the
  common interval is 10–16ms after the switch. AX is not a tighter reference than the pointer: grow by grow, the
  captions start anywhere from 0 to 37ms after it.
- **The band starts one frame after the captions.**

### At 15: the captions ride from the names row to under the thumbnails

Measured on 15 captions in 3 grows, after removing captions hidden under the pointer. That is 43 tracks and 1189
frame samples.

- **The first frame** throws every caption 11pt up: its ink box goes from y 15.5–28 to 4.5–17.5, and its x moves
  +1.5pt. It holds there for about one frame, then everything descends.
- **x:** the captions travel from their names-row positions to their thumbnail positions. Desktop 1 goes from
  634.5 to 143.5 (−491pt) and Desktop 15 from 1922 to 2408.6 (+487pt).
- **y:** the ink box ends at 115.0–126.5.
- **It settles** 650–700ms after the pointer.
- **The crossfade:**
  - Both captions show from the first frame to about +241ms, about 11 frames.
  - The two share their left edge. The outgoing names caption is 7.5–9pt wider, so its last digit sticks out past
    the incoming one.
  - The names caption is the stronger of the two until about +130ms. After that, its opacity, from the ink past the
    incoming caption's right edge, runs: 0.29 at +141, 0.21 at +157, 0.15 at +174, 0.11 at +191, 0.07 at +207,
    0.04 at +224, 0.02 at +241, and 0 from +257.
  - The box around all the ink is the names caption's width (median 64.5) until +174ms, and the thumbnail caption's
    (57) after it.
  - Neither caption scales: each keeps its own size and fades.

Fits from the pointer reaching y ≤ 40, all three grows pooled:

| part | delay | duration | curve | samples | rms / worst (on all) |
|---|---|---|---|---|---|
| caption left edge, x (shared by both captions; from rest) | 105ms | 544ms | (0.160, 1.089, 0.493, 0.980) | 924 of 1189 | 0.60 / 2.78 (3.97 / 23.8) |
| caption ink top, y (from the jumped position 4.5 to 116.0) | 105ms | 628ms | (0.143, 1.033, 0.301, 0.992) | 986 of 1145 | 0.48 / 1.84 (1.46 / 5.67) |
| caption ink bottom, y (17.5 to 126.5) | 105ms | 453ms | (0.153, 0.744, 0.258, 1.002) | 981 of 1145 | 0.47 / 1.68 (1.45 / 5.40) |
| band bottom (40.5 to 146.5) | 106ms | 421ms | (0.153, 1.152, 0.780, 0.939) | 88 of 98 | 0.56 / 1.96 (1.90 / 10.5) |
| pictures' bottom edge (from about 34, when they first show, to 111.5) | 139ms | 475ms | (0.220, 0.986, 0.407, 0.982) | 73 of 73 | 0.30 / 1.38 |
| first picture's left edge (to 76.0) | 139ms | 504ms | (0.217, 1.038, 0.402, 0.979) | 71 of 73 | 0.56 / 2.12 (1.12 / 6.72) |

Timed from the AX switch instead, the same parts fit with delays 22–101ms and slightly larger errors. For example,
caption x: 63ms, 587ms, (0.156, 1.067, 0.426, 0.986), rms 0.67, worst 2.50 on 883 of 1189.

Read these with three things in mind:

- **The 11pt jump is a step**, made at the first frame, 41–55ms after the pointer. The y fits start from the jumped
  position, so a label replaying them must jump at the start too.
- **The left fit counts.** The y fits put their start at 105ms, but the captions are already moving from about 60ms:
  from 4.5 to 8 by about 70ms, and 26.5 by about 90ms. The curves' steep starts (y1 > 1) absorb this.
- **The "on all" numbers are the real worst case.** The left-out samples are frames shown a refresh early or late:
  one fast-moving frame is 20–40pt. The grows also start up to 16ms apart against the pointer, and that is in the
  pooled error.

The pictures slide in from above the top of the screen. They first show between +121 and +141ms, as a strip of their
bottoms, and are fully on screen (bottom past 76) by about +207ms. They move with the captions: the picture bottom
and the top of the caption ink keep a 3.5pt gap throughout (4.5pt to the incoming caption alone).

### At 16: the names captions cut out, then the band grows

- **The names captions are at full contrast** (168, as at rest) and at their resting place in the last frame they
  show. In the next frame they are gone, with nothing caption-like left in the top 30pt. The cut comes between +35
  and +68ms after the pointer: 8–41ms after AX switches, and before the band starts to move.
- **The band then grows** from 40.5 to 146.5, before any picture shows: delay 53ms, duration 472ms,
  (0.359, 0.146, 0.000, 0.995). That rests on 114 of 137 samples, with rms 0.52 and worst 2.18. On all of them, the
  rms is 2.26 and the worst 11.1.
- **The pictures follow later and faster.** Their bottom edge: delay 152ms, duration 243ms,
  (0.261, 0.869, 0.268, 0.943), rms 0.94, worst 2.96, on 118 of 119.
- **The strip's ends:**
  - left: delay 153ms, duration 334ms, (0.185, 1.052, 0.347, 0.979), rms 0.32, worst 2.37 on 100 of 119;
  - right: 154ms, 336ms, (0.168, 1.056, 0.343, 0.981), rms 0.33, worst 2.21 on 99 of 119.
- **The hovered caption rides in with the grow** (corrected on 2026-11-29; this said no caption appears). The pointer
  stays at y 15, above the pictures, yet in e2 the caption of the desktop under the pointer's x showed in 6 of the 7
  grows: entries 300, 600, 900, 1700, 2000 and 2300. It didn't at 1280, whose x falls between two AX cells.
  - **Checked by eye** at entry 300, with AX switching at 7871.071 (`sheet.py` and `crop.py` on the native film):
    - Frame 63 (+57ms) has nothing below the band.
    - "Desktop 2" first shows in frame 64 (+74ms). It is drawn twice, two copies a few points apart fading across
      each other, and rides down with the band.
    - It rests under Desktop 2's picture by frame 90 (7871.595).
  - **Measured on the same grow** with `mc27.find_text`, it grows from about 10pt to the hovered caption's 12pt
    (cap height 8.47) as it comes down:

    | frame | time | left | cap height | baseline |
    |---|---|---|---|---|
    | 66 | 7871.178 | 348.0 | 7.1 | 100.0 |
    | 68 | 7871.211 | 307.0 | 7.6 | 116.5 |
    | 70 | 7871.245 | 284.6 | 8.0 | 125.5 |
    | 72 | 7871.278 | 269.6 | 8.2 | 131.7 |
    | 76 | 7871.345 | 263.5 | 8.4 | 134.2 |
    | 90 | 7871.595 | 261.5 | 8.5 | 135.0 |

  - **At all six entries**, `cover.py`'s detector first finds it 91–108ms after AX switches, at y 92–111 and 24–86pt
    to the side of where it rests. That misses the crossfaded first frames the eye sees at entry 300. It
    settles to an ink box at y 126–137 under the hovered picture, and is found in 30–31 of the 39–42 frames the
    pointer holds y 15.
  - **r2's grows at entries 600 and 2000 show it too**, found by the same detector, so this note was wrong for r2 as
    well. Both also show it in one stray frame at x 63–133, y 110–125, over the desktop below the still-closed names
    band: frames 1408 (7816.929, +25ms) and 2670 (7839.045, +41ms). Frames 1406–1430 were checked by eye. r2's three
    grows at 1280 show none.

## 3. Magnification at 16, while hovering

Measured on 2752 film frames in the sweeps, every one with all 16 pictures found, and 2166 AX samples logged in the
same time.

- **AX leads the film by 20ms.** Each frame was compared with the AX sample in force at the frame's time + L, for
  L from −60 to +160ms in 4ms steps, then in 1ms steps around the best.
  - Both the widths (through a fitted line) and the centres are best at L = −20ms. That is, the film shows what AX
    reported 20ms earlier.
  - At −20ms, centres agree to 0.28pt rms (worst 8) and widths to 2.0pt rms. At L = 0 they agree to 1.11 and 2.37.
  - film width = 0.840 × AX width + 1.47.
  - AX logs a change every 19.3ms (median; p10 9.9, p90 20.5) while the pointer moves.
- **The hovered caption moves with its picture but doesn't scale.**
  - Its centre stays on the picture's centre (+0.14, p5..p95 −0.54..+0.71).
  - Its baseline follows the picture's bottom edge as the picture grows: baseline = 0.267 × width + 91.65.
  - The text stays at cap height 8.47.
  - It changes desktop in one frame, from full contrast to full contrast, with no crossfade. In 30 hover changes, one
    frame showed two captions.
  - It vanishes while the pointer is between two pictures.
- **The strip never slides.** In all three sessions and all seven phases, including the rests at x 8 and x 2552
  (`to left edge`, `to right edge`), the first picture's left edge stayed at 48.0 and the last one's right edge at
  2512.5. The magnification squeezes the neighbours inside that fixed span.

## 4. The closes

Measured on every close in both runs: 6 Escape closes from the thumbnails, 4 Escape closes from the names row (2 of
them, the warm-ups, during the open), 4 click closes from the thumbnails and 2 from the names row.

The tracker matches the bar's detail against the frame before the key, moved up s points. It counts only rows below
26pt for the thumbnails, since the menu bar comes back over the top. It also tracks the band's bottom edge at
x 2–30, and that edge stays on screen longer.

- **How the bar goes:** it slides straight up, without fading or scaling. The match gain stays 0.96–1.0 while the bar
  is on the film.
  - From the names row it slides up until it is off the top. The captions are gone once it has risen 28.5pt, and the
    band once it has risen 40.5pt.
  - From the thumbnails the bar slides up and goes under the menu bar, which comes back over the top 24pt in the
    same frames. Mission Control's dimming lifts at the same time.
- **AX reports `bar closed` before the bar moves**, every time, in all 14 closes from rest. The last still frame
  comes 14–49ms after it and the first moved frame 31–61ms after it (99ms in one Escape close at 15, whose last still
  frame is 50ms before its first moved one).

When each close started:

| close | AX `bar closed` | first frame moved (frame before → first moved) |
|---|---|---|
| Escape, names row (15) | +112 | +134 → +167 |
| Escape, names row (16) | +107 | +141 → +157 |
| Escape, thumbnails (15) | +131, +143, +120 | +153 → +169, +173 → +190, +169 → +219 |
| Escape, thumbnails (16) | +118, +126, +128 | +162 → +179, +160 → +176, +170 → +187 |
| Click, names row (15) | +64 (+19 after up) | +90 → +107 after down; +45 → +62 after up |
| Click, names row (16) | +60 (+17 after up) | +99 → +115 after down; +56 → +72 after up |
| Click, thumbnails (15) | +65, +63 (+24, +19 after up) | +98 → +114, +92 → +109 after down |
| Click, thumbnails (16) | +76, +70 (+31, +25 after up) | +110 → +127, +84 → +101 after down |

Times count from the key or from click down. Click up came 40–45ms after click down.

How far the bar rose. Rows are frames, about 16.7ms apart, from the first that moved:

| close | rise, pt |
|---|---|
| names row (click or Escape, both runs alike) | 3.5, 9.5, 16.2, 22.5, 27.8, 32.0, 35.5, 38.0, then off the film |
| thumbnails, by the band edge (16, click) | 15.6, 37.5, 60.2, 80.6, 97.6, then under the menu bar |
| thumbnails, by the bar's detail (Escape) | 10, 30.5, 53.5, 75, 93, 108, then gone |

The names row starts at about 0.38pt/ms and slows down. The thumbnails go at an even 1.2–1.4pt/ms and leave the
film within 6 frames, so their end and the shape of their finish lie off the film.

During the thumbnails' rise the band's edge runs one frame ahead of the pictures. They are separate layers, updated
in different frames.

Fits, with `closes_fixed.py` on the closes from rest (warm-ups left out):

**The names row**, on the band's bottom edge, pooling 2 click and 2 Escape closes from both runs, with the travel
fixed at 44pt:

| timed from | delay | duration | curve | samples | rms / worst |
|---|---|---|---|---|---|
| AX `bar closed` | 27ms | 243ms | (0.222, 0.060, 0.270, 1.005) | 34 | 1.48 / 3.18 |
| click up (clicks only) | 52ms | 230ms | (0.275, 0.333, 0.290, 0.945) | 18 | 1.54 / 2.29 |
| the key, or click down | 88ms | 254ms | poor fit | 34 | 6.23 / 12.6 |

- **The travel is inferred.** 44pt is what each single close solved to when its end was left free. The band shows
  until 38pt of rise.
- **Time this close from AX.** Escape and the click reach AX at different delays, so timing from the input doesn't
  fit.
- **Click and Escape run the same motion.** Fitted alone, r2's click and Escape closes gave the same curve to
  three decimals: 219–221ms, (0.238, 0.006, 0.28, 0.92), travel 44pt.

**Checked on 2026-11-30** (`keyboard.py`): r1, r2, e2 and probe hold 5 closes from a resting names row: r1's and r2's
click and Escape, which the fit above was made on, and probe's Escape (Ctrl+Up open, Escape at 80094.757), which is
new. e2's closes are all from the thumbnails.

| close | AX `bar closed` after the input | 1508 against AX | the fit above: rms / worst, pt |
|---|---|---|---|
| r1, click | +64ms | not logged | 2.03 / 3.02 |
| r1, Escape | +112ms | not logged | 1.36 / 2.20 |
| r2, click | +60ms | not logged | 1.25 / 1.95 |
| r2, Escape | +107ms | not logged | 0.18 / 0.41 |
| probe, Escape | +123ms | **+1.7ms** | 1.29 / 1.89 |

- **The fit holds on the new close.** probe's Escape, fitted alone (`closes.py runs/probe`), gives 20ms after AX,
  219ms, (0.238, 0.004, 0.282, 0.924), travel 44pt, rms 0.06: r2's curve to the third decimal.
- **1508 is AX's `bar closed`, on the window server's clock.** It came 1.7ms after the AX sample; AX is sampled
  every 10ms, so the two are one moment. Time the close from 1508: the bar starts about 20ms after it.
- **The 5 pooled**, travel 44: 19ms after AX, 261ms, (0.251, 0.010, 0.238, 1.025), rms 1.35, worst 2.77 on 48.
- **It is also the open's spring** (section 8): a critically damped spring from rest at 0 towards −44, ω 24.75/s,
  released 30ms after AX, fits these closes with rms 1.38, worst 2.73: as well as the curve.
- **probe's Escape from the thumbnails was odd:** AX reported `bar closed` 332ms after the key (120–143ms in r1
  and r2), and 1508 came 434ms after that. It is one close, 14ms after the probe's AX record; nothing is concluded
  from it.

**The thumbnails: no fit is good enough to use.**

- **The start:** the first moved frame comes 31–61ms after AX `bar closed` in 7 of the 8 closes, and 99ms in one.
  That one has a 50ms gap in the film.
- **The speed:** about 20pt a frame (1.2–1.4pt/ms), so a refresh's jitter is a 20pt error.
- **What the fits gave:** with the travel fixed at the band's height (146.5pt) and timed from AX, the band edge fits
  with delay 19ms, 206ms, and worst 24pt on 60 of 67 samples. The detail fits with worst 0.8pt, but only on 73 of
  109 samples.
- **Why:** the bar is under the menu bar or off the film within about 6 frames, so the end and the shape of the
  finish are not on these films.

## 5. Leaving, and entering again

Measured on 3 leaves a run.

- **Confirmed: the bar stays expanded.** After `mark leave` it stayed as thumbnails for the whole 1.22s until
  `mark enter again`, in all 6 leaves. AX stayed in the thumbnails layout throughout.
- **At 15, the strip doesn't move**, unless it was off centre. The two centred sessions showed no change at all.
- **At 16, the hover caption goes and the strip draws in:**
  - The caption goes as soon as the pointer leaves the picture.
  - 11–26ms after the pointer leaves the band (y > 146), AX switches to an unmagnified, contracted layout: cells
    150.125 wide, Desktop 1 at 139 and Desktop 16 at 2421.
  - The film follows. The magnified picture shrinks back to 127 (widest picture: delay 81ms from the pointer
    leaving, 95ms long, rms 0.40 on 205 of 218), and the ends draw in 28pt each: the first picture's left edge goes
    from 48 to 76 and the last one's right edge from 2512.5 to 2484.5.
  - First picture centre: delay 76ms after the pointer leaves the band, duration 289ms,
    (0.351, 1.044, 0.471, 0.912). That rests on 217 of 218 samples, rms 0.36 and worst 1.89.
  - It settles by +350ms.

### 15, entered at x 600

- **During the sweeps the strip did not slide at all.**
  - AX put Desktop 1's centre at 600, and the film at 598.0–603.5 across all 576 frames of the sweeps.
  - Only 13 pictures were on screen: Desktop 13 was cut off by the right edge, and Desktops 14 and 15 were off it.
  - The pointer's rest at x 2552, the right edge, did not bring them in.
- **After the leave, it slid back** to the centred layout (Desktop 1 at 143.2):
  - AX reported the centred layout 23ms after the pointer left the band.
  - The film started moving between +30 and +63ms.
  - First picture centre: delay 58ms after the pointer left, duration 631ms, (0.358, 0.967, 0.159, 0.994). That
    rests on 60 of 73 samples, rms 0.44 and worst 2.5; on all of them, the rms is 6.1 and the worst 35.6, from frames
    shown a refresh off. It is one slide, so this curve needs more film before it is relied on.
- **At 16, entry x makes no difference** (e2, section 1).

## 6. Other things a label over these captions needs

- **What to cover:**
  - At 16, there is nothing to cover under the thumbnails except the hovered caption. It cuts in and out with the
    pointer, from frame to frame, and follows the picture's bottom edge as the picture magnifies. During the grow it
    rides in with the band, growing to 12pt; at e2's entry 300 it was drawn twice as it rode, crossfading (section 2).
  - The names row at 16 cuts out in one frame at the grow, so a label there has to vanish in the same frame. Holding
    on would show a label over nothing.
- **Covering the crossfade at 15:** a label must cover the union of both captions.
  - Their left edges coincide.
  - The right edge is the names caption's until about +250ms after the pointer: 7.5–9pt wider than the thumbnail
    caption's.
  - Vertically, the ink box is 12.5pt tall until the swap, then 11.5pt.
- **The opening:** the names row slides down from above the screen, without fading. Section 8 measures it on 23
  opens. (Corrected on 2026-11-30: this said the r1 warm-up's row was at rest 62–129ms after AX. That open never
  reached rest: film27 pressed Escape 11ms after AX reported the bar, so the close cut it short. An open left alone
  takes about 300ms.)
- **The film's timing:**
  - About one frame in five during a fast motion repeats the frame before it, or arrives a refresh off. One layer
    (band, pictures or captions) can update while another doesn't.
  - Native and shown matched within 24 levels in every frame pair on the same clock: 314 in r1 and 440 in r2.
  - r1 dropped 18 and 12 frames from native, around 2243.66–2244.11 and 2272.46–2272.74.
    - The first burst falls in the tail of the first grow, from about +470ms after the pointer, so that grow's
      settling is sampled sparsely there.
    - The second falls in the rest before the click close, and touches no motion.
- **The pointer's own picture:** the films show the cursor. Captions under it were left out of every fit.

## 7. The trackpad swipe (swipe1)

`runs/swipe1` films 30s of the owner's own three-finger swipes, with every dock-swipe event logged on the films'
clock (`swipe <phase> <progress>`): 4 opens and 3 closes, all from rest, all on the names row at 16 desktops.

The names row's place is read in every native frame two ways (`mc27.names_row_offset`): the band's bottom edge in a
strip with no caption or menu bar item (x 400–540), which shows from about 1.5pt of band on screen; and the
baseline of the Desktop 1 and 2 captions, once on screen. Both are given as the offset from rest, negative above it.
The two agree to 0.3–0.8pt while the row moves, the captions a little behind the band. Progress is the event's,
interpolated between events.

| swipe | began | lift after | \|p\| at lift | its speed then, \|p\|/s | AX after began | 1508 after began |
|---|---|---|---|---|---|---|
| 1 open | 168278.821 | 167ms | 0.302 | 2.26 | bar open, +26ms | +30ms |
| 2 close | 168279.787 | 451ms | 0.370 | 1.79 | bar closed, +20ms | +35ms, and +464ms (lift +13ms) |
| 3 open | 168281.321 | 301ms | 0.337 | 1.15 | bar open, +27ms | +34ms |
| 4 close | 168283.021 | 600ms | 0.432 | 2.21 | bar closed, +27ms | +34ms |
| 5 open | 168284.954 | 2385ms | 0.744 | 0.23 | bar open, +34ms | not logged |
| 6 close | 168288.320 | 601ms | 0.390 | 3.70 | bar closed, +17ms | not logged |
| 7 open | 168289.770 | 851ms | 0.446 | 1.94 | bar open, +27ms | not logged |

The speed is over the last 50ms before the lift. Swipe 7's lift came 75ms before the films stopped, so only its
first 4 frames after the lift are on film.

### With the fingers down: proportional, as on 26

- **The offset is a straight line in progress,** through rest and through 44pt above it:
  - opening: offset = −G·(1 − |p(t − L)|);
  - closing: offset = −G·|p(t − L)|.
- **The fits** (`swipes.py`), on every frame from the bar's first showing to the lift:

  | | lag L | travel G | frames | rms / worst, pt |
  |---|---|---|---|---|
  | opens, band edge | 44ms | 45.1 | 144 | 0.88 / 3.67 |
  | opens, caption baseline | 44ms | 43.9 | 52 | 0.36 / 1.15 |
  | closes, band edge | 60ms | 45.8 | 83 | 0.75 / 4.66 |
  | closes, caption baseline | 60ms | 44.3 | 83 | 0.75 / 4.56 |

- **The line goes through rest.** Fitted with its intercept free too, it lands within 0.3–0.8pt of rest, and the
  rms barely moves (0.88 to 0.88 on the opens' band).
- **The lag is 45–60ms.** Refitting G at each lag, the rms is least between 50 and 67ms: opens 1.67 at 0ms, 1.02 at
  50ms, 0.96 at 67ms, 2.06 at 83ms; closes 1.59 at 0ms, 0.91 at 50ms, 1.17 at 67ms. It counts from when the event
  tap got the event to when the frame reached the screen.
- **The gain is 44pt for a whole unit of progress**, with the travel 44pt, the same as the close's in section 4:
  the bar is fully off the screen, 3.5pt above its band's height, at progress 0 of an open or 1 of a close.
- **Nothing shows at the start of an open.** At |p| below about 0.12, the band is less than 1.5pt on screen. That
  looks like a dead zone, but it is the line: the bar starts 44pt up, and only its bottom 40.5pt can show.
- **Swipe 5, a slow open,** shows the line most plainly (frames at about 0.2 progress a second, so the lag adds
  little):

  | \|p\| | 0.14 | 0.20 | 0.30 | 0.40 | 0.50 | 0.61 | 0.74 |
  |---|---|---|---|---|---|---|---|
  | offset, measured | −38.5 | −36.0 | −31.5 | −26.9 | −23.0 | −18.0 | −11.8 |
  | −45.1·(1 − \|p\|) | −38.8 | −35.9 | −31.5 | −26.9 | −22.6 | −17.6 | −11.7 |

- **The bar holds when the fingers hold.** In swipe 7 the progress stayed at 0.149 for 400ms and the band stayed at
  −38.0 throughout; in swipe 6 it stayed at 0.127 for 200ms and the band at −5.65. No drift, no smoothing beyond the
  lag.
- **It is drawn on a coarser grid than the film.** During the slow swipe the offset moves in steps of about 0.5pt,
  and some frames repeat the one before.

### After the fingers lift: a spring from wherever the bar is

- **Every swipe finished the way it was going.** The 4 opens went on to rest, the 3 closes off the top. None snapped
  back, from lifts at |p| 0.30 to 0.74 and speeds of 0.23 to 3.70 a second. So these films can't say where the
  threshold lies.
- **It moves on a critically damped spring, released at rest from the bar's place on screen at the lift.** Pooled
  over all 7 swipes: ω 23.0/s, delay 0ms after the `ended` event, rms 1.07, worst 2.81 on 79 samples. The bar comes
  within 1% of its end 289ms after the lift.
  - Damping set free gives 0.95 and the same rms.
  - The opens alone: ω 24.25/s, rms 0.91. The closes alone: ω 22.25/s, rms 1.19.
  - Each swipe alone: ω 19.75–25.25/s, delay −6 to +10ms.
- **Distance and speed don't change it.** The swipes left from 7.5 to 39pt to go and lifted at 0.23 to 3.70 progress a
  second; their own ω spread over 20–25 without following either. The bar's speed in its first 45ms after the lift
  (0.06–0.27pt/ms) is 1.5–6.4 times the finger's just before it (G times its progress speed): the finger's speed does
  not carry into the spring.
- **The lag is dropped at the lift.** The spring starts at once from where the screen shows the bar, which is the
  progress of about 50ms before. The finger's travel in those last 50ms is never shown.
- **Fitted as curves instead** (delay, duration, cubic Bézier from the lift, each from its own start):
  - opens pooled: 24ms, 263ms, (0.241, 1.231, 1.000, 0.885), rms 0.52, worst 1.47 on 49 of 51;
  - closes pooled, the end fixed at −44 (off the film from −39): 1ms, 255ms, (0.434, 0.569, 0.282, 0.882), rms 1.04,
    worst 2.17 on 28.
  - Single swipes range from 184 to 320ms and their curves differ. The spring is the one model that fits them all.
- **The opens reached rest 244–312ms after the lift** (295–312ms from 35–39pt out, 244ms from 11.8pt out).

### AX and 1508 against the swipe

- **AX jumps to the end at the start.** It reported the open bar 26–34ms after each open began, and `bar closed`
  17–27ms after each close began: before the bar had moved, and long before the lift.
- **1508 fires 30–35ms after each swipe begins**, open or close, a few ms after AX's jump.
- **A close fires 1508 again at its lift.** Swipe 2's came 13ms after its `ended` event. Only the first 5 events of a
  type are logged; the counts line gives 10 for the run, which is the 7 starts and one at each of the 3 closes'
  lifts (inferred). The opens' lifts fire none: swipes 1 and 3 ended while 1508 was still logged one by one, and
  none came.
- **So neither AX nor 1508 says where the bar is during a swipe.** Both say what the swipe will do, at its start.
  The progress events are the only measure while the fingers are down, and the lift is the only signal for the
  spring.

### What Spaceman 2.1.0's labels did (`swipe_labels.py`)

The baseline before the labels follow the swipe: Desktop 1's plate in `labels.mov`, against the native row.

- **Open (swipe 3):** no label while the fingers were down, nor for 61ms after the lift.
  - At +362ms the plate appeared at its resting place (y 10.5–30.5), 22% opaque, with the native row still 24.4pt
    above rest.
  - It faded in over about 250ms: 0.22, 0.36, 0.51, 0.62, 0.71, 0.79, 0.84, 0.89 and 0.96 opaque by +512ms, and
    1.0 at +629ms, without moving.
  - The native row slid in under it, reaching rest at +595ms. So the plate sat half-transparent below captions
    that hadn't arrived for 150ms, then over captions sliding into it.
  - Swipe 1 did the same: the plate appeared 62ms after the lift. Swipe 7: 61ms after the lift. Swipe 5, the slow
    one, showed it at +1846ms, 539ms before the lift, about 130ms after the progress passed 0.5.
- **Close (swipe 4):** the plate stayed at rest and fully opaque while the native row had already started up
  (−0.8pt at +62 and +79ms). At +95ms (|p| 0.078) it was gone in one frame, with no fade. The native captions then
  rose bare until they left the screen at about +680ms. Swipes 2 and 6 cut their plates at +96 and +113ms.

### The labels that follow the swipe, on fast swipes (`swipe_follow.py`, b2-watch1)

`runs/b2-watch1` films 30s of the owner's swipes on the build that follows them (the lag and spring above): 11
swipes at 16 desktops, 6 opens and 5 closes, 7 of them let go within 50–137ms of starting. At every refresh,
`swipe_follow.py` reads the native row, Desktop 1's plate in labels.mov (its bottom edge; at rest 30.48pt), and
the app's own model of where the plate should be: the trail at (t − L) with the fingers down, the measured spring
from the trail at (lift − L) after. A **hold** is a refresh where a row stays put, to 0.1pt, while the model moves
more than 1pt.

| swipe | way | lift after | \|p\|/s at lift | after the lift: label − native, rms / worst, no holds | model − native |
|---|---|---|---|---|---|
| 1 | open | 137ms | 2.12 | 1.22 / 2.61 | 0.36 / 0.76 |
| 3 | open | 937ms | 1.04 | 0.99 / 1.96 | 0.46 / 1.09 |
| 5 | open | 285ms | 3.58 | 5.41 / 10.39 | 5.53 / 8.26 |
| 7 | open | 83ms | 3.23 | 3.99 / 5.35 | 5.34 / 7.39 |
| 9 | open | 85ms | 3.32 | 5.50 / 6.72 | 7.23 / 8.95 |
| 4 | close | 687ms | 2.62 | 0.53 (1 refresh) | 1.10 |
| 6 | close | 69ms | 2.23 | 0.92 / 1.22 | 2.57 / 3.39 |
| 8 | close | 69ms | 2.83 | 1.20 / 1.77 | 2.03 / 3.22 |
| 10 | close | 50ms | 3.38 | 2.58 / 3.21 | 0.44 / 0.94 |

Swipe 2's close never showed the row with the fingers down, and 11's open ran past the films' end.

- **The error is after the lift.** With the fingers down a fast swipe moves the row little: 44–60ms behind its
  lift, a fast open has 4–14pt of band on screen and a fast close has risen 0–4pt. Where it shows, the label is
  within 1.6pt of the row. The
  fast opens' failures (177715.64, 177716.375) are 91 and 107ms after their lifts.
- **The screen's lag doesn't grow with speed.** Each fingers-down frame turned back into the progress the line
  gives for it: the lag has no trend with the progress's speed (correlation −0.25 opening, +0.28 closing over 31 and
  32 frames); the 5 frames at 2 |p|/s or more lag 53–58ms. Swipe 3 alone refits to 42ms and G 44.7 on the band, as in
  swipe1.
- **Opens let go fast run on a stiffer spring.** From 55ms after the lift on, the three fast opens (3.2–3.6 |p|/s)
  fit the measured spring at rms 5.54pt, worst 8.95. With ω free they fit 36.5/s, rms 1.02, worst 3.74; each alone
  36.5, 36.5 and 36.75. The opens let go at 1.0–2.1 |p|/s fit 23.0–23.5, as in swipe1. Nothing between 2.1 and 3.2
  was filmed, so whether ω steps or climbs between is open. Other readings fit worse:
  - the measured ω released 38ms before the lift: rms 1.67;
  - the finger's speed carried in: rms 4.30 (4 times it: 1.69, but the slow opens want none of it);
  - from the finger's place at the lift rather than the screen's: 3.51, or 1.20 with ω 32.5.
- **The closes keep about their ω.** Swipe 10, the fastest (3.38), fits 23.0, rms 0.71. Swipes 4, 6 and 8 fit
  25.3–27 after holds, 2–3pt ahead of 22.25 for 100ms.
- **WindowManager holds the row around the lift.** For 1–3 refreshes from about 25ms after the `ended` event
  (−8 to +42ms), in 9 of the 10 swipes on film, then catches up: in swipe 5 the row stays at about −28 for 3
  refreshes, then lands at −11.0. Swipe 2's close didn't move for its first 145ms, its lift included, then
  jumped to −30. The labels move on through these, so for those refreshes they are 2–10pt ahead of the row. No
  model follows a hold.
- **Spaceman's own drawing is on time.** The labels fit the model 6–8ms early (rms 0.40 on 151 refreshes), the
  same for fast and slow. film27's log has the time its tap got each event; the app uses each event's own
  timestamp, which comes earlier. The lag and the spring's release in this section count from the log's times, so
  the app runs those 6–8ms ahead: about 1pt at 150pt/s.
- **Spaceman's own holds, at a close's lift.** The plate stayed put for 2–4 refreshes (swipe 4 from +42 to +75ms,
  6 at +41 and +57, 2 at +76), in shown.mov as in labels.mov, while the native row moved on. In swipe 4 the
  captions show 3.4–4.2pt out of their labels at 177714.275. The finish is a Core Animation slide, which the window
  server draws only while Spaceman's tick changes the window. So these refreshes are ticks that didn't reach the
  screen. The film can't say why. The app's motion recorder, its `drawn` lines, would tell.
- **What the app's recording of this run shows** (`motion.log`, on the films' clock; a tick draws the frame about
  16ms before it reaches the screen, and logs it at that frame's time):
  - **Swipe 4: the main thread missed two frames.** The tick drawing the lift's frame ran at 177714.259, the finish
    starting there, and the window server's 1508 was handled at 177714.266. Then nothing ran on the main thread
    until 177714.318: no tick, no reading asked for, for the frames at 177714.291 and 308. The next tick ran late,
    at 177714.318, for the frame then. Those are the plate's three held refreshes, +42 to +75ms. The log records
    nothing in that gap. Gaps of 25-75ms come dozens of times in this log, with the bar at rest too (177754.274 to
    315).
  - **Swipes 6 and 2: every tick on time.** Each ran a frame ahead, the finish was started once at the lift and
    moved on every frame (swipe 6 drawn 0.18, 0.30, 0.42), nothing hid the labels, and a running finish waits on
    no reading. Yet the plate held at 6's +41 and +57 and 2's +76, a refresh after WindowManager's own holds (6's
    +24 and +41, 2's +60), and labels.mov has no frame at all at 6's +57: the window server took no new frame of
    Spaceman's window though the tick changed it. Swipe 8, its log line for line like 6's, has no hold.
  - So neither is the tick's own placement: a trace of the close's lift draws a moved label every frame. Swipe 4's
    is a stalled main thread, which a finish redrawn only by the tick can't ride out; 6's and 2's, the window
    server's, around a close's lift.

What would remove the fast swipes' error (Spaceman does 2; 1 was built, then dropped once all three films showed no
speed rule, below):

1. **The open's finish ω set by how fast the fingers lift:** 24.25 up to about 2.1 |p|/s, 36.5 from about 3.2.
   This takes the fast opens from rms 5.5 to 1.0. The 2.1–3.2 band needs a film (below); until then the app takes
   ω on the line from 24.25 at 2.1 to 36.5 at 3.2, a guess. The speed is the one `swipe_follow.py` measures: from
   the earliest report within 50ms of the lift to the lift, about the last 30–50ms. **b2-watch2 doesn't bear this
   out** (the next section): two of its fast opens fit ω 23–24, and over all three films this rule fits worse than
   one ω.
2. **About 7ms more on both lags and on the spring's release**, so the app counts from when the event reaches it, as
   these numbers do. Slower swipes' labels lead by 0.8–1.2pt now; this makes it about 0.
3. **The closes' ω 25 rather than 22.25** is within the noise: one clean fast close fits 23, and the others fit
   25–27 only after a hold.

The holds, WindowManager's and Spaceman's, are left. A label can only follow a hold once it shows, a refresh late.

**Normal-speed swipes are within about 1pt:**
- swipe 3, open at 1.04: fingers down, the label is +1.16pt from the row on average, 5 refreshes. After the lift,
  holds left out: rms 0.99, worst 1.96, 69% within 1pt.
- swipe 4, close at 2.62: fingers down, rms 0.67 over 33 refreshes, 97% within 1pt. The one outlier, 2.51, is at
  +179ms, where the row was slow to start.
- swipe 1, open at 2.12: after the lift, rms 1.22, worst 2.61.

The lead is the 6–8ms above, plus the model's own 0.2–1.1pt.

**cover.py's failures in this run:**
- **`closed`, 14 refreshes from 177714.025:** a phase artefact. Swipe 4's close is slow: AX reported `bar closed` at
  177713.620, 57ms in, and cover.py's close phase ends 0.4s later. But the fingers stayed down until 177714.250,
  holding the row 10–19pt up and on screen. In `closed` cover.py looks for no captions, so every label counts as
  over nothing. In fact they sat on their captions: label − native was −0.46 to +0.99 over those refreshes. The
  next 4 refreshes, 177714.275–325, are real: Spaceman's hold at the lift, above.
- **`rest`, from 177713.108:** swipe 3's open, fingers down until 177713.133, falls in `rest` after the open phase's
  0.5s, so the resting window judges it. The label and caption are both cut by the screen's top there (plate
  y 0–8), and their cut centres move apart. The label is 1.3pt ahead of the row (the lead above) and 2.3pt at the
  hold at the lift. It reads 0.5–2.2pt below its place.
- **The fix for both is cover.py's:** while a swipe's fingers are down, and until its finish has had time to end,
  the phase is the swipe's, judged in motion. cover.py now does so: from the fingers down to 0.4s after the lift,
  run on to the end of the open or close AX reports during it.

### After the lift, in all three films (`swipe_finish.py`)

`runs/b2-watch2` films 30s of the owner's swipes on the build with the stiffer open (item 1 above): 18 swipes at 16
desktops, of which 3 are swipes up with Mission Control already open (swipes 2, 3 and 6). Its motion-1 burst at
182141.15 is not fingers and is left out. `swipe_finish.py` takes every swipe in swipe1, b2-watch1 and b2-watch2,
classes it by the bar on the native film just before it began, reads where the bar ended up 400ms after the lift,
and fits the finish on the film's new pictures only: a frame that repeats the row (a WindowManager hold) is dropped,
and the picture after a hold counts at its own time.

**No swipe snapped back.**
- **All 15 closes closed**, let go at |p| 0.077–0.562 and 1.03–4.27 |p|/s. The least was b2-watch2's swipe 4: lifted
  49ms in at |p| 0.077, its last events 0.074 then 0.077, about 0.8 |p|/s at the end. None turned back before the
  lift, and no swipe in the three films ended `cancelled`.
- **All 16 opens on film opened**, let go at |p| 0.228–0.744 and 0.23–4.99 |p|/s (2 more ran past the films' end).
- **So any threshold lies below |p| 0.077 for a close and below 0.228 for an open**, and nothing here says whether
  speed or a turn back moves it. How a snap-back moves, and what AX and 1508 say during one, are unfilmed.
- **b2-watch2's swipes 4 and 7 were not cancelled.** The bar stayed at rest while the fingers were down and for a
  while after, then closed:
  - swipe 4 at rest to +96ms after the lift, then −30.1 at +129, −38.0 at +163, off by +179;
  - swipe 7 at rest to +58ms, then −2.4, −8.2, −8.2, −15.0, −27.1, −31.5, −35.0, −37.5 from +75 to +192.

  The labels had followed the fingers, so they were up to 21.6pt ahead of the bar in swipe 7 for about 100ms.

**Swipes up while the bar is open (b2-watch2's 2, 3 and 6) don't move it.**
- **The row stays at rest to within 0.02pt** from the start to 600ms after the lift, on every frame.
- **The events read as an open:** `began` at −0.003 to −0.012, then progress growing negative, to −0.330, −0.186 and
  −0.195 at the lift (14–35 events), `ended` as usual.
- **AX reports the bar closed, then open again.** `bar closed` 59–66ms after the start, the full bar again 35–38ms
  after the lift. 1508 came 71–76ms after the start, and in swipe 2 twice more, 40ms after the lift (later ones
  aren't logged). Neither says the bar stayed put.
- **Spaceman's labels take it for an open from closed.** In all three they rose off the top within about 200ms of
  the start. In swipe 2 they came back on the open's finish after the lift. In 3 and 6 they stayed off: in 3 until
  swipe 5 began, 2.7s after its lift; in 6 until swipe 7 began, 0.8s after. Mission Control sat open without its
  labels until then.

**The close's finish: two kinds of close.**

| close | \|p\|/s at lift | AX `bar closed` after the start | row at the lift | row's first move after the lift | WindowManager tracked the fingers |
|---|---|---|---|---|---|
| swipe1 2, 4, 6 | 1.79–3.70 | +17 to +27ms | −11.1 to −7.2 | moving | yes |
| b2-watch1 4, 6, 8, 10 | 2.23–3.38 | +7 to +57ms | −17.1 to −0.5 | moving | yes |
| b2-watch2 9, 13 | 2.06, 4.27 | +16, +11ms | −13.2, −5.5 | moving | yes |
| b2-watch1 2 | 1.63 | +47ms | at rest | +43ms, at −30.0 | no |
| b2-watch2 4 | 1.22 | +65ms | at rest | +129ms, at −30.1 | no |
| b2-watch2 7 | 1.08 | +63ms | at rest | +75ms, at −2.4 | no |
| b2-watch2 15 | 3.71 | +16ms | at rest | +62ms, at −35.5 | no |
| b2-watch2 11, 17 | 1.73, 1.03 | +20, +13ms | at rest | +8, +42ms | no: begun during the open's finish |

- **Tracked closes (9 of 15): the spring from the row on screen at the lift, ω 24.0, released at the lift.**
  rms 1.77, worst 3.87 on 58 pictures.
  - Each alone fits ω 21.25–27.5 with the release at the lift. With one ω and a release for each, the releases
    fall 10ms either side of the lift.
  - The app's model (from the trail at lift − 60ms, ω 22.25): rms 2.13, worst 3.97. With ω 25.5 and the release
    6ms after the lift: 1.84.
  - Carrying the finger's speed in doesn't help: its best weight is 0. Starting from the finger's place at the
    lift fits worse: 3.03, worst 8.60.
- **Untracked closes (6 of 15): the bar doesn't follow the fingers.** It sits at rest while they are down, then
  runs the ordinary close from rest (section 4's: a spring from 0 to −44, ω 24.75), each at its own release:

  | close | released, after the lift | after AX `bar closed` | fit, rms / worst, on n |
  |---|---|---|---|
  | b2-watch2 15 | −62ms | −14ms | 0.12 / 0.13 on 2 |
  | b2-watch1 2 | −56ms | +17ms | 1.01 / 1.16 on 2 |
  | b2-watch2 11 (during an open's finish) | −12ms | +36ms | 1.26 / 2.65 on 6 |
  | b2-watch2 17 (during an open's finish) | −10ms | +62ms | 1.68 / 3.55 on 6 |
  | b2-watch2 4 | +30ms | +14ms | 0.99 / 1.12 on 2 |
  | b2-watch2 7 | +62ms | +103ms | 2.24 / 5.34 on 7 |

  - In 15, 2 and 4 the close ran unseen: WindowManager drew nothing for its first 100–125ms, then the first
    picture was already 30–35pt up. These three were released within 17ms of AX `bar closed`, near where a
    keyboard close starts (20–30ms after AX, section 4).
  - In 7 it started 62ms after the lift, 103ms after AX, and was drawn as it went.
  - Swipe 11's "faster than the spring" is this. It was begun while swipe 10's open was still settling. Its bar
    ran the ordinary close from 12ms before the lift, while the app released its spring from the trail (at rest)
    at the lift, with ω 22.25. So the labels were 6–10pt behind it.
- **One model can't fit every close.** Over all 15, the best single spring is rms 5.84, worst 21.5:
  - from the screen, ω 24.25;
  - with the release free too: 5.70;
  - with the finger's speed: 5.72;
  - from the trail or the finger: 5.67–5.77;
  - the ordinary close joined where the row is: 6.35;
  - a fixed-duration curve from the lift (472ms, (0.306, 1.097, 0.084, 0.616)): 5.60, worst 22.3.

  The spread is all in the untracked closes' release times. With a release for each close, ω 24.5 fits all 15 at
  rms 1.28, worst 5.13 on 83 pictures.
- **What tells them apart is not at the lift.** The app can't see whether WindowManager tracked a close.
  - 3 of the 4 untracked closes begun from rest had AX `bar closed` late, 47–65ms after the start. Tracked closes
    had it at 7–27ms, but b2-watch1's slow swipe 4 had it at 57ms and was tracked.
  - The fourth (b2-watch2 15) had AX at 16ms, as the tracked ones did.
  - Both closes begun during an open's finish (the only two on film) were untracked.

**The open's finish: one ω, not a speed rule.**

Each open's ω, released at the lift from the app's trail at lift − 44ms, fitted from 55ms after the lift:

| | opens | ω |
|---|---|---|
| let go below 3.2 \|p\|/s | 9, and swipe1's 7 with one picture (17.5) | 22.0–24.0, median 23.5 |
| let go at 3.2 \|p\|/s or faster | b2-watch1 5, 7, 9 | 36.5–39.5 |
| | b2-watch2 14 | 32.25 |
| | b2-watch2 8, 12 | 22.75, 24.0 |
| | b2-watch2 18 | can't say: a 3-refresh hold at −32 from +63ms |

- **Speed lets an open run stiff but doesn't make it.** No open let go below 3.2 |p|/s fitted stiffer than 24.0.
  Of the 6 fast ones that can be read, 4 ran at 32–39.5 and 2 at 22.75–24.
  - No measure of the speed separates them: over the last 20, 30, 50 or 80ms, the last event, the peak, or
    the mean.
  - The best, the last 80ms, has stiff opens at 3.37–4.59 and ordinary ones up to 4.25.
  - The correlation of ω with the last-50ms speed is +0.51, and b2-watch1 carries it: on their own, its 5 opens
    fit one ω of 31.75; b2-watch2's 8 fit 24.5, and swipe1's 4 fit 22.5.
- **Pooled over the 17 opens, on 140 pictures from +55ms:**

  | model | rms / worst |
  |---|---|
  | one ω, 24.25 | 2.71 / 10.70 |
  | one ω, best: 25.75 | 2.58 / 11.91 |
  | the app's rule (24.25 to 2.1 \|p\|/s, 36.5 from 3.2) | 3.24 / 19.22 |
  | the best step of that shape (23 to 2.75, 29 from 3.25) | 2.23 / 14.37 |
  | each open its own ω, the floor | 1.18 |

  The app's rule is worse than one ω, because it puts b2-watch2's fast opens 8 and 12 on 36.5. The best step gains
  0.35pt rms at the cost of a worse worst case. That is not enough to call it a rule on 6 fast opens.

**What this means for the app:**
1. **A swipe up from an open bar is no swipe.** Leave the labels at rest. The bar was open on the film at the
   start, and the swipe is opening, so nothing moves. AX's `bar closed` during it, and its return 35–38ms after
   the lift, are not motion. Today the labels fly off, and 2 times in 3 stay off.
2. **Opens: one ω, 24.25, for every speed.** Drop the stiffening. It made b2-watch2's fast opens worse and has no
   rule behind it. The stiff opens it was for go back to lagging, rms about 5.5pt from +55ms, as before.
3. **Tracked closes: ω 24 rather than 22.25.** This takes the 9 from rms 2.13 to about 1.8. The trail at lift − 60
   is a good enough start.
4. **Untracked closes need something the app doesn't have.** Their release runs from 62ms before the lift to 62ms
   after. Holding the labels until AX `bar closed` + 15ms, then running the ordinary close from rest, would fit 3 of
   the 4 from rest. But it rests on "AX late means untracked", which one tracked close breaks and one untracked
   close misses. Not worth building on these films.
5. **Snap-backs: nothing to build from yet.** The next part has the first.

### Closes let go slowly, and slow starts (lee-clip-1400's `motion.log`)

`runs/lee-clip-1400/motion.log` is Spaceman's own motion recording over the owner's screen recording of swipes at 16
desktops, unfilmed by film27. Its `swipe released |p| at speed` lines give each close's place and speed at the lift,
the speed as the app measures it (the last 50ms); what Mission Control did comes from the recording and the AX
readings after.

| close let go at \|p\| | at \|p\|/s | Mission Control |
|---|---|---|
| 0.360 | 2.35 | closed |
| 0.116 | 0.81 | closed |
| 0.128 | 1.08 | closed |
| 0.118 | 1.33 | closed |
| 0.210 | 0.57 | closed |
| 0.103 | 0.01 | closed: unexplained, perhaps a second gesture |
| 0.069 | 0.34 | stayed open, sprang back |
| 0.116 | 0.00 | stayed open, sprang back |
| 0.128 | 0.00 | stayed open, sprang back |
| 0.097 | 0.00 | stayed open, sprang back |
| 0.079 | 0.00 | stayed open, sprang back |
| 0.096 | 0.00 | stayed open, sprang back |
| 0.107 | 0.35 | stayed open, sprang back |
| 0.109 | 0.35 | stayed open, sprang back |
| 0.093 | 0.44 | stayed open, sprang back |
| 0.146 | 0.00 | stayed open, sprang back |

- **WindowManager decides a close by the lift's speed, not its place.** Every close let go at 0.44 |p|/s or slower
  sprang back, from |p| 0.069 to 0.146; every one at 0.57 or faster closed, from 0.116, as all 15 filmed closes at
  1.03–4.27 did. The one exception is the 0.103 at 0.01 that closed. The threshold is between 0.44 and 0.57: the app
  takes 0.5.
- **On a spring back AX has the bar back about 40ms after the lift** (the 0.107 one: the first reading with it was
  asked 41ms after), as after a swipe up while open; 1508 came 15 and 23ms after the lift. The spring back itself
  isn't filmed: the app takes it to be the open's finish, ω 24.25/s, from where the labels are.
- **Unfilmed:** a close let go slowly past halfway (the app takes it to close however slowly); an open let go slowly
  (the app takes it to finish, as all 16 filmed opens did, the slowest at 0.23 |p|/s); a swipe turned back fast.
- **AX has the bar gone about 60ms after the fingers go down, whichever way the swipe then goes.** A slow close
  passes the tracker's direction threshold (0.01) after that: in this log, fingers down about 264994.81, AX no bar
  at .893 (the labels' close started then, backdated to .885), 1508 at .902, the swipe taken at 264995.043. So until
  a swipe begun with Mission Control open is seen to close, AX's no bar and 1508 say nothing of it.

**What this means for the app** (Spaceman now does all three):
1. A swipe begun with Mission Control open leaves the labels at rest until it is seen to close; let go before that,
   it is a swipe that left the bar.
2. A close the host took, let go slower than 0.5 |p|/s short of halfway, springs back on the open's finish from
   where the labels are, until AX has the bar back. No bar 0.4s after the lift, it closed after all: the labels
   close from where they are.
3. A close let go faster that AX has back after the lift turns back, as any close does.

### The screen watch's misread past 20pt up (the owner's `motion.log`, 2026-12-03)

On slow closes held about halfway, the watch read the row at −15.3 while it was at about −22, and the leash pulled
the labels down to 17.3pt, then let them pop back to 23pt once the stream read nothing.

- **The cause:** past about 20pt up only the captions' last rows show, at rows 0–6 of the band, and a menu bar item
  fading in under the band sits at rows 8–22. Its top rows (8–12) are over half the clipped captions' ink, its
  lower rows under. The finder took both as one caption 13 rows tall, inside its 15, and read its bottom at 12.7:
  −15.3 wherever the row was. Two windows over items agree on it. The log has 548 such sightings, −15.25 to −15.45,
  all closes, one held for 4s. Over the five watch films (b2-watch1/2, b3-watch1/2/3) windows read 11–12.8 with
  the row at −22 to −26, and two frames read wrong overall: b3-watch3's 490 and 890, −16.3 and −16.2 where the band
  reads −24.4 and −24.2. 890 taught a wrong band grey, which blinded the 3 frames after it and 3 of the next open's.
- **The fix, in the finder:** a caption's rows over half its ink must be one run. Two runs are two things, and the
  window reads nothing. Over the five films no window from −19.5 to −27 reads past 10.5 any more; the two frames
  read the band, within 0.1pt of the film, and the frames after them read again. Elsewhere the captions' readings
  move 0.05–0.4pt, where a window's caption crosses the menu bar's bright row 7 and drops out.
- **The guard, in the leash:** a sighting that jumps against the model's way, toward rest closing or away from it
  opening, more than 4pt from the latest believed, beyond the model's own move that way between them, stands as
  unread. The misreads jumped 5.2–8.5pt. Replayed over the log, the guard rejects the 548 misreads and nothing else,
  at 2pt as at 5pt. It can't catch the same misread on opens, which jumps the open's way (437310.37, 437316.55 and
  437422.20 look like it); the finder's fix does. It judges only by the model of a frame made within 50ms.
- **Not a misread:** at 15 desktops the grow's first frame throws every caption 11pt up (section 2), and the watch
  reads it (b3-watch1 frames 1103–1106, −10.9 to −11.4, the band's edge still at rest). The layout has thumbnails
  from that frame and the labels hide behind the grow, so nothing is corrected: thumbs1's 4 grows read −11 to −12
  and leashed nothing.

### The model alone against the row, for the native look's plates (2026-12-03)

With the screen watch gone the labels follow the model alone, and the native look's plates show its misses: a plate
trailing the row shows its bottom past the band's edge, a square of band over the desktop; one leading it shows the
native ink below it. A replay rebuilds the model's place in every frame and sets it against the row's place in the
same frame: the owner's two `motion.log`s of 2026-12-03 (the watch's sightings, readable to about 37pt up, its
−15.3 misreads dropped) and every swipe close on the six watch films (swipe1, b2-watch1/2, b3-watch1/2/3). On the
logs the fingers' trail is rebuilt from the frames drawn off the leash, each the trail 67ms before; on the films it
is the events. 47 logged swipe closes, 12 keyboard closes, 38 filmed swipe closes, and 823 logged frames of opens.

- **Fingers down, the lag fits.** On the logs' tracked closes the row against the trail is least off at a lag of
  65ms (mean +0.03pt, p95 1.3), the app's 67. The close's start needs no other rule: where WindowManager moves first
  it is a short swipe whose row jumps a few points in a refresh, as at a finish.
- **The keyboard close's start varies by ±30ms.** Fitted one at a time from their `close` lines, the 10 logged start
  −12 to +46ms from section 4's delay (median +22, the model's 19), and two more hold at rest 150–190ms first. The
  events and readings around them are alike either way, so nothing tells the app which.
- **Untracked closes, 6 of 47 logged and 13 of 38 filmed:** WindowManager holds the row at rest while the fingers
  move, then jumps 15–37pt 110–160ms after the lift. Nothing at the start tells them apart (AX's `bar closed`,
  1508's timing). They are most of the frames left showing ink below a plate.
- **The finish holds, then catches up.** WindowManager holds the row 1–3 refreshes from about 10ms after the lift,
  then jumps 8–23pt in one and lands ahead of a spring from the lift; the tail stays 1.5–3pt ahead. Fitted alone,
  the logged finishes' ω runs 23–30 below 3 |p|/s (median 26.5, released 7ms after the lift), and the flicks want
  30–59. After a flick WindowManager shows 0.36–0.5 of the fingers' way at the lift, where the trail, 60ms behind,
  is still at rest.
- **What the app does:** the close's finish runs ω 26/s released 15ms after the lift by the events' times, 3/s
  stiffer for each |p|/s past 3 up to 40, from no less than 0.4 of the fingers' way. A held finish can't be
  replayed: its length and start vary a refresh either way. Against ω 24 from the lift:

  | finishes | rms | worst trail | worst lead |
  |---|---|---|---|
  | logs, 201 frames | 4.56 → 4.10 | 19.1 → 14.5 | 20.0 → 20.0 |
  | films, 161 frames | 2.84 → 2.69 | 4.8 → 3.9 | 11.5 → 10.9 |

  The flick at 439343.15 (7.43 |p|/s) still trails WindowManager's 23pt jump by 11.7 and 9.3 in the two frames
  after it, from 19.1 and 19.0.
- **The plate's bottom: 36.** Frames showing a square or ink, over every frame replayed (1816 of closes, 823 of
  opens), with the new finish; 38 with the old finish for comparison:

  | plate bottom | squares | ink | both |
  |---|---|---|---|
  | 34 | 27 | 235 | 262 |
  | 35 | 35 | 208 | 243 |
  | 36 | 45 | 194 | 239 |
  | 38 | 140 | 162 | 302 |
  | 38, old finish | 134 | 164 | 298 |

  Opens alone favour a low bottom (6 squares at 34, 53 at 38); closes a high one. 36 leaves 4.5pt for the labels to
  trail and 7.5 to lead, and covers the pill at rest with 3.5 to spare.

### Opens against the row, for the native look's plates (2026-12-03)

The same replay on opens, the model rebuilt for each frame from its own inputs: the keyboard open's spring from 1508
(AX's first open bar less 4ms where a film logs no 1508, as probe has it for `open -a`) on the 23 opens of section 8,
360 frames; and the swipe opens from a closed bar, the fingers' trail then the finish, on the six watch films' 41
(1022 frames, the events' times less `eventLead`) and the owner's 61 logged (781 frames, the trail rebuilt from the
frames drawn before the lift, each the trail 51ms before). A film's frame with no row yet, the bar above the screen's
reach, counts as the row at 38.5pt up: the labels below that are a square at least that deep. The logs' 63 keyboard
`open`s are all stray events, none of them Mission Control.

- **The keyboard open's labels ran ahead in its first frames.** Released 10ms after 1508, the spring had them 5–8pt
  below the row as it first showed: 21 squares, all within 120ms of 1508, 8 with the row 30pt up or more.
  Section 8's fit times the spring from AX, 4ms after 1508, and the plates spare 4.5pt for a trail against 7.5 for a
  lead. Released 18ms after 1508, ω still 24/s: 2 squares, worst 5.0pt, no ink, worst lead 7.2; rms 2.04 → 2.02,
  mean |err| 1.28 either way.
- **A swipe open's squares all come after the lift.** With the fingers down, none: the labels followed a 44ms lag
  about 1pt ahead of the row in its first 200ms on the screen (mean +1.2, +1.1, +0.8pt over its first 50, 50–100 and
  100–200ms on the films; +1.0, +1.0, +1.2 on the logs). A lag of 65ms has them within half a point (+0.1, +0.4,
  +0.5; +0.1, +0.4, +0.3); past 200ms any lag from 51 to 72ms fits alike (rms 1.60–1.66).
- **The finish holds, then catches up, as a close's does.** WindowManager holds the row 1–3 refreshes from the lift,
  then jumps as much as 30pt in one. The labels' spring from the lift ran ahead through the hold: 46 of the films' 62 squares
  and 7 of the logs' 13 came in frames with the row still 30pt up or more, the rest with it 10–30pt up. The longer lag starts the
  finish from further up, and ω 25/s, released at the lift, fits the rest of the way.
- **What the app does:** the opening swipe follows the fingers 65ms behind, `eventLead` more by the events' times, and
  finishes on ω 25/s released at the lift. At a plate bottom of 36, against the 44ms lag and ω 24.25/s:

  | opens | squares | worst trail | ink | worst lead | rms | mean err |
  |---|---|---|---|---|---|---|
  | keyboard, films, 360 frames | 21 → 2 | 8.0 → 5.0 | 0 → 0 | 4.1 → 7.2 | 2.04 → 2.02 | 1.28 → 1.28 |
  | swipe, films, 1022 frames | 62 → 30 | 16.3 → 14.6 | 13 → 27 | 11.3 → 12.0 | 2.52 → 2.42 | 1.45 → 1.26 |
  | swipe, logs, 781 frames | 13 → 11 | 19.4 → 18.4 | 5 → 5 | 13.7 → 14.3 | 1.90 → 1.84 | 0.98 → 0.94 |

  The squares left are holds: a frame or two where WindowManager keeps the row in place before its jump. A finish
  released later halves them again, ω 28/s 25ms after the lift leaving 12 on the films and 4 on the logs, but puts
  the labels behind the jump: rms on the logs 1.90 → 2.29, worse for the coloured look, which has no plates to hide
  it. Squares and ink together: 114 frames of opens → 75.
- **The plate's bottom stays 36.** Frames showing a square or ink, the closes as above and the opens as changed,
  counted on the frames replayed here:

  | plate bottom | closes | opens | both |
  |---|---|---|---|
  | 34 | 21 + 234 | 24 + 62 | 341 |
  | 35 | 27 + 207 | 31 + 47 | 312 |
  | 36 | 31 + 193 | 43 + 32 | 299 |
  | 37 | 48 + 177 | 74 + 20 | 319 |
  | 38 | 87 + 161 | 110 + 8 | 366 |

### Closes WindowManager holds, and clicks (2026-12-03)

Every close in the owner's logs that isn't a swipe the labels finished, classified by what the log carries: the
pointer, the swipe's lines and 1508. The two logs with sightings (`square`, `judder`) and the day's later one,
without.

| class | how it shows | sighted | later log |
|---|---|---|---|
| click on a window | pointer travelled 55-1446pt in the second before, stopped 158-428ms before 1508, below the bar; one 1508 | 7 | 13 |
| swipe the labels never took | `swipe released` 11-25ms before the close, not taken; pointer still; a second 1508 | 2 | 2-3 |
| key, or a click on the move | pointer still, or moving through the close | 1 | 2 |

No click landed on the bar. Clicks start the row 33-89ms after 1508, the close's curve shifted -30 to +28ms from
section 4's 19ms (mean 0): no click timing of their own.

**Keyboard and click closes in the spaces' colours start 20ms later** (`WindowManagerMotion.closeInColours`: 39ms,
241ms, the same curve and end); the native look keeps section 4's 19ms, 261ms. WindowManager starts these closes up
to 93ms late, or holds the row and jumps it onto the curve, and nothing the app can see without Screen Recording
says which: `film27 --watch`'s run `close2` found no window or AX change within a frame of the row's start but the
screen-recording indicator's, and button up to 1508 doesn't sort them. Replayed on 24 such closes (the sighted logs,
the b3 films and `close2`), rms 10.28 → 9.99pt on 14 clicks and 8.84 → 8.04 on 10 keys. At a plate
bottom of 36 the later start would trade ink for squares about one for one (clicks 30 → 18 ink, 10 → 25 squares;
keys 19 → 12, 6 → 16), which is why the native look keeps its timing.

**The 150-190ms holds are swipes WindowManager held**, the row at rest while the fingers moved; 6 more were swipes
the labels took (`rp.UNTRACKED`). By the fingers' own times WindowManager announces each close at the lift (42ms
before to 49ms after) and again 61-174ms after it; the row moves 37-70ms after the second, jumping 34-37pt in a
refresh in 4 of the 6 sighted, on a 230ms curve in 2. The 41 closes it followed announce it at most 36ms after the
lift and not again until the next session, 261ms on at the soonest.

**What the app does** (`WindowManagerMotion.closeHold`): a close starting within 60ms of a lift the labels never
took holds them at rest until an event at least 50ms after that start, or 180ms after the lift with none, and
replays the keyboard close from it. Before and after, at a plate bottom of 36 (`held.py`):

| closes | squares | ink | rms, mean err (every frame) |
|---|---|---|---|
| untaken swipes, 2 | 0 → 2 (worst 34.1) | 17 → 0 (worst 40.8 → 6.2) | 21.67 → 8.92, 16.78 → 3.35 |
| held swipes taken, 6 | 0 → 0 | 39 → 39 (worst 38.5) | 16.38 → 16.38, unchanged |
| tracked swipes, 41 | 14 → 14 | 12 → 12 | 2.17 → 2.17, unchanged |
| clicks and keys, 10 | 9 → 9 | 8 → 8 | 5.49 → 5.49, unchanged |

**The held swipes the labels took stay as they are.** Their second event comes 61-125ms after the lift, with the
finish already 17-32pt off: holding the labels there from it, until the keyboard close from it caught them up, cut
the frames ahead of the row only from 39 to 37 (worst 38.5 to 32.0) and left 4 a refresh behind its jump, by up to
16.8pt. An event 45-170ms after a lift isn't always that one, either: Ctrl+Up reopening 90ms after a lift falls in the
same window. Nothing earlier tells these swipes from the ones WindowManager follows.

### Keyboard and click closes, watched for their start (close3, 2026-12-09)

`closesignal` (`tools/measure/closesignal.swift`, on the `tools/close-signal` branch) logged everything the app could
read without Screen Recording through `close3`: 9 closes from a resting names row, 4 by the keyboard (3 of them
stalls, the row jumping 14-22pt in its first moved frame) and 5 by a click. Nothing the window server reports moves
with the row: no window's alpha, transform or order, no display or menu bar state, no event but 1508 and the
per-desktop windows torn down after it. WindowManager's main thread does move with it.

- **The setup:** one burst of 27-55ms of CPU, beginning 23-32ms before the 1508 in 8 closes and ending 2ms before to
  66ms after it.
- **The row's frames:** once the row moves, about 1.4ms of CPU every refresh. The first of those began within 2ms of
  the row's first moved frame in 5 closes (3 keys, 2 clicks) and a frame before it in 3 clicks. In the ninth, a stall,
  the thread stayed busy through the row's start, 92ms after the 1508, and past 100ms.
- **The curve, once the row moves,** is the close's from 5-19ms after the 1508, stalls and all: a stall holds the row
  and then jumps it onto that curve. From the first frame's burst instead, the stalls trail it by 49-67ms.
- **MenuBarAgent's reveal** (its first burst of 20ms or more) lands within a frame of the start in 8 closes too, but
  spread over 42ms, and 71ms early in one. In the close the main thread misses it would let the labels go no
  sooner than the cap, as it takes 20ms of CPU to know.

**What the app does** (`WindowManagerMotion.watchedClose`): from a key's or a click's 1508 with the names row at rest,
a thread samples WindowManager's main thread every millisecond (`CloseStartWatch`). The labels hold at rest until the
first burst begun after the watch, over once the thread has rested 5ms, that took 0.8-5ms of CPU, or until 100ms
after the 1508. The next frame lets them go where the close's curve, from 5ms after the 1508 over 261ms, has the
row, in either look. The burst comes with the row's first frame, not before it, so the labels show the row moving
a frame or two late. Against close3's 77 frames from the 1508 to 37.5pt (`close_start.py`, on the same branch):

| replay | rms | frames ahead > 4.5 / 7.5pt, worst | frames behind > 4.5 / 7.5pt, worst |
|---|---|---|---|
| `close`, 19ms after the 1508 (native look before) | 5.96 | 2 / 1, 13.4 | 42 / 16, 10.8 |
| `closeInColours`, 39ms (spaces' colours before) | 9.50 | 1 / 0, 6.9 | 52 / 43, 16.7 |
| watched, curve 5ms after the 1508 | 6.95 | 0 / 0, 0.9 | 15 / 12, 27.7 |
| watched, curve from the rule's burst | 13.65 | 0 / 0, 0 | 51 / 44, 32.7 |

The 12 frames behind by more than 7.5pt are the first one or two of every close but one: 22-28pt for two frames at
each stall's jump, 3-16pt for a frame on the clicks. The watch costs about 1ms of CPU for each close that runs to its
cap, its samples 1.3ms apart; a read of the thread is 0.2µs.

## 8. The open without a swipe

Measured on 23 opens from rest (`keyboard.py`): 7 in r1 (15 desktops), 7 in r2, 7 in e2 and 2 in probe (16
desktops). All are film27's `open -a "Mission Control"` but one, probe's Ctrl+Up. The warm-ups of r1 and r2 are
left out: Escape came 11ms after AX's first open bar, before the bar could rest.

- **Every open is the same motion,** frame for frame, whatever the desktop count or the way it was opened. Each
  first shows the band at −34.9 (−29.0 in 3 of them, a frame later on the same curve), then, a frame about 17ms
  apart, roughly: −29.0, −22.0, −17.5, −12.4, −6.6, −5.4, −3.5, −2.5, −1.7, −1.2, −0.5, 0. The tail moves in half
  points.
- **1508 and AX are one moment.** probe logged both: 1508 4.1ms before AX's first open bar for `open -a`, 0.5ms after
  it for Ctrl+Up. r1, r2 and e2 log no window-server events, so their opens are timed from AX, which stands in for
  1508 to within its 10ms sampling.
- **The input reaches AX** 39ms after Ctrl+Up, and 56–87ms after `open -a`.
- **The bar first shows 31–62ms after 1508,** already at −35 (its top 5.6pt of band), and **rests 298–329ms after
  it**.

Fits, the 23 opens pooled, on the band edge from 44pt above rest to rest. The start lies off the screen: the first
9pt of the motion, from −44 to −35, are never filmed.

| model | timed from | parameters | samples | rms / worst, pt |
|---|---|---|---|---|
| critically damped spring | 1508 (AX) | ω 24.00/s, released 10ms after | 297 | 2.03 / 6.55 |
| spring, damping free | 1508 (AX) | ω 22.50/s, damping 0.95, released 8ms after | 297 | 2.02 / 6.42 |
| delay + duration + Bézier | 1508 (AX) | −65ms, 419ms, (0.557, 0.138, 0.092, 1.037) | 273 of 297 | 1.40 / 4.09 (1.95 / 6.45 on all) |
| the same, caption baseline | 1508 (AX) | −116ms, 643ms, (0.588, 0.723, 0.102, 1.057) | 243 of 274 | 0.86 / 2.61 (1.40 / 4.96) |
| critically damped spring | the command | ω 22.50/s, released 74ms after | 297 | 3.02 / 12.75 |
| delay + duration + Bézier | the command | −17ms, 463ms, (0.592, 0.210, 0.126, 1.056) | 254 of 297 | 1.54 / 4.05 (2.87 / 12.94) |

- **Time it from 1508.** The command reaches AX 39–87ms later, depending on how it was sent, and the fits from the
  command are worse for it.
- **The spring is the swipe's.** ω 24/s from 1508 against 23/s after a swipe's lift, and the close from the names
  row fits 24.75/s (section 4). One critically damped spring, ω about 23–25/s, released at rest from wherever the
  bar is, covers the keyboard open, the names row's close, and the end of every swipe.
- **The Bézier's negative delay is real:** it puts the curve's start 65ms before 1508, at −44, to reach −35 by the
  first frame. Its start is a fiction of the fit, since the bar is off the screen there. Neither model is pinned
  down above −35.
- **The worst errors are frames a refresh off**, as in every fast motion in these films: 6pt is the bar's travel in
  a refresh at its fastest.

## What these films can't answer

- **The thumbnails' close at full length.** The bar leaves the film, or goes under the menu bar, within about 6
  frames, so the fits above leave the end free. A film of the top 300pt, or a close with the menu bar hidden, would
  show the whole curve.
- **The open from a hot corner.** The keyboard and `open -a` opens are measured (section 8); no film has a hot
  corner's.
- **How a swipe snaps back.** All 15 closes and 16 opens in swipe1, b2-watch1 and b2-watch2 finished the way they
  were going, the least close let go at |p| 0.077 and the least open at 0.228 (section 7). lee-clip-1400's log
  shows closes let go slower than about 0.5 |p|/s spring back, but no film has one, a slow open or a slow close
  past halfway. A `--watch` film would
  show where the threshold lies, whether speed moves it, whether the snap back is a spring, and what AX and 1508
  say. Each of these about 5 times, from rest:
  - closes nudged to |p| 0.01–0.07 and held still before the lift;
  - opens let go at |p| 0.05–0.2, slowly;
  - both pulled to about 0.3, then turned back to 0.02–0.15 before the lift.
- **What makes WindowManager leave a close untracked** (section 7): 6 of 15 closes didn't follow the fingers, and
  their finish started anywhere from 62ms before the lift to 62ms after. A film of 20 or so quick closes from a
  settled bar, and as many begun while an open is still settling, would show how often it happens and whether AX's
  timing gives it away.
- **What makes a fast open run stiff** (section 7): 4 of 6 opens let go faster than 3.2 |p|/s ran at ω 32–39.5, and
  2 at 23–24. 20 or so fast flicks up would show whether it is chance or something the events carry.
- **A swipe from the thumbnails, or at 15 desktops.** swipe1's are all from the names row at 16.
- **The first 9pt of an open.** The bar starts 44pt above rest and shows from 35 (keyboard) or 39 (swipe). The
  44pt is the fingers-down line's, not filmed.
- **Whether the 15-desktop AX spread is fixed or depends on the entry point.** Entry 600 showed the same 0.5pt a
  desktop. A film entered at 300, 900, 1700 and 2300 at 15 desktops would settle it.
- **The hovered caption's own timing at 16** against the pointer crossing a picture's edge. It changes in one frame;
  a slow sweep at a known speed across edges, filmed at 120fps, would pin the crossing point to under a point.
- **The grow when entered at the ends at 15** (x 300 or 2300): only 600, 1280 and 2000 were filmed.

## Rerunning

Every script runs with numpy from uv's cache:

```
export MC27_CACHE=/path/with/10GB/free    # decoded luma, one file a film (default: the temp folder)
PY="uv run --offline --no-project --with numpy python"
$PY tools/measure/analysis/check_films.py runs/r1 --decode      # timing, drops, decode into the cache
$PY tools/measure/analysis/compare_films.py runs/r1             # native against shown on one clock
$PY tools/measure/analysis/rest.py runs/r1                      # section 1
$PY tools/measure/analysis/grow.py runs/r1 --csv grow.csv       # section 2, frame by frame
$PY tools/measure/analysis/grow_fit.py runs/r1 grow.csv         # section 2, timing and fits
$PY tools/measure/analysis/crossfade.py runs/r1 grow.csv 0      # section 2, the outgoing caption's opacity
$PY tools/measure/analysis/track_thumbs.py runs/r2 > thumbs.csv # thumbnails and captions in every frame
$PY tools/measure/analysis/magnify.py runs/r2 thumbs.csv        # section 3
$PY tools/measure/analysis/closes.py runs/r1 > closes_r1.txt    # section 4, frame by frame
$PY tools/measure/analysis/closes_fixed.py "names row" 44 closes_r1.txt closes_r2.txt   # section 4, pooled fits
$PY tools/measure/analysis/leave.py runs/r1 thumbs.csv          # section 5
$PY tools/measure/analysis/swipes.py runs/swipe1 [--frames]     # section 7: fingers down, the lift, AX and 1508
$PY tools/measure/analysis/swipe_labels.py runs/swipe1 168281.321 168283.021   # section 7: Spaceman's labels
$PY tools/measure/analysis/swipe_follow.py runs/b2-watch1 [--frames]   # section 7: the following labels, fast swipes
$PY tools/measure/analysis/swipe_finish.py runs/swipe1 runs/b2-watch1 runs/b2-watch2 [--frames]   # section 7: after the lift
$PY tools/measure/analysis/keyboard.py runs/r1 runs/r2 runs/e2 runs/probe     # sections 8 and 4's check
$PY tools/measure/analysis/closes.py runs/probe                 # section 4's check, probe's Escape alone
```

Helpers:

- `mc27.py`: log parsing, the decode cache, detectors, and Bézier fitting. `fit_robust` refits without the frames a
  refresh off and reports both fits. `names_row_offset` reads the names row's offset from rest in a frame, and
  `spring` and `fit_spring` fit the damped spring of sections 7 and 8.
- `crop.py`, `sheet.py` and `follow.py`: images for checking by eye.
- `ax.py`: the AX layout at any uptime.
