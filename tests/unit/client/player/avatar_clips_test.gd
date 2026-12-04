extends GdUnitTestSuite
## AvatarClips (#522): the state to clip table row by row (the thresholds, the heading, the crouch,
## the carry layer, the rate and its clamp, the ragdoll), the one-shots, every clip it can return
## in the import contract with its loop flag, and no claimed velocity in its source.

const WALK := 4.5
const SPRINT := 7.0
## The mode's step height (the base mode's PlayerRules.step_height_m).
const STEP_M := 0.3
const CONTRACT := "res://tools/assets/asset_contract.json"


## A state moving at `speed` m/s at `heading` radians from the body's forward (positive: to its
## left), the body turned by `yaw`.
func _moving(speed: float, heading := 0.0, yaw := 0.0) -> AvatarClips.State:
	var state := AvatarClips.State.new()
	state.yaw = yaw
	state.drawn_move = Basis(Vector3.UP, yaw + heading) * Vector3(0.0, 0.0, -speed)
	return state


func _plan(state: AvatarClips.State) -> AvatarClips.Plan:
	return AvatarClips.plan(state, WALK, SPRINT)


func test_standing_still_is_idle() -> void:
	var plan := _plan(_moving(0.0))
	assert_str(String(plan.base)).is_equal("Idle")
	assert_float(plan.rate).is_equal(1.0)
	assert_bool(plan.carry).is_false()
	assert_str(String(_plan(_moving(AvatarClips.MIN_SPEED_MPS - 0.01)).base)).is_equal("Idle")


func test_walk_and_run_from_the_drawn_speed() -> void:
	assert_str(String(_plan(_moving(AvatarClips.MIN_SPEED_MPS)).base)).is_equal("Jog_Fwd")
	assert_str(String(_plan(_moving(5.74)).base)).is_equal("Jog_Fwd")
	assert_str(String(_plan(_moving(5.76)).base)).is_equal("Sprint_Fwd")
	assert_str(String(_plan(_moving(SPRINT)).base)).is_equal("Sprint_Fwd")


func test_the_rate_is_the_speed_over_the_clips_ground_speed() -> void:
	assert_float(_plan(_moving(WALK)).rate).is_equal_approx(1.0, 0.0001)
	assert_float(_plan(_moving(2.25)).rate).is_equal_approx(0.5, 0.0001)
	assert_float(_plan(_moving(SPRINT)).rate).is_equal_approx(1.0, 0.0001)
	# Clamped both ways.
	assert_float(_plan(_moving(0.6)).rate).is_equal(AvatarClips.MIN_RATE)
	assert_float(_plan(_moving(40.0)).rate).is_equal(AvatarClips.MAX_RATE)


func test_the_heading_against_the_body_picks_the_clip() -> void:
	# Turned bodies: the heading counts from the body's yaw, not the world's axes.
	for yaw: float in [0.0, 1.3, -2.4]:
		assert_str(String(_plan(_moving(WALK, 0.3, yaw)).base)).is_equal("Jog_Fwd")
		assert_str(String(_plan(_moving(WALK, PI, yaw)).base)).is_equal("Jog_Bwd")
		assert_str(String(_plan(_moving(WALK, PI - 0.6, yaw)).base)).is_equal("Jog_Bwd")
		assert_str(String(_plan(_moving(WALK, PI * 0.5, yaw)).base)).is_equal("Strafe_Left")
		assert_str(String(_plan(_moving(WALK, -PI * 0.5, yaw)).base)).is_equal("Strafe_Right")
		assert_str(String(_plan(_moving(WALK, -PI * 0.6, yaw)).base)).is_equal("Strafe_Right")
	# A sprint backward or sideways plays the jog clip faster.
	var back := _plan(_moving(SPRINT, PI))
	assert_str(String(back.base)).is_equal("Jog_Bwd")
	assert_float(back.rate).is_equal_approx(SPRINT / AvatarClips.JOG_MPS, 0.0001)


