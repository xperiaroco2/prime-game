extends GdUnitTestSuite
## PinballTable on the shipped grey table (#1399, #1753; ARCHITECTURE §7.1.22): the table's own 2D
## physics stepped frame by frame, no engine physics. The game is a Pinball.Machine played by hand
## as core/ would (BallLaunched puts its ball on the table, BallLost takes it off), so each test
## reads the reports the table makes: an idle table reads nothing; a launch reports its ball and,
## with the flippers idle, ends in its BallLost; the feel of #1741's plan: a ball resting
## mid-flipper flies past the top lanes from either flipper, a left orbit comes back down to the
## right flipper, a plunge lands in a top lane, and seeded random balls never stick or leave the
## walls; core/'s drops down let the ball through; two wanted balls are two balls; a new game or no
## game drops them; the scene's target ids are the shipped UsePinball's (target_problems); a broken
## scene names each missing part once and stays inert (#1510).

const SHIPPED_STATION := "res://content/stations/pinball.tres"
const BROKEN_SCENE := "res://tests/fixtures/pinball/broken_table.tscn"
const EngineErrors := preload("res://tests/unit/net/messages/engine_errors.gd")
const DT := 1.0 / 60.0
## The top lanes' z (the field's top rail at -0.65).
const LANES_Z := -0.44

var _played: Pinball.Machine
var _table: PinballTable
var _reports: Array[MatchCommand] = []


func before_test() -> void:
	_played = Pinball.Machine.new()
	_played.serial = 1
	_played.player = 2
	_played.balls_left = 3
	_played.rules = _shipped_use().rules
	var spec := (load(PinballTable.SPEC) as PinballTableSpec).duplicate() as PinballTableSpec
	spec.launch_delay_s = 0.05
	_table = PinballTable.new(PinballTable.SCENE, spec)
	_reports.clear()


func test_an_idle_table_reads_nothing_and_reports_nothing() -> void:
	_played.player = -1
	_frames(10)
	assert_bool(_table.was_read()).is_false()
	assert_bool(_table.is_active()).is_false()
	assert_bool(_table.has_ball()).is_false()
	assert_array(_reports).is_empty()
	_table.step(null, DT)
	assert_array(_table.reports()).is_empty()


func test_a_launch_reports_its_ball_and_with_idle_flippers_ends_in_its_loss() -> void:
	_frames(6)
	assert_bool(_table.is_active()).is_true()
	assert_array(_table.errors).is_empty()
	var launched := _reports.filter(
		func(r: MatchCommand) -> bool: return r.kind == Intents.BALL_LAUNCHED
	)
	assert_int(launched.size()).is_equal(1)
	var ball := (launched[0] as MatchCommand).get_int("ball")
	assert_int(ball).is_greater(0)
	assert_bool(_played.balls.has(ball)).is_true()
	var moved := _reports.filter(func(r: MatchCommand) -> bool: return r.kind == Intents.BALL_MOVED)
	assert_int((moved.back() as MatchCommand).get_int("ball")).is_equal(ball)
	assert_bool(_until(func() -> bool: return not _played.in_play, 60 * 60)).is_true()
	var lost := _reports.filter(func(r: MatchCommand) -> bool: return r.kind == Intents.BALL_LOST)
	assert_int(lost.size()).is_equal(1)
	assert_int((lost[0] as MatchCommand).get_int("ball")).is_equal(ball)


## #1741's first feel test: the old table's flipper threw a resting ball at 1.9 m/s, to z -0.27 of
## the -0.60 top. Now a ball resting mid-flipper leaves at least twice as fast and, on a field with
## only its walls (the parts that would turn it lowered), climbs past the top lanes.
func test_a_ball_resting_mid_flipper_flies_past_the_top_lanes_from_either_flipper() -> void:
	_start()
	for part: PinballPhysics.Part in _table.physics.parts:
		if part.kind != PinballPhysics.Kind.WALL and part.kind != PinballPhysics.Kind.GATE:
			part.solid = false
	_played.drops = (1 << _played.rules.drops.size()) - 1
	for index in 2:
		var shot := _shot(index, 0.5)
		var message := "flipper %d: %s" % [index, shot]
		assert_float(shot.x).override_failure_message(message).is_greater(3.8)
		assert_float(shot.y).override_failure_message(message).is_less(LANES_Z)


func test_a_left_orbit_comes_back_down_to_the_right_flipper() -> void:
	_start()
	var physics := _table.physics
	physics.balls.clear()
	# Up the left orbit lane, as a right-flipper shot enters it.
	physics.add_ball(50, Vector2(-0.325, -0.05), Vector2(0.0, -3.0))
	var passed: Array[StringName] = []
	var lowest_right := -9.0
	for _i in 180:
		_step()
		if physics.balls.is_empty():
			break
		var at := physics.balls[0].at
		if at.x > 0.0:
			lowest_right = maxf(lowest_right, at.y)
	for report: MatchCommand in _reports:
		if report.kind == Intents.TARGET_HIT:
			passed.append(StringName(report.get_string("target")))
	assert_array(passed).contains([&"orbit_left", &"spinner"])
	assert_array(passed).not_contains([&"orbit_right"])
	# Down the right channel and the inlane to the right flipper (its pivot at z 0.44).
	assert_float(lowest_right).is_greater(0.38)


