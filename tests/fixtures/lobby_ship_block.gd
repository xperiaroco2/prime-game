extends SceneTree
## The lobby's ship block (#1751): the walkable hall ends at the docked ship's outline (the
## engineer's (a) on #1751). The ship package's outer skin has no `-col` hints and the ship hovers
## on its legs, its wing edges 1.2 to 2.7 m over the floor, so a player walked and crouched in
## under the wings and the belly and saw the raw underside. `ShipBlock` in levels/lobby/lobby.tscn
## closes it: convex prisms from the floor up to PRISM_TOP_M (a standing capsule's height plus a
## jump: no player gets over or onto them), whose plan is the ship's footprint, the plan of every
## shown mesh of the ship (rays down), cut where the outline turns concave (CUTS: the jaw's
## shoulder, the engines' corner), each piece the convex hull of its rows, simplified to within
## SIMPLIFY_M, the next piece taking the last row of the one before, so no seam opens between
## them (the nose and the wing share a face, the wing and the stern overlap a row).
## Run it after a new ship package or a moved ship:
## `tools/run.sh run tests/fixtures/lobby_ship_block.gd --headless`, and copy each printed
## `points` into its shape in lobby.tscn. It also writes PLAN, the footprint as data, which
## tests/unit/levels/lobby_ship_block_test.gd checks the block against (red while the block strays
## from the outline or a player reaches under the ship) and, with the art here, against the art.

const LOBBY := "res://levels/lobby/lobby.tscn"
const SHIP := ^"Hall/Ship"
const BLOCK := ^"ShipBlock"
## The pieces' names in ShipBlock, north to south.
const PIECES: Array[StringName] = [&"Nose", &"Wing", &"Stern"]
## The hall's z between the pieces: the jaw's shoulder, the corner of the outer engines.
const CUTS: Array[float] = [-20.25, -3.3]
## Where the footprint is scanned: the hall's x and z ranges round the ship. The scan stops a row
## short of the middle engine bell's tip (z 0.5, 2.7 m up): the bot scenarios' lobby walks end at
## (0, 1), a capsule and its margin clear of every collider (lobby_hall_test).
const SCAN_X_M := 14.0
const SCAN_Z: Vector2 = Vector2(-28.0, 0.45)
## The scan's rows (along z) and its step along each row (x).
const ROW_M := 0.1
const STEP_M := 0.02
const SIMPLIFY_M := 0.03
## A standing capsule's height (1.8 m) and a jump (1 m), the base mode's player rules.
const PRISM_TOP_M := 2.8
## The footprint's own collision layer in its own world.
const FOOT_LAYER := 1
## The footprint as data (Plan), kept out of Git LFS so a checkout without the ship's art (CI)
## checks the same outline; its rows every PLAN_ROW_M of z from PLAN_Z.x to PLAN_Z.y, its samples
## every PLAN_STEP_M of x within PLAN_X_M, its heights to PLAN_HEIGHT_M.
const PLAN := "res://tests/fixtures/lobby_ship_plan.json"
const PLAN_X_M := 14.0
const PLAN_Z: Vector2 = Vector2(-28.5, 1.5)
const PLAN_ROW_M := 0.05
const PLAN_STEP_M := 0.025
const PLAN_HEIGHT_M := 0.5
## The height a run holds where the ship has no face over the floor's column (an upward-facing
## face below the floor ray's start only, none seen in the art).
const PLAN_NO_FACE_M := 99.0