func test_crouched_idle_and_walk() -> void:
	var still := _moving(0.0)
	still.crouched = true
	assert_str(String(_plan(still).base)).is_equal("Crouch_Idle")
	for heading: float in [0.0, PI, PI * 0.5]:
		var walk := _moving(1.5, heading)
		walk.crouched = true
		var plan := _plan(walk)
		assert_str(String(plan.base)).is_equal("Crouch_Fwd")
		assert_float(plan.rate).is_equal_approx(1.5 / AvatarClips.CROUCH_MPS, 0.0001)


func test_carrying_adds_the_upper_layer_over_every_base() -> void:
	var cases: Array[AvatarClips.State] = [
		_moving(0.0), _moving(WALK), _moving(SPRINT), _moving(WALK, PI)
	]
	var crouched := _moving(1.0)
	crouched.crouched = true
	cases.append(crouched)
	for state: AvatarClips.State in cases:
		var before := _plan(state)
		state.carrying = true
		var plan := _plan(state)
		assert_bool(plan.carry).is_true()
		assert_str(String(plan.base)).is_equal(String(before.base))
		assert_float(plan.rate).is_equal(before.rate)


func test_knocked_down_or_dead_is_the_ragdoll_whatever_else() -> void:
	for speed: float in [0.0, WALK, SPRINT]:
		var downed := _moving(speed)
		downed.downed = true
		downed.crouched = true
		downed.carrying = true
		var plan := _plan(downed)
		assert_str(String(plan.base)).is_equal(String(AvatarClips.RAGDOLL))
		assert_bool(plan.carry).is_false()
		var body := _moving(speed)
		body.dead_body = true
		assert_str(String(_plan(body).base)).is_equal(String(AvatarClips.RAGDOLL))
	assert_bool(AvatarClips.all_clips().has(AvatarClips.RAGDOLL)).is_false()


func test_posed_is_the_seated_clip_still_whatever_the_drawn_move() -> void:
	# #1296: no seated clip exists yet, so SEATED is Idle (blocked on art); a posed body is still,
	# even while the interpolation still draws its last step, and keeps its carry layer.
	assert_str(String(AvatarClips.SEATED)).is_equal("Idle")
	for speed: float in [0.0, WALK, SPRINT]:
		var posed := _moving(speed, PI)
		posed.posed = true
		posed.carrying = true
		var plan := _plan(posed)
		assert_str(String(plan.base)).is_equal(String(AvatarClips.SEATED))
		assert_str(String(plan.slot)).is_equal(String(AvatarClips.SEATED))
		assert_float(plan.rate).is_equal(1.0)
		assert_bool(plan.carry).is_true()
		posed.crouched = true
		assert_str(String(_plan(posed).base)).is_equal("Crouch_Idle")
		posed.downed = true
		assert_str(String(_plan(posed).base)).is_equal(String(AvatarClips.RAGDOLL))


func test_a_vertical_move_or_a_broken_number_is_idle() -> void:
	var falling := AvatarClips.State.new()
	falling.drawn_move = Vector3(0.0, -9.0, 0.0)
	assert_str(String(_plan(falling).base)).is_equal("Idle")
	var nan := _moving(WALK)
	nan.drawn_move = Vector3(NAN, 0.0, 1.0)
	assert_str(String(_plan(nan).base)).is_equal("Idle")
	var inf := _moving(WALK)
	inf.drawn_move = Vector3(INF, 0.0, 0.0)
	assert_str(String(_plan(inf).base)).is_equal("Idle")
	var bad_yaw := _moving(WALK)
	bad_yaw.yaw = NAN
	assert_str(String(_plan(bad_yaw).base)).is_equal("Idle")


func test_the_one_shots() -> void:
	var pick := AvatarClips.Shot.PICKUP
	var put := AvatarClips.Shot.PUTDOWN
	assert_str(String(AvatarClips.one_shot(pick, true))).is_equal("Pickup_Package")
	assert_str(String(AvatarClips.one_shot(pick, false))).is_equal("Pickup_One")
	assert_str(String(AvatarClips.one_shot(put, true))).is_equal("Putdown_Package")
	assert_str(String(AvatarClips.one_shot(put, false))).is_equal("Putdown_One")


