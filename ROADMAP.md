# Mimesis roadmap

Compare two videos of a movement (sport, dance, music, rehab, craft…) side by side or overlaid, on macOS, iPadOS and iOS.
Kinovea's analysis tools plus Dartfish's SimulCam, made natively for Apple devices.

Each step starts as ⬜. When it's done, it becomes ✅ with the date: `- ✅ Step (2026-11-06)`.

---

## Phase 0 — Setup and the riskiest test first

- ✅ Git: `git init`, first commit, push to `github.com/jiapoo/mimesis` (2026-11-06)
- ✅ Project laid out like Imago: XcodeGen `project.yml`, `Mac/` and `iOS/` targets, a `Packages/MimesisKit`
      package for shared code, and `AreteMedia` pinned at a version (currently 1.8.0) (2026-11-06)
- ✅ Empty app builds and runs on Mac, iPad and iPhone (simulators; not yet on a real device) (2026-11-06)
- ✅ **Masking test:** run Apple's person mask (`VNGeneratePersonInstanceMaskRequest`) and its lift-subject
      mask (`VNGenerateForegroundInstanceMaskRequest`) over tennis clips.
      Record whether the racket survives, mid-swing too, and how long a clip takes to process.
      The answer decides how Phase 4 is built. (2026-11-06; findings below)
- ⬜ Repeat the masking test on a TV clip of Alcaraz: several people in frame (opponent, umpire, ball kids),
      a far camera, and the score and logos drawn over the picture

### Masking test findings (2026-11-06)

Run with the app's masking test screen, or from the command line:
`cd Packages/MimesisKit && swift run -c release mask-probe <video> --start 3 --seconds 2 --out <folder>`
(writes `sheet.png`: frame | person mask | lift subject).

Tested on two phone-filmed clips (1080×1920): a slice serve at 60 fps and a backhand slice at 30 fps, on an M-series Mac.

| | Person mask | Lift subject |
|---|---|---|
| Racket | Faint or missing, often only a ghost | Kept, at the top of the serve too; sometimes partly lost in a fast blur |
| Shadow | Sometimes cut out with the player | Left out |
| Edges | Soft and blurry | Sharp |
| Speed (Mac) | 22–65 ms a frame | 15–16 ms a frame |
| Missed frames | 2 of 179 | 3 of 179 |

**Decision: build Phase 4 on lift subject** (`VNGenerateForegroundInstanceMaskRequest`).
Both methods also keep text and stickers drawn over the video (titles, a red ✗), so clips with overlays
will need the "tap to choose" step, or cropping the overlay out.

## Phase 1 — The comparison core (the Kinovea part)

- ✅ Design: dark studio canvas, the icon's crimson as the one accent, clip A and clip B as rounded cards
      with controls floating over the video, and one transport panel at the bottom using Arete's two
      timelines (progress bar + frame ruler, AreteMedia's `FrameRulerTimeline`) (2026-11-06)
- ✅ Redesign for iPhone (2026-11-06): a welcome screen until a clip is open (Clip A / Clip B with Photos and
      Files, Film at the court, Open from your library) with no timelines; the top bar shows the mark alone when
      narrow; each clip's badge, buttons and tools shorten to fit (sound moved into the clip's ⋯); every sheet
      fits the phone and shares the dark canvas; the masking test only in Debug builds
- ✅ Open videos sent from other apps (Arete, Imago, Files, Photos…): Share › Mimesis on iPhone and iPad,
      Open With or the Dock icon on the Mac; an empty side takes it, otherwise Mimesis asks A or B; two sent
      together fill both; on iPhone/iPad a copy is kept so the library can open it again (2026-11-06; Open With
      checked on the Mac into an empty B; the A-or-B question and the iPhone Share sheet not yet tried)
- ✅ "Compare in Mimesis" in Arete's and Imago's Mac menus (a video's menu and the selection bar in Arete, the
      browser's menu in Imago): one or two videos open in Mimesis, two as A and B straight away (2026-11-06;
      the handoff checked on the Mac with two videos; the menu items themselves not clicked)
