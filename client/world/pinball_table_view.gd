class_name PinballTableView
extends Node3D
## The pinball's table as every window near the machine draws it (#1400; ARCHITECTURE §4.7.63):
## the host's table scene (§7.1.22's scene contract, `levels/pinball/pinball_table.tscn`) read
## once and drawn as plain meshes, one per collision shape, with no physics body anywhere in the
## client's tree (a collider here would stop the own player's rays and body); the two flippers
## turned toward the held state the host told everyone (PinballState's `left` and `right`) at the
## host's swing and speed; the ball where PinballBallTrack puts it. PinballViews places it on the
## level's table marker and feeds it; it reads nothing itself.
##
## The look is a placeholder in the Toy style (flat colours; provisional, not a decision): the
## engineer's art replaces the greybox and keeps the contract.
##
## The feedback (#1760; PinballLights decides, PinballFeel's numbers): the inserts are the table
## scene's Marker3Ds named `Insert...` (under its `Inserts`), each drawn as a plain disc at its
## place, dressed by an art mesh of the same name like a body; a lit one glows by an additive
## overlay (material_overlay, so an art mesh keeps its own material). A hit body flashes white the
## same way, a held flipper glows, the whole field flashes or dims through two planes over it, and
## a score pop ("+100") rises over the hit body and fades, seen by everyone near the machine.

## The table scene (a levels/ path, never server/'s PinballTable.SCENE: the client names no
## server/ path, E18).
const SCENE := "res://levels/pinball/pinball_table.tscn"
## The flippers' swing and their times up and back down, and the ball's radius, as the host's
## PinballTableSpec ships them (levels/pinball/pinball_table_spec.tres; a test fails when they
## part): the client draws, the host decides, so these are the look of the host's numbers.
const SWING_DEG := 55.0
const UP_S := 0.025
const DOWN_S := 0.08
const BALL_RADIUS_M := 0.02
## The most balls drawn at once (the multiball's two).
const MOST_BALLS := 2
## The flippers' nodes in the scene and the way each turns about its own Y (the host's turn_sign).
const FLIPPERS: Dictionary[StringName, float] = {&"FlipperLeft": 1.0, &"FlipperRight": -1.0}
## The playfield's thickness under the table's floor (y 0), metres.
const FIELD_M := 0.01
## The placeholder colours (Toy style, provisional, not a decision).
const FIELD_COLOUR := Color(0.11, 0.2, 0.42)
const RAIL_COLOUR := Color(0.93, 0.9, 0.82)
const TARGET_COLOUR := Color(1.0, 0.55, 0.15)
const FLIPPER_COLOUR := Color(0.95, 0.25, 0.3)
const BALL_COLOUR := Color(0.92, 0.93, 0.95)
## A hit body's flash (added white) and a score pop's outline.
const WHITE := Color(0.8, 0.8, 0.8)
const POP_OUTLINE_COLOUR := Color(0.02, 0.03, 0.05, 0.85)
## The art's table (prime-game-art pinball v6, #1702): one mesh per contract body, named as the
## node it dresses (the flippers' pivots at their origins), and the drawn-only Playfield and Glass,
## in the table's frame. Each body it names wears its mesh in place of the greybox's; without it
## (CI's LFS stand-in) the greybox stands.
const ART := "res://assets/environment/pinball/pinball_table.glb"
## The art's meshes that dress no body: drawn only.
const DRAWN_ONLY: Array[StringName] = [&"Playfield", &"Glass"]
## The inserts' prefix (the scene's Marker3Ds) and each group's disc radius (metres) and colour, by
## name prefix: the blueprint's (#1741's decision page: lanes and the multiplier cyan, the drops
## pink, the dock's ring, the ball save and the skill lane amber). Provisional, not a decision.
const INSERT := "Insert"
const INSERT_LOOKS: Dictionary[String, Array] = {
	"InsertLane": [0.014, Color(0.16, 0.84, 0.93)],
	"InsertDrop": [0.013, Color(0.94, 0.48, 0.53)],
	"InsertDock": [0.011, Color(0.95, 0.71, 0.36)],
	"InsertMultiplier": [0.016, Color(0.16, 0.84, 0.93)],
	"InsertOrbit": [0.016, Color(0.16, 0.84, 0.93)],
	"InsertSave": [0.016, Color(0.95, 0.71, 0.36)],
}
## A disc's height and its centre over the table's floor (above a lane's 2 mm sensor), metres; the
## field's flash and dim planes just over the discs.
const INSERT_H_M := 0.001
const INSERT_Y_M := 0.0025
const OVERLAY_Y_M := 0.0035
## An unlit insert's disc: its colour this dark.
const UNLIT := 0.25
## A score pop's height over its body's centre, metres: its foot clear of a pop's cap (2.5 cm
## up), since it is drawn with the depth test.
const POP_UP_M := 0.07

