# macOS 27 port: plan (2026-11-28, awaiting Lee's approval)

One tracker and drawing pipeline shared by macOS 26 (Dock) and 27 (WindowManager), behind a per-OS `BarSource`:
host, `BarGeometry` (centres vs corners, caption placement, hover rule and lag), `BarMotion` (timings; nil = follow
the reader's end state), `GrowPolicy`, `MagnificationPolicy` (learned on 26, reported live on 27), `BarFeatures`
(swipes, events, click motions, drags, reflow, native look, strips; 27 starts with none, each switched on once
filmed), the host's Accessibility, `BarFinding` and `RowNormaliser`, and one host-agnostic `SpacesBarReader` over a
shared `ReadingQueue`, built from them.

Most 27 mechanisms have a 26 counterpart: 26's shift = 27's slide-back at 15; 26's grow = 27's grow at 15; 26's
Ctrl+Up close (Dock drops MC from AX, then startClose) = how every 27 close begins.

Hard parts: the tracker can't be driven from tests (private, reads clock/pointer/AX/CGS directly); Dock geometry
and timing sit in statics shared types call; `TimedMove` has one timing for both axes; pbxproj has explicit file
references (add files one PR at a time).

## Sequence
- T1 commit tools/measure (sources, analysis, notes; bin/ and runs/ ignored; tools/** out of release notes).
- T2 film27: log window-server events 1327/1328, --opens, --band N, frame rate; cover.py = per-frame check that
  every native caption lies under a label and no label sits over nothing, per phase. Acceptance for every 27 PR.
- A1 dedupe: CGRect.isWithin (x4), cache colour helpers (x2), BarKey (4 keys); golden strings keep persisted keys
  byte-identical. A2 motion primitives to Motion.swift.
- A3a inject TrackerEnvironment (clock, pointer, AX, overlay, swipe), mechanical. A3b 26 golden traces: scripted
  scenarios (open/close, swipe, grow both bar kinds, hover, shift, add/remove, drag, zoom, click close, reverse,
  native look) recorded frame by frame; the 26 safety net from then on.
- A4a host + feature seam (27 poll moved verbatim); A4b geometry seam; A4c motion seam. A5 split the 1,141-line
  MissionControlLabels into +Tracking/+Placement/+Grow, extract ReadingQueue/SpaceOrder/AXApps.
- A6 (from the phase review, 2026-11-29; Dock only, goldens byte-identical, before B1):
  A6a (done 2026-11-29) readers = injected AX I/O + one shared read logic that the goldens run (FakeDock supplies
  AX and timing, its hand copy of DockReader's logic goes); ReadingQueue on the environment's clock; readers take
  space order and names from the environment; caption matching out of the tracker; AX to its own file.
  A6b (done 2026-11-29) one BarSource per host in the environment: bundle ID, features, geometry, motion, bar finding,
  showsMissionControl, reader factory, MagnificationPolicy, kept stores (load and save, per-host folders, 26's
  folders byte-identical), reader cadence; the native-look gate applied once.
  A6c (done 2026-11-29) motion dispositions replay / follow(why) / hide(for: filmed span, why); every motion happens
  under per-frame tracking, features only decide what can replay or hide; gate covers all three; the tracker hides
  the open, the grow, the reverse, the shift and desktops added and removed.
  A6d (done 2026-11-29) renames (dock -> reported, dockPID -> pid, barHeight -> travel) and stale Dock wording in
  shared code; the features' explanation in `BarFeatures` alone, step names out of the app's docs; dead code; the
  hover types to `BarHover.swift`.
  A6e (done 2026-11-29) the last Dock-only seams before B1: a `RowNormaliser` in `BarFollower` (the host's, from raw
  button frames and the group frame to a layout's rects; identity on both hosts; the shift check raw against raw);
  one AX path (`BarSource.ax` and `BarFinding`: bars, Mission Control, a bar's list, its add button; the poll, its
  resting draw and the reader all read through them; `environment.barButtons` gone); `DockReader` renamed
  `SpacesBarReader`, host-agnostic, its queue named from the bundle ID (the Dock's label unchanged); the fake reader
  `FakeSpacesBarReader` over any `FakeHostAccessibility`, `DockCalls` renamed `HostCalls`; the hover lag split into
  Spaceman's drawing (`HoverLag.over`) and the host's caption delay (`BarGeometry.hoverCaptionDelay`, asked only of
  a magnifying bar); `BarSource.keptFolders`; the hide state and rules in a `Hides` value type; traps pruned.
  After B1b, before B2: one Session struct reset by assignment (R37).
- B0 read-only probe on 27, with films, before B1a: window-server events; `AXSelectedChildren`; the add button (its
  identifier, whether it is the bar's child); a second display; how many bars WindowManager shows with the displays
  sharing spaces; AX's tree with the bar closed (R28); per-read latency of a full measure and a follow (R68);
  whether elements keep their identity within a session (R70); a trackpad swipe open and close filmed as the owner
  swipes (R64); a 120fps hover edge film at 16 (R19); 15's x correction filmed at other desktop counts and screen
  widths (R71); a thumbnail chosen on 27, for the zoom fix (R69).
  Probe run 2026-11-29 (`runs/probe`, 16 desktops, one 2560pt display, Spaceman 2.1.0):
  - Spaceman's label window (level 1001) is in front of every WindowManager and Dock window over the bar, on the
    names row and the thumbnails; only the window server's two 28pt windows at the top-right corner (layer
    2147483630) are above it. Labels show over Mission Control on 27.
  - Window-server event 1508 fires on every open and close, by `open -a` and by Ctrl+Up: on Ctrl+Up 39ms after the
    key, 6ms before AX reports Mission Control. 1325 and 1326 fire about 25 times a second throughout; 723, 822,
    827 and 1502 once or twice.
  - `AXSelectedChildren` on `mc.spaces.list` names the current desktop's button on both layouts.
  - No add button: nothing outside the list on either layout, and nothing but desktops in it.
  - Not covered: a second display and shared spaces (one display), AX with the bar closed, latency, element
    identity, the swipe, the hover edges, other counts.
  - cover.py on the probe, the resting draw only: rest passes (centre offset x −0.1, y −1.6). The open fails
    (labels at rest about 4 refreshes before the row lands, captions showing above them), the close fails
    (captions bare about 3 refreshes as the row leaves), and the thumbnails at 16 fail (a label under every
    thumbnail while macOS captions only the hovered one).
- B1a (done 2026-11-29) inert on 27, `.perFrameTracking` still off: WindowManager's normaliser (R15); its reader,
  `{ SpacesBarReader(environment: $0) }` in `makeReader` (R44); the fake WindowManager as an `AXClient`, a
  `FakeHostAccessibility`, seeded from `macos27-bar.md`'s trees (R42); the geometry answers (R10), with
  `captionCentres` per bar kind (R66), hover on the picture and the caption's delay (R19); WindowManager's add-button
  find from B0's answer (R38); `showsMissionControl` (R1); the learned policy or a reported one (R3).
  Built: `WindowManagerRow` tells names (group ≤ 93pt), 15's full-size thumbnails and 16's magnifying ones (cells
  narrower than 160.27, or uneven), from the group frame and the cells' widths, for the normaliser and the geometry
  alike; `captionCentres(below:on:labelHeight:)` takes the bar's frame; labels 5.5pt above each kind's baseline (the
  names row's resting rule); `retraction` over a travel of 44 (names) or the bar's height; `centred` AX-centred at 15,
  unmoved at 16 and on names; WindowManager shows Mission Control while it shows a bar; no add button; the learned
  policy kept; the resting draw reads the bar's frame and normalises through the source. No golden moved.
- B1b (done 2026-11-29) what the owner sees: `.perFrameTracking` on, with every motion answered (R26), the labels
  drawn in the spaces' colours, the native look off.
  Built: the window server's events are the host's facts (`BarSource.events`, `MissionControlEvents`): the Dock's
  1327 and 1328; WindowManager's 1508 alone, told apart by whether Mission Control shows (tracked, or tracking ended
  under 0.6s ago, the close's own event coming late, R72). WindowManager has `.windowServerEvents` on, but its poll
  keeps 50ms, as `announcesEveryOpen` is false (R73). The open is hidden from the event's own time
  (`beginTracking(announcedAt:)`), or from the poll's start without one, and from the session's first reading of a
  bar too, the later end winning. The answers (`WindowManagerMotion`):
  - open: hide 135ms: the event within 5ms of AX's first bar (B0), the names row at rest 129ms after AX in r1's
    warm-up;
  - grow: hide 670ms from the reading that first shows the names grown (`noticeHiddenGrow` in `take()`), or that
    first shows a bar already grown, the pointer in the names' band as Mission Control opened (a hot corner, or the
    pointer on the menu bar); the pointer's hide gone: AX switches 27-41ms after the pointer, 15's captions settle
    650-700ms after it, 16's band about 525ms;
  - shift at 15: hide 670ms from the reading (AX 23ms after the pointer leaves, settled about 690ms after);
  - add, remove: hide 1s, a guess (the Dock's add, its longest glide);
  - closes, clickClose, choose, reverse, zoom, makeRoom, dropSettle: follow, with why; the swipe follows the reader
    (R64).
  At 16 only the hovered picture's label shows, through the learned policy and `ShownLabels`: the bar is learned to
  magnify in the first reading of its thumbnails, under the grow's hide, and `hoverCaptionDelay` answers nil without
  reporting it unmeasured, so no label is kept beside the hovered one (R19). The poll's resting draw is deleted
  (`drawRestingBars`, `windowManagerCaptions` and its file, `showingRestingLabels`, `displaysShareSpaces` in
  `SpaceOrder` and the environment, `BarSource.bars(in:)` and `buttons(in:)`), and the mirroring with it (R65).
  WindowManager's goldens are per-frame traces through `FakeWindowManagerReader`; no Dock golden moved.
  The first films at 15 and 16 check with cover.py: the open's labels arriving with the names row at rest, none
  before, from `open -a`, Ctrl+Up, a hot corner and a swipe; whether 1508 comes for a hot corner and a swipe (R73),
  and when after each close (R72); at 15, no frame of labels over captions already riding before the grow's cut,
  and the labels back as the captions settle under the thumbnails; at 16, the names cut and the labels cut in the
  same frame (a review held that the hide from the reading starts a frame or two after the names start to change
  at 16; the film decides whether it needs a lead, R55), then only the hovered picture labelled, none between
  pictures or off the bar; 15's slide-back covered from its first moved frame to its last (a second slide, for B4's
  replay); a desktop added and removed at 15 against the 1s guess; every close's captions bare only between AX's
  report and the first moved frame; the zoom (R69).
- B2 (done 2026-11-30) the labels move with the bar on 27, from `runs/swipe1` and the opens of r1, r2, e2 and probe
  (`macos27-bar.md` sections 4, 7 and 8), B2a's names-row close among them:
  - never fade: the label windows go up, empty, as the labels are turned on and again after a reset, and stay in;
    `hide()` empties them. swipe1 filmed 2.1.0's labels, ordered in at 1508 as a swipe opened Mission Control, held
    off the screen until it settled and faded in from 22% over 250ms; one ordered out went in a frame. Every layer of
    theirs is a `StillLayer` or `StillTextLayer`, taking no implicit action for any key (the action dictionaries left
    `onOrderIn` and `opacity` animated). Pinned by `testNoLayerTheLabelsAreDrawnWithTakesAnImplicitAction` and
    `testHidingTheLabelsKeepsTheirWindowsInUntilClosed`; every golden moved by the `prepare` at "labels on".
  - `.swipes` on for WindowManager, split from a new `.clicks` (clicks, their closes and zooms, desktops added and
    removed by a click, drags), which stays off; the swipe tracker's tap listens for either.
  - the swipe: `BarSource.swipe`, a `SwipeMotion` per host, its lag and its finish each way. Fingers down, the labels
    draw the fingers' place at their frame's time less the lag (`SwipeTrail`, the trackpad's reports noted as they
    come, interpolated): 44ms opening, 60ms closing, the captions' fits; gain is the geometry's travel, 44 on the names
    row. The frame's time is when Spaceman's own drawing reaches the screen, so its frames are allowed for. Once they
    lift, the finish is replayed as a slide from where the bar showed at the lift to rest opening, off closing: a
    critically damped spring, ω 24.25/s opening, 22.25/s closing, released at the lift (`MotionTiming.spring`, an
    `Easing` beside the Bézier, cut within 0.1% of its end). The Dock's lag is 0 and its finish nil: unchanged.
    A close swipe is the host's once the reader has the bar gone, as WindowManager's has it 17-27ms in.
  - the keyboard open: replayed from 1508 on the spring, ω 24/s, released 10ms after, from 44pt above; the hide gone.
    It slides in the reader's first bar where there is no kept layout, as WindowManager reports its bar as the open
    starts (`MissionControlEvents.barReportedWithin`, 30ms; nil for the Dock, which answers only once its bar is in).
  - the names row's close (B2a): replayed on section 4's pooled curve, 19ms, 261ms, (0.251, 0.010, 0.238, 1.025),
    from 1508 where it came between the reading that had the bar and the one without, else the readings' midpoint.
    R28's tracker half and R29 below. The thumbnails' close stays followed (B2b).
  - phantom sessions (R72): an event is a close's while tracked, while a swipe moves or has just been let go, and for
    1s from the close's own start; the poll finding Mission Control open under 0.1s after such an event replays the
    open from it.
  - goldens: every Dock golden moved by the `prepare` alone; none by the motion. WindowManager's re-recorded, three
    renamed, four new (the swipe open and close, the close from its event, the open taken for a close's event).
  - after review: an open the poll finds just before its 1508 waits hidden 30ms for it and replays from it (R73); a
    close turned back, once the reader has the bar back in, replays the open's spring from a later 1508, else the
    readings' midpoint, from where the close had the labels, a close's second 1508 alone turning nothing back (R78);
    the bar going during a replayed open, once seen, closes from where the labels are (R27); an event-started open
    draws only once the bar is seen; a closing swipe started mid-slide keeps the slide until the host takes it;
    fingers down opening hide the labels before the first report; a swipe let go where it started is followed (R77); `closeBegan` is tracking's end unless the close ending it was replayed (R72); swipe reports and
    lifts are timed by their events' own timestamps (R76); `prepare` orders in only windows not in, and `hide()`
    clears the windows' backing until labels show again (R75). The fake overlay's `hide()` leaves it showing, as the
    real one's windows stay in. Ten Dock goldens moved, by that and by fingers down hiding: the look captures',
    the strips', `testAGrowAndAHoverOnTheBuiltIn`, `testPlatesOnTheBuiltInWhileItsStripIsAwaited` and
    `testASwipeStartedDuringTheKeyboardOpensSlide`. Four WindowManager goldens new: the poll's open just before its
    event, an open during a close and during a swipe close's finish, and a keyboard close's second 1508.
  Next, matching the grow and the slide-back, which keep their hides (B3, B4).
- B2c (done 2026-11-30) the watch on the bar: where WindowManager has really drawn the names row, read off the screen,
  corrects the labels where the motion model can't know what WindowManager will do (`macos27-bar.md` section 7):
  - `BarWatcher`, WindowManager's `ScreenWatch` (nil for the Dock): ScreenCaptureKit streams the top 50pt of the
    bar's screen at a pixel a point, luma only, up to 120fps, without Spaceman's windows or the pointer, on its own
    queue, each reading handed to the main thread with its display time. One stream a Mission Control session: started
    as tracking begins, on the bar the session opens on (or the first one read), stopped as it ends. Recording, it
    notes its start-to-first-frame time and a tally of complete and idle frames each second, and keeps up to 5 bands
    of each kind it read (rest, moving, band, nothing) to bands/ beside the log, as the stream gave them: fixtures
    for the next filmed run, since the finder's levels were tuned on ffmpeg's decode of HEVC films.
  - `NamesRowFinder`: the captions' ink in windows 40pt either side of four captions spread along the resting row,
    clear of the window's sides, centred within 2pt, in one run of rows no taller than 15px (section 7 of
    macos27-bar.md: the captions' last rows over a menu bar item misread); two or more bottoms agreeing within 1pt
    give the offset, read to 24pt up. Above that, the band's bottom edge, where two or more windows find a rise of
    8-60 levels over 3 rows out of the band's grey there, learned window by window from the last frame with captions
    (it lets the wallpaper through: 79-92 across the films' row), read from 18 to 40pt up. Otherwise unknown. On
    b2-watch2, b2-watch1 and swipe1 against mc27's reading of the 2x film: rms 0.11-0.18pt, worst 0.66, none over
    1pt off, nothing read with Mission Control closed, and the band read in half to three quarters of its frames.
    Fixtures: `SpacemanTests/Fixtures/NamesRow`, cut by `analysis/watch_fixtures.py`.
  - `ScreenCorrection`: the stream sends a frame only when the screen changes, so the latest sighting stands while
    the stream runs (started, not stopped, no error since; a stopped stream corrects nothing), however old: the
    oldest kept is the newest older than 250ms, the row at rest before a close. Every rule sets the screen against
    the model only at the time the screen showed it: a sighting against the model at its display time; one with none
    newer 25ms on, the row still, against the model 25ms back. And every rule allows the screen a frame behind the
    model, the gap between the model's last two frames: the model is past the screen only by as far as the row is
    from anywhere the model was over that frame, nothing within it, and without the model's place a frame before
    nothing is judged. A keyboard close's start, taken between two readings, and a swipe's pooled lag leave the
    screen up to a frame behind, speed times lag clearing 3pt on any fast close; the fake streams' runs and the
    reviewers' simulators show nothing held, replayed or eased through a frame behind, and nothing held or replayed
    through a frame and a half, at 60 and 120Hz.
    Closing, the row at rest (within 1pt) and still while the model then was over 3pt off rest holds the labels
    where they are: as long as the fingers are down, and at most 150ms after the release once they are up (the lift,
    or a keyboard close's start), when a row still at rest has the close from rest replayed from then. After a hold,
    the row 1pt or more off rest while the model then was over 3pt past it, and 8pt with the fingers down, replays the
    close from rest (`WindowManagerMotion.closeFromRest`, section 4's spring, ω 24.75, which section 7 fits to the
    untracked closes), released to reach that sighting at its display time. A frame the finder can't read straight
    after the hold, the fingers up, has the row past where the captions read (26pt) and replays it to reach that; the
    first frame read after it may release it earlier, never later; with the fingers down the hold stands. The replay
    stands for the rest of the close, labels held above it waiting until it reaches them. The row moving within 3pt
    of the model puts the labels back on it at once, after a hold too; both moving over 3pt apart the same way two
    sightings running move them that far off it, never past rest or gone; otherwise the model. A row still mid-way,
    as a frame WindowManager draws twice, holds nothing, and one sighting short of the model, as its first held
    frame, is no drift. The labels never step back against the model's way beyond 4pt a frame, and wait where a
    correction left them ahead of it.
  - Screen Recording: asked once a launch while the labels are shown on 27, whatever the style, at launch and as
    tracking starts; Preferences notes it, beside the note that the native look is 26 only. Without it the
    watch never starts and the labels move as before.
  - latency: film27's log brackets each frame's delivery between the lines written either side of it; on b2-watch1
    and b2-watch2 (85 and 140 frames) nearly all fit −6 to +4ms of the frame's display time, so a reading reaches
    the tick within a frame. The motion recording notes each, "screen …, Nms after it showed", to check the watcher's.
  - goldens: none moved; three WindowManager goldens new (an untracked close held then replayed, a hold with the
    fingers down in a tracked close replaying nothing, a stiff open eased), on a fake stream 50ms late to start that
    sends changes only, the untracked close after the row has stood at rest over 2s. The labels are drawn alike, by
    what the trace's overlay draws frame by frame, with no watcher, without Screen Recording, with nothing read, with
    a keyboard open or a swipe open's finish drawn twice for a refresh or held three refreshes mid-way, and from a
    stream stopped by an error on. Those runs show the screen where the unwatched run's model had the row, and send it
    also a frame late, changes only: so too a keyboard close on `WindowManagerMotion.close`, plain and drawn twice
    mid-way, a tracked swipe close at about 150pt/s, and a flick lifted 30ms in at 400pt/s, each of which the hold
    judged against the model's place now held, then replayed; and the keyboard close and the flick with the screen 8ms
    and a whole refresh behind the model, and the keyboard close at 120Hz a refresh behind, which, with no frame
    allowed, held and replayed or eased.
  - Removed 2026-12-03 at the owner's decision: he wants no stream of the screen, which had macOS show its recording
    indicator at every open and added load, and the labels look as good or better on the motion model alone.
- B2d (done 2026-12-01) slow swipes, from lee-clip-1400's `motion.log` (`macos27-bar.md` section 7):
  - a swipe begun with Mission Control open leaves the bar (`SwipeState.leavingBar`) from the fingers down until it is
    seen to close it, so AX's no bar about 60ms in and its 1508 start no close while a slow close's way is unknown;
    one let go before is a swipe that left the bar.
  - a close the host took, let go slower than 0.5 |p|/s short of halfway (`SwipeSpringBack`), springs back on the
    open's finish from where the labels are, a reading with no bar starting no close until AX has the bar back; with
    no bar 0.4s after the lift, the labels close from where they are. A faster close AX has back after the lift turns
    back, as before. The rule rests on 16 lifts in the log, 10 at 0-0.44/s sprung back and 5 of 6 at 0.57-2.35/s
    closed; the spring back's curve, a slow close past halfway and a slow open are unfilmed.
  - goldens: ten moved by one line each, the frame between fingers down and the first move no longer remeasuring
    (four Dock, six WindowManager); four WindowManager goldens new (a slow close's start, a close let go still and
    one at 0.35/s springing back, one at 0.6/s closing).
- B2b the thumbnails' closes, measured in `macos27-bar.md` (at full length, labels mind the menu bar, R18). B3 grow +
  draw-in at 16 (cut). B4 grow at 15 (MotionPath: separate x/y curves, 11pt first-frame jump, crossfade union), and
  the slide-back's replay if B1b still hides it. B5 the hot corner's open (needs its film).
- D1-D3 native look on 27 (per-OS caption metrics, Screen Recording, strips at 16, riding looks at 15).
- E swipes (the feature), thumbnail clicks, switching while open, add/remove, drag: each after its own film.

## Film still needed
cover.py on B2's build, per motion: the swipe's lag and finish, the keyboard open and close, no fade (R75, R76);
swipes snapping back, reversed, from the thumbnails and at 15 (R77); 1508 from a hot corner, and after more closes from
both rows (R72, R73); full thumbnails close (taller band or menu bar hidden); 15-desktop entry map + ends; more
off-centre leaves at 15; opens x5 from a hot corner; E's interactions; a second display / another width; 120fps edge
crossings at 16, onto pictures from the side and from above (R19); AX's lead over the film while magnifying at 16
(about 20ms), for a per-host reading lag; how many bars show with the displays sharing spaces (R65); 15's x correction
at other desktop counts and screen widths (R71); cover.py on B2c's build with Screen Recording granted, over fast
swipes and untracked closes, with its recording's watch latency, first-frame time and frame tally, its kept bands as
the finder's fixtures, and the app's CPU while watching (R80, R81, R83, R84).

## Traps for later steps
Each says the step that clears it. Merged traps go under one of their numbers, not always the lower, and name the
others: "(With R39.)".

Left by A4a.
- R4. Renamed by A6d: `noteWindowsOverBars(pid:)` → `MissionControlLabelOverlay.level(windows:over:pid:)` takes the
  host's pid. Its rule (just above the host's highest window over the bar) is still the Dock's, and its reasons, which
  the debug recording notes, still say "no Dock window over the bar" and "the Dock's layer". B1a checks which of
  WindowManager's windows hold its bar, and words the reasons for the host; no golden notes them.
- R8. (With R47.) `PreferencesView` (~511, 521) says the native look "works only on macOS 26", and asks
  `TrackerEnvironment.live.allowsNativeLook` itself. Whoever changes the gate (D1, a per-feature native look) updates
  both.

Left by A4b.
- R10. (With R23.) B1a answered `captionCentres`, `showsThumbnails`, `hover`, `hoverPasses`, `retraction`, `travel`
  and `centred`; B1b `hoverCaptionDelay`, nil until the 120fps film (R19), which tracking at 16 asks every frame.
  Still unmeasured, their fail-safes a last resort, none asked with the swipes and the native look off: D1
  `plateCeiling`; E `closeButton`, `predictedCentres`, `grabOffset`, `dragGap`. `retraction` and `travel`
  assume AX's group rises with the bar as it closes, which is unfilmed (R28).
- R12. The grow's placement in `startGrowIfDue` (the hovered place, `dx` from the entry x) is the Dock's rule in shared
  code: B3/B4 move it into a GrowPolicy. On 27 at 16 the layout doesn't depend on the entry x; at 15 it follows it.
- R14. The tests' `DockMeasures.fullMargin` copies `DockGeometry.fullStripMargin` (77.5); change both or neither.
- R15. (With R39.) `RowNormaliser.windowManager` (B1a) turns WindowManager's buttons' Accessibility frames, centred on
  their origins, into rects, the resting draw's too, and moves 15's thumbnails by film = AX − (0.25 + 0.5·n) for
  Desktop n, on the row `WindowManagerRow` tells full-size thumbnails, at any count (R71). The group's frame
  (`mc.spaces`) is a top-left rect and never moved. The layout keeps the first and last buttons' raw AX x apart from
  its rects, and the shift check compares them with raw `position(of:)`, so a normaliser can't make a shift
  (`SpacesBarReaderTests.testANormalisersRectsNeverMakeAShiftOfTheirOwn`). The shift path moves the normalised rects
  by the raw dx (`BarFollower`, `layout.offsetBy(dx:)`), so `row` must commute with an x translation, as the per-place
  rule does (`BarGeometryTests.testARowsRectsMoveWithItsFramesAcross`); one that hangs on where the row sits, as R71's
  uniform scale would, needs the shift path to offset the raw frames and re-run `row`. `row` must give a rect per frame:
  `RowNormaliser.rects` asserts it in debug, as the measure and `following` zip them with the buttons. Its closures,
  and `BarFinding`'s, ride to the reader's queue and aren't `@Sendable` on Swift 5, so nothing checks they hold no
  shared state (R53).
- R16. `BarLayout.frame` is the bar's group (`mc.spaces`), never the union of its buttons: 27's names buttons reach
  y −97, above the screen.
- R17. `BarMagnification.learn` keeps its own copy of the hover rule's pointer-over-the-bar test. B1a kept it: its
  "on a thumbnail" half is a 2-D containment the Dock's tests pin
  (`testEvenWidthsTellNothingWithThePointerOffTheThumbnailsThemselves`), not the Dock's x-only hover, and asking the
  geometry's `hover` instead moved about 20 Dock goldens. On 27 the copy tests the cell, not the picture; whoever
  changes it decides both hosts' rule for "on a thumbnail".
- R18. B2b needs a menu-bar question in `BarGeometry`: 27's thumbnails close showing only their part below the menu bar.
- R19. B1a's hover on 27 is x-only, on the picture's span (0.840 of the cell and 1.47pt at 16, 0.839 at 15), within
  the bar's band, as the films show the caption on the pictures' row and above it alike; `hoverPasses` are each
  picture's edges, the gaps hovering none. B0 made no 120fps edge film, so `hoverCaptionDelay` is nil, no label
  beside the hovered one, an answer since B1b rather than an unmeasured one reported. That film, checked by
  cover.py, still decides whether crossings onto a picture from above need two dimensions (pass edges with an axis, a
  2-D `PointerPace`), whether 27 keeps a label across a gap, and the delay: how many frames after the pointer's
  crossing the caption moves, Spaceman's two frames of drawing being shared (`HoverLag.over`).

Left by A4c.
- R21. B3: `GrowMotion.captions` is required, but at 16 the names cut out and nothing rides; B3's GrowPolicy decides.
- R22. B4: per-axis keyframes are linear samples over the span, so the 11pt jump needs a keyframe or step of its own;
  `growStart`/`growIsOver` take a per-axis grow's earliest start and latest end, to check against 27's reports.
- R24. E: with no `dropSettle` a dropped label waits for the window server's "ended"; check 27 sends it.
- R25. (With R59.) A new `BarMotion` field needs a row in `testEveryReplayedMotionIsTheEnvironments`, a follow test in
  `MotionNotReplayedTests`, a hide test in `MotionHiddenTests` if the tracker hides it, and its triggers in
  `BarMotionTests.triggers`, which fails until it has them. `triggers` copies by hand where the tracker starts each
  replay and hide: a new trigger, or a hide at a new site, needs its row there and a `MotionHiddenTests` test, as
  B1b's `growReported` (the grow's hide, from `take()`) has. The add and remove hides time their span from the window
  server's "began" where it came (R56), even when the reading shows them later; a hidden add or remove from a click
  (`startReflow`) is noted "(hidden)" at the click but hides only from the reading that shows it. The gate models
  triggers, not geometry: a wrong geometry answer skews the triggers, and with them their replays and hides, while
  the gate passes.
- R26. (With R34.) The gate (`BarMotionTests.faults`): every motion happens on screen once `.perFrameTracking` is on,
  as the user causes it, whatever else is; other features only decide which triggers the tracker sees. Each motion
  needs an answer; a `.replay` or `.hide` needs a trigger the tracker sees (`triggers`, `sees`); a `.follow` or
  `.hide` always gives a why that isn't blank; a hide's span is more than 0. Splitting a feature can't keep a motion
  off: it only decides what can be replayed or hidden. `testEveryHostAnswersEveryMotionAsTheGateHasIt` is the guard;
  `testWindowManagerPassesTheGateTrackingPerFrameWithAnyFeatures` and
  `testWindowManagerHidesWhatItsAccessibilityLeadsAndFollowsTheRest` pin B1b's answers. Following is wrong wherever
  27's AX leads, so each follow's why says what makes it safe; those cover.py must still settle:
  - reverse: B2 replays the names row's close, so the gate would take a replay of it, but WindowManager's one event
    marks a close while Mission Control shows: only the reader reporting the bar back in turns a replayed close, and
    the labels go to rest with it. Unfilmed.
  - clickClose, choose, zoom: AX reports the bar closed 60-76ms after the click goes down, and the first moved frame
    comes 101-127ms after; a followed zoom leaves the labels over the zooming desktop until the reader reports the
    close. E hides them at the click, or a step turns clicks on first (a feature of their own) and builds the
    click's hide. The zoom fix's own trap is R69.
  - makeRoom, dropSettle: with `.swipes` off nothing sees a drag, so only a follow passes.
  Not among the 13 motions: the swipe (`SwipeMotion`); the hovered label at 16 follows AX, which leads the film by
  about 20ms while magnifying, a reading lag for the reader rather than a motion to answer; and 16's draw-in after the
  pointer leaves, the ends drawing in 28pt, where nothing is labelled.
- R27. `timedPlacement`'s "not Mission Control" takes a reading with no bar for it only once it was taken
  `barReportedWithin` after the event (30ms on WindowManager, whose bar comes within 5ms of 1508; nil on the Dock,
  which answers an open only once its bar is in), and only while no bar has been seen this session: once one has, the
  bar going is a close, replayed from where the labels are. On WindowManager an event-started open draws nothing
  until the bar is seen, so a stray event's session shows nothing before it ends. A slower WindowManager would end a
  real open there, which the poll would then track unreplayed.
- R28. (Tracker half done by B2.) film27's sampler logs `bar closed` when WindowManager's app has no Accessibility
  children: its Mission Control leaves the tree at once, before the bar moves, at every close. The reader reports no
  bar, and from rest that starts the close, as Ctrl+Up does on the Dock; `reported >= 0.9`, the Dock's "fully up at
  once", never comes on 27. Whether `mc.spaces` lingers in some closes is unprobed; `retraction` and `travel` still
  assume the group would rise with the bar (R10).
- R30. B3/B4: `GrowMotion` is the Dock's shape. `growTiming` picks captions or thumbnails by `magnifies`, led by 0 or
  half a frame (the Dock's fit), which 27 inverts; `thumbnails` also times `growStart`, `growIsOver` and the record;
  the grow's `delay` comes after 27's 11pt jump.
- R31. B4: the overlay's uniform keyTimes can't hold a step: B4 needs keyTimes from `TimedMove` and a jump component.
- R32. B4: the caption ink's union over the crossfade is a size, for GrowPolicy.
- R33. D1: an unreplayed motion counts as resting, and `captureSettle` (0.3s) is shorter than 27's grow, so captures
  can shoot mid-ride.
- R35. E: `justStarted`, `startAfterNudge` and `watchAfter` were measured on the Dock and go with `makeRoom`.

Left by A5.
- R37. The split left much of `MissionControlLabels`' state internal, as its extensions set it. A pointer type and a
  per-session state struct would let it tighten later (after B1b, before B2).

Left by A6a.
- R40. The fake reader (`FakeSpacesBarReader`) times a read by a copy of the follower making its calls as the read is
  asked for, then makes the read again as it lands. That holds only while three things do: a call that times out
  fails, a hang is fixed when the read is asked for, and once one call answers no later call can time out. Then the
  calls a read makes until the host answers, and how long they take, hang on what the follower measured, not on what
  the host shows. `land` guards it, asserting on every golden read that the read's calls are the copy's
  (`XCTAssertEqual(ran.calls, flight.calls)`). `FakeWindowManagerAccessibility` (B1a) keeps all three as the Dock's
  fake does, both timing calls by `HostCalls`' two timeouts.
- R41. Fake element identity: `FakeDockAccessibility` keeps each bar's, list's, add button's and thumbnail's element
  for its whole life, across a grow, a close turned back and a close and reopen, and since B1a
  `FakeWindowManagerAccessibility` keeps its own alike. Nobody has checked what the Dock does. A new session measures
  afresh, but within one, if the Dock makes new elements, the live reader measures where the fake follows (the shift
  check and the thumbnail follow find their elements gone), and the goldens hide it. Check it on 26 before a golden
  leans on such a follow; WindowManager's is R70's.
- R42. What the goldens still bypass:
  - `FakeSpacesBarReader` hand-copies `ReadingQueue`: one read in flight, a forced measure captured at the request,
    and a read of an earlier session dropped.
  - The fake reader's request-time copy calls `spaceOrder` and `storedNames` a second time per read, and runs the
    source's `finding` closures it measures with (`bars`, `list`, `addButton`) twice per read too, a test's overrides
    among them, which would distort any environment or finding closure that counts its calls.
- R43. `spaceOrder`, `storedNames` and `now` are now called off the main thread, on the reader's queue. Live they are
  safe (`SpaceOrder` asks the window server, `SpaceNameStore` serialises on its own queue, the uptime is any
  thread's), but `FakeSystem`'s read its plain vars, safe only while the fake reads on main. Any test that runs a
  real `ReadingQueue`, and `SpacesBarReader` on 27, must keep them thread-safe, as `SpacesBarReaderTests` does with
  `TickingClock` and fixed answers.

Left by A6b.
- R48. The fakes' `grantedStyle` and `lacksScreenRecording` are independent: the goldens draw the native look while
  asking for Screen Recording, which live can't both be. A test that infers one from the other, or a fake that makes
  them agree, changes the goldens.
- R49. What 26 kept stays in its folders on a Mac upgraded to 27, unread and never cleared. Harmless while 27 keeps
  nothing; clear them if the caches folder's size ever matters.
- R50. `MissionControlLabels.Kept.feature` still decides what is read back by features (`.nativeLook` for strips and
  looks, `.perFrameTracking` for magnification), apart from the environment's native-look gate. If D1 splits the
  native look into captures and strips, `.strips` moves to the feature that carries strips.
- R51. WindowManager's reader cadence is the Dock's half second (`BarSource.windowManager`'s `measureInterval`),
  unmeasured on 27: B0 timed no read, so B1a left it. Set it from how fast WindowManager answers a full measure (R68).
- R52. The reader follows the policy copied at each request (`let policy = magnification`), which holds only while
  every `MagnificationPolicy` is a value type; on Swift 5 the `follows` closure isn't `@Sendable`, so nothing checks
  it. A policy that is a class, or holds shared state, must hand the reader a snapshot of its own.
- R53. `BarSource.makeReader`, `makeMagnification` and `measureInterval`, and the reader's `ax`, `finding` and
  `normaliser`, are read only as the tracker and its reader are made: changed after, they do nothing. A test that
  wants another reader, policy, cadence or Accessibility sets it first. The `finding` and `normaliser` closures then
  ride to the reader's queue, and on Swift 5 aren't `@Sendable`, so nothing checks they hold no shared state; a
  test's override that counts or records must lock, as R52's policy must snapshot.
- R54. On 27 the environment's gate short-circuits: `labelStyle()` and `needsScreenRecording()` never call
  `CGPreflightScreenCaptureAccess`, nor does the launch's permission check, where before A6b each preflighted. Harmless
  now; D1 checks nothing it adds relies on the preflight having run. Preferences still preflights, as its argument.

Left by A6c.
- R55. A hide starts at its trigger and has no delay: it uncovers the native captions from then until they move.
  B1b's grow hide starts at the reading that first shows the names grown, 27-41ms after the pointer, AX's switch
  coming before anything moves: at 16 the names cut 8-41ms after it, at 15 the captions start 10-16ms after it, so
  the labels go within a frame of them either way, where the pointer's hide uncovered "Desktop N" for the 35-68ms
  until the names cut. If cover.py finds the labels a frame late at 15, over captions already riding,
  `Disposition.hide` needs a lead as well as a span.
- R56. Where each hide's span is measured from, as B1b's spans were fitted: the open from the window server's event
  time where it starts tracking (`beginTracking(announcedAt:)`), else from the poll's `trackingStarted`, and from
  when the reader noticed the session's first bar, the later end winning; the grow, the shift, and an add or remove
  without the window server, from when the reader noticed the change (halfway between its last two readings), the
  grow at the reading that first shows the names grown, or a bar first seen grown (`noticeHiddenGrow` in `take()`;
  no hide starts at the pointer); an add or remove with it from its "began"; the reverse from the window server's
  event or when the reader noticed the bar coming back in.
- R57. (With R3's tail.) A hide draws its screens empty, their windows kept in: `render`'s `held` screens. Since B2
  no window is ordered out until the labels are turned off or reset (`hide()` empties them), as a window ordered back
  in reaches the screen about 3 frames late on 26 and, on 27, fades in once Mission Control has settled. The overlay
  shows a held screen's window empty, orders it back in if it is out, and raises it with the labelled ones, so
  Mission Control reordering its windows can't bury it. A frame waiting on the reader under a hide renders held too. While hidden the tracker still places the bar where the reader has it
  (`retraction`), undrawn, so a close, a grow or a remeasure starts as it would, and a hidden frame counts as motion,
  so no capture or strip is taken. Magnification is still learned under a hide: AX's readings then are end states,
  not transients, and 27's first session at 16 learns it in the first reading of the thumbnails, under the grow's
  hide, so the hide never ends on all 16 labelled. The real overlay's raise and order-in of held windows are
  reviewed, not tested: the fakes record `held`, not windows.
- R58. The hide rules are `Hides`' (`HidesTests`): a hide ends once past its span and once a reading taken after its
  trigger is in hand (`prune`), so a stalled reader keeps the labels empty; hides of the same screen, or of every
  screen, merge into one with the later trigger and the later end (`add`); a replayed motion holds the hides of the
  screens it moves until it ends (`hold`), so labels never drawn there never move from there; a swipe ends the
  every-screen hide (`endAllScreen`); and `held` lists the screens drawn empty. Where the tracker calls them is
  `MotionHiddenTests`': the open's and the reverse's cover every screen (`on: nil`, passed explicitly); the grow's,
  the shift's and a desktop added or removed cover only their bar's; the `didSet` of `slide` (the open, the closes,
  the click close, the choice, the reverse) holds every hide, and of `zoom` its screen's and every screen's. B4's grow
  and shift replays, once they start under hides, go through the same site (a `didSet` on `grow` and `shift`, holding
  their screen's). A followed close leaves the labels hidden as the bar goes. A swipe the host has taken, whether while
  the fingers are down or as they lift, ends every screen's hide, its motion being up and down; a bar's sideways
  hides stay. One it hasn't taken ends none. Tracking's end clears them.
- R60. One answer per motion can't hold 27's grow: replayed at 15, where the captions ride, and cut at 16, where the
  names cut out and nothing rides. B3/B4 make the grow's answer depend on the bar kind (a disposition per kind, or
  asked of the bar), and the gate checks each kind. The shift needs none: it never fires at 16, whose strip never
  slides.

Left by A6d.
- R63. Shared code's docs still name the Dock where the claim is the Dock's, measured on 26: its timings (the opening
  swipe's 140-300ms, the drop's reorder, `captureSettle`'s 0.27s), its Accessibility silent until the bar lands (R27),
  its "fully up at once" (R28), Ctrl+Up dropping Mission Control from its tree, the native look's caption metrics, the
  spaces' order from its preferences, its dock-control swipe events, and the debug probes of its buttons. So do its
  reports that trail the bar: the grow and a click's close reported only well into them, which 27's film contradicts
  (its AX leads both), and, unfilmed on 27, the swipe's reports, the reverse, desktops added and removed, a drag's
  room made, the shift and the pill. Each step that films WindowManager's counterpart rewrites the claim for the host
  or moves it into the host's own types.

Found by the phase reviews, left by A6e.
- R65. B1b deleted shared-spaces mirroring with the resting draw and its golden: the tracker labels each bar the
  reader measures on its own screen, and porting the mirror (one bar's labels copied onto every screen) into the
  follower, the hides and the screens' windows isn't small. If WindowManager shows one bar with the displays sharing
  spaces, the other screens go unlabelled; B0 couldn't count them (one display). A film with two displays sharing
  spaces decides whether the follower mirrors.
- R68. WindowManager's per-read latency is unmeasured against the tick's 4ms `readingWait`: a slower full measure
  draws labels a frame behind the reading, or stalls the frame up to the wait. B0 didn't time a full measure or a
  follow; once one is timed, set the cadence (R51) and, if needed, the wait per host.
- R69. The zoom fix (`keptToThisDesktop`: the labels kept to the desktop Mission Control opened on once the bar is in,
  `showOnEveryDesktop(false)`) runs on 27 since B1b, unfilmed there. B0's film of a thumbnail chosen on 27 checks
  the labels don't ride the zoom onto every desktop's windows, or sit over another desktop's.
- R70. Whether WindowManager keeps element identity within a session: the follower's shift check and thumbnail follow
  find elements gone if WindowManager makes new ones mid-session, measuring every read. B0 didn't check it (an element
  compared across reads, `CFEqual`); `FakeWindowManagerAccessibility` keeps its elements for its life, as the Dock's
  fake does, until it is checked. The Dock's is R41's.
- R71. 15's x correction (R15) was filmed at 2560pt wide with 15 desktops only, and B0 filmed no other count or width.
  A uniform-scale fit, film ≈ 0.99683·AX − 0.09 (rms 0.14pt, worst 0.33), fits the 15 measured centres as well as the
  per-place rule (rms 0.18, worst 0.50); its inputs and fit are in `macos27-bar.md`. B1a leans on the per-place rule,
  applied to every row `WindowManagerRow` takes for full-size thumbnails, which it tells from 16's by cells narrower
  than 15's 160.27: both inferred from one count either side on one screen. A scale hangs on where the row sits, so
  it doesn't commute with an x translation: the shift path would then offset the raw frames and re-run `row`, not
  move the rects by the raw dx (R15).

Left by B1b.
- R72. 1508 marks the open and the close alike, told apart by the tracker's own state (B2): an event while tracked,
  while a swipe moves or has been let go unsettled, or under 1s (`closeEventWindow`) after the last close began (its
  replay's reference, a swipe's at the lift, else tracking's end), is the close's; any other an open. The window
  covers a keyboard close's event up to 0.8s after AX had the bar closed, and a swipe close's 13ms after its lift,
  which comes while its finish runs. An open inside the window has its event taken for a close's; the poll, finding
  Mission Control open under 0.1s (`openEventReach`) after it, replays the open from it
  (`testAnOpenTakenForTheClosesEventIsReplayedFromItOnceThePollFindsIt`), so such an open starts up to 60ms late but
  on time. A close's event later than 1s starts a session that waits hidden for a bar for 30ms and ends (R27). An
  event under 0.1s after the poll began tracking an open with no event, nothing moved and no close begun, is that
  open's (R73); a later one is a close's. The 1s runs from tracking's end unless the close ending it was replayed: a
  close turned back and then gone unreplayed starts it again. Films of more closes, from both rows, time the window.
- R73. `MissionControlEvents.announcesEveryOpen` keeps WindowManager's poll at 50ms: 1508 was filmed for `open -a`,
  Ctrl+Up and a trackpad swipe (30-35ms in). Once a hot corner is shown to send it, set it true for the 1s safety
  net, as the Dock's. Until then an open the poll finds with no event near waits hidden 30ms (`barReportedWithin`)
  for one, as AX has reported the bar 0.5ms before 1508; with none, it is followed: the labels drawn at rest, while
  the names row may still be sliding in. An event after the 30ms, within 0.1s, still replays the open from it, the
  labels jumping back above the screen.
- R74. A reset while tracked (screens changed, wake, unlock) ends tracking, closes the windows and puts them back, and
  the next poll begins it again, following the reader: the labels at rest at once over a bar at rest, or gone 670ms
  over thumbnails, as the bar's first reading has it grown already. Harmless while resets are rare.

Left by B2.
- R75. The fade's cause is inferred, not filmed: 2.1.0's windows, ordered in at 1508 during a swipe's open, stayed off
  the screen until Mission Control settled, then faded in; B2 keeps them in from "labels on" (empty, click-through,
  their backing 1/255 white while labels show, clear once hidden, over the top 400pt of every screen). `prepare`
  orders in only a window not in already; `render` still raises the labelled windows every 0.25s, which on 27 may
  restart a fade if ordering does. cover.py on B2's build decides whether a window already in shows from the first
  frame on 27, whether a clear window stays in (if the window server drops it, hidden labels would order back in and
  fade), and whether the periodic raise fades anything; if a window in fades still, the window server fades every
  window over Mission Control's opening and the labels need another window type or level.
- R76. The swipe's lag is applied at the frame's target time, Spaceman's drawing taken to reach the screen then, as
  `HoverLag.drawFrames` has it at most two frames after an input. If cover.py finds the labels a frame behind the
  row in a swipe, the lag shrinks by a frame, or the slides' half-frame lead applies to per-frame placement too. The
  trail and the lift are timed by each event's `CGEvent.timestamp`, taken as mach absolute time ticks and turned into
  uptime, falling back to the handling time for none (a synthetic event's), or for one ahead of now or over 1s old;
  that unit is unverified against a real trackpad event, so a film should check the trail's times against handling.
- R77. A swipe's finish goes the way the swipe started (opening to rest, closing off), whatever its last direction:
  swipe1's 7 all finished their way, so no snap back or reverse is filmed. A swipe let go within `restSlack` of where
  it started, turned back before the lift, isn't finished: the labels are hidden until a reading after the lift, then
  follow the reader. A swipe from the thumbnails, or at 15, uses the names row's lag and spring over the thumbnails'
  travel, the bar's height: unfilmed. Fingers down opening, the labels are hidden until the first report moves the
  bar; a closing swipe the host hasn't taken keeps a running slide, or the labels where they are, until it does.
- R78. A close the reader reports before its 1508 is timed from the readings' midpoint, half a frame either way;
  1508, coming within 2ms of AX, is used only where it came first. A 1508 during a replayed close is only noted: a
  keyboard close's second is common (Spaceman's recording on 27 has one 85ms after the first, others at 425, 695 and
  830ms), a reopen rare. The close turns back once the reader has the bar back in, on the open's spring from where it
  had the labels, timed from the latest 1508 where it came more than 30ms after the close's start (past a swipe
  close's lift event, 13ms late) and under 0.1s before that reading, else from the readings' midpoint; the labels
  catch up a frame at the reader's confirmation. The reverse is unfilmed on 27.
- R79. `.clicks` is off on 27, so clicks, their closes and zooms, desktops added or removed by a click, and drags are
  followed or hidden as before; the tap listens for the swipes and drops the clicks it sees.

Left by B2c.
- R80. The watch's latency is film27's, a full-screen stream at 2x: the watcher's own 50pt stream is taken to be no
  slower, unmeasured. A row with no frame newer 25ms after its last (`standsAfter`) is taken to be still; if the
  recording's "after it showed" runs past that, a moving row reads as still for a frame, which holds nothing mid-way
  but can start a hold from rest a frame early.
- R81. CPU and a stalled stream: a 2560x50 stream at up to 120fps for the whole session, the finder on four 80px
  windows each changed frame; unmeasured in the app. ScreenCaptureKit is taken to send frames only on change, so a
  sighting stands as long as the stream runs, the row at rest for seconds before a close. A stream that runs but has
  stalled on the row at rest would hold the labels: with the fingers down for as long as they stay down, and with
  them up at most 150ms (`holdFor`) after the release, then the close from rest is replayed from then, not
  backdated, so a slow WindowManager close that first moves later than that is replayed early. A stream stopped by an
  error corrects nothing from then, the session's labels on the model alone; it is not restarted within the session.
  The recording's "bar watch tally" lines, complete and idle frames a second, show how it really sends.
- R82. Screen Recording on 27: `needsScreenRecording()` and the launch's check now preflight there whenever the labels
  are shown (R54's short-circuit is gone on 27), and both the launch and the first tracking ask, macOS prompting
  once. A grant counts only after a relaunch, as the native look's; the watch starts on the next launch.
- R83. The watch reads the names row only: it starts only on a names row, and corrects nothing while the bar shows
  thumbnails. With two displays it follows the bar with the most captions, the main display's on a tie: WindowManager
  may list first a display showing a single desktop, whose one caption can't be watched, and the bars move together.
  Where it can't start it notes why, once a session for each reason. It starts on the bar kept from the last session,
  before the reader answers; each new measurement of a names row moves it onto that row's captions, the stream running
  on (`BarWatching.retarget`), so desktops added or removed, or an app entering or leaving full screen, before or during
  the session, read again from the next frame. A measurement on another display than the stream's starts it again there,
  as for a kept bar on a display since gone, where the watch couldn't start. The band's grey is learned per set of
  captions, from a frame where they showed; a desktop switched to another wallpaper reads no band edge until the
  captions show again. The finder's levels are the films', run through ffmpeg; the stream's 420v luma after
  ScreenCaptureKit's scaler may differ, so the next filmed run's kept bands become its fixtures.
- R84. A hold costs where it lands: set against the model a frame before 25ms back for a row at rest, it comes once
  the model was 3pt off then, so the labels have gone on with the model about 3.5 frames more: 10pt up at 2.5pt a
  frame, and 18.9pt in swipe 7's golden (13pt before the frame was allowed), whose lift's finish jumps the model
  6-7pt a frame there; the hold comes a frame before the row first moves, and the replay waits two frames for the
  labels. Held, they never step back to the row. A close the row follows is held only if the model was over 3pt off
  it a frame before it last showed rest: with the fingers down or up, the row's first move within 3pt of anywhere the
  model was over the frame before puts the labels back on it at once, and nothing is replayed. A screen over a frame
  and a half behind a fast close is eased towards, by up to 3.5pt.
- R85. An untracked close first seen far up (3 of section 7's 6 ran unseen 100-125ms and showed at 30-35pt) is
  backdated about 95ms, so the labels jump there in one frame, and one first seen moving jumps 10-15pt from the hold.
  The replay's spring and its release are fitted to six closes; one that runs on another curve is left to it, since
  the replay stands. With the fingers down, a close WindowManager starts before the model is 8pt clear of the row is
  taken for the row following the fingers: the labels go back onto the model and the close is followed, not replayed.

Cleared, struck from the list:
- R2 (reader made by the source; remainder with R44) and R36 (readers take order and names from the environment), by
  A6a-A6d.
- R9 (A6b, A6d): the pid parameters carry the host's pid. `FakeSystem.dockPID` stays: it is the fake Dock's own
  process, `FakeWindowManagerAccessibility.pid` WindowManager's.
- By B1a: R1 (WindowManager shows Mission Control while it shows a Spaces Bar); R3 and R46 (27 keeps the learned
  policy, filed per host, as AX at 16 reports even widths once the pointer leaves; nothing to slim); R38 (WindowManager
  has no add button and nothing looks for one); R42's finding bullet (the WindowManager fake answers an `AXClient`,
  and the source's own finding runs, the harness noting what it found); R44 (WindowManager's source makes the
  `SpacesBarReader`); R61 (the names group, 0,0 2560x40, is on the screen holding its foot, pinned by
  `SpacesBarReaderTests`); R66 (captions per row kind, from the group frame and the cells).
- R13 (A6d): `MissionControlLabel.travel`, `lift(travel:)` and `runningSlideTravel` carry the geometry's travel;
  `plateCeiling(barHeight:)` and `BarKey.strip(barHeight:)` keep theirs, the bar's height. The trace's label line
  still says "bar" for it, as the goldens have it.
- R6, R7: stale; the open and the tick's replays answer through `BarMotion`.
- R20: fixed; slides carry `turnsBack`, false from clicks.
- R11, R45 (with R36): the reader is host-agnostic and takes the environment's geometry, Accessibility and bar finding
  from its `BarSource` (A6e).
- R39: merged into R15. R23 into R10. R34 into R26. R47 into R8. R59 into R25. R3's tail into R57.
- By B2: R29 (a replayed close turned back with no reverse replayed starts no close until the reader has the bar in,
  waiting hidden for it up to `appearGrace`); R64 (the swipe answered, `SwipeMotion`).
- By B1b: R5 (the resting draw deleted); R67 (the open hidden from 1508's own time, which comes within 5ms of AX's
  first bar; the poll's start, without it, carries its jitter in the span's end).
- R62: `BarSource.dock(through:)` and `windowManager(tunedBy:through:reportingUnmeasured:)` hold the client they are
  handed, which reaches the poll and the reader; tests pass fakes through them. `SpacesBarHost.source(tunedBy:)`,
  live's alone, lost the client no caller passed (A6e).
