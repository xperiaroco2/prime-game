class_name PinballFeel
extends RefCounted
## The pinball's feedback feel in one place (#1760; ARCHITECTURE §4.7.63): how long a light flashes,
## how fast one blinks or runs, the score pop, the backbox's texts, the close-up's shake and the
## spinner's ticks (#1761). Client feel, never a game number (the points, the timers and the rules
## are the host's, in the mode). The decision page's numbers (#1741: an 80 ms flash, a 1 s blink and
## dim, 2 s texts) and the rest provisional, the engineer's to tune.

## A hit target's flash (a pop's cap, a sling's face), seconds.
const FLASH_S := 0.08
## A blinking light (the skill shot's lane, the ball save, the jackpot's arrows), blinks a second.
const BLINK_HZ := 4.0
## The dock's ring running round while the dock is lit, steps a second, and how many lights of the
## seven are on at once.
const RING_HZ := 10.0
const RING_LIT := 3
## The attract mode (nobody seated): a slow chase round every light, steps a second, lights on at
## once; a new best's fast chase, steps a second, and how long it runs.
const ATTRACT_HZ := 4.0
const CHASE_LIT := 4
const BEST_HZ := 16.0
const BEST_S := 3.0
## The whole field's flash (the skill shot, the jackpot), seconds, and its white's most opacity.
const FIELD_FLASH_S := 0.35
const FIELD_FLASH_ALPHA := 0.3
## The multiball's start: every light blinks this long, and the cabinet's strips pulse this long at
## PULSE_HZ.
const MULTIBALL_BLINK_S := 1.0
const PULSE_S := 2.0
const PULSE_HZ := 3.0
## A drain: the field dims this long, to this black's opacity at first.
const DIM_S := 1.0
const DIM_ALPHA := 0.6
## An unlit insert's glow (0 to 1; its dark disc still shows where it is).
const OFF_LEVEL := 0.0
## A held flipper's glow (0 to 1).
const FLIPPER_LEVEL := 0.5

## The score pop: how long it shows, how far it rises (metres), its font size and metres per font
## pixel (about 4 cm tall), and its outline in pixels.
const POP_S := 0.8
const POP_RISE_M := 0.06
const POP_FONT := 48
const POP_PIXEL_M := 0.0008
const POP_OUTLINE := 10
## The most pops shown at once (the newest replaces the oldest).
const MOST_POPS := 8

## The backbox's event text, seconds; the end-of-ball bonus counts up over BONUS_COUNT_S of it.
const TEXT_S := 2.0
const BONUS_COUNT_S := 1.5

## The seated player's camera shake (only the close-up's lens): a pop's, and the big events' (the
## multiball's start, the jackpot), metres at first and seconds to fade out.
const SHAKE_POP_M := 0.002
const SHAKE_POP_S := 0.12
const SHAKE_BIG_M := 0.005
const SHAKE_BIG_S := 0.35

## The spinner's ticks (#1761, PinballSounds): at most this many a second, and at most this many
## turns waiting, so a fast spin ticks steadily and stops soon after the spinner does.
const SPIN_HZ := 12.0
const MOST_SPINS := 4

## The most a moment waits so its light meets the ball as it is drawn (the snapshots' render delay
## behind the host's tick), seconds.
const MOST_LAG_S := 0.3
