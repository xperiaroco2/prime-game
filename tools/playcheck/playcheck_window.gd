extends SceneTree
## One window of `tools\run.cmd playcheck` (#186; docs/AGENT_WORKFLOW.md §11): the game,
## client/app/game.tscn, with the command line `host` and `join` give it, in a real window off
## every screen (never headless or minimized: Godot then draws nothing; Offscreen.place() first,
## #1141), running this window's steps from the runner's plan (tools/playcheck/playcheck_steps.gd).
##   PRIME_WINDOW=1280x720 godot --position 30000,-30000 --resolution 1x1 --audio-driver Dummy
##       -s res://tools/playcheck/playcheck_window.gd
##       -- --plan=<plan.json> --window=<n> <--host --local, --join=... or --tutorial>
## (LaunchOptions' arguments; --tutorial: the solo tutorial's one window, #601).
##
## It reads the game only through its own client (Game.client(): the ClientSession and its
## ClientModel), its screen, Esc menu and pointer, and what its Ui and current camera draw (the
## fields of `wait text` and `wait shown`, #275), as any window does; never HostSession, the match
## or core/ (invariant 2), on the host's window too. It never captures the real mouse: the game gets
## a pointer that remembers what it asked for, playcheck presses keys only (a click would capture
## the mouse; `button` focuses a Button and presses ui_accept's key), and a mouse mode set anyway
## is set back and fails the run. With no mouse look, `aim item <kind>` turns the window's own
## local player (Game.player(), through PlayerController.look) toward the nearest resting item of
## that kind its own ClientModel places, every frame until `aim off` (#276); `aim station <kind>`
## toward the nearest placed station of that kind, after walking its route's waypoints (#1105).
##
## It writes its peer id to <peers>/peer-<n> once welcomed (the bots read it to name it); window 1
## reads the others' to send the setup (ForceRole names a peer). Prints PLAYCHECK at step <n> (line
## <l>: <text>) as each step starts, PLAYCHECK shot <png> per screenshot, then PLAYCHECK done
## window <n>, or PLAYCHECK fail step <n> (...): <why> (after saving failed-window-<n>.png) and
## exits 1. Done, it keeps running until the runner's stop file (Game's own check) ends it.

const Offscreen := preload("res://tools/offscreen/offscreen.gd")
const Steps := preload("res://tools/playcheck/playcheck_steps.gd")
const GAME_SCENE := "res://client/app/game.tscn"
const PREFIX := "PLAYCHECK "
## How near (metres, flat) the feet must come to a route's waypoint before the aim turns to the next
## (a look, not a rule: the route's 0.5 m lattice and the capsule's room in a door).
const WAYPOINT_M := 0.35
## How far above the feet (metres) an `aim player` faces: about the avatar's chest.
const AIM_PLAYER_LIFT_M := 1.2
const PLAN_ARG := "--plan="
const WINDOW_ARG := "--window="


## The game's pointer in a playcheck window: it remembers what the game asked for and never
## touches Input.mouse_mode, so the human's mouse stays free.
class RememberedPointer:
	extends MousePointer
	var on := false

	func capture(value: bool) -> void:
		on = value

	func captured() -> bool:
		return on

	## An off-screen window is never focused; the game must capture all the same (#1466).
	func focused() -> bool:
		return true


