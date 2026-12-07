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


## The heading turn comes after a real uprighting one (the hand tilted first): up lands on the
## target, and turn_axis, flattened, heads where heading does; heading the other way exactly turns
## about the target, never tipping the item over.
func test_it_heads_after_uprighting_a_tilted_hand() -> void:
	var aim := _aim()
	aim.most_bend = PI
	var skeleton := aim.get_skeleton()
	skeleton.set_bone_pose_rotation(1, Quaternion(Vector3.RIGHT, 0.5))
	skeleton.force_update_all_bone_transforms()
	aim.axis = Vector3.UP
	aim.target = Vector3.UP
	aim.turn_axis = Vector3.FORWARD
	aim.heading = Vector3(1.0, 0.0, 1.0)
	aim.aim_now()
	var hand := skeleton.get_bone_global_pose(1).basis
	assert_vector((hand * Vector3.UP).normalized()).is_equal_approx(Vector3.UP, Vector3.ONE * 1e-4)
	var line := hand * Vector3.FORWARD
	line.y = 0.0
	assert_vector(line.normalized()).is_equal_approx(
		Vector3(1.0, 0.0, 1.0).normalized(), Vector3.ONE * 1e-4
	)
	# Exactly the other way (the shortest arc would turn about any square axis here, tipping it).
	skeleton.set_bone_pose_rotation(1, Quaternion.IDENTITY)
	skeleton.force_update_all_bone_transforms()
	aim.turn_axis = Vector3.RIGHT
	aim.heading = Vector3.LEFT
	aim.aim_now()
	hand = skeleton.get_bone_global_pose(1).basis
	assert_vector((hand * Vector3.UP).normalized()).is_equal_approx(Vector3.UP, Vector3.ONE * 1e-4)
	assert_vector((hand * Vector3.RIGHT).normalized()).is_equal_approx(
		Vector3.LEFT, Vector3.ONE * 1e-4
	)


## Within most_bend the item is turned upright first and headed only within the bend left: up lands
## on the target even where the whole heading would bend the wrist too far.
func test_upright_wins_over_the_heading_within_the_bend() -> void:
	var aim := _aim()
	var skeleton := aim.get_skeleton()
	skeleton.set_bone_pose_rotation(0, Quaternion(Vector3.RIGHT, deg_to_rad(-50.0)))
	skeleton.force_update_all_bone_transforms()
	aim.axis = Vector3(0.0, cos(deg_to_rad(30.0)), sin(deg_to_rad(30.0)))
	aim.target = Vector3.UP
	aim.turn_axis = Vector3.FORWARD
	aim.heading = Vector3(0.3, 0.0, 1.0)
	aim.aim_now()
	var hand := skeleton.get_bone_global_pose(1).basis
	var fore := skeleton.get_bone_global_pose(0).basis.y.normalized()
	assert_vector((hand * aim.axis).normalized()).is_equal_approx(Vector3.UP, Vector3.ONE * 1e-3)
	assert_float(hand.y.normalized().angle_to(fore)).is_less(BEND + 0.001)
	# The heading only part way: the whole of it bends the wrist 80 degrees here.
	var line := hand * Vector3.FORWARD
	line.y = 0.0
	assert_float(line.angle_to(aim.heading)).is_greater(0.1)


