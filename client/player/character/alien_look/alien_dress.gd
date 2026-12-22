extends RefCounted
## The alien's approved static look (art #196) on a game package's character (art #393): reads the
## package's `<id>_look.json` and puts alien_static.gdshader on the GLB's `*_static_skin` (the head)
## and `*_body_skin` (the body) surfaces, exactly as the review pages' shots (look_shots.gd) do.
## The client's port of the package's `look/alien_dress.gd` (art#398, #1690): `assets/` holds data
## only (ARCHITECTURE §11.1), so the look's two scripts live here, typed for `check`, wrapped for
## `lint`, their preloads made absolute; its shaders, JSON and mask stay in the package's `look/`.
##   const AlienDress = preload("res://client/player/character/alien_look/alien_dress.gd")
##   var mats := AlienDress.dress_from(model, "res://assets/characters/<id>/look/<id>_look.json")
##   AlienDress.AlienStatic.set_skin(mats, Color("e98a8c"))  # a player's skin colour (sRGB)
## The look file holds the mask's file name (beside it; imported lossless, its .import shipped), the
## base skin (sRGB), the constant maps that stand in for the sidecar maps lost with D: ([r, g, b,
## a]: a 4 x 4 texture) and the shader's "alive" levers. Optional (art#450): the look's own "skin"
## (sRGB), worn while no skin colour is picked, with its "light_gain"; "base_skin" stays the paint's
## median, the recolour's base. Not ported: the package's optional colour slots of body B ("accent",
## "gill", "bases"), which the chameleon's file has none of.

const AlienStatic = preload("res://client/player/character/alien_look/alien_static.gd")


## Reads the look file and dresses model; returns the head's and the body's ShaderMaterials (empty
## on a failure, with the error pushed).
static func dress_from(model: Node, look_path: String) -> Array[ShaderMaterial]:
	var text := FileAccess.get_file_as_string(look_path)
	var look: Variant = JSON.parse_string(text)
	if not (look is Dictionary):
		push_error("alien_dress: cannot read %s" % look_path)
		return []
	var mask := load(look_path.get_base_dir().path_join(str(look["mask"]))) as Texture2D
	if mask == null:
		push_error("alien_dress: no mask %s beside %s" % [look["mask"], look_path])
		return []
	return dress(model, look as Dictionary, mask)


## The look on model's surfaces: the head (`*_static_skin`) first, then the body (`*_body_skin`)
## with the head's material and colour slots.
static func dress(model: Node, look: Dictionary, mask: Texture2D) -> Array[ShaderMaterial]:
	var mats: Array[ShaderMaterial] = AlienStatic.apply(
		model, mask, _col(look["base_skin"] as Array), _const_tex(look["detail"] as Array)
	)
	if mats.is_empty():
		push_error("alien_dress: no *_static_skin surface under %s" % model.name)
		return mats
	mats.append_array(
		AlienStatic.apply_body(
			model,
			mats[0],
			_const_tex(look["body_mask"] as Array),
			null,
			_const_tex(look["body_detail"] as Array)
		)
	)
	var params: Dictionary = look["params"]
	for sm: ShaderMaterial in mats:
		for k: String in params:
			sm.set_shader_parameter(k, params[k])
	if look.has("skin"):  # the look's own skin, darker than the build's paint (art#450)
		AlienStatic.set_own_skin(
			mats, _col(look["skin"] as Array), look.get("light_gain", 1.0) as float
		)
	return mats


static func _col(a: Array) -> Color:
	return Color(a[0] as float, a[1] as float, a[2] as float)


## A constant map: a 4 x 4 texture of one value ([r, g, b(, a)], data, not colour).
static func _const_tex(c: Array) -> Texture2D:
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(
		Color(c[0] as float, c[1] as float, c[2] as float, (c[3] as float) if c.size() > 3 else 1.0)
	)
	return ImageTexture.create_from_image(img)
