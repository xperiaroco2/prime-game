class_name AvatarViews
extends Node3D
## The `Avatars` node under World (ARCHITECTURE §4.7): one RemotePlayerBody per other player of the
## own ClientModel's newest snapshot, placed each physics frame at SnapshotBuffer's interpolated
## pose (E23) at priority -80, after the session (-90) and before the local player (0), so the
## player's push search sees this frame's capsules (static bodies placed with
## force_update_transform(), RemotePlayerBody). A body is on the living layer only while the model's
## life fold says its player is living, and wears the invulnerable shell while the newest snapshot's
## avatar has the flag, and is painted its player's body colour as the model's roster has it
## (BodyColours, #551). It is crouched while its pose says so (the snapshot's flag at or before the
## drawn tick; RemotePlayerBody.set_crouched, the crouch ADR's KE7), before it is placed, so the
## push search sees the crouched capsule in the same frame. Every knocked-down player, the own one
## included (its snapshot carries its own avatar while it is knocked down, KE5), is drawn as a
## RagdollView held to its interpolated point (KE7, §4.7.9): started standing from the first pose
## with the host's velocity of a downed snapshot (none before one), a sibling of the bodies (a body
## turns with its player's look every frame), in SightHider's group by the host's point; the own
## player gets no RemotePlayerBody, and another's hides its capsule and turns its collision off
## while the ragdoll is its body. Every body is in SightHider's group: the downed camera hides those
## out of the body's eye's sight. A placement (PlayersPlaced) snaps the players it names; a new map
## (LoadMatch) and a phase on another level (End -> Lobby) forget the poses: drawn behind the
## interpolation delay, the round's would stand a player at its round spot in the lobby and push
## whoever was placed there (#241). A snapshot sent before such a change but arriving after it is
## kept by neither the buffer nor the model: both floor at the host tick estimated at the change
## (host_tick(), which the model reads, #251). A body whose player the model drops (a new map, the
## lobby, a leave, a death) leaves the tree at once and is freed after: a queued node stays in the
## physics space until the end of the physics frame (4.7.2), and the local player's push search runs
## later in that frame (#242). A ragdoll goes the same way once its player is no longer knocked down
## (a revive stands the avatar up at once, KD7 (a)), except at a death with a body: it is parked for
## BodyViews (-70) to take in the same physics frame (release_ragdoll()), which keeps it where it
## lies, unmarked (#1739); one not taken by the next frame goes.
##
## With a `character` (#522, §4.7.53) every body wears the animated rig: each physics frame it plays
## AvatarClips' plan of what is drawn (the drawn move since the last frame, a placement's jump
## counting as none, the pose's yaw and crouch bit, and a two-handed hand item from the model's
## events), never a claimed velocity. Picking up (ItemPickedUp) and putting down (ItemPlaced, the
## cause put_down only) play their one-shots on the holder's body once the interpolation delay has
## passed since the event arrived, when the drawn body does it; ItemPlaced names no holder and the
## model has cleared it by then, so the holder is the one the last physics frame drew holding it.

const PHYSICS_PRIORITY := -80
## How see-through the dead are to each other in the hall (#1489; a placeholder, "not a decision").
const SEE_THROUGH := 0.5
const BODY := preload("res://client/player/remote_player_body.tscn")
## The floor under a drawn body (#1772, floor_gap_in()): FLOOR_PROBES rays on a ring at this share
## of the capsule's radius besides the centre's (the stairs' sweep of #1772's review: every tread
## from 0.2 m, any angle, a walk to a sprint, leaves at most a riser and 0.01 m under the feet;
## avatar_views_jump_test climbs two flights with the real controller), and the base mode's capsule
## for a client without rules.
const FLOOR_PROBES := 8
const FLOOR_PROBE_SHARE := 0.875
const FLOOR_RADIUS_M := 0.4
const FLOOR_ABOVE_M := 0.9

## Setting it hands it host_tick(), the floor of its snapshots at a cleared match (#251); the model
## it replaces gives it back.
var model: ClientModel:
	set(value):
		if model != null and model.host_tick_now == host_tick:
			model.host_tick_now = Callable()
		model = value
		if model != null:
			model.host_tick_now = host_tick

