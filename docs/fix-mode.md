# Fix mode: correcting the racket (and later the hand) by hand

Our racket finder is right in most frames, but not all. Fix mode lets you correct it quickly inside
Mimesis, on the video and the 3D together. Each correction:

1. fixes that clip straight away (the 3D, the reel, StroMotion all use it), and
2. is kept as a **label**: a right answer the racket model can be trained and tested on
   (`docs/racket-hand-training.md`).

Fix mode is a tool for us, not for customers: it's in debug builds only, like the Adjust chip.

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

## 3. Drawing the racket's path (next)

For a swing that's mostly blur, clicking frame by frame is slow. Instead:

1. StroMotion shows the swing as a row of frozen frames.
2. You draw **one stroke** along the racket head through them.
3. Each point of the stroke is matched to its frame by where it lies between the frozen frames, and
   becomes an added head for that frame.
4. The solver does the rest, as above.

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
  the point (Continental to serve, Semi-Western to hit) set at a moment.
- **Fingers as labels**: the finger and wrist corrections kept as labels for the hand model, like the
  racket's.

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
| 4 | Drawing the path over StroMotion | next |
| 5 | Export labels; test clips | next |
| 6 | The ball | later |
| 7 | Wrist, forearm, custom grips, fingers as labels | later |
| 8 | Blender round trip | later |
