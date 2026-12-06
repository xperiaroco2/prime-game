extends GdUnitTestSuite
## CharacterRig's wrist layer (#1788) on the in-memory fixture character: the Hand socket's bone
## turned by the profile's grip_wrist while the hand holds an item that turns it (the knife), the
## clips' wrist otherwise and without the profile's turn.

const Fixture := preload("res://tests/integration/client/player/character_fixture.gd")
const STEP := 1.0 / 60.0
## The fixture profile's wrist turn about X, in radians.
const WRIST_TURN := 0.4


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
	rig.set_grip(true, false, true)
	for clip: StringName in [AvatarClips.IDLE, AvatarClips.CROUCH_FWD, AvatarClips.SPRINT_FWD]:
		rig.apply(Fixture.plan(clip))
		_run(rig, 0.5)
		assert_float(rig.wrist_weight()).is_equal(1.0)
		assert_float(_angle(rig, &"Wrist.R")).override_failure_message(clip).is_equal_approx(
			WRIST_TURN, 0.01
		)
		assert_float(_angle(rig, &"Finger.R")).is_equal_approx(Fixture.GRIP_FINGER, 0.01)
		assert_float(_angle(rig, &"UpperArm.R")).is_equal_approx(0.0, 0.01)
	rig.set_grip(false, false, true)
	_run(rig, CharacterRig.GRIP_FADE_S * 0.5)
	assert_float(rig.wrist_weight()).is_between(0.2, 0.8)
	_run(rig, CharacterRig.GRIP_FADE_S)
	assert_float(rig.wrist_weight()).is_equal(0.0)
	assert_float(_angle(rig, &"Wrist.R")).is_equal_approx(0.0, 0.01)
	# At once (a picture's puppet): the weight and the pose now.
	rig.set_grip(true, true, true)
	assert_float(rig.wrist_weight()).is_equal(1.0)
	assert_float(_angle(rig, &"Wrist.R")).is_equal_approx(WRIST_TURN, 0.01)


## A profile that turns no wrist (grip_wrist IDENTITY) builds no wrist layer: the wrist plays its
## clips whatever the hand holds.
func test_no_wrist_layer_without_the_profile_s_wrist_turn() -> void:
	var rig := _grip_rig()
	assert_bool(rig.has_grip()).is_true()
	assert_bool(rig.has_wrist()).is_false()
	assert_bool(rig.player.has_animation(CharacterRig.WRIST)).is_false()
	rig.set_grip(true, false, true)
	_run(rig, 0.5)
	assert_float(rig.wrist_weight()).is_equal(0.0)
	assert_float(_angle(rig, &"Wrist.R")).is_equal_approx(0.0, 0.01)


## A rig of the fixture whose profile (slice_m1's names) takes its grip from Jog_Fwd and turns the
## wrist by `wrist`.
func _grip_rig(wrist := Quaternion.IDENTITY) -> CharacterRig:
	var profile := CharacterProfile.slice_m1()
	profile.grip_clip = AvatarClips.JOG_FWD
	profile.grip_wrist = wrist
	var character := CharacterSet.from_scene(Fixture.scene(), Fixture.ragdoll(), profile)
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


func _angle(rig: CharacterRig, bone: StringName) -> float:
	var turn := rig.skeleton.get_bone_pose_rotation(rig.skeleton.find_bone(bone))
	return turn.get_angle() * signf(turn.get_axis().x)
