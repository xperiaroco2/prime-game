extends GdUnitTestSuite
## The first-person hands on the art (the package of prime-game-art#387, run g5; #1587, ARCHITECTURE
## §4.7.69): both arms in FPArms' one skin, its two fist morphs keyed on FPArms in every clip and
## played by the clips through the switch's blend, every mesh in the own colour on HANDS alone. A
## checkout without the Git LFS content (CI) imports a stand-in with no AnimationPlayer: no hands,
## and each test says skip and checks only that the GLB is a pointer. The nightly `lfs` job runs it.

const Check := preload("res://tools/assets/asset_check.gd")
const CLIPS: Array[StringName] = [
	&"Idle",
	&"Run",
	&"Punch",
	&"Crystal_Idle",
	&"Crystal_Run",
	&"Crystal_Hit",
	&"Mug_Idle",
	&"Mug_Run"
]
## The package's morph targets (its HANDOFF): the right fist and the left.
const FISTS: Array[StringName] = [&"fist", &"fist_L"]
const FRAME_S := 1.0 / 60.0
## The right fist the package's mug clips key (its HANDOFF, "The mug"); the left stays closed.
const MUG_FIST := 0.5


## The fist `target` each clip keys (HANDOFF "Clips"): closed with an empty hand, open on the
## crystal, the right one round the mug.
static func _fist_of(clip: StringName, target: String) -> float:
	if String(clip).begins_with("Mug") and target == "fist":
		return MUG_FIST
	return 0.0 if String(clip).begins_with("Crystal") else 1.0


func test_every_clip_keys_both_fists_on_the_drawn_arms() -> void:
	var hands := _hands()
	if hands == null:
		return
	var arms := _arms(hands)
	assert_int(arms.get_blend_shape_count()).is_equal(FISTS.size())
	var root := hands.player.get_node(hands.player.root_node)
	for clip: StringName in CLIPS:
		var animation := hands.player.get_animation(clip)
		var keyed: Array[String] = []
		for track: int in animation.get_track_count():
			if animation.track_get_type(track) != Animation.TYPE_BLEND_SHAPE:
				continue
			var path := animation.track_get_path(track)
			var target := String(path.get_concatenated_subnames())
			keyed.append(target)
			# The track moves the mesh drawn, not a renamed or a second one.
			var node := root.get_node_or_null(NodePath(String(path.get_concatenated_names())))
			assert_object(node).override_failure_message("%s: %s" % [clip, path]).is_same(arms)
			for key: int in animation.track_get_key_count(track):
				var value := animation.track_get_key_value(track, key) as float
				assert_float(value).is_equal_approx(_fist_of(clip, target), 1e-3)
		assert_array(keyed).override_failure_message(String(clip)).contains_exactly_in_any_order(
			["fist", "fist_L"]
		)


func test_the_fists_open_onto_the_crystal_and_close_again() -> void:
	var hands := _hands()
	if hands == null:
		return
	var arms := _arms(hands)
	_play_for(hands, 0.1)
	_assert_fists(arms, 1.0)
	hands.set_held(&"crystal_charged")
	_play_for(hands, FpHands.BLEND_S / 2.0)
	for target: StringName in FISTS:
		var halfway := arms.get_blend_shape_value(arms.find_blend_shape_by_name(target))
		assert_float(halfway).is_between(0.1, 0.9)
	_play_for(hands, FpHands.BLEND_S)
	_assert_fists(arms, 0.0)
	hands.set_held(&"")
	_play_for(hands, FpHands.BLEND_S * 2.0)
	_assert_fists(arms, 1.0)
	hands.play_hit()
	_play_for(hands, 0.15)
	assert_str(hands.current_clip()).is_equal("Punch")
	_assert_fists(arms, 1.0)


## #1697 (art#392): the package's own mug hold. The mug's Grip lands on MugSocket, Mug_Idle and
## Mug_Run play with the fist they key, and Mug_Idle's stands through a hit. The package must have
## the hold: with a part of it renamed in a later one, the #1678 grip would come back unnoticed.
func test_a_mug_sits_on_the_packages_socket_in_its_mug_clips() -> void:
	var hands := _hands()
	if hands == null:
		return
	assert_str(String(hands.grip.name)).is_equal(FpHands.MUG_SOCKET)
	_hold_a_mug(hands)
	_assert_grip_on_socket(hands)
	_assert_mug_clips(hands, "Mug_Idle", "Mug_Run", MUG_FIST)


## #1678: the same package without the art's hold (_without_mug_hold) has the right hand bone and
## the fist morph the code's own grip needs: the mug at MUG_AT, the empty hand's clips, the fist at
## GRIP.
func test_without_the_mug_hold_a_mug_sits_in_the_right_hands_grip_part_open() -> void:
	if _hands() == null:
		return
	var hands: FpHands = auto_free(FpHands.new(_without_mug_hold()))
	add_child(hands)
	assert_object(hands.model).is_not_null()
	var bone := hands.grip as BoneAttachment3D
	assert_object(bone).is_not_null()
	assert_str(bone.bone_name).is_equal(FpHands.HAND_BONE)
	_hold_a_mug(hands)
	assert_that(hands.mug.transform).is_equal(FpHands.MUG_AT)
	_assert_mug_clips(hands, "Idle", "Run", FpHands.GRIP)


