class_name CharacterProfile
extends RefCounted
## What the game needs to know of one art character beyond its scene (#1693): its files, the bones
## it hangs things on (a map, so a character with other bone names needs only a profile of its own),
## the clips' ground speeds at rate 1 and the scale it is drawn at. CharacterSet carries one;
## CharacterRig, RagdollView and the clips' rates read it. alien() is the shipped character (M8's
## base alien, the chameleon of art#398, the engineer's pick of 2026-11-23, confirmed on
## 2026-11-24); slice_m1() the one before it, kept for its files and the tests' fixture, whose bones
## carry its names.

## The alien's size in the game: its eyes at 1.702 m and its top at 1.938 m as built, to the game's
## 1.6 m eye (PlayerRules), its top then 1.82 m, about the 1.8 m capsule (the art's swap note).
const ALIEN_SCALE := 0.94

## The character's GLB, its ragdoll data and its look (the art's look JSON; empty: the GLB's own
## materials, tinted by their albedo).
var glb: String
var ragdoll: String
var look: String
## The bone the carry layer starts at: it and every bone below it play the carry clip.
var carry_root: StringName
## The sockets: name -> [bone, the point in the bone's own frame in metres as drawn, fitted
## carrying]; see CharacterRig.
var sockets: Dictionary
## Each move clip's ground speed at rate 1 in m/s, where it differs from AvatarClips' (the art
## package's measured rows); a clip left out moves at AvatarClips' speed.
var clip_mps: Dictionary[StringName, float] = {}
## Where Jump_Start's feet leave the floor, seconds into the clip (#1772): the rig plays it from
## there, as a client sees a jump only once the body has left the floor. 0 plays it whole:
## slice_m1's is unmeasured (it is kept for its files and the tests' fixture, no player wears it).
var jump_takeoff_s := 0.0
## The hand's grip (#1788): while the hand holds an item in its fist (ItemView.grips: on the Grip
## socket, or the Hand socket where the profile has no Grip), the bones below the Hand socket's
## bone (the fingers) take their pose in clip `grip_clip` at `grip_at_s` seconds, over whatever
## clip plays, so a relaxed idle hand closes round the item. Empty: no grip layer (the fingers
## play their clips).
var grip_clip: StringName = &""
var grip_at_s := 0.0
## The wrist's turn for a blade held in the fist (#1788, ItemView.wrist: the knife's
## CharacterRig.Wrist.BLADE): while it is held, the Hand socket's bone takes its rotation in
## `grip_clip` at `grip_at_s` times this turn (in the bone's own frame), over whatever clip plays,
## so the blade points ahead and off the body. IDENTITY: no wrist layer (no blade aim either).
var grip_wrist := Quaternion.IDENTITY
## The held blade's line in the fist, in the Grip socket's frame (#1788; the knife lies along it,
## ItemView.FIST_HOLLOW): with the wrist layer, CharacterRig's WristAim turns the hand every frame
## so it points CharacterRig.AIM_AHEAD. ZERO: no aim (the wrist layer's fixed turn alone).
var grip_aim := Vector3.ZERO
## The factor the GLB is imported at (its `.import` nodes/root_scale, applied to the meshes, the
## skeleton and the clips) and the ragdoll data is scaled by: the art's sizes to the game's eye.
var scale := 1.0


## The bones the rig names: the carry layer's root and the sockets' bones.
func needed_bones() -> Array[StringName]:
	var out: Array[StringName] = [carry_root]
	for socket: StringName in sockets:
		var bone := (sockets[socket] as Array)[0] as StringName
		if not out.has(bone):
			out.append(bone)
	return out


## `clip`'s ground speed at rate 1: its own, else `assumed` (AvatarClips' for that clip).
func mps_of(clip: StringName, assumed: float) -> float:
	return clip_mps.get(clip, assumed)


## The ground speed at rate 1 of the move a plan draws (AvatarClips.Plan's base, slot and blend): in
## a move family (Locomotion.FRONT, BACK) between the two family points nearest the blend's heading,
## by how near each is, so the rate never jumps where the plan's base clip changes (the alien's
## forward jog and strafe differ by half); else `base`'s own; 0 for a clip that does not move.
func move_mps(base: StringName, slot: StringName, blend: Vector2) -> float:
	var assumed := AvatarClips.assumed_mps(base)
	if assumed <= 0.0:
		return 0.0
	if slot != Locomotion.FRONT and slot != Locomotion.BACK:
		return mps_of(base, assumed)
	var heading := rad_to_deg(atan2(-blend.x, blend.y))
	var near: Array[Dictionary] = []
	for point: Dictionary in Locomotion.points_of(slot):
		var off := absf(wrapf(heading - (point["heading_deg"] as float), -180.0, 180.0))
		near.append({"off": off, "mps": mps_of(point["clip"] as StringName, AvatarClips.JOG_MPS)})
	near.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["off"] < b["off"])
	if near.size() < 2 or (near[0]["off"] as float) < 0.001:
		return near[0]["mps"] as float
	var first := near[0]["off"] as float
	var t := first / (first + (near[1]["off"] as float))
	return lerpf(near[0]["mps"] as float, near[1]["mps"] as float, t)


