extends GdUnitTestSuite
## The pinball's moments (#1760; ARCHITECTURE §7.1.22): each scored hit is one public PinballMoment
## at its tick, with its target, its ball and the points it added; a target and ball hit again in
## the same tick (a spinner's turns) add up into that one; the flags say the skill shot, the combo,
## the jackpot and the multiball's start; a ball the save brings back is a moment with no target;
## a hit that scores nothing (no ball on the table) is none. Driven by FixturePinball.rules_mode()
## and StubTable.

const P1 := FixturePinball.P1
const P2 := FixturePinball.P2


func _seated_after_launch() -> Match:
	var game := FixturePinball.at_machine(FixturePinball.rules_mode(), [P1, P2])
	FixturePinball.interact(game, P1)
	StubTable.play(game, [&"launch"])
	return game


func _played(game: Match) -> Pinball.Machine:
	return Pinball.game(game.state)


func _moments(game: Match, peer: int) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for event: MatchEvent in game.view_of(peer).events_named(&"PinballMoment"):
		found.append(event.to_dict())
	return found


func _last(game: Match, peer: int) -> Dictionary:
	var found := _moments(game, peer)
	return found.back() if not found.is_empty() else {}


func _hit(game: Match, target: StringName) -> Dictionary:
	StubTable.play(game, [[&"hit", target]])
	return _last(game, P2)


func test_a_hit_is_one_moment_to_everyone_with_its_target_ball_and_points() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	StubTable.hit(game, played.serial, &"bumper", 1)
	FixtureModes.run_ticks(game, 1)
	var told := _moments(game, P2)
	assert_int(told.size()).is_equal(1)
	(
		assert_dict(told[0])
		. is_equal(
			{
				"game": played.serial,
				"target": &"bumper",
				"ball": 1,
				"points": FixturePinball.BUMPER,
				"skill": false,
				"combo": false,
				"jackpot": false,
				"multiball": false,
				"saved": false,
			}
		)
	)
	assert_array(_moments(game, P1)).is_equal(told)
	# A hit naming no ball (StubTable's play) counts for the game: no ball.
	assert_int(_hit(game, &"target")["ball"]).is_equal(-1)
	assert_array(Array(game.diagnostics)).is_empty()


func test_a_spinners_turns_in_one_tick_add_up_into_one_moment() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	var before := played.score
	for turn in 3:
		StubTable.hit(game, played.serial, &"bumper", 1)
	StubTable.hit(game, played.serial, &"target", 1)
	StubTable.hit(game, played.serial, &"bumper", 1)
	FixtureModes.run_ticks(game, 1)
	var told := _moments(game, P2)
	assert_int(told.size()).is_equal(2)
	assert_str(told[0]["target"]).is_equal("bumper")
	assert_int(told[0]["points"]).is_equal(4 * FixturePinball.BUMPER)
	assert_str(told[1]["target"]).is_equal("target")
	assert_int(told[1]["points"]).is_equal(FixturePinball.TARGET)
	assert_int(played.score - before).is_equal(4 * FixturePinball.BUMPER + FixturePinball.TARGET)
	# The next tick's turn is its own moment.
	StubTable.hit(game, played.serial, &"bumper", 1)
	FixtureModes.run_ticks(game, 1)
	assert_int(_moments(game, P2).size()).is_equal(3)


func test_the_flags_tell_the_skill_shot_the_combo_the_multiball_and_the_jackpot() -> void:
	var game := _seated_after_launch()
	var lane := _played(game).skill_lane
	var skill := _hit(game, FixturePinball.LANES[lane])
	assert_bool(skill["skill"]).is_true()
	assert_int(skill["points"]).is_equal(FixturePinball.LANE + FixturePinball.SKILL)
	assert_bool(_hit(game, &"orbit_left")["combo"]).is_false()
	var combo := _hit(game, &"orbit_right")
	assert_bool(combo["combo"]).is_true()
	assert_int(combo["points"]).is_equal(FixturePinball.ORBIT + FixturePinball.COMBO)
	for id: StringName in FixturePinball.DROPS:
		_hit(game, id)
	var start := _hit(game, &"dock")
	assert_bool(start["multiball"]).is_true()
	assert_int(start["points"]).is_equal(FixturePinball.DOCK + FixturePinball.DOCK_LIT)
	FixtureModes.run_ticks(game, Ticks.from_seconds(FixturePinball.COMBO_S) + 1)
	var jackpot := _hit(game, &"orbit_left")
	assert_bool(jackpot["jackpot"]).is_true()
	assert_bool(jackpot["combo"]).is_false()
	assert_int(jackpot["points"]).is_equal(FixturePinball.ORBIT + FixturePinball.JACKPOT)
	assert_bool(_hit(game, &"bumper")["jackpot"]).is_false()


