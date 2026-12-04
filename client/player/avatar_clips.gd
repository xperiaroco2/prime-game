class_name AvatarClips
extends RefCounted
## The avatar's state to its clip (#522, ARCHITECTURE §4.7.53): a pure function, state in, the
## clip to play (or RAGDOLL: no clip, the physical bones) out. The state is what a client may draw:
## a remote avatar's from its interpolated poses (the drawn move between two drawn frames, the
## pose's yaw and `crouched` bit) and the public events it already received (its hand item), never
## a claimed or host velocity (invariant 7; a source test holds it); the own avatar's from its
## local movement. The clip names are the art MVP set's as Godot imports them (the import contract,
## tools/assets/asset_contract.json, lists each one this table can return).
##
## Checked in this order:
## knocked down or a dead body -> RAGDOLL; posed (#1296) -> SEATED (Crouch_Idle if crouched), still
## whatever the drawn move; slower than MIN_SPEED_MPS -> Crouch_Idle or Idle;
## crouched -> Crouch_Fwd, past halfway from the crouch's speed to the fast crouch's Crouch_Run
## where the character has it (#1334; whatever the heading); in Locomotion's back family (beyond
## about 100 degrees off the body's forward, with its dead zone, #1334) -> Jog_Bwd; more to a side
## than ahead -> Strafe_Left or Strafe_Right; ahead, faster than halfway from the walk to the
## sprint speed -> Sprint_Fwd; ahead within WALK_MAX_DEG of forward, up to WALK_UP_TO_MPS (and its
## dead zone) -> Walk where the character has it; else Jog_Fwd. That clip is the plan's `base`, the
## nearest point of the art MVP set or one of EXTRA_CLIPS the character has; the rig plays a
## family's move as a blend of its points at the plan's `blend` (the direction) and switches
## families by the plan's `slot`. A move clip plays at the drawn speed over its ground speed at
## rate 1 (the art's "play at speed / speed_m_s"), clamped to MIN_RATE..MAX_RATE. Holding a
## two-handed item adds the Carry_Upper layer over any of them (carry idle = Idle + Carry_Upper,
## carry walk = Jog_Fwd or Walk + Carry_Upper). Picking up and putting down are one-shots on the
## item events (one_shot()), not states.
##
## A jump (#1772) is read from the drawn vertical move and the drawn feet's height over the
## floor (State.floor_gap_m), never a claimed velocity, in phases (jump_phase(), checked after the
## ragdoll, the seated pose and the crouch): rising faster than TAKEOFF_MPS with the feet higher
## over the floor than the mode's step height and STEP_MARGIN_M (a step up never lifts them so far)
## plays JUMP_START; its clip played out (State.start_s), or a fall with no floor
## within FALL_GAP_M, plays JUMP_AIR (looping); coming down within LAND_GAP_M of the floor plays
## JUMP_LAND, for its whole clip standing (State.land_s), LAND_MOVING_S moving, then the ground
## clips again.

enum Shot { PICKUP, PUTDOWN }

