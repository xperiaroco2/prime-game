extends GdUnitTestSuite
## LookDress (#1738): a detail slot's pick draws transparent for the art's own paint, else a body
## colour; a body type with no character set wears the fallback.


func test_a_slot_draws_the_art_s_own_paint_or_a_body_colour() -> void:
	assert_float(LookDress.slot_colour(PlayerLooks.OWN_PAINT).a).is_equal(0.0)
	assert_object(LookDress.slot_colour(5)).is_equal(BodyColours.of(4))


func test_a_body_type_with_no_set_wears_the_fallback() -> void:
	var member := ClientModel.Member.new()
	member.body = PlayerLooks.BODY_B
	var none: Array[CharacterSet] = []
	assert_object(LookDress.character_for(member, none, null)).is_null()