## The plan of the ship's shown meshes: a world of its own holding each as a trimesh body, asked
## with rays straight down.
class Footprint:
	extends RefCounted
	var world := World3D.new()
	var _bodies: Array[RID] = []
	var _shapes: Array[Shape3D] = []

	## Whether the ship has a shown mesh over (x, z) of the hall's floor.
	func over(x: float, z: float) -> bool:
		var ray := PhysicsRayQueryParameters3D.create(
			Vector3(x, 10.0, z), Vector3(x, -0.5, z), FOOT_LAYER
		)
		ray.hit_back_faces = true
		return not world.direct_space_state.intersect_ray(ray).is_empty()

	## The height of the ship's lowest face over (x, z) of the hall (a ray up from under the
	## floor), INF where none is.
	func lowest(x: float, z: float) -> float:
		var ray := PhysicsRayQueryParameters3D.create(
			Vector3(x, -0.5, z), Vector3(x, 10.0, z), FOOT_LAYER
		)
		ray.hit_back_faces = true
		var hit := world.direct_space_state.intersect_ray(ray)
		return INF if hit.is_empty() else (hit["position"] as Vector3).y

	func add(faces: PackedVector3Array, at: Transform3D) -> void:
		if faces.is_empty():
			return
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		_shapes.append(shape)
		var body := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_collision_layer(body, FOOT_LAYER)
		PhysicsServer3D.body_set_collision_mask(body, 0)
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, at)
		PhysicsServer3D.body_add_shape(body, shape.get_rid())
		PhysicsServer3D.body_set_space(body, world.space)
		_bodies.append(body)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE:
			for body: RID in _bodies:
				PhysicsServer3D.free_rid(body)