- ⬜ The same on iPhone and iPad: needs a shared App Group for the files (after the developer agreement)
- ⬜ Open two clips as A and B: file picker (built), drag and drop (built), Photos (built);
      only tested by opening clips at launch so far
- ✅ Show only one clip, or both (A | B, A, B); side by side in landscape, one above the other in portrait (2026-11-06)
- ✅ **Independent** playback: the transport plays, scrubs and frame-steps the selected clip (2026-11-06)
- ✅ **Linked** playback: one play button and one ruler; a frame step or a drag moves both (2026-11-06)
- ✅ Trim each clip: In / Out at the playhead, shown on the ruler (2026-11-06)
- ✅ A sync point in each clip (e.g. the moment of contact); linking lines up the two sync points (2026-11-06)
- ✅ A speed for each clip (e.g. 0.5× and 1.0×) that still plays in step when linked (2026-11-06)
- ✅ Mirror each clip on its own (from AreteMedia) (2026-11-06)
- ✅ Zoom each clip on its own: pinch, then drag to pan; double-tap or the fit button to reset (2026-11-06)
- ✅ Swipe sideways on a video to move frame by frame (both clips while linked) (2026-11-06)
- ⬜ Keys on Mac: Movist's keys for the selected clip, Space / , . / ← → for both when linked, [ ] S L Tab,
      ⌘S save, ⇧⌘O saved comparisons (built, not yet tested)
- ✅ Save a comparison by name (both clips, trims, sync points, speeds, mirroring) and reopen it from
      Saved comparisons; the last comparison comes back by itself at the next launch (2026-11-06)

## Phase 2 — Drawing and measuring

- ✅ Drawing mode (the pencil on each clip): lines, arrows and circles in four colours; drag a point to move it;
      undo and clear. Drawings follow zoom, pan and mirroring (2026-11-06; line tested, arrow and circle built)
- ✅ Angle tool (shoulder, elbow, knee, racket face): drag from the vertex along one arm, then move either arm;
      shows the angle in degrees (2026-11-06)
- ✅ Drawings stay on their frame, or on every frame ("This frame" / "Every frame") (2026-11-06; "This frame" tested)
- ✅ Drawings are saved with the comparison (2026-11-06)
- ✅ Marks over the ruler where a clip has drawings (dots) and sync points (diamonds); tap one to jump there (2026-11-06)
- ⬜ Apple Pencil on iPad (drawing uses ordinary touch, so it should work; needs a real iPad to check)

## Phase 3 — Multi-point time matching (what sets Mimesis apart)

- ✅ Several sync points in each clip (racket drop, contact, finish…): "Add sync" adds one at the playhead,
      tapping it on a sync point removes it (S on Mac); they pair up in order with the other clip's (2026-11-06)
- ✅ Each section between paired sync points plays at its own speed, so every phase lines up: clip B follows
      a warp through the paired points while A plays normally; B's speed changes as it enters each section,
      and it's put back on the matching frame whenever it drifts or the clips pause (2026-11-06; unit-tested,
      and checked on the iPad: A 1 s vs B 0.25 s between sync points → B at 0.25×, on the right frame)
- ✅ Show which phase the playhead is in and B's speed there ("phase 1 of 2 · B at 0.82×") (2026-11-06)
- ✅ Adjust a sync point by dragging its diamond over the ruler (frame by frame, between its neighbours) (2026-11-06)

## Phase 4 — Overlay your idol on your clip (SimulCam)

The goal: Alcaraz, cut out of a TV clip, laid over your own clip so you can see where your body differs
from his, frame by frame. The court, camera angle and distance can all differ between the two clips.
The five steps below build it.

### 4.1 Cut Alcaraz out of his video

