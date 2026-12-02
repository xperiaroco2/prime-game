extends GdUnitTestSuite
## The pinball's goals (#1753, #1741's plan; ARCHITECTURE §7.1.22): PinballRules run by
## Pinball.report on the table's reports, each change one public PinballState. The skill shot pays
## in its blinking lane only as the ball's first hit; a flipper press shifts the lit lanes and the
## blinking one; three lit lanes raise the multiplier to its most; three drops pay the bank and
## light the dock; the lit dock starts the 2-ball multiball with its save and jackpots, which ends
## at one ball and raises the drops; two orbits within the combo window pay the combo; a ball lost
## in its save comes back with the count kept, else its bonus counts; the save's end is told; the
## rules name only the game's targets. Driven by FixturePinball.rules_mode() and StubTable.

const P1 := FixturePinball.P1
const P2 := FixturePinball.P2


func _seated() -> Match:
	var game := FixturePinball.at_machine(FixturePinball.rules_mode(), [P1, P2])
	FixturePinball.interact(game, P1)
	return game


func _played(game: Match) -> Pinball.Machine:
	return Pinball.game(game.state)


func _hit(game: Match, target: StringName) -> int:
	var before := _played(game).score
	StubTable.play(game, [[&"hit", target]])
	return _played(game).score - before


func test_the_skill_shot_pays_in_its_blinking_lane_as_the_first_hit_only() -> void:
	var game := _seated()
	StubTable.play(game, [&"launch"])
	var lane := _played(game).skill_lane
	assert_int(lane).is_between(0, 2)
	assert_int(FixturePinball.last(game, P2)["skill_lane"]).is_equal(lane)
	assert_int(_hit(game, FixturePinball.LANES[lane])).is_equal(
		FixturePinball.LANE + FixturePinball.SKILL
	)
	assert_int(_played(game).skill_lane).is_equal(-1)
	# The next ball (past the first ball's save, so the loss counts): another first hit ends the
	# chance.
	FixtureModes.run_ticks(game, Ticks.from_seconds(FixturePinball.FIRST_SAVE_S) + 2)
	StubTable.play(game, [&"lost", &"launch"])
	var next := _played(game).skill_lane
	assert_int(next).is_not_equal(-1)
	assert_int(_hit(game, &"bumper")).is_equal(FixturePinball.BUMPER)
	assert_int(_hit(game, FixturePinball.LANES[next])).is_equal(FixturePinball.LANE)
	assert_array(Array(game.diagnostics)).is_empty()


func test_a_flipper_press_shifts_the_lit_lanes_and_the_blinking_one() -> void:
	var game := _seated()
	StubTable.play(game, [&"launch"])
	var lane := _played(game).skill_lane
	_hit(game, &"bumper")
	_hit(game, FixturePinball.LANES[0])
	assert_int(_played(game).lanes).is_equal(0b001)
	FixturePinball.flippers(game, P1, false, true)
	assert_int(_played(game).lanes).is_equal(0b010)
	FixturePinball.flippers(game, P1, false, false)
	assert_int(_played(game).lanes).is_equal(0b010)
	FixturePinball.flippers(game, P1, true, false)
	assert_int(_played(game).lanes).is_equal(0b001)
	FixturePinball.flippers(game, P1, true, false)
	FixturePinball.flippers(game, P1, false, false)
	FixturePinball.flippers(game, P1, true, false)
	# Left again from lane 0 wraps to the last.
	assert_int(_played(game).lanes).is_equal(0b100)
	assert_int(FixturePinball.last(game, P2)["lanes"]).is_equal(0b100)
	# The blinking lane moves with them while the skill shot is live.
	var fresh := _seated_after_launch()
	var blinking := _played(fresh).skill_lane
	FixturePinball.flippers(fresh, P1, false, true)
	assert_int(_played(fresh).skill_lane).is_equal(posmod(blinking + 1, 3))
	assert_int(lane).is_between(0, 2)


