extends Node3D
## The grey table played on one machine (#1753): the shipped pinball (content/stations/pinball.tres,
## its targets and PinballRules) in a core Match (FixturePinball's lobby, one player seated), the
## host's table (PinballTable, the shipped scene and spec) stepped each physics frame with its
## reports applied as server/ applies them, and the client's PinballTableView drawing it with its
## lights and score pops (#1760: the state and each PinballMoment as the wire would give them, the
## moment's text as the backbox shows it), with a plain text line of the game's state. A dev and
## review tool, not the game: the sounds are their own card.
##
## `tools\run.cmd run tests/harness/pinball_play/pinball_play.tscn` plays it in a window (the keys Z
## and /: the flippers). User args (after --): `--bot` lets a seeded bot flip (`--seed=<n>`);
## `--record=<dir>` (with --offscreen and --bot) saves the frames as JPG sheets for a review page
## (`--fps`, `--seconds`, `--skip` seconds before it starts); `--probe` (headless, with --bot) plays
## seeds 1 to 40 and prints when each starts its multiball; `--stage=multiball` starts the
## multiball at STAGE_S by scripted hits (a clip of it).

const STATION := "res://content/stations/pinball.tres"
const P1 := FixturePinball.P1
const DT := 1.0 / 60.0
## One host tick per this many physics frames (Ticks.RATE 20 at 60 Hz).
const FRAMES_PER_TICK := 3
## The recorded frames' size and the sheets' grid.
const FRAME := Vector2i(360, 640)
const SHEET := Vector2i(10, 5)
## The window: a portrait frame, as the table is long.
const WINDOW := Vector2i(720, 1280)
## When `--stage=multiball` starts the multiball, seconds into the game.
const STAGE_S := 3.0

var _game: Match
var _table: PinballTable
var _view := PinballTableView.new()
var _text := Label.new()
var _bot := false
var _rng := RandomNumberGenerator.new()
var _held_until: Array[float] = [0.0, 0.0]
var _wait: Array[float] = [-1.0, -1.0]
var _frame := 0
var _time := 0.0
var _left := false
var _right := false
var _drops: Array[StringName] = []
var _events: PackedStringArray = []
var _event_until := 0.0
var _record_dir := ""
var _fps := 20
var _seconds := 30.0
var _skip := 0.0
var _sheet: Image = null
var _sheet_index := 0
var _in_sheet := 0
var _recorded := 0
## `--stage=multiball`: at STAGE_S the table's reports light the dock and hit it (a scripted drop
## bank and dock, through the same TargetHit the table sends), so a clip shows the multiball.
var _stage := ""
var _staged := false
## The client's copy of the machine (#1760): folded from the state and the moments each frame, as
## the wire gives them, for the table's lights; the moments read so far; the backbox's text now.
var _pinball := ClientPinball.new()
var _moments_seen := 0
var _rules: PinballRules
var _backbox := ""
var _backbox_until := 0.0


func _ready() -> void:
	var args := _args()
	_bot = args.has("bot") or args.has("probe")
	_rng.seed = str(args.get("seed", "1")).to_int()
	_record_dir = str(args.get("record", ""))
	_fps = str(args.get("fps", "20")).to_int()
	_seconds = str(args.get("seconds", "30")).to_float()
	_skip = str(args.get("skip", "0")).to_float()
	_stage = str(args.get("stage", ""))
	if args.has("probe"):
		_probe()
		return
	_start(_rng.seed)
	_scene()


func _start(seed_value: int) -> void:
	var kind := load(STATION) as StationKind
	var mode := FixturePinball.with_machine(
		FixtureLobbyHands.clearing(FixtureLobbyHands.mode()), false, kind
	)
	_game = FixturePinball.at_machine(mode, [P1])
	FixturePinball.interact(_game, P1)
	_table = PinballTable.new()
	_rng.seed = seed_value
	_drops = PinballViews.drop_ids(mode)
	_rules = PinballViews.rules_of(mode)
	_view.lights.orbits = _rules.orbits
	_view.lights.combo_s = _rules.combo_s
	_view.lights.clear()
	_pinball = ClientPinball.new()
	_moments_seen = 0
	_time = 0.0
	_frame = 0


