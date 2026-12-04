# Training Mimesis to see every finger, both elbows and the racket

A plan for someone who has never trained a model. It covers what training is, what we'll build,
what you need to prepare, what I do, and what you do.

**The goal:** read, on both arms and in every frame, accurately enough to coach from:
- every finger joint,
- the wrist's bend and twist,
- the forearm's turn,
- the elbow's place and angle,
- and the racket.

In tennis these are the stroke: the grip, the wrist laid back, the elbow's bend and how far it
leads, the forearm turning over, the other arm's pull. General body models are weakest exactly
there. Arms and hands are small, fast, blurred and often hidden behind the body. So they are this
model's main job, not extras to the racket.

---

## 1. Training, in plain words

A model is a program whose behaviour isn't written by hand. Instead it is **learned from
examples**:

1. We show it a picture (for example, a crop around the hand and racket).
2. It guesses the answer (where the racket's points are, how the wrist is bent).
3. We compare the guess with the right answer (the **label**) and nudge its millions of numbers
   (the **weights**) so the next guess is a bit better.
4. We repeat this over hundreds of thousands of pictures, many times over. Each full pass is an
   **epoch**.

What it learns is only as good as its examples:

- **Labels must be right.** A model learns its labels' mistakes too.
- **Examples must look like what it will meet.** A model trained on clean studio pictures fails on
  a blurry phone video.
- **It must be tested on pictures it never trained on.** Otherwise we only know it memorised.

The hard part is getting many correctly labelled pictures. Nobody can label by hand where the
fingers are, how the wrist bends and how the racket turns in 3D for 200,000 blurred frames.
So we **render** them: we build a 3D player, hand and racket in Blender, pose them, and take
pictures. Since we built the scene, we know every answer exactly. That's called **synthetic
data**.

Then we check it on **real** frames from your videos, which you label in Mimesis.

### Words you'll see

| Word | Meaning |
|---|---|
| Model / network | The learned program. Ours will be about 30 MB. |
| Weights | The numbers the model learns. Saved as a file (`.pth`), then converted for Apple devices (`.mlpackage`, Core ML). |
| Label | The right answer for one picture. |
| Keypoint | A labelled point: a fingertip, the racket's butt. |
| Synthetic data | Pictures rendered from 3D scenes, with exact labels. |
| Domain gap | How different rendered pictures look from real ones. The main risk. |
| Training set / test set | Pictures it learns from / pictures kept back to check it honestly. |
| Epoch | One pass over the whole training set. |
| Fine-tuning | Training a bit more on a smaller, more specific set (real frames). |
| GPU | The chip that trains models fast. Your Mac has one; rented ones are faster. |
| Inference | Using the trained model (what the app does). |

---

## 2. What we're building

```
 your video (full resolution) ──► find the person, the racket, each hand
                     │
        ┌────────────┴──────────────┐
        ▼                           ▼
  ARMS CROP (384 × 384)       HAND CROPS (256 × 256 each, cut
  both shoulders, elbows,     from the full-resolution frame,
  hands, and the racket       so the fingers keep every pixel)
        │                           │
        ▼                           ▼
 ┌──────────── NEW MODEL (two heads, trained together) ─────────────┐
 │ arms:   shoulders, elbows, wrists: 2D points + depth;            │
 │         elbow angle; forearm turn (pronation/supination)         │
 │ racket: 12 points, its 3D turn, toward/away, the strings' turn   │
 │ each hand (both, always): 21 points + depth, wrist bend & twist, │
 │         every finger joint's curl, grip type (dominant),         │
 │         on the racket or not, and where (other hand)             │
 └──────────────────────────────────────────────────────────────────┘
                     │
                     ▼
 engine (apple-motion): over the whole swing, fits one 3D body to
 it all: arms of fixed length, joints within their range, hands on
 the racket where they hold it. Then it sets the 3D figure.
```

The arms crop sees the whole arm, so it can tell where the elbow is even when it's blurred. The
hand crops see the fingers in close-up. The engine then makes them agree with one body of fixed
bone lengths, moving as a body can.

### Why one network for the arms, the racket and both hands

They explain each other:

- **The grip links the hand's turn and the strings' face.** Read one well and the other follows.
- **The racket shows where the hands must be.** When the hand is a blurred fist, the racket still
  shows where it is.
- **The other hand on the throat** pins the racket and that arm together before the swing.

A model that sees them together learns these links. Separate models can't.

### Its outputs map onto what the app already has

| Model output | Already in the app as |
|---|---|
| Racket 3D turn | `RacketKey` (racket moments) |
| Elbows, shoulders, wrists | the 3D body's joints, corrected (section 3) |
| Elbow angle, forearm turn | the arm joints' turns (`JointEdits`); the elbow reading in the 3D view |
| Wrist bend / twist | the hand joint's turn (`JointEdits`) |
| Finger curls (both hands) | `FingerBend` per finger joint |
| Grip type | `GripStyle` (Continental … Western) |
| Other hand on the throat | new: drives the other arm (section 3) |

### How good is good enough

These are the targets, measured on real frames the model never trained on (section 6):

| What | Target |
|---|---|
| Elbow angle | within 5° on average |
| Elbow place | within 3 cm |
| Forearm turn | within 10° |
| Wrist bend and twist | within 8° |
| Finger joints (curl) | within 10° where the finger can be seen; sensible (from the grip) where it can't |
| Grip type | right 9 times in 10 |
| Racket direction / face | within 5° / 10° |
| Toward or away | right 19 times in 20 |

For comparison, today's GEM-X elbows are often 10–20° off, and the fingers aren't read at all.

---

## 3. The other hand, and the elbows

Before the swing the other hand holds the racket, usually at the throat. It stays there through
the ready position and the unit turn, then lets go and stretches out. For a two-handed backhand,
both hands stay on the handle all the way through.

This matters for the **elbows**. A 3D body model guesses each elbow from the picture, and elbows
are often off: an arm seen end-on, or behind the body. But an arm is a chain, shoulder → elbow →
hand, with fixed lengths:

- **Know where the shoulder is and where the hand must be,** and the elbow can only be on one
  small circle.
- **Of that circle, take the point that matches the elbow seen** in the picture (and nearest
  GEM-X's elbow).

That's **inverse kinematics (IK)**, the same thing animators use.

**When a hand is on the racket, we know where that hand must be:**

- **Dominant hand:** at the handle, turned as the grip says. So its elbow can be corrected
  whenever the racket is known.
- **Other hand on the throat:** at the racket's throat, which RacketVision already finds (its
  "bottom" point). So the other elbow can be corrected through the whole ready position and
  unit turn.
- **Two-handed backhand:** both hands on the handle, one above the other. Both elbows.

### Elbows: seen, then checked

The trained model reads each elbow directly from the arms crop: its place, its depth and its
angle. Then the engine checks it against the hands:
- **A hand that holds the racket** must be where the racket puts it.
- **Bone lengths are fixed,** and an elbow bends only one way, up to about 150°.
- **Over the swing it moves smoothly.**

The model is the eyes; the geometry rules out what a body can't do. Both together are what make
elbows reliable.

### Both hands on the racket, fingers and all

Two hands on one racket is a closed loop:

> shoulder → elbow → hand → **racket** → hand → elbow → shoulder

Everything in it has to fit at once. Fitting each part separately never quite fits. It's done in
three ideas.

**1. A hand on a handle has very few free choices.** Once a hand holds a rigid handle, it can only:
- **slide** along it (where on the handle, in cm from the butt),
- **turn** round it (which bevel the knuckle sits on: that's the grip),
- and close.

The fingers then follow: each finger joint closes until it touches the handle. The engine already
does this when it shows a grip. So a holding hand isn't 20+ finger angles to guess. It's two
numbers per hand (slide, turn), and the fingers come out right by touching. For the other hand
cradling the throat, the same holds with an open hand: palm and fingers resting against the
throat, not wrapped.

**2. Solve the loop as one.** Per frame, the unknowns are:
- the racket's place and turn,
- each holding hand's slide and turn,
- each arm's shoulder, elbow and wrist angles.

They're chosen together to best match everything seen (racket points, both hands' points,
elbows), while keeping to rules a body can't break:
- **Contact:** fingers touch the handle and don't go into it.
- **Order on the handle:** on a two-handed backhand the dominant hand is at the butt and the other
  directly above it, touching but not overlapping.
- **Fixed bone lengths; joints within their ranges.**
- **Smooth over time.** Each frame starts from the last.

This is a standard optimisation (the same kind animators' IK and motion-capture clean-up use).
It runs in milliseconds per frame.

**3. The model learns the same few numbers.** Because the training pictures are rendered, every
picture knows each hand's contact (on the handle, on the throat, or free), its slide and its turn.
So the model predicts those directly, even when the fingers are hidden behind the handle or the
other hand. That's the usual case for two hands. The rendered poses are themselves made with the
same loop solver, so every training picture is a grip a real body can make.

**Letting go.** Each hand has a contact on/off that the model reads. When the other hand lets go
of the throat in the take-back, its contact turns off. The loop opens and that arm moves freely,
eased over a few frames so nothing jumps.

### Part of it needs no training

The geometry check can come first. It can be done **now**, as a first step, with what we already have:

1. **Detect "the other hand is on the racket".** Its wrist (from Apple Vision's body points) is
   within a few centimetres of the racket's throat or handle, for several frames in a row.
2. **While it is, put that hand at the throat** (or on the handle above the other hand).
3. **Fix both arms' elbows by IK,** keeping the shoulders and the upper body as GEM-X has them.
4. **When the hand lets go, ease back** to GEM-X's own arm over a few frames, so nothing jumps.

The trained model makes it better later. It will say directly which hand touches the racket and
where, even when the wrist is blurred or hidden.

---

## 4. The synthetic pictures (Blender)

All of this is licence-clean, so the trained model can ship in the app.

| Piece | Source | Licence |
|---|---|---|
| Blender (the 3D program) | blender.org | GPL. It doesn't affect what we render: renders are ours. |
| Racket | built by our own script: shape, size, paint, strings, logos, dampener, grip tape | ours |
| Body, arms, hands | MPFB2 (the MakeHuman add-on for Blender): rigged bodies with fingers | CC0 (free for anything) |
| Grips | our engine's grip math (how fingers close round the handle), per grip type, both hands, two-handed | ours |
| Swings | GEM-X 3D movements from your own clips; wrists and fingers drawn at random within real ranges | ours |
| Skies / lighting | Poly Haven HDRIs | CC0 |
| Backgrounds | frames from your videos; RacketVision's dataset | yours / MIT |

**Not to use**, because their licences are non-commercial or research-only:
- SMPL, MANO, AMASS (the usual body and hand models).
- FreiHAND, InterHand, HO-3D (the usual real-hand datasets).
- RacketVision's trained weights (no licence stated). Our own model replaces them.

### What varies from picture to picture

So the model doesn't learn one look:

- **Racket:** shape, colours, string patterns.
- **Player:** skin tone, build, wristbands, sleeves.
- **Grip:** type, how far up the handle, trigger finger, firm or relaxed.
- **Other hand:** on the throat, on the handle, or free, in many poses.
- **Swing:** ready position, take-back, forward swing, contact, follow-through; forehand,
  backhand (one- and two-handed), serve.
- **Camera:** 5–25 m away, any side, 1–4 m high, phone-wide to broadcast zoom.
- **Video look:** motion blur at each frame's real speed (the head reaches 40 m/s), shutter
  1/60–1/2000 s, rolling-shutter bend, focus blur, noise, H.264 compression, small hands
  (20–80 px).
- **Light:** sunny, cloudy, indoor, night lights.

### Exact labels written with each picture

- Racket: 12 keypoints (2D, plus whether each can be seen), its 3D turn and place.
- Both hands: 21 keypoints each (2D and depth); wrist bend and twist; each finger joint's curl;
  grip type; which hand touches the racket, and where.
- Both arms: shoulders, elbows, wrists (2D, depth, and whether each can be seen); elbow angle;
  forearm turn.

The arms vary as widely as the hands: elbows from straight to fully bent, the forearm fully
turned both ways, elbows behind the body, in front of it, and pointing at the camera (the hardest
case, which general models get most wrong).
- Masks (racket, strings, each hand) and depth per pixel.

### Amount

About **200,000 crops**, rendered in batches:
- **Rendering time:** about 1–2 days on your Mac. It can run overnight.
- **Disk:** about 10–20 GB on /Volumes/APPS (outside git).

---

## 5. Training

Steps:

1. **Small run on your Mac** (hours). Checks that everything is wired right and the model learns
   at all.
2. **Full run** (about 100 epochs over 200k crops). Either:
   - **On your Mac:** about 3–6 days, with the Mac busy. Free.
   - **On a rented GPU** (an A100 from RunPod, Lambda or similar): about 1 day, roughly
     $30–60. You'd make the account and add payment yourself; I can't do that part.
3. **Fine-tune** on real racket points (RacketVision's dataset) mixed in.
4. **Test** on your ~200 labelled real frames (section 6). We get numbers: how far off the
   points are, how often toward/away is right, the face's angle error, the wrist's angle error,
   and how often "on the racket" is right.
5. **Convert to Core ML** and put it in the engine. Then measure on your clips the same way
   we've measured RacketVision.

The training code builds on the setup we already have (mmpose, the `racketvision` Python
environment) and the same design as RacketVision's model (RTMPose-M), starting from
Apache-2.0 ImageNet weights.

---

## 6. What you need to prepare

### Now

1. **Say yes to the downloads** (about 3.5 GB in all):
   - Blender 4.x, about 400 MB, from blender.org.
   - The MPFB2 add-on and its CC0 assets, about 1 GB.
   - A few Poly Haven skies, about 2 GB.
2. **Keep about 50 GB free on /Volumes/APPS.** There's about 196 GB free now.

### Videos, over the next week or two

The more varied, the better the model on real video. Use footage you own or have the rights to.

| What | How many | Why |
|---|---|---|
| Your own strokes, filmed on a phone | 20–40 clips, 5–15 s each | the real look the model must work on |
| Forehands, backhands, serves | some of each | different grips and hand positions |
| Two-handed backhands | 5–10 | both hands on the handle |
| Different sides: side-on, from behind, three-quarter | mix | the camera varies in real use |
| Different light: sun, shade, indoor, evening | mix | |
| 60 fps or more, 1080p or more | as you can | sharper hands and racket |
| Right-handed players too | a few | Mimesis users are both |

The GEM-X movements from these clips also become the swings in the rendered scenes.

### The real 3D truth: film with 2–3 phones at once (one session, about 1 hour)

To know that the elbows and fingers are *really* right, we need real frames where we know the true
3D answer. Labelling one picture by hand can't give depth. But **two or three cameras filming the
same stroke at once** can: a point seen from two places has only one possible place in 3D. This is
**triangulation**, the way motion-capture studios work.

What you need:
- **2–3 phones** (any iPhones; borrowed is fine) and a tripod or stand for each.
- **A printed checkerboard**: [calibration-board-a3.pdf](calibration-board-a3.pdf), a ChArUco
  board (10 × 7 squares of 40 mm, with codes in the white squares, so it's found even when part of
  it is hidden or tilted). It lets me work out exactly where each camera stands and how its lens
  bends the picture.
  - Print it on **A3 at 100% / "actual size"** (not "fit to page"), on matte paper.
  - Check with a ruler: one square is **40 mm**, the line at the bottom **400 mm**. If not, tell
    me the real size; it still works if I know it.
  - Glue it **flat** onto foam board or stiff card. A bent board gives wrong 3D.
  - Optional: the racket can do this job too, but a board is more exact.
- **A helper** to start the recording, or start them all and clap once on camera (the clap lines
  the videos up in time).

How to film:
1. Put the phones around the hitting area at about 90° apart: for example side-on, from behind,
   and three-quarter front. 3–6 m away, at chest height, all at 60 fps or more, 4K if they can.
2. Start all of them, clap once where all can see.
3. Hold the checkerboard up and turn it slowly for 10 seconds, where all can see it.
4. Hit about 20 forehands, 20 backhands and 10 serves, at normal speed.
5. Also, close to one phone (1–2 m): 10 slow shadow swings, so the fingers show clearly.

From this I compute true 3D elbows, wrists and (in the close shots) finger joints. Then I check
the model, and GEM-X too, against them. This is the most valuable thing you can prepare.

### Test frames, later (1–2 hours of your time, spread out)

About **200 real frames**, from single-phone clips **not** used for anything else. These check the
model on ordinary videos, like the ones Mimesis users film. In each, set in the Adjust panel:
- the racket,
- both elbows,
- the dominant wrist and fingers,
- whether the other hand is on the racket, and where.

The multi-phone session checks depth; these check variety.

I'll pick frames that cover the swing evenly and tell you which ones. This is the only honest
test that the model works on real video, so it's worth the care. We'll need a small change to
Adjust first, to mark "the other hand holds the racket here".

### Decisions you'll make along the way

- After step 1: do the first renders look like your video? (I'll show them side by side.)
- Train on your Mac (slow, free) or a rented GPU (fast, about $30–60)?
- Which strokes come first? I'd start with forehand and backhand, then the serve.

---

## 7. Who does what

| Step | I do | You do | Time |
|---|---|---|---|
| 0 | Other hand on the throat → elbows corrected by IK, with what we have now | check it in the app | 2–3 days |
| 1 | Install Blender and MPFB2; script the racket; render 50, side by side with your clip | approve downloads; judge the look | 1–2 days |
| 2 | Bodies; both arms through their full range; both hands' grips and free poses; other hand on throat/handle; swings from GEM-X | send clips; film the multi-phone session | 3–4 days |
| 3 | Camera, blur, compression, backgrounds, labels | — | 2 days |
| 4 | Render 200k–300k crops (arms crops and hand crops) | leave the Mac on overnight | 2–3 days |
| 5 | True 3D from the multi-phone session; training code, small run, then full run | label ~200 test frames; choose Mac or GPU | 4–7 days |
| 6 | Core ML, into the engine (with the whole-body fit), measured against the true 3D | try it in the app | 3–4 days |

That's about **4–5 weeks** in all. Steps 1–3 decide whether it works: if the renders don't look
like your video, the model won't carry over. So I'll stop after step 1 and show you.

---

## 8. What can go wrong, and what we'd do

| Risk | Sign | Fix |
|---|---|---|
| Renders don't look real enough (domain gap) | good on renders, poor on your frames | more realistic blur and compression; more real backgrounds; fine-tune on real frames you label |
| Hands too small or blurred in real video | finger points jump around | lean on the racket and the grip (the fingers follow the grip); film at higher resolution or fps |
| Fingers hidden behind the handle or the other hand | a finger's points unsure | the model also says how sure; where it isn't, the curl comes from the grip and the frames either side |
| Elbow pointing at the camera | its depth unsure in one view | the arm's fixed lengths and the hand's place settle it; the multi-phone truth shows how often it's wrong |
| Toward/away still ambiguous in a single frame | flips in some frames | the second stage, which looks at ±5 frames; the engine's whole-swing choice stays |
| Training too slow on the Mac | days per run | rent a GPU for the full run |
| Wrong labels from a bug in the render scripts | strange, consistent errors | I check each batch by drawing labels over renders before training |

---

## 9. Where things will live

- **Render and training scripts:** `apple-motion/Tools/synth/` (in git, beside the other model
  tools).
- **Renders, datasets, trained weights:** `/Volumes/APPS/work/synth-data/` (not in git).
- **The finished Core ML model:** shipped with the engine, like `RacketFinder` and
  `RacketPoints`.
