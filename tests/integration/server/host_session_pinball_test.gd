extends GdUnitTestSuite
## The pinball table's reports over the real wire (#1399; ARCHITECTURE §4.5, §7.1.22): a
## HostSession over a LoopbackHub with a fake clock (host_session_harness.gd) on FixturePinball's
## machine, a scripted table (ScriptedPinballTable) in place of the physics (the physics:
## pinball_table_test.gd). The table steps against the live game and its reports head each step-4
## batch: BallLaunched before BallMoved, so the tick that launches the ball already shows it. Every
## client decodes the same public ball in its snapshots as view_of its peer holds (LeakCheck too),
## folds it into ClientPinball, and loses it with the ball. A host with no physics (the flat world)
## has no table unless one is set before the start. The host reports a table its scene cannot give
## (HostSession.table_errors) once, after the table's first game.

const Harness := preload("res://tests/integration/server/host_session_harness.gd")
const OWN := 1
const BROKEN_SCENE := "res://tests/fixtures/pinball/broken_table.tscn"
const EngineErrors := preload("res://tests/unit/net/messages/engine_errors.gd")


## A host with physics (HostSession builds its table) whose levels are flat: the harness's levels
## are paths with no scene (host_session_harness.gd), so a FlatWorldQuery answers for them.
class FlatHostWorld:
	extends HostWorldQuery

	var _flat := FlatWorldQuery.new()

	func use_level(_path: String) -> void:
		bodies.use_world(null)

	func line_of_sight(from: Vector3, to: Vector3) -> bool:
		return _flat.line_of_sight(from, to)

	func floor_below(point: Vector3) -> Vector3:
		return _flat.floor_below(point)

	func stand_floor_below(point: Vector3) -> Vector3:
		return _flat.stand_floor_below(point)

	func rest_position(from: Vector3, towards: Vector3) -> Vector3:
		return _flat.rest_position(from, towards)

	func sweep(from: Vector3, to: Vector3, radius: float) -> Vector3:
		return _flat.sweep(from, to, radius)


var _h: Harness
var _leaks: LeakCheck


func after_test() -> void:
	if _h != null:
		_h.close()
		_h = null
	_leaks = null


func test_the_ball_reaches_every_client_from_the_tick_it_is_launched() -> void:
	var table := _started_with_table(2)
	var game := _h.session.game
	_h.pump_seconds(0.5)
	# Nobody sits: the table steps, launches nothing, and no snapshot carries a ball.
	assert_int(table.steps).is_greater(0)
	for client: ClientSession in _h.clients:
		assert_bool(_any_ball(client)).is_false()
		assert_bool(client.model.pinball.balls.is_empty()).is_true()
	_h.own.send_intent(Intents.INTERACT, {"station": FixturePinball.machine_id(game), "item": -1})
	_h.pump_seconds(0.5)
	var machine := Pinball.game(game.state)
	assert_int(machine.player).is_equal(OWN)
	assert_bool(machine.in_play).is_true()
	var ball := ScriptedPinballTable.BALL
	assert_bool(machine.balls.get(ball) is Vector3).is_true()
	assert_vector(machine.balls[ball] as Vector3).is_equal(table.at)
	# The launch and the first place came in one batch, the launch first: that tick's snapshot
	# already shows the ball.
	var launched_at := _tick_of(Intents.BALL_LAUNCHED)
	assert_int(launched_at).is_greater(0)
	assert_int(_tick_of(Intents.BALL_MOVED)).is_equal(launched_at)
	for client: ClientSession in _h.clients:
		var at_launch: Dictionary = client.view.snapshots.get(launched_at, {})
		assert_bool(at_launch.has("balls")).is_true()
		assert_bool(client.model.pinball.balls.has(ball)).is_true()
		assert_vector(client.model.pinball.balls[ball]).is_equal(machine.balls[ball] as Vector3)
	_check_every_client()
	# The ball is lost: the next snapshots carry none, and every client drops it.
	table.lose = true
	_h.pump_seconds(0.5)
	assert_bool(Pinball.game(game.state).in_play).is_false()
	assert_bool(Pinball.game(game.state).balls.is_empty()).is_true()
	var lost_at := _tick_of(Intents.BALL_LOST)
	assert_int(lost_at).is_greater(launched_at)
	for client: ClientSession in _h.clients:
		assert_bool(client.model.pinball.balls.is_empty()).is_true()
		var last_tick: int = client.view.snapshots.keys().max()
		assert_int(last_tick).is_greater(lost_at)
		assert_bool(client.view.snapshots[last_tick].has("balls")).is_false()
	_check_every_client()