func _seated_after_launch() -> Match:
	var game := _seated()
	StubTable.play(game, [&"launch"])
	return game


func test_three_lit_lanes_raise_the_multiplier_to_its_most() -> void:
	var game := _seated_after_launch()
	_hit(game, &"bumper")
	for round_index in FixturePinball.MOST_MULTIPLIER + 1:
		for id: StringName in FixturePinball.LANES:
			_hit(game, id)
		assert_int(_played(game).lanes).is_equal(0)
	assert_int(_played(game).multiplier).is_equal(FixturePinball.MOST_MULTIPLIER)
	assert_int(FixturePinball.last(game, P2)["multiplier"]).is_equal(FixturePinball.MOST_MULTIPLIER)


func test_three_drops_pay_the_bank_and_light_the_dock() -> void:
	var game := _seated_after_launch()
	_hit(game, &"bumper")
	assert_int(_hit(game, &"dock")).is_equal(FixturePinball.DOCK)
	assert_bool(_played(game).multiball).is_false()
	assert_int(_hit(game, &"drop_1")).is_equal(FixturePinball.DROP)
	assert_int(_hit(game, &"drop_2")).is_equal(FixturePinball.DROP)
	assert_bool(_played(game).dock_lit).is_false()
	assert_int(_hit(game, &"drop_3")).is_equal(FixturePinball.DROP + FixturePinball.BANK)
	assert_bool(_played(game).dock_lit).is_true()
	assert_int(_played(game).drops).is_equal(0b111)
	var told := FixturePinball.last(game, P2)
	assert_bool(told["dock_lit"]).is_true()
	assert_int(told["drops"]).is_equal(0b111)
	assert_bool(Pinball.drop_down(_played(game), &"drop_2")).is_true()


func test_the_lit_dock_starts_the_multiball_with_its_save_and_jackpots() -> void:
	var game := _lit_dock()
	assert_int(_hit(game, &"dock")).is_equal(FixturePinball.DOCK + FixturePinball.DOCK_LIT)
	var played := _played(game)
	assert_bool(played.multiball).is_true()
	assert_int(played.wanted).is_equal(2)
	assert_bool(played.dock_lit).is_false()
	assert_bool(FixturePinball.last(game, P2)["saving"]).is_true()
	assert_bool(FixturePinball.last(game, P2)["multiball"]).is_true()
	StubTable.launch(game, played.serial, 2)
	FixtureModes.run_ticks(game, 1)
	assert_int(played.balls.size()).is_equal(2)
	# A third ball is past the wanted two: ignored.
	StubTable.launch(game, played.serial, 3)
	FixtureModes.run_ticks(game, 1)
	assert_int(played.balls.size()).is_equal(2)
	assert_int(_hit(game, &"orbit_left")).is_equal(FixturePinball.ORBIT + FixturePinball.JACKPOT)


func test_the_multiball_ends_at_one_ball_and_raises_the_drops() -> void:
	var game := _lit_dock()
	_hit(game, &"dock")
	var played := _played(game)
	StubTable.launch(game, played.serial, 2)
	FixtureModes.run_ticks(game, Ticks.from_seconds(FixturePinball.MULTIBALL_SAVE_S) + 2)
	assert_bool(FixturePinball.last(game, P2)["saving"]).is_false()
	var balls_left := played.balls_left
	StubTable.lost(game, played.serial, 2)
	FixtureModes.run_ticks(game, 1)
	assert_bool(played.multiball).is_false()
	assert_int(played.wanted).is_equal(1)
	assert_int(played.drops).is_equal(0)
	assert_bool(played.in_play).is_true()
	assert_int(played.balls_left).is_equal(balls_left)
	assert_int(_hit(game, &"orbit_left")).is_equal(FixturePinball.ORBIT)


func test_a_ball_lost_in_the_multiball_save_comes_back() -> void:
	var game := _lit_dock()
	_hit(game, &"dock")
	var played := _played(game)
	StubTable.launch(game, played.serial, 2)
	FixtureModes.run_ticks(game, 1)
	StubTable.lost(game, played.serial, 2)
	FixtureModes.run_ticks(game, 1)
	assert_bool(played.multiball).is_true()
	assert_int(played.wanted).is_equal(2)


