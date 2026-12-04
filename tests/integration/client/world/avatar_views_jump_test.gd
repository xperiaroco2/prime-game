extends GdUnitTestSuite
## #1772's review: the jump phase another client draws, from the real controller's moves. A local
## PlayerController walks and sprints up stairs whose treads are narrower than its capsule (it
## rests on a stair's edge with its centre over a lower tread) and jumps on the flat. Its feet are
## sampled at the 20 Hz snapshot ticks and drawn as SnapshotBuffer draws them, interpolated at
## 60 Hz; AvatarViews.floor_gap_in() reads the floor under each drawn place and AvatarClips plans
## the phase, carried frame to frame as AvatarViews carries it. Stairs are no jump; a jump is Start
## then Land.

const World := preload("res://tests/integration/client/player/player_test_world.gd")
## Physics frames per snapshot tick (60 Hz over 20 Hz).
const FRAMES_PER_TICK := 3
## The alien's Jump_Start after its take-off and its Jump_Land, seconds (CharacterRig.jump_length).
const START_S := 1.17
const LAND_S := 1.25

var _world: World


func before_test() -> void:
	_world = World.new()
	add_child(_world)


func after_test() -> void:
	_world.free()


func test_walking_up_stairs_is_no_jump() -> void:
	_world.add_stairs(30)
	var path := await _moves(Vector2(0.0, 1.0), false, false, 150)
	assert_float(path.back().y).is_greater(3.0)
	assert_array(_phases(path)).contains_exactly([AvatarClips.NO_JUMP])


func test_sprinting_up_stairs_is_no_jump() -> void:
	_world.add_stairs(30)
	var path := await _moves(Vector2(0.0, 1.0), true, false, 90)
	assert_float(path.back().y).is_greater(3.0)
	assert_array(_phases(path)).contains_exactly([AvatarClips.NO_JUMP])


func test_sprinting_up_stairs_at_a_slant_is_no_jump() -> void:
	_world.add_stairs(30)
	# From the flight's left side, across it to the right while climbing.
	var path := await _moves(Vector2(0.3, 1.0).normalized(), true, false, 80, -1.2)
	assert_float(path.back().y).is_greater(3.0)
	assert_array(_phases(path)).contains_exactly([AvatarClips.NO_JUMP])


func test_a_jump_on_the_flat_plays_start_then_land() -> void:
	var path := await _moves(Vector2.ZERO, false, true, 200)
	var peak := 0.0
	for at: Vector3 in path:
		peak = maxf(peak, at.y)
	assert_float(peak).is_greater(0.9)
	assert_array(_phases(path)).contains_exactly(
		[AvatarClips.NO_JUMP, AvatarClips.JUMP_START, AvatarClips.JUMP_LAND, AvatarClips.NO_JUMP]
	)


## The player's feet each physics frame over `count` frames from x = `x`, moving by `move`
## (sprinting if `sprint`), jumping once on the first frame if `jump`.
func _moves(move: Vector2, sprint: bool, jump: bool, count: int, x := 0.0) -> Array[Vector3]:
	var player := _world.add_player(Vector3(x, 0.0, 0.0))
	await _world.frames(10)
	player.move_input = move
	player.sprint_held = sprint
	player.jump_requested = jump
	var out: Array[Vector3] = []
	for i: int in count:
		await get_tree().physics_frame
		out.append(player.global_position)
	return out


## The phases drawn from `path` sampled at each snapshot tick and interpolated between them at
## 60 Hz, each phase once in the order it began.
func _phases(path: Array[Vector3]) -> Array[StringName]:
	var space := _world.get_world_3d().direct_space_state
	var rules := _world.rules
	var extras: Array[StringName] = []
	extras.append_array(AvatarClips.JUMP_CLIPS)
	var dt := 1.0 / 60.0
	var seen: Array[StringName] = [AvatarClips.NO_JUMP]
	var phase := AvatarClips.NO_JUMP
	var seconds := 0.0
	var last := path[0]
	var tick := 0
	while tick + FRAMES_PER_TICK < path.size():
		var from := path[tick]
		var to := path[tick + FRAMES_PER_TICK]
		for frame: int in FRAMES_PER_TICK:
			var drawn := from.lerp(to, float(frame) / FRAMES_PER_TICK)
			var state := AvatarClips.State.new()
			state.drawn_move = (drawn - last) / dt
			state.yaw = 0.0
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