## The poses; the game makes one per session and feeds it every snapshot.
var buffer: SnapshotBuffer
## The client's own copy of the mode's PlayerRules: the bodies' capsules.
var rules: PlayerRules
## The clock in microseconds, the session's: Time.get_ticks_usec() unless a test sets one.
var clock := Callable()
## The character the bodies wear, or null: the greybox capsules. The game sets it
## (CharacterSet.load_default()); tests leave it null unless they test the character.
var character: CharacterSet
## The characters by body type (#1738, PlayerLooks: A, B), or empty: every body wears `character`.
## The game sets them; a body type with none wears `character` too.
var characters: Array[CharacterSet] = []
## The client's own copy of the mode: which item kinds take both hands (the carry layer).
var mode: GameMode

var _bodies: Dictionary[int, RemotePlayerBody] = {}
var _ragdolls: Dictionary[int, RagdollView] = {}
## Ragdolls of players who died in the last step, out of _ragdolls, kept for BodyViews.
var _parked: Dictionary[int, RagdollView] = {}
## The host tick the bodies were last drawn at; -1 before.
var _drawn_at := -1.0
## The highest host_tick() given so far: it never runs backwards; -1 before.
var _given_tick := -1
## The level of the model's phase when last seen (each physics frame and each PhaseChanged): a
## PhaseChanged to another level forgets the poses; -1 before the first look.
var _level := -1
## Peer -> its body's drawn position last physics frame (the drawn move picks the clip).
var _drawn_pos: Dictionary[int, Vector3] = {}
## Each drawn peer's drunk walk strength, eased toward the snapshot's as the own feel eases (#1730).
var _drunk: Dictionary[int, float] = {}
## Each drawn peer's last AvatarClips plan (#1334): its move family's hysteresis, and WorldSounds
## times the footsteps by it (plan_of).
var _plans: Dictionary[int, AvatarClips.Plan] = {}
## Each drawn peer's jump phase (AvatarClips.Plan.jump) and the seconds it has played (#1772).
var _jumps: Dictionary[int, Array] = {}
## Item -> the peer the last physics frame drew holding it in the hand.
var _held: Dictionary[int, int] = {}
## One-shots waiting for the interpolation delay: [peer, clip, due in clock microseconds].
var _shots: Array[Array] = []


func _init() -> void:
	process_physics_priority = PHYSICS_PRIORITY


## How many bodies are shown.
func count() -> int:
	return _bodies.size()


## The body of `peer`, or null.
func body_of(peer: int) -> RemotePlayerBody:
	return _bodies.get(peer)


## The ragdoll of knocked-down `peer` (the own player too), or null.
func ragdoll_of(peer: int) -> RagdollView:
	return _ragdolls.get(peer)


## How many ragdolls are shown.
func ragdoll_count() -> int:
	return _ragdolls.size()


## Where knocked-down `peer`'s body is as this client draws it: its ragdoll's held point, the
## interpolated point of the host's body (never the ragdoll's pose, KE7); `fallback` without one
## (living, or before the first snapshot that carries it).
func point_of(peer: int, fallback: Vector3) -> Vector3:
	var ragdoll: RagdollView = _ragdolls.get(peer)
	return ragdoll.held_point() if ragdoll != null else fallback


## Hands over the ragdoll of `peer`, who died in this physics frame, out of this node: BodyViews
## keeps it as the body (KD7 (a)). Null when there is none.
func release_ragdoll(peer: int) -> RagdollView:
	var ragdoll: RagdollView = _parked.get(peer)
	if ragdoll == null:
		return null
	_parked.erase(peer)
	remove_child(ragdoll)
	return ragdoll


## The host tick the bodies were drawn at in this physics frame; -1 before the first snapshot.
func drawn_at() -> float:
	return _drawn_at


## The estimated host tick now (the countdowns and the clock read it), or the newest snapshot's
## before any arrived; -1 before both. It never runs backwards, though the estimate drops a little
## when the least delayed arrival leaves SnapshotBuffer's window: a countdown would show more time.
func host_tick() -> int:
	if buffer == null or not buffer.has_estimate():
		return model.snapshot_tick if model != null else -1
	_given_tick = maxi(_given_tick, floori(buffer.estimated_tick(now_usec())))
	return _given_tick