## The footprint as data: each row of z holds its runs, (west x, east x, the lowest face's height)
## in turn, a run's samples all over the ship with one height to PLAN_HEIGHT_M. Measured from the
## art (measured()), kept in PLAN (write(), read()).
class Plan:
	extends RefCounted
	var rows: Array[PackedFloat32Array] = []

	## Whether the ship has a shown mesh over (x, z) of the hall's floor.
	func over(x: float, z: float) -> bool:
		return not is_nan(face(x, z))

	## The height of the ship's lowest face over (x, z) of the hall, from its nearest row (from
	## either row where z lies halfway between two, as a fill cell's centre does); NAN off the ship.
	func face(x: float, z: float) -> float:
		var at := (z - PLAN_Z.x) / PLAN_ROW_M
		var row := roundi(at)
		var y := _in_row(row, x)
		if is_nan(y) and absf(at - floorf(at) - 0.5) < 1e-3:
			y = _in_row(floori(at) + (1 if row == floori(at) else 0), x)
		return y

	## How high over the floor point `at` (y its floor) the ship's lowest face is, up to `up_m`
	## above it (0 where a face reaches down to the floor, a leg); INF where none is, or where the
	## lowest face lies below the floor point (a player stood on the ship, not under it).
	func clearance(at: Vector3, up_m: float) -> float:
		var y := face(at.x, at.z)
		if is_nan(y) or y - at.y > up_m or y < at.y - PLAN_HEIGHT_M * 0.5:
			return INF
		return maxf(y - at.y, 0.0)

	## Whether the ship reaches the plan's bounds (its first or last row, or a row's first or last
	## sample): a ship grown past them, which the plan would clip.
	func clipped() -> bool:
		if rows.is_empty() or not rows[0].is_empty() or not rows[rows.size() - 1].is_empty():
			return true
		var edge := PLAN_X_M - PLAN_STEP_M
		for runs: PackedFloat32Array in rows:
			if not runs.is_empty() and (runs[0] < -edge or runs[runs.size() - 2] > edge):
				return true
		return false

	func _in_row(row: int, x: float) -> float:
		if row < 0 or row >= rows.size():
			return NAN
		var runs := rows[row]
		for i: int in range(0, runs.size(), 3):
			if x >= runs[i] and x <= runs[i + 1]:
				return runs[i + 2]
		return NAN

	## How far the floor point (x, z) lies outside the footprint, searched in rings of 5 cm out to
	## `within_m`: 0 under the ship, INF beyond `within_m`.
	func stray(x: float, z: float, within_m: float) -> float:
		if over(x, z):
			return 0.0
		var r := 0.05
		while r <= within_m + 1e-6:
			for k: int in 24:
				var turn := TAU * k / 24.0
				if over(x + cos(turn) * r, z + sin(turn) * r):
					return r
			r += 0.05
		return INF

	## The plan of `found`: a ray down and a ray up at every sample.
	static func measured(found: Footprint) -> Plan:
		var plan := Plan.new()
		var samples := roundi(PLAN_X_M * 2.0 / PLAN_STEP_M) + 1
		for row: int in roundi((PLAN_Z.y - PLAN_Z.x) / PLAN_ROW_M) + 1:
			var z := PLAN_Z.x + row * PLAN_ROW_M
			var runs := PackedFloat32Array()
			for k: int in samples:
				var x := -PLAN_X_M + k * PLAN_STEP_M
				if not found.over(x, z):
					continue
				var y := minf(found.lowest(x, z), PLAN_NO_FACE_M)
				y = snappedf(y, PLAN_HEIGHT_M)
				var west := x - PLAN_STEP_M * 0.5
				var size := runs.size()
				var joins := size > 0 and is_equal_approx(runs[size - 2], west)
				if joins and is_equal_approx(runs[size - 1], y):
					runs[size - 2] = x + PLAN_STEP_M * 0.5
				else:
					runs.append_array([west, x + PLAN_STEP_M * 0.5, y])
			plan.rows.append(runs)
		return plan

	## PLAN's plan.
	static func read() -> Plan:
		var plan := Plan.new()
		var data := JSON.parse_string(FileAccess.get_file_as_string(PLAN)) as Dictionary
		for runs: Variant in data["rows"] as Array:
			plan.rows.append(PackedFloat32Array(runs as Array))
		return plan

	## Writes the plan to PLAN, a row a line.
	func write() -> void:
		var lines := PackedStringArray()
		for runs: PackedFloat32Array in rows:
			var figures := PackedStringArray()
			for figure: float in runs:
				figures.append(str(snappedf(figure, 0.001)))
			lines.append("[%s]" % ", ".join(figures))
		var made_from := (
			"#1751: tests/fixtures/lobby_ship_block.gd, from the ship's shown meshes in %s" % LOBBY
		)
		var text := '{\n"made_from": "%s",\n"rows": [\n%s\n]\n}\n' % [made_from, ",\n".join(lines)]
		var file := FileAccess.open(PLAN, FileAccess.WRITE)
		file.store_string(text)
		file.close()

	## Where this plan and `other` differ, as "(x, z)" places: a sample of either plan whose value
	## (off the ship, or its height step) the other plan holds neither there nor at a neighbouring
	## sample (x or z), so that a sample a ray grazes at an edge may fall either way. None when both
	## are measured from the same art.
	func differences(other: Plan) -> PackedStringArray:
		var found := PackedStringArray()
		if rows.size() != other.rows.size():
			found.append("%d rows, not %d" % [rows.size(), other.rows.size()])
			return found
		var mine := _grid()
		var theirs := other._grid()
		_unmatched(mine, theirs, found)
		_unmatched(theirs, mine, found)
		return found

	## Each row's samples: the height there, NAN off the ship.
	func _grid() -> Array[PackedFloat32Array]:
		var samples := roundi(PLAN_X_M * 2.0 / PLAN_STEP_M) + 1
		var grid: Array[PackedFloat32Array] = []
		for runs: PackedFloat32Array in rows:
			var line := PackedFloat32Array()
			line.resize(samples)
			line.fill(NAN)
			for i: int in range(0, runs.size(), 3):
				var first := roundi((runs[i] + PLAN_STEP_M * 0.5 + PLAN_X_M) / PLAN_STEP_M)
				var last := roundi((runs[i + 1] - PLAN_STEP_M * 0.5 + PLAN_X_M) / PLAN_STEP_M)
				for k: int in range(maxi(first, 0), mini(last, samples - 1) + 1):
					line[k] = runs[i + 2]
			grid.append(line)
		return grid

	static func _unmatched(
		from: Array[PackedFloat32Array], to: Array[PackedFloat32Array], found: PackedStringArray
	) -> void:
		for row: int in from.size():
			for k: int in from[row].size():
				var value := from[row][k]
				if _holds(to, row, k, value):
					continue
				var near := false
				for dz: int in [-1, 0, 1]:
					for dx: int in [-1, 0, 1]:
						near = near or _holds(to, row + dz, k + dx, value)
				if not near:
					var x := -PLAN_X_M + k * PLAN_STEP_M
					var z := PLAN_Z.x + row * PLAN_ROW_M
					found.append("(%.3f, %.2f): %s on one plan only" % [x, z, str(value)])

	static func _holds(grid: Array[PackedFloat32Array], row: int, k: int, value: float) -> bool:
		if row < 0 or row >= grid.size() or k < 0 or k >= grid[row].size():
			return false
		var there := grid[row][k]
		return is_nan(there) if is_nan(value) else is_equal_approx(there, value)


