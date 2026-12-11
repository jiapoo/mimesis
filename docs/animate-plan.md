# Animate

Animate is a workspace for designing the racket's and the body's movement by hand, laid out like 3D tools: Blender's dope sheet and graph editor, and Cascadeur's posing and trajectories. It opens inside the main window, over the 3D, and is built on Fix mode's own code: the same stage, figures, racket handle, trail and Finish 3D.

- **Code:** `Packages/MimesisKit/Sources/MimesisKit/AnimateDesk.swift` (macOS, the workspace) and `AnimateData.swift` (what's saved). The stage pane hosts it through `AnimateHost` (`StagePane.animateWorkspace`).
- **Availability:** Debug builds only for now, like Fix mode.

---

## How to use it

### Open and close
1. Open a project, go to 3D, and start **Fix** on the clip.
2. Draw your 2D keys and press **Finish 3D**, so the racket has its 3D movement.
3. In the Fix panel's **Body** group, press **Animate…**.
4. To go back to Fix mode, press **✕**, **Tab**, or **Esc** with no keys chosen.

### The screen

```
┌ toolbar ────────────────────────────────────────────────────────────────────┐
├ outliner ──────┬ viewport ──────────────────────────────┬ inspector ─────────┤
│ Player groups  │ the stage (Free/Front/Side/Top)        │ Key chosen (ease)  │
│ Racket rows    │ or Camera: the video with the 3D       │ Check              │
│ Camera (lens)  │ racket through its lens                │ Racket · Swing     │
│ Layers         │                                        │ Pose · Body        │
├ Dope sheet | Graph ── Swing/Whole clip ── zoom ─────────────────────────────┤
│ ruler with phase flags and blur strip; one row per channel                  │
└─────────────────────────────────────────────────────────────────────────────┘
```

### Looking
- **Views** are in the toolbar or on Blender's number-pad keys:

  | Key | View |
  |---|---|
  | 0 | Camera |
  | 1 | Front |
  | 3 | Side |
  | 7 | Top |
  | 5 | Free |

  Drag the stage to turn round it.
- **Camera** shows your video with the 3D racket drawn through the lens it was worked out with.
  - Your 2D key at the frame shows dashed in yellow.
  - Red ticks show how far each point you drew is from where the 3D racket lands.
  - **Blur**, **Drawn** and **Misses** switch these on and off.
- **Trail:** the racket head's path over the swing.
- **Speed:** colours the trail by how fast the head goes (blue slow, red fast) and rings the frame shown.
- **AI:** the AI's body alone, faint, beside yours.
- **Onion:** the body and racket a few frames before (blue) and after (orange).
- **Play:** Space plays. ← / → step a frame. ↑ / ↓ go to the next or previous key: of the chosen row, or of any row.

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
| ↑ ↓ | Next / previous key |
| 0 1 3 7 5 | Camera, Front, Side, Top, Free |
| I | Add key |
| ⌫ / ⌥I | Delete keys chosen |
| ⌘A | Choose all in the row |
| G | Handle |
| ⌥⌘↩ | Finish 3D |
| ⌥⌘C / ⌥⌘V | Copy / paste a pose |
| Tab, Esc | Back to Fix |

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
- [x] Camera view with misses and blur.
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
- [ ] Decide: replace Fix mode's Keys tabs with the dope sheet, or keep both.
- [ ] Release builds: Animate outside DEBUG, once Fix mode ships.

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
