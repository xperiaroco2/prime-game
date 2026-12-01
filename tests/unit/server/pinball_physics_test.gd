extends GdUnitTestSuite
## The pinball's own 2D physics (#1753; ARCHITECTURE §7.1.22): PinballPhysics on small built
## tables, no scene. A ball rolls down the slope; a wall gives back its bounce and a fast ball never
## passes a thin rail; a turning flipper throws a resting ball and a resting one does not; a pop
## kicks within its jitter and a target reports once per touch; a lowered drop lets the ball pass; a
## gate stops a ball from one side only; a lane reports each entry, an orbit only going up, a
## spinner a turn per its speed; the dock catches a slow ball, holds it and throws it, and lets a
## fast one pass; two balls meet; a still ball is lost unless a flipper is held; a drained ball is
## lost; one seed plays one path.

const DT := 1.0 / 60.0

var _spec: PinballTableSpec


func before_test() -> void:
	_spec = PinballTableSpec.new()


func test_a_free_ball_rolls_down_the_slope() -> void:
	var physics := _open()
	var ball := physics.add_ball(1, Vector2.ZERO, Vector2.ZERO)
	_run(physics, 0.5)
	# v = a t with a little damping: about 0.75 m/s down the table after half a second.
	assert_float(ball.velocity.y).is_between(0.7, 0.76)
	assert_float(absf(ball.velocity.x)).is_less(0.0001)
	assert_float(ball.at.y).is_greater(0.17)


func test_a_wall_gives_back_its_bounce() -> void:
	var physics := _open()
	var wall := _part(physics, PinballPhysics.Kind.WALL, &"", 0.35)
	physics.add_edge(wall, Vector2(0.2, -0.5), Vector2(0.2, 0.5), 0.0)
	physics.finish()
	_spec.slope_mps2 = 0.0
	var ball := physics.add_ball(1, Vector2(0.0, 0.0), Vector2(2.0, 0.0))
	_run(physics, 0.2)
	assert_float(ball.velocity.x).is_between(-0.71, -0.69)
	assert_float(ball.at.x).is_less_equal(0.2 - _spec.ball_radius_m + 0.0001)


func test_a_ball_at_the_speed_cap_never_passes_a_thin_rail() -> void:
	var physics := _open()
	var rail := _part(physics, PinballPhysics.Kind.WALL, &"", 0.35)
	physics.add_box(rail, Transform2D(PI / 2.0, Vector2(0.1, 0.0)), Vector2(0.3, 0.003))
	physics.finish()
	_spec.slope_mps2 = 0.0
	for angle_deg: float in [0.0, 20.0, -35.0, 60.0]:
		physics.balls.clear()
		var heading := Vector2.RIGHT.rotated(deg_to_rad(angle_deg)) * _spec.speed_cap_mps
		var ball := physics.add_ball(1, Vector2(-0.05, 0.0), heading)
		_run(physics, 0.1)
		assert_float(ball.at.x).override_failure_message("at %s°" % angle_deg).is_less(0.1)


func test_a_turning_flipper_throws_a_resting_ball_and_a_resting_one_does_not() -> void:
	var physics := _open()
	var flipper := _flipper(physics)
	physics.finish()
	var resting := _on_flipper(physics, flipper, 0.6)
	_run(physics, 0.05)
	assert_float(resting.velocity.length()).is_less(0.2)
	flipper.held = true
	var fastest := 0.0
	for _i in 12:
		physics.step(DT)
		fastest = maxf(fastest, resting.velocity.length())
	# The surface at 0.6 of 0.105 m turning 55° in 25 ms moves about 2.4 m/s: the ball leaves faster.
	assert_float(fastest).is_greater(2.5)
	assert_float(resting.velocity.y).is_less(0.0)


func test_a_held_flipper_turns_up_in_its_time_and_back_in_its_own() -> void:
	var physics := _open()
	var flipper := _flipper(physics)
	physics.finish()
	flipper.held = true
	physics.step(0.02)
	assert_float(flipper.turned()).is_between(deg_to_rad(40.0), deg_to_rad(48.0))
	physics.step(0.01)
	assert_float(flipper.turned()).is_equal_approx(deg_to_rad(55.0), 0.0001)
	flipper.held = false
	physics.step(0.04)
	assert_float(flipper.turned()).is_between(deg_to_rad(26.0), deg_to_rad(29.0))
	physics.step(0.05)
	assert_float(flipper.turned()).is_equal_approx(0.0, 0.0001)


