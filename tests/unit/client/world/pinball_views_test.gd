extends GdUnitTestSuite
## The pinball's views together (#1400, ARCHITECTURE §4.7.63): placed on the level's markers (none:
## nothing drawn), the flippers following PinballState's held state, each ball fed from each newly
## folded snapshot to its own track (never under a skipped one's tick) and drawn at the remote
## bodies' render tick, a new game starting the tracks afresh, a LoadMatch or a level swap snapping
## the close-up, and the `shot` previews (client/dev/pinball_*_preview.tscn) building headless;
## each PinballMoment played as its ball is drawn there (#1760): the body's flash, the score pop,
## the display's text, the seated lens's shake; and its sound (#1761), by the body hit's kind, at
## the table, a lane that lit the last one the chord's, a spinner's points counted in turns.

const LOBBY := "res://levels/lobby/lobby.tscn"
const PLAYER := preload("res://client/player/player.tscn")
const OWN := 2

var _viewport: SubViewport
var _views: PinballViews
var _model: ClientModel
var _render := -1.0


func before_test() -> void:
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	_model = ClientModel.new(FixturePinball.mode())
	_model.own_peer = OWN
	_views = PinballViews.new()
	_views.model = _model
	_views.drawn_at = func() -> float: return _render
	_views.set_physics_process(false)
	_views.set_process(false)
	_viewport.add_child(_views)


func after_test() -> void:
	_viewport.free()


func test_the_views_sit_on_the_level_s_markers_and_hide_without_a_level() -> void:
	var level := _lobby()
	var mount := level.get_node(^"Pinball/TableMount") as Node3D
	assert_bool(mount.is_in_group(PinballViews.TABLE_GROUP)).is_true()
	assert_bool(_views.table.visible).is_true()
	assert_bool(_views.table.global_transform.is_equal_approx(mount.global_transform)).is_true()
	assert_bool(_views.display.visible).is_true()
	assert_object(_views.close_up.marker).is_not_null()
	_views.level = null
	assert_bool(_views.table.visible).is_false()
	assert_bool(_views.display.visible).is_false()
	assert_object(_views.close_up.marker).is_null()


func test_a_level_without_markers_draws_nothing() -> void:
	var bare := Node3D.new()
	_viewport.add_child(bare)
	_views.level = bare
	assert_bool(_views.table.visible).is_false()
	assert_bool(_views.display.visible).is_false()


func test_the_flippers_follow_the_host_s_state() -> void:
	_lobby()
	_model.pinball.right = true
	_views._physics_process(1.0)
	assert_float(_views.table.flipper_angle(1)).is_equal_approx(
		deg_to_rad(PinballTableView.SWING_DEG), 1e-5
	)
	assert_float(_views.table.flipper_angle(0)).is_zero()


func test_the_ball_is_drawn_at_the_render_tick_from_the_folded_snapshots() -> void:
	_lobby()
	_snapshot(10, Vector3(0.0, 0.03, 0.4))
	_snapshot(11, Vector3(0.2, 0.03, 0.0))
	_render = 10.5
	_views._physics_process(0.016)
	assert_bool(_views.table.ball.visible).is_true()
	assert_vector(_views.table.ball.position).is_equal_approx(
		Vector3(0.1, 0.03, 0.2), Vector3.ONE * 1e-5
	)
	_render = -1.0
	_views._physics_process(0.016)
	assert_bool(_views.table.ball.visible).is_false()


## #1753: each ball keeps its own track by its id; a ball gone longer than the track keeps its
## samples is dropped.
func test_two_balls_are_drawn_each_on_its_own_track() -> void:
	_lobby()
	var both := [
		{"ball": 4, "at": Vector3(0.0, 0.02, 0.4)}, {"ball": 5, "at": Vector3(0.2, 0.02, 0.0)}
	]
	_model.pinball.fold_snapshot({"tick": 10, "balls": both})
	_views.on_snapshot(10, {})
	_snapshot(11, Vector3(0.2, 0.02, 0.2), 5)
	_render = 10.5
	_views._physics_process(0.016)
	assert_bool(_views.table.balls[0].visible).is_true()
	assert_bool(_views.table.balls[1].visible).is_true()
	# Ball 4 is gone at tick 11: drawn at tick 10's place until then; ball 5 slides.
	assert_vector(_views.table.balls[0].position).is_equal(Vector3(0.0, 0.02, 0.4))
	assert_vector(_views.table.balls[1].position).is_equal_approx(
		Vector3(0.2, 0.02, 0.1), Vector3.ONE * 1e-5
	)
	_snapshot(11 + PinballBallTrack.KEEP_TICKS + 1, Vector3(0.2, 0.02, 0.2), 5)
	assert_bool(_views.tracks.has(4)).is_false()
	assert_bool(_views.tracks.has(5)).is_true()