func test_two_orbits_in_the_combo_window_pay_the_combo() -> void:
	var game := _seated_after_launch()
	_hit(game, &"bumper")
	assert_int(_hit(game, &"orbit_left")).is_equal(FixturePinball.ORBIT)
	assert_int(_hit(game, &"orbit_right")).is_equal(FixturePinball.ORBIT + FixturePinball.COMBO)
	FixtureModes.run_ticks(game, Ticks.from_seconds(FixturePinball.COMBO_S) + 1)
	assert_int(_hit(game, &"orbit_left")).is_equal(FixturePinball.ORBIT)


func test_a_ball_lost_in_its_save_comes_back_and_the_next_counts_its_bonus() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	_hit(game, &"bumper")
	StubTable.play(game, [&"lost"])
	assert_int(played.balls_left).is_equal(FixturePinball.BALLS)
	assert_bool(played.in_play).is_false()
	assert_int(played.bonus).is_equal(0)
	# The saved ball comes back with no new save: lost again, it counts.
	StubTable.play(game, [&"launch"])
	assert_int(played.skill_lane).is_equal(-1)
	for id: StringName in FixturePinball.LANES:
		_hit(game, id)
	var before := played.score
	StubTable.play(game, [&"lost"])
	# Four hits (the bumper and three lanes) at x2.
	var bonus := FixturePinball.BONUS_PER_HIT * 4 * 2
	assert_int(played.bonus).is_equal(bonus)
	assert_int(played.score - before).is_equal(bonus)
	assert_int(played.balls_left).is_equal(FixturePinball.BALLS - 1)
	assert_int(played.multiplier).is_equal(1)
	assert_int(FixturePinball.last(game, P2)["bonus"]).is_equal(bonus)
	# The second ball's save is the shorter one.
	StubTable.play(game, [&"launch"])
	FixtureModes.run_ticks(game, Ticks.from_seconds(FixturePinball.SAVE_S) + 1)
	StubTable.play(game, [&"lost"])
	assert_int(played.balls_left).is_equal(FixturePinball.BALLS - 2)


func test_the_save_s_end_is_told() -> void:
	var game := _seated_after_launch()
	assert_bool(FixturePinball.last(game, P2)["saving"]).is_true()
	FixtureModes.run_ticks(game, Ticks.from_seconds(FixturePinball.FIRST_SAVE_S) + 2)
	assert_bool(FixturePinball.last(game, P2)["saving"]).is_false()
	assert_int(_played(game).save_until).is_equal(-1)


func test_the_rules_name_only_the_game_s_targets() -> void:
	var made := FixturePinball.rules()
	var targets: Array[PinballTarget] = [FixturePinball.target(&"lane_1", 1)]
	var found := made.problems_with(targets)
	assert_str("\n".join(found)).contains("names drop_1, which is no target of the game")
	assert_str("\n".join(found)).contains("names dock, which is no target of the game")
	var mode := FixturePinball.rules_mode()
	assert_array(Array(ModeCheck.run(mode).errors)).is_empty()


# A game whose ball is on the table, past its save, with the three drops down: the dock lit.
func _lit_dock() -> Match:
	var game := _seated_after_launch()
	FixtureModes.run_ticks(game, Ticks.from_seconds(FixturePinball.FIRST_SAVE_S) + 2)
	_hit(game, &"bumper")
	for id: StringName in FixturePinball.DROPS:
		_hit(game, id)
	return game