func test_a_pop_kicks_within_its_jitter_and_reports_once_per_touch() -> void:
	var physics := _open()
	_spec.slope_mps2 = 0.0
	var pop := _part(physics, PinballPhysics.Kind.POP, &"pop", 0.0)
	physics.parts[pop].kick = 1.8
	physics.add_circle(pop, Vector2(0.1, 0.0), 0.03)
	physics.finish()
	var ball := physics.add_ball(1, Vector2(0.0, 0.0), Vector2(0.5, 0.0))
	_run(physics, 0.3)
	assert_array(physics.events).contains_exactly([Vector2i(1, pop)])
	# Thrown back: the kick (1.8 m/s, ±10%) after the bounce.
	assert_float(-ball.velocity.x).is_between(1.8 * 0.9 * 0.98, 1.8 * 1.1 + 0.01)


func test_a_lowered_drop_lets_the_ball_pass() -> void:
	var physics := _open()
	_spec.slope_mps2 = 0.0
	var drop := _part(physics, PinballPhysics.Kind.DROP, &"drop_1", 0.3)
	physics.add_box(drop, Transform2D(0.0, Vector2(0.1, 0.0)), Vector2(0.006, 0.022))
	physics.finish()
	var ball := physics.add_ball(1, Vector2(0.0, 0.0), Vector2(1.0, 0.0))
	_run(physics, 0.2)
	assert_float(ball.velocity.x).is_less(0.0)
	assert_array(physics.events).contains_exactly([Vector2i(1, drop)])
	physics.events.clear()
	physics.balls.clear()
	physics.parts[drop].solid = false
	var through := physics.add_ball(2, Vector2(0.0, 0.0), Vector2(1.0, 0.0))
	_run(physics, 0.2)
	assert_float(through.at.x).is_greater(0.15)
	assert_array(physics.events).is_empty()


## A drop scores only from its face (#1753's review: a ball falling off a pop onto a drop's back
## lowered the bank); from the back it bounces and reports nothing.
func test_a_drop_scores_from_its_face_only() -> void:
	var physics := _open()
	_spec.slope_mps2 = 0.0
	var drop := _part(physics, PinballPhysics.Kind.DROP, &"drop_1", 0.3)
	# Its face toward +y (the player), as the scene's drops.
	physics.parts[drop].front = Vector2(0.0, 1.0)
	physics.add_box(drop, Transform2D(0.0, Vector2.ZERO), Vector2(0.022, 0.006))
	physics.finish()
	var behind := physics.add_ball(1, Vector2(0.0, -0.1), Vector2(0.0, 1.0))
	_run(physics, 0.2)
	assert_float(behind.velocity.y).is_less(0.0)
	assert_array(physics.events).is_empty()
	physics.balls.clear()
	physics.add_ball(2, Vector2(0.0, 0.1), Vector2(0.0, -1.0))
	_run(physics, 0.2)
	assert_array(physics.events).contains_exactly([Vector2i(2, drop)])


## The dock holds one ball at a time: a second slow ball meets the held one and rolls on.
func test_the_dock_holds_one_ball_at_a_time() -> void:
	var physics := _open()
	_spec.slope_mps2 = 0.0
	var dock := _part(physics, PinballPhysics.Kind.DOCK, &"dock", 0.0)
	physics.parts[dock].eject = Vector2(1.0, 0.0)
	physics.add_circle(dock, Vector2(0.1, 0.0), 0.028)
	physics.finish()
	var first := physics.add_ball(1, Vector2(0.0, 0.0), Vector2(0.8, 0.0))
	_run(physics, 0.3)
	assert_float(first.held_s).is_greater(0.0)
	var second := physics.add_ball(2, Vector2(0.1, 0.12), Vector2(0.0, -0.8))
	_run(physics, 0.3)
	assert_float(second.held_s).is_less(0.0)
	assert_float(second.at.distance_to(first.at)).is_greater_equal(
		_spec.ball_radius_m * 2.0 - 0.0001
	)
	assert_int(physics.events.count(Vector2i(2, dock))).is_equal(0)


