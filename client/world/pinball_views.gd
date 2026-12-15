class_name PinballViews
extends Node3D
## The lobby's pinball in every window (#1400; ARCHITECTURE §4.7.63; GDD §3 "The pinball"): the
## table drawn on the machine for everyone (PinballTableView: the flippers from PinballState's
## `left` and `right`, the ball from the snapshots at the remote bodies' render tick), the
## machine's display (PinballDisplay), and for the seated player alone the close-up camera
## (PinballCloseUp) and the flipper keys (PinballKeys). Everything comes from the own ClientModel
## (ClientPinball, §7.1.22): the client predicts nothing and sends only the keys' intents.
##
## The level gives the places, Marker3Ds found by group (placeholders the engineer moves in the
## editor): the table's mount (TABLE_GROUP, the table scene's origin and axes: its -Z up the
## table), the close-up's camera pose (CLOSE_UP_GROUP) and the display's (DISPLAY_GROUP, its text
## facing its +Z). A level without the mount draws no table; without the close-up marker the seat
## shows no close-up; without the display marker no display.
##
## The table's sounds (#1674, #1761, PinballSounds) go out through `sound_due` as SoundChooser.CUEs
## at the table's mount; no table, no sound. Each moment's sound plays with its light (the body
## hit's kind picks it); a lane hit that left no lane lit (`lanes` 0 in the state folded with it,
## its game's ball still in play) lit the last of them, the chord's.
##
## The feedback (#1760): each PinballMoment the model folds waits until the ball is drawn where it
## happened (the snapshots' render delay behind the newest, at most PinballFeel.MOST_LAG_S), then
## the table's lights take it (the body it hit: the target's nearest to that ball), a score pop
## rises over that body, the display shows its text, and for the seated player alone the close-up
## shakes (a pop's hit; the multiball's start and the jackpot, bigger). The lights follow the state
## every frame, and the cabinet's strips (the art's `pinball_cyan` surfaces under the table mount's
## parent) pulse at the multiball's start.

## A sound of the table due now (SoundChooser.CUE and its fields), for WorldSounds.on_event.
signal sound_due(event_name: StringName, fields: Dictionary)

## After AvatarViews (-80), which sets this frame's render tick (drawn_at), and the viewfinder (7).
const PHYSICS_PRIORITY := 8
const TABLE_GROUP := &"pinball_table"
const CLOSE_UP_GROUP := &"pinball_closeup"
const DISPLAY_GROUP := &"pinball_display"
## The cabinet's strips: the art's surface material of this name glows when they pulse.
const STRIP_MATERIAL := "pinball_cyan"
## The strips' glow at the pulse's top (emission energy).
const STRIP_ENERGY := 3.0

var model: ClientModel
## The client's own copy of the mode: the drop bank's target ids (its UsePinball's PinballRules),
## which PinballState's `drops` bits name.
var mode: GameMode:
	set(value):
		mode = value
		_drop_ids = drop_ids(value)
		_points = target_points(value)
		var goals := rules_of(value)
		_lane_ids = goals.lanes if goals != null else ([] as Array[StringName])
		table.lights.orbits = goals.orbits if goals != null else ([] as Array[StringName])
		table.lights.combo_s = goals.combo_s if goals != null else 0.0
		display.rules = goals
## The render tick of the remote bodies this frame: () -> float (AvatarViews.drawn_at).
var drawn_at := Callable()
## The level the markers are in; setting it places the views (ItemWorld.set_level).
var level: Node:
	set(value):
		level = value
		_place()

var table := PinballTableView.new()
var display := PinballDisplay.new()
var close_up := PinballCloseUp.new()
var keys := PinballKeys.new()
## One track per ball the snapshots showed (the table's ball id), up to the multiball's two on the
## table at once; a track whose ball has been gone KEEP_TICKS is dropped.
var tracks: Dictionary[int, PinballBallTrack] = {}
## When the table sounds (#1674): its cues go out through `sound_due` (ItemWorld hands them to
## WorldSounds).
var sounds := PinballSounds.new()

var _game := 0
var _drop_ids: Array[StringName] = []
## The top lanes' target ids and each target's points (the client's own copy of the mode): a lane
## hit's chord, a spinner's turns.
var _lane_ids: Array[StringName] = []
var _points: Dictionary[StringName, int] = {}
## The moments read so far (ClientPinball.moment_count; -1: none read yet, so a joiner plays none
## from before) and those waiting for their ball: [seconds left, the moment].
var _seen := -1
var _due: Array[Array] = []
## The cabinet's strips' own materials (glowing copies of the art's), or none.
var _strips: Array[StandardMaterial3D] = []
## The level's display marker, or null: the display shows only with one.
var _display_at: Node3D


