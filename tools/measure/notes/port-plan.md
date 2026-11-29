# macOS 27 port: plan (2026-11-28, awaiting Lee's approval)

One tracker and drawing pipeline shared by macOS 26 (Dock) and 27 (WindowManager), behind a per-OS `BarSource`:
host, `BarGeometry` (centres vs corners, caption placement, hover rule), `BarMotion` (timings; nil = follow the
reader's end state), `GrowPolicy`, `MagnificationPolicy` (learned on 26, reported live on 27), `BarFeatures`
(swipes, events, click motions, drags, reflow, native look, strips; 27 starts with none, each switched on once
filmed), and a `BarReader` (DockReader, WindowManagerReader) over a shared `ReadingQueue`.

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
  After B1, before B2: one Session struct reset by assignment (R37).
- B0 read-only checks (AXSelectedChildren, add button id, second display, events on 27). Before B1.
- B1 27 source at rest, per frame, spaces' colours (15: all labels with x correction; 16: hovered label from live
  AX, picture-only hover rule); delete the 50ms poll path. B2 closes, measured in `macos27-bar.md` (names-row curve;
  thumbnails close visible part, labels mind the menu bar). B3 grow + draw-in at 16 (cut). B4 grow at 15
  (MotionPath: separate x/y curves, 11pt first-frame jump, crossfade union) + slide-back. B5 opens (needs opens
  film).
- D1-D3 native look on 27 (per-OS caption metrics, Screen Recording, strips at 16, riding looks at 15).
- E swipes, thumbnail clicks, switching while open, add/remove, drag: each after its own film.

## Film still needed
Events on 27 (any run); full thumbnails close (taller band or menu bar hidden); 15-desktop entry map + ends;
more off-centre leaves at 15; opens x5 each (Ctrl+Up, open -a, hot corner, trackpad); E's interactions; a second
display / another width; 120fps edge crossings at 16, onto pictures from the side and from above (R19); AX's lead
over the film while magnifying at 16 (about 20ms), for a per-host reading lag.

## Traps for later steps
Left by A4a; each says the step that clears it.
- R1. The poll asks the host's `showsMissionControl`; WindowManager's always says no. It needs its own before B1 turns
  `.perFrameTracking` on.
- R2. Cleared by A6b. ~~The convenience init always builds a `DockReader`, and `beginTracking` hands it the host's pid
  as `dockPID`.~~ The convenience init asks the environment's `BarSource.makeReader`, nil on WindowManager, and
  `begin` takes a `ReadingQueue.Subject`. B1 gives WindowManager its reader in `BarSource.windowManager`'s
  `makeReader`.
- R3. Filing cleared by A6b. ~~The stores are keyed with no host: an upgraded Mac would load 26's data on 27.~~
  `KeptStore.live` files them in the host's `KeptFolders`: the Dock's the folders every run used, WindowManager's under
  `WindowManager/`. Left for B1: 27's `MagnificationPolicy`. A6b gives WindowManager the Dock's learned one, never asked
  on 27 without per-frame tracking. The review's warning: "live" detection from widths fails at rest at 16, where AX
  reports equal widths once the pointer leaves, so 27 probably keeps learning, filed per host as it now is. Learning
  carries on while a motion is hidden (A6c): AX's readings then are end states, not transients, and pausing it would
  cost 27's first session at 16, whose unlearned bar labels all 16 thumbnails once a hide ends.
- R4. Renamed by A6d: `noteWindowsOverBars(pid:)` → `MissionControlLabelOverlay.level(windows:over:pid:)` takes the
  host's pid. Its rule (just above the host's highest window over the bar) is still the Dock's, and its reasons, which
  the debug recording notes, still say "no Dock window over the bar" and "the Dock's layer". B1 checks which of
  WindowManager's windows hold its bar, and words the reasons for the host; no golden notes them.
- R5. `drawRestingBars` has a WindowManager-only body (centres + 53pt). B1 deletes it.
- R6. `missionControlBegan` starts `DockMotion.open` slides once tracking is on; 27's open is unfilmed (B5).
- R7. The tick's grow, shift, reflow and zoom replays run on `DockMotion` with no feature check; A4c's `BarMotion`
  lands first.