## The import check holds every clip the avatar plays, looping as it is played: the bases and the
## carry layer loop, the one-shots play once.
func test_every_clip_is_in_the_import_contract_with_its_loop() -> void:
	var contract: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CONTRACT))
	var loops: Dictionary[String, bool] = {}
	for clip: Dictionary in (contract["character"] as Dictionary)["clips"]:
		loops[clip["name"] as String] = clip["loop"] as bool
	for clip: StringName in AvatarClips.all_clips():
		var name := String(clip)
		(
			assert_bool(loops.has(name))
			. override_failure_message("%s not in the contract" % name)
			. is_true()
		)
		var once := AvatarClips.shot_clips().has(clip)
		assert_bool(loops.get(name, once) as bool).is_equal(not once)


## Remote avatars are drawn from their interpolated poses only (invariant 7): no clip comes from a
## claimed velocity (`SnapshotBuffer.Pose.velocity` or the model's).
func test_no_velocity_in_the_clip_code() -> void:
	for path: String in ["res://client/player/avatar_clips.gd"]:
		var source := FileAccess.get_file_as_string(path)
		assert_bool(source.is_empty()).is_false()
		assert_bool(source.contains(".velocity")).override_failure_message(path).is_false()


## The same for AvatarViews' clip code (_animate): its ragdoll may launch with the host's velocity
## of a downed snapshot (KE14), its clips never.
func test_no_velocity_in_avatar_views_clip_code() -> void:
	var source := FileAccess.get_file_as_string("res://client/world/avatar_views.gd")
	var start := source.find("\nfunc _animate(")
	assert_int(start).is_greater(0)
	var end := source.find("\nfunc ", start + 1)
	var body := source.substr(start, end - start if end > 0 else -1)
	assert_bool(body.contains("drawn_move")).is_true()
	assert_bool(body.contains("velocity")).is_false()


func test_the_family_switch_keeps_its_dead_zone() -> void:
	# From the front, 108 degrees off forward is still a strafe; 112 is the back family.
	var near := _plan(_moving(WALK, deg_to_rad(108.0)))
	assert_str(String(near.base)).is_equal("Strafe_Left")
	assert_str(String(near.slot)).is_equal("Front")
	assert_bool(near.back).is_false()
	var past := _plan(_moving(WALK, deg_to_rad(-112.0)))
	assert_str(String(past.base)).is_equal("Jog_Bwd")
	assert_str(String(past.slot)).is_equal("Back")
	assert_bool(past.back).is_true()
	# From the back, 95 degrees stays back; 85 is the front again.
	var state := _moving(WALK, deg_to_rad(95.0))
	state.was_back = true
	assert_str(String(_plan(state).slot)).is_equal("Back")
	state = _moving(WALK, deg_to_rad(85.0))
	state.was_back = true
	assert_str(String(_plan(state).slot)).is_equal("Front")
	# Standing keeps the family the last move had.
	state = _moving(0.0)
	state.was_back = true
	assert_bool(_plan(state).back).is_true()


func test_the_plan_carries_the_direction_and_the_slot() -> void:
	var left := _plan(_moving(WALK, PI * 0.5, 1.1))
	assert_float(left.blend.distance_to(Vector2(-1.0, 0.0))).is_less(0.0001)
	var ahead := _plan(_moving(WALK, 0.0, -0.4))
	assert_float(ahead.blend.distance_to(Vector2(0.0, 1.0))).is_less(0.0001)
	assert_str(String(ahead.slot)).is_equal("Front")
	assert_str(String(_plan(_moving(SPRINT)).slot)).is_equal("Sprint_Fwd")
	assert_str(String(_plan(_moving(0.0)).slot)).is_equal("Idle")
	var crouched := _moving(1.0, PI)
	crouched.crouched = true
	assert_str(String(_plan(crouched).slot)).is_equal("Crouch_Fwd")
	assert_that(_plan(crouched).blend).is_equal(Vector2.ZERO)