## The View of playcheck_steps.gd over this window's Game.
class GameView:
	extends Steps.View
	var game: Game
	var peers_dir := ""
	var window := 0
	var received: Array[Array] = []
	var _peer_of: Dictionary[int, int] = {}

	func on_event(event_name: StringName, fields: Dictionary) -> void:
		received.append([event_name, fields])

	func model() -> ClientModel:
		var client := game.client() if is_instance_valid(game) else null
		return client.model if client != null and client.is_welcomed() else null

	func welcomed() -> bool:
		return model() != null

	## The game's session ended (its host closed, a refused join): it shows why, then its own ship
	## (#1745).
	func unwelcomed() -> String:
		if is_instance_valid(game) and game.client() == null and not game.last_reason.is_empty():
			return "no session: it ended (%s)" % EndReasons.text(game.last_reason)
		return "no Welcome yet"

	func phase() -> String:
		return String(model().phase)

	func screen() -> String:
		return str(GameFlow.Screen.keys()[game.screen()]).to_lower()

	func own_peer() -> int:
		return model().own_peer if welcomed() else 0

	func peer_of(player: int) -> int:
		if player == window:
			return own_peer()
		if not _peer_of.has(player):
			var path := peers_dir.path_join("peer-%d" % player)
			var text := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
			if text.is_valid_int():
				_peer_of[player] = text.to_int()
		return _peer_of.get(player, 0)

	func roster_size() -> int:
		return model().roster.size()

	func life_of(peer: int) -> String:
		return str(ClientModel.Life.keys()[model().life_of(peer)]).to_lower()

	func ready_of(peer: int) -> bool:
		var member: ClientModel.Member = model().roster.get(peer)
		return member != null and member.ready

	func esc_open() -> bool:
		return game.ui.esc_open()

	func pointer_captured() -> bool:
		return game.pointer.captured()

	func in_ship() -> bool:
		return game.ship.running

	func events() -> Array[Array]:
		return received

	func field_text(field: String) -> String:
		return str(_field(field)[0])

	func field_shown(field: String) -> bool:
		var shown: bool = _field(field)[1]
		return shown

	## [text, shown] of a field (a Label's text as drawn: a key translated), read from this
	## window's Ui and current camera only; the keys here and in _labels() are
	## tools/runner/playcheck.py's FIELDS (its test holds them equal).
	func _field(field: String) -> Array:
		var ui := game.ui
		var labels := _labels()
		var found: Array = ["", false]
		if labels.has(field):
			var label := labels[field]
			found = [label.atr(label.text), label.is_visible_in_tree()]
		var hud := ui.hud
		match field:
			"hud.health":
				found = ["%.2f" % hud.health.fraction, hud.health_box.is_visible_in_tree()]
			"hud.stamina":
				found = ["%.2f" % hud.stamina.fraction, hud.stamina_box.is_visible_in_tree()]
			"hud.mic":
				found = ["on" if hud.shows_mic_on() else "off", hud.mic.is_visible_in_tree()]
			"hud.hand":
				found = _slot(hud.hand)
			"hud.belt":
				found = _slot(hud.belt)
			"hud.raising":
				var bar := hud.raising_bar
				found = ["%.2f" % bar.value, bar.is_visible_in_tree()]
			"photo.counter":
				var finder := game.items().viewfinder
				found = [
					finder.counter.text, finder.active() and finder.counter.is_visible_in_tree()
				]
			"hud.crosshair":
				found = ["", hud.cross.is_visible_in_tree()]
			"life.bleed":
				var bleed := ui.life.bleed
				found = ["%.2f" % bleed.value, bleed.is_visible_in_tree()]
			"life.raise":
				found = ["%.2f" % ui.life.raise_bar.value, ui.life.raise_bar.is_visible_in_tree()]
			"life.hold":
				found = ["%.2f" % ui.life.hold_bar.value, ui.life.hold_bar.is_visible_in_tree()]
			"life.give_up":
				found = [ui.life.give_up_text(), ui.life.give_up.is_visible_in_tree()]
			"esc.tabs":
				var names := PackedStringArray()
				for button: Button in ui.esc.tab_buttons.values():
					if button.is_visible_in_tree():
						names.append(button.text)
				found = [", ".join(names), ui.esc.is_visible_in_tree()]
			"lobby.roster":
				found = [_roster(ui.lobby_hud), ui.lobby_hud.rows.is_visible_in_tree()]
			"tutorial.how":
				found = [ui.tutorial.how_text(), ui.tutorial.step.is_visible_in_tree()]
			"hand.item":
				var hand := _hand()
				var kind := hand.shown_kind() if hand != null else &""
				found = [kind, hand != null and hand.is_visible_in_tree() and not kind.is_empty()]
		return found

	## The lobby HUD's rows, one line each: the name as drawn ("<name> (you)" for the own row),
	## then "ready" where the row's pip is full, else "not ready".
	func _roster(lobby: LobbyHud) -> String:
		var lines := PackedStringArray()
		var texts := lobby.row_texts()
		var checks := lobby.row_checks()
		for index in texts.size():
			lines.append("%s %s" % [texts[index], "ready" if checks[index] else "not ready"])
		return "\n".join(lines)

	## [the item's name as drawn, shown while the slot is shown and holds an item] of a HUD slot.
	func _slot(slot: HudSlot) -> Array:
		var item := slot.shown_item()
		return [slot.atr(item), slot.is_visible_in_tree() and not item.is_empty()]

	## The fields that are one Label each: its text, shown while it is visible in the tree.
	func _labels() -> Dictionary[String, Label]:
		var ui := game.ui
		return {
			"hud.role": ui.hud.role_label,
			"hud.clock": ui.hud.time_label,
			"hud.aim": ui.hud.aim_label,
			"life.watching": ui.life.watching_label,
			"life.title": ui.life.title_label,
			"life.left": ui.life.left_label,
			"life.back_in": ui.life.back_in_label,
			"life.respawn": ui.life.respawn_label,
			"life.protected": ui.life.protect_label,
			"lobby.aim": ui.lobby_hud.aim_label,
			"lobby.status": ui.lobby_hud.status_label,
			"lobby.ready": ui.lobby_hud.ready_label,
			"pregame.role": ui.pregame.role_label,
			"end.winner": ui.end.winner_shown(),
			"end.countdown": ui.end.countdown_label,
			"tutorial.step": ui.tutorial.progress_label,
		}

	## The FirstPersonHand under the current camera: the own player's, or the spectated target's
	## (LifeView's spectate camera).
	func _hand() -> FirstPersonHand:
		var camera := game.get_viewport().get_camera_3d()
		if camera == null:
			return null
		for child: Node in camera.get_children():
			if child is FirstPersonHand:
				return child as FirstPersonHand
		return null


