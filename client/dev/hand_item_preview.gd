extends Node3D
## The item in the shipped character's hand for `tools\run.cmd shot` (#1788, ARCHITECTURE §4.7.53):
## one remote body wearing the shipped character with `kind` in its hand as ItemViews draws it (a
## knife or a mug on the Grip socket by its hold, the hand closed, the knife's wrist turned; any
## other kind on the Hand socket), playing `base`, turned so its right hand faces the camera.
## `close` frames the hand from 0.6 m (the camera follows it every frame, so a moving clip stays in
## the shot); else the body from a player's distance at the game's eye height. Without the LFS art
## the body stays a capsule. Dev only: nothing here reaches the game.

const MODE := "res://content/modes/base_mode.tres"
const BODY := preload("res://client/player/remote_player_body.tscn")
## How far the close-up's camera stands from the hand, in metres; `close_from` is from where.
const CLOSE_M := 0.6
@export var close_from := Vector3(0.55, 0.25, 1.0)

@export var base: StringName = AvatarClips.IDLE
@export var kind: StringName = &"knife"
@export var close := false

var _body: RemotePlayerBody
var _camera: Camera3D


func _ready() -> void:
	var rules := (load(MODE) as GameMode).player_rules
	_add_floor()
	_add_light()
	_body = BODY.instantiate() as RemotePlayerBody
	_body.rules = rules
	add_child(_body)
	_body.set_character(CharacterSet.load_default())
	_body.set_colour(BodyColours.of(0))
	_body.rotation = Vector3(0.0, PI + deg_to_rad(35.0), 0.0)
	var held := ItemView.make(1, kind, Color.WHITE)
	var point := _body.grip_point() if held.grips() else _body.hand_point()
	point.add_child(held)
	# As ItemViews places it: a kind held in the fist by its hold, the hand closed round it.
	if held.grips():
		held.transform = held.hand_hold()
		_body.set_holding(true, true, held.turns_wrist())
	_body.apply_plan(_plan())
	_camera = Camera3D.new()
	add_child(_camera)
	_camera.fov = 50.0
	_camera.make_current()
	_frame()


func _process(_delta: float) -> void:
	_frame()


## The plan that plays `base` in place: a move clip (Locomotion.POINTS) as its family at its own
## heading, a clip the rig has a slot for alone, any other the idle with a warning.
func _plan() -> AvatarClips.Plan:
	var plan := AvatarClips.Plan.new()
	plan.base = base
	for point: Dictionary in Locomotion.POINTS:
		if point["clip"] == base:
			plan.slot = point["family"] as StringName
			plan.blend = Locomotion.blend_position(deg_to_rad(point["heading_deg"] as float))
			plan.back = plan.slot == Locomotion.BACK
			return plan
	if CharacterRig.SLOTS.has(base):
		plan.slot = base
	else:
		push_warning("hand_item_preview: no slot plays %s; the idle stands in" % base)
		plan.base = AvatarClips.IDLE
		plan.slot = AvatarClips.IDLE
	return plan


func _frame() -> void:
	if not close:
		_camera.global_transform = Transform3D(
			Basis.from_euler(Vector3(deg_to_rad(-8.0), 0.0, 0.0)), Vector3(0.0, 1.6, 3.2)
		)
		return
	var hand := _body.hand_point().global_position
	_camera.look_at_from_position(hand + close_from.normalized() * CLOSE_M, hand)


func _add_floor() -> void:
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(20.0, 20.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.32, 0.34, 0.3)
	plane.material = material
	floor_mesh.mesh = plane
	add_child(floor_mesh)


func _add_light() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(30.0), 0.0)
	add_child(sun)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.55, 0.6, 0.66)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.6, 0.6, 0.6)
	add_child(environment)
