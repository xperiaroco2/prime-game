extends GdUnitTestSuite
## PinballLights (#1760, ARCHITECTURE §4.7.63): the table's lights from the own ClientPinball and
## its PinballMoments alone, every number PinballFeel's. Pure: driven by step() and hit().

const INSERTS: Array[StringName] = [
	&"InsertLane1",
	&"InsertLane2",
	&"InsertLane3",
	&"InsertDrop1",
	&"InsertDrop2",
	&"InsertDrop3",
	&"InsertDock1",
	&"InsertDock2",
	&"InsertDock3",
	&"InsertDock4",
	&"InsertDock5",
	&"InsertDock6",
	&"InsertDock7",
	&"InsertMultiplier1",
	&"InsertMultiplier2",
	&"InsertMultiplier3",
	&"InsertMultiplier4",
	&"InsertOrbitLeft",
	&"InsertOrbitRight",
	&"InsertSave",
]

var _lights: PinballLights
var _pinball: ClientPinball


func before_test() -> void:
	_lights = PinballLights.new()
	_lights.chase = INSERTS.duplicate()
	_lights.orbits = [&"orbit_left", &"orbit_right"]
	_lights.combo_s = 3.0
	_pinball = ClientPinball.new()
	_pinball.game = 1
	_pinball.player = 2
	_pinball.in_play = true
	_pinball.balls_left = 3
	_lights.step(0.0, _pinball)


func _lit() -> Array[StringName]:
	var lit: Array[StringName] = []
	for insert in INSERTS:
		if _lights.level(insert, _pinball) > 0.5:
			lit.append(insert)
	return lit


func _moment(fields: Dictionary) -> Dictionary:
	var moment := {
		"game": 1,
		"target": &"",
		"ball": 1,
		"points": 100,
		"skill": false,
		"combo": false,
		"jackpot": false,
		"multiball": false,
		"saved": false,
	}
	moment.merge(fields, true)
	return moment


func test_a_hit_body_flashes_for_the_flash_s_alone() -> void:
	_lights.hit(_moment({"target": &"pop"}), &"Pop2")
	assert_bool(_lights.flashing(&"Pop2")).is_true()
	assert_bool(_lights.flashing(&"Pop1")).is_false()
	_lights.step(PinballFeel.FLASH_S * 0.9, _pinball)
	assert_bool(_lights.flashing(&"Pop2")).is_true()
	_lights.step(PinballFeel.FLASH_S * 0.2, _pinball)
	assert_bool(_lights.flashing(&"Pop2")).is_false()


func test_the_inserts_follow_the_state() -> void:
	_pinball.lanes = 0b101
	_pinball.drops = 0b010
	_pinball.multiplier = 3
	(
		assert_array(_lit())
		. contains_exactly(
			[
				&"InsertLane1",
				&"InsertLane3",
				&"InsertDrop2",
				&"InsertMultiplier1",
				&"InsertMultiplier2",
			]
		)
	)
	_pinball.multiplier = 5
	assert_array(_lit()).contains(
		[&"InsertMultiplier1", &"InsertMultiplier2", &"InsertMultiplier3", &"InsertMultiplier4"]
	)


func test_the_skill_lane_and_the_save_blink() -> void:
	_pinball.skill_lane = 1
	_pinball.saving = true
	var half := 0.5 / PinballFeel.BLINK_HZ
	assert_array(_lit()).contains_exactly([&"InsertLane2", &"InsertSave"])
	_lights.step(half, _pinball)
	assert_array(_lit()).is_empty()
	_lights.step(half, _pinball)
	assert_array(_lit()).contains_exactly([&"InsertLane2", &"InsertSave"])


func test_the_dock_ring_runs_round_while_the_dock_is_lit() -> void:
	_pinball.dock_lit = true
	var first := _lit()
	assert_int(first.size()).is_equal(PinballFeel.RING_LIT)
	for insert in first:
		assert_str(String(insert)).starts_with(PinballLights.DOCK)
	_lights.step(1.0 / PinballFeel.RING_HZ, _pinball)
	var next := _lit()
	assert_int(next.size()).is_equal(PinballFeel.RING_LIT)
	assert_array(next).is_not_equal(first)
	_pinball.dock_lit = false
	assert_array(_lit()).is_empty()


func test_an_orbit_hit_blinks_the_other_arrow_for_the_combo_window() -> void:
	_lights.hit(_moment({"target": &"orbit_left"}), &"")
	assert_array(_lit()).contains_exactly([&"InsertOrbitRight"])
	_lights.step(_lights.combo_s + 0.01, _pinball)
	_lights.time = ceilf(_lights.time)
	assert_array(_lit()).is_empty()
	_lights.combo_s = 0.0
	_lights.hit(_moment({"target": &"orbit_right"}), &"")
	assert_array(_lit()).is_empty()