## The interpolation delay in use, in milliseconds (the debug overlay).
func delay_ms() -> float:
	return buffer.delay_ticks() * 1000.0 / Ticks.RATE if buffer != null else 0.0


func now_usec() -> int:
	return clock.call() as int if clock.is_valid() else Time.get_ticks_usec()


## Removes every body and ragdoll (the session ended, or a level was swapped).
func clear() -> void:
	for body: RemotePlayerBody in _bodies.values():
		_drop(body)
	_bodies.clear()
	for ragdoll: RagdollView in _ragdolls.values() + _parked.values():
		_drop(ragdoll)
	_ragdolls.clear()
	_parked.clear()
	_drawn_pos.clear()
	_plans.clear()
	_jumps.clear()
	_held.clear()
	_shots.clear()
	_drawn_at = -1.0
	_given_tick = -1
	_level = -1


## The character `peer`'s body type wears (#1738), or `character` (null: the capsule).
func character_for(peer: int) -> CharacterSet:
	return LookDress.character_for(ProfileLook.of(model, peer), characters, character)


## The session's events that move the others without a snapshot telling it (connected by the
## game to ClientSession.event_received).
func on_event(event_name: StringName, fields: Dictionary) -> void:
	if buffer == null:
		return
	match event_name:
		&"LoadMatch":
			buffer.clear(host_tick())
		&"PhaseChanged":
			var level := _level_now()
			if _level >= 0 and level != _level:
				buffer.clear(host_tick())
			_level = level
		&"PlayersPlaced":
			var tick := maxi(0, host_tick())
			var spots: Dictionary = fields["spots"]
			for key: Variant in spots:
				buffer.snap(key as int, tick)
		&"ItemPickedUp":
			_queue_shot(fields["peer"] as int, fields["item"] as int, AvatarClips.Shot.PICKUP)
		&"ItemPlaced":
			var item: int = fields["item"]
			if fields.get("cause", &"") == Items.PUT_DOWN and _held.has(item):
				_queue_shot(_held[item], item, AvatarClips.Shot.PUTDOWN)
		&"HitLanded":
			# A hit in a phase with public hits (#1731): the victim flinches on every screen.
			_queue_clip(fields["peer"] as int, AvatarClips.FLINCH)


func _physics_process(delta: float) -> void:
	if model == null or buffer == null:
		return
	_level = _level_now()
	for peer: int in _bodies.keys():
		if not model.avatars.has(peer):
			_drop(_bodies[peer])
			_bodies.erase(peer)
			_drawn_pos.erase(peer)
			_drunk.erase(peer)
			_plans.erase(peer)
			_jumps.erase(peer)
	_put_away_ragdolls()
	_drawn_at = buffer.render_tick(now_usec())
	for key: Variant in model.avatars:
		var peer: int = key
		var pose := buffer.pose_of(peer, _drawn_at)
		if pose == null:
			continue
		# A limp player (§7.1.21) lies as a rag-doll too, though it is living.
		var downed := model.body_life_of(peer) == ClientModel.Life.DOWNED
		if downed:
			_hold_ragdoll(peer, pose)
		if peer == model.own_peer:
			continue  # the own avatar (KE5) is drawn as its ragdoll only, never as a stranger
		var body: RemotePlayerBody = _bodies.get(peer)
		if body != null:
			_set_see_through(body, SEE_THROUGH if model.waits_in_hall() else 0.0)
		# A body drawn for the first time takes its head's height at once (the crouch ADR, KE7).
		var ease_s := delta if body != null else INF
		if body == null:
			body = BODY.instantiate() as RemotePlayerBody
			body.name = "Peer%d" % peer
			body.rules = rules
			body.peer = peer
			_bodies[peer] = body
			body.add_to_group(SightHider.GROUP)
			add_child(body)
			PhotoLayers.assign(body, PhotoLayers.LIVE_AVATAR)
		body.set_living(model.is_alive(peer))
		body.set_downed(downed)
		body.set_invulnerable(model.is_invulnerable(peer))
		# Its body type's character, colour and detail slots, live (#1738: a change at the mirror).
		if LookDress.dress(body, model, peer, characters, character):
			PhotoLayers.assign(body, PhotoLayers.LIVE_AVATAR)
		# Before set_pose places it: the push search of this frame reads the crouched capsule.
		body.set_crouched(pose.crouched, ease_s)
		body.set_sneaking(pose.sneaking)
		var placed := _is_placement(peer, pose, delta)
		if placed:
			body.snap_look()
			# A placed body lands nowhere: its jump, if any, ends with the snap (#1772).
			_jumps.erase(peer)
		var move := Vector3.ZERO if placed else _drawn_move(peer, pose, delta)
		body.set_pose(pose, move, delta)
		_animate(body, pose, move, delta)
	_fire_shots()
	_held.clear()
	for key: Variant in model.avatars:
		var item := model.hand_item(key as int)
		if item >= 0:
			_held[item] = key as int


