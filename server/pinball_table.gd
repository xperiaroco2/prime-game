class_name PinballTable
extends RefCounted
## The lobby pinball's table on the host (#1399, #1753; ARCHITECTURE §7.1.22): up to two balls and
## two flippers on a table that does not move, simulated by the table's own 2D physics
## (PinballPhysics, 1 ms substeps), reporting into core/ through the table interface
## (Intents.TABLE_REPORTS): BallLaunched, TargetHit, BallLost and BallMoved, each naming the game
## and (all but TargetHit) the ball.
##
## HostSession hands step() the live game once per physics frame (Pinball.game, read only: the seat,
## the serial, the balls left, the balls core/ wants on the table, the drops it has down, the held
## flippers) and puts reports() at the head of each step-4 batch, after the bodies' (§4.5). The
## table follows one game at a time: a new serial or no seated player drops the balls and rests the
## flippers. While a game runs and the table holds fewer balls than core/ wants with balls left, it
## launches one launch_delay_s later (no plunger: the engineer's provisional answer); a drop is
## solid while core/ has it up. Idle (no game) it holds nothing and costs nothing, and the scene is
## read only at the first game.
##
## The scene contract (levels/pinball/pinball_table.tscn, a grey table the engineer may move):
## - a StaticBody3D's CollisionShape3D boxes and cylinders (their Y ignored: the table is flat) are
##   a part; metadata `target_id` (a PinballTarget's id) makes it score, `kind` says what it is
##   ("wall", the default without a target; "target", the default with one; "pop", "sling", "drop",
##   "lane", "orbit", "spinner", "dock", "gate"), `kick` (m/s) a pop's or a sling's push, `bounce`
##   its own, `eject_deg` the dock's throw (degrees from +X toward +Z, in the table's frame); a gate
##   is solid only for a ball on its body's -Z side (it lets a ball out of the shooter lane, never
##   back);
## - the AnimatableBody3Ds FlipperLeft and FlipperRight, each with one box: the pivot is the body's
##   origin, the flipper runs to the box's far end, the box's depth its width at the pivot and
##   `tip_radius_m` its radius at the tip; the left one's tip turns up the table for a positive turn
##   about Y, the right one's for a negative;
## - Marker3D BallStart (its -Z the launch), Marker3D Drain (a ball past its Z is lost).
## Positions are the scene's root frame, metres: BallMoved's.

const SCENE := "res://levels/pinball/pinball_table.tscn"
const SPEC := "res://levels/pinball/pinball_table_spec.tres"
const TARGET_ID := &"target_id"
const KIND := &"kind"
const KICK := &"kick"
const BOUNCE := &"bounce"
const EJECT := &"eject_deg"
const TIP_RADIUS := &"tip_radius_m"
## The most balls on the table at once (the multiball's two).
const MOST_BALLS := 2
## The scene's kind names.
const KINDS: Dictionary[String, PinballPhysics.Kind] = {
	"wall": PinballPhysics.Kind.WALL,
	"target": PinballPhysics.Kind.TARGET,
	"pop": PinballPhysics.Kind.POP,
	"sling": PinballPhysics.Kind.SLING,
	"drop": PinballPhysics.Kind.DROP,
	"lane": PinballPhysics.Kind.LANE,
	"orbit": PinballPhysics.Kind.ORBIT,
	"spinner": PinballPhysics.Kind.SPINNER,
	"dock": PinballPhysics.Kind.DOCK,
	"gate": PinballPhysics.Kind.GATE,
}
## The most TargetHits one batch keeps (a hostile flipper rhythm cannot grow the queue); a launch
## or a loss is always kept (one per ball, so they cannot grow it either).
const MOST_PENDING := 64

## The scene's problems (read at the first game), each pushed once (push_error) when found; a
## table with any is inert. HostSession reports them (table_errors).
var errors := PackedStringArray()
## The physics (null before the first game's read), for tests and tools.
var physics: PinballPhysics = null

var _scene_path: String
var _spec: PinballTableSpec
var _built := false
var _start := Transform3D.IDENTITY
## The game followed (its serial), 0 for none.
var _game := 0
var _next_ball := 0
var _wait_s := 0.0
var _pending: Array[MatchCommand] = []
## The drop parts by target id.
var _drops: Dictionary[StringName, PinballPhysics.Part] = {}
## How long each ball (by id) has rested at the launch spot: one there launch_delay_s is launched
## again (a launch that fell back down the shooter lane).
var _resting: Dictionary[int, float] = {}