func _init() -> void:
	name = "PinballViews"
	process_physics_priority = PHYSICS_PRIORITY
	table.visible = false
	display.visible = false
	for each: Node in [table, display, close_up, keys]:
		add_child(each)


func _physics_process(delta: float) -> void:
	if model == null:
		return
	if not table.visible:
		# No table here (the ship; the hall not loaded): the moments meanwhile are not played when
		# one shows again, nor their sounds.
		_seen = -1
		_due.clear()
		sounds.clear()
		return
	table.left = model.pinball.left
	table.right = model.pinball.right
	table.step(delta)
	var down: Array[StringName] = []
	for i in _drop_ids.size():
		if model.pinball.drops & (1 << i):
			down.append(_drop_ids[i])
	table.show_drops(down)
	var render := drawn_at.call() as float if drawn_at.is_valid() else -1.0
	var places: Array = []
	if render >= 0.0:
		var ids: Array[int] = []
		ids.assign(tracks.keys())
		ids.sort()
		for id: int in ids:
			var place: Variant = tracks[id].at(render)
			if place != null:
				places.append(place)
	table.show_balls(places)
	_feedback(delta, render)
	for cue: Dictionary in sounds.due(model.pinball, table.global_position, delta):
		sound_due.emit(SoundChooser.CUE, cue)


# The frame's feedback: the new moments queued behind the render delay, the due ones played, the
# lights stepped and drawn, the strips' pulse.
func _feedback(delta: float, render: float) -> void:
	var pinball := model.pinball
	if _seen < 0:
		_seen = pinball.moment_count
	var lag := 0.0
	if render >= 0.0:
		lag = clampf((pinball.ball_tick - render) / Ticks.RATE, 0.0, PinballFeel.MOST_LAG_S)
	for moment: Dictionary in pinball.moments_since(_seen):
		var marked := moment.duplicate()
		marked["lanes_done"] = (
			_lane_ids.has(StringName(str(moment.get("target", ""))))
			and pinball.lanes == 0
			and pinball.in_play
			and moment.get("game", -1) == pinball.game_serial()
		)
		_due.append([lag, marked])
	_seen = pinball.moment_count
	table.lights.step(delta, pinball)
	for waiting: Array in _due.duplicate():
		waiting[0] -= delta
		if waiting[0] > 0.0:
			continue
		_due.erase(waiting)
		play_moment(waiting[1] as Dictionary, render)
	table.show_lights(pinball)
	var pulse := table.lights.pulse()
	for strip: StandardMaterial3D in _strips:
		strip.emission_energy_multiplier = STRIP_ENERGY * pulse


## Plays moment `moment` now (its ball drawn there at the render tick `render`): the lights, the
## score pop over the body hit, the display's text, the seated player's shake. A moment of another
## game than the model's is dropped.
func play_moment(moment: Dictionary, render: float) -> void:
	if moment.get("game", -1) != model.pinball.game_serial():
		return
	var target := StringName(str(moment.get("target", "")))
	var ball: int = moment.get("ball", -1)
	var place: Variant = model.pinball.balls.get(ball)
	if tracks.has(ball) and render >= 0.0:
		var drawn: Variant = tracks[ball].at(render)
		if drawn != null:
			place = drawn
	var body := table.body_for(target, place) if target != &"" else &""
	table.lights.hit(moment, body)
	table.pop_score(body, moment.get("points", 0) as int)
	display.show_moment(moment)
	sounds.hit(moment, table.kind_of(body), turns_of(moment))
	if moment.get("multiball", false) or moment.get("jackpot", false):
		close_up.shake(PinballFeel.SHAKE_BIG_M, PinballFeel.SHAKE_BIG_S)
	elif table.kind_of(body) == &"pop":
		close_up.shake(PinballFeel.SHAKE_POP_M, PinballFeel.SHAKE_POP_S)


func _process(_delta: float) -> void:
	if _display_at != null:
		display.show_state(model)


## Every snapshot (ClientSession.snapshot_received, emitted after the model folded it, also for
## one it skipped): each newest folded ball joins its track (a new ball gets one, a ball missing is
## a hidden sample); a new game starts them afresh.
func on_snapshot(_tick: int, _avatars: Dictionary) -> void:
	if model == null:
		return
	var pinball := model.pinball
	if pinball.game_serial() != _game:
		_game = pinball.game_serial()
		tracks.clear()
	for id: int in pinball.balls:
		if not tracks.has(id):
			tracks[id] = PinballBallTrack.new()
	for id: int in tracks.keys():
		var shown := pinball.balls.has(id)
		var place: Vector3 = pinball.balls.get(id, Vector3.ZERO)
		tracks[id].add(pinball.ball_tick, shown, place)
		if not shown and tracks[id].last_shown() < pinball.ball_tick - PinballBallTrack.KEEP_TICKS:
			tracks.erase(id)