## Where the wrist's capped turn falls short, it first turns the forearm about the elbow's hinge,
## within most_elbow, so the line reaches the target; the wrist still bends no further than
## most_bend. With most_elbow 0 the forearm stays and the line falls short.
func test_it_turns_the_elbow_where_the_wrist_falls_short() -> void:
	var target := Vector3(0.0, -0.5, 1.0).normalized()
	var stiff := _arm(0.0)
	stiff.target = target
	stiff.aim_now()
	var skeleton := stiff.get_skeleton()
	assert_float((skeleton.get_bone_global_pose(2).basis * stiff.axis).angle_to(target)).is_greater(
		0.8
	)
	assert_vector(skeleton.get_bone_global_pose(1).basis.y).is_equal_approx(
		Vector3.BACK, Vector3.ONE * 1e-4
	)
	var aim := _arm(PI / 3.0)
	aim.target = target
	aim.aim_now()
	skeleton = aim.get_skeleton()
	var fore := skeleton.get_bone_global_pose(1).basis.y.normalized()
	var hand := skeleton.get_bone_global_pose(2).basis
	assert_float((hand * aim.axis).angle_to(target)).is_less(0.2)
	assert_float(fore.angle_to(Vector3.BACK)).is_greater(0.6)
	assert_float(hand.y.normalized().angle_to(fore)).is_less(BEND + 0.001)
	# The elbow stays a hinge: the forearm moves in the upper arm's and its own plane (x = 0).
	assert_float(absf(fore.x)).is_less(1e-4)


## The elbow turns by the least that lets the wrist reach (a 25 degree share here, not its most),
## refined between its tries' 10 degree steps, and by its weight's part of that.
func test_the_elbow_turns_the_least_that_reaches() -> void:
	# 85 degrees about X: the wrist's 60, the elbow's 25.
	var target := Basis(Vector3.RIGHT, deg_to_rad(85.0)) * Vector3.UP
	var aim := _arm(PI / 3.0)
	aim.target = target
	aim.aim_now()
	var skeleton := aim.get_skeleton()
	var fore := skeleton.get_bone_global_pose(1).basis.y.normalized()
	assert_float(fore.angle_to(Vector3.BACK)).is_equal_approx(deg_to_rad(25.0), 0.01)
	var hand := skeleton.get_bone_global_pose(2).basis
	assert_float((hand * aim.axis).angle_to(target)).is_less(0.02)
	var half := _arm(PI / 3.0)
	half.target = target
	half.weight = 0.5
	half.aim_now()
	fore = half.get_skeleton().get_bone_global_pose(1).basis.y.normalized()
	assert_float(fore.angle_to(Vector3.BACK)).is_equal_approx(deg_to_rad(12.5), 0.01)


## With a heading set (a blade's fist, its back out) the elbow still turns where the wrist falls
## short, and the spin about the target heads the back where it should.
func test_the_elbow_turns_with_a_heading_set() -> void:
	var target := Basis(Vector3.RIGHT, deg_to_rad(85.0)) * Vector3.UP
	var aim := _arm(PI / 3.0)
	aim.target = target
	aim.turn_axis = Vector3.RIGHT
	aim.heading = Vector3(1.0, 0.3, 0.0)
	aim.aim_now()
	var skeleton := aim.get_skeleton()
	var fore := skeleton.get_bone_global_pose(1).basis.y.normalized()
	assert_float(fore.angle_to(Vector3.BACK)).is_greater(deg_to_rad(20.0))
	var hand := skeleton.get_bone_global_pose(2).basis
	assert_float((hand * aim.axis).angle_to(target)).is_less(0.02)
	assert_float(aim._heading_miss(hand)).is_less(0.02)
	assert_float(hand.y.normalized().angle_to(fore)).is_less(BEND + 0.001)


## A twisted hand under a target past the wrist's reach: the elbow helps, the wrist stays within
## most_bend, the line lands, and the hand stays twisted off the plain aim's.
func test_a_twisted_hand_past_the_wrist_s_reach() -> void:
	var target := Basis(Vector3.RIGHT, deg_to_rad(85.0)) * Vector3.UP
	var plain := _arm(PI / 3.0)
	plain.target = target
	plain.aim_now()
	var plain_hand := plain.get_skeleton().get_bone_global_pose(2).basis
	var aim := _arm(PI / 3.0)
	aim.target = target
	aim.twist = -PI * 7.0 / 12.0
	aim.aim_now()
	var skeleton := aim.get_skeleton()
	var fore := skeleton.get_bone_global_pose(1).basis.y.normalized()
	var hand := skeleton.get_bone_global_pose(2).basis
	assert_float(hand.y.normalized().angle_to(fore)).is_less(BEND + 0.001)
	assert_float((hand * aim.axis).angle_to(target)).is_less(0.02)
	assert_float(hand.x.angle_to(plain_hand.x)).is_greater(1.4)