func test_the_multiball_lights_both_arrows_blinking() -> void:
	_pinball.multiball = true
	assert_array(_lit()).contains_exactly([&"InsertOrbitLeft", &"InsertOrbitRight"])


func test_the_skill_shot_and_the_jackpot_flash_the_field() -> void:
	assert_float(_lights.field_flash()).is_equal(0.0)
	_lights.hit(_moment({"skill": true}), &"")
	assert_float(_lights.field_flash()).is_equal(PinballFeel.FIELD_FLASH_ALPHA)
	assert_int(_lit().size()).is_equal(INSERTS.size())
	_lights.step(PinballFeel.FIELD_FLASH_S, _pinball)
	assert_float(_lights.field_flash()).is_equal(0.0)
	_lights.hit(_moment({"jackpot": true}), &"")
	assert_float(_lights.field_flash()).is_greater(0.0)


func test_the_multiball_start_blinks_every_light_and_pulses_the_strips() -> void:
	_lights.hit(_moment({"multiball": true}), &"")
	assert_int(_lit().size()).is_equal(INSERTS.size())
	_lights.step(0.5 / PinballFeel.BLINK_HZ, _pinball)
	assert_array(_lit()).is_empty()
	assert_float(_lights.pulse()).is_greater(0.0)
	_lights.step(PinballFeel.PULSE_S, _pinball)
	assert_float(_lights.pulse()).is_equal(0.0)


func test_a_drain_dims_the_field_for_a_second() -> void:
	_pinball.lanes = 0b111
	_pinball.in_play = false
	_pinball.balls_left = 2
	_lights.step(0.01, _pinball)
	assert_float(_lights.dim()).is_greater(0.0)
	assert_array(_lit()).is_empty()
	_lights.step(PinballFeel.DIM_S + 0.01, _pinball)
	assert_float(_lights.dim()).is_equal(0.0)
	assert_int(_lit().size()).is_equal(3)


func test_a_launch_wait_is_no_drain() -> void:
	_pinball.in_play = false
	_lights.step(0.01, _pinball)
	assert_float(_lights.dim()).is_equal(0.0)


func test_nobody_seated_runs_the_attract_chase() -> void:
	_pinball.player = -1
	_pinball.in_play = false
	_pinball.lanes = 0b111
	# A lobby nobody plays in (no game just ended, so no drain's dim first).
	_lights.clear()
	_lights.step(0.0, _pinball)
	# The chase's lit run ends at its step: step 3 lights the first four.
	_lights.time = 3.0 / PinballFeel.ATTRACT_HZ
	var first := _lit()
	assert_array(first).contains_exactly(INSERTS.slice(0, PinballFeel.CHASE_LIT))
	_lights.step(1.0 / PinballFeel.ATTRACT_HZ, _pinball)
	assert_array(_lit()).contains_exactly(INSERTS.slice(1, PinballFeel.CHASE_LIT + 1))


## The host's last drain with a new best is one state: out of play, no ball left, nobody seated
## and the best up together. The fast chase runs at once (no drain's dim first) for BEST_S, then
## the attract mode's.
func test_a_game_ending_with_a_new_best_runs_the_fast_chase() -> void:
	_pinball.in_play = false
	_pinball.balls_left = 0
	_pinball.player = -1
	_pinball.best = 5000
	_lights.step(0.0, _pinball)
	var at := _lights.time
	assert_float(_lights.dim()).is_equal(0.0)
	var start := floori(_lights.time * PinballFeel.BEST_HZ)
	assert_int(_lit().size()).is_equal(PinballFeel.CHASE_LIT)
	assert_bool(_lit().has(INSERTS[posmod(start, INSERTS.size())])).is_true()
	_lights.step(1.0 / PinballFeel.BEST_HZ, _pinball)
	var next := floori(_lights.time * PinballFeel.BEST_HZ)
	assert_bool(_lit().has(INSERTS[posmod(next, INSERTS.size())])).is_true()
	_lights.time = at + PinballFeel.BEST_S + 0.01
	var attract := floori(_lights.time * PinballFeel.ATTRACT_HZ)
	assert_bool(_lit().has(INSERTS[posmod(attract, INSERTS.size())])).is_true()


## A game ended with no new best (the last drain, or the player walked away) dims the field.
func test_a_game_ended_without_a_new_best_dims() -> void:
	_pinball.in_play = false
	_pinball.player = -1
	_lights.step(0.01, _pinball)
	assert_float(_lights.dim()).is_greater(0.0)


func test_clear_forgets_every_effect() -> void:
	_lights.hit(_moment({"target": &"pop", "multiball": true, "skill": true}), &"Pop1")
	_lights.clear()
	assert_bool(_lights.flashing(&"Pop1")).is_false()
	assert_float(_lights.field_flash()).is_equal(0.0)
	assert_float(_lights.pulse()).is_equal(0.0)
	assert_array(_lit()).is_empty()
