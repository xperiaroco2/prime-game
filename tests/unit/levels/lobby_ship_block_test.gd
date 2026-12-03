extends GdUnitTestSuite
## #1751: in the lobby a player walked and crouched in beside and under the docked ship (the skat in
## the hall's middle) and saw its raw underside: its skin has no colliders and it hovers on its
## legs, its wing edges 1.2 to 2.7 m over the floor. The engineer's (a): the walkable hall ends at
## the ship's outline. `ShipBlock` (tests/fixtures/lobby_ship_block.gd writes its prisms) closes it.
## Checked in the host's collision world (LevelWorld, invariant 7: the player walks on the same
## colliders) against the ship's footprint, the plan of its shown meshes, kept as data out of Git
## LFS (the fixture's PLAN), so CI, with no LFS content, checks the same outline: from the lobby's
## spawns a capsule that steps, jumps and crouches across the hall's floor (a fill of CELL_M cells)
## reaches no floor under the ship; the block's edges keep within OUTLINE_M of the ship's outline;
## and the only floor it takes from the hall lies under the ship or beside it, the bar, the
## pinball, the mirror and the paths round the ship as walkable as before. With the ship's art here
## (not in CI: its GLBs are LFS pointers there; the nightly lfs job pulls them) the plan is checked
## to be the art's.

const LOBBY := "res://levels/lobby/lobby.tscn"
const BASE_MODE := "res://content/modes/base_mode.tres"
const ShipBlock := preload("res://tests/fixtures/lobby_ship_block.gd")
const Check := preload("res://tools/assets/asset_check.gd")
## The belly's skin, the widest part of the footprint: an LFS pointer where the art is not here.
const SKIN := "res://assets/environment/ship/skin_belly.glb"
## The fill's cells and its bounds: the hall's floor inside its walls, the window's bow to z 16.
const CELL_M := 0.25
const FILL := Rect2(-20.0, -30.0, 40.0, 46.0)
## How far a block's edge may stand off the ship's outline (the convex hull over the notch between
## the stern's outer and middle engines is the widest, 0.25 m).
const OUTLINE_M := 0.3
## The station and place markers of the hall, each a walk's end: reachable after the block too.
const PLACES: Array[StringName] = [
	&"spawn_lobby_player", &"spawn_tap", &"spawn_pinball", &"spawn_mirror", &"spawn_booth"
]

var _rules: PlayerRules
var _lobby: Node3D
var _host: LevelWorld
var _open: LevelWorld
var _plan: ShipBlock.Plan
## The fills, made once: the hall as shipped, and the hall without the block.
var _reached: Dictionary[Vector2i, float] = {}
var _reached_open: Dictionary[Vector2i, float] = {}


func before() -> void:
	_rules = (load(BASE_MODE) as GameMode).player_rules
	_lobby = (load(LOBBY) as PackedScene).instantiate() as Node3D
	_host = LevelWorld.build(LOBBY)
	_plan = ShipBlock.Plan.read()
	# The hall as it was without the block: the same scene read with ShipBlock taken out.
	var bare := (load(LOBBY) as PackedScene).instantiate()
	var block := bare.get_node_or_null(ShipBlock.BLOCK)
	if block != null:
		bare.remove_child(block)
		block.free()
	_open = LevelWorld.from_scene(bare, LOBBY)
	bare.free()
	_reached = _fill(_host)
	_reached_open = _fill(_open)


func after() -> void:
	_lobby.free()
	_plan = null
	_host = null
	_open = null


func test_the_block_is_one_body_of_prisms_from_the_floor_over_a_jump() -> void:
	assert_array(_host.errors).is_empty()
	var block := _lobby.get_node_or_null(ShipBlock.BLOCK) as StaticBody3D
	assert_object(block).is_not_null()
	if block == null:
		return
	assert_object(block.get_parent()).is_same(_lobby)
	assert_int(block.collision_layer & LevelWorld.WORLD_LAYER).is_equal(LevelWorld.WORLD_LAYER)
	# In the ship's frame, with no turn: the fixture writes the prisms there.
	var ship := _lobby.get_node(ShipBlock.SHIP) as Node3D
	(
		assert_bool(block.transform.is_equal_approx(LevelWorld.transform_in_scene(ship, _lobby)))
		. is_true()
	)
	assert_array(_names_of(block)).contains_exactly(ShipBlock.PIECES)
	# A standing player's capsule over a jump: no player gets over a prism or onto it.
	var over := _rules.capsule_height_m + _rules.jump_height_m
	assert_float(ShipBlock.PRISM_TOP_M).is_greater_equal(over)
	for piece: Node in block.get_children():
		var shape := piece as CollisionShape3D
		assert_object(shape).is_not_null()
		if shape == null:
			continue
		assert_bool(shape.transform.is_equal_approx(Transform3D.IDENTITY)).is_true()
		var prism := shape.shape as ConvexPolygonShape3D
		assert_object(prism).override_failure_message(str(piece.name)).is_not_null()
		if prism == null:
			continue
		for corner: Vector3 in prism.points:
			var why := "%s's corner %s is off the floor and the top" % [piece.name, corner]
			var on_one := (
				is_zero_approx(corner.y) or is_equal_approx(corner.y, ShipBlock.PRISM_TOP_M)
			)
			assert_bool(on_one).override_failure_message(why).is_true()