## A table of the scene at `scene_path` with `given_spec` (the shipped ones by default; tests pass
## theirs). Nothing is read until the first game.
func _init(scene_path := SCENE, given_spec: PinballTableSpec = null) -> void:
	_scene_path = scene_path
	_spec = given_spec


## One physics frame of `delta` seconds against `played`, the live game (Pinball.game; null or
## no seated player: idle).
func step(played: Pinball.Machine, delta: float) -> void:
	if played == null or played.player < 0:
		if _game != 0:
			_rest()
		return
	if played.serial != _game:
		_rest()
		_game = played.serial
		if not _build() or not errors.is_empty():
			return
		# Seeded per game: the kicks' spread repeats for a replayed game, never across games.
		physics.rng.seed = hash([_game, "pinball"])
	if not errors.is_empty():
		return
	physics.flippers[0].held = played.left
	physics.flippers[1].held = played.right
	for id: StringName in _drops:
		_drops[id].solid = not Pinball.drop_down(played, id)
	physics.step(delta)
	_relaunch(delta)
	for event: Vector2i in physics.events:
		var part := physics.parts[event.y]
		var hit := {"game": _game, "target": String(part.target), "ball": event.x}
		_report(Intents.TARGET_HIT, hit)
	physics.events.clear()
	for id: int in physics.lost:
		_report(Intents.BALL_LOST, {"game": _game, "ball": id})
	physics.lost.clear()
	if physics.balls.size() < mini(played.wanted, MOST_BALLS) and played.balls_left > 0:
		_wait_s += delta
		if _wait_s >= _spec.launch_delay_s:
			_launch()
	else:
		_wait_s = 0.0


## The reports since the last call, oldest first, then each ball's place while it is on the table;
## each a command server/ originates (peer 0, as HostBodies.reports).
func reports() -> Array[MatchCommand]:
	var found := _pending
	_pending = []
	if physics != null:
		for ball: PinballPhysics.Ball in physics.balls:
			var args := {"game": _game, "ball": ball.id, "position": _place(ball.at)}
			found.append(MatchCommand.new(Intents.BALL_MOVED, 0, 0, args))
	return found


## Stops following a game: the balls dropped, the flippers at rest, the reports not taken yet
## dropped (HostSession's end).
func clear() -> void:
	_rest()
	_pending.clear()


## Whether the table follows a game.
func is_active() -> bool:
	return _game != 0 and _built and errors.is_empty()


## Whether a ball is on the table, and the first ball's place and velocity in the table's frame.
func has_ball() -> bool:
	return physics != null and not physics.balls.is_empty()


func ball_position() -> Vector3:
	return _place(physics.balls[0].at)


func ball_velocity() -> Vector3:
	var moving := physics.balls[0].velocity
	return Vector3(moving.x, 0.0, moving.y)


## Puts the first ball (a new one when none is on) at `position` moving at `velocity` (tests: a ball
## where a test needs it); the table must have read its scene (a game was followed).
func place_ball(position: Vector3, velocity: Vector3) -> void:
	if physics.balls.is_empty():
		_next_ball += 1
		physics.add_ball(_next_ball, Vector2.ZERO, Vector2.ZERO)
	var ball := physics.balls[0]
	ball.at = Vector2(position.x, position.z)
	ball.velocity = Vector2(velocity.x, velocity.z)
	ball.still_s = 0.0


## The flipper's turn up from its rest, radians (0: left, 1: right).
func flipper_angle(index: int) -> float:
	return physics.flippers[index].turned()


## The target ids the scene holds.
func target_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	if physics == null:
		return ids
	for part: PinballPhysics.Part in physics.parts:
		if part.target != &"" and not ids.has(part.target):
			ids.append(part.target)
	return ids


## The spec in use.
func spec() -> PinballTableSpec:
	return _spec


## Whether the scene was read (at the first game), well or not: errors says whether it can run.
func was_read() -> bool:
	return _built


## What does not fit between the scene's targets and `points`, the game's (Pinball.Machine.points:
## the mode's UsePinball targets): a scene target the game lacks (its first hit would be a table
## bug, Pinball.report's ctx.error) and a game target the scene lacks (it can never be hit), each a
## line, by id. Empty before a good read (was_read(), no errors).
func target_problems(points: Dictionary[StringName, int]) -> PackedStringArray:
	var found := PackedStringArray()
	if not _built or not errors.is_empty():
		return found
	var ids := target_ids()
	ids.sort_custom(_by_name)
	for id: StringName in ids:
		if not points.has(id):
			found.append(
				"the pinball table %s has a target %s the game's targets lack" % [_scene_path, id]
			)
	var wanted: Array[StringName] = []
	wanted.assign(points.keys())
	wanted.sort_custom(_by_name)
	for id: StringName in wanted:
		if not ids.has(id):
			found.append("the pinball table %s has no target %s of the game's" % [_scene_path, id])
	return found


