class_name PinballPhysics
extends RefCounted
## The pinball table's own 2D physics on the host (#1753, #1741; ARCHITECTURE §7.1.22): the field
## is flat and its slope a pull down the table, so the balls move in the table's XZ plane, here a
## Vector2 (x, z): x right, +y (the table's +Z) toward the drain. PinballTable builds it from the
## table scene and steps it each physics frame; nothing here knows a Node, a scene or core/.
##
## Why its own: the engine's physics at the host's 60 Hz frame turned a flipper 25° between two
## frames, so the same shot threw the ball anywhere up the table (#1741's probe). Here every frame
## is cut into substeps of `substep_s` (1 ms): a flipper turns about 2° and the fastest ball moves
## 5.5 mm per substep, under the thinnest rail's half width plus the ball's radius, so nothing
## tunnels and a flipper's hit depends on where the ball lies on it, not on the frame.
##
## - Walls are capsule edges (a segment and a radius: a box's four sides, a thin box's one capsule
##   with round ends, a circle's single point), found through a grid of CELL_M cells. A ball inside
##   an edge's reach is pushed out along the normal and loses the normal speed its part's `bounce`
##   does not give back.
## - A flipper is a tapered capsule turning about its pivot: toward `rest + up_sign * swing` while
##   held in `flipper_up_s`, back in `flipper_down_s`. Its surface speed at the contact goes into
##   the bounce, so a moving flipper throws the ball and a resting one only stops it.
## - A pop and a sling add their `kick` along the contact normal at each new touch, with seeded
##   jitter (`kick_jitter`, `kick_turn_deg`) so no two kicks repeat a loop exactly.
## - A drop is solid while `solid` (PinballTable lowers it as core/ says) and scores only from its
##   `front`; a gate is solid only for a ball on its `side`. Sensors (a lane, an orbit, the
##   spinner) report the ball's centre entering them (an orbit only moving up the table); the dock
##   catches a slow ball (one at a time), holds it `dock_hold_s` and throws it along its `eject`.
## - A target part's new touch or entry is an event (`events`: ball id, part index); a spinner's
##   entry counts one per turn its speed gives. A ball past the drain, outside the bounds or still
##   for `stuck_s` while no flipper is held is lost (`lost`). Two balls meet as two equal spheres.

enum Kind { WALL, POP, SLING, DROP, TARGET, LANE, ORBIT, SPINNER, DOCK, GATE }

## The grid's cell size, metres.
const CELL_M := 0.05
## A box at most twice this thick is a rail: a capsule, its ends round.
const THIN_M := 0.006
## The substep a spec may ask for, seconds, and the most substeps one frame runs.
const SUBSTEP_RANGE := Vector2(0.0005, 0.004)
const MOST_SUBSTEPS := 100
## The kinds that are sensors: no edges, the ball's centre is tested against their area.
const SENSORS: Array[Kind] = [Kind.LANE, Kind.ORBIT, Kind.SPINNER, Kind.DOCK]


## One body of the table: its kind, its target id (none: &""), how much normal speed it gives back,
## its kick, whether it is solid now (a drop's), and a sensor's area (a box's frame and half size,
## or a circle's centre and radius), a gate's blocking side, the dock's throw.
class Part:
	extends RefCounted
	var kind := Kind.WALL
	var target := &""
	var bounce := 0.0
	var kick := 0.0
	var solid := true
	var to_local := Transform2D.IDENTITY
	var half := Vector2.ZERO
	var centre := Vector2.ZERO
	var radius := 0.0
	var side := Vector2.ZERO
	## A drop's or a stand-up target's face (its body's +Z): only a touch on that side scores.
	var front := Vector2.ZERO
	var eject := Vector2.ZERO
	## A sensor's farthest point from its centre (the quick test before the exact one).
	var reach := 0.0


