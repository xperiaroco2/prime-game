extends GdUnitTestSuite
## #1772's review: the jump phase another client draws, from the real controller's moves. A local
## PlayerController walks and sprints up stairs (treads narrower than its capsule: it rests on a
## stair's edge with its centre over a lower tread, and a second flight of low risers), and
## jumps: on the flat, beside a wall, onto a box from close by, while walking up stairs. Its feet
## are sampled at the 20 Hz snapshot ticks (each of the three physics frames a tick may fall on)
## and drawn as SnapshotBuffer draws them, interpolated between the ticks (DRAWS a tick);
## AvatarViews.floor_gap_in() reads the floor under each drawn place and AvatarClips plans the
## phase, carried frame to frame as AvatarViews carries it. Stairs are no jump; a jump is Start
## then Land.

const World := preload("res://tests/integration/client/player/player_test_world.gd")
## Physics frames per snapshot tick (60 Hz over 20 Hz), and draws per tick.
const FRAMES_PER_TICK := 3
const DRAWS := 4
## The alien's Jump_Start after its take-off and its Jump_Land, seconds (CharacterRig.jump_length).
const START_S := 1.17
const LAND_S := 1.25
const JUMP: Array[StringName] = [
	AvatarClips.NO_JUMP, AvatarClips.JUMP_START, AvatarClips.JUMP_LAND, AvatarClips.NO_JUMP
]
const NONE: Array[StringName] = [AvatarClips.NO_JUMP]

var _world: World


func before_test() -> void:
	_world = World.new()
	add_child(_world)


func after_test() -> void:
	_world.free()


func test_walking_up_stairs_is_no_jump() -> void:
	_world.add_stairs(30)
	var path := await _moves(Vector2(0.0, 1.0), false, -1, 150)
	assert_float(path.back().y).is_greater(3.0)
	_assert_phases(path, NONE)


func test_sprinting_up_stairs_is_no_jump() -> void:
	_world.add_stairs(30)
	var path := await _moves(Vector2(0.0, 1.0), true, -1, 90)
	assert_float(path.back().y).is_greater(3.0)
	_assert_phases(path, NONE)


func test_sprinting_up_stairs_at_a_slant_is_no_jump() -> void:
	_world.add_stairs(30)
	# From the flight's left side, across it to the right while climbing.
	var path := await _moves(Vector2(0.3, 1.0).normalized(), true, -1, 80, Vector3(-1.2, 0.0, 0.0))
	assert_float(path.back().y).is_greater(3.0)
	_assert_phases(path, NONE)


## Down a flight of low risers from its top at a walk, facing down it: the controller leaves the
## treads and falls along them, up to 0.56 m over the floor under the capsule, under
## AvatarClips.FALL_GAP_M: never Air.
func test_walking_down_stairs_is_no_jump() -> void:
	_world.add_stairs(40, 0.18, 0.25)
	var path := await _moves(Vector2(0.0, 1.0), false, -1, 120, Vector3(0.0, 7.2, -12.5), PI)
	assert_float(path.back().y).is_less(4.0)
	_assert_phases(path, NONE)


## At a sprint down the same flight the body flies off the stairs, higher over them than
## AvatarClips.FALL_GAP_M, and draws as the fall it is: Air, then Land on the stairs.
func test_sprinting_down_stairs_flies_and_draws_as_a_fall() -> void:
	_world.add_stairs(40, 0.18, 0.25)
	var path := await _moves(Vector2(0.0, 1.0), true, -1, 80, Vector3(0.0, 7.2, -12.5), PI)
	var space := _world.get_world_3d().direct_space_state
	var highest := 0.0
	for at: Vector3 in path:
		var gap := AvatarViews.floor_gap_in(space, at, 0.4, 0.9)
		if is_finite(gap):
			highest = maxf(highest, gap)
	assert_float(highest).is_greater(AvatarClips.FALL_GAP_M)
	for offset: int in FRAMES_PER_TICK:
		assert_array(_phases(path.slice(offset))).contains([AvatarClips.JUMP_AIR])


func test_low_risers_at_a_walk_are_no_jump() -> void:
	_world.add_stairs(40, 0.18, 0.25)
	var path := await _moves(Vector2(0.0, 1.0), false, -1, 120)
	assert_float(path.back().y).is_greater(2.0)
	_assert_phases(path, NONE)


func test_a_jump_on_the_flat_plays_start_then_land() -> void:
	var path := await _moves(Vector2.ZERO, false, 0, 200)
	var peak := 0.0
	for at: Vector3 in path:
		peak = maxf(peak, at.y)
	assert_float(peak).is_greater(0.9)
	_assert_phases(path, JUMP)


