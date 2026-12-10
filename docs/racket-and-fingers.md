# The racket by hand, and the fingers on the grip

Two questions from 1 December 2026, answered before GEM-X goes into the Mac app. Neither is built yet:
both come after GEM-X.

## 1. Can we place the racket by hand? What tools would it take?

Yes, and it's the surest way to a racket that looks right in 3D. From one camera a racket tilted
towards the camera and one tilted away look almost the same, so the fit from the video
(`Tools/gemx_mac/racket_swing.py` in the engine's repo) matches the picture but often gets the depth
wrong. A person turning the 3D view sees the depth at once.

### How it would work (development builds only)

1. Pick a handful of moments in the stroke: ready, end of the backswing, the racket drop, contact,
   the follow-through. About 5–8 a stroke.
2. At each, in the 3D view, turn the racket in the hand by dragging, and look from Front, Side and Top
   with the video beside it.
3. Mimesis fills the frames between with one smooth swing (the same curve as the whole-swing fit), so
   it can't flip or jump.
4. Where it's still wrong, add another moment there.

### What has to be built

| Piece | What it is | Size |
|---|---|---|
| A turning handle on the racket | Drag to turn the racket about the hand; a twist for the strings' facing | The biggest piece |
| Key moments on the timeline | Marks to jump to, move or delete | Small |
| Filling between them | A smooth curve of turns through the key moments (the engine has what's needed) | Small |
| Keeping it | In the movement inside the project, sealed like the rest | Small |
| Optional, later: fit to the video | Keeps your key moments exactly and lets the video fit the frames between (Python today, so a development tool) | Medium |

About 3–5 sessions for the first four.

### A bonus

Every racket placed by hand is exact 3D from a real video: what a racket model needs to be tested on
(and trained on). Ten or twenty strokes done by hand make a good test set for it.

## 2. How do the fingers grip the racket? Can we adjust them?

Yes. The mannequin has every finger joint (each finger and the thumb in three parts, `LeftHandIndex1`
to `LeftHandIndex3` and so on), so each can be turned.

### Done (engine 0.14.0, 2 December 2026)

The gripping hand's fingers curl together, as a hand closes, until they touch the handle, and the
thumb is fitted round it to close over the first finger, so the handle sits in the ring of thumb and
fingers. The grip sets how much the handle lies along the fingers (Continental most, Western least)
as well as the strings' face. In development builds the grip menu also has: trigger finger, thumb
along the handle, firm or relaxed, and the hand at the butt or 2–4 cm up. Still to do: the other
hand (point 4 below).

### Before

The gripping hand's fingers are closed by set angles, the same for every grip (`BodyCharacter.curl` in
the engine): the fingers wrapped, the little finger tighter, the thumb across. They aren't fitted to
the handle, and the grip chosen (Continental, Eastern, Semi-Western, Western) turns only the racket, not
the hand on it.

### What would make it right

1. **The fingers closed onto the handle.** Each finger's joints turned until its pads touch the
   handle's surface (a 3.2 cm eight-sided handle), so the fingers wrap the handle rather than a set
   angle. Worked out by the engine for every pose, so it holds whatever the wrist does.
2. **A hand shape for each grip.** What changes between grips is where the hand sits round the handle:
   which bevel the base of the first finger and the heel of the hand rest on (Continental bevel 2,
   Eastern 3, Semi-Western 4, Western 5, for a right-hander). So each grip turns the hand round the
   handle by an eighth of a turn a bevel, and the racket's face follows, as a real grip does.
3. **A few settings, not finger-by-finger dragging** (development builds first):
   - the "trigger finger": the first finger spread up the handle, or not;
   - how far up the handle the hand sits (at the butt, or choked up);
   - the thumb: wrapped round, or along the handle;
   - how tight: relaxed between strokes, firm at contact.

   Dragging single finger joints is fiddly and seldom needed; these four cover what a coach looks at.
4. **The other hand** rests half open, or (on a two-handed backhand) holds the handle above the first:
   a later step.

About 2–3 sessions, and it goes with placing the racket by hand: the hand and the racket then always
agree, which they don't today (the hand comes from GEM-X and the racket from the video).

## Set by hand (engine 0.16.0, 2 December 2026, development builds)

The **Adjust** button by the grip menu brings the camera close to the hand and opens a panel:

- **Fingers:** click a joint on the hand (or choose it in the panel) and drag it: the finger bends to
  point at the pointer. Sliders bend and spread it. A finger can't be closed into the handle.
- **Racket:** drag the racket's head to turn it in the hand at the moment shown; each moment set is
  kept, and the racket swings smoothly between them. Twist turns the strings' face; Size makes it
  bigger or smaller at that moment (smoothly between moments; "Same size" gives every moment this one's).
- The racket never goes through the body: where it would, it's turned in the hand the least way out.
- What's set by hand is kept in the project in its own file (`<video>.adjust.json`, sealed); the
  movement found from the video is never changed.
- Shift-drag slides the 3D view without turning it; Front, Side, Behind and Top put it back.
- The Video button hides the videos in 3D.

## The other hand and grip changes (planned)

Grip changes are marked by their start and end frames, the change worked out between; the other hand
is marked on the racket from when to when, its place and fingers set once (the app's hand shapes
first, a set of usual ones later); a two-handed backhand gives the other hand its own grip and place
on the handle. The whole plan: `docs/fix-mode.md`, *Hands on the racket*.

## Order

1. GEM-X in the Mac app (now).
2. Fingers closed onto the handle, a hand shape for each grip (done).
3. The racket by hand.
4. Later: a racket model trained on our own drawn pictures, tested on the rackets placed by hand.

## Setting the body by hand, in layers (engine 0.17.0)

- **Adjust** (development builds) now has four tabs: Body, Fingers, Racket, Look. It works without a grip too (Body only).
- **Body:** click or tap any point (elbow, wrist, knee, head, the hand's middle knuckle for the wrist), then drag it. The joint before it turns, and everything beyond moves with it. Twist ±2°/±10° turns that part about its own length. Each change is set at the moment shown.
- **Layers:** every joint and racket moment goes into the chosen layer. One moment holds for the whole clip; between two, it swings smoothly. Layers stack in order, can be hidden (the eye), duplicated, renamed and deleted. The strip under the layer shows its moments (white for joints, yellow for the racket); click a tick to go there. The movement found from the video is never changed; layers are saved in `<video>.adjust.json` (older files' racket moments become Layer 1).
- **Racket:** drag in *Turn* to turn it in the hand, or in *Move* to move it by itself (up and down only, unless that's switched off). ↑/↓ move it 1 cm. While dragging it can go into the body; when you let go it's pushed out. **Bring the hand** turns the arm and wrist so the hand reaches the racket, and the fingers close on the handle (never into it). **Back in the hand** undoes the move.
- **Look:** frame colour (the body's colour by default), throat, bumper, strings and grip colours. A stencil on the strings says "Mimesis" by default; turn it off, or type your own words and pick their colour.
- **iPhone/iPad:** tap a point to select it. The **Slide** chip makes a drag slide the view (Shift-drag on a Mac). The A/B arrangement button is Mac-only, because iOS arranges by how it's held.
- **Video:** in 3D the video can float over the stage. Drag it by its bar; the dock button puts it back.

## The court (10 December 2026)

Look › Floor › **Court** now has a surface: **Hard** (the usual colours only: blue with lighter blue
round it, dark blue, green with red-brown round it, purple, grey), **Clay** (red, scuffed behind the
baseline) or **Grass** (mown in stripes, worn to the earth behind the baseline). The same in the 3D, a
reel and its video.

**"Mimesis" is painted on the ground** behind the player's baseline, its letters facing the far end of
the court (where a match's camera is, and the Front view). It's a decal on the floor, not raised
letters. Only Mimesis Pro can switch it off (Pro's videos carry no mark); without Pro it's always on.
It sits behind the player's own baseline rather than the far one, because the floor is drawn 16 m
across round the player and the far baseline is 24 m away.