## The held state as the host told it; step() turns the flippers toward it.
var left := false
var right := false
## The first ball's mesh, and every ball's (MOST_BALLS, the first first).
var ball := MeshInstance3D.new()
var balls: Array[MeshInstance3D] = []
## The table's art (null: ART, when its package is here; tests give their own) and whether the
## table wears it.
var art: PackedScene
var dress := true
## The feedback's lights (#1760): PinballViews steps it and hands it the moments; show_lights draws.
var lights := PinballLights.new()

## The flippers' pivots (FLIPPERS' order), their rest transforms and their angles (radians).
var _pivots: Array[Node3D] = []
var _rest: Array[Transform3D] = []
var _angles: Array[float] = []
var _built := false
## The greybox meshes drawn for each body (and the field, "Playfield"), by its name.
var _greybox: Dictionary[StringName, Array] = {}
## Every body's meshes by its target id (a drop shows down by hiding them), and each target body's
## id by its name.
var _targets: Dictionary[StringName, Array] = {}
var _target_of: Dictionary[StringName, StringName] = {}
## Each target body by its name: [its target id, its kind (the scene's `kind`), its centre].
var _bodies: Dictionary[StringName, Array] = {}
## Each insert's mesh (the greybox disc, or the art's once dressed) and glow colour, by name.
var _inserts: Dictionary[StringName, MeshInstance3D] = {}
var _insert_colours: Dictionary[StringName, Color] = {}
## The glow drawn now on each mesh (an insert's, a body's flash, a flipper's; none: no entry), so a
## material changes only when it does.
var _glows: Dictionary[MeshInstance3D, Color] = {}
## Each glowing mesh's own overlay material, made once.
var _overlays: Dictionary[MeshInstance3D, StandardMaterial3D] = {}
var _field_flash := MeshInstance3D.new()
var _field_dim := MeshInstance3D.new()
## The score pops showing: [label, its age in seconds, its start place].
var _pops: Array[Array] = []


func _init() -> void:
	name = "PinballTable"
	var sphere := SphereMesh.new()
	sphere.radius = BALL_RADIUS_M
	sphere.height = BALL_RADIUS_M * 2.0
	sphere.material = _material(BALL_COLOUR)
	for i in MOST_BALLS:
		var mesh := ball if i == 0 else MeshInstance3D.new()
		mesh.name = "Ball" if i == 0 else "Ball%d" % (i + 1)
		mesh.mesh = sphere
		mesh.visible = false
		balls.append(mesh)
		add_child(mesh)
	# The field's flash and dim planes: children from the start (sized by build()), hidden.
	for plane: MeshInstance3D in [_field_flash, _field_dim]:
		plane.visible = false
		add_child(plane)


## Whether the table is drawn (the scene was read and held a flipper pair).
func built() -> bool:
	return _built