static func _by_name(a: StringName, b: StringName) -> bool:
	return String(a) < String(b)


## A problem of the scene: kept in errors and pushed once, when it is found.
func _fail(problem: String) -> void:
	errors.append(problem)
	push_error(problem)


## Reads the scene once (the first game): false when it cannot be read (errors says why).
func _build() -> bool:
	if _built:
		return true
	_built = true
	if _spec == null:
		_spec = load(SPEC) as PinballTableSpec
	if _spec == null:
		_fail("the pinball table's spec %s cannot be loaded" % SPEC)
		return false
	var packed := load(_scene_path) as PackedScene
	var root: Node = packed.instantiate() if packed != null else null
	if root == null:
		_fail("the pinball table %s cannot be instanced" % _scene_path)
		return false
	physics = PinballPhysics.new(_spec)
	var flippers: Dictionary[String, PinballPhysics.Flipper] = {}
	var markers: Dictionary[String, Transform3D] = {}
	var box := Rect2()
	box = _read(root, root, flippers, markers, box)
	root.free()
	for needed: String in ["FlipperLeft", "FlipperRight"]:
		if not flippers.has(needed):
			_fail("the pinball table %s has no %s" % [_scene_path, needed])
	for needed: String in ["BallStart", "Drain"]:
		if not markers.has(needed):
			_fail("the pinball table %s has no Marker3D %s" % [_scene_path, needed])
	if not errors.is_empty():
		return false
	physics.add_flipper(flippers["FlipperLeft"])
	physics.add_flipper(flippers["FlipperRight"])
	_start = markers["BallStart"]
	physics.drain = markers["Drain"].origin.z
	physics.bounds = box.grow(_spec.bounds_margin_m)
	physics.finish()
	return true


func _read(
	node: Node,
	root: Node,
	flippers: Dictionary[String, PinballPhysics.Flipper],
	markers: Dictionary[String, Transform3D],
	box: Rect2
) -> Rect2:
	if node is AnimatableBody3D and String(node.name) in ["FlipperLeft", "FlipperRight"]:
		var flipper := _flipper(node as Node3D, root)
		if flipper != null:
			flippers[String(node.name)] = flipper
	elif node is StaticBody3D:
		box = _part(node as StaticBody3D, root, box)
	elif node is Marker3D:
		markers[String(node.name)] = LevelWorld.transform_in_scene(node as Node3D, root)
	for child: Node in node.get_children():
		box = _read(child, root, flippers, markers, box)
	return box


# The part of `body`'s shapes, added to the physics; the bounds grown by its solid shapes.
func _part(body: StaticBody3D, root: Node, box: Rect2) -> Rect2:
	var part := PinballPhysics.Part.new()
	part.target = StringName(str(body.get_meta(TARGET_ID, "")))
	var kind_name := str(body.get_meta(KIND, "target" if part.target != &"" else "wall"))
	if not KINDS.has(kind_name):
		_fail(
			"the pinball table %s: %s has an unknown kind %s" % [_scene_path, body.name, kind_name]
		)
		return box
	part.kind = KINDS[kind_name]
	part.kick = _number(body, KICK, _spec.kick_mps)
	part.bounce = _number(body, BOUNCE, _spec.wall_bounce)
	var at := LevelWorld.transform_in_scene(body, root)
	var eject := deg_to_rad(_number(body, EJECT, 90.0))
	part.eject = Vector2(cos(eject), sin(eject))
	var side := at.basis.z
	part.side = -Vector2(side.x, side.z).normalized()
	if part.kind == PinballPhysics.Kind.DROP or part.kind == PinballPhysics.Kind.TARGET:
		part.front = -part.side
	var index := physics.add_part(part)
	if part.kind == PinballPhysics.Kind.DROP and part.target != &"":
		_drops[part.target] = part
	for child: Node in body.get_children():
		var collision := child as CollisionShape3D
		if collision == null or collision.disabled or collision.shape == null:
			continue
		var frame := _flat(at * collision.transform)
		var cube := collision.shape as BoxShape3D
		var tube := collision.shape as CylinderShape3D
		var reach := Rect2()
		if cube != null:
			var half := Vector2(cube.size.x, cube.size.z) * 0.5
			physics.add_box(index, frame, half)
			reach = Rect2(frame.origin, Vector2.ZERO).grow(half.length())
		elif tube != null:
			physics.add_circle(index, frame.origin, tube.radius)
			reach = Rect2(frame.origin, Vector2.ZERO).grow(tube.radius)
		else:
			_fail(
				(
					"the pinball table %s: %s has a shape that is not a box or a cylinder"
					% [_scene_path, body.name]
				)
			)
			continue
		if part.kind not in PinballPhysics.SENSORS:
			box = reach if box.size == Vector2.ZERO else box.merge(reach)
	return box


