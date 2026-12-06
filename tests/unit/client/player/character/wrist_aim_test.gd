extends GdUnitTestSuite
## WristAim (#1788) on a two-bone arm: a forearm up +Y from the origin, the hand on it 0.3 m up,
## both at rest (the hand's long axis, its +Y, along the forearm's).

const BEND := PI / 3.0


## It turns the hand by the shortest arc bringing `axis` (in the hand's frame) onto `target`.
func test_it_turns_the_axis_onto_the_target() -> void:
	var aim := _aim()
	aim.axis = Vector3.FORWARD
	aim.target = (
		(Basis(Vector3.UP, 0.5) * Basis(Vector3.RIGHT, -0.3) * Vector3.FORWARD).normalized()
	)
	aim.aim_now()
	var hand := aim.get_skeleton().get_bone_global_pose(1)
	assert_vector((hand.basis * aim.axis).normalized()).is_equal_approx(
		aim.target, Vector3.ONE * 1e-4
	)
	assert_vector(hand.origin).is_equal_approx(Vector3(0.0, 0.3, 0.0), Vector3.ONE * 1e-5)


## A turn that would bend the hand further than most_bend off the forearm goes only so far.
func test_it_bends_the_wrist_no_further_than_most_bend() -> void:
	var aim := _aim()
	aim.axis = Vector3.FORWARD
	aim.target = Vector3.DOWN
	aim.aim_now()
	var hand := aim.get_skeleton().get_bone_global_pose(1)
	var bend := hand.basis.y.angle_to(Vector3.UP)
	assert_float(bend).is_between(BEND - 0.01, BEND + 0.001)
	# Toward the target as far as it goes: the axis moved off ahead, down.
	assert_float((hand.basis * aim.axis).normalized().y).is_less(-0.8)


## Where the clips bend the wrist further than most_bend already, the aim may keep that bend.
func test_a_clip_s_own_bend_past_most_bend_stays_allowed() -> void:
	var aim := _aim()
	var skeleton := aim.get_skeleton()
	var clip_bend := deg_to_rad(80.0)
	skeleton.set_bone_pose_rotation(1, Quaternion(Vector3.RIGHT, -clip_bend))
	skeleton.force_update_all_bone_transforms()
	aim.axis = Vector3.FORWARD
	# A further 30 degrees the same way.
	aim.target = (
		(Basis(Vector3.RIGHT, -clip_bend - deg_to_rad(30.0)) * Vector3.FORWARD).normalized()
	)
	aim.aim_now()
	var bend := skeleton.get_bone_global_pose(1).basis.y.angle_to(Vector3.UP)
	assert_float(bend).is_between(clip_bend - 0.01, clip_bend + 0.001)


## With turn_axis and heading set it also turns about the target until turn_axis heads where
## heading does: about the forearm's own line here, which bends no wrist.
func test_it_turns_about_the_target_to_the_heading() -> void:
	var aim := _aim()
	aim.axis = Vector3.UP
	aim.target = Vector3.UP
	aim.turn_axis = Vector3.FORWARD
	aim.heading = Vector3(1.0, 0.0, 1.0).normalized()
	aim.aim_now()
	var hand := aim.get_skeleton().get_bone_global_pose(1).basis
	assert_vector((hand * Vector3.UP).normalized()).is_equal_approx(Vector3.UP, Vector3.ONE * 1e-4)
	assert_vector((hand * Vector3.FORWARD).normalized()).is_equal_approx(
		aim.heading, Vector3.ONE * 1e-4
	)


## weight 0 leaves the hand as posed; a weight between turns that much of the way.
func test_its_weight_fades_the_turn() -> void:
	var aim := _aim()
	aim.axis = Vector3.FORWARD
	aim.target = Vector3.RIGHT
	aim.weight = 0.0
	aim.aim_now()
	var skeleton := aim.get_skeleton()
	var hand := skeleton.get_bone_global_pose(1).basis
	assert_vector(hand * Vector3.FORWARD).is_equal_approx(Vector3.FORWARD, Vector3.ONE * 1e-5)
	aim.weight = 0.5
	aim.aim_now()
	hand = skeleton.get_bone_global_pose(1).basis
	assert_float((hand * Vector3.FORWARD).angle_to(Vector3.FORWARD)).is_equal_approx(PI / 4.0, 1e-3)


func _aim() -> WristAim:
	var skeleton := Skeleton3D.new()
	skeleton.add_bone("Forearm")
	skeleton.add_bone("Hand")
	skeleton.set_bone_parent(1, 0)
	skeleton.set_bone_rest(1, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.3, 0.0)))
	skeleton.reset_bone_poses()
	var aim := WristAim.new()
	aim.bone = 1
	aim.most_bend = BEND
	aim.weight = 1.0
	skeleton.add_child(aim)
	add_child(skeleton)
	auto_free(skeleton)
	skeleton.force_update_all_bone_transforms()
	return aim