## A flipper: its pivot, its rest angle (radians, the direction (cos, sin) from the pivot to the
## tip), the way it turns up (-1 or 1), its length and its radii at the pivot and the tip; its angle
## and angular speed now; whether it is held.
class Flipper:
	extends RefCounted
	var pivot := Vector2.ZERO
	var rest := 0.0
	var up_sign := -1.0
	var length := 0.0
	var base_r := 0.0
	var tip_r := 0.0
	var angle := 0.0
	var omega := 0.0
	var held := false

	## The tip's centre now.
	func tip() -> Vector2:
		return pivot + Vector2(cos(angle), sin(angle)) * length

	## How far it turned up from its rest, radians (0 at rest).
	func turned() -> float:
		return (angle - rest) * up_sign


## A ball: its id, place and velocity; the time it still sits in the dock (negative: free) and which
## dock holds it; how long it has been still; the parts it touched at the last substep and the
## sensors its centre is in (a dock it left by a throw stays `spent` until the ball leaves it).
class Ball:
	extends RefCounted
	var id := 0
	var at := Vector2.ZERO
	var velocity := Vector2.ZERO
	var held_s := -1.0
	var held_by := -1
	var still_s := 0.0
	var touching: Dictionary[int, bool] = {}
	var inside: Dictionary[int, bool] = {}
	var spent: Dictionary[int, bool] = {}


var spec: PinballTableSpec
var parts: Array[Part] = []
var flippers: Array[Flipper] = []
var balls: Array[Ball] = []
## The drain's z (a ball past it is lost) and the bounds a ball may not leave (the catch).
var drain := 0.0
var bounds := Rect2()
## Since the last take_events(): [ball id, part index] per target event, oldest first; the ids of
## the balls lost.
var events: Array[Vector2i] = []
var lost: Array[int] = []
var rng := RandomNumberGenerator.new()

var _edge_a := PackedVector2Array()
var _edge_b := PackedVector2Array()
var _edge_r := PackedFloat32Array()
var _edge_part := PackedInt32Array()
## Each edge's midpoint and the square of its half length plus its radius plus the ball's: a ball
## farther from the midpoint cannot touch it (the quick test before the exact one).
var _edge_mid := PackedVector2Array()
var _edge_far := PackedFloat32Array()
var _sensors := PackedInt32Array()
var _cells: Array[PackedInt32Array] = []
var _grid_at := Vector2.ZERO
var _columns := 0
var _rows := 0


func _init(given_spec: PinballTableSpec) -> void:
	spec = given_spec


## Adds `part` and returns its index.
func add_part(part: Part) -> int:
	parts.append(part)
	if part.kind in SENSORS:
		_sensors.append(parts.size() - 1)
	return parts.size() - 1


## A box of `half` size in `frame` (its x and y axes are the box's) for the part `index`: four
## edges, or the sensor's area.
func add_box(index: int, frame: Transform2D, half: Vector2) -> void:
	var part := parts[index]
	if part.kind in SENSORS:
		part.to_local = frame.affine_inverse()
		part.half = half
		part.centre = frame.origin
		part.reach = half.length() + 0.001
		return
	# A thin rail is a capsule: its ends round, so no ball balances on a flat end.
	if minf(half.x, half.y) <= THIN_M:
		var long_axis := frame.x if half.x >= half.y else frame.y
		var length := maxf(half.x, half.y) - minf(half.x, half.y)
		var along := long_axis.normalized() * length
		add_edge(index, frame.origin - along, frame.origin + along, minf(half.x, half.y))
		return
	var corners: Array[Vector2] = [
		frame * Vector2(-half.x, -half.y),
		frame * Vector2(half.x, -half.y),
		frame * Vector2(half.x, half.y),
		frame * Vector2(-half.x, half.y),
	]
	for i in 4:
		add_edge(index, corners[i], corners[(i + 1) % 4], 0.0)


## A circle of `radius` at `centre` for the part `index`: one edge, or the sensor's area.
func add_circle(index: int, centre: Vector2, radius: float) -> void:
	var part := parts[index]
	part.centre = centre
	if part.kind in SENSORS:
		part.radius = radius
		part.reach = radius + 0.001
		return
	add_edge(index, centre, centre, radius)


## A capsule edge from `a` to `b` of `radius` for the part `index`.
func add_edge(index: int, a: Vector2, b: Vector2, radius: float) -> void:
	_edge_a.append(a)
	_edge_b.append(b)
	_edge_r.append(radius)
	_edge_part.append(index)
	_edge_mid.append((a + b) * 0.5)
	var far := a.distance_to(b) * 0.5 + radius + spec.ball_radius_m
	_edge_far.append(far * far)


