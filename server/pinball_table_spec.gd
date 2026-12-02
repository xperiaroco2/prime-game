class_name PinballTableSpec
extends Resource
## The pinball table's physics numbers (#1399, #1753; ARCHITECTURE §7.1.22, §9.5.28),
## PinballTable's and PinballPhysics' data (levels/pinball/pinball_table_spec.tres): provisional,
## the engineer tunes them on the grey table. Metres, seconds and m/s in the table's own frame: the
## table lies in its XZ plane, -Z up the table, +Z toward the drain.

## The ball's radius (4 cm ball: the engineer's pick on #1741).
@export var ball_radius_m := 0.02
## How much normal speed a body gives back: a wall or a part with no `bounce` of its own, a
## flipper, and two balls meeting.
@export_range(0.0, 1.0) var wall_bounce := 0.35
@export_range(0.0, 1.0) var flipper_bounce := 0.55
@export_range(0.0, 1.0) var ball_bounce := 0.9
## How much speed the ball loses each second rolling (1/s), and the most it can go (m/s).
@export var ball_damp := 0.03
@export var speed_cap_mps := 5.5
## The table's slope as the pull down the table (+Z), m/s².
@export var slope_mps2 := 1.5
## The launch: its speed along BallStart's -Z, its seeded spread (a fraction), and the wait before
## it (after a game starts or a ball is lost).
@export var launch_mps := 2.5
@export var launch_jitter := 0.04
@export var launch_delay_s := 1.0
## How far a held flipper turns up from its rest, and how long it takes up and back down.
@export var flipper_swing_deg := 55.0
@export var flipper_up_s := 0.025
@export var flipper_down_s := 0.08
## A pop's or a sling's kick with no `kick` of its own, m/s, and the seeded spread of every kick: a
## fraction of its size and a turn, degrees.
@export var kick_mps := 1.8
@export var kick_jitter := 0.1
@export var kick_turn_deg := 5.0
## The spinner: its turns per m/s of the ball through it, and the most per pass.
@export var spins_per_mps := 3.0
@export var most_spins := 8
## The dock: it catches a ball slower than `dock_catch_mps` within `dock_catch_m` of its centre
## (pulling a slow ball in its cup toward it), holds it `dock_hold_s` and throws it at
## `dock_eject_mps` along its `eject_deg`.
@export var dock_catch_mps := 1.6
@export var dock_catch_m := 0.012
@export var dock_pull_mps2 := 3.0
@export var dock_hold_s := 1.0
@export var dock_eject_mps := 1.0
## A ball slower than `stuck_mps` for `stuck_s` while no flipper is held is lost (no nudge frees
## it); 0 s: never.
@export var stuck_mps := 0.02
@export var stuck_s := 8.0
## How far past the walls a ball may go before it is lost (the catch).
@export var bounds_margin_m := 0.05
## The longest substep of a frame, seconds.
@export var substep_s := 0.001
