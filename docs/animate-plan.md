# Animate

Animate is for designing the racket's and the body's movement by hand, laid out like 3D tools: Blender's dope sheet and graph editor, and Cascadeur's posing and trajectories. It isn't a window of its own: it's part of Fix mode, on the same 3D stage and views, built on Fix's own code (the same stage, figures, racket handle, trail and Finish 3D).

- **Code:** `Packages/MimesisKit/Sources/MimesisKit/AnimateDesk.swift` (macOS: `AnimateDock`, the timeline; `AnimateSide`, the inspector) and `AnimateData.swift` (what's saved). The stage pane lends them what they need through `AnimateHost` (`StagePane.animateHost`, `fixDock`).
- **Availability:** Debug builds only for now, like Fix mode.

---

## How to use it

### The layout

Fix mode is Animate mode: one mode, on the 3D stage and its views.

```
┌ top bar: … A | B | Overlay | 3D | Views ────────────────────────────────────┐
├ stage bar: Front Side Behind Top ¾ … Mannequin Reel Again Racket Fix ───────┤
├ Body (left) ─┬ the 3D stage (as the Views show it) ─────┬ Fix (right) ───────┤
│ joints' tree │                                          │ steps · Detected · │
│ hands        │  path, its spots to click, the gizmo     │ key chosen ·       │
│ smoothing    │                                          │ checks · racket ·  │
│ marks        │                                          │ swing · pose ·     │
│              │                                          │ other hand         │
├ ◧ │ Righty View Look │ Gizmo Own-3D Edit-on-video Blur Find-racket │ ⏮◀▶▶⏭ f · s │ Phases Auto-key AI Onion Keying … status │ ◨ ┤
├ Dope sheet | Graph ── Swing/Whole clip ── zoom ── legend ───────────────────┤
└─────────────────────────────────────────────────────────────────────────────┘
```

- **3D** (top bar) turns the 3D on; **Views** beside it sets how the video and the 3D share the space (side by side, stacked, video floating, 3D floating, two 3D views, 2D alone, 3D alone).
- **Fix** (stage bar) opens the mode. The stage and its views stay as they are. ✕ at the top of the right panel leaves it.
- **Mannequin** opens the mannequin's look in a panel down the left of the stage, clear of the bodies.
- **Racket** (stage bar, beside Fix): the racket shown or not.
- **The bar over the timeline:**
  - **◧** (left end) and **◨** (right end): hide or show the body panel and the Fix panel. Each panel's ✕ hides it too (Fix is left by the Fix button on the stage bar).
  - **Righty / Lefty**, **View**, **Look:** each opens a popover: Player and grip; the View (the path: None, Near, Swing, Whole, coloured by speed by default; its stretch; what shows); the racket's look.
  - **Gizmo** (H): the handles to edit what's chosen. **Own 3D** is what's drawn: the racket's own 3D, free of the body. With both on, the gizmo sits on that racket. **Double-click an axis** (its arrow or arc) to turn the racket half a turn about it.
  - **Edit on video:** put the racket right on the video where it's shown; the layout stays (with the 3D alone, the video floats over it while editing).
  - **Blur:** the racket's motion blur. **Find racket**, then playing, then Animate's tools.
- **Left panel:** the body, every joint (the tree), the hands, smoothing and the marks.
- **Right panel:** **Racket / Body** at the top: what the gizmo and clicks take. Racket: the racket's own 3D. Body: the joints show as dots (even with Own 3D on); click one to choose it. Then the steps, **Detected**; then Animate's key chosen, checks, racket, swing, pose and other hand.
- **The floating panel** (bottom right of the stage): the racket's numbers (Up, Round, Face; the handle's way off the hand in cm; whether there's a 3D key here), or the chosen joint's (Bend, Side, Twist from as found; how bent the elbow or knee is). The pencil switches to typing numbers (a key at the frame shown). Racket: **Flip 180°** about Across, Along or Face. Joint: **Straight** (the elbow or knee in line), **↺ ↻** (the elbow or knee swung 10° round the shoulder-to-wrist line, the hand left where it is), and **Pins** for each hand and foot.
- **Detected:** labelled rows. **Racket:** Finish 2D, Finish 3D, and ⋯ (clear 2D, clear 3D). **Face:** the four ways the racket's face can be at this frame (towards or away, as seen or turned over; • the AI saw it), click (or 1–4) to mark one. **Body:** **Finish** (a smooth movement through the body's keys: one curve through them, each as set), Make 3D + racket, Clear. **Path:** the spots to edit at, and **Edit here**.
- **Keys:** three kinds, each on its own: 2D racket (drawn on the video), 3D racket (set in 3D), body (joints). Working anything out only goes between keys of its own kind, and never changes a key.
  - A 2D key set (or let go of after a drag) is brought into 3D at once: its 3D key there, the racket turned as drawn, its handle at the hand's grip.
  - A 3D key set is drawn back on the video: the 2D key there gets its head and turn; the handle stays where it was drawn.