- ✅ Cut out the player in each frame with `VNGenerateForegroundInstanceMaskRequest` (lift subject),
      which kept the racket far better in Phase 0: "Cut out B" in the overlay (2026-11-06; works on the Mac,
      and should on iPhone/iPad; Vision can't run it in Simulator, which says so)
- ✅ Tap to choose one player when others are also in frame (opponent, umpire, ball kids): "Pick player",
      then tap them; they're followed frame to frame by overlap, even when Vision renumbers who is who;
      "Everyone" undoes it (2026-11-06; unit-tested, and on a real two-player clip: after picking the left
      player, nothing of the right one is kept in any frame. The tap on the overlay itself isn't tested yet)
- ✅ Process the clip once, with a progress bar: a small mask per frame of the trim (up to 600 frames),
      then each frame the player shows is cut out live (2026-11-06; masks are kept in memory, so it's made
      again after reopening; not yet watched playing)
- ✅ Save the cutout, so it doesn't have to be made again: each one is kept in Application Support
      (masks as PNG, who-is-where maps compressed), named after the clip file, its size and date, and the
      span; "Cut out" loads it at once, ↻ always makes it fresh (2026-11-06; checked on the Mac: about
      10 s the first time, under a second after relaunching)
- ✅ A saved comparison remembers that a clip had a cutout and which player was picked, and brings both
      back on reopening (2026-11-06; save/load unit-tested, reopening not yet tried by hand)
- ✅ Soften the cutout's edge so it doesn't flicker (2026-11-06)
- ✅ Fallback if the racket gets cut off: "Box" draws a soft-edged box around the player (or the picked one),
      padded so a swing fits, instead of their outline; kept with the comparison, used in export
      (2026-11-06; unit-tested, not yet looked at in the app)

### 4.2 Mirror him

- ✅ Mirror the top clip side to side (AreteMedia's mirroring, from the overlay's own button), so a right-hander
      matches a left-hander (2026-11-06)
- ✅ Mirror only how it's shown, never the file (2026-11-06)

### 4.3 Lay him semi-transparent over your clip

- ✅ "Overlay" view: the top clip drawn over the other, with an opacity slider (10–90%) and a button to swap
      which clip is on top (2026-11-06; the whole picture for now, the cutout comes with 4.1)
- ✅ Tint the cut-out player crimson so their body is easy to tell from yours ("Tint") (2026-11-06)
- ✅ Switch between overlay and side by side with one tap (A | B, A, B, Overlay) (2026-11-06)
- ✅ Plain overlay without a cutout (the whole clip semi-transparent), useful when both clips
      were filmed at the same place (2026-11-06)

### 4.4 Drag and resize him until his feet and hips sit on yours

- ✅ Drag to move, pinch to resize, double-tap or ↺ to put back (2026-11-06)
- ✅ − / + buttons to resize (for a Mac without a trackpad, and small steps) (2026-11-06)
- ✅ Rotate the top clip if the cameras were tilted: twist with two fingers, or ±1° buttons showing the angle;
      kept with the comparison and used by export and player picking (2026-11-06; checked on the iPad, and the
      export turns the same way)
- ✅ Auto-align (the figure button): finds hips, feet and neck in both clips' frames on screen with
      `VNDetectHumanBodyPoseRequest`, then moves and resizes the top clip so its hips land on the other's and
      its hips-to-feet height matches (hips-to-neck when the feet are out of view); mirroring is taken into
      account; you nudge from there (2026-11-06; checked on the Mac: B's cutout landed on A's hips and feet.
      Vision can't run it in Simulator, which says so)
- ✅ Keep the position and size for the whole clip, saved with the comparison (2026-11-06)
- ✅ Automatic background alignment for clips filmed at the same place (the dashed-squares button): tries sizes
      0.7×–1.4× and, at each, the shift where the two pictures differ least; refuses clips from different places.
      Vision's own registration was tried first and dropped: its homography was unreliable, and its shift went
      wrong on the repeating net and fence (2026-11-06; opt-in tests: a known 1.15× zoom and shift are found to
      within 0.01× and 1 px, and two different courts are refused; on the iPad a clip dragged off its twin
      snapped back exactly)

### 4.5 Keep it in time using the sync points

- ✅ The overlay plays linked: the same transport, sync points, trims and speeds as side by side (2026-11-06;
      checked paused on a sync frame, not yet watched playing)
- ✅ Frame-stepping moves both clips together in the overlay (2026-11-06)
- ✅ Uses the Phase 3 section speeds, so every phase of the stroke lines up, not only contact (2026-11-06)
- ✅ Export the overlay as a video to share: ⋯ → "Export video…" (⌘E), the linked span at the transport's
      speed, the top clip placed, mirrored, cut out and tinted as on screen, then Share or save (2026-11-06;
      an opt-in test exports two real clips and checks length, size and frames; the cutout in an export
      isn't tested yet)

## Phase 5 — At the court (iPad and iPhone)

- ✅ Court mode (⋯ → Court mode…, ⌘K): the camera shown 1–10 s late (or live), so you watch the stroke you just
      hit; keeps the last seconds at 854 px wide (about 0.6 MB a frame) (2026-11-06; the delay buffer is
      unit-tested and the screen opens and asks for the camera, but no camera has been watched through it yet:
      Simulator has none. Also on the Mac, with its camera, untested)
- ✅ Save the last 6 s you watched as clip A or B, straight into the comparison (2026-11-06; writing frames to a
      clip is tested: 3 s of frames make a 3.0 s clip)
- ⬜ Try court mode on a real iPhone or iPad at the court: picture, delay, memory, battery
- ✅ Remind to film at 240 fps (Slo-mo) or at least 60 fps: each clip shows its frame rate, yellow below 50, and
      the empty clip suggests Slo-mo; court mode records at 60 fps when the camera can (2026-11-06; the 60 fps
      camera setting is untested without a camera)

## Phase 6 — StroMotion

- ✅ One image of a whole motion: the player cut out at several moments over one background, earlier ones
      fainter (a clip's ⋯ → StroMotion…) (2026-11-06; an opt-in test makes one from a real serve and it reads
      well; the sheet itself not yet tried in the app)
- ✅ Choose how many moments (3–12) over the clip's trim; the cutout and picked player are reused (2026-11-06)
- ✅ Share or save it as an image (2026-11-06)
- ✅ Choose the span by sync points (first to last, e.g. racket drop to finish) instead of the trim (2026-11-06)

## Phase 7 — Library and tagging

- ✅ A library of every clip opened, newest first, with notes (⋯ → Library…, ⌘L) (2026-11-06; checked on the iPad)
- ✅ Tag moments with the tag button on a clip: Forehand, Backhand, Serve, Return, Volley, Smash, Good, Fault, or a
      new tag of your own; tags show as yellow marks over the ruler (2026-11-06; checked on the iPad)
- ✅ Filter the library by a tag to see that moment across every clip, and open any clip, or a tagged moment, as
      A or B (2026-11-06; opening a clip as B checked on the iPad; opening at a tag's time not yet)
- ✅ Play every moment with a tag back to back: filter the library by a tag, then Play all; each moment plays
      in clip A from 1.5 s before to 1.5 s after, with "Serve 1 of 2" and Stop (2026-11-06; checked on the iPad)
- ✅ Sync the library's notes and tags across devices through iCloud's key-value store, matching clips by file
      name and size; tags from every device are kept, a removed tag stays removed, the newer notes win
      (2026-11-06; merge rules unit-tested. Not switched on yet: the iCloud capability needs the Apple Developer
      Program License Agreement accepted in your developer account; then uncomment CODE_SIGN_ENTITLEMENTS in
      project.yml and add the same key to the Mac entitlements. Untested across real devices)

## Phase 7.5 — A workspace built on segments

- ✅ Projects: every edit and the project's own copies of both videos (2026-11-10)
- ✅ Project files, `Name.mimesis`, saved wherever the user chooses: the Mac's Save and Open panels, File ›
      Open Recent, double-click to open; the Mimesis folder in Files on iPhone and iPad; recent projects on the
      welcome screen (2026-11-11; saving and reopening are tested, the panels are not yet tried by hand)
- ✅ Export on the Mac asks where to save and under what name (2026-11-11)
- ✅ Segments: named stretches with an In and Out on each clip, the shorter slowed to match the longer, sync
      points as phases inside, a speed per clip (automatic or set by hand) (2026-11-10)
- ✅ Segments sidebar: the list, each clip's In/Out, sync points and speed, notes, the frames with drawings
      (thumbnails, previous / next); a slide-in panel on iPhone (2026-11-11)
- ✅ Drawing tools laid out as in Photoshop: tool strip, options bar with a thickness slider and opacity, a
      select tool to move, reshape, recolour and delete; finer lines and solid arrow heads (2026-11-11)
- ✅ Drawings in the overlay, locked to where the top clip sits (moving it warns, then removes them) (2026-11-10)
- ✅ Pencil marks over the timeline on frames that have drawings (2026-11-11)
- ✅ Swap A and B, each video keeping its edits (2026-11-11)
- ✅ Edit a clip with AreteMedia's editor (turn, flip, crop, trim): a button on the clip and ⌘T; revert to the
      original (2026-11-11; builds, not yet tried by hand)
- ✅ General wording, no sport-specific words; Court mode is now Live replay (2026-11-11)
- ✅ Linked play kept smooth by tiny speed changes instead of jumping frames (2026-11-10)
- ✅ Overlay in one row over the picture, "A over B" (click to swap) beside the layout; the picture no longer
      brighter after a swap (2026-11-12; the brightness fix not yet seen on screen)
- ✅ Skeleton sharp when zoomed: drawn over the zoomed video at its own size (2026-11-12)
- ✅ Names and notes in the sidebar: a click anywhere else finishes writing (2026-11-12)
- ✅ Projects: a dropped .mimesis file opens, Open project on the welcome screen, deleted or trashed projects
      leave the recent ones (2026-11-12)
- ✅ Drawing: ⌘Z / ⇧⌘Z while drawing, a movable options bar, tools in two columns when the window is short,
      Space-drag at any zoom, pointer shapes on the Mac (2026-11-12; not yet tried by hand)
- ✅ A tip on every button (2026-11-12)
- ✅ A video dragged from Imago opens (Imago now drags files with the permission a sandboxed app needs);
      a file that failed to open is tried again when dropped again (2026-11-12)
- ✅ An HDR (iPhone) clip no longer turns too bright after its cutout is removed or switched off (2026-11-12)
- ✅ Skeleton drawn for the frame the player really shows (2026-11-12; not yet seen on the clip that showed it)
- ✅ Drawing: a hand tool, tools always in one column, keys for the tools, angle degrees sharp when zoomed
      (2026-11-12)
- ✅ iPhone: the bar, the overlay's row and the drawing bar always fit; the rest is behind one button each
      (2026-11-12)
- ✅ Recent projects show their full path (2026-11-12)
- ✅ Drawing and skeleton moved into apple-media (AreteMedia 1.13.0); Mimesis uses that copy (2026-11-12)
- ✅ Linked play runs as long as the longer clip; the shorter waits on its Out; a loop button; linked, the
      timeline is only In to Out (2026-11-12; seen on the iPhone simulator)
- ✅ One Draw button for every clip on screen; snapshots (kept frames with drawings: in the sidebar, saved
      as a picture, key frames in the report) (2026-11-12; not yet tried by hand)
- ✅ Mac: everything from ⋯ in the File menu, Close Project, "Saved" notice, quit asks only with changes, the
      Save sheet, Space always plays (2026-11-12; not yet tried by hand)
- ✅ Which clip is on top in the overlay is the same in every segment; no bright flash leaving the overlay
      with an HDR cutout (2026-11-12; the flash not yet checked)
- ✅ The clip editor opens where the clip was, still playing; trimming zooms in when a handle is held still
      and slides gently at the edges (AreteMedia 1.16.0) (2026-11-18; seen on the iPhone simulator)
- ✅ 3D, on trial (branch `3d`; engine: github.com/jiapoo/apple-motion 0.11.0, with a modelled mannequin posed from the tracking): a 3D layout with each clip's
      body found in 3D on a stage to look round, on the same timeline; together or side by side, facing the
      front, travelling or on the spot; true elbow and knee angles; what's found is kept, so a video is
      followed once (2026-11-18; seen on the Mac with a rendered clip and one real clip)
- ✅ 3D is made on the Mac and kept in the project (2026-11-18, engine 0.6.0): a Mac finds each clip's
      body in 3D; saving writes it into the project beside the video, so iPhone and iPad (which don't
      track) show it when they open that project, and a Mac doesn't track it again
- ✅ 3D keeps to one person in front of a crowd (2026-11-18): when a frame misses the player (a blur in
      a fast swing) it stays where they were instead of jumping to a spectator; tried on a forehand
      filmed in front of a stand
- ✅ Tried a sports biomechanics engine (2026-11-18): OpenSim's full-body model fitted to the tracked
      motion (`Tools/opensim_ik.py` in the engine's repo). It tidies bones and joint ranges (joints moved
      14 mm on average) but can't mend a frame the tracker got wrong: the tracker is the limit
- ✅ Tried a stronger tracker (2026-11-18): RTMW3D (OpenMMLab, whole body with hands) on the same
      forehand was right in every frame looked at, where Apple's stood stiff or squatted; OpenSim after
      it keeps the poses (`Tools/track_rtmw3d.py` in the engine's repo). Not in the app yet
- ✅ The stronger tracker is the Mac's tracker (2026-11-18, engine 0.7.0): RTMW3D runs inside the app
      with Core ML (the forehand's 6 s in about 22 s); the model (176 MB) is carried in the Mac app from
      `Mac/Models/WholeBody.mlpackage`, which is not in git (made by `Tools/make_wholebody_model.py` in
      the engine's repo); without it the Mac falls back to Apple's tracker
- ✅ A steadier 3D body (2026-11-18, engine 0.7.2): points the tracker is unsure of are filled in from
      the frames either side, each point's path is low-pass filtered, and bones keep their length, with
      depth worked out from that; on the forehand joints tremble 1–3 mm a frame instead of 8–25, and
      the biggest jump is 17 cm instead of 72
- ✅ A body with depth (2026-11-18, engine 0.8.0): the tracker's own depth was far too shallow (seen from
      the side or above the body was flat as a card, which looked wrong from any view but the camera's);
      depth now follows from the body's proportions: limb lengths, the shoulders' and hips' widths and
      the trunk, with the tracker only saying towards the camera or away
- ✅ Depth from a learnt model (2026-11-18, engine 0.9.0): the hand-made depth rules looked worse, not
      better (limbs snapped whenever "towards or away" was guessed wrong); now MotionBERT, a model
      trained on motion-capture recordings, makes the 3D body from the joints' paths in the picture
      over the whole clip. The Mac app carries it (`Mac/Models/BodyLift.mlpackage`, 62 MB, not in git)
- ✅ Hands, feet and hidden arms (2026-11-18, engine 0.10.0): the mannequin's hands and feet reach where
      they were tracked (its narrower hips had brought a wide stance together: 0.36 m for a tracked
      0.54 m); an arm the camera couldn't see no longer ends up behind the back; and the body travels
      over its planted foot (Travel is on to begin with), so it steps instead of sliding on the spot
- ✅ Tried a body-mesh model (2026-11-19): GVHMR, ported to run on the Mac (`Tools/gvhmr_mac` in the
      engine's repo), on the forehand: every joint's turn, a coherent body, a hidden arm in the right
      place; feet narrower than the picture; about 10 minutes for 6 s. Its licence (research and
      non-profit only) and SMPL-X's (non-commercial) keep it out of a product that is sold
- ✅ The mannequin moved by every joint's turn (2026-11-19, engine 0.11.0): a pose can carry how each
      part is turned, and the mannequin is posed from that; a movement another tool made for a video
      (`<video's name>.motion.json` beside it) is shown in place of tracking. Seen with GVHMR's forehand,
      for the user's own use: GVHMR's licence keeps it out of a product
- ✅ Tried NVIDIA's GEM-X (2026-12-01), a body-mesh model whose licence allows selling (weights: NVIDIA
      Open Model License; its SOMA body: Apache 2.0): on the forehand as good as GVHMR, knees bent and
      shoulders turned; runs on a Mac, 2 min 43 s for 6 s on the graphics chip (`Tools/gemx_mac` in the
      engine's repo). Before it ships: read the whole licence and DINOv3's
- ✅ File › Load 3D Movement into A… / B… (2026-12-01): a movement another tool made for a clip's video,
      picked in an Open panel (the Mac's sandbox doesn't let Mimesis read one kept beside the video by
      itself); a movement that covers the clip's stretch isn't looked for again
- ✅ Engine 0.12.0 (2026-12-01): a loaded movement's turns steadied (the head most, the arms hardly);
      a grip (Continental, Eastern, Semi-Western, Western) and a racket in the gripping hand, chosen
      beside each clip's hand button; a movement can say which way the racket pointed in the video
- ✅ (2026-12-01) A and B side by side or A above B, chosen by the button beside A | B (the videos,
      and in 3D); 3D "Apart" gives each body its own stage, with its clip in a corner; "Again" makes
      the bodies in 3D anew (engine 0.12.1); Load 3D Movement only in development builds; a project's
      edits and its bodies in 3D are sealed (only Mimesis reads them; from main)
- ✅ Steadier head and free arm (2026-12-01, engine 0.12.2): the head steadied in space far more (a
      player's head stays still through a stroke), the arm that doesn't grip more than the one that
      does (the hand chosen to grip, else the busier one). On GEM-X's forehand: the head wobbles a
      seventh as much, the free hand half. Doubling GEM-X's frames (two runs half a frame apart) was
      tried and hardly helped (`Tools/gemx_mac/interleave.py` in the engine's repo)
- ✅ The racket from the video, and detours out (2026-12-01, engine 0.12.3–0.12.4): SAM 2 follows the
      racket, our racket is fitted to its outline (which way it points and its strings face; on the
      forehand within 2.5 px, contact and edge-on included; `Tools/gemx_mac/racket_fit.py`); a part
      that leaves its path for a few frames and comes back (the head where the racket hides the face,
      the free arm behind the body) is put back on it before steadying
- ✅ 3D is a toggle beside the layouts (⌘5), with each of them (2026-12-01): A | B a stage each (side
      by side or A above B), A or B alone, Overlay one body standing in the other
- ⬜ 3D, the real feel of a movement: decide how to use what GVHMR showed: as it is for personal use
      only, or its ideas (which limb is nearer, the spine's twist) with a model whose licence allows
      selling
- ⬜ 3D next: the fingers from the tracker's hand points; OpenSim's joint limits inside the app (today a
      script); check the terms of both models' training data before they ship (MotionBERT's is Human3.6M and AMASS); seeing the kept 3D on a real
      iPhone or iPad; an angle graph from the 3D angles; decide whether 3D joins `main` (branch `3d`; the
      engine is private: it holds the mannequin)
- ⬜ Not before 2027 (set aside 2026-11-18): racket, ball, drawing in 3D, a muscle map
- ⬜ Arete and Imago on AreteMedia's drawing and skeleton (Arete: started on its branch
      `shared-drawing-wip`, never built; Imago: not started). Set aside 2026-11-12.

## Phase 7.6 — For people serious about improving

- ✅ Skeleton over the body with joint angles, followed through the movement (Vision body pose) (2026-11-11;
      seen working on the Mac; Vision doesn't run in the iOS Simulator)
- ✅ Graphs across a segment, A against B: a joint's angle over time, and the time from the start to each
      sync point (2026-11-11)
- ✅ Progress over time: takes, the same movement filmed on different dates, each with its own edits against
      one reference, all kept in the project (2026-11-11; tested, the sidebar's list not yet tried by hand)
- ⬜ One graph of a joint's angle across all the takes
- ✅ Notes pinned to a frame, shown around that frame, marked on the timeline, included in the export
      (2026-11-11)
- ⬜ Voice notes
- ✅ A report to share: key frames with their drawings, angles and notes, as a PDF (2026-11-11)
- ⬜ Not now (set aside 2026-11-11): tracing the path of a ball or a racket across frames

## Phase 8 — Release

- ✅ Export a comparison as a video, side by side (1920×1080) or overlaid, at 30 fps (2026-11-06)
- ✅ Include drawings in exported videos (each clip's marks on its frames, the overlay's top clip's after its
      cutout) (2026-11-06; checked on an export of two real clips)
- ⬜ Check "Mimesis" in the App Store and the USPTO software classes (9 and 42); choose the store name
      (e.g. "Mimesis: Motion Compare") while the icon says "Mimesis"
- ⬜ Icon, screenshots, privacy details
- ⬜ Price: free or very cheap
- ⬜ TestFlight, then App Store (Mac, iPad, iPhone)