func _flipper(body: Node3D, root: Node) -> PinballPhysics.Flipper:
	var shape: CollisionShape3D = null
	for child: Node in body.get_children():
		if child is CollisionShape3D and (child as CollisionShape3D).shape is BoxShape3D:
			shape = child
	if shape == null:
		_fail("the pinball table %s: %s has no box" % [_scene_path, body.name])
		return null
	var cube := shape.shape as BoxShape3D
	var at := LevelWorld.transform_in_scene(body, root)
	var pivot := Vector2(at.origin.x, at.origin.z)
	var centre := _flat(at * shape.transform).origin
	var along := (centre - pivot).normalized()
	var flipper := PinballPhysics.Flipper.new()
	flipper.pivot = pivot
	flipper.rest = along.angle()
	flipper.length = pivot.distance_to(centre) + cube.size.x * 0.5
	flipper.base_r = cube.size.z * 0.5
	flipper.tip_r = _number(body, TIP_RADIUS, flipper.base_r)
	flipper.up_sign = -1.0 if body.name == &"FlipperLeft" else 1.0
	return flipper


# `at` flattened to the table's plane: Transform2D(x axis, y axis, origin) from (x, z).
static func _flat(at: Transform3D) -> Transform2D:
	return Transform2D(
		Vector2(at.basis.x.x, at.basis.x.z),
		Vector2(at.basis.z.x, at.basis.z.z),
		Vector2(at.origin.x, at.origin.z)
	)


static func _number(node: Node, key: StringName, default: float) -> float:
	var given: Variant = node.get_meta(key, default)
	if given is float:
		return given as float
	if given is int:
		return float(given as int)
	return default


func _place(at: Vector2) -> Vector3:
	return Vector3(at.x, _start.origin.y, at.y)


func _launch() -> void:
	_wait_s = 0.0
	# Ids wrap within the snapshot's u16 (Pinball.MOST_BALL_ID), never to one on the table.
	_next_ball = _next_ball % Pinball.MOST_BALL_ID + 1
	while physics.find_ball(_next_ball) != null:
		_next_ball = _next_ball % Pinball.MOST_BALL_ID + 1
	var at := Vector2(_start.origin.x, _start.origin.z)
	physics.add_ball(_next_ball, at, _launch_velocity())
	_report(Intents.BALL_LAUNCHED, {"game": _game, "ball": _next_ball})


# A ball resting at the launch spot launch_delay_s is launched again (no plunger to pull).
func _relaunch(delta: float) -> void:
	var start := Vector2(_start.origin.x, _start.origin.z)
	var resting: Dictionary[int, float] = {}
	for ball: PinballPhysics.Ball in physics.balls:
		if ball.at.distance_to(start) > _spec.ball_radius_m * 2.0 or ball.velocity.length() > 0.1:
			continue
		resting[ball.id] = _resting.get(ball.id, 0.0) + delta
		if resting[ball.id] >= _spec.launch_delay_s:
			resting.erase(ball.id)
			ball.velocity = _launch_velocity()
	_resting = resting


func _launch_velocity() -> Vector2:
	var up := -_start.basis.z.normalized()
	var speed := _spec.launch_mps * (1.0 + physics.rng.randf_range(-1.0, 1.0) * _spec.launch_jitter)
	return Vector2(up.x, up.z) * speed


# Past MOST_PENDING only a TargetHit is dropped: a lost launch or loss would leave core/ and the
# table disagreeing on the balls for the rest of the game.
func _report(kind: StringName, args: Dictionary) -> void:
	if _pending.size() < MOST_PENDING or kind != Intents.TARGET_HIT:
		_pending.append(MatchCommand.new(kind, 0, 0, args))


# No game followed: no ball, the flippers at rest.
func _rest() -> void:
	_game = 0
	_wait_s = 0.0
	_next_ball = 0
	_resting.clear()
	if physics != null:
		physics.rest()
		for part: PinballPhysics.Part in _drops.values():
			part.solid = true
