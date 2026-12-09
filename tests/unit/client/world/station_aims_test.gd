extends GdUnitTestSuite
## StationAims (#1748): a station marker's `Aim` child names where the crosshair aims at the
## station (the lobby's tap on the bar's counter), bound to a placed station of the marker's spawn
## tag whose floor point lies within the bind tolerance; any other station gets null, so
## TargetChoice keeps the sphere above its floor point.

const BASE_MODE := "res://content/modes/base_mode.tres"
## A tap marker on the floor and its Aim on a counter beside it.
const SPOT := Vector3(-15, 0, -10)
const AIM := Vector3(-1.075, 1.355, 0)

var _mode: GameMode
var _level: Node3D
var _aims: StationAims


func before() -> void:
	_mode = load(BASE_MODE) as GameMode


func before_test() -> void:
	_level = Node3D.new()
	var tap := Marker3D.new()
	tap.name = "Tap"
	tap.position = SPOT
	tap.add_to_group(&"spawn_tap", true)
	var aim := Marker3D.new()
	aim.name = StationAims.AIM
	aim.position = AIM
	tap.add_child(aim)
	_level.add_child(tap)
	add_child(_level)
	_aims = StationAims.new()
	_aims.mode = _mode
	_aims.level = _level


func after_test() -> void:
	_level.free()


func test_the_base_mode_places_the_tap() -> void:
	assert_object(StationUse.kind_of(_mode, &"tap")).is_not_null()


func test_a_tap_on_its_marker_is_aimed_at_the_marker_s_aim() -> void:
	var at: Variant = _aims.aim_of(_station(&"tap", SPOT))
	assert_bool(at is Vector3).is_true()
	assert_vector(at as Vector3).is_equal_approx(SPOT + AIM, Vector3.ONE * 0.0001)


func test_a_tap_within_the_tolerance_binds_and_one_beyond_does_not() -> void:
	var near := SPOT + Vector3(StationAims.BIND_TOLERANCE_M - 0.01, 0, 0)
	assert_bool(_aims.aim_of(_station(&"tap", near)) is Vector3).is_true()
	var far := SPOT + Vector3(StationAims.BIND_TOLERANCE_M + 0.01, 0, 0)
	assert_object(_aims.aim_of(_station(&"tap", far))).is_null()


func test_a_station_of_another_kind_at_the_marker_has_no_aim() -> void:
	assert_object(_aims.aim_of(_station(&"pinball", SPOT))).is_null()


func test_a_marker_without_an_aim_or_in_no_spawn_group_names_nothing() -> void:
	var bare := Marker3D.new()
	bare.position = Vector3(5, 0, 5)
	bare.add_to_group(&"spawn_tap", true)
	_level.add_child(bare)
	var stray := Marker3D.new()
	stray.position = Vector3(8, 0, 8)
	var stray_aim := Marker3D.new()
	stray_aim.name = StationAims.AIM
	stray.add_child(stray_aim)
	_level.add_child(stray)
	_aims.level = _level
	assert_object(_aims.aim_of(_station(&"tap", Vector3(5, 0, 5)))).is_null()
	assert_object(_aims.aim_of(_station(&"tap", Vector3(8, 0, 8)))).is_null()


func test_a_level_out_of_the_tree_is_searched_again_once_it_is_in() -> void:
	remove_child(_level)
	_aims.level = _level
	assert_object(_aims.aim_of(_station(&"tap", SPOT))).is_null()
	add_child(_level)
	assert_bool(_aims.aim_of(_station(&"tap", SPOT)) is Vector3).is_true()


func test_a_new_level_drops_the_last_one_s_aims() -> void:
	assert_bool(_aims.aim_of(_station(&"tap", SPOT)) is Vector3).is_true()
	var other := Node3D.new()
	var tap := Marker3D.new()
	tap.position = SPOT
	tap.add_to_group(&"spawn_tap", true)
	var aim := Marker3D.new()
	aim.name = StationAims.AIM
	aim.position = Vector3(0, 2, 0)
	tap.add_child(aim)
	other.add_child(tap)
	add_child(other)
	_aims.level = other
	var at: Variant = _aims.aim_of(_station(&"tap", SPOT))
	assert_bool(at is Vector3).is_true()
	assert_vector(at as Vector3).is_equal_approx(SPOT + Vector3(0, 2, 0), Vector3.ONE * 0.0001)
	other.free()


func test_no_level_or_no_mode_names_nothing() -> void:
	_aims.level = null
	assert_object(_aims.aim_of(_station(&"tap", SPOT))).is_null()
	_aims.level = _level
	_aims.mode = null
	assert_object(_aims.aim_of(_station(&"tap", SPOT))).is_null()


func _station(kind: StringName, at: Vector3) -> ClientModel.Station:
	var station := ClientModel.Station.new()
	station.kind = kind
	station.position = at
	return station