## Not a clip: the body is a ragdoll on the skeleton's physical bones (the knockdown ADR's KE7).
const RAGDOLL := &"@ragdoll"
const IDLE := &"Idle"
const JOG_FWD := &"Jog_Fwd"
const JOG_BWD := &"Jog_Bwd"
const STRAFE_LEFT := &"Strafe_Left"
const STRAFE_RIGHT := &"Strafe_Right"
const SPRINT_FWD := &"Sprint_Fwd"
const CROUCH_IDLE := &"Crouch_Idle"
const CROUCH_FWD := &"Crouch_Fwd"
## The optional move clips (#1334, the art's table): a slow forward move's and the fast crouch's;
## a character without them plays Jog_Fwd and Crouch_Fwd there (EXTRA_CLIPS).
const WALK := &"Walk"
const CROUCH_RUN := &"Crouch_Run"
## The drunk walk (#1730, the engineer's (b)): Walk blends into it by the walker's drunk strength
## (Plan.drunk), so everyone sees a drunk player stagger. The art lane makes it after the dungarees
## and names it: this name is provisional. A character without it walks Walk alone.
const WALK_DRUNK := &"Walk_Drunk"
## The jump's clips (#1772; the import contract lists them, both characters have them): a phase
## plays only where the character has all three (Plan.jump stays NO_JUMP otherwise).
const JUMP_START := &"Jump_Start"
const JUMP_AIR := &"Jump_Air"
const JUMP_LAND := &"Jump_Land"
const JUMP_CLIPS: Array[StringName] = [JUMP_START, JUMP_AIR, JUMP_LAND]
## The clips a character may lack (CharacterRig.extra_clips() reads which it has).
const EXTRA_CLIPS: Array[StringName] = [
	WALK, CROUCH_RUN, WALK_DRUNK, JUMP_START, JUMP_AIR, JUMP_LAND
]
const NO_JUMP := &""
## The jump's thresholds (#1772), client feel, placeholders, "not a decision". A take-off rises
## faster than TAKEOFF_MPS, only so an interpolated pose's jitter never counts, with the feet higher
## over the floor than the mode's step height (PlayerRules.step_height_m) and STEP_MARGIN_M. The
## gap tells a jump from stairs: a step up lifts the body a whole riser in one tick, which the
## 20 Hz snapshots draw at 4-6 m/s, but the floor under the feet is then at most the step height
## (and the controller's 0.01 clearance) below them. A 1 m jump passes the gap about 0.09 s after it
## leaves, rising at about 3.6 m/s. A fall without a jump has no floor within FALL_GAP_M: walking
## down stairs the controller leaves the treads and falls along them, up to 0.56 m over the floor
## under the capsule (avatar_views_jump_test), which is no fall to draw. A landing comes down
## within LAND_GAP_M of it (Jump_Air's feet hang 0.11 m under the body: they touch about as the
## body arrives).
const TAKEOFF_MPS := 1.0
const STEP_MARGIN_M := 0.05
const FALL_GAP_M := 0.8
const LAND_GAP_M := 0.15
## A landing while moving plays this long before the move's clip takes over (the landing's
## absorb, keys 0-6 of the alien's Jump_Land): placeholder, "not a decision".
const LAND_MOVING_S := 0.3
## The seated watcher's clip (#1296; GDD §12): Idle until the art set has a seated clip, which no
## character has yet (blocked on art). Not a decision.
const SEATED := IDLE
## The upper-body layer over the base clip while carrying (the rig filters it to Torso and below).
const CARRY_UPPER := &"Carry_Upper"
const PICKUP_ONE := &"Pickup_One"
const PUTDOWN_ONE := &"Putdown_One"
const PICKUP_PACKAGE := &"Pickup_Package"
const PUTDOWN_PACKAGE := &"Putdown_Package"
## The hit flinch (#1731, the engineer's (b)): a one-shot every client plays on a remote body the
## host's HitLanded names (a hit in a phase with public hits: the base mode's lobby and round).
## The art lane makes it and names it: this name is provisional. A character without it plays
## nothing (no clip, no-op).
const FLINCH := &"Flinch"
## The one-shots no character must have (the asset contract does not list them yet): the rig plays
## each only where the character has it.
const OPTIONAL_SHOTS: Array[StringName] = [FLINCH]

