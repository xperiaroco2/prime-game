class_name WristAim
extends SkeletonModifier3D
## Holds a held item's line steady (#1788, ARCHITECTURE §4.7.53): after the clips and the rig's
## layers pose the skeleton, it turns `bone` (the hand) by the shortest arc that brings `axis` (a
## direction in the bone's own frame: a blade's line, a mug's up) onto `target` (a direction in the
## skeleton's frame: ahead and a little down, or up), and where `turn_axis` is set, about `target`
## too until `turn_axis` heads where `heading` does (a mug's fist turned so the glass shows), every
## frame of every clip. It turns only so far that the hand's long axis (its +Y) stays within
## `most_bend` of the forearm's (the parent bone's +Y), or of where the clips held it, if that was
## further: a wrist bends no further. The rest of the arm is the clips'. `weight` fades the turn in
## and out with the grip (CharacterRig.set_grip); 0 leaves the hand as the clips pose it. The rig
## also runs it at once (aim_now) where it poses without a frame (a picture's puppet).

## Halvings of the turn when it would bend the wrist too far.
const STEPS := 10

var bone := -1
var axis := Vector3.FORWARD
var target := Vector3.FORWARD
var turn_axis := Vector3.ZERO
var heading := Vector3.ZERO
var most_bend := PI
var weight := 0.0


func _process_modification_with_delta(_delta: float) -> void:
	aim_now()


## Turns the bone now, on the skeleton's pose as it stands.
func aim_now() -> void:
	var skeleton := get_skeleton()
	if skeleton == null or bone < 0 or weight <= 0.0:
		return
	var pose := skeleton.get_bone_global_pose(bone)
	var now := (pose.basis * axis).normalized()
	if now.is_zero_approx():
		return
	var turn := Quaternion(now, target)
	if not turn_axis.is_zero_approx() and not heading.is_zero_approx():
		turn = _about_target(Basis(turn) * pose.basis * turn_axis) * turn
	var parent := skeleton.get_bone_parent(bone)
	var reach := 1.0
	if parent >= 0:
		reach = _reach(turn, pose.basis.y.normalized(), skeleton.get_bone_global_pose(parent))
	pose.basis = (
		Basis(Quaternion.IDENTITY.slerp(turn, reach * clampf(weight, 0.0, 1.0))) * pose.basis
	)
	skeleton.set_bone_global_pose(bone, pose)


## The turn about `target` that brings `along`, flattened square to it, onto `heading` flattened.
func _about_target(along: Vector3) -> Quaternion:
	var from := along - target * along.dot(target)
	var to := heading - target * heading.dot(target)
	if from.is_zero_approx() or to.is_zero_approx():
		return Quaternion.IDENTITY
	return Quaternion(from.normalized(), to.normalized())


## How much of `turn` (0 to 1, along its slerp) keeps the hand's long axis `long` within most_bend
## of the forearm (`parent`'s +Y), or of its own angle to it now, if more.
func _reach(turn: Quaternion, long: Vector3, parent: Transform3D) -> float:
	var forearm := parent.basis.y.normalized()
	var most := maxf(most_bend, long.angle_to(forearm))
	if (Basis(turn) * long).angle_to(forearm) <= most:
		return 1.0
	var low := 0.0
	var high := 1.0
	for i: int in STEPS:
		var mid := (low + high) * 0.5
		if (Basis(Quaternion.IDENTITY.slerp(turn, mid)) * long).angle_to(forearm) > most:
			high = mid
		else:
			low = mid
	return low
