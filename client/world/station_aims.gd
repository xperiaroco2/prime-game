class_name StationAims
extends RefCounted
## Where the crosshair names a station whose device the level draws away from its use spot (#1748):
## the lobby's beer tap stands on the bar's counter, while its use spot (the host's floor point, the
## art's `TapSpot`) is on the floor in front of the bar. A station marker (a Marker3D in group
## `spawn_<tag>`) may hold an `Aim` Marker3D child at the device; a placed station of that tag whose
## floor point lies within BIND_TOLERANCE_M of the marker is aimed at the child's point instead of
## TargetChoice.aim_point (its floor point, lifted). Only the aim moves: the host's AtStation and
## StationInSight still measure from the floor point, and the client's sight check with them.
## Each level is searched once (as StationViews); a station with no such marker keeps the default.

## The child of a station marker that names its aim point.
const AIM := "Aim"
## The spawn groups' prefix (ARCHITECTURE §9.6): `spawn_tap`.
const GROUP_PREFIX := "spawn_"
## How far a station's floor point may lie from its marker (the host snaps a marker to the floor
## below it), in metres: StationViews' bind tolerance.
const BIND_TOLERANCE_M := StationViews.BIND_TOLERANCE_M

## The client's own copy of the mode: a station kind's spawn tag.
var mode: GameMode
## The level now (Game's, through ItemWorld.set_level), or null; a new one is searched again.
var level: Node:
	set(value):
		level = value
		_searched = false
		_aims.clear()

var _searched := false
## The markers found: each an Aim, its spawn tag, its marker's point and its own point.
var _aims: Array[Aim] = []


## One marker's aim.
class Aim:
	extends RefCounted
	var tag: StringName
	var spot := Vector3.ZERO
	var point := Vector3.ZERO


## Where the crosshair aims at `station`: its marker's `Aim` point in the level, or null for a
## station with none (TargetChoice keeps its floor sphere then).
func aim_of(station: ClientModel.Station) -> Variant:
	if station == null or mode == null or level == null or not is_instance_valid(level):
		return null
	if not _searched:
		_searched = true
		_find()
	if _aims.is_empty():
		return null
	var kind := StationUse.kind_of(mode, station.kind)
	if kind == null:
		return null
	var best: Variant = null
	var nearest := BIND_TOLERANCE_M
	for aim: Aim in _aims:
		if aim.tag != kind.spawn_tag:
			continue
		var gap := aim.spot.distance_to(station.position)
		if gap <= nearest:
			nearest = gap
			best = aim.point
	return best


func _find() -> void:
	if not level.is_inside_tree():
		_searched = false
		return
	for node: Node in level.find_children(AIM, "Marker3D", true, false):
		var marker := node.get_parent() as Marker3D
		if marker == null:
			continue
		var tag := _spawn_tag_of(marker)
		if tag == &"":
			continue
		var aim := Aim.new()
		aim.tag = tag
		aim.spot = marker.global_position
		aim.point = (node as Marker3D).global_position
		_aims.append(aim)


## The tag of `marker`'s `spawn_` group, or empty.
static func _spawn_tag_of(marker: Node) -> StringName:
	for group: StringName in marker.get_groups():
		var name := String(group)
		if name.begins_with(GROUP_PREFIX) and name.length() > GROUP_PREFIX.length():
			return StringName(name.substr(GROUP_PREFIX.length()))
	return &""