## `peer`'s last drawn AvatarClips plan (#1334), or null before its body was drawn (or for the
## own player, never drawn here).
func plan_of(peer: int) -> AvatarClips.Plan:
	return _plans.get(peer)


## The dead see the dead see-through (#1489): a placeholder until a better ghost.
func _set_see_through(body: RemotePlayerBody, amount: float) -> void:
	# Every frame while it holds: a character (set_character) can be built after the body.
	if amount > 0.0 or not is_equal_approx(body.get_meta(&"see_through", 0.0) as float, amount):
		body.set_meta(&"see_through", amount)
		_apply_see_through(body, amount)


static func _apply_see_through(node: Node, amount: float) -> void:
	var mesh := node as GeometryInstance3D
	if mesh != null:
		mesh.transparency = amount
	for child: Node in node.get_children():
		_apply_see_through(child, amount)


## Whether `pose` jumped from `peer`'s last drawn place faster than anyone moves, across or (a
## teleport straight up or down, #1772's review) vertically: a placement (a respawn, a snap), no
## move.
func _is_placement(peer: int, pose: SnapshotBuffer.Pose, delta: float) -> bool:
	if not _drawn_pos.has(peer) or delta <= 0.0:
		return false
	var moved := pose.position - _drawn_pos[peer]
	var most := SnapshotBuffer.SNAP_SPEED_MPS * delta
	return Vector2(moved.x, moved.z).length() > most or absf(moved.y) > most


## `peer`'s drawn move to `pose`, `delta` seconds after its last drawn place, in metres a second:
## zero for its first pose or no time (the caller passes zero for a placement).
func _drawn_move(peer: int, pose: SnapshotBuffer.Pose, delta: float) -> Vector3:
	if not _drawn_pos.has(peer) or delta <= 0.0:
		return Vector3.ZERO
	return (pose.position - _drawn_pos[peer]) / delta