func test_a_gate_stops_a_ball_from_its_side_only() -> void:
	var physics := _open()
	_spec.slope_mps2 = 0.0
	var gate := _part(physics, PinballPhysics.Kind.GATE, &"", 0.35)
	# Solid for a ball on its -y side (up the table).
	physics.parts[gate].side = Vector2(0.0, -1.0)
	physics.add_edge(gate, Vector2(-0.1, 0.0), Vector2(0.1, 0.0), 0.003)
	physics.finish()
	var up := physics.add_ball(1, Vector2(0.0, 0.1), Vector2(0.0, -1.5))
	var down := physics.add_ball(2, Vector2(0.06, -0.1), Vector2(0.0, 1.5))
	_run(physics, 0.15)
	assert_float(up.at.y).is_less(-0.05)
	assert_float(down.at.y).is_less(0.0)
	assert_float(down.velocity.y).is_less(0.0)


func test_sensors_report_lanes_on_entry_orbits_going_up_and_spinner_turns() -> void:
	var physics := _open()
	_spec.slope_mps2 = 0.0
	var lane := _part(physics, PinballPhysics.Kind.LANE, &"lane_1", 0.0)
	physics.add_box(lane, Transform2D(0.0, Vector2(0.0, -0.1)), Vector2(0.03, 0.01))
	var orbit := _part(physics, PinballPhysics.Kind.ORBIT, &"orbit_left", 0.0)
	physics.add_box(orbit, Transform2D(0.0, Vector2(0.2, -0.1)), Vector2(0.03, 0.01))
	var spinner := _part(physics, PinballPhysics.Kind.SPINNER, &"spinner", 0.0)
	physics.add_box(spinner, Transform2D(0.0, Vector2(0.4, -0.1)), Vector2(0.03, 0.005))
	physics.finish()
	physics.add_ball(1, Vector2(0.0, 0.0), Vector2(0.0, -1.0))
	physics.add_ball(2, Vector2(0.2, 0.0), Vector2(0.0, -1.0))
	physics.add_ball(3, Vector2(0.4, 0.0), Vector2(0.0, -1.0))
	_run(physics, 0.2)
	assert_int(physics.events.count(Vector2i(1, lane))).is_equal(1)
	assert_int(physics.events.count(Vector2i(2, orbit))).is_equal(1)
	# 1 m/s at 3 turns per m/s: three turns.
	assert_int(physics.events.count(Vector2i(3, spinner))).is_equal(3)
	physics.events.clear()
	physics.balls.clear()
	physics.add_ball(4, Vector2(0.2, -0.2), Vector2(0.0, 1.0))
	_run(physics, 0.2)
	assert_array(physics.events).is_empty()


func test_the_dock_holds_a_slow_ball_throws_it_and_lets_a_fast_one_pass() -> void:
	var physics := _open()
	_spec.slope_mps2 = 0.0
	var dock := _part(physics, PinballPhysics.Kind.DOCK, &"dock", 0.0)
	physics.parts[dock].eject = Vector2(1.0, 0.0)
	physics.add_circle(dock, Vector2(0.1, 0.0), 0.028)
	physics.finish()
	var slow := physics.add_ball(1, Vector2(0.0, 0.0), Vector2(0.8, 0.0))
	_run(physics, 0.3)
	assert_array(physics.events).contains_exactly([Vector2i(1, dock)])
	assert_vector(slow.at).is_equal(Vector2(0.1, 0.0))
	assert_float(slow.held_s).is_greater(0.0)
	_run(physics, _spec.dock_hold_s)
	assert_float(slow.velocity.x).is_greater(_spec.dock_eject_mps * 0.85)
	_run(physics, 0.3)
	assert_int(physics.events.size()).is_equal(1)
	physics.events.clear()
	physics.balls.clear()
	var fast := physics.add_ball(2, Vector2(0.0, 0.0), Vector2(3.0, 0.0))
	_run(physics, 0.15)
	assert_array(physics.events).is_empty()
	assert_float(fast.at.x).is_greater(0.3)