- **The path** (View › Path): the top of the racket's head (as on the video), on its own 3D, over the stretch chosen, coloured by how fast it goes; your keys marked on it (yellow dots your 2D keys, cyan diamonds frames set in 3D); click a mark to edit the racket there.
- **Finish 3D:** the racket's own 3D at every frame through its 3D keys alone, each just as set. A 2D key with no 3D key yet is brought in first. Between keys: one smooth curve of turns, never the long way round, and the racket's two faces taken as the same (turned half over about its length it looks the same), so it never flips and its face turns as little as it can. The handle goes with the hand's grip (where the body holds a racket), each key's own way off the hand carried between. It no longer touches the 2D. The mannequin is only read. Quick, so a key set in 3D remakes it at once.
- Drag the line above the timeline to give it more room or less; drag the body panel's edge to size it.

### Looking
- The stage's own view buttons (Front, Side, Behind, Top, ¾), dragging to turn round, and the Views in the top bar.
- **Path** (bar › View): the racket head's path, on its own 3D when that's shown, coloured by speed (blue slow, red fast) unless turned off there. The frame shown is ringed.
- **AI**: the AI's body alone, faint, beside yours.
- **Onion**: the body and racket a few frames before (blue) and after (orange).
- **Play:** Space plays. ← / → step a frame. ⌥↑ / ⌥↓ go to the next or previous key: of the chosen row, or of any row (↑ / ↓ step the Detected list). While editing on the video, its own keys step its frames.

### The dope sheet
Each row is a channel; the marks show where each key came from:

| Mark | Meaning |
|---|---|
| ● | 2D key drawn on the video |
| ○ | Hidden 2D key |
| ✕ | No racket at this frame |
| ◆ | Racket set in 3D |
| ◆ cyan | Body turned by hand |
| ◇ | Body made by Make 3D + racket |
| · | AI detection |
| ⚠ | Check |

- **3D movement** shows Finish 3D's frames as a bar, orange where the video is blurred.
- **Under a key:** `^` means it's Sharp, `—` means Hold.
- **Ruler flags** mark the phases (Ready · Take-back · Drop · Contact · Finish).
- **Choosing keys:**
  - click a key;
  - **Shift- or ⌘-click** to add or take away;
  - **Shift-drag** a box;
  - **⌘A** for all keys in the chosen row;
  - **Esc** to let go.
- **Click a row's name** to choose that row.
- **Move:** drag the chosen keys. They snap to frames and never land on a key of their kind. A 2D key moves exactly as you drew it; only its time changes.
- **Delete:** **⌫** or **⌥I**. The AI's dots and the checks can't be deleted.
- **Add (I):** adds a key at the frame shown.
  - **Set in 3D / 3D movement row:** pins the racket where it is now (◆).
  - **Body row:** keys that group's joints as they are now, in your own layer.
  - **No row chosen:** keys everything in **Keying** (toolbar).
- **Swing / Whole clip** and the zoom slider set how much of the clip you see.
- **Drag empty space** to scrub.

### The graph
- **Choose a curve** on the left:
  - head speed;
  - grip height, across or depth;
  - shaft pitch or yaw;
  - face roll.
- **Drag a point up or down** to set that frame in 3D (◆) with only that value changed. The swing is worked out again around it.
- **Drag sideways** to scrub.
- Head speed only reads; it can't be dragged.
- **What else is drawn:** ◆ marks frames set in 3D, orange bands show blur, and lines mark the phases (red for contact).

### The racket in 3D
- **Handle** (or **G**) puts the handle on the racket at the frame shown: arrows move it, arcs turn it. Letting go sets that frame in 3D.
- **Finish 3D** (⌥⌘↩) works out the whole swing again. With **Auto refit** on, it runs by itself after you change racket keys.
- **Ease** (inspector, with a key chosen):

  | Ease | Effect |
  |---|---|
  | Smooth | the default |
  | Sharp | lets the path turn a corner at this key |
  | Hold | 3D keys only: keeps the racket still until the next key |