func test_a_plunge_lands_in_a_top_lane_for_most_seeds() -> void:
	_start()
	var physics := _table.physics
	var in_lane := 0
	var lanes := _played.rules.lanes
	for seed_value in 20:
		physics.balls.clear()
		physics.events.clear()
		physics.rng.seed = seed_value
		_reports.clear()
		_played.balls.clear()
		_played.in_play = false
		_played.balls_left = 1
		_until(func() -> bool: return not _hits().is_empty(), 4 * 60)
		_played.balls_left = 0
		if not _hits().is_empty() and lanes.has(_hits()[0]):
			in_lane += 1
	assert_int(in_lane).is_greater_equal(16)


## No pocket keeps a ball and no wall lets one out: seeded balls from random places and speeds over
## the field, no flipper held, each ends past the drain (a stuck ball would be lost still after
## stuck_s, an escaped one outside the bounds).
func test_seeded_random_balls_never_stick_or_leave_the_walls() -> void:
	_start()
	var physics := _table.physics
	var rng := RandomNumberGenerator.new()
	rng.seed = 1753
	var problems := PackedStringArray()
	for i in 40:
		physics.balls.clear()
		physics.lost.clear()
		physics.rng.seed = i
		var at := Vector2(rng.randf_range(-0.25, 0.2), rng.randf_range(-0.55, 0.2))
		var heading := Vector2.RIGHT.rotated(rng.randf() * TAU) * rng.randf_range(0.0, 4.0)
		var ball := physics.add_ball(100 + i, at, heading)
		var last := at
		var t := 0.0
		while not physics.balls.is_empty() and t < 30.0:
			last = ball.at
			physics.step(DT)
			t += DT
		if not physics.balls.is_empty():
			problems.append("ball %d still on at %s after 30 s" % [i, ball.at])
		elif last.y < physics.drain - 0.1:
			problems.append("ball %d from %s lost at %s, not at the drain" % [i, at, last])
	assert_array(problems).is_empty()


func test_core_s_drops_down_let_the_ball_through() -> void:
	_start()
	var physics := _table.physics
	var drop := _part(&"drop_2")
	# Straight up the middle into the middle drop.
	physics.add_ball(60, Vector2(-0.025, 0.15), Vector2(0.0, -2.0))
	_frames(20)
	assert_array(_hits()).contains([&"drop_2"])
	assert_bool(drop.solid).is_true()
	_reports.clear()
	physics.balls.clear()
	_played.drops = 1 << _played.rules.drops.find(&"drop_2")
	var through := physics.add_ball(61, Vector2(-0.025, 0.15), Vector2(0.0, -2.0))
	var farthest := 9.0
	for _i in 12:
		_step()
		farthest = minf(farthest, through.at.y)
	assert_bool(drop.solid).is_false()
	assert_array(_hits()).not_contains([&"drop_2"])
	# Past the drop line (z -0.02) into the dock's lane.
	assert_float(farthest).is_less(-0.08)


func test_two_wanted_balls_are_two_balls_on_the_table() -> void:
	_played.wanted = 2
	_frames(30)
	var launched := _reports.filter(
		func(r: MatchCommand) -> bool: return r.kind == Intents.BALL_LAUNCHED
	)
	assert_int(launched.size()).is_equal(2)
	assert_int(_table.physics.balls.size()).is_equal(2)
	var ids: Array[int] = []
	for report: MatchCommand in _table.reports():
		if report.kind == Intents.BALL_MOVED:
			ids.append(report.get_int("ball"))
	assert_array(ids).contains_exactly_in_any_order(_played.balls.keys())


func test_a_new_game_or_no_game_drops_the_balls_and_rests_the_flippers() -> void:
	_played.left = true
	_frames(10)
	assert_bool(_table.has_ball()).is_true()
	assert_float(_table.flipper_angle(0)).is_greater(0.5)
	_played.serial = 2
	_table.step(_played, DT)
	assert_bool(_table.has_ball()).is_false()
	_played.player = -1
	_table.step(_played, DT)
	assert_bool(_table.is_active()).is_false()
	assert_float(_table.flipper_angle(0)).is_equal(0.0)


func test_the_scene_s_targets_are_the_shipped_game_s() -> void:
	_start()
	var ids := _table.target_ids()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var shipped: Array[StringName] = []
	for target: PinballTarget in _shipped_use().targets:
		shipped.append(target.id)
	shipped.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	assert_array(ids).is_equal(shipped)


