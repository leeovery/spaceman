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
- B0 read-only checks (AXSelectedChildren, add button id, second display, events on 27).
- B1 27 source at rest, per frame, spaces' colours (15: all labels with x correction; 16: hovered label from live
  AX, picture-only hover rule); delete the 50ms poll path. B2 closes (names-row curve; thumbnails close visible
  part, labels mind the menu bar). B3 grow + draw-in at 16 (cut). B4 grow at 15 (MotionPath: separate x/y curves,
  11pt first-frame jump, crossfade union) + slide-back. B5 opens (needs opens film).
- D1-D3 native look on 27 (per-OS caption metrics, Screen Recording, strips at 16, riding looks at 15).
- E swipes, thumbnail clicks, switching while open, add/remove, drag: each after its own film.

## Film still needed
Events on 27 (any run); full thumbnails close (taller band or menu bar hidden); 15-desktop entry map + ends;
more off-centre leaves at 15; opens x5 each (Ctrl+Up, open -a, hot corner, trackpad); E's interactions; a second
display / another width.
