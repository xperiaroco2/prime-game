extends GdUnitTestSuite
## CharacterRig's wrist layer (#1788) on the in-memory fixture character: the Hand socket's bone
## turned by the profile's grip_wrist while the hand holds an item that turns it (the knife), the
## clips' wrist otherwise and without the profile's turn.

const Fixture := preload("res://tests/integration/client/player/character_fixture.gd")
const STEP := 1.0 / 60.0
## The fixture profile's wrist turn about X, in radians.
const WRIST_TURN := 0.4
## Jog_Fwd's (the grip clip's) key on Wrist.R in the keyed test: about another axis than the turn,
## so the turn's order (in the bone's own frame) shows.
const JOG_WRIST := Quaternion(Vector3.BACK, 0.3)
## The fixture profile's grip_aim, where it has one: the fist's hollow, a little down its front.
const HOLLOW := Vector3(0.0, -0.2, -1.0)


## Holding an item that turns the wrist (the knife), the Hand socket's bone (Wrist.R, which
## no fixture clip keys: its rest) takes the grip clip's rotation turned by the profile's
## grip_wrist over any clip, the fingers closed with it; holding one that does not (a mug), or
## nothing, the wrist plays its clips. The rest of the arm plays the clip either way.
func test_the_wrist_turns_only_for_an_item_that_turns_it() -> void:
	var rig := _grip_rig(Quaternion(Vector3.RIGHT, WRIST_TURN))
	assert_bool(rig.has_wrist()).is_true()
	rig.set_grip(true)
	_run(rig, 0.5)
	assert_float(rig.grip_weight()).is_equal(1.0)
	assert_float(rig.wrist_weight()).is_equal(0.0)
	assert_float(_angle(rig, &"Wrist.R")).is_equal_approx(0.0, 0.01)
	rig.set_grip(true, false, CharacterRig.Wrist.BLADE)
	for clip: StringName in [AvatarClips.IDLE, AvatarClips.CROUCH_FWD, AvatarClips.SPRINT_FWD]:
		rig.apply(Fixture.plan(clip))
		_run(rig, 0.5)
		assert_float(rig.wrist_weight()).is_equal(1.0)
		assert_float(_angle(rig, &"Wrist.R")).override_failure_message(clip).is_equal_approx(
			WRIST_TURN, 0.01
		)
		assert_float(_angle(rig, &"Finger.R")).is_equal_approx(Fixture.GRIP_FINGER, 0.01)
		assert_float(_angle(rig, &"UpperArm.R")).is_equal_approx(0.0, 0.01)
	rig.set_grip(false, false, CharacterRig.Wrist.BLADE)
	_run(rig, CharacterRig.GRIP_FADE_S * 0.5)
	assert_float(rig.wrist_weight()).is_between(0.2, 0.8)
	_run(rig, CharacterRig.GRIP_FADE_S)
	assert_float(rig.wrist_weight()).is_equal(0.0)
	assert_float(_angle(rig, &"Wrist.R")).is_equal_approx(0.0, 0.01)
	# At once (a picture's puppet): the weight and the pose now.
	rig.set_grip(true, true, CharacterRig.Wrist.BLADE)
	assert_float(rig.wrist_weight()).is_equal(1.0)
	assert_float(_angle(rig, &"Wrist.R")).is_equal_approx(WRIST_TURN, 0.01)


## Where the grip clip keys the hand's bone, the wrist takes that key turned by grip_wrist in the
## bone's own frame (key * turn), over any clip.
func test_the_wrist_turns_the_grip_clip_s_key_in_the_bone_s_own_frame() -> void:
	var turn := Quaternion(Vector3.RIGHT, WRIST_TURN)
	var rig := _grip_rig(turn, JOG_WRIST)
	rig.set_grip(true, false, CharacterRig.Wrist.BLADE)
	var want := JOG_WRIST * turn
	# Not the parent's frame: the order shows with the key about Z and the turn about X.
	assert_bool(want.is_equal_approx(turn * JOG_WRIST)).is_false()
	for clip: StringName in [AvatarClips.IDLE, AvatarClips.CROUCH_FWD, AvatarClips.SPRINT_FWD]:
		rig.apply(Fixture.plan(clip))
		_run(rig, 0.5)
		var have := rig.skeleton.get_bone_pose_rotation(rig.skeleton.find_bone(&"Wrist.R"))
		assert_float(have.angle_to(want)).override_failure_message(clip).is_less(0.001)