func test_the_target_problems_name_each_id_the_scene_and_the_game_do_not_share() -> void:
	var points: Dictionary[StringName, int] = {}
	for target: PinballTarget in _shipped_use().targets:
		points[target.id] = 1
	# Not read yet: nothing to compare.
	assert_bool(_table.was_read()).is_false()
	assert_array(_table.target_problems({})).is_empty()
	_table.step(_played, DT)
	assert_bool(_table.was_read()).is_true()
	assert_array(_table.target_problems(points)).is_empty()
	# A scene target the game lacks (its hit would be a table bug), and a game target the scene
	# lacks (never hit).
	var other := points.duplicate()
	other.erase(&"dock")
	other[&"no_such_target"] = 1
	var found := _table.target_problems(other)
	assert_int(found.size()).is_equal(2)
	assert_str(found[0]).contains("has a target dock the game's targets lack")
	assert_str(found[1]).contains("has no target no_such_target of the game's")


func test_a_broken_scene_names_each_missing_part_once_and_leaves_the_table_inert() -> void:
	var broken := PinballTable.new(BROKEN_SCENE, _table.spec())
	var logged := EngineErrors.new()
	logged.start()
	broken.step(_played, DT)
	broken.step(_played, DT)
	logged.stop()
	assert_bool(broken.was_read()).is_true()
	assert_bool(broken.is_active()).is_false()
	assert_bool(broken.has_ball()).is_false()
	assert_array(broken.reports()).is_empty()
	var text := "\n".join(broken.errors)
	assert_int(broken.errors.size()).is_equal(4)
	for part: String in ["FlipperLeft", "FlipperRight", "Marker3D BallStart", "Marker3D Drain"]:
		assert_str(text).contains("has no %s" % part)
	# Each pushed once, when the scene was read; the second step reads nothing again.
	var pushed := "\n".join(logged.snapshot())
	for problem: String in broken.errors:
		assert_int(pushed.count(problem)).is_equal(1)
	# A table that cannot run compares no targets.
	assert_array(broken.target_problems({&"bumper": 1})).is_empty()
	assert_array(broken.target_problems({&"no_such_target": 1})).is_empty()
	assert_array(broken.target_problems({})).is_empty()


# The game followed and the scene read, no ball launched yet (none left to launch).
func _start() -> void:
	_played.balls_left = 0
	_table.step(_played, DT)
	_table.reports()


# A ball resting on flipper `index` at `t` of its length, then the flipper up: its top speed and the
# lowest z (the farthest up the table) it reaches in two seconds.
func _shot(index: int, t: float) -> Vector2:
	var physics := _table.physics
	physics.balls.clear()
	var flipper := physics.flippers[index]
	var along := flipper.tip() - flipper.pivot
	var up := Vector2(along.y, -along.x).normalized()
	if up.y > 0.0:
		up = -up
	var radius := lerpf(flipper.base_r, flipper.tip_r, t)
	var at := flipper.pivot + along * t + up * (radius + physics.spec.ball_radius_m + 0.001)
	physics.add_ball(70 + index, at, Vector2.ZERO)
	_played.left = index == 0
	_played.right = index == 1
	var top := 9.0
	var fastest := 0.0
	for _i in 120:
		_table.step(_played, DT)
		if physics.balls.is_empty():
			break
		top = minf(top, physics.balls[0].at.y)
		fastest = maxf(fastest, physics.balls[0].velocity.length())
	_played.left = false
	_played.right = false
	physics.balls.clear()
	_table.reports()
	return Vector2(fastest, top)


func _part(id: StringName) -> PinballPhysics.Part:
	for part: PinballPhysics.Part in _table.physics.parts:
		if part.target == id:
			return part
	return null


func _frames(count: int) -> void:
	for _i in count:
		_step()


func _until(done: Callable, most: int) -> bool:
	for _i in most:
		if done.call():
			return true
		_step()
	return done.call()


# One frame: the table steps and its reports change `_played` as core/ would.
func _step() -> void:
	_table.step(_played, DT)
	for report: MatchCommand in _table.reports():
		_reports.append(report)
		if report.get_int("game") != _played.serial:
			continue
		var ball := report.get_int("ball", -1)
		if report.kind == Intents.BALL_LAUNCHED and not _played.balls.has(ball):
			_played.balls[ball] = null
			_played.in_play = true
		elif report.kind == Intents.BALL_LOST and _played.balls.has(ball):
			_played.balls.erase(ball)
			_played.in_play = not _played.balls.is_empty()
			if not _played.in_play:
				_played.balls_left -= 1


func _hits() -> Array[StringName]:
	var hits: Array[StringName] = []
	for report: MatchCommand in _reports:
		if report.kind == Intents.TARGET_HIT:
			hits.append(StringName(report.get_string("target")))
	return hits


func _shipped_use() -> UsePinball:
	var kind := load(SHIPPED_STATION) as StationKind
	for rule: Rule in kind.actions:
		for effect: RuleEffect in rule.effects:
			if effect is UsePinball:
				return effect as UsePinball
	return null