## Reads the table scene and draws it, once; whether it is drawn.
func build() -> bool:
	if _built:
		return true
	var packed := load(SCENE) as PackedScene
	if packed == null:
		push_error("pinball: no table scene at %s" % SCENE)
		return false
	var source := packed.instantiate() as Node3D
	var field := AABB()
	var first := true
	for shape: CollisionShape3D in _shapes(source):
		var owner_body := shape.get_parent() as Node3D
		var sign_of: float = FLIPPERS.get(owner_body.name, 0.0)
		var mesh := _mesh_of(shape, owner_body, sign_of != 0.0)
		if mesh == null:
			continue
		var at := _in_scene(shape, source)
		var box := at * mesh.mesh.get_aabb()
		field = box if first else field.merge(box)
		first = false
		_greybox_of(owner_body.name).append(mesh)
		if owner_body.has_meta(&"target_id"):
			var id := StringName(str(owner_body.get_meta(&"target_id")))
			_target_of[owner_body.name] = id
			var kind := StringName(str(owner_body.get_meta(&"kind", "target")))
			_bodies[owner_body.name] = [id, kind, _in_scene(owner_body, source).origin]
			if not _targets.has(id):
				_targets[id] = []
			_targets[id].append(mesh)
		if sign_of != 0.0:
			_add_flipper(owner_body, shape, mesh, source)
		else:
			mesh.transform = at
			add_child(mesh)
	for marker: Marker3D in _insert_markers(source):
		_add_insert(marker.name, _in_scene(marker, source).origin)
	source.free()
	if _pivots.size() != FLIPPERS.size():
		push_error("pinball: the table scene has not both flippers")
		return false
	_add_field(field)
	_dress()
	_find_inserts()
	lights.chase = chase_order(_inserts)
	_built = true
	return true


## Turns the flippers toward the held state over `delta` seconds, at the host's speed; the score
## pops rise and fade.
func step(delta: float) -> void:
	_age_pops(delta)
	var held: Array[bool] = [left, right]
	for i in _pivots.size():
		var goal := deg_to_rad(SWING_DEG) if held[i] else 0.0
		var seconds := UP_S if held[i] else DOWN_S
		_angles[i] = move_toward(_angles[i], goal, deg_to_rad(SWING_DEG) / seconds * delta)
		var turn := FLIPPERS.values()[i] as float * _angles[i]
		_pivots[i].transform = _rest[i] * Transform3D(Basis(Vector3.UP, turn))


## A flipper's angle now, radians (0 at rest); `index` 0 is the left.
func flipper_angle(index: int) -> float:
	return _angles[index]


## Draws the first ball at `place` (table-local), or hides it for null; the others hidden.
func show_ball(place: Variant) -> void:
	show_balls([] if place == null else [place])


## Draws a ball at each of `places` (table-local, up to MOST_BALLS) and hides the rest.
func show_balls(places: Array) -> void:
	for i in balls.size():
		var shown := i < places.size() and places[i] is Vector3
		balls[i].visible = shown
		if shown:
			balls[i].position = places[i]


## Shows the drops: the bodies whose target id is in `down` hidden (dropped into the field), the
## others shown.
func show_drops(down: Array[StringName]) -> void:
	for id: StringName in _targets:
		for mesh: Variant in _targets[id]:
			if is_instance_valid(mesh):
				(mesh as Node3D).visible = not down.has(id)


## Rests the flippers and hides the ball (the session or the match ended); the lights and the
## pops forget their effects.
func rest() -> void:
	left = false
	right = false
	for i in _pivots.size():
		_angles[i] = 0.0
		_pivots[i].transform = _rest[i]
	show_ball(null)
	lights.clear()
	for pop: Array in _pops:
		(pop[0] as Node).queue_free()
	_pops.clear()