func test_a_skipped_snapshot_adds_no_sample_under_its_tick() -> void:
	_snapshot(10, Vector3(0.1, 0.03, 0.0))
	# ClientSession emits a skipped snapshot too; the model kept tick 10's ball.
	_views.on_snapshot(12, {})
	assert_int(_views.tracks[1].newest()).is_equal(10)


func test_a_new_game_starts_the_track_afresh() -> void:
	_model.pinball.game = 1
	_snapshot(10, Vector3(0.1, 0.03, 0.0))
	_model.pinball.game = 2
	_model.pinball.fold_snapshot({"tick": 11})
	_views.on_snapshot(11, {})
	assert_bool(_views.tracks.has(1)).is_false()


func test_a_load_match_and_a_level_swap_snap_the_close_up_back() -> void:
	_lobby()
	var player := PLAYER.instantiate()
	_viewport.add_child(player)
	player.set_physics_process(false)
	_views.close_up.player = player as PlayerController
	_views.close_up.model = _model
	_model.pinball.player = OWN
	_views.close_up.step(0.1)
	assert_bool(_views.close_up.active()).is_true()
	_views.on_event(&"LoadMatch", {})
	assert_bool(_views.close_up.active()).is_false()
	_views.close_up.step(0.1)
	assert_bool(_views.close_up.active()).is_true()
	_views.level = null
	assert_bool(_views.close_up.active()).is_false()
	assert_bool((player as PlayerController).held).is_false()


## #1760: a moment folded after the views first looked waits for its ball's render delay, then
## flashes the body nearest the ball, pops its points over it and gives the display its text; one
## from before the views looked (a joiner's) or of another game plays nothing.
func test_a_moment_plays_as_its_ball_is_drawn_there() -> void:
	_lobby()
	_model.pinball.game = 3
	_model.pinball.player = OWN
	_model.pinball.in_play = true
	_model.pinball.fold(&"PinballMoment", _moment(3, &"pop", 50))
	_views._physics_process(0.016)
	assert_array(_views.table.pops()).is_empty()
	var pop2 := (_views.table.get_node(^"Pop2") as Node3D).position
	_model.pinball.fold_snapshot({"tick": 12, "balls": [{"ball": 1, "at": pop2}]})
	_views.on_snapshot(12, {})
	_render = 10.0
	_model.pinball.fold(&"PinballMoment", _moment(3, &"pop", 100))
	_model.pinball.fold(&"PinballMoment", _moment(2, &"pop", 70))
	_views._physics_process(0.016)
	# Two ticks behind: the moment waits a tenth of a second for its ball.
	assert_array(_views.table.pops()).is_empty()
	_render = 12.0
	_views._physics_process(2.0 / Ticks.RATE)
	assert_int(_views.table.pops().size()).is_equal(1)
	assert_str(_views.table.pops()[0].text).is_equal("+100")
	assert_bool(_views.table.lights.flashing(&"Pop2")).is_true()
	assert_bool(_views.table.lights.flashing(&"Pop1")).is_false()
	var skill := _moment(3, &"lane_2", 5000)
	skill["skill"] = true
	_views.play_moment(skill, 12.0)
	assert_str(_views.display.event_now()).starts_with(tr(&"pinball.skill_shot"))
	assert_float(_views.table.lights.field_flash()).is_greater(0.0)