func _scene() -> void:
	get_window().size = WINDOW
	_view.dress = false
	_view.build()
	add_child(_view)
	var camera := Camera3D.new()
	camera.fov = 52.0
	add_child(camera)
	camera.look_at_from_position(Vector3(-0.025, 1.35, 0.78), Vector3(-0.025, 0.0, -0.06))
	camera.current = true
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-60.0, 20.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.06, 0.07, 0.09)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.55, 0.58, 0.65)
	add_child(environment)
	var layer := CanvasLayer.new()
	add_child(layer)
	_text.position = Vector2(24, 16)
	# A size by the window's height, whatever the screen's scale made of WINDOW.
	var tall := get_viewport().get_visible_rect().size.y
	_text.add_theme_font_size_override(&"font_size", roundi(tall / 34.0))
	_text.add_theme_constant_override(&"outline_size", roundi(tall / 120.0))
	_text.add_theme_color_override(&"font_outline_color", Color.BLACK)
	layer.add_child(_text)


func _physics_process(_delta: float) -> void:
	if _game == null or not is_instance_valid(_view.get_parent()):
		return
	_play_frame()
	var played := Pinball.game(_game.state)
	_view.left = played.left
	_view.right = played.right
	_view.step(DT)
	var places: Array = []
	if _table.physics != null:
		for ball: PinballPhysics.Ball in _table.physics.balls:
			places.append(Vector3(ball.at.x, 0.02, ball.at.y))
	_view.show_balls(places)
	var down: Array[StringName] = []
	for i in _drops.size():
		if played.drops & (1 << i):
			down.append(_drops[i])
	_view.show_drops(down)
	_feedback()
	_text.text = _line(played)
	_capture()
	if played.player < 0 and _record_dir == "":
		_start(_rng.seed + 1)


# One physics frame of the game: the flippers (the keys or the bot), the table, its reports, and a
# host tick every FRAMES_PER_TICK frames.
func _play_frame() -> void:
	var played := Pinball.game(_game.state)
	var left := Input.is_physical_key_pressed(KEY_Z)
	var right := Input.is_physical_key_pressed(KEY_SLASH)
	if _bot:
		var held := _bot_flips()
		left = held[0]
		right = held[1]
	if (left != _left or right != _right) and played.player == P1:
		_left = left
		_right = right
		FixtureModes.send(_game, Intents.FLIPPERS, P1, {"left": left, "right": right})
	_table.step(played, DT)
	if _stage == "multiball" and not _staged and _time >= STAGE_S and played.in_play:
		_staged = true
		for id: StringName in played.rules.drops + [played.rules.dock]:
			var hit := {"game": played.serial, "target": String(id)}
			_game.apply(MatchCommand.new(Intents.TARGET_HIT, 0, _game.ticked_through() + 1, hit))
	for report: MatchCommand in _table.reports():
		var before := played.score
		_game.apply(MatchCommand.new(report.kind, 0, _game.ticked_through() + 1, report.args))
		if report.kind == Intents.TARGET_HIT:
			_note(report.get_string("target"), before)
	_frame += 1
	_time += DT
	if _frame % FRAMES_PER_TICK == 0:
		FixtureModes.run_ticks(_game, 1)


# The lights from the state and the new moments, as PinballViews plays them (no render delay
# here: the balls are drawn where the table has them).
func _feedback() -> void:
	_pinball.fold(&"PinballState", Pinball.state_event(_game.state).to_dict())
	_view.lights.step(DT, _pinball)
	var told := _game.view_of(P1).events_named(&"PinballMoment")
	for i in range(_moments_seen, told.size()):
		var moment := told[i].to_dict()
		var place: Variant = null
		if _table.physics != null:
			for ball: PinballPhysics.Ball in _table.physics.balls:
				if ball.id == moment["ball"]:
					place = Vector3(ball.at.x, 0.0, ball.at.y)
		var target := StringName(str(moment["target"]))
		var body := _view.body_for(target, place) if target != &"" else &""
		_view.lights.hit(moment, body)
		_view.pop_score(body, moment["points"] as int)
		var text := PinballDisplay.moment_text(moment, _rules)
		if not text.is_empty():
			_backbox = text
			_backbox_until = _time + PinballFeel.TEXT_S
	_moments_seen = told.size()
	_view.show_lights(_pinball)


func _note(target: String, before: int) -> void:
	_events.append(target)
	while _events.size() > 4:
		_events.remove_at(0)
	_event_until = _time + 1.5
	if before < 0:
		return


