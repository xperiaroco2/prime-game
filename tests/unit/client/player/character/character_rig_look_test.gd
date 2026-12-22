extends GdUnitTestSuite
## CharacterRig's look colours (#1738): the player's colour is the skin; set_details puts the lips
## and the detail on the look's colour slots (AlienStatic.set_colours), a later set_tint keeps them,
## and the art's own paint again (alpha 0) leaves the slots to follow the skin (set_skin). On a
## look material built here (the art's shader, text: it runs on CI), not on the Git LFS art.

const AlienStatic := preload("res://client/player/character/alien_look/alien_static.gd")
const BASES := {
	"skin": Color(0.3, 0.6, 0.4),
	"lips": Color(0.5, 0.2, 0.2),
	"detail": Color(0.2, 0.3, 0.2),
	"front": Color(0.8, 0.85, 0.8),
	"gill_tips": Color(0.6, 0.3, 0.3),
	"gill_whole": Color(0.6, 0.3, 0.3),
}
const TINT := Color(0.9, 0.5, 0.5)
const LIPS := Color(0.1, 0.2, 0.9)
const DETAIL := Color(0.8, 0.8, 0.1)
const OWN_PAINT := Color(0.0, 0.0, 0.0, 0.0)


## A rig whose look is one skin material of the art's shader with BASES, as AlienStatic.apply
## leaves it (every slot on its base).
func _rig() -> Array:
	var skin := ShaderMaterial.new()
	skin.shader = AlienStatic.SHADER
	skin.set_meta("colour_bases", BASES)
	var skins: Array[ShaderMaterial] = [skin]
	AlienStatic.set_colours(skins, {})
	var rig: CharacterRig = auto_free(CharacterRig.new())
	rig._skins = skins
	return [rig, skin]


func _uniform(skin: ShaderMaterial, uniform: StringName) -> Variant:
	return skin.get_shader_parameter(uniform)


func test_the_details_take_their_slots_and_the_tint_the_skin() -> void:
	var made := _rig()
	var rig: CharacterRig = made[0]
	var skin: ShaderMaterial = made[1]
	rig.set_tint(TINT)
	rig.set_details(LIPS, OWN_PAINT)
	assert_that(_uniform(skin, &"skin_color")).is_equal(TINT)
	assert_that(_uniform(skin, &"lip_color")).is_equal(LIPS)
	assert_float(_uniform(skin, &"detail_on") as float).is_equal(0.0)
	rig.set_details(LIPS, DETAIL)
	assert_that(_uniform(skin, &"detail_color")).is_equal(DETAIL)
	assert_float(_uniform(skin, &"detail_on") as float).is_equal(1.0)


func test_a_new_tint_keeps_the_details() -> void:
	var made := _rig()
	var rig: CharacterRig = made[0]
	var skin: ShaderMaterial = made[1]
	rig.set_details(LIPS, DETAIL)
	rig.set_tint(TINT)
	assert_that(_uniform(skin, &"skin_color")).is_equal(TINT)
	assert_that(_uniform(skin, &"lip_color")).is_equal(LIPS)
	assert_that(_uniform(skin, &"detail_color")).is_equal(DETAIL)


## Back to the art's own paint: the lips follow the skin again, as with no detail ever picked.
func test_the_own_paint_again_follows_the_skin() -> void:
	var made := _rig()
	var rig: CharacterRig = made[0]
	var skin: ShaderMaterial = made[1]
	rig.set_tint(TINT)
	rig.set_details(LIPS, DETAIL)
	rig.set_details(OWN_PAINT, OWN_PAINT)
	assert_dict(rig.details()).is_empty()
	var follows := AlienStatic.recolour(BASES["lips"] as Color, BASES["skin"] as Color, TINT)
	assert_that(_uniform(skin, &"skin_color")).is_equal(TINT)
	assert_that(_uniform(skin, &"lip_color")).is_equal(follows)
	assert_float(_uniform(skin, &"detail_on") as float).is_equal(0.0)


## A look with its own skin (art#450): the white tint wears it, a player's colour is exactly that
## colour, and white puts the own skin back.
func test_a_white_tint_wears_the_look_s_own_skin() -> void:
	var made := _rig()
	var rig: CharacterRig = made[0]
	var skin: ShaderMaterial = made[1]
	var own := Color(0.24, 0.44, 0.43)
	AlienStatic.set_own_skin(rig._skins, own, 2.5)
	rig.set_tint(TINT)
	assert_that(_uniform(skin, &"skin_color")).is_equal(TINT)
	assert_float(_uniform(skin, &"light_gain") as float).is_equal(1.0)
	rig.set_tint(Color.WHITE)
	assert_that(_uniform(skin, &"skin_color")).is_equal(own)
	assert_float(_uniform(skin, &"light_gain") as float).is_equal(2.5)
	rig.set_details(LIPS, OWN_PAINT)
	assert_that(_uniform(skin, &"skin_color")).is_equal(own)
	assert_that(_uniform(skin, &"lip_color")).is_equal(LIPS)