## The target body that `target` names nearest to `place` (a table-local Vector3, or null: the
## first in the scene's order), or &"" when no body has that target: the three pops share `pop`.
func body_for(target: StringName, place: Variant) -> StringName:
	var found := &""
	var best := INF
	for body_name: StringName in _bodies:
		if _bodies[body_name][0] != target:
			continue
		var far := 0.0
		if place is Vector3:
			var at: Vector3 = _bodies[body_name][2]
			var drawn: Vector3 = place
			far = Vector2(at.x, at.z).distance_to(Vector2(drawn.x, drawn.z))
		if far < best:
			best = far
			found = body_name
	return found


## Body `body_name`'s kind (the scene's `kind`: `pop`, `sling`, `lane`...), or &"" for none.
func kind_of(body_name: StringName) -> StringName:
	return _bodies[body_name][1] if _bodies.has(body_name) else &""


## Every insert's name (the scene's Insert markers).
func insert_names() -> Array[StringName]:
	var names: Array[StringName] = []
	names.assign(_inserts.keys())
	return names


## Insert `insert_name`'s mesh, or null.
func insert_mesh(insert_name: StringName) -> MeshInstance3D:
	return _inserts.get(insert_name)


## Draws the lights for `pinball`'s state now (lights' levels): each insert's glow, each target
## body's flash, the held flippers' glow, the field's flash and dim.
func show_lights(pinball: ClientPinball) -> void:
	for insert_name: StringName in _inserts:
		var level := lights.level(insert_name, pinball)
		_glow(_inserts[insert_name], _scaled(_insert_colours[insert_name], level), level > 0.0)
	for body_name: StringName in _bodies:
		for mesh: MeshInstance3D in _meshes_of(body_name):
			_glow(mesh, WHITE, lights.flashing(body_name))
	var held: Array[bool] = [pinball.left, pinball.right]
	for i in _pivots.size():
		for child: Node in _pivots[i].get_children():
			if child is MeshInstance3D:
				var glow := _scaled(FLIPPER_COLOUR, PinballFeel.FLIPPER_LEVEL)
				_glow(child as MeshInstance3D, glow, held[i])
	_fade(_field_flash, lights.field_flash())
	_fade(_field_dim, lights.dim())


## Whether `mesh` glows now (an insert lit, a body flashing, a flipper held).
func glowing(mesh: MeshInstance3D) -> bool:
	return _glows.has(mesh)


## The field's flash and dim planes' opacity now (0: hidden).
func field_alpha() -> Vector2:
	return Vector2(_alpha(_field_flash), _alpha(_field_dim))


## A score pop of `points` over body `body_name` (none: nothing), rising and fading for POP_S.
func pop_score(body_name: StringName, points: int) -> void:
	if not _bodies.has(body_name) or points <= 0:
		return
	var at: Vector3 = _bodies[body_name][2] + Vector3.UP * POP_UP_M
	# A body hit again replaces its pop: two on one spot would draw over each other unread.
	for pop: Array in _pops.duplicate():
		if pop[2] == at:
			(pop[0] as Node).queue_free()
			_pops.erase(pop)
	if _pops.size() >= PinballFeel.MOST_POPS:
		(_pops.pop_front()[0] as Node).queue_free()
	var label := Label3D.new()
	label.name = "Pop"
	label.text = "+%d" % points
	label.font = PinballDisplay.ui_font(PinballDisplay.BEST_LOOK)
	label.font_size = PinballFeel.POP_FONT
	label.pixel_size = PinballFeel.POP_PIXEL_M
	label.outline_size = PinballFeel.POP_OUTLINE
	label.modulate = GameUi.THEME.get_color(&"font_color", PinballDisplay.BEST_LOOK)
	label.outline_modulate = POP_OUTLINE_COLOUR
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.position = at
	add_child(label)
	_pops.append([label, 0.0, at])


## The score pops showing, oldest first.
func pops() -> Array[Label3D]:
	var found: Array[Label3D] = []
	for pop: Array in _pops:
		found.append(pop[0] as Label3D)
	return found