## Below this drawn speed the avatar stands: the footsteps' threshold, so a body that steps moves.
const MIN_SPEED_MPS := FootstepCadence.MIN_SPEED_MPS
## The move clips' ground speed at rate 1, in m/s (the art handoff's table, slice_m1/HANDOFF.md).
const JOG_MPS := 4.5
const SPRINT_MPS := 7.0
const CROUCH_MPS := 0.75
## Walk's and Crouch_Run's ground speeds at rate 1 (the table: Walk at rate 2.398 at 2.0 m/s,
## Crouch_Run at rate 1 at 2.8 m/s).
const WALK_MPS := 2.0 / 2.398
const CROUCH_RUN_MPS := 2.8
## A forward move plays Walk up to this drawn speed, then the front family (the table's "Walk up
## to about 2 m/s, then a blend into the jog", the engineer's list of 2026-10-26): the slots'
## cross-fade is the blend. Client feel, not a game number: the host checks no clip.
const WALK_UP_TO_MPS := 2.0
## The Walk edge's dead zone (#1334's review), so an interpolated pose's jitter at the sneak's
## 2.0 m/s never flips the slot: a move enters Walk up to WALK_UP_TO_MPS plus the first and keeps it
## up to WALK_UP_TO_MPS plus the second. Client feel, placeholders, "not a decision".
const WALK_ENTER_SLACK_MPS := 0.25
const WALK_KEEP_SLACK_MPS := 0.5
## Walk is one straight-ahead clip: only a move this near forward plays it (Jog_Fwd's share of the
## front blend), a wider diagonal keeps the family's blend, so the body never slides sideways.
const WALK_MAX_DEG := 22.5
## The cone's dead zone (#1334's second review): a move that walked keeps Walk up to this far off
## forward, so a heading's jitter or a slow turn through WALK_MAX_DEG never flips the slot. Client
## feel, a placeholder, "not a decision".
const WALK_KEEP_DEG := 35.0
## The rate clamp: a placeholder, "not a decision" (wide enough for the fast crouch over 0.75 m/s).
const MIN_RATE := 0.25
const MAX_RATE := 4.0


## What the avatar does, as drawn.
class State:
	extends RefCounted
	## Knocked down (the snapshot's `downed` flag).
	var downed := false
	## A dead player's body (BodyViews).
	var dead_body := false
	## The drawn move, in m/s: the drawn position's change over the drawn frame (x and z across, y
	## the rise the jump reads).
	var drawn_move := Vector3.ZERO
	## The body's yaw (the pose's), radians; forward is -Z turned by it.
	var yaw := 0.0
	## The public seated pose (#1296).
	var posed := false
	## The public crouch bit (#790).
	var crouched := false
	## Holding a two-handed item (the package) in the hand.
	var carrying := false
	## Whether the last plan was in the back family (Plan.back): the family switch's dead zone.
	var was_back := false
	## Whether the last plan played Walk (Plan.slot): the Walk edge's dead zone.
	var was_walk := false
	## How drunk the walker is, 0 sober to 1 (DrunkFeel.strength of the public drunk value, #1730).
	var drunk := 0.0
	## The drawn feet's height over the floor under them, metres (#1772): INF with no floor in reach.
	var floor_gap_m := 0.0
	## The last plan's jump phase (Plan.jump) and the seconds it has played.
	var jump := NO_JUMP
	var jump_s := 0.0
	## How long JUMP_START and JUMP_LAND play on this character, seconds (CharacterRig.jump_length).
	var start_s := 0.0
	var land_s := 0.0


## What to play.
class Plan:
	extends RefCounted
	## The base clip, or RAGDOLL.
	var base: StringName = IDLE
	## Its speed scale.
	var rate := 1.0
	## The Carry_Upper layer on.
	var carry := false
	## The rig's base input: the clip for Idle, Sprint_Fwd, Walk and the crouch's, else the move's
	## family (Locomotion.FRONT or BACK), blended at `blend`.
	var slot: StringName = IDLE
	## The move's direction in the body's frame (Locomotion.blend_position()); zero standing.
	var blend := Vector2.ZERO
	## Whether the move is in the back family (feeds the next State.was_back).
	var back := false
	## How far a Walk leans into WALK_DRUNK, 0..1 (#1730): State.drunk while the plan walks and the
	## character has the clip, else 0.
	var drunk := 0.0
	## The jump's phase (#1772): NO_JUMP, or the jump clip playing (then also `base` and `slot`).
	var jump := NO_JUMP