- R8. `PreferencesView` (~511, 521) says the native look "works only on macOS 26"; update it at D1.
- R9. Cleared by A6b and A6d. ~~The `dockPID` parameters now carry the host's pid; rename them with the `BarReader`
  seam.~~ A6b took `begin`'s, A6d `noteWindowsOverBars(pid:)` and `level(windows:over:pid:)`. `FakeSystem.dockPID`
  stays: it is the fake Dock's own process, `FakeWindowManager.pid` WindowManager's.

Left by A4b.
- R10. `WindowManagerGeometry` answers only the resting captions; `BarFeatures` keep 27 off the rest, whose fail-safes
  are a last resort. Each step answers what it turns on first: B1 `showsThumbnails`, `hover`, `hoverPasses`,
  `retraction`, `travel`, `centred`; D1 `plateCeiling`; E `closeButton`, `predictedCentres`, `grabOffset`, `dragGap`.
- R11. Readers take the environment's geometry, as `DockReader` does through `CaptionMatcher(environment:)`; B1's
  WindowManager reader must too, never a geometry of its own.
- R12. The grow's placement in `startGrowIfDue` (the hovered place, `dx` from the entry x) is the Dock's rule in shared
  code: B3/B4 move it into a GrowPolicy. On 27 at 16 the layout doesn't depend on the entry x; at 15 it follows it.
- R13. Cleared by A6d. ~~`MissionControlLabel.barHeight` and the overlay's `lift(barHeight:)` carry the geometry's
  travel, not a height.~~ They are `MissionControlLabel.travel` and `lift(travel:)`, the overlay's running slide's
  `runningSlideTravel`. `plateCeiling(barHeight:)` and `BarKey.strip(barHeight:)` keep theirs: they are the bar's
  height. The trace's label line still says "bar" for it, as the goldens have it.
- R14. The tests' `DockMeasures.fullMargin` copies `DockGeometry.fullStripMargin` (77.5); change both or neither.
- R15. B1's reader turns WindowManager's buttons' Accessibility frames, centred on their origins, into rects (today
  `windowManagerCaptions` does); the group's frame (`mc.spaces`) is already a top-left rect, and centring it would
  shift the bar. It applies 15's x correction to the thumbnails only: film = AX − (0.25 + 0.5·n) for Desktop n; the
  names row is within 0.2pt.
- R16. `BarLayout.frame` is the bar's group (`mc.spaces`), never the union of its buttons: 27's names buttons reach
  y −97, above the screen.
- R17. `BarMagnification.learn` keeps its own copy of the hover rule's pointer-over-the-bar test; B1's
  MagnificationPolicy asks the geometry's `hover` instead.