# The pops age by `delta`: each rises and fades over POP_S, then goes.
func _age_pops(delta: float) -> void:
	for pop: Array in _pops.duplicate():
		pop[1] += delta
		var t: float = pop[1] / PinballFeel.POP_S
		var label := pop[0] as Label3D
		if t >= 1.0:
			label.queue_free()
			_pops.erase(pop)
			continue
		label.position = (pop[2] as Vector3) + Vector3.UP * PinballFeel.POP_RISE_M * t
		var alpha := clampf((1.0 - t) / 0.4, 0.0, 1.0)
		label.modulate.a = alpha
		label.outline_modulate.a = alpha * POP_OUTLINE_COLOUR.a


## `inserts` (name -> mesh) in the order the chases run: round the field, clockwise from the top
## as the player sees it (by angle about the inserts' centre).
static func chase_order(inserts: Dictionary) -> Array[StringName]:
	var centre := Vector3.ZERO
	for mesh: Variant in inserts.values():
		centre += (mesh as Node3D).position
	if not inserts.is_empty():
		centre /= inserts.size()
	var turns: Dictionary[StringName, float] = {}
	for insert_name: StringName in inserts:
		var at := (inserts[insert_name] as Node3D).position - centre
		turns[insert_name] = fposmod(atan2(at.x, -at.z), TAU)
	var names: Array[StringName] = []
	names.assign(inserts.keys())
	names.sort_custom(func(a: StringName, b: StringName) -> bool: return turns[a] < turns[b])
	return names


# Sets `mesh`'s additive glow to `colour` while `on`, none otherwise; a material only on a change.
func _glow(mesh: MeshInstance3D, colour: Color, on: bool) -> void:
	if not is_instance_valid(mesh):
		return
	if not on:
		if _glows.has(mesh):
			_glows.erase(mesh)
			mesh.material_overlay = null
		return
	if _glows.get(mesh) == colour:
		return
	_glows[mesh] = colour
	# One overlay per mesh, kept while the mesh lives: a blink only puts it on and takes it off.
	if not _overlays.has(mesh):
		_overlays[mesh] = _glow_material()
	var made := _overlays[mesh]
	made.albedo_color = colour
	mesh.material_overlay = made


# `colour` at `level` (0 to 1) as added light: the RGB scaled, opaque (an added colour's alpha
# would scale it again).
static func _scaled(colour: Color, level: float) -> Color:
	return Color(colour.r * level, colour.g * level, colour.b * level, 1.0)


# A plane's opacity `alpha` (0: hidden).
static func _fade(plane: MeshInstance3D, alpha: float) -> void:
	plane.visible = alpha > 0.0 and plane.mesh != null
	if plane.visible:
		var made := (plane.mesh as PlaneMesh).material as StandardMaterial3D
		made.albedo_color.a = alpha


static func _alpha(plane: MeshInstance3D) -> float:
	if not plane.visible or plane.mesh == null:
		return 0.0
	return ((plane.mesh as PlaneMesh).material as StandardMaterial3D).albedo_color.a


static func _glow_material() -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	made.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	made.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return made


# A target body's meshes now: its greybox's, or the art's that dresses it.
func _meshes_of(body_name: StringName) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	if _greybox.has(body_name):
		for mesh: Variant in _greybox[body_name]:
			if is_instance_valid(mesh):
				found.append(mesh as MeshInstance3D)
		return found
	var dressed := get_node_or_null(NodePath(String(body_name))) as MeshInstance3D
	if dressed != null:
		found.append(dressed)
	return found


# The scene's insert markers (Marker3Ds named Insert...), anywhere under `root`, in tree order.
static func _insert_markers(root: Node) -> Array[Marker3D]:
	var found: Array[Marker3D] = []
	for node: Node in root.find_children(INSERT + "*", "Marker3D", true, false):
		found.append(node as Marker3D)
	return found