## Plans AvatarClips' clips of what is drawn at `pose` moving at `move` (the drawn move), against
## the body's yaw (it lags the aim, #1334), and plays them on `body`'s character (if any).
func _animate(
	body: RemotePlayerBody, pose: SnapshotBuffer.Pose, move: Vector3, delta: float
) -> void:
	var state := AvatarClips.State.new()
	state.downed = body.is_downed()
	state.yaw = body.body_yaw
	state.crouched = pose.crouched
	state.posed = pose.posed
	state.carrying = _two_handed(model.hand_item(body.peer))
	# The public drunk value (the newest snapshot's, a delay ahead of the drawn pose: accepted), as
	# strong as the drunk player's own feel and eased in as it is (#1730).
	var shown: Dictionary = model.avatars.get(body.peer, {})
	var tuning := body.tuning
	var target := DrunkFeel.strength(
		shown.get("drunk", 0) as int, DrunkFeel.full_at(rules), tuning.drunk_curve
	)
	var was: float = _drunk.get(body.peer, target)
	_drunk[body.peer] = DrunkFeel.eased(was, target, delta, tuning.drunk_ease_seconds)
	state.drunk = _drunk[body.peer]
	var last: AvatarClips.Plan = _plans.get(body.peer)
	state.was_back = last != null and last.back
	state.was_walk = last != null and last.slot == AvatarClips.WALK
	state.drawn_move = move
	_drawn_pos[body.peer] = pose.position
	# The jump (#1772): the drawn feet over the floor, the last phase and how long it played.
	var jump: Array = _jumps.get(body.peer, [AvatarClips.NO_JUMP, 0.0])
	state.jump = jump[0] as StringName
	state.jump_s = jump[1] as float
	var rig := body.character()
	# The rays only where a phase can follow (#1772's review: they cost).
	var jumps := rig != null and body.extra_clips().has(AvatarClips.JUMP_START)
	if jumps and not (state.downed or state.posed or state.crouched):
		state.floor_gap_m = floor_gap(pose.position)
	if rig != null:
		state.start_s = rig.jump_length(AvatarClips.JUMP_START)
		state.land_s = rig.jump_length(AvatarClips.JUMP_LAND)
	var plan := AvatarClips.plan_by(state, rules, body.extra_clips())
	_plans[body.peer] = plan
	body.apply_plan(plan)
	# A phase's clock runs only while the rig shows it: a slot request waits for a running fade
	# (#1771), and Jump_Start's and Jump_Land's lengths are the clip's, not the plan's.
	var showing := rig != null and rig.base_slot() == plan.jump
	var played := state.jump_s + (delta if showing else 0.0)
	# A crouch in the air (the controller allows one) plays the crouch's clips and keeps the
	# phase, so standing up again goes on with it and the landing still plays.
	if not state.crouched:
		_jumps[body.peer] = [plan.jump, played if plan.jump == state.jump else 0.0]


## How high feet at `feet` are over the floor under the body, metres (#1772); see floor_gap_in(),
## with the client's capsule (none: the base mode's); 0 outside the tree.
func floor_gap(feet: Vector3) -> float:
	if not is_inside_tree():
		return 0.0
	var radius := rules.capsule_radius_m if rules != null else FLOOR_RADIUS_M
	var above := rules.capsule_height_m * 0.5 if rules != null else FLOOR_ABOVE_M
	return floor_gap_in(get_world_3d().direct_space_state, feet, radius, above)


## How high feet at `feet` are over the highest floor under a capsule of `radius` there, metres:
## rays down on the world and movers layers (the car's lift is a floor), from `above` the feet
## (inside the capsule, so never from within a stair), to AvatarClips.FALL_GAP_M and a margin
## below them; INF with no floor in reach. The centre's ray, and FLOOR_PROBES more on a ring at
## FLOOR_PROBE_SHARE of the radius once the centre is over LAND_GAP_M (under it every threshold
## reads the same): a capsule stepped up a stair rests on its edge with the centre over a lower
## tread, while a probe stands over the tread it stepped onto.
static func floor_gap_in(
	space: PhysicsDirectSpaceState3D, feet: Vector3, radius: float, above: float
) -> float:
	var least := _floor_drop(space, feet, above)
	if least <= AvatarClips.LAND_GAP_M:
		return least
	for i: int in FLOOR_PROBES:
		var way := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / FLOOR_PROBES)
		least = minf(least, _floor_drop(space, feet + way * radius * FLOOR_PROBE_SHARE, above))
	return least


## How far below `feet` the first floor under them is (negative above them), from `above` them.
static func _floor_drop(space: PhysicsDirectSpaceState3D, feet: Vector3, above: float) -> float:
	var query := PhysicsRayQueryParameters3D.create(
		feet + Vector3.UP * above,
		feet + Vector3.DOWN * (AvatarClips.FALL_GAP_M + FootstepSurface.ABOVE_M),
		PhysicsLayers.WORLD | PhysicsLayers.MOVERS
	)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return INF
	return feet.y - (hit["position"] as Vector3).y


## Queues `peer`'s one-shot `shot` for `item` (two-handed or not) to play after the interpolation
## delay: the drawn body reaches the event's tick then. None for the own player or without a
## character.
func _queue_shot(peer: int, item: int, shot: AvatarClips.Shot) -> void:
	if model != null:
		_queue_clip(peer, AvatarClips.one_shot(shot, _two_handed(item)))