## The plan for `state`, with the mode's walk and sprint speeds, its crouch's and fast crouch's
## and its step height (the client's PlayerRules); `extras`: the EXTRA_CLIPS the drawn character
## has (CharacterSet's or CharacterRig's extra_clips()), none: Jog_Fwd and Crouch_Fwd stand in for
## them.
static func plan(
	state: State,
	walk_mps: float,
	sprint_mps: float,
	crouch_mps := 0.0,
	crouch_fast_mps := 0.0,
	extras: Array[StringName] = [],
	step_m := 0.0,
) -> Plan:
	var out := Plan.new()
	if state.downed or state.dead_body:
		out.base = RAGDOLL
		return out
	out.carry = state.carrying
	out.back = state.was_back
	if state.posed:
		out.base = CROUCH_IDLE if state.crouched else SEATED
		out.slot = out.base
		return out
	var flat := Vector3(state.drawn_move.x, 0.0, state.drawn_move.z)
	var speed := flat.length()
	if not state.crouched:
		out.jump = jump_phase(state, speed, extras, step_m)
		if out.jump != NO_JUMP:
			out.base = out.jump
			out.slot = out.jump
			return out
	if not is_finite(speed) or not is_finite(state.yaw) or speed < MIN_SPEED_MPS:
		out.base = CROUCH_IDLE if state.crouched else IDLE
		out.slot = out.base
		return out
	if state.crouched:
		var run := extras.has(CROUCH_RUN) and crouch_fast_mps > crouch_mps
		if run and speed > (crouch_mps + crouch_fast_mps) * 0.5:
			out.base = CROUCH_RUN
			out.rate = _rate(speed, CROUCH_RUN_MPS)
		else:
			out.base = CROUCH_FWD
			out.rate = _rate(speed, CROUCH_MPS)
		out.slot = out.base
		return out
	var heading := Locomotion.heading_of(flat, state.yaw)
	out.blend = Locomotion.blend_position(heading)
	out.back = Locomotion.family_of(heading, state.was_back) == Locomotion.BACK
	out.slot = Locomotion.BACK if out.back else Locomotion.FRONT
	if out.back:
		out.base = JOG_BWD
		out.rate = _rate(speed, JOG_MPS)
	elif absf(out.blend.x) > out.blend.y:
		out.base = STRAFE_RIGHT if out.blend.x > 0.0 else STRAFE_LEFT
		out.rate = _rate(speed, JOG_MPS)
	elif speed > (walk_mps + sprint_mps) * 0.5:
		out.base = SPRINT_FWD
		out.slot = out.base
		out.rate = _rate(speed, SPRINT_MPS)
	elif _walks(state, speed, heading) and extras.has(WALK):
		out.base = WALK
		out.slot = out.base
		out.rate = _rate(speed, WALK_MPS)
		if extras.has(WALK_DRUNK) and is_finite(state.drunk):
			out.drunk = clampf(state.drunk, 0.0, 1.0)
	else:
		out.base = JOG_FWD
		out.rate = _rate(speed, JOG_MPS)
	return out


## The jump phase of `state` moving `speed` m/s across (see the class doc), for a character with
## the jump clips in `extras` in a mode whose step height is `step_m`; NO_JUMP on the ground or
## without them.
static func jump_phase(
	state: State, speed: float, extras: Array[StringName], step_m := 0.0
) -> StringName:
	for clip: StringName in JUMP_CLIPS:
		if not extras.has(clip):
			return NO_JUMP
	var rise := state.drawn_move.y
	var gap := state.floor_gap_m
	if not is_finite(rise) or is_nan(gap):
		return NO_JUMP
	var takeoff := rise > TAKEOFF_MPS and gap > maxf(step_m, 0.0) + STEP_MARGIN_M
	var landing := rise <= 0.0 and gap <= LAND_GAP_M
	match state.jump:
		JUMP_START:
			if landing:
				return JUMP_LAND
			return JUMP_AIR if state.jump_s >= state.start_s else JUMP_START
		JUMP_AIR:
			return JUMP_LAND if landing else JUMP_AIR
		JUMP_LAND:
			if takeoff:
				return JUMP_START
			var hold := LAND_MOVING_S if speed >= MIN_SPEED_MPS else state.land_s
			return NO_JUMP if state.jump_s >= hold else JUMP_LAND
	if takeoff:
		return JUMP_START
	return JUMP_AIR if rise < 0.0 and gap > FALL_GAP_M else NO_JUMP