# A greybox insert: a flat disc of its group's size and dark colour at `at` on the floor.
func _add_insert(insert_name: StringName, at: Vector3) -> void:
	var look: Array = [0.008, RAIL_COLOUR]
	for prefix: String in INSERT_LOOKS:
		if String(insert_name).begins_with(prefix):
			look = INSERT_LOOKS[prefix]
	var disc := CylinderMesh.new()
	disc.top_radius = look[0]
	disc.bottom_radius = look[0]
	disc.height = INSERT_H_M
	var colour: Color = look[1]
	disc.material = _material(colour * UNLIT)
	var mesh := MeshInstance3D.new()
	mesh.name = insert_name
	mesh.mesh = disc
	mesh.position = Vector3(at.x, INSERT_Y_M, at.z)
	add_child(mesh)
	_greybox_of(insert_name).append(mesh)
	_insert_colours[insert_name] = colour
	_inserts[insert_name] = mesh


# Each insert's mesh after the dress: the art's of its name, else the greybox disc.
func _find_inserts() -> void:
	for insert_name: StringName in _inserts.keys():
		if _greybox.has(insert_name):
			continue
		var dressed := get_node_or_null(NodePath(String(insert_name))) as MeshInstance3D
		if dressed != null:
			_inserts[insert_name] = dressed


## One pivot per flipper body, at the body's place in the scene (nested or not), with a mesh per
## shape under it: a body with two shapes turns both.
func _add_flipper(
	body: Node3D, shape: CollisionShape3D, mesh: MeshInstance3D, source: Node3D
) -> void:
	# FLIPPERS' order, whatever the scene's.
	var index := FLIPPERS.keys().find(body.name)
	while _pivots.size() <= index:
		_pivots.append(null)
		_rest.append(Transform3D.IDENTITY)
		_angles.append(0.0)
	var pivot := _pivots[index]
	if pivot == null:
		pivot = Node3D.new()
		pivot.name = body.name
		_rest[index] = _in_scene(body, source)
		pivot.transform = _rest[index]
		add_child(pivot)
		_pivots[index] = pivot
	mesh.transform = _in_scene(shape, body)
	mesh.name = "Mesh"
	pivot.add_child(mesh)


## The playfield under the shapes' footprint, its top at the table's floor.
func _add_field(field: AABB) -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = "Playfield"
	var box := BoxMesh.new()
	box.size = Vector3(field.size.x, FIELD_M, field.size.z)
	box.material = _material(FIELD_COLOUR)
	mesh.mesh = box
	var centre := field.get_center()
	mesh.position = Vector3(centre.x, -FIELD_M / 2.0, centre.z)
	add_child(mesh)
	_greybox_of(&"Playfield").append(mesh)
	# The field's flash (white, added) and dim (black, over) planes, hidden until used.
	_add_plane(_field_flash, "FieldFlash", field, Color(1, 1, 1, 0), true)
	_add_plane(_field_dim, "FieldDim", field, Color(0, 0, 0, 0), false)


# A plane over the field's footprint, just over the inserts: added light, or a colour over it.
func _add_plane(
	plane: MeshInstance3D, plane_name: String, field: AABB, colour: Color, added: bool
) -> void:
	plane.name = plane_name
	var flat := PlaneMesh.new()
	flat.size = Vector2(field.size.x, field.size.z)
	var made := _glow_material()
	if not added:
		made.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	made.albedo_color = colour
	flat.material = made
	plane.mesh = flat
	var centre := field.get_center()
	plane.position = Vector3(centre.x, OVERLAY_Y_M, centre.z)