var _game: Game
var _view := GameView.new()
var _steps: Steps
var _window := 0
var _out := ""
var _held: Array[StringName] = []
## The item kind an `aim item` step turns the own player toward each frame; empty after `aim off`.
var _aim_kind: StringName = &""
## Whether the aim is at a station (`aim station`), not an item; the route's waypoints [x, z]
## still to walk before it turns to the station (each dropped once the feet are within
## WAYPOINT_M of it).
var _aim_station := false
## The scenario's player number an `aim player` step faces; 0 when the aim is at something else.
var _aim_player := 0
var _waypoints: Array = []
var _wrote_peer := false
var _ended := false


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		_quit_failed(
			"running headless; playcheck needs a real window (Godot draws nothing headless)"
		)
		return
	# First: Godot opened the window clamped onto the screen's corner (#1141).
	var placed: String = Offscreen.place()
	if placed != "":
		_quit_failed(placed)
		return
	var plan_path := ""
	var game_args := PackedStringArray()
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with(PLAN_ARG):
			plan_path = arg.trim_prefix(PLAN_ARG)
		elif arg.begins_with(WINDOW_ARG):
			_window = arg.trim_prefix(WINDOW_ARG).to_int()
		else:
			game_args.append(arg)
	var plan := _read_plan(plan_path)
	if plan.is_empty():
		return
	_game = (load(GAME_SCENE) as PackedScene).instantiate() as Game
	# The scenario's `mode` header (#1497: a test fixture mode); "" keeps Game.MODE_PATH.
	var mode_path := str(plan.get("mode", ""))
	if mode_path != "":
		_game.mode = load(mode_path) as GameMode
		if _game.mode == null:
			_game.free()
			_quit_failed("mode: '%s' is no GameMode" % mode_path)
			return
	_game.read_command_line = false
	_game.launch_args = game_args
	# Back in the own ship after a session, as the launched game is (#1745).
	_game.ship_home = true
	_game.pointer = RememberedPointer.new()
	_view.game = _game
	_view.window = _window
	_view.peers_dir = str(plan.get("peers", ""))
	root.add_child(_game)
	_run()


