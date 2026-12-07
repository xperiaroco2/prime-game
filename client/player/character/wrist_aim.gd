class_name WristAim
extends SkeletonModifier3D
## Holds a held item's line steady (#1788, ARCHITECTURE §4.7.53): after the clips and the rig's
## layers pose the skeleton, it twists `bone` (the hand) by `twist` about its own long axis (a
## mug's fist turned so the glass shows), turns it by the shortest arc that brings `axis` (a
## direction in the bone's own frame: a blade's line, a mug's up) onto `target` (a direction in the
## skeleton's frame: ahead and a little down, or up), and where `turn_axis` is set, about `target`
## too until `turn_axis` heads where `heading` does (a blade's fist, its back out), every frame of
## every clip. It turns only so far that the hand's long axis (its +Y) stays within `most_bend` of
## the forearm's (the parent bone's +Y), or of where the clips held it, if that was further: a
## wrist bends no further. Where that leaves the line short of `target`, it may first straighten or
## bend the elbow by up to `most_elbow`; the rest of the arm is the clips'. `weight` fades the
## turn in and out with the grip (CharacterRig.set_grip); 0 leaves the arm as the clips pose it.
## The rig also runs it at once (aim_now) where it poses without a frame (a picture's puppet).
## `target` and `heading` need not be unit.

## Halvings of the turn when it would bend the wrist too far.
const STEPS := 10
## The elbow turns tried each way, up to most_elbow, and the thirds-search steps that refine the
## best of them.
const ELBOW_TRIES := 6
const ELBOW_REFINE := 12
## How straight and how bent an elbow it leaves at most (the upper arm's line to the forearm's).
const ELBOW_STRAIGHT := PI / 12.0
const ELBOW_BENT := PI * 5.0 / 6.0
## How much an elbow turn costs against what it gains, per radian (the least turn that does wins).
const ELBOW_COST := 0.15
## How much the spin's miss of the heading costs against the line's, per radian.
const HEADING_COST := 0.3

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
## A twist of the hand about its own long axis (+Y) before the arc, in radians: a fixed turn of
## the fist and what it holds, the same in every frame (an upright mug's glass turned out beside the
## fist). A spin to a heading fixed in the rig would turn the fist as fast as the arm swings.
var twist := 0.0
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
	if most_elbow > 0.0:
		_bend_elbow(skeleton)
	var pose := skeleton.get_bone_global_pose(bone)
	var parent := skeleton.get_bone_parent(bone)
	var forearm := Transform3D.IDENTITY
	if parent >= 0:
		forearm = skeleton.get_bone_global_pose(parent)
	var turn := _turn(pose.basis, forearm, parent >= 0)
	pose.basis = Basis(Quaternion.IDENTITY.slerp(turn, clampf(weight, 0.0, 1.0))) * pose.basis
	skeleton.set_bone_global_pose(bone, pose)


## The whole turn of a hand at `hand` (its global basis) on a forearm at `forearm`: the arc onto
## the target, then the spin about it to the heading, each within the bend left (when `capped`).
func _turn(hand: Basis, forearm: Transform3D, capped: bool) -> Quaternion:
	var now := (hand * axis).normalized()
	if now.is_zero_approx():
		return Quaternion.IDENTITY
	var to := target.normalized()
	var long := hand.y.normalized()
	var fixed := Quaternion.IDENTITY
	if not is_zero_approx(twist) and not long.is_zero_approx():
		fixed = Quaternion(long, twist)
	hand = Basis(fixed) * hand
	now = (hand * axis).normalized()
	var turn := _within(_short(Quaternion(now, to)), long, forearm, capped)
	if not turn_axis.is_zero_approx() and not heading.is_zero_approx():
		var spin := _about_target(Basis(turn) * hand * turn_axis, to)
		turn = _within(_short(spin), Basis(turn) * long, forearm, capped) * turn
	return _short(turn * fixed)