func add_flipper(flipper: Flipper) -> void:
	flipper.angle = flipper.rest
	flippers.append(flipper)


## Builds the grid over every edge; call once after the last edge.
func finish() -> void:
	var box := Rect2()
	for i in _edge_a.size():
		var edge := _edge_box(i)
		box = edge if i == 0 else box.merge(edge)
	box = box.grow(CELL_M)
	_grid_at = box.position
	_columns = maxi(1, ceili(box.size.x / CELL_M))
	_rows = maxi(1, ceili(box.size.y / CELL_M))
	_cells.resize(_columns * _rows)
	for i in _cells.size():
		_cells[i] = PackedInt32Array()
	for i in _edge_a.size():
		var edge := _edge_box(i)
		var from := _cell_xy(edge.position)
		var to := _cell_xy(edge.end)
		for row in range(from.y, to.y + 1):
			for column in range(from.x, to.x + 1):
				_cells[row * _columns + column].append(i)


## A new ball `id` at `at` moving at `velocity`.
func add_ball(id: int, at: Vector2, velocity: Vector2) -> Ball:
	var ball := Ball.new()
	ball.id = id
	ball.at = at
	ball.velocity = velocity
	balls.append(ball)
	return ball


func remove_ball(id: int) -> void:
	for i in balls.size():
		if balls[i].id == id:
			balls.remove_at(i)
			return


func find_ball(id: int) -> Ball:
	for ball: Ball in balls:
		if ball.id == id:
			return ball
	return null


## One frame of `delta` seconds in substeps of at most `spec.substep_s`.
func step(delta: float) -> void:
	if delta <= 0.0:
		return
	# A substep from SUBSTEP_RANGE whatever the spec says: a tuning slip can never stall the host.
	var substep := clampf(spec.substep_s, SUBSTEP_RANGE.x, SUBSTEP_RANGE.y)
	var count := clampi(ceili(delta / substep - 0.001), 1, MOST_SUBSTEPS)
	var h := delta / count
	for _i in count:
		_turn_flippers(h)
		for ball: Ball in balls.duplicate():
			_move(ball, h)
		if balls.size() == 2:
			_meet(balls[0], balls[1])


## Rests every flipper and drops every ball (no game).
func rest() -> void:
	balls.clear()
	events.clear()
	lost.clear()
	for flipper: Flipper in flippers:
		flipper.held = false
		flipper.angle = flipper.rest
		flipper.omega = 0.0


func _turn_flippers(h: float) -> void:
	var swing := deg_to_rad(spec.flipper_swing_deg)
	for flipper: Flipper in flippers:
		var goal := flipper.rest + flipper.up_sign * swing if flipper.held else flipper.rest
		var seconds := spec.flipper_up_s if flipper.held else spec.flipper_down_s
		var before := flipper.angle
		flipper.angle = move_toward(flipper.angle, goal, swing / maxf(seconds, 0.001) * h)
		flipper.omega = (flipper.angle - before) / h


func _move(ball: Ball, h: float) -> void:
	if ball.held_s >= 0.0:
		ball.held_s -= h
		if ball.held_s < 0.0:
			_throw(ball)
		return
	ball.velocity.y += spec.slope_mps2 * h
	ball.velocity *= maxf(0.0, 1.0 - spec.ball_damp * h)
	ball.velocity = ball.velocity.limit_length(spec.speed_cap_mps)
	ball.at += ball.velocity * h
	var touched: Dictionary[int, bool] = {}
	_hit_edges(ball, touched)
	_hit_flippers(ball)
	ball.velocity = ball.velocity.limit_length(spec.speed_cap_mps)
	ball.touching = touched
	_sense(ball, h)
	_watch(ball, h)