## Straightening stops at ELBOW_STRAIGHT, never through a straight arm into a hyperextended one.
func test_the_elbow_never_straightens_past_its_limit() -> void:
	var aim := _arm(PI / 3.0, deg_to_rad(20.0))
	var skeleton := aim.get_skeleton()
	var now := skeleton.get_bone_global_pose(2).basis * aim.axis
	aim.target = Basis(Vector3.RIGHT, deg_to_rad(-100.0)) * now
	aim.aim_now()
	var fore := skeleton.get_bone_global_pose(1).basis.y.normalized()
	var elbow := Vector3.UP.signed_angle_to(fore, Vector3.RIGHT)
	assert_float(elbow).is_greater(WristAim.ELBOW_STRAIGHT - 0.001)
	# It did straighten: faded near the limit, so only part of the 5 degrees there are.
	assert_float(elbow).is_less(deg_to_rad(19.5))


## Near its limit the straightening fades in, never jumping: as the clips' elbow opens from 10 to
## 40 degrees in half-degree steps under a target that asks for more straightening than it has,
## the aimed elbow is the clips' under ELBOW_STRAIGHT, never under ELBOW_STRAIGHT above it, and
## moves less than a degree a step; at 20 degrees the forearm has moved, but only part way.
func test_the_elbow_s_straightening_fades_in_near_its_limit() -> void:
	var last := -1.0
	for i: int in 61:
		var clip := deg_to_rad(10.0 + 0.5 * float(i))
		var aimed := _straightened(clip)
		if clip < WristAim.ELBOW_STRAIGHT:
			assert_float(aimed).is_equal_approx(clip, 1e-4)
		else:
			assert_float(aimed).is_greater(WristAim.ELBOW_STRAIGHT - 0.001)
		if last >= 0.0:
			assert_float(absf(aimed - last)).override_failure_message(str(i)).is_less(
				deg_to_rad(1.0)
			)
		last = aimed
	var at_20 := _straightened(deg_to_rad(20.0))
	assert_float(at_20).is_less(deg_to_rad(19.5))
	assert_float(at_20).is_greater(deg_to_rad(15.5))


## A folded elbow (within ELBOW_STRAIGHT of folded flat) has no hinge to trust: the forearm stays.
func test_a_folded_elbow_is_left_alone() -> void:
	var aim := _arm(PI / 3.0, deg_to_rad(170.0))
	var skeleton := aim.get_skeleton()
	var before := skeleton.get_bone_global_pose(1).basis.y.normalized()
	aim.target = Vector3(0.0, -0.5, 1.0).normalized()
	aim.aim_now()
	var after := skeleton.get_bone_global_pose(1).basis.y.normalized()
	assert_vector(after).is_equal_approx(before, Vector3.ONE * 1e-5)


## Frame to frame the elbow follows a target that moves smoothly: swept down past the wrist's
## reach in half-degree steps, the forearm turns less than a degree a step, never popping between
## its tries.
func test_the_elbow_follows_a_moving_target_smoothly() -> void:
	var aim := _arm(PI / 3.0)
	var skeleton := aim.get_skeleton()
	var last := Vector3.ZERO
	for i: int in 121:
		skeleton.reset_bone_poses()
		skeleton.force_update_all_bone_transforms()
		aim.target = Basis(Vector3.RIGHT, deg_to_rad(40.0 + 0.5 * float(i))) * Vector3.UP
		aim.aim_now()
		var fore := skeleton.get_bone_global_pose(1).basis.y.normalized()
		if i > 0:
			assert_float(fore.angle_to(last)).override_failure_message(str(i)).is_less(
				deg_to_rad(1.0)
			)
		last = fore