# The bot: a flipper flips when a ball comes down near it, after a seeded reaction time, held a
# seeded while.
func _bot_flips() -> Array[bool]:
	var held: Array[bool] = [false, false]
	if _table.physics == null:
		return held
	for i in 2:
		var flipper := _table.physics.flippers[i]
		for ball: PinballPhysics.Ball in _table.physics.balls:
			var near := (
				ball.at.distance_to(flipper.pivot) < 0.13
				and ball.velocity.y > -0.5
				and ball.at.y < flipper.pivot.y + 0.04
			)
			if near and _wait[i] < 0.0 and _time > _held_until[i]:
				_wait[i] = _time + _rng.randf_range(0.0, 0.12)
		if _wait[i] >= 0.0 and _time >= _wait[i]:
			_held_until[i] = _time + _rng.randf_range(0.08, 0.3)
			_wait[i] = -1.0
		held[i] = _time < _held_until[i]
	return held


func _line(played: Pinball.Machine) -> String:
	var parts := PackedStringArray()
	parts.append("score %d   x%d   balls %d" % [played.score, played.multiplier, played.balls_left])
	var lanes := ""
	for i in played.rules.lanes.size():
		lanes += "#" if played.lanes & (1 << i) else ("*" if i == played.skill_lane else "-")
	parts.append(
		"lanes %s   drops %d/%d" % [lanes, bin_count(played.drops), played.rules.drops.size()]
	)
	var flags := PackedStringArray()
	if played.dock_lit:
		flags.append("DOCK LIT")
	if played.multiball:
		flags.append("MULTIBALL")
	if played.save_until >= 0:
		flags.append("SAVE")
	parts.append("  ".join(flags))
	if _time < _event_until:
		parts.append(", ".join(_events))
	if played.bonus > 0 and not played.in_play:
		parts.append("bonus %d" % played.bonus)
	if _time < _backbox_until:
		parts.append(_backbox)
	return "\n".join(parts)


static func bin_count(bits: int) -> int:
	var count := 0
	while bits > 0:
		count += bits & 1
		bits >>= 1
	return count


func _capture() -> void:
	if _record_dir == "" or _time < _skip:
		return
	if _frame % maxi(1, floori(60.0 / _fps)) != 0:
		return
	var image := get_viewport().get_texture().get_image()
	image.resize(FRAME.x, FRAME.y, Image.INTERPOLATE_BILINEAR)
	if _sheet == null:
		_sheet = Image.create(FRAME.x * SHEET.x, FRAME.y * SHEET.y, false, Image.FORMAT_RGB8)
		_in_sheet = 0
	image.convert(Image.FORMAT_RGB8)
	var at := Vector2i(_in_sheet % SHEET.x, floori(float(_in_sheet) / SHEET.x)) * FRAME
	_sheet.blit_rect(image, Rect2i(Vector2i.ZERO, FRAME), at)
	_in_sheet += 1
	_recorded += 1
	var done := _recorded >= int(_seconds * _fps)
	if _in_sheet >= SHEET.x * SHEET.y or done:
		DirAccess.make_dir_recursive_absolute(_record_dir)
		_sheet.save_jpg(_record_dir.path_join("sheet_%02d.jpg" % _sheet_index), 0.8)
		print("saved sheet %d (%d frames)" % [_sheet_index, _in_sheet])
		_sheet_index += 1
		_sheet = null
	if done:
		print("recorded %d frames at %d fps" % [_recorded, _fps])
		get_tree().quit()


# Seeds 1 to 40 headless: when each game's multiball starts, its score and length.
func _probe() -> void:
	for seed_value in range(1, 41):
		_start(seed_value)
		var multiball_at := -1.0
		while Pinball.game(_game.state).player >= 0 and _time < 400.0:
			_play_frame()
			if multiball_at < 0.0 and Pinball.game(_game.state).multiball:
				multiball_at = _time
		var kept := Pinball.session(_game.state)
		print(
			(
				"seed %d: multiball at %.1f s, game %.1f s, score %d"
				% [seed_value, multiball_at, _time, kept.best]
			)
		)
	get_tree().quit()


func _args() -> Dictionary:
	var found := {}
	for arg: String in OS.get_cmdline_user_args():
		var cut := arg.trim_prefix("--")
		var parts := cut.split("=", true, 1)
		found[parts[0]] = parts[1] if parts.size() > 1 else ""
	return found