func _hit_edges(ball: Ball, touched: Dictionary[int, bool]) -> void:
	var cell := _cell_of(ball.at)
	if cell < 0:
		return
	var radius := spec.ball_radius_m
	for edge: int in _cells[cell]:
		if ball.at.distance_squared_to(_edge_mid[edge]) > _edge_far[edge]:
			continue
		var index := _edge_part[edge]
		var part := parts[index]
		if not part.solid:
			continue
		var a := _edge_a[edge]
		var ab := _edge_b[edge] - a
		var t := 0.0
		var length2 := ab.length_squared()
		if length2 > 0.0:
			t = clampf((ball.at - a).dot(ab) / length2, 0.0, 1.0)
		var away := ball.at - (a + ab * t)
		var reach := radius + _edge_r[edge]
		var distance2 := away.length_squared()
		if distance2 >= reach * reach or distance2 < 1e-12:
			continue
		var distance := sqrt(distance2)
		var normal := away / distance
		if part.kind == Kind.GATE and normal.dot(part.side) <= 0.0:
			continue
		ball.at += normal * (reach - distance)
		var into := ball.velocity.dot(normal)
		if into < 0.0:
			ball.velocity -= (1.0 + part.bounce) * into * normal
		if touched.has(index):
			continue
		touched[index] = true
		if not ball.touching.has(index):
			_struck(ball, index, part, normal)