## `twist` turns the hand about its own long axis first, the same in every frame, before the arc:
## with the line on the target already, the hand only twists, its long axis where it was; with a
## tilt to make, the line still lands on the target, the hand a quarter turn off the plain arc's.
func test_it_twists_the_hand_about_its_own_axis_first() -> void:
	var aim := _aim()
	aim.axis = Vector3.UP
	aim.target = Vector3.UP
	aim.twist = -PI / 2.0
	aim.aim_now()
	var skeleton := aim.get_skeleton()
	var hand := skeleton.get_bone_global_pose(1).basis
	assert_vector(hand.y.normalized()).is_equal_approx(Vector3.UP, Vector3.ONE * 1e-4)
	assert_vector(hand * Vector3.FORWARD).is_equal_approx(
		Basis(Vector3.UP, -PI / 2.0) * Vector3.FORWARD, Vector3.ONE * 1e-4
	)
	# A tilted target: the axis lands on it, and the hand's forward stays twisted off the plain arc.
	skeleton.reset_bone_poses()
	skeleton.force_update_all_bone_transforms()
	aim.target = (Basis(Vector3.RIGHT, -0.3) * Vector3.UP).normalized()
	aim.twist = 0.0
	aim.aim_now()
	var plain := skeleton.get_bone_global_pose(1).basis
	skeleton.reset_bone_poses()
	skeleton.force_update_all_bone_transforms()
	aim.twist = -PI / 2.0
	aim.aim_now()
	hand = skeleton.get_bone_global_pose(1).basis
	assert_vector((hand * aim.axis).normalized()).is_equal_approx(aim.target, Vector3.ONE * 1e-4)
	assert_float((hand * Vector3.FORWARD).angle_to(plain * Vector3.FORWARD)).is_greater(1.4)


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


## An arm of three bones: the upper arm up +Y from the origin, the forearm 0.3 m up it bent
## `elbow` (90 degrees: ahead, +Z, toward BACK) about X, the hand 0.25 m along it; the aim on the
## hand, its axis the hand's -Z (up, at a 90 degree elbow), with the elbow turn `most_elbow`.
func _arm(most_elbow: float, elbow := PI * 0.5) -> WristAim:
	var skeleton := Skeleton3D.new()
	skeleton.add_bone("Upper")
	skeleton.add_bone("Forearm")
	skeleton.add_bone("Hand")
	skeleton.set_bone_parent(1, 0)
	skeleton.set_bone_parent(2, 1)
	skeleton.set_bone_rest(1, Transform3D(Basis(Vector3.RIGHT, elbow), Vector3(0.0, 0.3, 0.0)))
	skeleton.set_bone_rest(2, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.25, 0.0)))
	skeleton.reset_bone_poses()
	var aim := WristAim.new()
	aim.bone = 2
	aim.axis = Vector3.FORWARD
	aim.most_bend = BEND
	aim.most_elbow = most_elbow
	aim.weight = 1.0
	skeleton.add_child(aim)
	add_child(skeleton)
	auto_free(skeleton)
	skeleton.force_update_all_bone_transforms()
	return aim


## The elbow (signed, about X) an `_arm` bent `elbow` is left at by an aim that asks the hand's line
## 100 degrees back toward a straight arm.
func _straightened(elbow: float) -> float:
	var aim := _arm(PI / 3.0, elbow)
	var skeleton := aim.get_skeleton()
	var now := skeleton.get_bone_global_pose(2).basis * aim.axis
	aim.target = Basis(Vector3.RIGHT, deg_to_rad(-100.0)) * now
	aim.aim_now()
	var fore := skeleton.get_bone_global_pose(1).basis.y.normalized()
	return Vector3.UP.signed_angle_to(fore, Vector3.RIGHT)
