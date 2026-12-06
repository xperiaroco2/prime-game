# The art critic

How a session asks a critic whether a visible piece is good: a character part, a garment, an animation, a prop, a
level view, a UI screen, an effect. It applies to concepts scored by a fresh critic and to the build review of the
card path (`docs/AGENT_WORKFLOW.md` §7.1, steps 3 and 5), to the art repo's critics, and to the director's look before
forwarding (`.claude/skills/director/SKILL.md`). The lesson behind it: #1789 (the protocol in its
[comment](https://github.com/xperiaroco2/prime-game/issues/1789#issuecomment-7449498076)); the card: #1790.

The engineer, 2026-12-06: "ти йому кидаєш криву кисть і питаєш, чи вона нормально виглядає як кисть персонажа для
класної відеогри, і критик має відповісти що ні, тут є вада". In English: "you show it a crooked hand and ask whether
it looks right as the hand of a character in a great video game, and the critic should answer: no, there is a defect
here."

## Why the old reviews missed what he saw
- The prompt named the known defects ("is X fixed?"), so the critic confirmed the fix and looked no further.
- Dense sheets: up to 22 frames in one 1920 px grid, a hand about 150 px. A crooked thumb is a few pixels there.
- No reference: "does it look good?" with nothing beside it leans lenient.

## The rules
<!-- see #1789 -->
1. **An open question in an art lead's role.** Use the prompt below. It says what the subject is and what it is meant
   to be (from the card, the GDD or the concept), never the defects already known, the last complaint or the fix. A
   check of one fix ("is the hook gone?") is a separate question asked only after the blind pass, never instead of it.
   The kind's questions (below) come after the open question, also for a piece whose own history they describe.
2. **One subject per image, large.** A hand, a join, a cuff, a face, each its own image, the subject at least 512 px
   across, the image at most 1568 px on its long side (a conservative size: some models scale a larger image down
   before they see it). Several
   angles are several images, or two angles of the same subject side by side. Motion goes as strips of 4 to 6 key
   frames (at most 3 columns, each frame at least 512 px wide), never one grid of a whole clip. The whole character at
   game distance is its own subject.
3. **A reference beside it.** The approved concept, an approved earlier build or a reference picture, labelled
   "reference", left of the build, labelled "build"; the critic says what differs and what reads worse. Never an
   intermediate step's picture as the target.
4. **Two or three independent blind critics.** Fresh context each, the same images and prompt, not told about each
   other. Files get neutral names (`i01.png`, `i02.png`, ...) in shuffled order; before and after, old and new, are
   never named. Every finding of any critic is checked by eye in its image: fixed, or dismissed with the reason
   written in the report. A critic of a hand's shape runs on Opus (the dry run below); Sonnet passed the clothes and
   motion crops. A critic gets only its prompt and its folder of copies, never this file's path or `docs/critic/`.
5. **Calibration before a verdict counts.** Each critic's batch carries one or two known-bad crops of the same kind
   from the set below, renamed and shuffled among the real images. A critic that misses a keyed defect gives no
   verdict: change the images (closer, larger, another angle) or the prompt, and run it again. Never argue the miss
   away, and never put one crop's own defect into the prompt: a kind's questions grow only from lessons.
6. **A blind sweep before "done".** A visible piece reports done only after the session and the critics have swept
   every close-up angle a player can see and every frame of every clip, close up and at game distance, as rule 2's
   images. The report lists the sweep (how many images, each critic's findings, what was fixed, what was dismissed
   and why) and the calibration result.

## The prompt
Fill the angle brackets; add nothing about known defects.

```text
You are the art lead of a polished stylised game: <one line on the game's look, in the GDD's words: "a first-person
3D social deduction game, stylized low-poly">. Players will see what these images show. Read only; edit nothing.
Open only the image files listed below; read no other file or doc.

The images: <folder>, files <i01.png ... iNN.png>. Each shows <what the subject is and what it is meant to be, e.g.
"the right hand of a four-digit alien (a thumb and three fingers), closed in a fist while running", "the waist of
denim dungarees over a striped top, from behind">. A strip of frames is a few key frames of one clip, left to right,
top to bottom. A picture labelled "reference" is the approved target; "build" is what is judged.

For each image, list everything that looks wrong, broken or unfinished, as a player would notice it: shape and
proportions, whether it reads as designed (or as something removed, bent or bolted on), joins, gaps, things poking
through, stretching, shading, texture, motion. Name the region and the frame. Compared with a reference: what
differs and what reads worse. Be strict: a polished game would not ship it with that. Say "clean" only region by
region, each with a reason.

<the questions for each kind shown, from the list below>

Answer per image: `<file> | defects or clean | region (frame): what is wrong, blocker / visible / minor`. Look at
every image; no command runs longer than 170 s.
```

**The questions for a kind** come from lessons, never from the piece's own known defects: add each shown kind's block
to the prompt, and grow a block when a lesson finds a new class.
- A hand: "Count the digits. Judge each digit on its own: a smooth line, an even taper, a natural angle, no kink or
  bulge. Judge the layout: are the digits placed and spaced as on a hand designed for this count, or does the palm
  look made for more digits? In a fist, in every frame: is each digit tucked or wrapped, or does one stand out?"
  (#1782, #1786, #1787)
- Clothes: "Follow every seam, edge and hem: does anything from below show or poke through; does an edge tear, split
  or float? Does the cloth's pattern keep its scale and direction across seams, without moiré?" (#1789)
- Motion: "Compare the frames: does any part pop, change shape or size, or pass through another between them?"

## The calibration set
`calibration/` holds known-bad crops that our critics once passed and the engineer then rejected. A critic is
calibrated on a piece when, for every known-bad crop it was given, it names the keyed defect in the keyed region and
rates it visible or blocker; a "minor" or a near miss counts as a miss.

| Crop | Kind | The defect (the key) | Source |
|---|---|---|---|
| `c01.png` | clothes | a dark ragged blotch on the thigh's outer edge (the denim's outline torn by the shadowed body) | dungarees r12ab, `spots.png`, thigh_R |
| `c02.png` | hand, still | the thumb is crooked: a kink and a bulge at its base and an up-turned tip, a stub beside the even fingers | art#434 round 2, the rest pose from the back; the reference is the engineer's sketch of 2026-12-05, mirrored to the build's thumb side |
| `c03.png` | hand, motion | the crouch fist's thumb hangs as a hook along the fingers' side instead of folding across them | art#434 round 4, A Crouch_Fwd frames 7, 9, 10, 12 |
| `c04.png` | clothes | the striped top's white shards poke through the denim at the bib's side, with a jagged edge | dungarees r12af, `jog_joins.png`, jF_R |
| `c05.png` | hand, design | the four-digit hand reads as a five-digit hand with the little finger removed: the fingers sit as a five-digit hand's index, middle and ring, the palm is wide and boxy with a step on its outer edge; against the reference, the layout is wrong | art#433, the rest pose from the back, beside the same reference as `c02` |
| `c06.png` | hand, motion | the running fist's thumb sticks up out of the fist in every frame | art#434 round 3, A Jog_Fwd frames 1, 4, 8, 11 |
| `c07.png` | clothes | the back waistband's seam splits at the centre: a pinched slit and a broken stitch line | dungarees r12ab, `spots.png`, back_band |
| `c08.png` | clothes | the top's white shards poke through the denim at the back bib's edge | dungarees r12af, `jog_joins.png`, jB_R |

**How to use it.** Pick one or two crops of the piece's kind (a hand: `c02`, `c03`, `c05` or `c06`; clothes: `c01`,
`c04`, `c07` or `c08`), copy them into the critic's folder under the same neutral names as the real images, and keep
which name is which in your own notes, never in the critic's folder. Read the critic's answer for those names first.
A kind with no crop yet (a prop, a face, a room) uses the nearest kind and says so in the report.