func _hit_flippers(ball: Ball) -> void:
	for flipper: Flipper in flippers:
		var reach_all := flipper.length + maxf(flipper.base_r, flipper.tip_r) + spec.ball_radius_m
		if ball.at.distance_squared_to(flipper.pivot) > reach_all * reach_all:
			continue
		var tip := flipper.tip()
		var ab := tip - flipper.pivot
		var t := clampf((ball.at - flipper.pivot).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var contact := flipper.pivot + ab * t
		var away := ball.at - contact
		var reach := spec.ball_radius_m + lerpf(flipper.base_r, flipper.tip_r, t)
		var distance2 := away.length_squared()
		if distance2 >= reach * reach or distance2 < 1e-12:
			continue
		var distance := sqrt(distance2)
		var normal := away / distance
		ball.at += normal * (reach - distance)
		var arm := contact - flipper.pivot
		var surface := Vector2(-arm.y, arm.x) * flipper.omega
		var relative := ball.velocity - surface
		var into := relative.dot(normal)
		if into < 0.0:
			relative -= (1.0 + spec.flipper_bounce) * into * normal
			ball.velocity = relative + surface


# A new touch of `part`: its kick, and its event when it is a target.
func _struck(ball: Ball, index: int, part: Part, normal: Vector2) -> void:
	if part.kick > 0.0 and (part.kind == Kind.POP or part.kind == Kind.SLING):
		ball.velocity += _jittered(normal * part.kick, spec.kick_jitter, spec.kick_turn_deg)
	# A target with a face scores only from it: a ball falling on a drop's back bounces off it.
	if part.front != Vector2.ZERO and normal.dot(part.front) <= 0.0:
		return
	if part.target != &"":
		events.append(Vector2i(ball.id, index))


func _sense(ball: Ball, h: float) -> void:
	for index: int in _sensors:
		var part := parts[index]
		if (
			not ball.inside.has(index)
			and ball.at.distance_squared_to(part.centre) > part.reach * part.reach
		):
			continue
		var within := false
		if part.radius > 0.0:
			within = ball.at.distance_squared_to(part.centre) < part.radius * part.radius
		else:
			var local := part.to_local * ball.at
			within = absf(local.x) <= part.half.x and absf(local.y) <= part.half.y
		if not within:
			ball.inside.erase(index)
			ball.spent.erase(index)
			continue
		var entered := not ball.inside.has(index)
		ball.inside[index] = true
		match part.kind:
			Kind.DOCK:
				_catch(ball, index, part, h)
			Kind.ORBIT:
				if entered and ball.velocity.y < 0.0:
					_event(ball, part, index, 1)
			Kind.SPINNER:
				if entered:
					var turns := ceili(ball.velocity.length() * spec.spins_per_mps)
					_event(ball, part, index, clampi(turns, 1, spec.most_spins))
			_:
				if entered:
					_event(ball, part, index, 1)


# The dock catches a slow ball near its centre, once per visit.
func _catch(ball: Ball, index: int, part: Part, h: float) -> void:
	if ball.spent.has(index) or ball.velocity.length() > spec.dock_catch_mps:
		return
	# One ball in the cup at a time: another meets the held one (_meet) and rolls on.
	for other: Ball in balls:
		if other != ball and other.held_by == index:
			return
	if ball.at.distance_to(part.centre) > spec.dock_catch_m:
		ball.velocity += (part.centre - ball.at).normalized() * spec.dock_pull_mps2 * h
		return
	ball.at = part.centre
	ball.velocity = Vector2.ZERO
	ball.held_s = spec.dock_hold_s
	ball.held_by = index
	ball.spent[index] = true
	_event(ball, part, index, 1)


func _throw(ball: Ball) -> void:
	var part := parts[ball.held_by]
	ball.held_s = -1.0
	ball.held_by = -1
	ball.velocity = _jittered(
		part.eject * spec.dock_eject_mps, spec.kick_jitter, spec.kick_turn_deg
	)


func _event(ball: Ball, part: Part, index: int, count: int) -> void:
	if part.target == &"":
		return
	for _i in count:
		events.append(Vector2i(ball.id, index))


# A ball past the drain, outside the bounds or still too long is lost.
func _watch(ball: Ball, h: float) -> void:
	var out := not ball.at.is_finite() or ball.at.y > drain or not bounds.has_point(ball.at)
	if not out and ball.velocity.length() < spec.stuck_mps and not _any_held():
		ball.still_s += h
		out = spec.stuck_s > 0.0 and ball.still_s >= spec.stuck_s
	elif not out:
		ball.still_s = 0.0
	if out:
		balls.erase(ball)
		lost.append(ball.id)


func _any_held() -> bool:
	for flipper: Flipper in flippers:
		if flipper.held:
			return true
	return false


# Two balls apart along their line; a held one does not move.
func _meet(one: Ball, other: Ball) -> void:
	var away := other.at - one.at
	var reach := spec.ball_radius_m * 2.0
	var distance2 := away.length_squared()
	if distance2 >= reach * reach or distance2 < 1e-12:
		return
	var distance := sqrt(distance2)
	var normal := away / distance
	var share_one := 0.0 if one.held_s >= 0.0 else (1.0 if other.held_s >= 0.0 else 0.5)
	var share_other := 0.0 if other.held_s >= 0.0 else 1.0 - share_one
	one.at -= normal * (reach - distance) * share_one
	other.at += normal * (reach - distance) * share_other
	var closing := (one.velocity - other.velocity).dot(normal)
	if closing <= 0.0:
		return
	var push := (1.0 + spec.ball_bounce) * closing
	if share_one > 0.0 and share_other > 0.0:
		one.velocity -= normal * push * 0.5
		other.velocity += normal * push * 0.5
	elif share_one > 0.0:
		one.velocity -= normal * (1.0 + spec.ball_bounce) * one.velocity.dot(normal)
	elif share_other > 0.0:
		other.velocity -= normal * (1.0 + spec.ball_bounce) * other.velocity.dot(normal)


func _jittered(push: Vector2, size_jitter: float, turn_deg: float) -> Vector2:
	var size := 1.0 + rng.randf_range(-size_jitter, size_jitter)
	return push.rotated(deg_to_rad(rng.randf_range(-turn_deg, turn_deg))) * size


func _edge_box(edge: int) -> Rect2:
	var a := _edge_a[edge]
	var b := _edge_b[edge]
	var box := Rect2(a.min(b), (b - a).abs())
	return box.grow(_edge_r[edge] + spec.ball_radius_m + 0.01)


func _cell_xy(at: Vector2) -> Vector2i:
	var x := clampi(floori((at.x - _grid_at.x) / CELL_M), 0, _columns - 1)
	var y := clampi(floori((at.y - _grid_at.y) / CELL_M), 0, _rows - 1)
	return Vector2i(x, y)


func _cell_of(at: Vector2) -> int:
	if _cells.is_empty() or not at.is_finite():
		return -1
	var x := floori((at.x - _grid_at.x) / CELL_M)
	var y := floori((at.y - _grid_at.y) / CELL_M)
	if x < 0 or y < 0 or x >= _columns or y >= _rows:
		return -1
	return y * _columns + x