func _read_plan(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var plan: Dictionary = parsed if parsed is Dictionary else {}
	var all_steps: Dictionary = plan.get("steps", {})
	if plan.is_empty() or not all_steps.has(str(_window)):
		_quit_failed("no plan for window %d in '%s'" % [_window, path])
		return {}
	var own: Array[Dictionary] = []
	for step: Variant in all_steps[str(_window)] as Array:
		own.append(step as Dictionary)
	_out = str(plan.get("out", ""))
	_steps = Steps.new(own, _view)
	_steps.on_step = _print_step
	print("%swindow %d: %d steps" % [PREFIX, _window, own.size()])
	return plan


func _run() -> void:
	# The root enters the tree after _initialize: the game's _ready, which hosts or joins, comes then.
	if not _game.is_node_ready():
		await _game.ready
	var client := _game.client()
	if client == null:
		_quit_failed("the game started no session (its menu says why: see the session: lines)")
		return
	client.event_received.connect(_view.on_event)
	while _steps.status == Steps.Status.RUNNING:
		await process_frame
		if not is_instance_valid(_game) or _game.is_queued_for_deletion():
			return
		_guard_mouse()
		_write_peer()
		for action: StringName in _held:
			# A focus change releases every pressed action; a hold lasts until its release step.
			Input.action_press(action)
		_aim()
		var step := _steps.advance(Time.get_ticks_msec())
		if not step.is_empty():
			await _act(step)
	if _steps.status == Steps.Status.FAILED:
		await _fail_with_shot()
		return
	print("%sdone window %d" % [PREFIX, _window])


func _act(step: Dictionary) -> void:
	var action := StringName(str(step.get("action", "")))
	match str(step.get("do", "")):
		"press":
			await _press(action)
		"hold":
			if _has_action(action):
				Input.action_press(action)
				_held.append(action)
		"release":
			_held.erase(action)
			Input.action_release(action)
		"button":
			await _button(str(step.get("label", "")))
		"aim":
			_aim_kind = StringName(str(step.get("kind", "")))
			_aim_station = str(step.get("target", "")) == "station"
			_aim_player = Steps.number(step.get("player", 0))
			_waypoints = (step.get("via", []) as Array).duplicate()
			_aim()
		"shot":
			await _shot(str(step.get("path", "")))
		"setup":
			_setup(step)
		_:
			_steps.fail("unknown step '%s'" % step.get("do", ""))


## The action's key pressed, then released the next frame, through Input.parse_input_event as a
## real key reaches _input, _unhandled_input and the action states.
func _press(action: StringName) -> void:
	if not _has_action(action):
		return
	var key: InputEventKey = null
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey:
			key = event as InputEventKey
			break
	if key == null:
		_steps.fail(
			"%s has no key: playcheck presses keys only (a click would capture the mouse)" % action
		)
		return
	var down := key.duplicate() as InputEventKey
	down.pressed = true
	Input.parse_input_event(down)
	Input.flush_buffered_events()
	await process_frame
	var up := key.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()


## The one visible, enabled Button of the Ui whose text is `text` takes the focus and gets
## ui_accept's key as `press` gives it: no mouse event, so nothing captures the mouse.
func _button(text: String) -> void:
	var buttons := Steps.visible_buttons(_game.ui)
	var why := Steps.button_problem(buttons, text)
	if not why.is_empty():
		_steps.fail(why)
		return
	var target := Steps.buttons_named(buttons, text)[0]
	target.grab_focus()
	# A Button with focus_mode FOCUS_NONE keeps the focus where it was (a warning only), so
	# ui_accept would press whatever control has it.
	if not target.has_focus():
		_steps.fail("button '%s' cannot take the focus (its focus_mode)" % text)
		return
	await _press(&"ui_accept")


## While an `aim item <kind>` or `aim station <kind>` is in force: turns this window's own local
## player (Game.player(), never another's body) to face what _aim_target() names from its own
## ClientModel, through PlayerController.look as mouse motion would. Nothing to face (no player,
## no such item, or a dead player that look() ignores): it turns nothing, and the next wait times
## out with what the window saw.
func _aim() -> void:
	if _aim_kind.is_empty():
		return
	var player := _game.player()
	var model := _view.model()
	if player == null or model == null or not player.is_inside_tree():
		return
	var eye := player.get_camera().global_position
	var target := _aim_target(model, player.global_position, eye)
	if not target.is_finite():
		return
	var turn := Steps.aim_turn(player.look_vector(), eye, target)
	player.look(turn.x, turn.y)


## What the aim faces now (a non-finite vector: nothing): the next waypoint at eye height, dropping
## each the feet at `feet` have reached; then the nearest station of the kind (its aim sphere,
## TargetChoice.station_aim_point: the level's `Aim` at its device, else above its use spot), the
## chest of the avatar of `aim player`'s player, or the middle of the nearest resting item of the
## kind.
func _aim_target(model: ClientModel, feet: Vector3, eye: Vector3) -> Vector3:
	while not _waypoints.is_empty():
		var point: Array = _waypoints[0]
		var x: float = point[0]
		var z: float = point[1]
		var at := Vector3(x, eye.y, z)
		if Vector2(at.x - feet.x, at.z - feet.z).length() > WAYPOINT_M:
			return at
		_waypoints.pop_front()
	if _aim_player != 0:
		return _player_target(model)
	if _aim_station:
		var id := Steps.nearest_station(model, _aim_kind, eye)
		if id < 0:
			return Vector3.INF
		var aims := _game.items().station_aims
		return TargetChoice.station_aim_point(model.stations[id], aims.aim_of)
	var item_id := Steps.nearest_resting(model, _aim_kind, eye)
	if item_id < 0:
		return Vector3.INF
	var item := model.items[item_id]
	return ItemView.centre_of(item.kind, item.position)


func _has_action(action: StringName) -> bool:
	if InputMap.has_action(action):
		return true
	_steps.fail("no input action '%s' in the project" % action)
	return false


## The viewport after this frame is drawn, as a PNG (as tools/shot/shot.gd saves it).
func _shot(path: String) -> bool:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		_steps.fail("the viewport gave an empty image")
		return false
	var error := image.save_png(path)
	if error != OK:
		_steps.fail("cannot save %s: %s" % [path, error_string(error)])
		return false
	print("%sshot %s %dx%d" % [PREFIX, path, image.get_width(), image.get_height()])
	return true


## Window 1, once every player is in its roster: the forced roles, the clock, the settings and the
## map, sent through its own client as the bots' host bot sends them (NetPlay._send_setup).
func _setup(step: Dictionary) -> void:
	var client := _game.client()
	var roles: Dictionary = step.get("roles", {})
	for player: Variant in roles:
		var peer := _view.peer_of(Steps.number(player))
		if client.force_role(peer, str(roles[player])) < 0:
			_steps.fail("could not send ForceRole for player %s" % player)
	var clock := Steps.number(step.get("clock", 0))
	if clock > 0 and client.force_clock(_view.own_peer(), clock) < 0:
		_steps.fail("could not send ForceClock")
	var settings: Dictionary = step.get("settings", {})
	for id: Variant in settings:
		_game.change_setting(StringName(str(id)), Steps.number(settings[id]))
	var map := str(step.get("map", ""))
	if not map.is_empty():
		_game.change_map(map)


func _write_peer() -> void:
	if _wrote_peer or not _view.welcomed():
		return
	_wrote_peer = true
	var dir := _view.peers_dir
	var part := dir.path_join("peer-%d.part" % _window)
	var file := FileAccess.open(part, FileAccess.WRITE)
	if file == null:
		_steps.fail("cannot write %s" % part)
		return
	file.store_string(str(_view.own_peer()))
	file.close()
	# Readers never see a half-written id: the file appears whole.
	if DirAccess.rename_absolute(part, dir.path_join("peer-%d" % _window)) != OK:
		_steps.fail("cannot rename %s" % part)


func _guard_mouse() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_steps.fail("something set the real mouse mode; playcheck never captures the mouse")


func _print_step(at: int, _step: Dictionary) -> void:
	print("%sat %s" % [PREFIX, _steps.describe(at)])


## Saves what the window shows as failed-window-<n>.png, prints the failure and exits 1.
func _fail_with_shot() -> void:
	for action: StringName in _held:
		Input.action_release(action)
	_held.clear()
	_aim_kind = &""
	_aim_player = 0
	_waypoints.clear()
	var why := _steps.failure
	var path := _out.path_join("failed-window-%d.png" % _window)
	if not _out.is_empty() and await _shot(path):
		why += " (its screen: %s)" % path
	_quit_failed(why)


func _quit_failed(why: String) -> void:
	if _ended:
		return
	_ended = true
	print("%sfail %s" % [PREFIX, why])
	if is_instance_valid(_game) and _game.is_node_ready():
		# Ends the session first, as the game's own Quit does: freed with the tree, a running
		# host would end it from its _exit_tree, while the tree is removing children. No ship
		# comes back on the way out (#1745).
		_game.ship_home = false
		_game.leave()
	quit(1)


## The chest of the avatar of the scenario's player `_aim_player`, from the newest snapshot (a
## non-finite vector: not in it yet). The number, not the join order, names the peer: its id comes
## through the peers folder.
func _player_target(model: ClientModel) -> Vector3:
	var avatar: Dictionary = model.avatars.get(_view.peer_of(_aim_player), {})
	var at: Variant = avatar.get("position")
	if not at is Vector3:
		return Vector3.INF
	return (at as Vector3) + Vector3.UP * AIM_PLAYER_LIFT_M