## #1334 (the art's table): a forward move up to WALK_UP_TO_MPS (and its dead zone) plays Walk on a
## character that has it, at its own ground speed, in a slot of its own; faster, or on a character
## without it, Jog_Fwd. A slow sideways or backward move keeps its family's clip.
func test_a_slow_forward_move_walks_where_the_character_has_walk() -> void:
	var extras: Array[StringName] = [AvatarClips.WALK]
	var slow := AvatarClips.plan(_moving(1.5), WALK, SPRINT, 2.0, 2.8, extras)
	assert_str(String(slow.base)).is_equal("Walk")
	assert_str(String(slow.slot)).is_equal("Walk")
	assert_float(slow.rate).is_equal_approx(1.5 / AvatarClips.WALK_MPS, 0.0001)
	var edge := AvatarClips.plan(
		_moving(AvatarClips.WALK_UP_TO_MPS), WALK, SPRINT, 2.0, 2.8, extras
	)
	assert_str(String(edge.base)).is_equal("Walk")
	var past := AvatarClips.WALK_UP_TO_MPS + AvatarClips.WALK_ENTER_SLACK_MPS + 0.01
	(
		assert_str(String(AvatarClips.plan(_moving(past), WALK, SPRINT, 2.0, 2.8, extras).base))
		. is_equal("Jog_Fwd")
	)
	assert_str(String(_plan(_moving(1.5)).base)).is_equal("Jog_Fwd")
	var side := AvatarClips.plan(_moving(1.5, PI * 0.5), WALK, SPRINT, 2.0, 2.8, extras)
	assert_str(String(side.base)).is_equal("Strafe_Left")
	var back := AvatarClips.plan(_moving(1.5, PI), WALK, SPRINT, 2.0, 2.8, extras)
	assert_str(String(back.base)).is_equal("Jog_Bwd")


## #1334: crouched past halfway from the crouch's speed to the fast crouch's is Crouch_Run on a
## character that has it, at its own ground speed; slower, or without it, Crouch_Fwd.
func test_a_fast_crouch_runs_where_the_character_has_crouch_run() -> void:
	var extras: Array[StringName] = [AvatarClips.CROUCH_RUN]
	var cases: Dictionary[float, String] = {
		2.0: "Crouch_Fwd", 2.39: "Crouch_Fwd", 2.41: "Crouch_Run"
	}
	for speed: float in cases:
		var state := _moving(speed)
		state.crouched = true
		var plan := AvatarClips.plan(state, WALK, SPRINT, 2.0, 2.8, extras)
		assert_str(String(plan.base)).override_failure_message(str(speed)).is_equal(cases[speed])
		assert_str(String(plan.slot)).is_equal(cases[speed])
	var fast := _moving(2.8)
	fast.crouched = true
	var run := AvatarClips.plan(fast, WALK, SPRINT, 2.0, 2.8, extras)
	assert_float(run.rate).is_equal_approx(2.8 / AvatarClips.CROUCH_RUN_MPS, 0.0001)
	assert_str(String(AvatarClips.plan(fast, WALK, SPRINT, 2.0, 2.8).base)).is_equal("Crouch_Fwd")
	assert_str(String(_plan(fast).base)).is_equal("Crouch_Fwd")


## plan_by() reads the mode's speeds; without a mode it plans as plan() with zeros.
func test_plan_by_takes_the_rules_speeds() -> void:
	var rules := PlayerRules.new()
	rules.walk_speed_mps = WALK
	rules.sprint_speed_mps = SPRINT
	rules.crouch_speed_mps = 2.0
	rules.crouch_fast_speed_mps = 2.8
	var extras: Array[StringName] = [AvatarClips.CROUCH_RUN]
	var state := _moving(2.6)
	state.crouched = true
	assert_str(String(AvatarClips.plan_by(state, rules, extras).base)).is_equal("Crouch_Run")
	assert_str(String(AvatarClips.plan_by(state, null, extras).base)).is_equal("Crouch_Fwd")
	assert_str(String(AvatarClips.plan_by(_moving(5.0), rules).base)).is_equal("Jog_Fwd")
	assert_float(AvatarClips.assumed_mps(AvatarClips.WALK)).is_equal(AvatarClips.WALK_MPS)
	assert_float(AvatarClips.assumed_mps(AvatarClips.CROUCH_RUN)).is_equal(
		AvatarClips.CROUCH_RUN_MPS
	)


