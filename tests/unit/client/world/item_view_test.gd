extends GdUnitTestSuite
## ItemView's crystal kinds (#1672): the crystal model's size for the aim and the sight point, and
## the labelled box only where the model is missing (CI's Git LFS stand-in; the model itself:
## ship_device_looks_test.gd, in the nightly lfs job). Its hold in a hand (#1788).


func test_the_crystal_kinds_take_the_crystal_s_size() -> void:
	for kind: StringName in ItemView.CRYSTAL_CHARGE:
		assert_bool(ItemView.size_of(kind).is_equal_approx(ItemView.CRYSTAL_SIZE)).is_true()
		var centre := ItemView.centre_of(kind, Vector3.ZERO)
		assert_float(centre.y).is_equal_approx(ItemView.CRYSTAL_SIZE.y * 0.5, 1e-6)
	# A kind with no look of its own keeps the unknown box's size (the mug has its own since #1678).
	assert_bool(ItemView.size_of(&"wrench").is_equal_approx(ItemView.UNKNOWN_SIZE)).is_true()


## #1788: the knife's handle middle sits at KNIFE_AT in the fist and its blade points along the
## fist's hollow, toward the index; a mug hangs by its grip at MUG_AT, upright, the glass behind
## and out (+X); any other kind sits on the point. Only the knife turns the wrist.
func test_a_knife_and_a_mug_are_held_by_their_hold() -> void:
	var knife: ItemView = auto_free(ItemView.make(1, &"knife", Color.WHITE))
	var hold := knife.hand_hold()
	var size := ItemView.size_of(&"knife")
	var handle := Vector3(0.0, size.y * 0.5, size.z * 0.5 - ItemView.KNIFE_HANDLE_M * 0.5)
	assert_vector(hold * handle).is_equal_approx(ItemView.KNIFE_AT, Vector3.ONE * 1e-6)
	var blade := hold.basis * Vector3.FORWARD
	assert_float(rad_to_deg(blade.angle_to(ItemView.FIST_HOLLOW))).is_less(1.0)
	# The tip, the look's front, lies past the handle's middle by the knife's length less the
	# handle's half.
	var tip := hold * Vector3(0.0, size.y * 0.5, -size.z * 0.5)
	var reach := tip.distance_to(ItemView.KNIFE_AT)
	assert_float(reach).is_equal_approx(size.z - ItemView.KNIFE_HANDLE_M * 0.5, 1e-6)
	var mug: ItemView = auto_free(ItemView.make(2, &"mug", Color.WHITE))
	var grip := mug.hand_hold() * MugLooks.grip_of(mug.look())
	assert_vector(grip.origin).is_equal_approx(ItemView.MUG_AT, Vector3.ONE * 1e-5)
	assert_vector(grip.basis.y).is_equal_approx(Vector3.UP, Vector3.ONE * 1e-5)
	# The grip's -Z runs from the handle to the glass: behind (+Z) and out (+X).
	var glass := grip.basis * Vector3.FORWARD
	assert_float(glass.z).is_greater(0.8)
	assert_float(glass.x).is_greater(0.4)
	var other: ItemView = auto_free(ItemView.make(3, &"wrench", Color.WHITE))
	assert_that(other.hand_hold()).is_equal(Transform3D.IDENTITY)
	assert_bool(knife.grips()).is_true()
	assert_bool(mug.grips()).is_true()
	assert_bool(other.grips()).is_false()
	assert_int(knife.wrist()).is_equal(CharacterRig.Wrist.BLADE)
	assert_int(mug.wrist()).is_equal(CharacterRig.Wrist.UPRIGHT)
	assert_int(other.wrist()).is_equal(CharacterRig.Wrist.CLIPS)


func test_a_crystal_is_its_model_or_else_the_labelled_box() -> void:
	for kind: StringName in ItemView.CRYSTAL_CHARGE:
		var view: ItemView = auto_free(ItemView.make(3, kind, Color.WHITE))
		var label := view.look().find_child("Label", true, false)
		if view.crystal() == null:
			# No model here: the kind still shows, as any kind the client has no look for.
			assert_object(label).is_not_null()
			assert_object(view.look().find_child("Box", true, false)).is_not_null()
		else:
			assert_object(label).is_null()
			assert_object(view.crystal().node().get_parent()).is_same(view.look())