## How far `hand`'s turn_axis, flattened square to the target, heads off heading (0 without one).
func _heading_miss(hand: Basis) -> float:
	if turn_axis.is_zero_approx() or heading.is_zero_approx():
		return 0.0
	var to := target.normalized()
	var along := hand * turn_axis
	var from := along - to * along.dot(to)
	var onto := heading - to * heading.dot(to)
	if from.is_zero_approx() or onto.is_zero_approx():
		return 0.0
	return from.angle_to(onto)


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
## past ELBOW_BENT, that lets the wrist's capped turn bring `axis` nearest `target`: the best of
## ELBOW_TRIES turns each way, then refined between its neighbours, so the turn follows the pose
## smoothly from frame to frame; none where the wrist alone reaches the target and the heading. An
## elbow within ELBOW_STRAIGHT of straight or of folded has no hinge to trust and is left alone,
## the turn faded out over the next ELBOW_STRAIGHT toward either, so it never jumps there.
func _bend_elbow(skeleton: Skeleton3D) -> void:
	var forearm := skeleton.get_bone_parent(bone)
	var upper := skeleton.get_bone_parent(forearm) if forearm >= 0 else -1
	if upper < 0:
		return
	var fore := skeleton.get_bone_global_pose(forearm)
	var arm := skeleton.get_bone_global_pose(upper).basis.y.normalized()
	var elbow := arm.angle_to(fore.basis.y)
	if elbow < ELBOW_STRAIGHT or elbow > PI - ELBOW_STRAIGHT:
		return
	# A turn by +a about arm x forearm bends the elbow to elbow + a.
	var hinge := arm.cross(fore.basis.y).normalized()
	var hand := skeleton.get_bone_global_pose(bone).basis
	var low := minf(maxf(-most_elbow, ELBOW_STRAIGHT - elbow), 0.0)
	var high := maxf(minf(most_elbow, ELBOW_BENT - elbow), 0.0)
	var step := (high - low) / float(2 * ELBOW_TRIES)
	if step <= 0.0:
		return
	var best := 0.0
	var best_cost := _elbow_cost(0.0, hinge, fore, hand)
	if best_cost < 1e-5:
		return
	for i: int in 2 * ELBOW_TRIES + 1:
		var angle := low + step * float(i)
		var cost := _elbow_cost(angle, hinge, fore, hand)
		if cost < best_cost:
			best_cost = cost
			best = angle
	var from := maxf(low, best - step)
	var to := minf(high, best + step)
	for i: int in ELBOW_REFINE:
		var one := lerpf(from, to, 1.0 / 3.0)
		var two := lerpf(from, to, 2.0 / 3.0)
		if _elbow_cost(one, hinge, fore, hand) <= _elbow_cost(two, hinge, fore, hand):
			to = two
		else:
			from = one
	best = (from + to) * 0.5
	if absf(best) < 1e-4:
		return
	var fade := (
		smoothstep(ELBOW_STRAIGHT, 2.0 * ELBOW_STRAIGHT, elbow)
		* (1.0 - smoothstep(PI - 2.0 * ELBOW_STRAIGHT, PI - ELBOW_STRAIGHT, elbow))
	)
	fore.basis = Basis(hinge, best * fade * clampf(weight, 0.0, 1.0)) * fore.basis
	skeleton.set_bone_global_pose(forearm, fore)


## What turning the forearm `angle` about `hinge` costs: how far the wrist's capped turn then
## leaves `axis` from `target`, plus HEADING_COST per radian its spin leaves turn_axis off heading
## (a blade's fist palm up), plus ELBOW_COST per radian of the turn.
func _elbow_cost(angle: float, hinge: Vector3, fore: Transform3D, hand: Basis) -> float:
	var swing := Basis(hinge, angle)
	var moved := swing * hand
	var aimed := Basis(_turn(moved, Transform3D(swing * fore.basis, fore.origin), true)) * moved
	var left := (aimed * axis).angle_to(target)
	return left + HEADING_COST * _heading_miss(aimed) + ELBOW_COST * absf(angle)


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
