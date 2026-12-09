class_name PinballCloseUp
extends Node3D
## The seated player's close-up of the pinball table (#1400; ARCHITECTURE §4.7.63): while the host
## says the own player holds the machine's seat (ClientPinball.player, PinballState), the own
## screen eases from the eye to a fixed view over the table (the level's close-up marker) and
## stays there; when the seat ends it eases back to the live eye. Only the seated player's own
## window: everyone else's keeps its camera and sees the machine from where they stand.
##
## - While seated the player's movement keys and look are held (PlayerController.held, as the
##   photo viewfinder holds them) and its first-person hand is hidden; the interaction ray stays on
##   the machine, so E there still gives the seat up (the lobby HUD hides all but the mic over the
##   close-up: LobbyHud.set_close_up). The held flag is let go when the ease out starts
##   (the player may walk at once), and only if the close-up set it.
## - It never touches the controller's head, pitch or yaw: a separate camera, so the view after a
##   respawn or a new match (§4.7.13) is the controller's own.
## - Snap, no ease, back to the eye: on snap() (LoadMatch, a level swapped, the session gone), when
##   the own life is no longer living (a knockdown: LifeView's downed camera takes over) or the
##   marker or the player is gone. The eye is made current again only if the lens still was, so it
##   never steals the view from the downed or the spectate camera.
## - LifeView asks live_camera() (through ItemWorld.live_camera) and keeps the lens current while
##   it is up; the Esc menu opens over it and changes nothing here (PinballKeys lets the flippers
##   go).
##
## The marker's pose is the engineer's (approved on the M8 review, #1095 c7021998428, answer 8); the
## field of view and the ease time are provisional, not a decision.
##
## A subtle shake (#1760, the engineer's yes on #1741): shake() moves the lens a few millimetres,
## fading out over a short time, on a pop's hit and the big events (PinballViews decides which,
## PinballFeel's numbers). Only this lens: a bystander's camera never shakes.

## The lens's vertical field of view, degrees, and near plane (provisional).
const FOV_DEG := 50.0
const NEAR_M := 0.05
## The ease from the eye to the close-up and back, seconds (provisional).
const EASE_S := 0.6

var model: ClientModel
var player: PlayerController
## The level's close-up marker (PinballViews: group `pinball_closeup`), or null.
var marker: Node3D
## The lens: current while the close-up is up.
var camera := Camera3D.new()

## 0 at the eye, 1 at the marker.
var _blend := 0.0
var _up := false
var _held_by_us := false
## The shake: its size in metres at first, how long it fades, and how long it has run.
var _shake_m := 0.0
var _shake_s := 0.0
var _shaken_s := 0.0
## The shake's own jitter (a look, never a game outcome: no seed to share).
var _jitter := RandomNumberGenerator.new()


func _init() -> void:
	name = "PinballCloseUp"
	camera.name = "Lens"
	camera.fov = FOV_DEG
	camera.near = NEAR_M
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.cull_mask = PhotoLayers.LIVE_VIEW
	add_child(camera)


func _process(delta: float) -> void:
	step(delta)


## Whether the close-up is up (easing in, seated or easing out).
func active() -> bool:
	return _up


## How far the view is from the eye (0) toward the close-up (1), eased.
func blend() -> float:
	return _blend


## The lens while the close-up is up, else null (LifeView's view_camera through ItemWorld).
func live_camera() -> Camera3D:
	return camera if _up else null


## Whether the own player holds the seat and the close-up can show: living, here, with a marker.
func seated() -> bool:
	if model == null or model.own_peer <= 0 or model.pinball.player != model.own_peer:
		return false
	return _can_show() and model.body_life_of(model.own_peer) == ClientModel.Life.ALIVE


## One frame of `delta` seconds: eases toward the close-up while seated, back to the eye after.
func step(delta: float) -> void:
	if seated():
		if not _up:
			_up = true
			_blend = 0.0
			player.hand_view().visible = false
			camera.make_current()
		if not player.held:
			player.held = true
			_held_by_us = true
		_blend = minf(1.0, _blend + delta / EASE_S)
	elif _up:
		if (
			model == null
			or not _can_show()
			or model.body_life_of(model.own_peer) != ClientModel.Life.ALIVE
		):
			snap()
			return
		_let_go()
		_blend = maxf(0.0, _blend - delta / EASE_S)
		if _blend <= 0.0:
			snap()
			return
	else:
		return
	camera.global_transform = pose_between(
		player.get_camera().global_transform, marker.global_transform, _blend
	)
	camera.global_position += _shake_offset(delta)


## Shakes the lens `meters` at first, fading out over `seconds`, while the close-up is up; a
## smaller shake while a bigger one runs changes nothing.
func shake(meters: float, seconds: float) -> void:
	if not _up or not seated() or seconds <= 0.0:
		return
	if shake_now() > meters:
		return
	_shake_m = meters
	_shake_s = seconds
	_shaken_s = 0.0


## The shake's size now, metres (0: none).
func shake_now() -> float:
	if _shake_s <= 0.0 or _shaken_s >= _shake_s:
		return 0.0
	return _shake_m * (1.0 - _shaken_s / _shake_s)


# This frame's shake: a random offset of the shake's size now, its time run on by `delta`.
func _shake_offset(delta: float) -> Vector3:
	var size := shake_now()
	_shaken_s += delta
	if size <= 0.0:
		return Vector3.ZERO
	var way := Vector3(
		_jitter.randf_range(-1.0, 1.0),
		_jitter.randf_range(-1.0, 1.0),
		_jitter.randf_range(-1.0, 1.0)
	)
	return way.normalized() * size if way.length() > 0.0 else Vector3.ZERO


## Back to the eye at once (no ease): the lens let go, the eye current if the lens was, the hand
## shown, the keys free.
func snap() -> void:
	if not _up:
		return
	_up = false
	_blend = 0.0
	_shake_s = 0.0
	var was_current := camera.is_inside_tree() and camera.current
	if was_current:
		camera.clear_current(false)
	_let_go()
	if _player_here():
		player.hand_view().visible = true
		if was_current:
			player.get_camera().make_current()


## Forgets the session (it ended).
func clear() -> void:
	snap()
	model = null
	player = null
	marker = null


## The camera pose `weight` (0 to 1, smoothstepped) of the way from `eye` to `close_up`.
static func pose_between(eye: Transform3D, close_up: Transform3D, weight: float) -> Transform3D:
	var t := smoothstep(0.0, 1.0, clampf(weight, 0.0, 1.0))
	return eye.interpolate_with(close_up, t).orthonormalized()


func _let_go() -> void:
	if _held_by_us and _player_here():
		player.held = false
	_held_by_us = false


func _can_show() -> bool:
	return (
		is_inside_tree()
		and _player_here()
		and is_instance_valid(marker)
		and marker.is_inside_tree()
	)


func _player_here() -> bool:
	return is_instance_valid(player) and player.is_inside_tree()