func test_both_arms_take_the_own_colour_on_hands_alone() -> void:
	var hands := _hands()
	if hands == null:
		return
	var colour := BodyColours.of(2)
	hands.set_tint(colour)
	var meshes := hands.model.find_children("*", "MeshInstance3D", true, false)
	assert_array(meshes).is_not_empty()
	for node: Node in meshes:
		var mesh := node as MeshInstance3D
		assert_int(mesh.layers).is_equal(PhotoLayers.HANDS)
		assert_int(mesh.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		for i: int in mesh.get_surface_override_material_count():
			var material := mesh.get_active_material(i) as BaseMaterial3D
			# The skin's factor is white (HANDOFF): the hands are the own colour.
			assert_that(material.albedo_color).is_equal(colour)


## The hands on the package, playing; null (after the skip check) without the art.
func _hands() -> FpHands:
	var hands: FpHands = auto_free(FpHands.new())
	add_child(hands)
	if hands.model == null:
		print(
			"skip: %s has no Git LFS content here: the hands on the art are unchecked" % FpHands.GLB
		)
		assert_bool(Check.is_lfs_pointer(FpHands.GLB)).is_true()
		return null
	return hands


## The package's scene as one without the art's mug hold: no MugSocket and no mug clips, all else
## its own. The library is a new one: the package's is shared by every instance.
func _without_mug_hold() -> PackedScene:
	var root := (load(FpHands.GLB) as PackedScene).instantiate()
	root.scene_file_path = ""
	var socket := root.find_child(FpHands.MUG_SOCKET, true, false)
	if socket != null:
		socket.free()
	var player := root.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var library := AnimationLibrary.new()
	for clip: StringName in player.get_animation_list():
		if clip != FpHands.MUG_IDLE and clip != FpHands.MUG_RUN:
			library.add_animation(clip, player.get_animation(clip))
	player.remove_animation_library(&"")
	player.add_animation_library(&"", library)
	var scene := PackedScene.new()
	assert_int(scene.pack(root)).is_equal(OK)
	root.free()
	return scene


## Gives the hands a mug: on their grip, every mesh of it on HANDS alone with no shadow.
func _hold_a_mug(hands: FpHands) -> void:
	hands.set_held(&"mug")
	assert_bool(hands.holds_mug()).is_true()
	assert_object(hands.mug.get_parent()).is_same(hands.grip)
	var meshes := hands.mug.find_children("*", "GeometryInstance3D", true, false)
	assert_array(meshes).is_not_empty()
	for node: Node in meshes:
		var geometry := node as GeometryInstance3D
		assert_int(geometry.layers).is_equal(PhotoLayers.HANDS)
		assert_int(geometry.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)


## The mug's own Grip node is where the socket is (measured on the node: MugLooks.grip_of, which
## seats the mug, would agree with itself). Without the mug's LFS content there is no such node.
func _assert_grip_on_socket(hands: FpHands) -> void:
	if not MugLooks.has_art():
		print("skip: %s has no Git LFS content here: its Grip is unchecked" % MugLooks.GLB)
		assert_bool(Check.is_lfs_pointer(MugLooks.GLB)).is_true()
		return
	var at := hands.mug.find_child(MugLooks.GRIP, true, false) as Node3D
	assert_object(at).is_not_null()
	assert_vector(at.global_position).is_equal_approx(
		hands.grip.global_position, Vector3.ONE * 1e-4
	)
	assert_bool(at.global_basis.is_equal_approx(hands.grip.global_basis)).is_true()


## A mug held, still, then running, then hitting: `idle`, `run` and Punch play, the right fist at
## `fist` in each and the left closed.
func _assert_mug_clips(hands: FpHands, idle: String, run: String, fist: float) -> void:
	_play_for(hands, 0.2)
	_assert_mug_clip(hands, idle, fist)
	hands.update(5.0)
	_play_for(hands, FpHands.BLEND_S * 2.0)
	_assert_mug_clip(hands, run, fist)
	hands.play_hit()
	_play_for(hands, 0.15)
	_assert_mug_clip(hands, "Punch", fist)


func _assert_mug_clip(hands: FpHands, clip: String, fist: float) -> void:
	assert_str(hands.current_clip()).is_equal(clip)
	var arms := _arms(hands)
	var right := arms.find_blend_shape_by_name(&"fist")
	var left := arms.find_blend_shape_by_name(&"fist_L")
	assert_float(arms.get_blend_shape_value(right)).is_equal_approx(fist, 1e-3)
	assert_float(arms.get_blend_shape_value(left)).is_equal_approx(1.0, 1e-3)


func _arms(hands: FpHands) -> MeshInstance3D:
	var arms := hands.model.find_child("FPArms", true, false) as MeshInstance3D
	assert_object(arms).is_not_null()
	return arms


## Plays on for `seconds` in 60 Hz frames, then one empty step: a cross-fade's weight reaches the
## morphs one advance() late (Godot 4.7.2), and the empty step settles it.
func _play_for(hands: FpHands, seconds: float) -> void:
	var left := seconds
	while left > 1e-6:
		var step := minf(FRAME_S, left)
		hands.player.advance(step)
		left -= step
	hands.player.advance(0.0)


func _assert_fists(arms: MeshInstance3D, value: float) -> void:
	for target: StringName in FISTS:
		var index := arms.find_blend_shape_by_name(target)
		assert_int(index).is_not_equal(-1)
		assert_float(arms.get_blend_shape_value(index)).is_equal_approx(value, 1e-3)