## #1334's review: the Walk edge has a dead zone, so a sneak's jittering 2.0 m/s keeps Walk and a
## jog slowing through it does not flip back and forth; past the keeping edge it leaves.
func test_the_walk_edge_keeps_its_dead_zone() -> void:
	var extras: Array[StringName] = [AvatarClips.WALK]
	var was_walk := false
	for speed: float in [1.95, 2.05, 2.1, 1.98, 2.2, 2.45]:
		var state := _moving(speed)
		state.was_walk = was_walk
		var plan := AvatarClips.plan(state, WALK, SPRINT, 2.0, 2.8, extras)
		assert_str(String(plan.slot)).override_failure_message(str(speed)).is_equal("Walk")
		was_walk = plan.slot == AvatarClips.WALK
	var leaving := _moving(AvatarClips.WALK_UP_TO_MPS + AvatarClips.WALK_KEEP_SLACK_MPS + 0.01)
	leaving.was_walk = true
	assert_str(String(AvatarClips.plan(leaving, WALK, SPRINT, 2.0, 2.8, extras).slot)).is_equal(
		"Front"
	)
	# Not walking, a jog slowing to 2.4 m/s stays in the front family until the entering edge.
	var slowing := _moving(2.4)
	assert_str(String(AvatarClips.plan(slowing, WALK, SPRINT, 2.0, 2.8, extras).slot)).is_equal(
		"Front"
	)


## #1334's review: Walk is one straight-ahead clip, so only a move near forward walks; a wider
## diagonal keeps the front family's blend (its diagonal points), never a sideways slide.
func test_only_a_move_near_forward_walks() -> void:
	var extras: Array[StringName] = [AvatarClips.WALK]
	var near := AvatarClips.plan(_moving(1.5, deg_to_rad(15.0)), WALK, SPRINT, 2.0, 2.8, extras)
	assert_str(String(near.slot)).is_equal("Walk")
	var wide := AvatarClips.plan(_moving(1.5, deg_to_rad(35.0)), WALK, SPRINT, 2.0, 2.8, extras)
	assert_str(String(wide.base)).is_equal("Jog_Fwd")
	assert_str(String(wide.slot)).is_equal("Front")


## #1334's second review: the cone has a dead zone too, so a walk whose heading jitters or turns
## slowly past WALK_MAX_DEG keeps Walk up to WALK_KEEP_DEG, and leaves it beyond.
func test_the_walk_cone_keeps_its_dead_zone() -> void:
	var extras: Array[StringName] = [AvatarClips.WALK]
	var kept := _moving(1.5, deg_to_rad(30.0))
	kept.was_walk = true
	assert_str(String(AvatarClips.plan(kept, WALK, SPRINT, 2.0, 2.8, extras).slot)).is_equal("Walk")
	var fresh := _moving(1.5, deg_to_rad(30.0))
	assert_str(String(AvatarClips.plan(fresh, WALK, SPRINT, 2.0, 2.8, extras).slot)).is_equal(
		"Front"
	)
	var gone := _moving(1.5, deg_to_rad(AvatarClips.WALK_KEEP_DEG + 1.0))
	gone.was_walk = true
	assert_str(String(AvatarClips.plan(gone, WALK, SPRINT, 2.0, 2.8, extras).slot)).is_equal(
		"Front"
	)


## #1730: a walk leans into the drunk walk by the walker's drunk strength where the character has
## the clip; without it (or off a walk: a jog, standing) the plan's drunk stays 0. A strength out of
## range or not finite (a snapshot's value is the host's, but the maths guards) is clamped or 0.
func test_a_walk_leans_into_the_drunk_walk_by_the_drunk_strength() -> void:
	var extras: Array[StringName] = [AvatarClips.WALK, AvatarClips.WALK_DRUNK]
	var walking := _moving(1.0)
	walking.drunk = 0.6
	var plan := AvatarClips.plan(walking, WALK, SPRINT, 0.0, 0.0, extras)
	assert_str(String(plan.slot)).is_equal(String(AvatarClips.WALK))
	assert_float(plan.drunk).is_equal_approx(0.6, 0.0001)
	var no_clip: Array[StringName] = [AvatarClips.WALK]
	assert_float(AvatarClips.plan(walking, WALK, SPRINT, 0.0, 0.0, no_clip).drunk).is_equal(0.0)
	var jogging := _moving(4.0)
	jogging.drunk = 0.6
	assert_float(AvatarClips.plan(jogging, WALK, SPRINT, 0.0, 0.0, extras).drunk).is_equal(0.0)
	var standing := _moving(0.0)
	standing.drunk = 0.6
	assert_float(AvatarClips.plan(standing, WALK, SPRINT, 0.0, 0.0, extras).drunk).is_equal(0.0)
	walking.drunk = 3.0
	assert_float(AvatarClips.plan(walking, WALK, SPRINT, 0.0, 0.0, extras).drunk).is_equal(1.0)
	walking.drunk = NAN
	assert_float(AvatarClips.plan(walking, WALK, SPRINT, 0.0, 0.0, extras).drunk).is_equal(0.0)