func test_two_balls_meet_and_trade_their_speed() -> void:
	var physics := _open()
	_spec.slope_mps2 = 0.0
	physics.finish()
	var one := physics.add_ball(1, Vector2(0.0, 0.0), Vector2(1.0, 0.0))
	var other := physics.add_ball(2, Vector2(0.1, 0.0), Vector2.ZERO)
	_run(physics, 0.2)
	assert_float(one.velocity.x).is_between(0.0, 0.1)
	assert_float(other.velocity.x).is_between(0.9, 1.0)
	assert_float(other.at.x - one.at.x).is_greater_equal(_spec.ball_radius_m * 2.0 - 0.0001)


func test_a_still_ball_is_lost_unless_a_flipper_is_held() -> void:
	var physics := _open()
	_spec.slope_mps2 = 0.0
	_spec.stuck_s = 0.5
	var flipper := _flipper(physics)
	physics.finish()
	flipper.held = true
	physics.add_ball(1, Vector2(0.3, -0.3), Vector2.ZERO)
	_run(physics, 1.0)
	assert_array(physics.lost).is_empty()
	flipper.held = false
	_run(physics, 0.6)
	assert_array(physics.lost).contains_exactly([1])
	assert_array(physics.balls).is_empty()


func test_a_ball_past_the_drain_or_outside_the_bounds_is_lost() -> void:
	var physics := _open()
	physics.finish()
	physics.add_ball(1, Vector2(0.0, 0.59), Vector2(0.0, 0.5))
	physics.add_ball(2, Vector2(0.65, 0.0), Vector2(2.0, 0.0))
	_run(physics, 0.2)
	assert_array(physics.lost).contains_exactly_in_any_order([1, 2])


func test_one_seed_plays_one_path() -> void:
	var paths: Array[Vector2] = []
	for _run_index in 2:
		var physics := _open()
		var pop := _part(physics, PinballPhysics.Kind.POP, &"pop", 0.5)
		physics.parts[pop].kick = 1.8
		physics.add_circle(pop, Vector2(0.0, 0.2), 0.03)
		physics.finish()
		physics.rng.seed = 42
		var ball := physics.add_ball(1, Vector2(0.01, 0.0), Vector2.ZERO)
		_run(physics, 1.0)
		paths.append(ball.at)
	assert_vector(paths[0]).is_equal(paths[1])


# An open field 1.2 x 1.4 m: no edges, the drain at 0.6, the bounds about it.
func _open() -> PinballPhysics:
	var physics := PinballPhysics.new(_spec)
	physics.drain = 0.6
	physics.bounds = Rect2(-0.6, -0.7, 1.2, 1.4)
	return physics


func _part(
	physics: PinballPhysics, kind: PinballPhysics.Kind, target: StringName, bounce: float
) -> int:
	var part := PinballPhysics.Part.new()
	part.kind = kind
	part.target = target
	part.bounce = bounce
	return physics.add_part(part)


# A left flipper at the origin, resting 30° down to the right, 0.105 m from pivot to tip.
func _flipper(physics: PinballPhysics) -> PinballPhysics.Flipper:
	var flipper := PinballPhysics.Flipper.new()
	flipper.pivot = Vector2.ZERO
	flipper.rest = deg_to_rad(30.0)
	flipper.up_sign = -1.0
	flipper.length = 0.105
	flipper.base_r = 0.014
	flipper.tip_r = 0.007
	physics.add_flipper(flipper)
	return flipper


# A ball resting on `flipper`'s top at `t` of its length, held there by a wall below its tip.
func _on_flipper(
	physics: PinballPhysics, flipper: PinballPhysics.Flipper, t: float
) -> PinballPhysics.Ball:
	var along := flipper.tip() - flipper.pivot
	var up := Vector2(along.y, -along.x).normalized()
	var radius := lerpf(flipper.base_r, flipper.tip_r, t)
	_spec.slope_mps2 = 0.0
	return physics.add_ball(
		1, flipper.pivot + along * t + up * (radius + _spec.ball_radius_m), Vector2.ZERO
	)


func _run(physics: PinballPhysics, seconds: float) -> void:
	var t := 0.0
	while t < seconds - 0.0001:
		physics.step(DT)
		t += DT