## #1761: a moment's sound goes out with its light, at the table's mount, picked by the body hit's
## kind; a lane hit leaving no lane lit in the state folded with it plays the chord; a joiner hears
## no moment from before it looked.
func test_each_moment_sounds_with_its_light_at_the_table() -> void:
	_views.mode = FixturePinball.rules_mode()
	_lobby()
	var heard: Array[StringName] = []
	var at: Array[Vector3] = []
	_views.sound_due.connect(
		func(event_name: StringName, fields: Dictionary) -> void:
			assert_str(event_name).is_equal(SoundChooser.CUE)
			heard.append(fields["id"] as StringName)
			at.append(fields["position"] as Vector3)
	)
	_model.pinball.game = 3
	_model.pinball.player = OWN
	_model.pinball.in_play = true
	# Folded before the views first looked (a joiner's): never heard.
	_model.pinball.fold(&"PinballMoment", _moment(3, &"pop", 100))
	_views._physics_process(0.016)
	_views._physics_process(PinballFeel.MOST_LAG_S)
	assert_array(heard).not_contains([SfxSet.PINBALL_BUMPER])
	heard.clear()
	_model.pinball.fold(&"PinballMoment", _moment(3, &"pop", 100))
	_model.pinball.lanes = 0b011
	_model.pinball.fold(&"PinballMoment", _moment(3, &"lane_2", 500))
	_views._physics_process(0.016)
	assert_array(heard).contains_exactly([SfxSet.PINBALL_BUMPER, SfxSet.PINBALL_LANE])
	assert_that(at[0]).is_equal(_views.table.global_position)
	heard.clear()
	# The last lane lit: the state shows none lit (the multiplier rose), the chord plays.
	_model.pinball.lanes = 0
	_model.pinball.fold(&"PinballMoment", _moment(3, &"lane_3", 500))
	_views._physics_process(0.016)
	assert_array(heard).contains_exactly([SfxSet.PINBALL_LANES])
	heard.clear()
	# No lane lit because the ball ended with it (a late frame folding both): one lane's ding.
	_model.pinball.in_play = false
	_model.pinball.fold(&"PinballMoment", _moment(3, &"lane_1", 500))
	_views._physics_process(0.016)
	assert_array(heard).contains_exactly([SfxSet.PINBALL_LANE])


## #1761: a spinner's moment counts its turns from its points over the target's own (a tick's turns
## add up in one moment); a target the mode does not hold, one.
func test_a_spinner_s_points_count_its_turns() -> void:
	var kind := FixturePinball.machine_kind(true)
	var use := kind.actions[0].effects[0] as UsePinball
	use.targets.append(FixturePinball.target(&"spinner", 25))
	_views.mode = FixturePinball.with_machine(
		FixtureLobbyHands.clearing(FixtureLobbyHands.mode()), false, kind
	)
	assert_int(_views.turns_of(_moment(3, &"spinner", 75))).is_equal(3)
	assert_int(_views.turns_of(_moment(3, &"spinner", 25))).is_equal(1)
	assert_int(_views.turns_of(_moment(3, &"spinner", 10))).is_equal(1)
	assert_int(_views.turns_of(_moment(3, &"nothing", 75))).is_equal(1)


## #1761: a spinner's moment of three turns, played through the views frame by frame, ticks three
## times, each at least 1/SPIN_HZ after the last.
func test_a_spinner_s_turns_tick_frame_by_frame() -> void:
	var kind := FixturePinball.machine_kind(true)
	var use := kind.actions[0].effects[0] as UsePinball
	use.targets.append(FixturePinball.target(&"spinner", 25))
	_views.mode = FixturePinball.with_machine(
		FixtureLobbyHands.clearing(FixtureLobbyHands.mode()), false, kind
	)
	_lobby()
	var ticks: Array[float] = []
	var now := [0.0]
	_views.sound_due.connect(
		func(_event_name: StringName, fields: Dictionary) -> void:
			if fields["id"] == SfxSet.PINBALL_SPINNER:
				ticks.append(now[0])
	)
	_model.pinball.game = 3
	_model.pinball.player = OWN
	_model.pinball.in_play = true
	_views._physics_process(1.0 / 60.0)
	_model.pinball.fold(&"PinballMoment", _moment(3, &"spinner", 75))
	for frame in 40:
		now[0] = frame / 60.0
		_views._physics_process(1.0 / 60.0)
	assert_int(ticks.size()).is_equal(3)
	for i in range(1, ticks.size()):
		assert_float(ticks[i] - ticks[i - 1]).is_greater_equal(1.0 / PinballFeel.SPIN_HZ - 0.001)


## #1760: the multiball's start and the jackpot shake the seated lens big, a pop's hit small; a
## bystander's (no seat) never shakes.
func test_the_big_moments_and_a_pop_shake_the_seated_lens() -> void:
	_lobby()
	var player := PLAYER.instantiate()
	_viewport.add_child(player)
	player.set_physics_process(false)
	_views.close_up.player = player as PlayerController
	_views.close_up.model = _model
	_model.pinball.game = 3
	_views.play_moment(_moment(3, &"pop", 100), -1.0)
	assert_float(_views.close_up.shake_now()).is_equal(0.0)
	_model.pinball.player = OWN
	_views.close_up.step(PinballCloseUp.EASE_S)
	_views.play_moment(_moment(3, &"pop", 100), -1.0)
	assert_float(_views.close_up.shake_now()).is_equal(PinballFeel.SHAKE_POP_M)
	var big := _moment(3, &"dock", 1000)
	big["multiball"] = true
	_views.play_moment(big, -1.0)
	assert_float(_views.close_up.shake_now()).is_equal(PinballFeel.SHAKE_BIG_M)
	_views.close_up.snap()
	_views.play_moment(_moment(3, &"pop", 100), -1.0)
	assert_float(_views.close_up.shake_now()).is_equal(0.0)
	# Easing out after the seat (the lens still up, the seat gone): no shake either.
	_views.close_up.step(PinballCloseUp.EASE_S)
	_model.pinball.player = -1
	_views.close_up.step(PinballCloseUp.EASE_S * 0.25)
	assert_bool(_views.close_up.active()).is_true()
	_views.play_moment(_moment(3, &"pop", 100), -1.0)
	assert_float(_views.close_up.shake_now()).is_equal(0.0)


