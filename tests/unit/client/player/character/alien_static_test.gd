extends GdUnitTestSuite
## The alien look's colour slots (client/player/character/alien_look/alien_static.gd, #1690):
## the client's port of the art's script (its credits entry) picks a player's colours as the art's
## slot_colours does: a skin as "#rrggbb", Color or [r, g, b], a lip colour picked or following
## the skin, the detail's switch as a bool or a number; and dress() puts the shipped look file's own
## skin on (art#450). Text, not Git LFS: it runs on CI.

const AlienDress := preload("res://client/player/character/alien_look/alien_dress.gd")
const AlienStatic := preload("res://client/player/character/alien_look/alien_static.gd")
const LOOK := "res://assets/characters/alien_chameleon/look/alien_chameleon_look.json"
const BASES := {
	"skin": Color(0.3, 0.6, 0.4),
	"lips": Color(0.5, 0.2, 0.2),
	"detail": Color(0.2, 0.3, 0.2),
	"front": Color(0.8, 0.85, 0.8),
	"gill_tips": Color(0.6, 0.3, 0.3),
}
const OWN_SKIN := Color(0.24, 0.44, 0.43)
const OWN_GAIN := 2.5


func test_no_pick_keeps_every_base() -> void:
	var u := AlienStatic.slot_colours(BASES, {})
	assert_that(u["skin_color"]).is_equal(BASES["skin"])
	assert_that(u["lip_color"]).is_equal(BASES["lips"])
	assert_that(u["detail_color"]).is_equal(BASES["detail"])
	assert_that(u["front_color"]).is_equal(BASES["front"])
	assert_float(u["detail_on"] as float).is_equal(0.0)
	assert_float(u["gill_mode"] as float).is_equal(1.0)


func test_picks_as_a_hex_string_a_list_and_a_number_take() -> void:
	var picks := {"skin": "#e39c8c", "lips": [0.6, 0.3, 0.3], "detail_on": 1}
	var u := AlienStatic.slot_colours(BASES, picks)
	assert_that(u["skin_color"]).is_equal(Color("#e39c8c"))
	assert_that(u["lip_color"]).is_equal(Color(0.6, 0.3, 0.3))
	assert_float(u["detail_on"] as float).is_equal(1.0)
	# The detail follows the picked skin as its paint does: off its base, and a Color.
	assert_bool(u["detail_color"] is Color).is_true()
	assert_that(u["detail_color"]).is_not_equal(BASES["detail"])
	assert_bool(u["front_color"] is Color).is_true()


func test_a_skin_alone_moves_the_lips_with_it() -> void:
	var u := AlienStatic.slot_colours(BASES, {"skin": Color(0.9, 0.5, 0.5)})
	assert_that(u["skin_color"]).is_equal(Color(0.9, 0.5, 0.5))
	assert_bool(u["lip_color"] is Color).is_true()
	assert_that(u["lip_color"]).is_not_equal(BASES["lips"])
	assert_that(u["lip_color"]).is_equal(
		AlienStatic.recolour(BASES["lips"] as Color, BASES["skin"] as Color, Color(0.9, 0.5, 0.5))
	)


## The look's own skin (art#450): worn, with its light_gain, while no skin colour is picked; the
## paint's base stays the recolour's base.
func test_no_pick_wears_the_look_s_own_skin() -> void:
	var mats := _materials()
	AlienStatic.set_own_skin(mats, OWN_SKIN, OWN_GAIN)
	for material: ShaderMaterial in mats:
		_assert_own_skin(material)
	# A detail picked alone leaves the own skin; the caller's picks stay as they were.
	var picks := {"lips": Color(0.6, 0.3, 0.3)}
	AlienStatic.set_colours(mats, picks)
	for material: ShaderMaterial in mats:
		_assert_own_skin(material)
		assert_that(material.get_shader_parameter(&"lip_color")).is_equal(picks["lips"])
	assert_bool(picks.has("skin")).is_false()


## A picked colour is exactly that colour, every uniform as on a look without its own skin; no pick
## again puts the own skin back.
func test_a_picked_skin_is_exact_over_the_own_skin() -> void:
	var picked := Color("#264df2")
	var plain := _materials()
	AlienStatic.set_skin(plain, picked)
	var mats := _materials()
	AlienStatic.set_own_skin(mats, OWN_SKIN, OWN_GAIN)
	AlienStatic.set_skin(mats, picked)
	for material: ShaderMaterial in mats:
		assert_that(material.get_shader_parameter(&"skin_color")).is_equal(picked)
		assert_float(material.get_shader_parameter(&"light_gain") as float).is_equal(1.0)
		for uniform: String in AlienStatic.slot_colours(BASES, {}):
			(
				assert_that(material.get_shader_parameter(uniform))
				. override_failure_message(uniform)
				. is_equal(plain[0].get_shader_parameter(uniform))
			)
	AlienStatic.set_colours(mats, {})
	for material: ShaderMaterial in mats:
		_assert_own_skin(material)


## dress() with the shipped look file (its text; the mask is Git LFS, a blank one here) on a head
## and a body: both wear the file's own skin and gain; without them, the paint's base as before.
func test_dress_puts_the_look_file_s_own_skin_on() -> void:
	var look: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LOOK))
	var rgb: Array = look["skin"]
	var own := Color(rgb[0] as float, rgb[1] as float, rgb[2] as float)
	var mask := ImageTexture.create_from_image(Image.create_empty(4, 4, false, Image.FORMAT_RGBA8))
	var mats := AlienDress.dress(_head_and_body(), look, mask)
	assert_int(mats.size()).is_equal(2)
	for material: ShaderMaterial in mats:
		assert_that(material.get_shader_parameter(&"skin_color")).is_equal(own)
		assert_float(material.get_shader_parameter(&"light_gain") as float).is_equal(
			look["light_gain"] as float
		)
	look.erase("skin")
	look.erase("light_gain")
	rgb = look["base_skin"]
	var base := Color(rgb[0] as float, rgb[1] as float, rgb[2] as float)
	mats = AlienDress.dress(_head_and_body(), look, mask)
	assert_int(mats.size()).is_equal(2)
	for material: ShaderMaterial in mats:
		assert_that(material.get_shader_parameter(&"skin_color")).is_equal(base)
		# Never set: the shader's own default, 1.
		assert_that(material.get_shader_parameter(&"light_gain")).is_null()


## A model with a head and a body surface named as the art names its skins.
func _head_and_body() -> Node3D:
	var model: Node3D = auto_free(Node3D.new())
	for suffix: String in [AlienStatic.SUFFIX, AlienStatic.BODY_SUFFIX]:
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		var material := StandardMaterial3D.new()
		material.resource_name = "test" + suffix
		box.material = material
		mesh.mesh = box
		model.add_child(mesh)
		mesh.owner = model
	return model


## The head's and the body's materials, as apply() and apply_body() leave their colours.
func _materials() -> Array[ShaderMaterial]:
	var mats: Array[ShaderMaterial] = []
	for i: int in 2:
		var material := ShaderMaterial.new()
		material.shader = AlienStatic.SHADER
		material.set_meta("colour_bases", BASES)
		mats.append(material)
	AlienStatic.set_colours(mats, {})
	return mats


func _assert_own_skin(material: ShaderMaterial) -> void:
	assert_that(material.get_shader_parameter(&"skin_color")).is_equal(OWN_SKIN)
	assert_that(material.get_shader_parameter(&"base_skin")).is_equal(BASES["skin"])
	assert_float(material.get_shader_parameter(&"light_gain") as float).is_equal(OWN_GAIN)