## How much faster than AvatarClips' rate the plan's clips play on this character: the speed
## AvatarClips assumes for `base` over move_mps, so each step covers the ground the move does
## (#1693). CharacterRig plays the tree at it and the footsteps time the contacts by it.
func rate_factor(base: StringName, slot: StringName, blend: Vector2) -> float:
	var assumed := AvatarClips.assumed_mps(base)
	if assumed <= 0.0:
		return 1.0
	return assumed / maxf(move_mps(base, slot, blend), 0.01)


## The shipped character: the base alien (art#398's HANDOFF and swap note; its package at version 9,
## the look of art#452, #1817, on version 8's GLB, the four-digit hand of art#434, #1788). Its
## sockets: the Hand in the curled fingers (version 8's middle finger's curl centre: a held item the
## hand does not close round), the Grip in the hollow of the grip's fist (#1788: the knife and the
## mug close the fingers into the runs' fist; measured on that fist, between the middle finger's
## proximal and distal joints and the palm, as the curl centre sits outside the closed fingers), the
## Belt on the hip, the Carry in front of the chest (fitted on the idle clip: no carry clip); the
## art measured the others on the GLB at its own size, so each point is scaled to the drawn one.
static func alien() -> CharacterProfile:
	var out := CharacterProfile.new()
	out.glb = "res://assets/characters/alien_chameleon/alien_chameleon.glb"
	out.ragdoll = "res://assets/characters/alien_chameleon/alien_chameleon.ragdoll.json"
	out.look = "res://assets/characters/alien_chameleon/look/alien_chameleon_look.json"
	out.scale = ALIEN_SCALE
	# Jump_Start's key 4 of 24 a second: the hips reach standing height, the feet leave the floor
	# (art#422's measure of the package's keys; keys 0-3 are the push from the crouch).
	out.jump_takeoff_s = 4.0 / 24.0
	# The runs' fist (version 8, art#431: the thumb folded down across the index's middle phalanx),
	# the same through the run's cycle: the hand that holds an item.
	out.grip_clip = AvatarClips.JOG_FWD
	# The fist's hollow, along which the knife lies, runs up and toward the body in the art's wrist.
	# Turned by these Euler angles (Godot's YXZ order, about RightHand's own X, Y along the hand and
	# Z across the knuckles; searched on a 10-degree grid), the hand bends 28 degrees back and 34
	# toward the little finger and twists 36 (its long axis's swing and the twist about it), and
	# the blade points ahead, out and 27 degrees up at the idle, 2.6 cm off the thigh in Crouch_Fwd
	# and 5.9 cm or more off the body in every other move clip (measured once on version 8, #1788).
	out.grip_wrist = Quaternion.from_euler(
		Vector3(deg_to_rad(-10.0), deg_to_rad(40.0), deg_to_rad(-40.0))
	)
	# The fist's hollow, little finger to index (measured on the fist, as ItemView.FIST_HOLLOW).
	out.grip_aim = Vector3(-0.34, 0.41, -0.85)
	out.carry_root = &"Chest"
	out.sockets = {
		&"Hand": [&"RightHand", Vector3(-0.0213, 0.1443, 0.0022) * ALIEN_SCALE, false],
		&"Grip": [&"RightHand", Vector3(-0.05, 0.08, 0.002) * ALIEN_SCALE, false],
		&"Belt": [&"Hips", Vector3(0.1810, 0.0455, -0.0533) * ALIEN_SCALE, false],
		&"Carry": [&"UpperChest", Vector3(0.0147, -0.3519, 0.4038) * ALIEN_SCALE, true],
	}
	# The package's measured speeds (package.json's clip_rows) at the GLB's own size: the import's
	# 0.94 shortens every stride with it.
	var measured: Dictionary[StringName, float] = {
		&"Jog_Fwd": 4.74,
		&"Jog_Fwd_Left": 3.8,
		&"Jog_Fwd_Right": 3.88,
		&"Strafe_Left": 3.17,
		&"Strafe_Right": 3.26,
		&"Jog_Bwd": 2.0,
		&"Jog_Bwd_Left": 2.0,
		&"Jog_Bwd_Right": 2.0,
		&"Crouch_Fwd": 2.07,
		&"Crouch_Run": 2.89,
		&"Walk": 0.9,
		&"Sprint_Fwd": 7.0,
	}
	for clip: StringName in measured:
		out.clip_mps[clip] = measured[clip] * ALIEN_SCALE
	return out


## The slice character before the alien (#522): the Ultimate Modular rig's names; its sockets as
## measured on it (#1050).
static func slice_m1() -> CharacterProfile:
	var out := CharacterProfile.new()
	out.glb = "res://assets/characters/slice_m1/slice_m1.glb"
	out.ragdoll = "res://assets/characters/slice_m1/slice_m1.ragdoll.json"
	out.carry_root = &"Torso"
	out.sockets = {
		&"Hand": [&"Wrist.R", Vector3(0.0, 0.125, 0.0), false],
		&"Belt": [&"Hips", Vector3(0.19, 0.065, -0.06), false],
		&"Carry": [&"Chest", Vector3(0.015, -0.265, 0.525), true],
	}
	return out
