extends GdUnitTestSuite
## CharacterRig on the shipped character's art (the base alien, #1693; the sockets of its profile,
## measured by the art lane on art#398): where each socket lands on the character, against the art's
## own bones, not against the profile's numbers (a wrong sign or a swapped axis in a point fails
## here); its size against the game's eye; its look in a player's colour. In the rig's frame the
## character faces -Z, its right hand is +X. A checkout without the Git LFS content (CI) imports a
## stand-in with no skeleton: no set, and each test says skip and checks only that the GLB is a
## pointer.

const Check := preload("res://tools/assets/asset_check.gd")
const STEP := 1.0 / 60.0
## How far a socket may sit from the art's landmark it is measured against, in metres: the alien's
## hand sits a few cm from its middle knuckle (in its curled fingers), so 6 cm, not slice_m1's 4
## (#1693).
const NEAR := 0.06
## How far the Grip socket may sit from the middle of the closed middle finger (its proximal joint
## to its distal one), in metres: inside the fist (#1788).
const IN_FIST := 0.035
const Fixture := preload("res://tests/integration/client/player/character_fixture.gd")
## The move clips a held item is checked in (#1788).
const MOVE_CLIPS: Array[StringName] = [
	AvatarClips.IDLE,
	AvatarClips.WALK,
	AvatarClips.JOG_FWD,
	AvatarClips.SPRINT_FWD,
	AvatarClips.CROUCH_IDLE,
	AvatarClips.CROUCH_FWD,
]
## How far down the held knife's blade points at least in any move clip, in degrees (#1788).
const BLADE_DOWN_DEG := 5.0
## How far out (+X, the rig's right) the back of the knife's fist faces at least (#1788: never the
## palm out, the fist seen from below): the dot of its outward normal with +X.
const KNUCKLES_OUT := 0.5
## How far the held mug may tilt off upright in any move clip, in degrees (#1788).
const MUG_TILT_DEG := 10.0


## Idle, the Hand socket is in the right hand's fingers: by the middle finger's base, below the
## wrist.
func test_idle_the_hand_socket_is_in_the_right_fingers() -> void:
	var rig := await _rig()
	if rig == null:
		return
	var hand := _socket_in_rig(rig, &"Hand").origin
	var knuckle := _bone_in_rig(rig, &"RightMiddleProximal").origin
	var wrist := _bone_in_rig(rig, &"RightHand").origin
	assert_float(hand.distance_to(knuckle)).override_failure_message("Hand").is_less(NEAR)
	assert_float(hand.y).is_less(wrist.y)
	assert_float(hand.x).is_greater(0.0)


## #1788: holding an item in its fist in the idle, the right hand closes into the grip clip's fist
## (its fingers as in Jog_Fwd's first frame) and the Grip socket is inside it, within IN_FIST of
## the closed middle finger's middle, on the hand's bone.
func test_idle_holding_the_right_hand_closes_round_the_grip_socket() -> void:
	var rig := await _rig()
	if rig == null:
		return
	assert_bool(rig.has_grip()).is_true()
	rig.set_grip(true)
	_run(rig, CharacterRig.GRIP_FADE_S + 0.1)
	await get_tree().process_frame
	var skeleton := rig.skeleton
	var jog := rig.player.get_animation(AvatarClips.JOG_FWD)
	var prefix := String(rig.model.get_path_to(skeleton)) + ":"
	for bone: String in ["RightMiddleProximal", "RightIndexIntermediate", "RightThumbDistal"]:
		var track := jog.find_track(NodePath(prefix + bone), Animation.TYPE_ROTATION_3D)
		assert_int(track).override_failure_message(bone).is_not_equal(-1)
		var want := jog.rotation_track_interpolate(track, 0.0)
		var have := skeleton.get_bone_pose_rotation(skeleton.find_bone(bone))
		assert_float(have.angle_to(want)).override_failure_message(bone).is_less(0.02)
	var attach := rig.socket(&"Grip").get_parent() as BoneAttachment3D
	assert_str(attach.bone_name).is_equal("RightHand")
	var hand := _socket_in_rig(rig, &"Grip").origin
	var base := _bone_in_rig(rig, &"RightMiddleProximal").origin
	var tip := _bone_in_rig(rig, &"RightMiddleDistal").origin
	assert_float(hand.distance_to((base + tip) * 0.5)).is_less(IN_FIST)