func test_no_player_reaches_the_floor_under_the_ship() -> void:
	assert_int(_reached.size()).is_greater(10000)
	# No reached floor lies inside the ship's outline, under any part of it at any height.
	var under: Array[String] = []
	for cell: Vector2i in _reached:
		var at := _centre(cell, _reached[cell])
		if _plan.over(at.x, at.z):
			under.append("(%.2f, %.2f)" % [at.x, at.z])
	(
		assert_array(under)
		. override_failure_message(
			(
				"%d floor cells under the ship are reached, such as %s"
				% [under.size(), under.slice(0, 5)]
			)
		)
		. is_empty()
	)


## Without the block the fill reaches the floor under the ship, under its belly and wings within a
## standing player's height: the test above can fail.
func test_without_the_block_a_player_reaches_under_the_ship() -> void:
	var under := 0
	for cell: Vector2i in _reached_open:
		var at := _centre(cell, _reached_open[cell])
		if _plan.clearance(at + Vector3.UP * 0.02, _rules.capsule_height_m) < INF:
			under += 1
	assert_int(under).is_greater(1000)


## The plan is the art's: measured again from the ship's shown meshes, each sample's value (off the
## ship, or its height step) is the plan's there or at a neighbouring sample (2.5 cm of x, 5 cm of
## z), and the ship stays inside the plan's bounds. Red after a new ship package or a moved ship:
## run the fixture again.
func test_the_plan_is_the_ship_s_art() -> void:
	assert_int(_plan.rows.size()).is_greater(0)
	assert_bool(_plan.clipped()).override_failure_message("the plan reaches its bounds").is_false()
	if Check.is_lfs_pointer(SKIN):
		print("skip: %s is a Git LFS pointer (no LFS content here): the plan is unchecked" % SKIN)
		assert_bool(FileAccess.get_file_as_string(SKIN).contains("oid sha256:")).is_true()
		return
	var fresh := ShipBlock.Plan.measured(ShipBlock.footprint(_lobby))
	assert_bool(fresh.clipped()).override_failure_message("the ship outgrew the plan").is_false()
	var off := _plan.differences(fresh)
	(
		assert_array(Array(off))
		. override_failure_message(
			(
				"the plan differs from the art at %d samples, such as %s: run %s again"
				% [off.size(), off.slice(0, 5), "tests/fixtures/lobby_ship_block.gd"]
			)
		)
		. is_empty()
	)


func test_the_block_keeps_to_the_ship_s_outline() -> void:
	var block := _lobby.get_node(ShipBlock.BLOCK) as StaticBody3D
	var to_hall := LevelWorld.transform_in_scene(block, _lobby)
	var off: Array[String] = []
	for piece: Node in block.get_children():
		var prism := (piece as CollisionShape3D).shape as ConvexPolygonShape3D
		var plan := PackedVector2Array()
		for corner: Vector3 in prism.points:
			if is_zero_approx(corner.y):
				var at := to_hall * corner
				plan.append(Vector2(at.x, at.z))
		var ring := Geometry2D.convex_hull(plan)
		for i: int in ring.size() - 1:
			var steps := maxi(1, ceili(ring[i].distance_to(ring[i + 1]) / 0.1))
			for s: int in steps + 1:
				var p := ring[i].lerp(ring[i + 1], float(s) / steps)
				if _plan.stray(p.x, p.y, OUTLINE_M) == INF:
					off.append("%s (%.2f, %.2f)" % [piece.name, p.x, p.y])
	(
		assert_array(off)
		. override_failure_message(
			(
				"%d points of the block's edges stand over %.2f m off the ship, such as %s"
				% [off.size(), OUTLINE_M, off.slice(0, 5)]
			)
		)
		. is_empty()
	)