## The footprint of the ship under `lobby` (the lobby's root, read outside the tree): every mesh
## shown in the scene as saved (lobby_hall.gd frees only nodes saved hidden).
static func footprint(lobby: Node) -> Footprint:
	var found := Footprint.new()
	var ship := lobby.get_node(SHIP) as Node3D
	for node: Node in ship.find_children("*", "MeshInstance3D", true, false):
		var look := node as MeshInstance3D
		if look.mesh == null or not _shown(look, lobby):
			continue
		found.add(look.mesh.get_faces(), LevelWorld.transform_in_scene(look, lobby))
	return found


## The footprint's rows: (z, west x, east x) of the hall, every ROW_M, each x to STEP_M.
static func outline(found: Footprint) -> PackedVector3Array:
	var rows := PackedVector3Array()
	var z := SCAN_Z.x
	while z <= SCAN_Z.y + 1e-6:
		var west := INF
		var east := -INF
		var x := -SCAN_X_M
		while x <= SCAN_X_M + 1e-6:
			if found.over(x, z):
				west = minf(west, x)
				east = maxf(east, x)
			x += STEP_M
		if west < INF:
			rows.append(Vector3(z, west - STEP_M * 0.5, east + STEP_M * 0.5))
		z = snappedf(z + ROW_M, 0.001)
	return rows


## Each piece's plan in the ship's frame (x, z), a closed ring: the hull of its rows, simplified.
static func plans(rows: PackedVector3Array, ship_at: Vector3) -> Array[PackedVector2Array]:
	var bounds: Array[float] = [-INF]
	bounds.append_array(CUTS)
	bounds.append(INF)
	var made: Array[PackedVector2Array] = []
	for piece: int in bounds.size() - 1:
		var from: float = bounds[piece] - (ROW_M if piece > 0 else 0.0)
		var points := PackedVector2Array()
		for row: Vector3 in rows:
			if row.x >= from - 1e-6 and row.x <= bounds[piece + 1] + 1e-6:
				points.append(Vector2(row.y - ship_at.x, row.x - ship_at.z))
				points.append(Vector2(row.z - ship_at.x, row.x - ship_at.z))
		made.append(_simplified(Geometry2D.convex_hull(points)))
	return made


## A closed ring with every point within SIMPLIFY_M of its neighbours' chord dropped.
static func _simplified(ring: PackedVector2Array) -> PackedVector2Array:
	var open := ring.slice(0, ring.size() - 1)
	var dropped := true
	while dropped and open.size() > 3:
		dropped = false
		for i: int in open.size():
			var before := open[(i - 1 + open.size()) % open.size()]
			var after := open[(i + 1) % open.size()]
			var on := Geometry2D.get_closest_point_to_segment(open[i], before, after)
			if open[i].distance_to(on) < SIMPLIFY_M:
				open.remove_at(i)
				dropped = true
				break
	open.append(open[0])
	return open


## Whether `node` and every Node3D over it up to `top` are visible as saved.
static func _shown(node: Node, top: Node) -> bool:
	var walk := node
	while walk != null and walk != top:
		if walk is Node3D and not (walk as Node3D).visible:
			return false
		walk = walk.get_parent()
	return true


func _initialize() -> void:
	var lobby := (load(LOBBY) as PackedScene).instantiate()
	var ship_at := (lobby.get_node(SHIP) as Node3D).position
	var found := footprint(lobby)
	var plan := Plan.measured(found)
	plan.write()
	print("plan: %d rows written to %s" % [plan.rows.size(), PLAN])
	var rows := outline(found)
	print("footprint: %d rows, z %.2f to %.2f" % [rows.size(), rows[0].x, rows[rows.size() - 1].x])
	var made := plans(rows, ship_at)
	for piece: int in made.size():
		var corners := PackedStringArray()
		for top: float in [0.0, PRISM_TOP_M]:
			for i: int in made[piece].size() - 1:
				var p := made[piece][i]
				corners.append("%s, %s, %s" % [_num(p.x), _num(top), _num(p.y)])
		print("%s: points = PackedVector3Array(%s)" % [PIECES[piece], ", ".join(corners)])
	lobby.free()
	quit()


## A metre figure to the centimetre, as Godot writes it (no trailing zeros).
static func _num(value: float) -> String:
	return str(snappedf(value, 0.01))