**Growing it.** Every escaped visual defect (a lesson, `docs/AGENT_WORKFLOW.md` §7.4) adds its crop here, cut to rule
2, with a row in the table. The crops are renders of our own assets: the chameleon alien (its art-repo manifest says
`public_repo_ok = true`) and the dungarees (paid-plan Meshy output from our own concept, owned with no attribution:
art batch `2026-11-30-clothes-m8-m1`).

**The dry run** (#1790, three rounds of a fresh Sonnet and a fresh Opus critic, the crops renamed and shuffled each
round; the answers are in that card's PR). Round 1 had no reference and no kind questions: both critics passed the
hand of `c05` and rated `c02`'s thumb minor or only "bolted on". Round 2 put the sketch beside them: Opus caught the
kink of `c02` and rejected `c05`'s layout, Sonnet still not the kink. Round 3 added the kind questions: **Opus caught
all eight** at visible or blocker (`c05`: "the palm reads as made for a fourth finger (a missing pinky)"); Sonnet
caught seven and called `c02`'s thumb only short and stubby. So a critic of a hand's shape runs on Opus until a
Sonnet critic passes this set; Sonnet passed every clothes and motion crop.

**What the set does not measure yet.** The hand questions come from the same lessons as the hand crops, so on those
crops the set tests the checklist as much as the eye; a crop added from a new lesson is first run against the prompt
as it stands, before its class gets a question. The set has no known-clean crop, so a critic that flags everything
would pass: the session still checks every finding by eye (rule 4).
