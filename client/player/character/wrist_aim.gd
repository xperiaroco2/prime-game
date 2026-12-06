class_name WristAim
extends SkeletonModifier3D
## Holds a held item's line steady (#1788, ARCHITECTURE §4.7.53): after the clips and the rig's
## layers pose the skeleton, it turns `bone` (the hand) by the shortest arc that brings `axis` (a
## direction in the bone's own frame: a blade's line, a mug's up) onto `target` (a direction in the
## skeleton's frame: ahead and a little down, or up), and where `turn_axis` is set, about `target`
## too until `turn_axis` heads where `heading` does (a mug's fist turned so the glass shows), every
## frame of every clip. It turns only so far that the hand's long axis (its +Y) stays within
## `most_bend` of the forearm's (the parent bone's +Y), or of where the clips held it, if that was
## further: a wrist bends no further. Where that leaves the line short of `target`, it may first
## straighten or bend the elbow by up to `most_elbow` (none for an upright item); the rest of the
## arm is the clips'. `weight` fades the turn in and out with the grip (CharacterRig.set_grip); 0
## leaves the arm as the clips pose it. The rig also runs it at once (aim_now) where it poses
## without a frame (a picture's puppet). `target` and `heading` need not be unit.

## Halvings of the turn when it would bend the wrist too far.
const STEPS := 10
## The elbow turns tried each way, up to most_elbow.
const ELBOW_TRIES := 6
## How straight and how bent an elbow it leaves at most (the upper arm's line to the forearm's).
const ELBOW_STRAIGHT := PI / 12.0
const ELBOW_BENT := PI * 5.0 / 6.0
## How much an elbow turn costs against what it gains, per radian (the least turn that does wins).
const ELBOW_COST := 0.15

var bone := -1
var axis := Vector3.FORWARD
var target := Vector3.FORWARD
var turn_axis := Vector3.ZERO
var heading := Vector3.ZERO
var most_bend := PI
## How far it may also turn the forearm (the bone's parent) about the elbow's hinge, straightening
## or bending it, where the wrist alone cannot reach the target: 0 never (#1788: a blade in the
## runs' high swing, whose forearm points up).
var most_elbow := 0.0
var weight := 0.0


func _process_modification_with_delta(_delta: float) -> void:
	aim_now()


## Turns the bone now, on the skeleton's pose as it stands: the arc onto the target first, within
## most_bend, then the turn about the target to the heading within what bend is left, so an item
## stays upright before it heads anywhere.
func aim_now() -> void:
	var skeleton := get_skeleton()
	if skeleton == null or bone < 0 or weight <= 0.0 or target.is_zero_approx():
		return
	if most_elbow > 0.0 and turn_axis.is_zero_approx():
		_bend_elbow(skeleton)
	var pose := skeleton.get_bone_global_pose(bone)
	var now := (pose.basis * axis).normalized()
	if now.is_zero_approx():
		return
	var to := target.normalized()
	var parent := skeleton.get_bone_parent(bone)
	var forearm := Transform3D.IDENTITY
	if parent >= 0:
		forearm = skeleton.get_bone_global_pose(parent)
	var long := pose.basis.y.normalized()
	var turn := _within(_short(Quaternion(now, to)), long, forearm, parent >= 0)
	if not turn_axis.is_zero_approx() and not heading.is_zero_approx():
		var spin := _about_target(Basis(turn) * pose.basis * turn_axis, to)
		turn = _within(_short(spin), Basis(turn) * long, forearm, parent >= 0) * turn
	turn = _short(turn)
	pose.basis = Basis(Quaternion.IDENTITY.slerp(turn, clampf(weight, 0.0, 1.0))) * pose.basis
	skeleton.set_bone_global_pose(bone, pose)


## As much of `turn` as keeps the hand's long axis `long` within most_bend of the forearm (when
## `capped`: the hand has a parent).
func _within(turn: Quaternion, long: Vector3, forearm: Transform3D, capped: bool) -> Quaternion:
	if not capped:
		return turn
	return Quaternion.IDENTITY.slerp(turn, _reach(turn, long, forearm))


## `turn`, or the same turn written the short way round (w at or above 0), so a slerp toward it
## takes the short way.
static func _short(turn: Quaternion) -> Quaternion:
	return -turn if turn.w < 0.0 else turn


## Turns the forearm about the elbow's hinge (the axis square to the upper arm and the forearm) by
## the least turn, within most_elbow and an elbow neither straighter than ELBOW_STRAIGHT nor bent
## past ELBOW_BENT, that lets the wrist's capped turn bring `axis` nearest `target`.
func _bend_elbow(skeleton: Skeleton3D) -> void:
	var forearm := skeleton.get_bone_parent(bone)
	var upper := skeleton.get_bone_parent(forearm) if forearm >= 0 else -1
	if upper < 0:
		return
	var fore := skeleton.get_bone_global_pose(forearm)
	var arm := skeleton.get_bone_global_pose(upper).basis.y.normalized()
	var hinge := arm.cross(fore.basis.y.normalized())
	if hinge.is_zero_approx():
		return
	hinge = hinge.normalized()
	var hand := skeleton.get_bone_global_pose(bone).basis
	var best := 0.0
	var best_cost := INF
	for i: int in range(-ELBOW_TRIES, ELBOW_TRIES + 1):
		var angle := most_elbow * float(i) / float(ELBOW_TRIES)
		var swing := Basis(hinge, angle)
		var turned := swing * fore.basis
		var elbow := arm.angle_to(turned.y)
		if angle != 0.0 and (elbow < ELBOW_STRAIGHT or elbow > ELBOW_BENT):
			continue
		var moved := swing * hand
		var now := (moved * axis).normalized()
		var turn := _short(Quaternion(now, target.normalized()))
		var reach := _reach(turn, moved.y.normalized(), Transform3D(turned, fore.origin))
		var left := (Basis(Quaternion.IDENTITY.slerp(turn, reach)) * now).angle_to(target)
		var cost := left + ELBOW_COST * absf(angle)
		if cost < best_cost:
			best_cost = cost
			best = angle
	if best == 0.0:
		return
	fore.basis = Basis(hinge, best * clampf(weight, 0.0, 1.0)) * fore.basis
	skeleton.set_bone_global_pose(forearm, fore)


## The turn about `to` (the target, unit) that brings `along`, flattened square to it, onto
## `heading` flattened: always about `to`, so the item's up stays on it even half way round.
func _about_target(along: Vector3, to: Vector3) -> Quaternion:
	var from := along - to * along.dot(to)
	var onto := heading - to * heading.dot(to)
	if from.is_zero_approx() or onto.is_zero_approx():
		return Quaternion.IDENTITY
	return Quaternion(to, from.signed_angle_to(onto, to))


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