## The art's meshes in place of the greybox's (ART): each art mesh at its place in the table's
## frame, a flipper's under its pivot so it turns with it; the greybox meshes of each body it names
## freed. Without the art (or with CI's stand-in, which has no Playfield) nothing changes.
func _dress() -> void:
	if not dress:
		return
	var packed := art
	if packed == null:
		if not ResourceLoader.exists(ART):
			return
		packed = load(ART) as PackedScene
	if packed == null:
		return
	var made := packed.instantiate()
	var dressed := made as Node3D
	if dressed == null or dressed.find_child("Playfield", true, false) == null:
		if made != null:
			made.free()
		return
	# Art made for another layout would draw parts where the host has none (#1753: the grey table
	# came before its art): a mesh named for no body of the scene keeps the whole greybox.
	for node: Node in dressed.find_children("*", "MeshInstance3D", true, false):
		if not _greybox.has(node.name) and not node.name in DRAWN_ONLY:
			push_warning(
				"pinball: the table's art has %s, no body of the scene; greybox" % node.name
			)
			dressed.free()
			return
	for node: Node in dressed.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var at := _in_scene(mesh, dressed)
		mesh.get_parent().remove_child(mesh)
		mesh.owner = null
		# Only the look comes over: a collider or anything else under a mesh would be a body in the
		# client's tree (an import suffix), stopping the own player's rays.
		for child: Node in mesh.get_children():
			if not child is VisualInstance3D:
				child.free()
		for greybox: Variant in _greybox.get(mesh.name, []):
			(greybox as Node).free()
		_greybox.erase(mesh.name)
		if _target_of.has(mesh.name):
			var meshes: Array = _targets[_target_of[mesh.name]]
			meshes.assign(
				meshes.filter(func(each: Variant) -> bool: return is_instance_valid(each))
			)
			meshes.append(mesh)
		var index := FLIPPERS.keys().find(mesh.name)
		if index >= 0:
			mesh.transform = _rest[index].affine_inverse() * at
			_pivots[index].add_child(mesh)
		else:
			mesh.transform = at
			add_child(mesh)
	dressed.free()
	for body_name: StringName in _greybox:
		if not String(body_name).begins_with(INSERT):
			push_warning(
				"pinball: the table's art has no mesh for %s; its greybox stands" % body_name
			)


## The greybox meshes recorded for the body `body_name`.
func _greybox_of(body_name: StringName) -> Array:
	if not _greybox.has(body_name):
		_greybox[body_name] = []
	return _greybox[body_name]


## A mesh of `shape`'s size (a box or a cylinder), coloured by what its body is; null for another
## shape.
func _mesh_of(shape: CollisionShape3D, body: Node3D, flipper: bool) -> MeshInstance3D:
	var made: PrimitiveMesh
	var box := shape.shape as BoxShape3D
	var cylinder := shape.shape as CylinderShape3D
	if box != null:
		var cube := BoxMesh.new()
		cube.size = box.size
		made = cube
	elif cylinder != null:
		var tube := CylinderMesh.new()
		tube.top_radius = cylinder.radius
		tube.bottom_radius = cylinder.radius
		tube.height = cylinder.height
		made = tube
	else:
		return null
	var colour := RAIL_COLOUR
	if flipper:
		colour = FLIPPER_COLOUR
	elif body.has_meta(&"target_id"):
		colour = TARGET_COLOUR
	made.material = _material(colour)
	var mesh := MeshInstance3D.new()
	mesh.name = body.name
	mesh.mesh = made
	return mesh


## Every CollisionShape3D under `root`, in tree order.
static func _shapes(root: Node) -> Array[CollisionShape3D]:
	var found: Array[CollisionShape3D] = []
	for child: Node in root.get_children():
		var shape := child as CollisionShape3D
		if shape != null and shape.get_parent() is Node3D:
			found.append(shape)
		found.append_array(_shapes(child))
	return found


## `node`'s transform in `root`'s frame (the scene is off the tree: no global_transform).
static func _in_scene(node: Node3D, root: Node3D) -> Transform3D:
	var at := Transform3D.IDENTITY
	var walk: Node = node
	while walk != null and walk != root:
		var spatial := walk as Node3D
		if spatial != null:
			at = spatial.transform * at
		walk = walk.get_parent()
	return at


static func _material(colour: Color) -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.albedo_color = colour
	made.roughness = 0.6
	return made