## #1772: a state rising `rise` m/s with the feet `gap` m over the floor, moving `speed` across,
## after `phase` played `seconds`, on a character whose Jump_Start plays 1.17 s and Jump_Land
## 1.25 s.
func _jumping(
	rise: float, gap: float, phase := AvatarClips.NO_JUMP, seconds := 0.0, speed := 0.0
) -> AvatarClips.State:
	var state := _moving(speed)
	state.drawn_move.y = rise
	state.floor_gap_m = gap
	state.jump = phase
	state.jump_s = seconds
	state.start_s = 1.17
	state.land_s = 1.25
	return state


func _jump_plan(state: AvatarClips.State) -> AvatarClips.Plan:
	return AvatarClips.plan(state, WALK, SPRINT, 0.0, 0.0, AvatarClips.JUMP_CLIPS, STEP_M)


## The mode's 1 m jump in 20 Hz snapshots drawn at 60 Hz: Start as the body leaves the floor, Land
## as it comes back within LAND_GAP_M, the clip's whole length standing, then Idle; each frame the
## phase and its seconds go into the next state, as AvatarViews keeps them.
func test_a_jump_plays_start_then_land_then_the_ground() -> void:
	var takeoff := sqrt(2.0 * 9.8 * 1.0)
	var phase := AvatarClips.NO_JUMP
	var seconds := 0.0
	var seen: Array[StringName] = []
	var dt := 1.0 / 60.0
	var last := 0.0
	for i: int in 200:
		# Between the ticks at t0 and t0 + 0.05 s, as SnapshotBuffer interpolates.
		var t0 := floorf(i / 3.0) * 0.05
		var f := (i % 3) / 3.0
		var at0 := maxf(takeoff * t0 - 4.9 * t0 * t0, 0.0)
		var t1 := t0 + 0.05
		var height := lerpf(at0, maxf(takeoff * t1 - 4.9 * t1 * t1, 0.0), f)
		var rise := (height - last) / dt
		last = height
		var plan := _jump_plan(_jumping(rise, height, phase, seconds))
		seconds = seconds + dt if plan.jump == phase else 0.0
		phase = plan.jump
		if seen.is_empty() or seen.back() != plan.base:
			seen.append(plan.base)
		if plan.jump != AvatarClips.NO_JUMP:
			assert_str(String(plan.slot)).is_equal(String(plan.jump))
			assert_float(plan.rate).is_equal(1.0)
	assert_array(seen).contains_exactly(
		[AvatarClips.IDLE, AvatarClips.JUMP_START, AvatarClips.JUMP_LAND, AvatarClips.IDLE]
	)


## A step up lifts the body a whole riser in one tick, drawn at 4-6 m/s, with a riser and the
## controller's clearance under the feet (avatar_views_jump_test.gd climbs real stairs).
func test_stairs_and_a_step_down_are_no_jump() -> void:
	var stairs := _jumping(6.0, STEP_M + 0.01, AvatarClips.NO_JUMP, 0.0, SPRINT)
	assert_str(String(_jump_plan(stairs).base)).is_equal("Sprint_Fwd")
	# Rising fast only while the feet stay on the floor (a lift, a ramp's top): no take-off.
	assert_str(String(_jump_plan(_jumping(5.0, 0.05)).jump)).is_empty()
	# Past the step height and its margin it is a take-off.
	var gap := STEP_M + AvatarClips.STEP_MARGIN_M + 0.01
	assert_str(String(_jump_plan(_jumping(3.0, gap)).jump)).is_equal("Jump_Start")
	# The thresholds follow the mode's step height.
	var low := _jumping(3.0, 0.2)
	var plan := AvatarClips.plan(low, WALK, SPRINT, 0.0, 0.0, AvatarClips.JUMP_CLIPS, 0.1)
	assert_str(String(plan.jump)).is_equal("Jump_Start")
	assert_str(String(_jump_plan(low).jump)).is_empty()
	# A step down, or the fall along stairs going down them (up to 0.56 m over the floor): a floor
	# within FALL_GAP_M.
	assert_str(String(_jump_plan(_jumping(-2.0, 0.3)).jump)).is_empty()
	assert_str(String(_jump_plan(_jumping(-4.0, 0.6)).jump)).is_empty()