func test_a_ball_the_save_brings_back_is_a_moment_with_no_target() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	StubTable.play(game, [&"lost"])
	var saved := _last(game, P2)
	assert_bool(saved["saved"]).is_true()
	assert_str(saved["target"]).is_empty()
	assert_int(saved["ball"]).is_equal(1)
	assert_int(saved["points"]).is_equal(0)
	assert_int(played.balls_left).is_equal(FixturePinball.BALLS)
	# The save works once: the next loss is no moment.
	StubTable.play(game, [&"launch", &"lost"])
	assert_int(_moments(game, P2).size()).is_equal(1)


func test_each_ball_lost_in_the_multiball_save_is_saved() -> void:
	var game := _seated_after_launch()
	FixtureModes.run_ticks(game, Ticks.from_seconds(FixturePinball.FIRST_SAVE_S) + 2)
	for id: StringName in FixturePinball.DROPS:
		_hit(game, id)
	_hit(game, &"dock")
	var played := _played(game)
	StubTable.launch(game, played.serial, 2)
	FixtureModes.run_ticks(game, 1)
	StubTable.lost(game, played.serial, 2)
	FixtureModes.run_ticks(game, 1)
	assert_bool(_last(game, P2)["saved"]).is_true()
	assert_int(_last(game, P2)["ball"]).is_equal(2)
	StubTable.lost(game, played.serial, 1)
	FixtureModes.run_ticks(game, 1)
	assert_int(_last(game, P2)["ball"]).is_equal(1)
	assert_bool(_last(game, P2)["saved"]).is_true()


func test_a_hit_that_scores_nothing_is_no_moment() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	StubTable.hit(game, played.serial, &"bumper", 7)
	StubTable.hit(game, played.serial + 1, &"bumper", 1)
	StubTable.hit(game, played.serial, &"bumper", -5)
	FixtureModes.run_ticks(game, 1)
	assert_array(_moments(game, P2)).is_empty()
	assert_int(played.score).is_equal(0)


func test_a_moment_outlives_its_games_end_to_its_tick() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	var serial := played.serial
	StubTable.hit(game, serial, &"bumper", 1)
	# The seated player gives the seat up in the same tick: the hit still goes out, of its game.
	FixtureModes.send(game, Intents.INTERACT, P1, {"station": FixturePinball.machine_id(game)})
	FixtureModes.run_ticks(game, 1)
	assert_int(_last(game, P2)["game"]).is_equal(serial)
	assert_int(_last(game, P2)["points"]).is_equal(FixturePinball.BUMPER)


func test_a_new_game_drops_the_unsent_moments() -> void:
	var game := _seated_after_launch()
	var played := _played(game)
	var serial := played.serial
	StubTable.hit(game, serial, &"bumper", 1)
	# In the same tick the seated player gives the seat up and another takes it: a new game.
	var machine := FixturePinball.machine_id(game)
	FixtureModes.send(game, Intents.INTERACT, P1, {"station": machine})
	FixtureModes.send(game, Intents.INTERACT, P2, {"station": machine})
	FixtureModes.run_ticks(game, 1)
	assert_int(_played(game).serial).is_equal(serial + 1)
	assert_int(Pinball.seated(game.state)).is_equal(P2)
	assert_array(_moments(game, P1)).is_empty()


func test_a_hit_in_the_tick_the_countdown_ends_still_goes_out() -> void:
	var game := _seated_after_launch()
	for peer: int in [P1, P2]:
		FixtureBaseMode.ready(game, peer)
	var hits := 0
	# A hit every tick until the row out of the countdown (EndPinball) runs: the last tick's hit is
	# sent by EndPinball, as Loading runs no PinballTicks.
	while game.phase_id() != "loading" and hits < 400:
		StubTable.hit(game, _played(game).serial, &"bumper", 1)
		hits += 1
		FixtureModes.run_ticks(game, 1)
	assert_str(game.phase_id()).is_equal("loading")
	assert_int(_moments(game, P2).size()).is_equal(hits)
	assert_array(_played(game).moments).is_empty()


func test_no_combo_points_raise_no_combo_flag() -> void:
	var game := _seated_after_launch()
	_played(game).rules = FixturePinball.rules()
	_played(game).rules.combo_points = 0
	_hit(game, &"orbit_left")
	var second := _hit(game, &"orbit_right")
	assert_bool(second["combo"]).is_false()
	assert_int(second["points"]).is_equal(FixturePinball.ORBIT)