func test_a_flipper_reaches_the_table_in_the_step_its_intent_is_applied() -> void:
	var table := _started_with_table(1)
	var game := _h.session.game
	_h.own.send_intent(Intents.INTERACT, {"station": FixturePinball.machine_id(game), "item": -1})
	_h.pump_seconds(0.5)
	assert_int(Pinball.game(game.state).player).is_equal(OWN)
	assert_bool(table.seen_left).is_false()
	_h.own.send_intent(Intents.FLIPPERS, {"left": true, "right": false})
	var applied := false
	for _i in 30:
		_h.pump()
		if Pinball.game(game.state).left:
			applied = true
			break
	assert_bool(applied).is_true()
	# The table stepped after the tick that applied it: no frame waits for the next step.
	assert_bool(table.seen_left).is_true()


func test_a_host_with_physics_builds_its_table_and_reads_it_at_the_first_game() -> void:
	_h = Harness.new(_mode(), true, null, _layouts(), false, FlatHostWorld.new())
	assert_array(_h.session.errors).is_empty()
	assert_bool(_h.started).is_true()
	var table := _h.session.table
	assert_object(table).is_not_null()
	_h.pump_seconds(0.5)
	# Nobody sits: the table is idle and has not read its scene.
	assert_bool(table.is_active()).is_false()
	assert_array(Array(table.target_ids())).is_empty()
	var game := _h.session.game
	var logged := EngineErrors.new()
	logged.start()
	_h.own.send_intent(Intents.INTERACT, {"station": FixturePinball.machine_id(game), "item": -1})
	_h.pump_seconds(0.25)
	assert_int(Pinball.game(game.state).player).is_equal(OWN)
	assert_bool(table.is_active()).is_true()
	assert_array(table.errors).is_empty()
	assert_array(Array(table.target_ids())).is_not_empty()
	# FixturePinball's targets are fewer than the shipped scene's: after the read the host reports
	# each scene target the game lacks, once, and runs on.
	var points := Pinball.game(game.state).points
	var missing: Array[StringName] = []
	for id: StringName in table.target_ids():
		if not points.has(id):
			missing.append(id)
	assert_array(missing).is_not_empty()
	# And each game target the scene lacks (#1753: the fixture's ids are not the grey table's).
	var absent := 0
	for id: StringName in points:
		if not table.target_ids().has(id):
			absent += 1
	assert_int(_h.session.table_errors.size()).is_equal(missing.size() + absent)
	for id: StringName in missing:
		assert_str("\n".join(_h.session.table_errors)).contains(
			"has a target %s the game's targets lack" % id
		)
	assert_array(_h.session.errors).is_empty()
	assert_bool(_h.session.is_running()).is_true()
	# The real table launches on its own after the spec's delay, and core takes the ball.
	_h.pump_seconds(table.spec().launch_delay_s + 0.5)
	logged.stop()
	# The host took the table's errors once: many steps ran since, and each problem was pushed once.
	var pushed := "\n".join(logged.snapshot())
	for problem: String in _h.session.table_errors:
		assert_int(pushed.count(problem)).is_equal(1)
	assert_int(_tick_of(Intents.BALL_LAUNCHED)).is_greater(0)
	assert_bool(Pinball.game(game.state).in_play).is_true()
	(
		assert_bool(
			Pinball.game(game.state).balls.values().any(
				func(at: Variant) -> bool: return at is Vector3
			)
		)
		. is_true()
	)
	assert_array(Array(game.diagnostics)).is_empty()


