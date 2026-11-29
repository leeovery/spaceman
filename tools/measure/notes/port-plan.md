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
- B1a inert on 27, `.perFrameTracking` still off: WindowManager's normaliser (R15); its reader,
  `{ SpacesBarReader(environment: $0) }` in `makeReader` (R44); the fake WindowManager as an `AXClient`, a
  `FakeHostAccessibility`, seeded from `macos27-bar.md`'s trees (R42); the geometry answers (R10), with
  `captionCentres` per bar kind (R66), hover on the picture and the caption's delay (R19); WindowManager's add-button
  find from B0's answer (R38); `showsMissionControl` (R1); the learned policy or a reported one (R3).
- B1b what the owner sees: `.perFrameTracking` on, with every motion answered (R26), the labels drawn in the spaces'
  colours. The interim answers:
  - open: hide, anchored better than the poll if B0 allows (R67);
  - grow: hide from the reading's names-to-thumbnails switch, about 670ms. Today's grow hide starts from the pointer
    (`pointerMoved`, R56), not the reading; a phase review showed the reading's anchor uncovers no frame at 16, so
    B1b keeps it and adds: a hide site in `take()` at the names-to-thumbnails switch, its row in
    `BarMotionTests.triggers` (R25), its `MotionHiddenTests` tests, and R56's and R55's grow lines rewritten for it;
  - shift at 15: hide from the reading until a second slide-back is filmed, then replay, starting about 35ms after
    AX reports the centred layout (58ms after the pointer leaves), over 631ms, (0.358, 0.967, 0.159, 0.994);
  - add/remove: hide on a span stated as a guess;
  - every close (the names row's, closeExpanded, the thumbnails'), clicks and drags: follow;
  - the swipe as B0's film decides (R64).
  It also deletes the poll's resting draw (not the poll, which starts tracking; R5), decides the mirror (R65), and
  passes cover.py.
- B2a straight after B1b, the names-row close: replay from AX (27ms, 243ms, (0.222, 0.060, 0.270, 1.005)) once B0
  answers R28, with R28's tracker half (what 27's "bar closed" means) and R29. B2b the thumbnails' closes, measured in
  `macos27-bar.md` (at full length, labels mind the menu bar, R18). B3 grow + draw-in at 16 (cut). B4 grow at 15
  (MotionPath: separate x/y curves, 11pt first-frame jump, crossfade union), and the slide-back's replay if B1b still
  hides it. B5 opens (needs opens film).
- D1-D3 native look on 27 (per-OS caption metrics, Screen Recording, strips at 16, riding looks at 15).
- E swipes (the feature), thumbnail clicks, switching while open, add/remove, drag: each after its own film.

## Film still needed
Events on 27 (any run); full thumbnails close (taller band or menu bar hidden); 15-desktop entry map + ends;
more off-centre leaves at 15; opens x5 each (Ctrl+Up, open -a, hot corner, trackpad); E's interactions; a second
display / another width; 120fps edge crossings at 16, onto pictures from the side and from above (R19); AX's lead
over the film while magnifying at 16 (about 20ms), for a per-host reading lag; a trackpad swipe open and close (R64);
how many bars show with the displays sharing spaces (R65); 15's x correction at other desktop counts and screen
widths (R71).

## Traps for later steps
Each says the step that clears it. Merged traps go under one of their numbers, not always the lower, and name the
others: "(With R39.)".

Left by A4a.
- R1. The poll asks the host's `showsMissionControl`; WindowManager's always says no. It needs its own (B1a) before
  B1b turns `.perFrameTracking` on.
- R3. Filed per host (`BarSource.keptFolders`). Left for B1a: 27's `MagnificationPolicy`. A6b gives WindowManager the
  Dock's learned one, never asked on 27 without per-frame tracking. The review's warning: "live" detection from widths
  fails at rest at 16, where AX reports equal widths once the pointer leaves, so 27 probably keeps learning, filed per
  host as it now is. Learning under a hide is R57's.
- R4. Renamed by A6d: `noteWindowsOverBars(pid:)` → `MissionControlLabelOverlay.level(windows:over:pid:)` takes the
  host's pid. Its rule (just above the host's highest window over the bar) is still the Dock's, and its reasons, which
  the debug recording notes, still say "no Dock window over the bar" and "the Dock's layer". B1a checks which of
  WindowManager's windows hold its bar, and words the reasons for the host; no golden notes them.