## A profile that turns no wrist (grip_wrist IDENTITY) builds no wrist layer: the wrist plays its
## clips whatever the hand holds.
func test_no_wrist_layer_without_the_profile_s_wrist_turn() -> void:
	var rig := _grip_rig()
	assert_bool(rig.has_grip()).is_true()
	assert_bool(rig.has_wrist()).is_false()
	assert_bool(rig.player.has_animation(CharacterRig.WRIST)).is_false()
	rig.set_grip(true, false, CharacterRig.Wrist.BLADE)
	_run(rig, 0.5)
	assert_float(rig.wrist_weight()).is_equal(0.0)
	assert_float(_angle(rig, &"Wrist.R")).is_equal_approx(0.0, 0.01)


## Holding a blade with a Grip socket on the hand's bone and the profile's grip_aim, the rig's
## WristAim brings the fist's hollow (grip_aim on the Grip socket) onto AIM_AHEAD over the clips
## (the fixture's wrist bends less than AIM_MOST_BEND for it), on top of the wrist layer, fading in
## and out with the grip, its back heading AIM_KNUCKLES; an upright item (a mug) twists the fist
## AIM_UPRIGHT_TWIST and brings the Grip socket's up onto the rig's up, with the upright's bend and
## elbow, no heading, the wrist layer off.
func test_the_aim_points_a_blade_ahead_and_holds_a_mug_upright() -> void:
	var rig := _grip_rig(Quaternion(Vector3.RIGHT, WRIST_TURN), Quaternion.IDENTITY, HOLLOW)
	assert_object(rig.aim()).is_not_null()
	rig.set_grip(true, false, CharacterRig.Wrist.BLADE)
	assert_int(rig.aims_for()).is_equal(CharacterRig.Wrist.BLADE)
	var ahead := CharacterRig.AIM_AHEAD.normalized()
	assert_float(rig.aim().twist).is_equal(0.0)
	assert_float(rig.aim().most_bend).is_equal(CharacterRig.AIM_MOST_BEND)
	assert_float(rig.aim().most_elbow).is_equal(CharacterRig.AIM_MOST_ELBOW)
	assert_bool(rig.aim().heading.is_zero_approx()).is_false()
	for clip: StringName in [AvatarClips.IDLE, AvatarClips.CROUCH_FWD, AvatarClips.SPRINT_FWD]:
		rig.apply(Fixture.plan(clip))
		_run(rig, 0.5)
		var modified := await _modified(rig)
		assert_float(rig.aim_weight()).is_equal(1.0)
		assert_float(rig.wrist_weight()).is_equal(1.0)
		var hollow := (modified * HOLLOW).normalized()
		assert_float(hollow.angle_to(ahead)).override_failure_message(clip).is_less(0.01)
		# The back of the fist (the Grip socket's +X) heads AIM_KNUCKLES about the blade.
		var back := _square_to(modified * Vector3.RIGHT, ahead)
		var knuckles := _square_to(CharacterRig.AIM_KNUCKLES, ahead)
		assert_float(back.angle_to(knuckles)).override_failure_message(clip).is_less(0.02)
	rig.set_grip(true, false, CharacterRig.Wrist.UPRIGHT)
	assert_int(rig.aims_for()).is_equal(CharacterRig.Wrist.UPRIGHT)
	_run(rig, CharacterRig.GRIP_FADE_S + 2.0 * STEP)
	var grip := await _modified(rig)
	assert_float(rig.aim_weight()).is_equal(1.0)
	assert_float(rig.wrist_weight()).is_equal(0.0)
	assert_float((grip * Vector3.UP).angle_to(Vector3.UP)).is_less(0.01)
	assert_float(rig.aim().twist).is_equal(CharacterRig.AIM_UPRIGHT_TWIST)
	assert_float(rig.aim().most_bend).is_equal(CharacterRig.AIM_UPRIGHT_MOST_BEND)
	assert_float(rig.aim().most_elbow).is_equal(CharacterRig.AIM_UPRIGHT_MOST_ELBOW)
	assert_bool(rig.aim().heading.is_zero_approx()).is_true()
	# The twist turns the fist, and the glass along its hollow, about the up from the plain arc's.
	var twisted := _square_to(grip * HOLLOW, Vector3.UP)
	rig.aim().twist = 0.0
	_run(rig, 2.0 * STEP)
	var plain := _square_to(await _modified(rig) * HOLLOW, Vector3.UP)
	assert_float(twisted.angle_to(plain)).is_equal_approx(
		absf(CharacterRig.AIM_UPRIGHT_TWIST), 0.02
	)
	rig.set_grip(false)
	_run(rig, CharacterRig.GRIP_FADE_S * 0.5)
	assert_float(rig.aim_weight()).is_between(0.2, 0.8)
	_run(rig, CharacterRig.GRIP_FADE_S)
	assert_float(rig.aim_weight()).is_equal(0.0)
	assert_bool(rig.aim().active).is_false()