## #1788: holding the knife in the idle, the wrist turns (the profile's grip_wrist) so the blade
## (its hold's -Z on the Grip socket) points ahead (-Z), out from the body (+X) and at most 40
## degrees up; with the clips' wrist (a mug's) the fist's hollow, along which the blade lies, turns
## toward the body (-X).
func test_idle_holding_the_knife_the_wrist_points_the_blade_ahead_and_out() -> void:
	var rig := await _rig()
	if rig == null:
		return
	assert_bool(rig.has_wrist()).is_true()
	var knife := ItemView.make(1, &"knife", Color.WHITE)
	var hold := knife.hand_hold()
	knife.free()
	rig.set_grip(true, true)
	var hollow := (_socket_in_rig(rig, &"Grip").basis * hold.basis * Vector3.FORWARD).normalized()
	assert_float(hollow.x).is_less(0.0)
	rig.set_grip(true, true, CharacterRig.Wrist.BLADE)
	assert_float(rig.wrist_weight()).is_equal(1.0)
	var blade := (_socket_in_rig(rig, &"Grip").basis * hold.basis * Vector3.FORWARD).normalized()
	assert_float(blade.z).is_less(-0.7)
	assert_float(blade.x).is_greater(0.1)
	assert_float(rad_to_deg(asin(blade.y))).is_less(40.0)


## #1788: holding the knife, in every sampled frame of every move clip the wrist's aim keeps the
## blade (its hold's -Z on the Grip socket) ahead (-Z) and BLADE_DOWN_DEG or more down (the elbow
## straightened where the wrist cannot reach), the back of the fist out; holding a mug,
## it keeps the glass's up (the Grip socket's) within MUG_TILT_DEG of upright.
func test_the_aim_keeps_the_blade_ahead_and_the_mug_upright_in_every_move_clip() -> void:
	var rig := await _rig()
	if rig == null:
		return
	assert_object(rig.aim()).is_not_null()
	var knife := ItemView.make(1, &"knife", Color.WHITE)
	var hold := knife.hand_hold()
	knife.free()
	for clip: StringName in MOVE_CLIPS:
		rig.apply(Fixture.plan(clip))
		rig.set_grip(true, false, CharacterRig.Wrist.BLADE)
		_run(rig, 0.5)
		for i: int in 8:
			_run(rig, 0.15)
			await rig.skeleton.skeleton_updated
			var blade := _socket_in_rig(rig, &"Grip").basis * hold.basis * Vector3.FORWARD
			blade = blade.normalized()
			var at := "%s %d" % [clip, i]
			assert_float(blade.z).override_failure_message(at).is_less(-0.85)
			var down := -rad_to_deg(asin(blade.y))
			assert_float(down).override_failure_message(at).is_greater(BLADE_DOWN_DEG)
			assert_float(_back_of_fist(rig).x).override_failure_message(at).is_greater(KNUCKLES_OUT)
		rig.set_grip(true, false, CharacterRig.Wrist.UPRIGHT)
		_run(rig, 0.5)
		for i: int in 8:
			_run(rig, 0.15)
			await rig.skeleton.skeleton_updated
			var up := _socket_in_rig(rig, &"Grip").basis.y.normalized()
			var tilt := rad_to_deg(up.angle_to(Vector3.UP))
			assert_float(tilt).override_failure_message("%s %d" % [clip, i]).is_less(MUG_TILT_DEG)


## Idle, the Belt socket is on the outside of the left hip (beyond the hip joint), at its height.
func test_idle_the_belt_socket_is_on_the_outside_of_the_left_hip() -> void:
	var rig := await _rig()
	if rig == null:
		return
	var belt := _socket_in_rig(rig, &"Belt").origin
	var hip := _bone_in_rig(rig, &"LeftUpperLeg").origin
	assert_float(hip.x).is_less(0.0)
	assert_float(belt.x).override_failure_message("Belt left of the left hip").is_less(hip.x - 0.05)
	assert_float(absf(belt.y - hip.y)).override_failure_message("Belt at the hip").is_less(0.1)


