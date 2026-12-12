extends Node3D
## A preview of the pinball's client (#1400, ARCHITECTURE §4.7.63) for `tools\run.cmd shot`: the
## lobby hall with PinballViews driven from a fake ClientModel: a game on (a score, two balls
## left, the left flipper up, the ball mid-table) and a best a roster member owns, its name in his
## body colour. `stage` picks the view: "close_up" (the own player seated: the close-up lens at
## its marker, where its ease ends) or "table" (a bystander standing at the machine's spot, the
## other player seated). The sun and the sky are the preview's own (the game lights the hall).
## The feedback (#1760): `bystander_m` stands the table's bystander that far from the table on the
## line through the machine's spot (0: at the spot); `moment` plays one PinballMoment on the ball
## (a pop's hit, the skill shot, the jackpot, the multiball's start) so its lights, pop and text
## are in the shot; the dock lit runs its ring. Dev only, nothing here reaches the game.

const LOBBY := "res://levels/lobby/lobby.tscn"
const Preview := preload("res://client/dev/screen_preview.gd")
const OWN := 1
const OWNER := 2
## The render tick the ball is drawn at, and the ball's table-local place then.
const RENDER_TICK := 100
const BALL := Vector3(0.08, 0.02, -0.35)
## A bystander's eye over the machine's spot (PlayerController's standing eye, about).
const EYE_M := 1.6
## The roster: the own player and the best's owner (names and colour indices; preview only).
const OWN_NAME := "Olena"
const OWNER_NAME := "Taras"
const OWNER_COLOUR := 3

## "close_up" or "table".
@export_enum("close_up", "table") var stage := "close_up"
## The lobby's best (0: none yet, #1752's "No record yet") and the language shown ("": as set).
@export var best := 4800
@export var locale := ""
## The table's bystander's distance from the table, metres (0: at the machine's spot).
@export var bystander_m := 0.0
## The moment played as the shot is taken (none: the state's lights alone).
@export_enum("none", "pop", "skill", "jackpot", "multiball") var moment := "none"
## Nobody seated (the attract mode's chase).
@export var attract := false

var _model: ClientModel
var _views := PinballViews.new()


func _ready() -> void:
	if locale != "":
		TranslationServer.set_locale(locale)
	_light()
	var level := (load(LOBBY) as PackedScene).instantiate()
	add_child(level)
	_model = ClientModel.new(load(Preview.MODE) as GameMode)
	_model.own_peer = OWN
	_member(OWN, OWN_NAME, 0)
	_member(OWNER, OWNER_NAME, OWNER_COLOUR)
	var pinball := _model.pinball
	# The state as the wire folds it: a client/ file never sets `.game` (client_boundary_test).
	var state := {
		"game": 1,
		"player": -1 if attract else (OWN if stage == "close_up" else OWNER),
		"left": true,
		"right": false,
		"in_play": not attract,
		"score": 0 if attract else 1250,
		"balls_left": 2,
		"lanes": 0b010,
		"skill_lane": -1,
		"drops": 0b001,
		"dock_lit": true,
		"multiplier": 2,
		"saving": false,
		"multiball": false,
		"bonus": 0,
		"best": best,
		"best_name": OWNER_NAME if best > 0 else "",
	}
	pinball.fold(&"PinballState", state)
	_views.model = _model
	_views.mode = load(Preview.MODE) as GameMode
	_views.drawn_at = func() -> float: return float(RENDER_TICK)
	add_child(_views)
	_views.level = level
	pinball.fold_snapshot({"tick": RENDER_TICK, "balls": [{"ball": 1, "at": BALL}]})
	_views.on_snapshot(RENDER_TICK, {})
	if moment != "none":
		_play(pinball)
	if stage == "close_up":
		var lens := _views.close_up.camera
		lens.global_transform = _views.close_up.marker.global_transform
		lens.make_current()
		return
	var camera := Camera3D.new()
	add_child(camera)
	var spot := get_tree().get_first_node_in_group(&"spawn_pinball") as Node3D
	var table := _views.table.global_position
	var eye := spot.global_position
	if bystander_m > 0.0:
		var away := Vector3(eye.x - table.x, 0.0, eye.z - table.z).normalized()
		eye = Vector3(table.x, eye.y, table.z) + away * bystander_m
	camera.look_at_from_position(eye + Vector3.UP * EYE_M, table)
	camera.current = true


# Plays `moment` on the ball as the views would: its body's flash, the pop, the display's text.
func _play(pinball: ClientPinball) -> void:
	var fields := {
		"pop": {"target": &"pop", "points": 100},
		"skill": {"target": &"lane_2", "points": 5000, "skill": true},
		"jackpot": {"target": &"orbit_left", "points": 10000, "jackpot": true},
		"multiball": {"target": &"dock", "points": 1000, "multiball": true},
	}
	# The moment as the wire decodes it (every field; a client/ file never sets `.game`).
	var decoded := {
		"game": pinball.game_serial(),
		"target": &"",
		"ball": 1,
		"points": 0,
		"skill": false,
		"combo": false,
		"jackpot": false,
		"multiball": false,
		"saved": false,
	}
	decoded.merge(fields[moment] as Dictionary, true)
	_views.play_moment(decoded, float(RENDER_TICK))


func _member(peer: int, member_name: String, colour: int) -> void:
	var member := ClientModel.Member.new()
	member.name = member_name
	member.colour = colour
	_model.roster[peer] = member


func _light() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.5, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.55, 0.65, 0.75)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.5, 0.5, 0.55)
	add_child(environment)