- **Contact** (inspector, Swing section):
  - **Contact here** marks the hit at this frame. Smoothing lets go around it, so contact isn't rounded off.
  - **Fastest** puts it back on the head's fastest frame.
  - You can also drag the red **Contact** flag on the ruler.

### Phases
- **Phases** (toolbar) jumps to a phase, or loops the playback between two of them, for example Drop → Contact.
- Drag any flag on the ruler to move that phase.
- **Phases worked out again** forgets the ones you moved.
- **How phases are worked out:**
  - Contact is the fastest frame.
  - Drop is the head's lowest point before contact.
  - Take-back is the head's furthest point from contact before the drop.
  - Ready and Finish are the ends of the 3D.

### Posing the body
- **Pose** (inspector):
  - choose a joint;
  - drag **Turn X / Y / Z**; the joint turns live and is keyed at this frame in your own layer (a layer called "Animate" is made if you have none);
  - the slider goes back to 0 when you let go, and the turn is kept.
- **Auto key** (toolbar): on, every pose drag keys at once. Off, the turn is only a preview at this frame; **Add key** (I) keeps it, and moving to another frame drops it.
- **Mirror pose (left ↔ right)** swaps your turns at this frame from one side of the body to the other, mirrored, so a right-hander's pose fits a left-hander.
- **Take this joint's key out** removes its key at this frame.
- **Your turns count** (Swing section) blends your layers over the AI's body: 0 shows the AI alone, 1 shows your turns in full. It's saved with the clip.
- **Copy and paste a pose:** **⌥⌘C** copies the Keying set (racket and body groups) at this frame; **⌥⌘V** pastes it as keys at another frame.

### Racket in the hand
- **Join** runs Make 3D + racket: the racket goes in the hand and the arm turns to hold it. **Unjoin** clears that.
- **Held** sets where the racket is in the hand once joined:
  - All through
  - Take-back → Finish
  - Drop → Finish
  - Round contact (±0.1 s)

  Outside that stretch the racket shows its own 3D, free of the hand. The arm keeps the turns Make 3D gave it.
- **Into the hand over X s** eases the racket from its own 3D into the hand (and the arm into its holding turns) over that long at each end of the held stretch, instead of jumping.

### Feet planted
- **Feet planted** (Swing section) keeps the standing foot still on the ground: while a foot is slow and lowest, the whole body is moved so that foot doesn't slide. Saved with the clip; the AI's body itself isn't changed.

### Checks
The **Checks** row and the inspector's **Check** section flag frames where:
- the racket head goes into the court;
- the racket head goes through the body (within 13 cm of the spine) or through the player's head;
- the elbow bends past 25°, or a knee past 35°.

The checks count your turns on top of the AI's body (and the mix).

### Undo and saving
- **⌘Z** undoes each change, with a whole drag as one step.
- Every Animate edit is saved with the project and undoes and redoes with ⌘Z / ⇧⌘Z: keys moved or deleted, 3D keys, refits, poses and mirrors (in your layer), eases, contact, moved phases, the mix, the held stretch and its ease, and Feet planted. The Animate settings go in the racket file as `animate`.
- Only an Auto key preview isn't saved: it's not a key until you add it.

### Keys at a glance

| Key | Does |
|---|---|
| Space | Play / pause |
| ← → | A frame |
| ⌥↑ ⌥↓ | Next / previous key |
| I | Add key |
| ⌫ / ⌥I | Delete keys chosen |
| ⌘A | Choose all in the row |
| G | Handle |
| ⌥⌘↩ | Finish 3D |
| ⌥⌘C / ⌥⌘V | Copy / paste a pose |
| H | Gizmo on / off |
| Esc | Let go of the keys chosen |

---

## Ground rules
- **Your edits are sacred.** 2D keys are moved as drawn, never redrawn or overwritten by the 3D. The AI's body is never changed: every turn by hand lives in a layer on top of it.
- **One source of truth per thing:**

  | Thing | Where it lives |
  |---|---|
  | Racket on the video | `racketDrafts` |
  | Racket set in 3D | `racket3DSet` |
  | Racket's 3D movement | `racket3D` (`RacketPath3D.fit`) |
  | Body | AI + `layers` |
  | Animate's own settings | `animate` (`AnimateData`) |