## The Carry socket (fitted on the idle clip: the alien has no carry clip) is in front of the chest,
## below it, between the hands.
func test_the_carry_socket_is_in_front_of_the_chest_between_the_hands() -> void:
	var rig := await _rig()
	if rig == null:
		return
	var carry := _socket_in_rig(rig, &"Carry").origin
	var chest := _bone_in_rig(rig, &"Chest").origin
	var left := _bone_in_rig(rig, &"LeftHand").origin
	var right := _bone_in_rig(rig, &"RightHand").origin
	assert_float(carry.z).override_failure_message("Carry in front").is_less(chest.z - 0.15)
	assert_float(carry.x).is_between(minf(left.x, right.x), maxf(left.x, right.x))
	assert_float(carry.y).is_less(chest.y)


## Drawn at the profile's scale, the alien stands about as tall as the game's capsule (its top 1.82
## m) with its head where the game's eye is (PlayerRules: the eye 1.6 m, the capsule 1.8 m).
func test_the_alien_stands_at_the_game_s_size() -> void:
	var rig := await _rig()
	if rig == null:
		return
	var top := 0.0
	for node: Node in rig.model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		top = maxf(top, mesh.get_aabb().end.y)
	assert_float(top).is_between(1.75, 1.86)
	assert_float(_bone_in_rig(rig, &"Head").origin.y).is_between(1.3, 1.6)


## The look's skin takes a player's colour (CharacterRig.set_tint through the look); white keeps the
## look's own.
func test_the_look_takes_the_player_s_colour() -> void:
	var rig := await _rig()
	if rig == null:
		return
	var skins: Array[ShaderMaterial] = []
	for node: Node in rig.model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		for i: int in mesh.get_surface_override_material_count():
			var material := mesh.get_active_material(i) as ShaderMaterial
			if material != null:
				skins.append(material)
	assert_array(skins).is_not_empty()
	var colour := Color("e98a8c")
	rig.set_tint(colour)
	for material: ShaderMaterial in skins:
		assert_that(material.get_shader_parameter(&"skin_color")).is_equal(colour)


## A rig of the art, idle, its tree stepped by hand and its skeleton updated a frame later; null
## (after the skip check) without the art.
func _rig() -> CharacterRig:
	var character := CharacterSet.load_default()
	if character == null:
		var glb := CharacterSet.default_profile().glb
		print("skip: %s has no Git LFS content here: the character on the art is unchecked" % glb)
		assert_bool(Check.is_lfs_pointer(glb)).is_true()
		return null
	var rig := CharacterRig.make(character)
	add_child(rig)
	auto_free(rig)
	rig.tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	rig.set_physics_process(false)
	_run(rig, 0.2)
	await get_tree().process_frame
	await get_tree().process_frame
	return rig


func _run(rig: CharacterRig, seconds: float) -> void:
	var left := seconds
	while left > 0.0:
		rig.step(STEP)
		rig.tree.advance(STEP)
		left -= STEP


## `bone`'s pose now in the rig's frame.
func _bone_in_rig(rig: CharacterRig, bone: StringName) -> Transform3D:
	var to_rig := Transform3D.IDENTITY
	var at: Node = rig.skeleton
	while at != rig:
		to_rig = (at as Node3D).transform * to_rig
		at = at.get_parent()
	return to_rig * rig.skeleton.get_bone_global_pose(rig.skeleton.find_bone(bone))


## The socket `socket_name` now in the rig's frame, from its bone's pose.
func _socket_in_rig(rig: CharacterRig, socket_name: StringName) -> Transform3D:
	var socket := rig.socket(socket_name)
	var attach := socket.get_parent() as BoneAttachment3D
	return _bone_in_rig(rig, StringName(attach.bone_name)) * socket.transform


## The back of the right fist, in the rig's frame: away from the palm (the middle finger's curl,
## its proximal to its distal joint), square to the hand's long axis.
func _back_of_fist(rig: CharacterRig) -> Vector3:
	var skeleton := rig.skeleton
	var to_rig := rig.global_transform.affine_inverse() * skeleton.global_transform
	var hand := to_rig * skeleton.get_bone_global_pose(skeleton.find_bone(&"RightHand"))
	var knuckle := (
		to_rig * skeleton.get_bone_global_pose(skeleton.find_bone(&"RightMiddleProximal"))
	)
	var tip := to_rig * skeleton.get_bone_global_pose(skeleton.find_bone(&"RightMiddleDistal"))
	var long := hand.basis.y.normalized()
	var curl := tip.origin - knuckle.origin
	return -(curl - long * curl.dot(long)).normalized()