## plan() with `rules`' speeds and step height (none: zero, as without a mode, and no jump: no step
## height tells it from stairs) for a character with `extras`.
static func plan_by(state: State, rules: PlayerRules, extras: Array[StringName] = []) -> Plan:
	if rules == null:
		var grounded: Array[StringName] = []
		for clip: StringName in extras:
			if not JUMP_CLIPS.has(clip):
				grounded.append(clip)
		return plan(state, 0.0, 0.0, 0.0, 0.0, grounded)
	return plan(
		state,
		rules.walk_speed_mps,
		rules.sprint_speed_mps,
		rules.crouch_speed_mps,
		rules.crouch_fast_speed_mps,
		extras,
		rules.step_height_m
	)


## The ground speed at rate 1 the table's rates assume for the move clip `clip` (JOG_MPS,
## SPRINT_MPS, CROUCH_MPS, WALK_MPS, CROUCH_RUN_MPS); 0 for a clip that does not move. A character
## measured otherwise plays it faster or slower (CharacterRig.rate_factor, #1693).
static func assumed_mps(clip: StringName) -> float:
	match clip:
		JOG_FWD, JOG_BWD, STRAFE_LEFT, STRAFE_RIGHT:
			return JOG_MPS
		SPRINT_FWD:
			return SPRINT_MPS
		CROUCH_FWD:
			return CROUCH_MPS
		WALK:
			return WALK_MPS
		CROUCH_RUN:
			return CROUCH_RUN_MPS
	return 0.0


## The one-shot clip for picking up or putting down an item, two-handed (the package) or not.
static func one_shot(shot: Shot, two_handed: bool) -> StringName:
	if shot == Shot.PICKUP:
		return PICKUP_PACKAGE if two_handed else PICKUP_ONE
	return PUTDOWN_PACKAGE if two_handed else PUTDOWN_ONE


## The base clips the table can return (RAGDOLL aside): the art MVP set's, which every character
## must have (CharacterSet); Locomotion's optional points are never among them.
static func base_clips() -> Array[StringName]:
	return [IDLE, JOG_FWD, JOG_BWD, STRAFE_LEFT, STRAFE_RIGHT, SPRINT_FWD, CROUCH_IDLE, CROUCH_FWD]


## The one-shot clips one_shot() can return.
static func shot_clips() -> Array[StringName]:
	return [PICKUP_ONE, PUTDOWN_ONE, PICKUP_PACKAGE, PUTDOWN_PACKAGE]


## Every clip the avatar plays: the bases, the carry layer and the one-shots.
static func all_clips() -> Array[StringName]:
	var out := base_clips()
	out.append(CARRY_UPPER)
	out.append_array(shot_clips())
	return out


static func _rate(speed: float, natural: float) -> float:
	return clampf(speed / natural, MIN_RATE, MAX_RATE)


## Whether a front move at `speed` and `heading` plays Walk: near forward (WALK_MAX_DEG, kept to
## WALK_KEEP_DEG while the last plan walked), up to the Walk edge and
## its dead zone (WALK_KEEP_SLACK_MPS while the last plan walked, else WALK_ENTER_SLACK_MPS).
static func _walks(state: State, speed: float, heading: float) -> bool:
	if absf(rad_to_deg(heading)) > (WALK_KEEP_DEG if state.was_walk else WALK_MAX_DEG):
		return false
	var slack := WALK_KEEP_SLACK_MPS if state.was_walk else WALK_ENTER_SLACK_MPS
	return speed <= WALK_UP_TO_MPS + slack