func test_a_fall_without_a_jump_plays_air_then_land() -> void:
	assert_str(String(_jump_plan(_jumping(-1.0, INF)).jump)).is_equal("Jump_Air")
	var air := _jumping(-4.0, 1.0, AvatarClips.JUMP_AIR, 0.4)
	assert_str(String(_jump_plan(air).jump)).is_equal("Jump_Air")
	var down := _jumping(-4.0, AvatarClips.LAND_GAP_M, AvatarClips.JUMP_AIR, 0.6)
	assert_str(String(_jump_plan(down).jump)).is_equal("Jump_Land")


func test_a_long_jump_plays_air_once_start_has_played_out() -> void:
	var rising := _jumping(1.0, 0.9, AvatarClips.JUMP_START, 1.16)
	assert_str(String(_jump_plan(rising).jump)).is_equal("Jump_Start")
	rising.jump_s = 1.17
	assert_str(String(_jump_plan(rising).jump)).is_equal("Jump_Air")


## A landing while moving gives way to the move after LAND_MOVING_S; standing, after its clip; a new
## take-off during it starts the jump again.
func test_a_landing_ends_sooner_while_moving() -> void:
	var moving := _jumping(0.0, 0.0, AvatarClips.JUMP_LAND, AvatarClips.LAND_MOVING_S - 0.01, WALK)
	assert_str(String(_jump_plan(moving).jump)).is_equal("Jump_Land")
	moving.jump_s = AvatarClips.LAND_MOVING_S
	var plan := _jump_plan(moving)
	assert_str(String(plan.jump)).is_empty()
	assert_str(String(plan.base)).is_equal("Jog_Fwd")
	var standing := _jumping(0.0, 0.0, AvatarClips.JUMP_LAND, 1.0)
	assert_str(String(_jump_plan(standing).jump)).is_equal("Jump_Land")
	standing.jump_s = 1.25
	assert_str(String(_jump_plan(standing).base)).is_equal("Idle")
	var again := _jumping(4.0, 0.4, AvatarClips.JUMP_LAND, 0.1)
	assert_str(String(_jump_plan(again).jump)).is_equal("Jump_Start")


## No jump without the clips, crouched, downed or seated; a broken pose (NaN) is no jump either.
func test_no_jump_phase_without_the_clips_or_out_of_reach() -> void:
	var rising := _jumping(4.0, 0.5)
	assert_str(String(_plan(rising).base)).is_equal("Idle")
	var partial: Array[StringName] = [AvatarClips.JUMP_START, AvatarClips.JUMP_AIR]
	assert_str(String(AvatarClips.plan(rising, WALK, SPRINT, 0.0, 0.0, partial).jump)).is_empty()
	rising.crouched = true
	assert_str(String(_jump_plan(rising).base)).is_equal("Crouch_Idle")
	rising.crouched = false
	rising.downed = true
	assert_str(String(_jump_plan(rising).base)).is_equal(String(AvatarClips.RAGDOLL))
	rising.downed = false
	rising.posed = true
	assert_str(String(_jump_plan(rising).jump)).is_empty()
	# Without a mode there is no step height to tell a jump from stairs: none.
	(
		assert_str(
			String(AvatarClips.plan_by(_jumping(4.0, 0.5), null, AvatarClips.JUMP_CLIPS).jump)
		)
		. is_empty()
	)
	var broken := _jumping(NAN, 0.5)
	assert_str(String(_jump_plan(broken).jump)).is_empty()
	assert_str(String(_jump_plan(_jumping(4.0, NAN)).jump)).is_empty()