## Queues `peer`'s one-shot `clip` as _queue_shot does: after the interpolation delay, never for the
## own player or without a character; a clip the character lacks plays nothing (CharacterRig).
func _queue_clip(peer: int, clip: StringName) -> void:
	if character == null or model == null or peer == model.own_peer:
		return
	_shots.append([peer, clip, now_usec() + int(delay_ms() * 1000.0)])


## Plays the one-shots whose time came, on bodies still drawn standing; drops them otherwise.
func _fire_shots() -> void:
	var now := now_usec()
	var waiting: Array[Array] = []
	for shot: Array in _shots:
		if (shot[2] as int) > now:
			waiting.append(shot)
			continue
		var body: RemotePlayerBody = _bodies.get(shot[0] as int)
		if body != null and not body.is_downed():
			body.play_one_shot(shot[1] as StringName)
	_shots = waiting


## Whether `item` (an id the model knows) is of a kind that takes both hands (the package).
func _two_handed(item: int) -> bool:
	var known: ClientModel.Item = model.items.get(item)
	if known == null or mode == null:
		return false
	var kind := mode.find_item_kind(known.kind)
	return kind != null and kind.is_two_handed()


## Starts `peer`'s ragdoll at `pose` the first time, then holds it to the pose's point. Only a
## snapshot that shows the player knocked down (or limp) gives it a velocity, the host body's
## (KE14): the reliable KnockedDown can overtake the knockdown tick's snapshot, and the newest one
## before it carries the living player's claimed velocity, which never moves a body on another
## screen.
func _hold_ragdoll(peer: int, pose: SnapshotBuffer.Pose) -> void:
	var colour := BodyColours.of(model.colour_of(peer))
	var shown: Dictionary = model.avatars[peer]
	var shown_downed: bool = shown.get("downed", false) or shown.get("limp", false)
	var velocity := pose.velocity if shown_downed else Vector3.ZERO
	var ragdoll: RagdollView = _ragdolls.get(peer)
	if ragdoll == null:
		ragdoll = RagdollView.new()
		ragdoll.setup(rules, peer, colour, character_for(peer))
		var member := ProfileLook.of(model, peer)
		var lips := LookDress.slot_colour(member.lips)
		ragdoll.set_details(lips, LookDress.slot_colour(member.detail))
		# Turned as the living character was drawn (its body lags the aim), not by the aim.
		var body: RemotePlayerBody = _bodies.get(peer)
		ragdoll.start(
			pose.position, body.drawn_yaw(pose.yaw) if body != null else pose.yaw, velocity
		)
		ragdoll.add_to_group(SightHider.GROUP)
		_ragdolls[peer] = ragdoll
		add_child(ragdoll)
		PhotoLayers.assign(ragdoll, PhotoLayers.LIVE_AVATAR)
		return
	ragdoll.hold(pose.position, velocity)
	ragdoll.set_colour(colour)


## Drops the ragdolls nobody took since the last step, and those of players no longer knocked
## down (or limp), but parks the ragdoll of a player who died with a body for BodyViews.
func _put_away_ragdolls() -> void:
	for ragdoll: RagdollView in _parked.values():
		_drop(ragdoll)
	_parked.clear()
	for peer: int in _ragdolls.keys():
		if model.avatars.has(peer) and model.body_life_of(peer) == ClientModel.Life.DOWNED:
			continue
		var ragdoll: RagdollView = _ragdolls[peer]
		_ragdolls.erase(peer)
		if model.bodies.has(peer):
			_parked[peer] = ragdoll
		else:
			_drop(ragdoll)


## Takes `node` (a body or a ragdoll) out of the tree, and so out of the physics space, now, then
## frees it. Only queued, a body would stay on the living layer for at least the rest of the
## physics frame, and the local player's push search (priority 0, after this node's -80) would
## push the player out of someone who is gone, or off the spot a Correction of the same frame put
## it on (#242).
func _drop(node: Node3D) -> void:
	remove_child(node)
	node.queue_free()


## The level the model's current phase plays on; NONE without one.
func _level_now() -> int:
	var spec := model.phase_spec() if model != null else null
	return spec.level if spec != null else PhaseSpec.Level.NONE