- R18. B2 needs a menu-bar question in `BarGeometry`: 27's thumbnails close showing only their part below the menu bar.
- R19. `hoverPasses` are x-only, but 27 at 16 shows a caption only while the pointer is on the picture itself, so its
  hover may be two-dimensional (crossings onto pictures from the bar's top). B1 decides from a 120fps edge-crossing
  film, checked by cover.py: whether hover neighbours need two dimensions (pass edges with an axis, a 2-D
  `PointerPace`), whether 27 keeps a label across a gap, and `keptFrames` per host. The contract may change then.

Left by A4c.
- R20. Fixed: a click's close was told by its timing's value; slides now carry `turnsBack`, false from clicks.
- R21. B3: `GrowMotion.captions` is required, but at 16 the names cut out and nothing rides; B3's GrowPolicy decides.
- R22. B4: per-axis keyframes are linear samples over the span, so the 11pt jump needs a keyframe or step of its own;
  `growStart`/`growIsOver` take a per-axis grow's earliest start and latest end, to check against 27's reports.
- R23. B1/B2/B5: with no close or open replayed the labels follow the geometry's `retraction`, whose WindowManager
  fail-safe is 1 (gone): B1 answers it before tracking turns on.
- R24. E: with no `dropSettle` a dropped label waits for the window server's "ended"; check 27 sends it.
- R25. A new `BarMotion` field needs a row in `testEveryReplayedMotionIsTheEnvironments`, a follow test in
  `MotionNotReplayedTests`, a hide test in `MotionHiddenTests` if the tracker hides it, and its triggers in
  `BarMotionTests.triggers` (A6c's name for `reach`), which fails until it has them.
- R26. Rewritten by A6c. The gate (`BarMotionTests.faults`): every motion happens on screen once `.perFrameTracking`
  is on, as the user causes it, whatever else is; other features only decide which triggers the tracker sees. Each
  motion needs an answer; a `.replay` or `.hide` needs a trigger the tracker sees (`triggers`, `sees`); a `.follow` or
  `.hide` always gives a why that isn't blank; a hide's span is more than 0. Splitting a feature can't keep a motion
  off: it only decides what can be replayed or hidden. `testEveryHostAnswersEveryMotionAsTheGateHasIt` is the guard;
  `testWindowManagerTrackingPerFrameWithItsMotionsAsTheyAreIsCaught` and
  `testWindowManagerFollowsOnlyItsClosesUntilEachMotionIsFilmed` are snapshots of today's answers, which B1 rewrites.
  WindowManager answers only its closes (followed), so B1, turning per-frame tracking on, answers the other eleven.
  Following is wrong wherever 27's AX leads. B1's candidates, from `macos27-bar.md`, spans for cover.py to settle:
  - open: hide from tracking's start. In one `open -a` warm-up the names row showed in part 62ms after AX first
    reported the bar and was at rest by 129ms; the poll takes up to its interval to start tracking after AX reports.
    Unfilmed from the keyboard (B5).
  - grow: hide from the pointer entering the names. At 15 the captions ride until 650-700ms after the pointer (B4
    replays it); at 16 the names cut out 35-68ms after the pointer, and the band settles about 525ms after (53+472).
  - shift: 15's slide-back, hidden from the reading that shows it. AX reports the centred layout 23ms after the
    pointer leaves; the film settles by about 690ms after (58+631), so about 670ms after AX.
  - add, remove: start from the reader alone under per-frame tracking, and the user can add or remove a desktop at 15
    without swipes (the add button, a thumbnail's close button). Unfilmed on 27 (E), so no span exists: B1 needs an
    interim answer, a hide on a span it states as a guess, or film first.
  - reverse: only a replayed close starts it, so while B1 follows the closes the gate refuses a replay or a hide of
    it: B1 follows it, with why (no replayed close is ever turned back), until B2 replays the closes.
  - clickClose, choose: follow, as the closes, with why: AX reports the bar closed 60-76ms after the click goes down,
    and the first moved frame comes 101-127ms after.
  - zoom, makeRoom, dropSettle: with `.swipes` off nothing sees a click or a drag, so only a follow passes; R34's zoom
    leaves the labels over the zooming desktop until the reader reports the close. B1 follows them with why, or
    turns clicks on first (a feature of their own) and builds the click's hide.
  Not among the 13 motions, and still B1's: the hovered label at 16 follows AX, which leads the film by about 20ms
  while magnifying, a reading lag for the reader rather than a motion to answer; and 16's draw-in after the pointer
  leaves, the ends drawing in 28pt, where nothing is labelled.
- R27. B5: `timedPlacement`'s "not Mission Control" assumes the Dock answers an open only once the bar is in;
  WindowManager answers at once and has the bar ~56ms later, so a first no-bar reading ends tracking. B1 also sizes
  the open's hide to outlast the reader's first bar: a hide ended while the tracker still waits for the bar (the
  `.hidden` wait) orders the windows out, and the labels then arrive about 3 frames late.
- R28. B2: `reported >= 0.9` is the Dock's "fully up at once"; decide what 27's "bar closed" means.
- R29. B2: a nil reverse with a replayed close re-arms the close, `restingPlacement` restarting it while the bar
  returns; suppress it until the reader reports the bar in.
- R30. B3/B4: `GrowMotion` is the Dock's shape. `growTiming` picks captions or thumbnails by `magnifies`, led by 0 or
  half a frame (the Dock's fit), which 27 inverts; `thumbnails` also times `growStart`, `growIsOver` and the record;
  the grow's `delay` comes after 27's 11pt jump.
- R31. B4: the overlay's uniform keyTimes can't hold a step: B4 needs keyTimes from `TimedMove` and a jump component.
- R32. B4: the caption ink's union over the crossfade is a size, for GrowPolicy.
- R33. D1: an unreplayed motion counts as resting, and `captureSettle` (0.3s) is shorter than 27's grow, so captures
  can shoot mid-ride.
- R34. E: a nil zoom leaves labels over the zooming desktop; hide them at the click.
- R35. E: `justStarted`, `startAfterNudge` and `watchAfter` were measured on the Dock and go with `makeRoom`.

Left by A5.
- R36. Cleared by A6a. ~~`DockReader`'s captions take the space order from `SpaceOrder.orderedSpaceIDs` directly, not
  the environment's `spaceOrder`.~~ `CaptionMatcher` takes the order and the names from the environment, and
  `ReadingQueue` and the readers its clock; `DockReaderTests`' source scan fails if a reader asks the system for any
  of them. B1's reader takes them from the environment too, as R11 has it take the geometry.
- R37. The split left much of `MissionControlLabels`' state internal, as its extensions set it. A pointer type and a
  per-session state struct would let it tighten later.

Left by A6a.
- R38. `BarFollower.measure` finds a bar's add button by the identifier `mc.spaces.add`, the Dock's tree in shared
  logic. B0 checks 27's add button (its identifier, and whether it is a child of the bar); B1 moves the find behind
  the host's bar finding if it differs.
- R39. `BarFollower` has no place yet for R15's conversion of WindowManager's centred frames into rects, nor for 15's
  per-place x correction. B1 adds both at the `AXClient` boundary (S3 of the phase review), a client over `AX` that
  normalises every read: the measure's buttons, and also the shift check's raw `position(of:)` and the thumbnail
  follow's `frames(of:)`, which a fix in the measure alone would miss.
- R40. The fake Dock times a read by a copy of the follower making its calls as the read is asked for, then makes
  the read again as it lands. That holds only while three things do: a call that times out fails, a hang is fixed
  when the read is asked for, and once one call answers no later call can time out. Then the calls a read makes
  until the Dock answers, and how long they take, hang on what the follower measured, not on what the Dock shows.
  `FakeDockReader.land` guards it, asserting on every golden read that the read's calls are the copy's
  (`XCTAssertEqual(ran.calls, flight.calls)`). A B1 WindowManager fake that reuses `DockCalls` must keep all three,
  or time its reads another way.
- R41. Fake element identity: `FakeDockAccessibility` keeps each bar's, list's, add button's and thumbnail's element
  for its whole life, across a grow, a close turned back and a close and reopen, while `FakeWindowManager` makes new
  ones each time it shows bars. Nobody has checked what the Dock does. A new session measures afresh, but within one,
  if the Dock makes new elements, the live reader measures where the fake follows (the shift check and the thumbnail
  follow find their elements gone), and the goldens hide it. Check it on 26 before a golden leans on such a follow.
- R42. What the goldens still bypass:
  - `FakeDockReader` hand-copies `ReadingQueue`: one read in flight, a forced measure captured at the request, and a
    read of an earlier session dropped.
  - `FakeWindowManager.spacesBars` and `buttons` hand-copy WindowManager's bar finding and `AXClient.list`/`buttons`,
    so B1's WindowManager fake answers an `AXClient`, as `FakeDockAccessibility` does, and the real finding runs.
  - The fake Dock's request-time copy calls `spaceOrder` and `storedNames` a second time per read, which would
    distort any environment closure that counts its calls.
- R43. `spaceOrder`, `storedNames` and `now` are now called off the main thread, on the reader's queue. Live they are
  safe (`SpaceOrder` asks the window server, `SpaceNameStore` serialises on its own queue, the uptime is any
  thread's), but `FakeSystem`'s read its plain vars, safe only while the fake reads on main. Any test that runs a
  real `ReadingQueue`, and B1's reader, must keep them thread-safe, as `DockReaderTests` does with `TickingClock` and
  fixed answers.

Left by A6b.
- R44. Tracking never begins without a reader (`beginTracking` guards it), so a host with `.perFrameTracking` on and no
  `makeReader` would silently never track. `BarSourceTests.testEveryHostThatTracksPerFrameHasAReader` fails first:
  B1 adds WindowManager's reader in the same step that turns tracking on.
- R45. `DockReader` stays pinned to the Dock: its `BarFollower` finds bars by `SpacesBarHost.dock.bars`, not the
  environment's `source.bars`, so a test that changes `source.bars` moves the poll's finding but not the reader's. B1's
  reader takes the environment's finding (as R11 has it take the geometry), or R38's add-button find moves with it.
- R46. `MagnificationPolicy` asks for `kept`, `adopt` and `learn` in `BarMagnification.Learned`, the learned policy's
  shape. A policy reported live (R3) would answer them emptily; if B1 picks one, slim the protocol rather than fake
  the learning.
- R47. Preferences' "native look works only on macOS 26" note asks `TrackerEnvironment.live.allowsNativeLook` itself;
  whoever changes the gate (D1, a per-feature native look) checks it, and R8's wording, with it.
- R48. The fakes' `grantedStyle` and `lacksScreenRecording` are independent: the goldens draw the native look while
  asking for Screen Recording, which live can't both be. A test that infers one from the other, or a fake that makes
  them agree, changes the goldens.
- R49. What 26 kept stays in its folders on a Mac upgraded to 27, unread and never cleared. Harmless while 27 keeps
  nothing; clear them if the caches folder's size ever matters.
- R50. `MissionControlLabels.Kept.feature` still decides what is read back by features (`.nativeLook` for strips and
  looks, `.perFrameTracking` for magnification), apart from the environment's native-look gate. If D1 splits the
  native look into captures and strips, `.strips` moves to the feature that carries strips.
- R51. WindowManager's reader cadence is the Dock's half second (`BarSource.windowManager`'s `measureInterval`),
  unmeasured on 27: B1 sets it from how fast WindowManager answers a full measure.
- R52. The reader follows the policy copied at each request (`let policy = magnification`), which holds only while
  every `MagnificationPolicy` is a value type; on Swift 5 the `follows` closure isn't `@Sendable`, so nothing checks
  it. B1's policy, if a class or one holding shared state, must hand the reader a snapshot of its own.
- R53. `BarSource.makeReader`, `makeMagnification` and `measureInterval` are read only as the tracker and its reader
  are made: changed after, they do nothing. A test that wants another reader, policy or cadence sets it first.
- R54. On 27 the environment's gate short-circuits: `labelStyle()` and `needsScreenRecording()` never call
  `CGPreflightScreenCaptureAccess`, nor does the launch's permission check, where before A6b each preflighted. Harmless
  now; D1 checks nothing it adds relies on the preflight having run. Preferences still preflights, as its argument.

Left by A6c.
- R55. A hide starts at its trigger and has no delay: it uncovers the native captions from then until they move.
  Hiding the grow at 16 from the pointer shows "Desktop N" for the 35-68ms until the names cut; at 15 the captions
  hold for 41-55ms. If cover.py prefers labels over still captions for those frames, `Disposition.hide` needs a delay
  as well as a span.
- R56. Where each hide's span is measured from, which B1's spans must be fitted against: the open from tracking's
  start (`trackingStarted`, the poll's or the event's `now`, not the window server's event time); the grow from the
  frame's `now` the pointer is first seen in the names; the shift, and an add or remove without the window server,
  from when the reader noticed the change (halfway between its last two readings); an add or remove with it from
  its "began"; the reverse from the window server's event or when the reader noticed the bar coming back in.
- R57. A hide draws its screens empty, their windows kept in: `render`'s `held` screens, never `hide()`'s
  `orderOut`, as a window ordered back in reaches the screen about 3 frames late. The overlay shows a held screen's
  window empty, orders it back in if it is out (a hide starting after the `.hidden` wait ordered the windows out), and
  raises it with the labelled ones, so Mission Control reordering its windows can't bury it. A frame waiting on the
  reader under a hide renders held too. While hidden the tracker still places the bar where the reader has it
  (`retraction`), undrawn, so a close, a grow or a remeasure starts as it would; magnification is still learned (R3),
  and a hidden frame counts as motion, so no capture or strip is taken. The real overlay's raise and order-in of held
  windows are reviewed, not tested: the fakes record `held`, not windows.
- R58. A hide ends once past its span and once a reading taken after its trigger is in hand: a stalled reader keeps
  the labels empty. Hides on the same screen merge: the later trigger and the later end. The open's and the
  reverse's cover every screen (`on: nil`, passed explicitly); the grow's, the shift's and a desktop added or removed
  cover only their bar's. A replayed motion starting under a hide is replayed as it would be, but holds the hides of
  the screens it moves until it ends, so labels never drawn there never move from there. That happens in one place,
  the `didSet` of `slide` and of `zoom`: a slide (the open, the closes, the click close, the choice, the reverse)
  moves every bar and holds every hide; the zoom holds its screen's and every screen's. B4's grow and shift replays,
  once they start under hides, go through the same site (a `didSet` on `grow` and `shift`, holding their screen's). A
  followed close leaves the labels hidden as the bar goes. A swipe the host has taken, whether while the fingers are
  down or as they lift, ends the hides of every screen, its motion being up and down; a bar's sideways hides stay. One
  it hasn't taken ends none. Tracking's end clears them.
- R59. `BarMotionTests.triggers` copies by hand where the tracker starts each replay and hide. A new trigger, or a
  hide at a new site, needs its row there and a `MotionHiddenTests` test. The add and remove hides time their span
  from the window server's "began" where it came, as R56 has it, even when the reading shows them later. A hidden add
  or remove from a click (`startReflow`) is noted "(hidden)" at the click but hides only from the reading that shows
  it. The gate models triggers, not geometry: WindowManager's fail-safe answers (`showsThumbnails` false,
  `retraction` 1) would silently skew the grow's and the closes' triggers, and with them their replays and hides,
  while the gate passes, until B1 answers them (R10, R23).
- R60. One answer per motion can't hold 27's grow and shift: replayed at 15, where the captions ride, and cut at 16,
  where the names cut out and nothing rides. B3/B4 make the answer depend on the bar kind (a disposition per kind,
  or asked of the bar), and the gate checks each kind.

Left by A6d.
- R61. Which screen a bar is on is `BarFollower.screen(holding:among:)`, the one holding the middle of the bar's bottom
  edge, for every host's reader. A6d deleted `DockGeometry.retraction(bar:screens:)`, a copy of the rule only its tests
  asked. B1 checks the rule against WindowManager's group frame (`mc.spaces`, R16), whose names reach above the screen.
- R62. `BarSource.dock(through:)`, `windowManager(tunedBy:through:reportingUnmeasured:)` and
  `SpacesBarHost.source(tunedBy:through:)` take an `AXClient` that no caller passes but the default: kept for B1's
  WindowManager fake answering an `AXClient` (R42).
- R63. Shared code's docs still name the Dock where the claim is the Dock's, measured on 26: its timings (the opening
  swipe's 140-300ms, the drop's reorder, `captureSettle`'s 0.27s), its Accessibility silent until the bar lands (R27),
  its "fully up at once" (R28), Ctrl+Up dropping Mission Control from its tree, the native look's caption metrics, the
  spaces' order from its preferences, its dock-control swipe events, and the debug probes of its buttons. So do its
  reports that trail the bar: the grow and a click's close reported only well into them, which 27's film contradicts
  (its AX leads both), and, unfilmed on 27, the swipe's reports, the reverse, desktops added and removed, a drag's
  room made, the shift and the pill. Each step that films WindowManager's counterpart rewrites the claim for the host
  or moves it into the host's own types.
