# Fix mode: correcting the racket (and later the hand) by hand

Our racket finder is right in most frames, but not all. Fix mode lets you correct it quickly inside
Mimesis, on the video and the 3D together. Each correction:

1. fixes that clip straight away (the 3D, the reel, StroMotion all use it), and
2. is kept as a **label**: a right answer the racket model can be trained and tested on
   (`docs/racket-hand-training.md`).

Fix mode is a tool for us, not for customers: it's in debug builds only, like the Adjust chip.

## How to use Fix mode (as built)

Debug builds only. Open a clip that has its racket found, go to **3D**, and press **Fix** (the seal
icon in the stage's bar). The stage stays on the left; the Fix panel is docked on the right.

### The panel

| Part | What it does |
|---|---|
| **Player: Lefty / Righty** | Which hand holds the racket. Choosing works the racket out again in that hand; it is kept with the clip (saved with the project, ⌘Z undoes it). |
| **Grip** | Continental, Eastern, Semi-W(estern) or Western: how the hand holds the handle. **Hand**: Trigger (first finger up the handle), Thumb along, Tight/Loose, and ↓ ↑ how far up the handle. The racket's worked out again with it. |
| **Body, fingers and look…** | What the Adjust button did (it's gone): every joint, each finger, the racket set by hand, and how the racket looks. **Back to Fix** returns here. |
| **Path: Near / Swing / Whole** | How much of the swing shows on the stage: 0.4 s either side of the frame, a second either side, or the whole clip. Swing and Whole also show the body faint at 8 frames along it (onion skin), each with its racket. |
| **The picture** | The video frame, with what the finder saw on it. Click the racket's head on it where nothing was found. |
| **1–4 choices** | The four ways one camera can't tell apart: leaning towards or away from the camera, strings one way or turned over (⟲). The one taken is filled. Click (or press 1–4) to mark the right one. |
| **Wrong (W)** | What was found here isn't the racket. |
| **Clear (0)** | Take this frame's marks away. |
| **Draw (D)** | Draw the head's path on the stage (below). |
| **‹ ›  (⇧U, U)** | The last and next frame the solver is unsure of. |
| **Untwist** | Take a ring's spin of the strings away at this frame. |

Undo and redo work as everywhere in the app: **⌘Z / ⇧⌘Z**, or the arrows at the top left. Each
mark, stroke or ring turn is one step.

### On the stage: what each colour means

| What you see | Means |
|---|---|
| **White dot** | The racket's head at the frame shown. |
| **Yellow dots**, dashed line | The racket's head at each other frame: its path. |
| **Orange dot** | A frame the solver is unsure of (another choice was nearly as good). |
| **Red (accent) dot** | A frame you marked or drew. |
| **Faint white rackets** | The racket every few frames along the path. |
| **Dashed cyan rackets, numbered** | The other choices at this frame. Click the number to take one. |
| **Faint bodies** (Swing, Whole) | The body at frames along the swing. |
| **Rings round the hand** | The racket's turn handle, as in Blender (below). |

Click any dot to go to that frame (not while drawing).

### On the timeline

The timeline under the stage is the one you use everywhere. While fixing it also shows:
**orange ticks** for unsure frames, **red diamonds** for frames you marked, chose or drew, **red ✕**
for frames marked wrong, and **cyan rings** for frames where you turned the strings. Click a mark to
go there.

### The rings: keying the racket at a frame

Three rings round the hand that holds the racket, centred where it holds the handle, turned with the
racket (its own axes, not the world's):

| Ring | Axis | Dragging it |
|---|---|---|
| **Green** | along the handle | spins the racket about its handle: the strings open or close, the head stays where it is |
| **Red** | across the strings | swings the racket about the hand towards or away from where its strings face |
| **Blue** | out of the strings | swings the racket about the hand edgewise (in the plane of its strings) |

Hold **Shift** to turn in 15° steps. When you let go, that frame is **keyed**: the way the racket
points (if you swung it) and its strings' spin. A key is a mark like the others: the solver works the
whole swing out again round it, so the frames either side follow smoothly. That's how you make the
racket's movement fluid: key a few frames (the drop, the lowest point, contact, the finish), and let the
solver fill in between from what the video shows. Where the video shows nothing, the racket goes
smoothly from one key to the next. The spin also fades out over 0.15 s past the first and last keys.

While you drag, the racket turns with the ring at once (the hand with it); it's worked out again
across the swing when you let go.

### The panel's sections

Fix is the only panel for setting things by hand (Adjust's panel is gone). The joints' dots and marks are hidden when
Fix opens (Settings › Show the body's joints when Fix opens turns them on); Body › Show joints (J)
shows them for now. Drag any edge of the floating video to change its shape (double-click an edge for
the picture's own shape); any corner sizes it, its shape kept (the opposite corner stays put). Like the reel panel, it's
in sections, all folded to start; each shows a word on what's in it while folded. The app remembers
which sections are open, the View settings (Path, what shows, the eye) and the floating videos' places
and sizes, from one run to the next.

- **Player and grip**: Lefty/Righty, the grip, the hand on the handle.
- **View**: how much of the path shows, the swing's start and end, what shows on the stage.
- **Detected**: the frame as the AI saw it, its choices, Wrong, Clear, Draw, the unsure frames,
  your corrections, and **Points**: every detected point along the path shown (detected, unsure,
  corrected, hidden). Click one, or step with ↑ ↓, to go to it with the racket's gizmo; ↶ restores an
  edited point to what was detected; the eye hides the point (the path goes by it), click again to
  show it.
- **At this frame**: the racket (or the joint chosen in Body), the handle, and its exact fields (a finger of the
  racket hand: Bend and Spread).
- **Keys**: every frame with a racket key or joints set (◆ racket, ◇ joints alone), both also on the
  timeline. The eye on a key hides it (the racket key and the joints set at that frame, or a
  joints-only key): kept in the list, greyed, but the movement goes from the keys before to the keys
  after as if it weren't there; click again to show it. Setting a racket key there replaces the hidden one.
- **Body**: the joints, in groups down the body (◆ set at this frame, ◇ at others; click one to
  choose it and open At this frame), hand shapes for the free hand, smoothing the whole movement, and what shows on the body
  (dots, where a joint was, the body as found).
- **Racket look**: its colours and what's painted on the strings.
- **Cut-out**: the player cut out over the stage, As filmed, a saved view.

A joint set in Fix goes smoothly from one frame set to the next and eases back to the movement
found over 0.2 s beyond them, as the racket's keys do: an elbow set at two frames doesn't hold
until a shoulder set later.

### Choosing what to fix: the racket or a joint (as in Blender)

The panel is **Fix**: the racket and the body. Click the racket or a joint's dot on the stage, or
use **Racket** / **Joint** under *At this frame*. What's chosen gets Adjust's handle: arrows slide,
arcs turn, the box sizes (the racket). **Handle** (G) shows it, **World / Own** sets its axes, and
the slider its size.

- **The racket** has two rows of fields. *Racket direction*: Up (how far above level the head
  points), Round (which way, seen from above, 0° to the Front view), Strings (the face turned about
  the handle, 0° upright). *Racket path spot*: the middle of the strings in cm, X across, Y above
  the floor, Z to the front. They're two views of one racket: turning it moves the spot too (only
  the hand stays).
- **A joint** has Bend, Side and Twist: degrees it's turned by hand from as found, about its own
  axes (the handle's red, blue and green rings on Own). Type or step 1°. **As found here** takes
  that frame's turn away. Joints set by hand go in the body's stretches (as in Adjust), worked out
  smoothly between the frames set. Esc goes back to the racket.
- The **Keys** list shows every frame with something set: a racket key (◆, with "racket" and any
  joints set there) or joints alone (◇, their names). × on a row takes all of it away.
- The floating video shows only the body and the racket head's path: no racket, choices or ghosts.

### Detected and keys: two layers (as in Blender)

The racket comes in two layers.

- **Detected**: what the AI found in the video, frame by frame, with your corrections. You edit it as
  before: pick a choice (1–4), **Wrong** (W) to leave a frame out, **Draw** (D), or turn the racket at
  a frame that isn't a key (rings, angles, spot). Each correction is worked out again round it and is
  listed under **Corrected**, not among the keys. ⌫ or the × by the head takes a correction away, or
  leaves a detected point out. With **View › Show › Detected** ticked, the detected points show on
  the stage as grey dots (red: left out) even where keys bend the path: click one for its gizmo, drag
  one to put the head there (that makes a key), right-click to leave it out.
- **Keys**: frames you pick from the path yourself. **Add key** (K), the ◆ by the head, or
  right-click a dot → **Add to keys** copies the racket as the path has it there. Adjust it after:
  the rings, Up / Round / Strings, the spot X / Y / Z, or drag its diamond on the stage (the head goes
  under the pointer, a racket's length from the hand). Changes show at once; nothing is worked out
  again.

**At this frame** says which one the tools change: *editing the key* at a key, *editing the detected
point* anywhere else.

Between two keys the racket is computed. Each stretch in the Keys list has two ways:

- **Follow detected** (the default): what was detected, bent so it passes exactly through both keys.
  The swing's speed and detail are kept.
- **Smooth**: a smooth curve through the keys alone, the detected let go (where it's wrong or lost).

Before the first key and after the last, the bend fades out over 0.2 s. Keys are diamonds on the
timeline and the stage; the grey dashes on the stage are the detected path where keys bend it away.
Click a key's row to go there; × deletes it. All of it is undoable (⌘Z) and kept with the clip.

### On the video

With **On video** ticked, the 3D is drawn over the clip's video on the stage (the floating one, not the
picture in the panel): the body (white lines), the racket (accent), its path (yellow dashes) and the head
the finder saw (a cyan circle). The 3D body is fitted to where Vision saw the body over ±0.75 s (the
camera taken as still, the body's travel across the court included), and the racket is drawn with the
same fit. Where the accent racket isn't on the real racket, put that frame right; the drawing follows
as you turn the rings.

### Edit on video (the racket put right in 2D)

**Detected › Edit on video**: the clip's video fills its stage (the other clip's put away, the 3D's not
drawn on it). Over the picture: the path of the top of the racket's head, as much as View shows (Near,
Swing, Whole: as in 3D; keys as diamonds; click a point to go to its frame), and the racket at the frame
shown as an outline you fit onto the real one:

- **The head, by four points on its rim**: the **top** (yellow; snaps to where the AI saw the head,
  the yellow ring), the **bottom** where the shaft comes in (orange), and its two **sides** (pink:
  drag either, the other follows). Fit the outline onto the real head. Its oval gives the racket's
  way, how its strings face, and how near the camera it is: drawn bigger than a racket at the body's
  distance, it's taken as nearer the camera instead of being refused (the racket in a take-back is
  nearer the camera than the body, so it looks bigger).
- **Handle** (cyan dot): where the hand holds it. Snaps to the wrist the AI found (cyan ring). If it's
  far from where the head puts the handle, a dashed orange line shows where that is: the head and the
  handle can't both be right.
- **The pink arrow** out of the strings: the side they face. The picture can't tell this racket from
  the one leaning the other way, whose arrow is on the other side: click the arrow (or F) to flip it,
  and check the 3D after Apply. Seen edge on, the sides say little: the top, the bottom and the arrow
  do the work.
- **Shaft**: drag it to move the whole racket.
- **Racket / Path only** (in the bar): hide the racket to put the path right first (only the top of the
  head to drag: the head moves with it, as it's shaped), then show it for the rim, the handle and the
  lean.
- Frames: **← →** one, **, .** ten (stopping at a key on the way), **⚠** the next frame the solver's
  unsure of. Nothing moves on by itself, and stepping isn't a step to undo.
- **⌥ arrows** nudge the handle last taken a pixel.
- The controls float in a panel over the picture (out of the timeline's way): drag it by its handle
  (≡, on its left) wherever it's out of the way, and it stays there next time. Frames set are kept as
  you go from frame to frame (orange on the path; the panel says how many); **Apply** them all at once
  from the Fix panel, by Edit on video (⌘↩), with × beside it to discard them. In the panel: Racket, the frame steps, the eye (hide the racket at this frame: the path
  goes by it), ↶ (back to what was detected), **Done**,
  and zoom (or pinch; zoomed in, drag the empty picture to look round it).
- ⌘Z / ⇧⌘Z undo and redo each drag or press here first; after Apply, ⌘Z takes the Apply back.
- **Apply** makes a key at each frame set, just as drawn: pointed from the handle to the middle of the
  head drawn (leaning out of the picture the way the head's oval says, as far as a racket of its length
  must to look that long), its strings faced as the oval has them, moved from the hand as far as the
  handle was moved. The handle and the head's middle stay where they were put; the head may show a
  little bigger or smaller than drawn, as the 3D racket keeps its real size, then the path is worked out again. The racket you drew
  then shows dashed by the 3D that came of it.

Moving the handle moves the racket from the hand; the arm doesn't follow yet.

Dragging a point on the stage draws the path live.

### Drawing (D)

Turn the view to where the swing shows best (Option-drag, the cube, or Front/Side/Top), then drag
along the yellow dots from where the head should start to where it should end. Each frame between is
set from your stroke: the head goes where the stroke meets the reach of a racket's length from the
hand, so a stroke from the side sets depth too. Draw again from another angle to put a stretch right;
the newer stroke wins.

### Start and end of the swing (the video isn't cut)

Under the path chips: the stretch being put right, e.g. `3.10–5.90 s`. **Start** and **End** set it at
the frame shown; ↶ goes back to the segment's start and end. Nothing is cut from the video: this only
says which stretch Whole shows, and Near and Swing stay inside it. It's saved with the clip and undoable.

### Seeing the whole movement and fixing a frame

Choose **Path: Whole** (or Swing): the racket's path from the start to the end (the segment's, unless
you set them) and the body faint along it.
Click a dot on the path (or a mark on the timeline) to go to that frame, then fix it there: a choice,
a ring, Wrong, or a stroke.

### Show and hide

The **eye** in the panel's header (H) hides all the editing: only the 3D as worked out. **Show** ticks
choose what's drawn: Head (dots), Path (the dashed line), Rackets (faint every few frames), Bodies
(faint, Swing and Whole), Choices (the numbered ghosts), Rings.

### The hand always holds the handle, within what a body does

The handle stays across the palm as the grip holds it, on whichever face of the racket is nearer
the grip (its two faces look alike, so the hand never turns half round for the other). The wrist bends only as far as a real one
(80° back or forward, 40° to the sides, 90° turned with the forearm). More turn about the handle
comes from the forearm turning about its length (up to 90° more; the hand stays where it is), and
only what's left from the shoulder, the whole arm turning, so the racket still goes where it's set.

### Turning the racket: the gizmo and three angles

The handle at the hand is the one from Adjust: red, green and blue arcs, each turning the racket
about one axis only (across the strings, round the handle, along the strings), as big as the
stage's gizmo size setting. Below Wrong / Clear / Draw, three angles give the racket at the frame
shown exactly; type a value or step a degree with the arrows. Each keys the frame:

- **Up**: how far above level the head points (below level: less than 0°).
- **Round**: which way round the body, seen from above (0° towards the Front view).
- **Strings**: the strings turned about the handle; the head stays where it points.

The change shows at once; the frames round it are worked out again after (10–15 s).

### The spot: X, Y, Z

Under the angles, **Spot** gives the path's spot at the frame shown (the racket's head) as three
coordinates on the stage, in centimetres: X across, Y above the floor, Z towards the front. Type one or step a
centimetre: the racket's aimed from the hand towards the spot, its head a racket's length from the
hand (as near the spot as it reaches), and the frame is keyed.

### Smoothing from before keys

Stretches smoothed with the old Compute (From here / To here) stay as corrections to what was
detected ("smoothed to …" under Corrected); × takes one away. New smoothing is the **Smooth** way
between two keys.

### The loop: find, put right on the video, Finish (10 December 2026)

1. **Find 3D** (the body), then **Find racket**: when the AI's done, Fix opens straight on Edit on
   video, the racket chosen.
2. Put the racket right on the video, frame by frame. No 3D racket shows on the stage meanwhile, and no
   dashed "last applied" ghost on the video; the rackets of the frames either side are off (a toggle in
   the floating panel shows them).
3. **Finish** (by Fix at the top, in the floating panel, or ⌘↩): the frames set on the video become
   keys, the path's worked out again with the body as it's set now, and the stage goes back to 3D.
   "Finish N" counts what's waiting (video frames, plus the body if joints changed since).
- Finish works the racket out again from what the AI saw with the body as it's set now (its hand where
  the joints were put), then through the keys. A note on the stage says what it did (frames made keys,
  any it couldn't place, kept to put right again), and the app's log has it too (category "Fix":
  `log show --last 10m --predicate 'subsystem == "com.ljworkshop.mimesis" AND category == "Fix"'`).
  A rim drawn so no racket head fits it no longer drops the frame: its way is taken from the handle to
  the head's middle, its face kept.
- A strip at the top of the Fix panel shows the steps: Body → Racket by AI → By hand → Finish.
- New stretches between keys go **smooth** (through the keys alone); "follow detected" is still a
  choice per stretch. In smooth stretches the detected points aren't shown, as they count for nothing.

### Timeline in Fix: key frames only

Only what was set by hand, no AI frames, no unsure ticks, one row each, stacked where a frame has more:
- top: orange diamond: racket made on the video (hollow: not finished yet);
- middle: yellow triangle: racket key set in 3D;
- bottom: blue dot: joints set (hollow: changed since the last Finish). The same blue dot marks set
  joints in Body's list and the Keys list.

### Two stages: 2D first, then Make 3D (10 December 2026)

Your edits are the ground truth: nothing works them over.

1. **2D pass** (repeat till it's right). Draw the racket on the video at the frames that matter: each is
   a **2D key**, saved exactly as drawn. **Finish** (⌘↩) works out the racket on the video at every frame
   between your keys and shows it there; the keys don't move, nothing in 3D changes, the stage stays on
   the video. Between two 2D keys: **Smooth** (a curve through your keys alone, the default) or
   **Follow detected** (the AI's racket bent through both keys), chosen in the Keys list. Editing an
   in-between frame makes it a key. Keys changed since Finish show hollow.
2. **Make 3D** (⇧⌘↩, by Finish at the top): the racket in 3D from your 2D keys, with the body as set,
   then the 3D shown. The 2D keys stay as drawn; a key you set in 3D at a frame is kept, not replaced.
   At each 2D key the racket's placed as drawn, then the gripping arm's turned so the **hand holds the
   handle** (shoulder and elbow swing, the hand keeps its turn); only what the arm can't reach stays as
   a gap. The arm's turns go in a layer of their own, **Made from 2D**, on top of yours and made again
   from nothing each time (turn it off in the layers to compare); your own joints are never touched, and
   where you set an arm joint at a key, the arm's left as you set it. Between keys the arm swings key to
   key, easing back to the video's movement over a quarter second beyond the first and last.
   Each key in the Keys list then says how far the 3D lands from your drawing (the most its handle, top
   or bottom is off, in the video's pixels) and how far the hand is from the handle; red past 8 px or
   2 cm: the drawing or the body may be off there.

### The body on the video (2D body keys), and what Make 3D does with them

- **Body** on the floating panel (by Racket): the skeleton over the video (head, shoulders, elbows,
  wrists, hips, knees, ankles). Drag a joint to where it really is: it snaps to the AI's joint (yellow
  ring) when near. Each frame's marks are kept exactly as put (saved, undoable). Double-click a marked
  joint to unmark it. The racket shows faint meanwhile.
- **Finish** works the joints out between marks too: where the AI saw each, moved as the marks either
  side move it (straight between marks where the AI saw nothing).
- **Make 3D**, in order, all into the "Made from 2D" layer (yours untouched):
  1. **Body to your marks**: from the body out, each joint swung onto its mark (bones keep their length;
     each joint kept at its distance from the camera, moved across the picture only), a few passes.
     Hips aren't moved yet (said so).
  2. **Constraints**: an elbow or knee that would bend the other way than it did is left as it was (said
     so); a planted foot (barely moving in the tracking) that isn't marked stays put.
  3. The racket placed in the corrected hand, then the hand brought onto the handle. If you marked the
     racket hand's wrist or elbow at that frame, your mark wins and the arm isn't moved to the handle.
- Keys list: blue diamonds for frames with joints marked (hollow: changed since Finish), "body N px":
  how far the 3D body lands from your marks (red past 10 px). Timeline: blue diamonds, bottom row.

### The camera

The 3D's put over the picture by a real (pinhole) camera fitted to where the AI saw the body: nearer
parts show bigger. Its lens comes from the video (an iPhone writes its 35 mm equivalent) or, if the
video doesn't say, the usual lens that fits best (chosen once per video). Where it doesn't fit better
than the old far-off fit, that's kept. The log says which (category "Fix", "Camera for …").

### Racket and Body on the video, and playing

- **Racket** and **Body** on the floating panel switch each on or off by itself, while editing and
  while playing. The tag button shows the joints' names.
- Click a joint (or pick it in Body's list in the Fix panel) to choose it: its name shows, and a
  yellow turning handle if something hangs from it. Turn a hip and the body above it turns. Turn a
  shoulder, elbow or knee and the rest of that limb turns. What moves is marked where it ends up.
  Where each joint goes: `docs/where-joints-go.md`.
- Playing: each frame's racket and body are worked out once (your keys, Finish's in-betweens, the
  3D), then a layer timed by the video's own clock (`AVSynchronizedLayer`) switches them in frame by
  frame. The app draws nothing while it plays, so it can't fall behind.
- The camera's fitted once per clip, off the main thread (it was fitted on every redraw, which made
  dragging the timeline slow).
- **The video and the 3D together**: Edit on video doesn't change the layout. The **Views** button
  (top bar) picks it for everything: side by side, stacked, the video floating, the 3D floating over
  the video, or two 3D views. Drag the line between side-by-side or stacked panes to size them. The
  3D stage shows what you draw on the video at once: the racket placed in the hand as
  drawn, the body turned onto its marks. That's a look only: Make 3D makes it. The 3D stays editable
  as usual.
- **Detected** has **Finish racket** (⌘↩), **Finish body** (⌥⌘↩) and **Make 3D** (⇧⌘↩). Each
  Finish works out the frames between its own 2D keys. The frame picture, Wrong/Clear/Draw and the
  unsure ‹ › buttons are gone from the panel.
- **Clear results** (by Edit on video, asks first): what Finish and Make 3D worked out goes. That's
  the "Made from 2D" layer and the racket keys made from 2D keys, so the body is back to as the AI
  found it and the racket to as detected. Your 2D keys and your own 3D edits stay. ⌘Z undoes it.
- The floating panel has two rows, sized to what's in it, and drags from any empty part of it.

### The other hand

If it doesn't go onto the racket, the log says why (category "Support"): no grip chosen, no racket
shown there, no hold worked out at the stretch's start, or the racket out of the arm's reach.


- No one-click "discard all" for 2D keys any more: delete them in the Keys list (Edit, or choose several
  and ⌫, asked first).

### Everything's saved

- Frames put right on the video and not finished yet are kept with the clip and saved in the racket's
  file (`<video>.racket.json`, `drafts`), so they're there after reopening, and leaving Fix keeps them.
- They, the keys made on the video, and what Find racket found are edits to the history: ⌘Z takes them
  back, and quitting or closing with them not saved asks to save.

### Finding again starts clean

Find racket and Find body (Again) clear every edit first: the racket set on the video and in 3D, hidden
keys and marks, the joints set. The grip and the other hand stay. If there are edits, it asks first;
⌘Z brings them back.

### Keys list: what's set, Edit, choose several

- Each row: its time, then a shape for each kind set there: orange diamond (racket on video; hollow
  while not finished), yellow triangle (racket in 3D), blue dot (body), an eye-slash for what's hidden.
- No delete button on the row: the eye (hide) and **Edit** (pencil). Edit opens what's set there below
  it: the 2D racket edit, the 3D racket edit, the body edit, what's hidden, each with its own trash, and
  **Delete key frame**.
- Click a row: go there. ⌘-click: choose it too; Shift-click: choose the rows from the last chosen to
  it (or the list icon: all). ⌫ or **Delete N** deletes the chosen, after a warning; ⌘Z brings them back.

### Keys list: video edits, several at once (10 December 2026)

- Frames put right on the video and not applied yet show in the Keys list (orange, "racket on video ·
  not applied"; a key there says "changed on video") and as orange diamonds on the timeline. Apply
  (by Edit on video) makes them keys.
- Each row has a circle on its left: choose several (or all, with the list icon) and **Delete N** (or
  ⌫) takes them all away at once: racket keys, the joints set there, hidden keys, and video edits not
  applied. ⌘Z brings them back.

### At this frame: Racket and Body

- **Racket**: the racket alone to put right; the body's dots hidden.
- **Body**: the body's joints as dots (as Show joints, J): click one to turn it with its handle, or drag
  it. To show only some, use the eyes in Body's joint list, one joint or a whole group at a time (kept
  for next time). Choosing a joint in the list switches to Body.

### Path points

Click a dot of the path to go to that frame; right-click it to add it to the keys or delete it. At
the frame shown, **◆** adds it to the keys (K) and **×** deletes (⌫): the key there, else what you
corrected there, else the detected point is left out and the path goes by it. A key's diamond can
be dragged to move the racket's head.

### Closing and quitting

With changes not saved, closing the window or quitting asks Save / Don't Save / Cancel first, over
the window, before anything closes.

### The racket set by hand in Adjust

If the clip has a racket set by hand in Adjust, it's hidden while fixing (the stage shows what Fix
works out), and shows over it again after.

### Detected and Keys, regrouped (11 December 2026)

The body is no longer put right on the video: the 2D body marks, Finish body, Make 3D body, Check the
body and the Body switch on the video are gone. Body marks in projects from before are dropped the next
time the project is saved. Joints set in 3D (Body section, the stage) work as before.

**Detected** has Edit on video, then two groups:

- **Racket**: **Finish 2D** (⌘↩) works out the racket on the video between your 2D keys; **Clear 2D**
  takes that away (the keys stay as drawn). **Finish 3D** (⌥⌘↩) works out the racket's own 3D movement
  from it, not on the body (what *Racket alone in 3D* did), and keeps it with the clip (saved, undoable);
  **Clear 3D** takes it away (asks first). **On the stage** shows it beside the body: a frame turned or
  moved there is kept as set in 3D (saved), the frames round it worked out again, and **your 2D key there
  isn't touched** (it used to be redrawn from the 3D).
- **Body**: **Make 3D + racket** (⇧⌘↩) puts the racket from your 2D keys in the 3D body's hand, the arm
  turned to hold the handle (the *Made from 2D* layer); **Clear 3D + racket** takes that away (asks
  first). Your 2D keys and the racket's own 3D stay.

**Keys** has three tabs: **2D racket**, **3D racket** (keys in the hand, and frames of the racket's own 3D
set by hand), **Body** (joints set). Each row: its time, what's there in words, the eye (hide: kept, left
out of the movement; for 2D keys too now) and the bin. No Edit button or kind icons. Between two racket
keys: Smooth or Follow detected. ⌘-click and Shift-click choose rows; ⌫ deletes the chosen of that tab
(asked first).

**Find racket, by itself (11 December 2026, debug builds).** Find racket keeps only what the AI saw on
the video: no racket is worked out in the body's hand. On the video, where there's no key or in-between,
the outline and the path are the AI's own racket (its handle past the wrist, the top of its head where it
was seen, its lean and face as its points showed); Follow detected bends that. The racket eye shows the
racket's own 3D (Finish 3D) standing free beside the body; a racket in the hand comes only with **Make 3D
+ racket** (which also works out the AI's racket in the hand, its choices and unsure frames), and **Clear
3D + racket** takes all of that away. Release builds still put the found racket in the hand at once.

With **Live 3D** on while editing on the video, the racket drawn at the frame shown stands on its own in the 3D (worked out through the video's lens, as Finish 3D does), the body untouched; it goes in the hand only once Make 3D + racket has joined them.

Still to come: the arm and racket worked out together over the whole swing.

## 1. What the finder gives now, and where it goes wrong

For every frame, the finder looks at the video and gives:

- **where the racket points in the picture**: from the hand to its head (reliable when it's sharp);
- **its five points** (top, throat, handle, the head's two sides), when it can see them. From
  these comes **how it lies**: how far it leans towards or away from the camera, and which way the
  strings face.

One camera can't tell two things apart:

| Can't tell | Why |
|---|---|
| Leaning **towards** the camera or **away** from it | Both look the same length in the picture |
| The strings turned **one way** or **the other** about the handle | The five points look almost the same |

So each frame has up to **4 choices** (towards or away × strings one way or the other). The solver
already picks one per frame for the whole swing at once: the racket can't flip over from one frame
to the next, its strings lead when it's swung fast, and it can't go through the body or bend the
wrist further than a wrist bends.

Where it goes wrong:

- **Wrong pick**: the solver picks the mirror image (towards instead of away), often around contact.
- **Wrong frame**: the box or the points land on something else (a pole, the other arm).
- **Missing frame**: the racket is a blur through contact, or edge on, and nothing is found; the
  frames are filled in by guessing.

## 2. What you do in Fix mode

Turn on **Fix** in the 3D bar. A panel shows the frame being looked at, big, with what the finder saw
drawn over it (the wrist, the racket's head, the line between), and the frame's status.

| You see | You do | Key |
|---|---|---|
| The racket faces the wrong way | Choose the right one of its choices: the 3D shows each as you pick it | 1 2 3 4 |
| The finder found something that isn't the racket | Mark the frame **wrong**: it's left out | X |
| A blurred frame with no racket found | Click its head on the picture: it's **added** | click |
| You changed your mind | **Clear** the frame's mark | 0 |
| Where to look next | Jump to the next (or last) frame the solver is **unsure** of | ] [ |

After each mark, the solver runs again over the whole swing with your marks as fixed points, so one
mark at contact puts right the frames around it too. You only mark where it's still wrong.

A strip along the timeline shows each frame: found, filled in, unsure, marked by you, wrong.

## 3. Drawing the racket's path and movement in 3D (built, with the face ring)

For a swing that's mostly blur, clicking frame by frame is slow. Instead you draw it, in the 3D:

1. The 3D shows the swing as a trail: the body at a few frames, faint, and where the racket head
   goes now (like StroMotion, in 3D).
2. Turn the view to wherever the swing shows best (from the side, from above, from behind), and
   draw **one stroke** along the racket head.
3. A stroke drawn on the screen is flat, but the racket's head can't be anywhere: it's always a racket's
   length from the hand. So each point of the stroke is placed where it meets that **reach sphere**
   round the hand, at its frame (the side of the sphere facing you). That gives the head a real 3D
   place, depth included, which the video alone can't.
4. Each point of the stroke goes to its frame by where it lies along the trail (the frames in order),
   and becomes a head set by hand there: the racket points from the hand to it.
5. Draw again from another angle to put a stretch right; the newer stroke wins where they overlap.
6. **The face**: at a few frames (contact, the drop), turn the racket about its handle with a ring
   round it, to set which way the strings face. The solver turns it smoothly between.
7. The solver does the rest, as above: the choices nearest your stroke and keys are taken, the wrong
   ones dropped, the missing ones filled.

The video stays beside it, the frame shown matching, so you draw what you see.

## 4. The ball (later)

Click the ball in a few frames; its path between is a throw (gravity, a little air drag), worked out
from those clicks. The bounce and the contact frame are marked by hand. 3D: from its size in the
picture and where it bounces on the court.

## 5. Labels for training

Every mark is kept with the video (`<video>.racket.json`), apart from what the finder found:

| Kept | How much to trust it |
|---|---|
| Your marks (choice, wrong, added head) | A strong label |
| What the solver chose around them | A weaker label, marked so |
| The finder's own guesses | Not a label |

Then:

- **Export labels**: one file per clip, for training (frame, picture points, the 3D choice, who set it).
- **Test clips**: a few clips are marked and never trained on, so we can measure the model honestly.
- **Least sure first**: Fix mode sends you to the frames the solver is least sure of, so your time goes
  where it matters.

## 6. The hand: wrist, forearm and fingers (later, once the racket is right)

When the racket is right, the hand has to hold it right. Already in the app: the grip (Eastern,
Continental, Semi-Western, Western), the trigger finger, choking up, the thumb along the handle, each
finger joint set by hand, and the wrist turned to follow the racket set by hand.

Still to do:

- **Wrist deviation** (towards the thumb or the little finger) and **bend** (back or forward), seen
  and set at each moment, with limits a real wrist has.
- **Forearm turn** (pronation, supination) kept apart from the wrist, so the hand doesn't twist
  where the arm should.
- **Your own grips**: a grip made from the hand as you set it (how far round the handle, how the
  fingers sit, how high), saved by name and chosen like the four standard ones. A grip change during
  the point (Continental to serve, Semi-Western to hit): see *Hands on the racket* above.
- **Fingers as labels**: the finger and wrist corrections kept as labels for the hand model, like the
  racket's.

### Hands on the racket (planned, decided 10 December 2026)

As few marks as possible: the other hand seldom moves on the racket, and a grip change has a start and
an end.

- **Grip changes (next, after the court).** Mark two frames: where the change starts (still the old grip) and where it ends
  (the new grip). The app works out the change between them: the hand turning round the handle, the
  fingers opening a little and closing again. Nothing is marked in between. Shown as a bar on the
  timeline, coloured by grip, with the change as a fade between the two.
- **The other hand on the racket (supporting it at the throat): built.** In Edit on video's bar,
  ✋ *Takes it here* and ✋̸ *Lets go here* mark from when to when it's on the racket; a strip over the
  bar shows the stretches (orange) and the frame (white), click or drag to go there. With nothing
  marked yet, *Lets go here* means on from the clip's start till here. Where it holds and how the hand
  is turned against the racket are taken once, from the body at the stretch's first frame, and kept as
  the racket moves: the arm reaches, the hand rides with the racket, eased on and off over 0.12 s at
  each end. Fix's **Other hand** section lists the stretches: click the times to go to the start; the
  fingers' shape (Cupped by default; Flat, Pinch, Fist, Spread, Point, Thumb up, Rest: the hand shapes
  the app has, ones made for a racket later); where on the racket (as the wrist was at the start,
  Throat, Bottom of the head, Top of the handle, or 2 cm down/up); the bin to take a stretch away.
  Saved with the clip, in exports, undoable. It shows everywhere the 3D does (stage, reels, exports).
- **Two-handed backhand.** The other hand gets its own grip, and is slid along the handle above the
  racket hand, as the racket hand is set now. With both hands on the handle, the handle's line runs
  through both: a strong clue for the racket in the stroke that's hardest to find (later).
- **Who gives way.** The racket as put right stays; the other arm reaches it.
- **A hint.** Where the AI's other wrist comes within a few centimetres of the throat or handle, it's
  likely on the racket: the app can suggest the stretch for you to trim.

## 7. Blender (later)

Blender is for the training pictures (`docs/racket-hand-training.md`, section 4) and for whole-body
pose fixes that Fix mode can't do. A small add-on sends a clip there and back: the video behind the 3D
through the same camera, the body's rig, the racket as a solid in the hand.

## 8. Order

| # | Piece | State |
|---|---|---|
| 1 | Racket marks: choose, wrong, add a head; the solver with marks; unsure frames | now |
| 2 | Fix panel: the frame big with what was seen, keys, the status strip | now |
| 3 | Marks kept with the video | now |
| 4 | Drawing the path in 3D (on the reach sphere), with a 3D trail | done, the face ring too |
| 5 | Export labels; test clips | next |
| 6 | The ball | later |
| 7 | Wrist, forearm, custom grips, fingers as labels | later |
| 8 | Blender round trip | later |

## Editing the body on the video (2D first, then 3D)

- **Edit on video** opens the **2D** view (the video alone); turning it off goes back to the layout
  you had. **Views** has: side by side, stacked, video floating, 3D floating, two 3D views, 2D, 3D.
- The dots start where the AI saw each joint on the picture. Drag only what's wrong. Nothing in 3D
  moves while you edit (**Live 3D** on the editing bar turns a live preview on).
- **Check the body** lists the stretches where the AI likely has a joint wrong: one lost for a
  moment, or one that jumps. Click to go there.
- **Make 3D body** (⌥⇧⌘↩) makes the 3D mannequin alone from your body marks, no racket, so you
  can check the body first. **Make 3D + racket** (⇧⌘↩) then puts the racket in its hand.
- Both finish the body (and racket) on the video if they're waiting, then make the 3D:
  each joint moves only as far as you moved its dot from the AI's (a dot you left alone changes
  nothing); the rest is as the AI had it.
- The racket is always put in the hand. On a body you've set by hand it fits that body: the wrist
  bends within its range, the elbow swings 25° at most, and the racket takes the rest of the turn.
- Joint names sit on dark labels, sharp at any zoom. The Fix and reel panels resize by dragging
  their left edge. The top bar wraps instead of running under the Fix panel.

## Racket alone in 3D

- **Make racket 3D** (Fix panel → Racket alone in 3D) works out the racket's 3D movement from your
  racket on the video alone, the body left out. The racket's known size (68.6 cm, head 34 × 26 cm)
  seen through the video's lens says how far it is from the camera and how it's turned; whether it
  leans towards the camera or away is chosen so the swing turns smoothly (your keys' lean counts).
- The lens: the video's own (iPhone videos say), else the lens that best fits the body, else 26 mm.
- Shown in the panel by itself: the head's path, the grip's, the racket now, the way to the camera.
  Camera / Side / Top, or drag to turn.
- **On the stage** shows the racket's own movement on the 3D stage beside the body, not held: the body
  as the AI had it, the racket where the camera puts it (through the camera fitted to the body). Its
  handle moves and turns it at the frame shown; let go and that frame's set in 3D, drawn on the video
  as the camera shows it (replacing that frame's 2D key), and the frames round it worked out again.
- The racket's head always points out of the body: of the two ways a frame can be read (leaning
  towards the camera or away), the one that turns it back into the body is taken only if nothing else
  fits. A frame far nearer or further than those round it starts again from between them.

## Finish 3D: the whole swing at once (11 December 2026)

Finish 3D no longer lifts each frame to 3D alone and then evens them out. `RacketPath3D.fit` fits one smooth 3D movement to every frame between the first and last 2D key at once (Levenberg-Marquardt over each frame's grip and turn, a banded solve, about 0.1 s for 60 frames):

- your 2D keys count fully; in Follow detected stretches the AI's racket counts a little (0.15); elsewhere nothing is drawn and the smooth movement fills in;
- frames set in 3D are held;
- smoothness: each frame's jolt against its two neighbours (grip and both ways of the racket), eased where the head is fast so contact isn't rounded off;
- a second pass counts blurred non-key frames less.

Afterwards the video's in-betweens are the 3D racket drawn back through the camera, so 2D and 3D agree. On a test swing with keys drawn 2 px off and AI frames 6 px off, the head came back 3 cm from the truth on average (each frame alone: 9 cm), and 18× smoother.

**Blur.** Each pose carries `blur` (0–1): how far the head moves on the picture in a frame against its own length (none below a third). On the stage, with the Blur chip on, a blurred free racket is drawn as seven faint copies spread over the shutter time (up to ¾ of a frame), as a blurred video frame shows it (`FreeRacket.smear` in the engine).

## Animate (11 December 2026)

Animate opens inside the main window, over the 3D, from **Animate…** in Fix mode's Body group. It's built on this stage: the same figures, handle, trail and Finish 3D. Phases 1 (look) and 2 (choose, move, delete and add keys in the dope sheet, with auto refit) are done. The full plan, and what's next, is in [animate-plan.md](animate-plan.md).