func test_the_block_takes_only_the_floor_by_the_ship() -> void:
	var before_block := _reached_open
	var after_block := _reached
	# The floor a capsule's centre loses at the ship's edge: its radius past the block, which stands
	# up to OUTLINE_M off the outline, and half a cell's diagonal.
	var near := _rules.capsule_radius_m + OUTLINE_M + CELL_M * 0.75
	var far: Array[String] = []
	for cell: Vector2i in before_block:
		if after_block.has(cell):
			continue
		var at := _centre(cell, before_block[cell])
		if _plan.stray(at.x, at.z, near) == INF:
			far.append("(%.2f, %.2f)" % [at.x, at.z])
	(
		assert_array(far)
		. override_failure_message(
			(
				"the block takes %d floor cells over %.2f m from the ship, such as %s"
				% [far.size(), near, far.slice(0, 5)]
			)
		)
		. is_empty()
	)
	# The block opens no floor of its own.
	var opened := after_block.keys().filter(
		func(cell: Vector2i) -> bool: return not before_block.has(cell)
	)
	assert_array(opened).is_empty()
	# Every spawn, station and place of the hall is reached still.
	for node: Node in _lobby.find_children("*", "Marker3D", true, false):
		var marker := node as Marker3D
		var group := PLACES.filter(func(tag: StringName) -> bool: return marker.is_in_group(tag))
		if group.is_empty():
			continue
		var at := LevelWorld.transform_in_scene(marker, _lobby).origin
		var cell := Vector2i(floori(at.x / CELL_M), floori(at.z / CELL_M))
		(
			assert_bool(after_block.has(cell))
			. override_failure_message("%s at %s is not reached" % [marker.name, at])
			. is_true()
		)


## The floor cells a player reaches from the lobby's spawns in `world`, each with its floor's
## height: a cell's neighbour is reached when a floor lies under it no higher than a jump above
## this one's (any lower) and a standing or a crouched capsule fits on it.
func _fill(world: LevelWorld) -> Dictionary[Vector2i, float]:
	var space := world.space_state()
	var reached: Dictionary[Vector2i, float] = {}
	var queue: Array[Vector2i] = []
	for node: Node in _lobby.find_children("*", "Marker3D", true, false):
		if not node.is_in_group(&"spawn_lobby_player"):
			continue
		var at := LevelWorld.transform_in_scene(node as Node3D, _lobby).origin
		var start := Vector2i(floori(at.x / CELL_M), floori(at.z / CELL_M))
		var y := _floor(space, start, at.y + 1.0, at.y - 1.0)
		if not is_nan(y) and not reached.has(start):
			reached[start] = y
			queue.append(start)
	var stand := _capsule(_rules.capsule_height_m)
	var crouch := _capsule(_rules.crouch_height_m)
	var low := Vector2i(floori(FILL.position.x / CELL_M), floori(FILL.position.y / CELL_M))
	var high := Vector2i(floori(FILL.end.x / CELL_M), floori(FILL.end.y / CELL_M))
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		var from_y: float = reached[cell]
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := cell + step
			if reached.has(next) or next.x < low.x or next.y < low.y:
				continue
			if next.x > high.x or next.y > high.y:
				continue
			var top := from_y + _rules.jump_height_m
			var y := _floor(space, next, top + 0.05, from_y - 3.0)
			if is_nan(y) or y > top:
				continue
			if not _fits(space, stand, next, y) and not _fits(space, crouch, next, y):
				continue
			reached[next] = y
			queue.append(next)
	return reached


## The floor's height under `cell`'s centre between `top` and `bottom` (a ray down), NAN if none.
func _floor(space: PhysicsDirectSpaceState3D, cell: Vector2i, top: float, bottom: float) -> float:
	var x := (cell.x + 0.5) * CELL_M
	var z := (cell.y + 0.5) * CELL_M
	var ray := PhysicsRayQueryParameters3D.create(Vector3(x, top, z), Vector3(x, bottom, z))
	ray.collision_mask = LevelWorld.WORLD_LAYER
	var hit := space.intersect_ray(ray)
	return NAN if hit.is_empty() else (hit["position"] as Vector3).y


func _capsule(height: float) -> PhysicsShapeQueryParameters3D:
	var capsule := CapsuleShape3D.new()
	capsule.radius = _rules.capsule_radius_m
	capsule.height = height
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = LevelWorld.WORLD_LAYER
	return query


## Whether `query`'s capsule, its feet just over the floor at `y` of `cell`, meets nothing.
func _fits(
	space: PhysicsDirectSpaceState3D, query: PhysicsShapeQueryParameters3D, cell: Vector2i, y: float
) -> bool:
	var height := (query.shape as CapsuleShape3D).height
	query.transform = Transform3D(Basis.IDENTITY, _centre(cell, y + height / 2.0 + 0.05))
	return space.intersect_shape(query, 1).is_empty()


func _centre(cell: Vector2i, y: float) -> Vector3:
	return Vector3((cell.x + 0.5) * CELL_M, y, (cell.y + 0.5) * CELL_M)


func _names_of(node: Node) -> Array[StringName]:
	var names: Array[StringName] = []
	for child: Node in node.get_children():
		names.append(child.name)
	return names