## #1760: moments folded while no table is drawn (the ship; the hall not loaded) are not played
## when a table shows again.
func test_moments_while_no_table_is_drawn_never_play_later() -> void:
	var level := _lobby()
	_model.pinball.game = 3
	_model.pinball.player = OWN
	_views._physics_process(0.016)
	# The table goes (the player left for the ship); dead players play on in the hall meanwhile.
	_views.level = null
	for i in 5:
		_model.pinball.fold(&"PinballMoment", _moment(3, &"pop", 100))
	_views._physics_process(0.016)
	_views.level = level
	_views._physics_process(0.016)
	_views._physics_process(PinballFeel.MOST_LAG_S)
	assert_array(_views.table.pops()).is_empty()
	_model.pinball.fold(&"PinballMoment", _moment(3, &"pop", 100))
	_views._physics_process(0.016)
	assert_int(_views.table.pops().size()).is_equal(1)


## #1760: the cabinet's strips (the art's `pinball_cyan` surfaces under the machine) get a glowing
## copy of their own, the shared material untouched; it glows while the multiball's pulse runs.
func test_the_cabinet_s_strips_pulse_at_the_multiball() -> void:
	var level := (load(LOBBY) as PackedScene).instantiate()
	_viewport.add_child(level)
	var strip := StandardMaterial3D.new()
	strip.resource_name = PinballViews.STRIP_MATERIAL
	var box := ArrayMesh.new()
	box.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
	box.surface_set_material(0, strip)
	var cabinet := MeshInstance3D.new()
	cabinet.mesh = box
	level.get_node(^"Pinball").add_child(cabinet)
	_views.level = level
	var own := cabinet.get_surface_override_material(0) as StandardMaterial3D
	assert_object(own).is_not_null()
	assert_object(own).is_not_same(strip)
	assert_bool(strip.emission_enabled).is_false()
	_model.pinball.game = 3
	_views._physics_process(0.016)
	var start := _moment(3, &"dock", 1000)
	start["multiball"] = true
	_model.pinball.fold(&"PinballMoment", start)
	_views._physics_process(0.016)
	# The pulse rises from 0 at its start.
	_views._physics_process(0.05)
	assert_float(own.emission_energy_multiplier).is_greater(0.0)
	_views._physics_process(PinballFeel.PULSE_S)
	assert_float(own.emission_energy_multiplier).is_equal(0.0)


func test_the_shot_previews_build_headless() -> void:
	for stage: String in ["close_up", "table"]:
		var preview := (
			(load("res://client/dev/pinball_%s_preview.tscn" % stage) as PackedScene).instantiate()
		)
		_viewport.add_child(preview)
		var views := preview.find_child("PinballViews", true, false) as PinballViews
		assert_bool(views.table.visible).override_failure_message(stage).is_true()
		assert_bool(views.display.visible).override_failure_message(stage).is_true()
		# The ball and the flippers are drawn in the physics step, as in the game.
		await get_tree().physics_frame
		await get_tree().physics_frame
		assert_bool(views.table.ball.visible).override_failure_message(stage).is_true()
		assert_float(views.table.flipper_angle(0)).is_greater(0.0)
		var current := _viewport.get_camera_3d()
		assert_bool(current == views.close_up.camera).is_equal(stage == "close_up")
		preview.free()


func _moment(game: int, target: StringName, points: int) -> Dictionary:
	var moment := PinballMomentEvent.new()
	moment.game = game
	moment.target = target
	moment.ball = 1
	moment.points = points
	return moment.to_dict()


func _lobby() -> Node:
	var level := (load(LOBBY) as PackedScene).instantiate()
	_viewport.add_child(level)
	_views.level = level
	return level


## A snapshot of `tick` with the ball at `place`, folded as ClientModel would, then emitted.
func _snapshot(tick: int, place: Vector3, ball := 1) -> void:
	_model.pinball.fold_snapshot({"tick": tick, "balls": [{"ball": ball, "at": place}]})
	_views.on_snapshot(tick, {})