## The network review's #1753 findings: a hit of a ball core/ never took or no longer holds scores
## nothing (a hit naming no ball counts for the game); a ball id past the snapshot's u16 is not
## taken; the bonus stops at the score's most.
func test_a_hit_of_a_ball_not_on_the_table_scores_nothing() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	var before := played.score
	StubTable._send(
		game, Intents.TARGET_HIT, {"game": played.serial, "target": "bumper", "ball": 9}
	)
	FixtureModes.run_ticks(game, 1)
	assert_int(played.score).is_equal(before)
	StubTable._send(
		game, Intents.TARGET_HIT, {"game": played.serial, "target": "bumper", "ball": 1}
	)
	FixtureModes.run_ticks(game, 1)
	assert_int(played.score).is_equal(before + FixturePinball.BUMPER)
	assert_array(Array(game.diagnostics)).is_empty()


func test_a_ball_id_past_the_wire_s_u16_is_not_taken() -> void:
	var game := _seated()
	var played := _played(game)
	StubTable.launch(game, played.serial, Pinball.MOST_BALL_ID + 1)
	FixtureModes.run_ticks(game, 1)
	assert_bool(played.in_play).is_false()
	StubTable.launch(game, played.serial, Pinball.MOST_BALL_ID)
	FixtureModes.run_ticks(game, 1)
	assert_bool(played.in_play).is_true()


func test_the_bonus_stops_at_the_score_s_most() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	played.rules = FixturePinball.rules()
	played.rules.bonus_per_hit = 100000
	played.multiplier = 9
	played.hits = 5000
	FixtureModes.run_ticks(game, Ticks.from_seconds(FixturePinball.FIRST_SAVE_S) + 2)
	StubTable.play(game, [&"lost"])
	assert_int(played.bonus).is_equal(Pinball.MAX_SCORE)
	assert_int(played.score).is_equal(Pinball.MAX_SCORE)


## The code review's #1753 findings: a multiball with no save of its own ends the ball's save; a
## lit dock with no multiball raises the drops; no combo window, no combo; a saved ball keeps no
## skill shot; a game's end puts the lights out.
func test_a_multiball_with_no_save_of_its_own_ends_the_ball_s_save() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	played.rules = FixturePinball.rules()
	played.rules.multiball_save_s = 0.0
	_hit(game, &"bumper")
	for id: StringName in FixturePinball.DROPS:
		_hit(game, id)
	_hit(game, &"dock")
	assert_bool(played.multiball).is_true()
	assert_int(played.save_until).is_equal(-1)
	StubTable.launch(game, played.serial, 2)
	FixtureModes.run_ticks(game, 1)
	StubTable.lost(game, played.serial, 2)
	FixtureModes.run_ticks(game, 1)
	assert_bool(played.multiball).is_false()


func test_a_lit_dock_with_no_multiball_raises_the_drops() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	played.rules = FixturePinball.rules()
	played.rules.multiball_balls = 1
	_hit(game, &"bumper")
	for id: StringName in FixturePinball.DROPS:
		_hit(game, id)
	assert_int(_hit(game, &"dock")).is_equal(FixturePinball.DOCK + FixturePinball.DOCK_LIT)
	assert_bool(played.multiball).is_false()
	assert_int(played.drops).is_equal(0)


func test_no_combo_window_pays_no_combo() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	played.rules = FixturePinball.rules()
	played.rules.combo_s = 0.0
	_hit(game, &"bumper")
	assert_int(_hit(game, &"orbit_left")).is_equal(FixturePinball.ORBIT)
	assert_int(_hit(game, &"orbit_right")).is_equal(FixturePinball.ORBIT)


func test_a_saved_ball_keeps_no_skill_shot_and_the_end_puts_the_lights_out() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	assert_int(played.skill_lane).is_not_equal(-1)
	StubTable.play(game, [&"lost"])
	assert_int(played.skill_lane).is_equal(-1)
	StubTable.play(game, [&"launch"])
	_hit(game, FixturePinball.LANES[0])
	_hit(game, &"drop_1")
	FixturePinball.interact(game, P1)
	assert_int(Pinball.seated(game.state)).is_equal(-1)
	assert_int(played.lanes).is_equal(0)
	assert_int(played.drops).is_equal(0)
	assert_int(FixturePinball.last(game, P2)["drops"]).is_equal(0)