## The turns a spinner's moment `moment` counts: its points over its target's points (a tick's turns
## add up in one moment), at least one.
func turns_of(moment: Dictionary) -> int:
	var each: int = _points.get(StringName(str(moment.get("target", ""))), 0)
	var points: int = moment.get("points", 0)
	if each <= 0:
		return 1
	@warning_ignore("integer_division")
	return maxi(1, points / each)


## Each target's points in `game_mode`'s pinball (the first UsePinball with targets), by id. Empty
## for none.
static func target_points(game_mode: GameMode) -> Dictionary[StringName, int]:
	var found: Dictionary[StringName, int] = {}
	if game_mode == null:
		return found
	for kind: StationKind in Stations.kinds_in(game_mode):
		for rule: Rule in kind.actions:
			for effect: RuleEffect in rule.effects:
				var use := effect as UsePinball
				if use == null or use.targets.is_empty():
					continue
				for target: PinballTarget in use.targets:
					if target != null:
						found[target.id] = target.points
				return found
	return found


## The drop bank's target ids in `game_mode` (the first UsePinball with PinballRules), in their
## order: PinballState's `drops` has a bit per id. Empty for none.
static func drop_ids(game_mode: GameMode) -> Array[StringName]:
	var found: Array[StringName] = []
	var goals := rules_of(game_mode)
	if goals != null:
		found.assign(goals.drops)
	return found


## The goals of `game_mode`'s pinball (the first UsePinball with PinballRules), or null.
static func rules_of(game_mode: GameMode) -> PinballRules:
	if game_mode == null:
		return null
	for kind: StationKind in Stations.kinds_in(game_mode):
		for rule: Rule in kind.actions:
			for effect: RuleEffect in rule.effects:
				var use := effect as UsePinball
				if use != null and use.rules != null:
					return use.rules
	return null


## The session's events (ItemWorld): a LoadMatch clears the match, so the close-up snaps back.
func on_event(event_name: StringName, _fields: Dictionary) -> void:
	if event_name == &"LoadMatch":
		close_up.snap()
		sounds.clear()
		tracks.clear()
		keys.clear()
		_due.clear()
		table.lights.clear()


## Forgets the session (it ended).
func clear() -> void:
	close_up.clear()
	keys.clear()
	keys.model = null
	keys.send = Callable()
	tracks.clear()
	table.rest()
	sounds.clear()
	display.show_state(null)
	model = null
	drawn_at = Callable()
	_game = 0
	_seen = -1
	_due.clear()
	_strips.clear()


## Places the table and the display on `level`'s markers and gives the close-up its marker; with
## no level (or no marker) each is hidden, and a close-up up snaps back to the eye.
func _place() -> void:
	close_up.snap()
	var mount := _marker(TABLE_GROUP)
	table.visible = mount != null and table.build()
	if table.visible:
		table.global_transform = mount.global_transform
	else:
		table.rest()
	_display_at = _marker(DISPLAY_GROUP)
	display.visible = _display_at != null
	if _display_at != null:
		display.global_transform = _display_at.global_transform
	close_up.marker = _marker(CLOSE_UP_GROUP)
	_strips = _strip_materials(mount)


## The cabinet's strips under `mount`'s parent (the level's machine): each surface whose material
## is the art's STRIP_MATERIAL gets a glowing copy of it, so only this machine pulses. None without
## the art (CI's stand-in) or a mount.
static func _strip_materials(mount: Node3D) -> Array[StandardMaterial3D]:
	var found: Array[StandardMaterial3D] = []
	if mount == null or mount.get_parent() == null:
		return found
	for node: Node in mount.get_parent().find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null:
			continue
		for surface in mesh.mesh.get_surface_count():
			var art := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if art == null or art.resource_name != STRIP_MATERIAL:
				continue
			var glowing := art.duplicate() as StandardMaterial3D
			glowing.emission_enabled = true
			glowing.emission = art.albedo_color
			glowing.emission_energy_multiplier = 0.0
			mesh.set_surface_override_material(surface, glowing)
			found.append(glowing)
	return found


## The level's marker of `group`, or null (no level, none, or the level not in the tree).
func _marker(group: StringName) -> Node3D:
	if not is_inside_tree() or not is_instance_valid(level) or not level.is_inside_tree():
		return null
	for node: Node in level.get_tree().get_nodes_in_group(group):
		if level.is_ancestor_of(node) and node is Node3D:
			return node as Node3D
	return null
