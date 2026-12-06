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


## #1788: the knife lies along the fist, the handle's middle on the hand point and the blade
## forward (-Z) past the thumb, its middle at the point's height; a mug hangs by its grip, the
## glass behind the fist; any other kind sits on the point.
func test_a_knife_and_a_mug_are_held_by_their_hold() -> void:
	var knife: ItemView = auto_free(ItemView.make(1, &"knife", Color.WHITE))
	var hold := knife.hand_hold()
	var length := ItemView.size_of(&"knife").z
	var back := hold * Vector3(0.0, 0.0, length * 0.5)
	var front := hold * Vector3(0.0, 0.0, -length * 0.5)
	assert_float(back.z).is_equal_approx(ItemView.KNIFE_HANDLE_M * 0.5, 1e-6)
	assert_float(front.z).is_less(-length * 0.5)
	var middle := hold * (Vector3.UP * (ItemView.size_of(&"knife").y * 0.5))
	assert_float(middle.y).is_equal_approx(0.0, 1e-6)
	var mug: ItemView = auto_free(ItemView.make(2, &"mug", Color.WHITE))
	var grip := mug.hand_hold() * MugLooks.grip_of(mug.look())
	assert_vector(grip.origin).is_equal_approx(Vector3.ZERO, Vector3.ONE * 1e-5)
	assert_vector(grip.basis.y).is_equal_approx(Vector3.UP, Vector3.ONE * 1e-5)
	# The grip's -Z runs from the handle to the glass: behind the fist (+Z).
	assert_float((grip.basis * Vector3.FORWARD).z).is_greater(0.9)
	var other: ItemView = auto_free(ItemView.make(3, &"wrench", Color.WHITE))
	assert_that(other.hand_hold()).is_equal(Transform3D.IDENTITY)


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