func test_a_jump_beside_a_wall_plays_start_then_land() -> void:
	# A wall 0.05 m off the capsule's side: the ring's probe beside it stands over the floor.
	_world.add_box(Vector3(0.95, 1.5, 0.0), Vector3(0.2, 3.0, 4.0))
	_assert_phases(await _moves(Vector2.ZERO, false, 0, 200), JUMP)


## The review's miss: hopping onto a 0.45 m box from close by, the capsule's rounded bottom reaches
## over the box before the feet clear it.
func test_a_hop_onto_a_box_plays_start_then_land_on_it() -> void:
	_world.add_box(Vector3(0.0, 0.225, -5.0), Vector3(4.0, 0.45, 8.2))
	var path := await _moves(Vector2(0.0, 1.0), false, 0, 120)
	assert_float(path.back().y).is_equal_approx(0.45, 0.05)
	_assert_phases(path, JUMP)


## A jump while walking up stairs (the review's case, kept as it is): the stairs rise under the
## jump about as fast as it does (on this 45-degree flight the body rises only about 0.14 m over
## the same walk without the jump), so the feet never clear the floor under the capsule by the step
## height and it draws as the climb, no phase (ARCHITECTURE §4.7.53).
func test_a_jump_while_walking_up_stairs_draws_as_the_climb() -> void:
	_world.add_stairs(30)
	var path := await _moves(Vector2(0.0, 1.0), false, 30, 90)
	var climb := await _moves(Vector2(0.0, 1.0), false, -1, 90, Vector3(1.0, 0.0, 0.0))
	var lift := 0.0
	for i: int in path.size():
		lift = maxf(lift, path[i].y - climb[i].y)
	assert_float(lift).is_greater(0.1)
	_assert_phases(path, NONE)


## The player's feet each physics frame over `count` frames from `at` turned by `yaw`, moving by
## `move` (sprinting if `sprint`), jumping on frame `jump_at` (none: -1).
func _moves(
	move: Vector2, sprint: bool, jump_at: int, count: int, at := Vector3.ZERO, yaw := 0.0
) -> Array[Vector3]:
	var player := _world.add_player(at)
	player.rotation.y = yaw
	await _world.frames(10)
	player.move_input = move
	player.sprint_held = sprint
	var out: Array[Vector3] = []
	for i: int in count:
		if i == jump_at:
			player.jump_requested = true
		await get_tree().physics_frame
		out.append(player.global_position)
	return out


## The phases of `path` are `want` with the ticks on each of the three frames of a tick.
func _assert_phases(path: Array[Vector3], want: Array[StringName]) -> void:
	for offset: int in FRAMES_PER_TICK:
		var seen := _phases(path.slice(offset))
		assert_array(seen).override_failure_message("offset %d: %s" % [offset, seen]).is_equal(want)


## The phases drawn from `path` sampled at each snapshot tick and drawn DRAWS times between them,
## each phase once in the order it began.
func _phases(path: Array[Vector3]) -> Array[StringName]:
	var space := _world.get_world_3d().direct_space_state
	var rules := _world.rules
	var extras: Array[StringName] = []
	extras.append_array(AvatarClips.JUMP_CLIPS)
	var dt := FRAMES_PER_TICK / 60.0 / DRAWS
	var seen: Array[StringName] = [AvatarClips.NO_JUMP]
	var phase := AvatarClips.NO_JUMP
	var seconds := 0.0
	var last := path[0]
	var tick := 0
	while tick + FRAMES_PER_TICK < path.size():
		var from := path[tick]
		var to := path[tick + FRAMES_PER_TICK]
		for draw: int in DRAWS:
			var drawn := from.lerp(to, float(draw) / DRAWS)
			var state := AvatarClips.State.new()
			state.drawn_move = (drawn - last) / dt
			state.floor_gap_m = AvatarViews.floor_gap_in(
				space, drawn, rules.capsule_radius_m, rules.capsule_height_m * 0.5
			)
			state.jump = phase
			state.jump_s = seconds
			state.start_s = START_S
			state.land_s = LAND_S
			var plan := AvatarClips.plan_by(state, rules, extras)
			seconds = seconds + dt if plan.jump == phase else 0.0
			phase = plan.jump
			if seen.back() != phase:
				seen.append(phase)
			last = drawn
		tick += FRAMES_PER_TICK
	return seen