## Without the profile's grip_aim a blade gets the wrist layer alone (no aim), and without a Grip
## socket, or with one on another bone than the hand's, the rig builds no aim at all.
func test_no_aim_without_grip_aim_or_a_grip_socket_on_the_hand() -> void:
	var rig := _grip_rig(Quaternion(Vector3.RIGHT, WRIST_TURN), Quaternion.IDENTITY, Vector3.ZERO)
	assert_object(rig.aim()).is_not_null()
	rig.set_grip(true, true, CharacterRig.Wrist.BLADE)
	assert_float(rig.aim_weight()).is_equal(0.0)
	assert_float(rig.wrist_weight()).is_equal(1.0)
	var bare := _grip_rig(Quaternion(Vector3.RIGHT, WRIST_TURN))
	assert_object(bare.aim()).is_null()
	bare.set_grip(true, true, CharacterRig.Wrist.UPRIGHT)
	assert_float(bare.aim_weight()).is_equal(0.0)
	# A Grip socket on another bone than the hand's (a finger): no aim either.
	var off := _grip_rig(
		Quaternion(Vector3.RIGHT, WRIST_TURN), Quaternion.IDENTITY, HOLLOW, &"Finger.R"
	)
	assert_object(off.aim()).is_null()


## At once (a picture's puppet), the aim's weight and its pose now, without a frame.
func test_the_aim_at_once_poses_now() -> void:
	var rig := _grip_rig(Quaternion(Vector3.RIGHT, WRIST_TURN), Quaternion.IDENTITY, HOLLOW)
	rig.set_grip(true, true, CharacterRig.Wrist.BLADE)
	assert_float(rig.aim_weight()).is_equal(1.0)
	var hollow := (_grip(rig) * HOLLOW).normalized()
	assert_float(hollow.angle_to(CharacterRig.AIM_AHEAD.normalized())).is_less(0.01)


## A rig of the fixture whose profile (slice_m1's names) takes its grip from Jog_Fwd and turns the
## wrist by `wrist`; `jog_wrist`: Jog_Fwd's key on Wrist.R (none: its rest). `aim` (not null):
## a Grip socket on `grip_bone` and that grip_aim (ZERO: none).
func _grip_rig(
	wrist := Quaternion.IDENTITY,
	jog_wrist := Quaternion.IDENTITY,
	aim: Variant = null,
	grip_bone := &"Wrist.R"
) -> CharacterRig:
	var profile := CharacterProfile.slice_m1()
	profile.grip_clip = AvatarClips.JOG_FWD
	profile.grip_wrist = wrist
	if aim != null:
		profile.sockets[&"Grip"] = [grip_bone, Vector3(0.0, 0.05, 0.0), false]
		profile.grip_aim = aim as Vector3
	var scene := Fixture.scene(AvatarClips.all_clips(), Fixture.BONES, false, false, jog_wrist)
	var character := CharacterSet.from_scene(scene, Fixture.ragdoll(), profile)
	var rig := CharacterRig.make(character)
	add_child(rig)
	auto_free(rig)
	rig.tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	rig.set_physics_process(false)
	_run(rig, STEP)
	return rig


func _run(rig: CharacterRig, seconds: float) -> void:
	var left := seconds
	while left > 0.0:
		rig.step(STEP)
		rig.tree.advance(STEP)
		left -= STEP


## `along` flattened square to `about` (unit), as the aim's heading reads it.
func _square_to(along: Vector3, about: Vector3) -> Vector3:
	return along - about * along.dot(about)


func _angle(rig: CharacterRig, bone: StringName) -> float:
	var turn := rig.skeleton.get_bone_pose_rotation(rig.skeleton.find_bone(bone))
	return turn.get_angle() * signf(turn.get_axis().x)


## The Grip socket's basis now in the rig's frame, from its bone's pose.
func _grip(rig: CharacterRig) -> Basis:
	var pose := rig.skeleton.get_bone_global_pose(rig.skeleton.find_bone(&"Wrist.R")).basis
	var to_rig := rig.global_basis.inverse() * rig.skeleton.global_basis
	return to_rig * pose * rig.socket(&"Grip").transform.basis


## The Grip socket's basis in the rig's frame once the skeleton's modifiers (the aim) ran on the
## pose the clips set: read on skeleton_updated, as the sockets' attachments read it (the skeleton
## puts its clips' pose back after it).
func _modified(rig: CharacterRig) -> Basis:
	await rig.skeleton.skeleton_updated
	return _grip(rig)