func test_a_broken_table_scene_is_reported_by_the_host_after_the_first_game() -> void:
	_h = Harness.new(_mode(), true, null, _layouts())
	assert_bool(_h.started).is_true()
	var table := PinballTable.new(BROKEN_SCENE)
	_h.session.table = table
	_h.pump_seconds(0.25)
	# Nobody sat yet: the scene is not read and nothing is reported.
	assert_bool(table.was_read()).is_false()
	assert_array(_h.session.table_errors).is_empty()
	var game := _h.session.game
	var logged := EngineErrors.new()
	logged.start()
	_h.own.send_intent(Intents.INTERACT, {"station": FixturePinball.machine_id(game), "item": -1})
	_h.pump_seconds(0.5)
	logged.stop()
	assert_int(Pinball.game(game.state).player).is_equal(OWN)
	# The scene's every missing part, reported by the host and pushed to the log; the table stays
	# inert and the session runs on: a lobby with no ball, no ended session.
	var reported := _h.session.table_errors
	assert_int(reported.size()).is_equal(4)
	assert_array(Array(reported)).is_equal(Array(table.errors))
	for part: String in ["FlipperLeft", "FlipperRight", "Marker3D BallStart", "Marker3D Drain"]:
		assert_str("\n".join(reported)).contains("%s has no %s" % [BROKEN_SCENE, part])
	var pushed := "\n".join(logged.snapshot())
	for problem: String in reported:
		assert_str(pushed).contains(problem)
	assert_bool(table.is_active()).is_false()
	assert_int(_tick_of(Intents.BALL_LAUNCHED)).is_equal(-1)
	assert_array(_h.session.errors).is_empty()
	assert_bool(_h.session.is_running()).is_true()
	assert_array(Array(game.diagnostics)).is_empty()


func test_a_host_with_no_physics_has_no_table() -> void:
	_h = Harness.new(_mode(), true, null, _layouts())
	assert_bool(_h.started).is_true()
	assert_object(_h.session.table).is_null()
	_h.pump_seconds(0.25)
	assert_bool(_h.session.is_running()).is_true()


## The harness on FixturePinball's machine with `players` clients (the host's own among them),
## welcomed, the scripted table in place and _leaks recording every tick.
func _started_with_table(players: int) -> ScriptedPinballTable:
	_h = Harness.new(_mode(), true, null, _layouts())
	assert_array(_h.session.errors).is_empty()
	assert_bool(_h.started).is_true()
	var table := ScriptedPinballTable.new()
	_h.session.table = table
	var leaks := LeakCheck.new(_h.session.game)
	var inner := _h.session.observer
	_h.session.observer = func(
		at_tick: int, command: MatchCommand, slice: Array[EmittedEvent]
	) -> void:
		inner.call(at_tick, command, slice)
		if command == null:
			leaks.record_tick(at_tick)
	_leaks = leaks
	for _i in players - 1:
		_h.join()
	assert_bool(_h.welcome_all()).is_true()
	return table


## The harness's mode (res:// levels) with the hall's hands and FixturePinball's machine.
static func _mode() -> GameMode:
	var hands := FixtureLobbyHands.with_hands(Harness.fixture_mode())
	return FixturePinball.with_machine(FixtureLobbyHands.clearing(hands))


## The harness's layouts with the machine's marker at FixturePinball.MACHINE in the lobby.
static func _layouts() -> Dictionary[String, LevelLayout]:
	var made := Harness.layouts()
	made[Harness.LOBBY].add_marker(&"pinball", FixturePinball.MACHINE)
	return made


## The tick of the first Match call that applied a command of `kind`, or -1.
func _tick_of(kind: StringName) -> int:
	for entry: String in _h.calls:
		var parts := entry.split(" ")
		if parts[1] == String(kind):
			return int(parts[0])
	return -1


## Whether any snapshot `client` decoded carries a ball.
static func _any_ball(client: ClientSession) -> bool:
	for at_tick: int in client.view.snapshots:
		if client.view.snapshots[at_tick].has("balls"):
			return true
	return false


## What each client decoded is view_of its peer, ball included, and the leak check passes.
func _check_every_client() -> void:
	for client: ClientSession in _h.clients:
		assert_array(_h.mismatches(client)).is_empty()
		assert_array(_leaks.check_bot("client", _h.peer_of(client), client.view, false)).is_empty()
	assert_array(Array(_h.session.game.diagnostics)).is_empty()
