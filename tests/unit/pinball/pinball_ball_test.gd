extends GdUnitTestSuite
## The ball's place (#1399, #1753, ARCHITECTURE §7.1.22): BallMoved, the table's fourth report,
## places a live game's ball for the snapshots (Pinball.shown_balls) and emits nothing; every
## viewer's snapshot and view_of hold the same `balls`, and none holds one before a launch, after a
## loss, after the game's end, or from a report of another game or ball. Driven by FixturePinball
## and StubTable.

const P1 := FixturePinball.P1
const P2 := FixturePinball.P2
const PLACE := Vector3(0.25, 0.0, -0.5)


func _seated() -> Match:
	var game := FixturePinball.at_machine(FixturePinball.mode(), [P1, P2])
	FixturePinball.interact(game, P1)
	return game


func _serial(game: Match) -> int:
	return Pinball.game(game.state).serial


# The first shown ball's place in `snapshot`, or null.
func _first(snapshot: Dictionary) -> Variant:
	var shown: Array = snapshot.get("balls", [])
	return (shown[0] as Dictionary)["at"] if not shown.is_empty() else null


func _move(game: Match, serial: int, position: Vector3) -> void:
	StubTable.moved(game, serial, position)
	FixtureModes.run_ticks(game, 1)


func test_a_moved_ball_is_in_every_snapshot_and_emits_nothing() -> void:
	var game := _seated()
	StubTable.play(game, [&"launch"])
	var told := FixturePinball.states(game, P2).size()
	_move(game, _serial(game), PLACE)
	for peer: int in [P1, P2]:
		assert_that(_first(game.snapshot_for(peer))).is_equal(PLACE)
	var at_tick := game.ticked_through()
	assert_that(_first(game.view_of(P2).snapshots[at_tick])).is_equal(PLACE)
	assert_int(FixturePinball.states(game, P2).size()).is_equal(told)
	assert_array(Array(game.diagnostics)).is_empty()


func test_no_ball_before_a_launch_or_after_a_loss() -> void:
	var game := _seated()
	_move(game, _serial(game), PLACE)
	assert_bool(game.snapshot_for(P2).has("balls")).is_false()
	StubTable.play(game, [&"launch"])
	assert_bool(game.snapshot_for(P2).has("balls")).override_failure_message("unplaced").is_false()
	_move(game, _serial(game), PLACE)
	StubTable.play(game, [&"lost"])
	assert_bool(game.snapshot_for(P2).has("balls")).is_false()
	assert_bool(game.view_of(P2).snapshots[game.ticked_through()].has("balls")).is_false()
	StubTable.play(game, [&"launch"])
	assert_bool(game.snapshot_for(P2).has("balls")).override_failure_message("relaunch").is_false()


func test_no_ball_after_the_game_ends() -> void:
	var game := _seated()
	StubTable.play(game, [&"launch"])
	_move(game, _serial(game), PLACE)
	FixturePinball.interact(game, P1)
	assert_int(Pinball.seated(game.state)).is_equal(-1)
	assert_bool(game.snapshot_for(P2).has("balls")).is_false()


func test_a_report_of_another_game_or_a_bad_place_is_ignored() -> void:
	var game := _seated()
	StubTable.play(game, [&"launch"])
	_move(game, _serial(game) + 1, PLACE)
	assert_bool(game.snapshot_for(P2).has("balls")).is_false()
	_move(game, _serial(game), Vector3(INF, 0.0, 0.0))
	assert_bool(game.snapshot_for(P2).has("balls")).is_false()
	_move(game, _serial(game), PLACE)
	_move(game, _serial(game), Vector3(NAN, 0.0, 0.0))
	assert_that(_first(game.snapshot_for(P2))).is_equal(PLACE)
	assert_array(Array(game.diagnostics)).is_empty()


func test_a_replay_places_the_ball_where_the_match_did() -> void:
	var game := _seated()
	StubTable.play(game, [&"launch"])
	_move(game, _serial(game), PLACE)
	var replayed := Match.replay(game.command_log, game.mode)
	assert_that(_first(replayed.snapshot_for(P2))).is_equal(PLACE)


func test_a_place_of_a_ball_not_on_the_table_is_ignored_and_two_balls_show_by_id() -> void:
	var game := _seated()
	StubTable.play(game, [&"launch"])
	StubTable.moved(game, _serial(game), PLACE, 7)
	FixtureModes.run_ticks(game, 1)
	assert_bool(game.snapshot_for(P2).has("balls")).is_false()
	Pinball.game(game.state).wanted = 2
	StubTable.launch(game, _serial(game), 2)
	FixtureModes.run_ticks(game, 1)
	StubTable.moved(game, _serial(game), PLACE * 2.0, 2)
	StubTable.moved(game, _serial(game), PLACE, 1)
	FixtureModes.run_ticks(game, 1)
	var shown: Array = game.snapshot_for(P2)["balls"]
	assert_array(shown).is_equal([{"ball": 1, "at": PLACE}, {"ball": 2, "at": PLACE * 2.0}])