- **Every button has a tip.**
- **The Keys tabs in Fix mode stay** until you decide.

## Phases

### Phase 1: look ✅
- [x] Workspace: outliner, viewport, inspector, dope sheet, graph.
- [x] Number-pad views.
- [x] ~~Camera view with misses and blur.~~ Dropped when Animate joined the stage (11 Dec 2026): the Views in the top bar show the video beside the 3D.
- [x] Inspector readouts.
- [x] Key marks by source.
- [x] Transport keys.

### Phase 2: edit keys ✅
- [x] Inside the main window, on the Fix stage.
- [x] Choose keys: click, Shift/⌘, box, ⌘A.
- [x] Move, delete, insert.
- [x] Handle.
- [x] Auto refit.
- [x] Undo.

### Phase 3: graph editing ✅
- [x] Curves: head speed, grip x/y/z, shaft pitch/yaw, face roll. Drag a point to set that frame in 3D with only that value changed, then refit.
- [x] Ease per key, fed into `RacketPath3D.fit`:
  - Smooth;
  - Sharp (smoothness ×0.05 at that frame);
  - Hold (that 3D key's frames are fixed until the next key).
- [x] Contact: smoothing eases off around it (×0.15 within ±1.5 frames), and it anchors the phases.

### Phase 4: posing the body ✅ (mostly)
- [x] Joint turn sliders, keyed live in your own layer; take a key out.
- [x] Racket in hand: Join / Unjoin (Make 3D + racket), and the held stretch.
- [x] Your layers' mix (0–1), saved.
- [x] AI ghost figure.
- [x] Copy and paste a pose (body and racket).
- [x] Mirror a pose (left ↔ right): the rig's joints mirror as x, −y, −z.
- [ ] Drag the racket and have the arm follow live: the joint arm-and-racket solve. Join covers the whole clip for now.

### Phase 5: constraints and checks ✅
- [x] Checks: head into the court, head through the body or head, elbow and knee limits. Shown in a dope-sheet row and the inspector.
- [x] Phase ruler: worked out, draggable, go-to and loop.
- [x] Onion skins (±1–4, every 1–5 frames).
- [x] The trail on the stage (Fix's, with your keys).
- [x] Racket in hand as a weight eased from 0 to 1 (Into the hand over X s).
- [x] Feet kept planted by a solve, not just checked.
- [x] Checks that count your turns.
- [x] A trail coloured by speed.

### Phase 6: polish ✅ 
- [x] Keying set: what I and ⌥⌘C take.
- [x] Zoom on the dope sheet and graph.
- [x] Shortcuts: G, ⌥I, Tab, ⌥⌘C / ⌥⌘V.
- [x] Auto key off (preview, then Add key).
- [x] Fix mode's Keys tabs replaced by the dope sheet: Animate is part of Fix, on the same stage (11 Dec 2026).
- [ ] Release builds: Animate outside DEBUG, once Fix mode ships.

## Next: towards a perfect racket and body movement

Beyond the joint arm-and-racket solve, what's missing, most important first for a tennis swing filmed with one camera. The order matters: everything after step 1 is held back by the camera.

### 1. A proper camera, from the court
- Today the lens is guessed and the camera is made from how the body shows; on Alcaraz's forehand the body sits about 67 px off the picture. That's why the racket at the hand (Finish 3D) lands 80 px off your drawings.
- A court has known measurements (baseline, service lines, singles lines, centre mark, net height). Mark a few lines or corners on one frame and work out the lens, where the camera stands and the true scale.
- Then the body and the racket both get their depth and size from the court, not from a guess.
- Done when: the body and the racket land within a few pixels of the video, frame by frame.

### 2. The ball, and contact
- Find the ball in the video (it's small, fast and blurred: a detector, or marks by hand at a few frames) and fit its flight in 3D with gravity.
- Contact is where the ball changes direction: that fixes when it happens and where. The racket's face has to meet the ball there, facing roughly along the ball's way out.
- This pins the hardest part of the swing: the blurred frames round contact, where the drawn keys are least sure.
- Done when: contact time and place come from the ball, and the racket's face meets it.

### 3. Feet on the ground, and balance
- Today Feet planted moves the whole body so the standing foot doesn't slide. Instead: keep each foot on the ground while it's planted by bending the leg (IK), the body staying where it is.
- Work out the body's centre of mass and show it against the feet (the support area): a frame leaning further than it could stand is flagged.
- As in Cascadeur's physics tools: the centre of mass's path should carry its momentum through, not jerk.
- Done when: no foot slides while planted, and the centre of mass stays plausible over the feet.

### 4. The kinetic chain
- A good forehand speeds up in order: hips, then trunk, shoulder, elbow, wrist, and the racket head last, each peaking just after the one before.
- Graph each part's speed on the timeline (the graph tab), mark each one's peak, and flag the chain out of order.
- This catches a racket path that looks smooth but isn't driven by the body.
- Done when: the peaks show in order, and out-of-order ones are flagged in Checks.

### 5. Joint limits and collisions
- Real ranges for each joint: the forearm's turn, the wrist's bend, the shoulder, the spine's twist, as well as the elbow and knees checked today.
- The racket and the arms not going through the body or each other.
- Shown in Checks, and kept by the posing tools (step 6) so a pose can't go past them.

### 6. Posing like Cascadeur (started 11 Dec 2026: pins, IK, elbow direction, Straight; Auto-posing still to do)
- **Pins:** keep a hand or a foot where it is while the rest of the body is posed.
- **IK chains:** drag the wrist and the arm follows, with control over where the elbow points; the same for the legs.
- **Auto-posing:** move a few control points (hands, feet, hips, head) and the rest of the body follows plausibly.
- Switching between turning joints one by one (FK) and dragging an end (IK), per arm and leg.

### 7. Curve editing
- Bezier handles on the graph's keys (ease in and out), not only points.
- Rotation curves that don't flip or wrap (the turns kept continuous).
- Retiming: slide when things happen (a stretch faster or slower) without changing the poses.
- The racket's path edited as a path: drag the head's path on the stage and the frames follow.
- A path for any joint (the wrist, the elbow), not just the racket.

### 8. Checked against the video
- The body and the racket drawn back on the video every frame, with how far each point lands from the picture.
- A confidence for each frame (the AI's, the fit's), shown on the timeline.
- Then it's clear where the 3D is wrong, not just where it looks smooth.

---

## Tests
`AnimateEditTests` checks that:
- moved keys keep their drawing and don't land on others;
- body keys go only into your layer;
- each curve reads back what it set;
- `AnimateData` round-trips through the file;
- the mix eases your turns back to the AI's;
- posing keys your layer, and copy and paste work.

- every Animate edit undoes and redoes;
- mirror swaps sides and the movement mirrors;
- the racket eases into the hand.

`RacketFitTests` covers the whole-swing fit.

## The racket's 3D path, tested on your project
`Tests/MimesisKitTests/ProjectTrajectoryTests.swift` fits your own project's racket as Finish 3D does (your 2D keys, Finish 2D's in-betweens as light guides, no body) and measures it. It runs only when told which project:

```bash
cd Packages/MimesisKit && MIMESIS_PROJECT="/Volumes/APPS/work/tennis reels/3d/alcaraz-right.mimesis" MIMESIS_CONTACT=4.975 MIMESIS_OUT=../../docs/trajectory/alcaraz-right.csv swift test -c release --filter ProjectTrajectoryTests
```

Options: `MIMESIS_VIDEO` (which video), `MIMESIS_CONTACT` (contact time, as set in Animate), `MIMESIS_LENS=1` (tries lenses), `MIMESIS_SMOOTH=1` (tries smoothness), `MIMESIS_OUT` (CSV of every frame).

How the fit treats your keys: they're guides, not measurements. A key the smooth movement can't meet counts less (one 10 px off counts half), the lean you drew is a hint, the racket can't turn faster than 2,500°/s, and depth (the least sure thing in a drawing) is smoothed 4× more than across the picture. Your keys are never changed.

Alcaraz right forehand (142 keys, 353 frames, 26 mm, contact 4.975 s), in `docs/trajectory/`:

| | each frame alone | whole swing |
|---|---|---|
| keys off (mean / p95) | 7.9 / 15.0 px | 8.9 / 22.9 px |
| jolt frame to frame (mean / worst) | 10.8 / 61.6 cm | 2.1 / 30.3 cm |
| depth jump (worst) | 26.6 cm | 14.8 cm |
| lean flips | 0 | 0 |
| fastest turn | 1,187°/s | 1,721°/s (at contact) |
| peak head speed | 23 m/s | 21 m/s (at contact) |