- R5. `drawRestingBars` has a WindowManager-only body (centres + 53pt). B1b deletes it, and with it the mirroring
  (R65).
- R8. (With R47.) `PreferencesView` (~511, 521) says the native look "works only on macOS 26", and asks
  `TrackerEnvironment.live.allowsNativeLook` itself. Whoever changes the gate (D1, a per-feature native look) updates
  both.

Left by A4b.
- R10. (With R23.) `WindowManagerGeometry` answers only the resting captions; `BarFeatures` keep 27 off the rest,
  whose fail-safes are a last resort. Each step answers what it turns on first: B1a `showsThumbnails`, `hover`,
  `hoverPasses`, `hoverCaptionDelay` (from B0's 120fps film, R19), `retraction`, `travel`, `centred`; D1
  `plateCeiling`; E `closeButton`, `predictedCentres`, `grabOffset`, `dragGap`. With no close or open replayed the
  labels follow `retraction`, whose fail-safe is 1 (gone): B1a answers it before B1b turns tracking on.
- R12. The grow's placement in `startGrowIfDue` (the hovered place, `dx` from the entry x) is the Dock's rule in shared
  code: B3/B4 move it into a GrowPolicy. On 27 at 16 the layout doesn't depend on the entry x; at 15 it follows it.
- R14. The tests' `DockMeasures.fullMargin` copies `DockGeometry.fullStripMargin` (77.5); change both or neither.
- R15. (With R39.) WindowManager's `RowNormaliser` (`BarSource.normaliser`, identity until B1a) turns its buttons'
  Accessibility frames, centred on their origins, into rects, as `windowManagerCaptions` does for the resting draw
  today, and the add button's through `button`. The group's frame (`mc.spaces`) is already a top-left rect and is
  never moved: it reaches the normaliser only as the row's context. 15's x correction is a fact of the row, the place
  n, the count and the kind, which the group frame's height tells: film = AX − (0.25 + 0.5·n) for Desktop n, on the
  thumbnails only; the names row is within 0.2pt. The layout keeps the first and last buttons' raw AX x apart from its
  rects, and the shift check compares them with raw `position(of:)`, so a normaliser can't make a shift
  (`SpacesBarReaderTests.testANormalisersRectsNeverMakeAShiftOfTheirOwn`). Where the correction was filmed is R71's.
  The shift path then moves the normalised rects by the raw dx (`BarFollower`, `layout.offsetBy(dx:)`), so `row` must
  commute with an x translation, as the per-place rule does; one that hangs on where the row sits, as R71's uniform
  scale would, needs the shift path to offset the raw frames and re-run `row`. `row` must give a rect per frame:
  `RowNormaliser.rects` asserts it in debug, as the measure and `following` zip them with the buttons. Its closures,
  and `BarFinding`'s, ride to the reader's queue and aren't `@Sendable` on Swift 5, so nothing checks they hold no
  shared state (R53).
- R16. `BarLayout.frame` is the bar's group (`mc.spaces`), never the union of its buttons: 27's names buttons reach
  y −97, above the screen.
- R17. `BarMagnification.learn` keeps its own copy of the hover rule's pointer-over-the-bar test; B1a's
  MagnificationPolicy asks the geometry's `hover` instead.
- R18. B2b needs a menu-bar question in `BarGeometry`: 27's thumbnails close showing only their part below the menu bar.
- R19. `hoverPasses` are x-only, but 27 at 16 shows a caption only while the pointer is on the picture itself, so its
  hover may be two-dimensional (crossings onto pictures from the bar's top). B1a decides from B0's 120fps edge-crossing
  film, checked by cover.py: whether hover neighbours need two dimensions (pass edges with an axis, a 2-D
  `PointerPace`), whether 27 keeps a label across a gap, and WindowManager's `hoverCaptionDelay`: how many frames
  after the pointer's crossing its caption moves, the host's part of the lag, Spaceman's two frames of drawing being
  shared (`HoverLag.over`). It fails safe to nil, no label beside the hovered one, until then: the films so far show
  its caption at 16 change in one frame, not when. The contract may change then.

Left by A4c.
- R21. B3: `GrowMotion.captions` is required, but at 16 the names cut out and nothing rides; B3's GrowPolicy decides.
- R22. B4: per-axis keyframes are linear samples over the span, so the 11pt jump needs a keyframe or step of its own;
  `growStart`/`growIsOver` take a per-axis grow's earliest start and latest end, to check against 27's reports.
- R24. E: with no `dropSettle` a dropped label waits for the window server's "ended"; check 27 sends it.
- R25. (With R59.) A new `BarMotion` field needs a row in `testEveryReplayedMotionIsTheEnvironments`, a follow test in
  `MotionNotReplayedTests`, a hide test in `MotionHiddenTests` if the tracker hides it, and its triggers in
  `BarMotionTests.triggers`, which fails until it has them. `triggers` copies by hand where the tracker starts each
  replay and hide: a new trigger, or a hide at a new site, needs its row there and a `MotionHiddenTests` test. The add
  and remove hides time their span from the window server's "began" where it came (R56), even when the reading shows
  them later; a hidden add or remove from a click (`startReflow`) is noted "(hidden)" at the click but hides only from
  the reading that shows it. The gate models triggers, not geometry: WindowManager's fail-safe answers
  (`showsThumbnails` false, `retraction` 1) would silently skew the grow's and the closes' triggers, and with them
  their replays and hides, while the gate passes, until B1a answers them (R10).
- R26. (With R34.) The gate (`BarMotionTests.faults`): every motion happens on screen once `.perFrameTracking` is on,
  as the user causes it, whatever else is; other features only decide which triggers the tracker sees. Each motion
  needs an answer; a `.replay` or `.hide` needs a trigger the tracker sees (`triggers`, `sees`); a `.follow` or
  `.hide` always gives a why that isn't blank; a hide's span is more than 0. Splitting a feature can't keep a motion
  off: it only decides what can be replayed or hidden. `testEveryHostAnswersEveryMotionAsTheGateHasIt` is the guard;
  `testWindowManagerTrackingPerFrameWithItsMotionsAsTheyAreIsCaught` and
  `testWindowManagerFollowsOnlyItsClosesUntilEachMotionIsFilmed` are snapshots of today's answers, which B1b rewrites
  with the Sequence's interim answers. Following is wrong wherever 27's AX leads. The evidence, from
  `macos27-bar.md`, spans for cover.py to settle:
  - open: hide from tracking's start (R67). In one `open -a` warm-up the names row showed in part 62ms after AX first
    reported the bar and was at rest by 129ms. Unfilmed from the keyboard (B5).
  - grow: at 15 the captions ride until 650-700ms after the pointer (B4 replays it); at 16 the names cut out 35-68ms
    after the pointer, and the band settles about 525ms after (53+472). AX switches 27-41ms after the pointer.
  - shift: 15's slide-back, hidden from the reading that shows it. AX reports the centred layout 23ms after the
    pointer leaves; the film settles by about 690ms after (58+631), so about 670ms after AX. One slide filmed.
  - add, remove: start from the reader alone under per-frame tracking, and the user can add or remove a desktop at 15
    without swipes (the add button, a thumbnail's close button). Unfilmed on 27 (E), so B1b's span is a stated guess.
  - reverse: only a replayed close starts it, so while B1b follows the closes the gate refuses a replay or a hide of
    it: B1b follows it, with why (no replayed close is ever turned back), until B2a replays a close.
  - clickClose, choose: follow, as the closes, with why: AX reports the bar closed 60-76ms after the click goes down,
    and the first moved frame comes 101-127ms after.
  - zoom, makeRoom, dropSettle: with `.swipes` off nothing sees a click or a drag, so only a follow passes. A followed
    zoom leaves the labels over the zooming desktop until the reader reports the close; E hides them at the click,
    or B1b turns clicks on first (a feature of their own) and builds the click's hide. The zoom fix's own trap is R69.
  Not among the 13 motions: the swipe (R64); the hovered label at 16 follows AX, which leads the film by about 20ms
  while magnifying, a reading lag for the reader rather than a motion to answer; and 16's draw-in after the pointer
  leaves, the ends drawing in 28pt, where nothing is labelled.
- R27. B5: `timedPlacement`'s "not Mission Control" assumes the Dock answers an open only once the bar is in;
  WindowManager answers at once and has the bar ~56ms later, so a first no-bar reading ends tracking. B1b also sizes
  the open's hide to outlast the reader's first bar: a hide ended while the tracker still waits for the bar (the
  `.hidden` wait) orders the windows out, and the labels then arrive about 3 frames late.
- R28. What AX shows of 27's bar closed: whether `mc.spaces` leaves the tree, or stays with its frame moved, and when.
  B0 probes it; B1b follows every close; B2a replays the names-row close from AX only once it is known, and decides
  what 27's "bar closed" means for the tracker, `reported >= 0.9` being the Dock's "fully up at once".
- R29. B2a: a nil reverse with a replayed close re-arms the close, `restingPlacement` restarting it while the bar
  returns; suppress it until the reader reports the bar in.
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
- R38. The add button's find is the host's `BarFinding.addButton` (A6e), WindowManager's taken to be the Dock's (the
  bar's child identified `mc.spaces.add`). B0 checks 27's add button (its identifier, and whether it is the bar's
  child); B1a writes WindowManager's find from that answer.
- R40. The fake reader (`FakeSpacesBarReader`) times a read by a copy of the follower making its calls as the read is
  asked for, then makes the read again as it lands. That holds only while three things do: a call that times out
  fails, a hang is fixed when the read is asked for, and once one call answers no later call can time out. Then the
  calls a read makes until the host answers, and how long they take, hang on what the follower measured, not on what
  the host shows. `land` guards it, asserting on every golden read that the read's calls are the copy's
  (`XCTAssertEqual(ran.calls, flight.calls)`). B1a's WindowManager fake, a `FakeHostAccessibility` timed by
  `HostCalls`, must keep all three, or time its reads another way.
- R41. Fake element identity: `FakeDockAccessibility` keeps each bar's, list's, add button's and thumbnail's element
  for its whole life, across a grow, a close turned back and a close and reopen, while `FakeWindowManager` makes new
  ones each time it shows bars. Nobody has checked what the Dock does. A new session measures afresh, but within one,
  if the Dock makes new elements, the live reader measures where the fake follows (the shift check and the thumbnail
  follow find their elements gone), and the goldens hide it. Check it on 26 before a golden leans on such a follow;
  WindowManager's is R70's.
- R42. What the goldens still bypass:
  - `FakeSpacesBarReader` hand-copies `ReadingQueue`: one read in flight, a forced measure captured at the request,
    and a read of an earlier session dropped.
  - `FakeWindowManager.spacesBars` and `list` hand-copy WindowManager's bar finding and list, standing in for the
    source's `BarFinding`, so B1a's WindowManager fake answers an `AXClient`, as `FakeDockAccessibility` does, and the
    real finding runs.
  - The fake reader's request-time copy calls `spaceOrder` and `storedNames` a second time per read, and runs the
    source's `finding` closures it measures with (`bars`, `list`, `addButton`) twice per read too, a test's overrides
    among them, which would distort any environment or finding closure that counts its calls.
- R43. `spaceOrder`, `storedNames` and `now` are now called off the main thread, on the reader's queue. Live they are
  safe (`SpaceOrder` asks the window server, `SpaceNameStore` serialises on its own queue, the uptime is any
  thread's), but `FakeSystem`'s read its plain vars, safe only while the fake reads on main. Any test that runs a
  real `ReadingQueue`, and `SpacesBarReader` on 27, must keep them thread-safe, as `SpacesBarReaderTests` does with
  `TickingClock` and fixed answers.

Left by A6b.
- R44. (With R2.) Tracking never begins without a reader (`beginTracking` guards it), so a host with
  `.perFrameTracking` on and no `makeReader` would silently never track. The convenience init asks the environment's
  `BarSource.makeReader`, nil on WindowManager; B1a gives it `SpacesBarReader`, and
  `BarSourceTests.testEveryHostThatTracksPerFrameHasAReader` fails first should B1b turn tracking on without one.
- R46. `MagnificationPolicy` asks for `kept`, `adopt` and `learn` in `BarMagnification.Learned`, the learned policy's
  shape. A policy reported live (R3) would answer them emptily; if B1a picks one, slim the protocol rather than fake
  the learning.
- R48. The fakes' `grantedStyle` and `lacksScreenRecording` are independent: the goldens draw the native look while
  asking for Screen Recording, which live can't both be. A test that infers one from the other, or a fake that makes
  them agree, changes the goldens.
- R49. What 26 kept stays in its folders on a Mac upgraded to 27, unread and never cleared. Harmless while 27 keeps
  nothing; clear them if the caches folder's size ever matters.
- R50. `MissionControlLabels.Kept.feature` still decides what is read back by features (`.nativeLook` for strips and
  looks, `.perFrameTracking` for magnification), apart from the environment's native-look gate. If D1 splits the
  native look into captures and strips, `.strips` moves to the feature that carries strips.
- R51. WindowManager's reader cadence is the Dock's half second (`BarSource.windowManager`'s `measureInterval`),
  unmeasured on 27: B1a sets it from how fast WindowManager answers a full measure (R68).
- R52. The reader follows the policy copied at each request (`let policy = magnification`), which holds only while
  every `MagnificationPolicy` is a value type; on Swift 5 the `follows` closure isn't `@Sendable`, so nothing checks
  it. B1a's policy, if a class or one holding shared state, must hand the reader a snapshot of its own.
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
  Hiding the grow at 16 from the pointer shows "Desktop N" for the 35-68ms until the names cut; at 15 the captions
  hold for 41-55ms. If cover.py prefers labels over still captions for those frames, `Disposition.hide` needs a delay
  as well as a span. B1b's grow hide from the reading's switch, 27-41ms after the pointer, narrows that window; B1b
  rewrites this for it.
- R56. Where each hide's span is measured from, which B1b's spans must be fitted against: the open from tracking's
  start (`trackingStarted`, the poll's or the event's `now`, not the window server's event time; R67); the grow from
  the frame's `now` the pointer is first seen in the names (`pointerMoved`; B1b adds 27's from the reading's switch,
  in `take()`); the shift, and an add or remove without the window server,
  from when the reader noticed the change (halfway between its last two readings); an add or remove with it from
  its "began"; the reverse from the window server's event or when the reader noticed the bar coming back in.
- R57. (With R3's tail.) A hide draws its screens empty, their windows kept in: `render`'s `held` screens, never
  `hide()`'s `orderOut`, as a window ordered back in reaches the screen about 3 frames late. The overlay shows a held
  screen's window empty, orders it back in if it is out (a hide starting after the `.hidden` wait ordered the windows
  out), and raises it with the labelled ones, so Mission Control reordering its windows can't bury it. A frame waiting
  on the reader under a hide renders held too. While hidden the tracker still places the bar where the reader has it
  (`retraction`), undrawn, so a close, a grow or a remeasure starts as it would, and a hidden frame counts as motion,
  so no capture or strip is taken. Magnification is still learned under a hide: AX's readings then are end states,
  not transients, and pausing it would cost 27's first session at 16, whose unlearned bar labels all 16 thumbnails
  once a hide ends. The real overlay's raise and order-in of held windows are reviewed, not tested: the fakes record
  `held`, not windows.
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
- R61. Which screen a bar is on is `BarFollower.screen(holding:among:)`, the one holding the middle of the bar's bottom
  edge, for every host's reader. A6d deleted `DockGeometry.retraction(bar:screens:)`, a copy of the rule only its tests
  asked. B1a checks the rule against WindowManager's group frame (`mc.spaces`, R16), whose names reach above the
  screen.
- R63. Shared code's docs still name the Dock where the claim is the Dock's, measured on 26: its timings (the opening
  swipe's 140-300ms, the drop's reorder, `captureSettle`'s 0.27s), its Accessibility silent until the bar lands (R27),
  its "fully up at once" (R28), Ctrl+Up dropping Mission Control from its tree, the native look's caption metrics, the
  spaces' order from its preferences, its dock-control swipe events, and the debug probes of its buttons. So do its
  reports that trail the bar: the grow and a click's close reported only well into them, which 27's film contradicts
  (its AX leads both), and, unfilmed on 27, the swipe's reports, the reverse, desktops added and removed, a drag's
  room made, the shift and the pill. Each step that films WindowManager's counterpart rewrites the claim for the host
  or moves it into the host's own types.

Found by the phase reviews, left by A6e.
- R64. The trackpad swipe is outside the 13 motions: with `.swipes` off nothing sees it, so under per-frame tracking
  the labels follow the reader through an open or close the fingers drive, and it is the default way to open Mission
  Control on a MacBook. B0 films a swipe open and close as the owner swipes; B1b answers it from that film.
- R65. Shared-spaces mirroring lives only in the resting path B1b deletes: `displaysShareSpaces`, `drawRestingBars`'
  `mirror` (`+Tracking` ~126) and `windowManagerCaptions`' copies onto the other screens (`+Captions` ~33-44), pinned
  by `WindowManagerTraceTests.testTwoScreensSharingSpacesShowTheOneBarsLabelsOnBoth`. B0 counts the bars
  WindowManager shows with the displays sharing spaces; B1b decides whether the tracker mirrors one bar or reads
  each, and replaces the golden with the tracker's.
- R66. `WindowManagerGeometry.captionCentres` (53pt below each button's centre) is right for the names row only: about
  10pt low for 15's thumbnails (baseline = AX cell bottom − 6.94), and 16's hovered caption follows the picture's
  width (baseline = 0.267 × width + 91.65). B1a answers it per bar kind, from the group frame as the normaliser does.
- R67. The open's hide is anchored at the poll's `trackingStarted`, up to about 60ms after AX first reports the bar
  (the poll's 50ms timer, which may fire up to 20% of it late), so its span carries the poll's jitter. B1b anchors it
  on the window server's event or AX if B0 shows either is earlier and steady, else widens the span by that window.
- R68. WindowManager's per-read latency is unmeasured against the tick's 4ms `readingWait`: a slower full measure
  draws labels a frame behind the reading, or stalls the frame up to the wait. B0 times a full measure and a follow;
  B1a sets the cadence (R51) and, if needed, the wait per host.
- R69. The zoom fix (`keptToThisDesktop`: the labels kept to the desktop Mission Control opened on once the bar is in,
  `showOnEveryDesktop(false)`) will run on 27 from B1b, unfilmed there. B0's film of a thumbnail chosen on 27 checks
  the labels don't ride the zoom onto every desktop's windows, or sit over another desktop's.
- R70. Whether WindowManager keeps element identity within a session: `FakeWindowManager` makes new elements each
  time it shows bars, and the follower's shift check and thumbnail follow find elements gone if WindowManager does the
  same mid-session, measuring every read. B0 checks it (an element compared across reads, `CFEqual`); B1a's fake does
  as WindowManager does. The Dock's is R41's.
- R71. 15's x correction (R15) was filmed at 2560pt wide with 15 desktops only. A uniform-scale fit, film ≈
  0.99683·AX − 0.09 (rms 0.14pt, worst 0.33), fits the 15 measured centres as well as the per-place rule (rms 0.18,
  worst 0.50); its inputs and fit are in `macos27-bar.md`. So it may be a scale across the screen rather than a step
  a desktop: B0 films other counts and widths before B1a's normaliser leans on either. A scale hangs on where the row
  sits, so it doesn't commute with an x translation: B1a's shift path would then offset the raw frames and re-run
  `row`, not move the rects by the raw dx (R15).

Cleared, struck from the list:
- R2 (reader made by the source; remainder with R44) and R36 (readers take order and names from the environment), by
  A6a-A6d.
- R9 (A6b, A6d): the pid parameters carry the host's pid. `FakeSystem.dockPID` stays: it is the fake Dock's own
  process, `FakeWindowManager.pid` WindowManager's.
- R13 (A6d): `MissionControlLabel.travel`, `lift(travel:)` and `runningSlideTravel` carry the geometry's travel;
  `plateCeiling(barHeight:)` and `BarKey.strip(barHeight:)` keep theirs, the bar's height. The trace's label line
  still says "bar" for it, as the goldens have it.
- R6, R7: stale; the open and the tick's replays answer through `BarMotion`.
- R20: fixed; slides carry `turnsBack`, false from clicks.
- R11, R45 (with R36): the reader is host-agnostic and takes the environment's geometry, Accessibility and bar finding
  from its `BarSource` (A6e).
- R39: merged into R15. R23 into R10. R34 into R26. R47 into R8. R59 into R25. R3's tail into R57.
- R62: `BarSource.dock(through:)` and `windowManager(tunedBy:through:reportingUnmeasured:)` hold the client they are
  handed, which reaches the poll and the reader; tests pass fakes through them. `SpacesBarHost.source(tunedBy:)`,
  live's alone, lost the client no caller passed (A6e).
