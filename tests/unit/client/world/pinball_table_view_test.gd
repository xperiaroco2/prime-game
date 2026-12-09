extends GdUnitTestSuite
## The pinball's table as the client draws it (#1400, ARCHITECTURE §4.7.63): a mesh per collision
## shape of the host's table scene and no physics body anywhere in the drawn tree; the flippers turn
## toward the held state at the host's speeds up to its swing, each its own way; each ball shows
## where it is put and a drop down hides (#1753); the look numbers are the host's spec's; the art's
## meshes in place of the greybox's, the flippers' under their pivots (#1702), and art made for
## another layout not worn (#1753); the inserts, the hit body's flash, the field's flash and dim
## and the score pops (#1760).

var _table: PinballTableView


func before_test() -> void:
	_table = auto_free(PinballTableView.new())
	# The greybox contract, whether the LFS art is here or not; the art: its own test.
	_table.dress = false
	assert_bool(_table.build()).is_true()


func test_the_drawn_table_holds_no_physics_body() -> void:
	assert_array(_table.find_children("*", "CollisionObject3D", true, false)).is_empty()
	assert_array(_table.find_children("*", "CollisionShape3D", true, false)).is_empty()


func test_every_shape_of_the_scene_is_a_mesh_and_each_flipper_a_pivot() -> void:
	var source := (load(PinballTableView.SCENE) as PackedScene).instantiate()
	var shapes := source.find_children("*", "CollisionShape3D", true, false).size()
	source.free()
	var meshes := _table.find_children("*", "MeshInstance3D", true, false).size()
	# One per shape, the playfield, the two balls, an insert's disc per marker (#1760) and the
	# field's flash and dim planes.
	var inserts := _table.insert_names().size()
	assert_int(meshes).is_equal(shapes + 1 + PinballTableView.MOST_BALLS + inserts + 2)
	for flipper: StringName in PinballTableView.FLIPPERS:
		var pivot := _table.get_node(NodePath(flipper)) as Node3D
		assert_object(pivot).is_not_null()
		assert_object(pivot.get_node(^"Mesh")).is_instanceof(MeshInstance3D)


func test_a_held_flipper_turns_at_the_host_s_speed_up_to_its_swing() -> void:
	_table.left = true
	_table.step(0.01)
	var turned := deg_to_rad(PinballTableView.SWING_DEG / PinballTableView.UP_S * 0.01)
	assert_float(_table.flipper_angle(0)).is_equal_approx(turned, 1e-5)
	assert_float(_table.flipper_angle(1)).is_zero()
	_table.step(1.0)
	assert_float(_table.flipper_angle(0)).is_equal_approx(
		deg_to_rad(PinballTableView.SWING_DEG), 1e-5
	)
	# Back down slower (#1753: 25 ms up, 80 ms down).
	_table.left = false
	_table.step(0.01)
	var back := deg_to_rad(PinballTableView.SWING_DEG * (1.0 - 0.01 / PinballTableView.DOWN_S))
	assert_float(_table.flipper_angle(0)).is_equal_approx(back, 1e-5)
	_table.step(1.0)
	assert_float(_table.flipper_angle(0)).is_zero()


func test_the_flippers_turn_the_host_s_ways() -> void:
	var source := (load(PinballTableView.SCENE) as PackedScene).instantiate()
	var rest_left := (source.get_node(^"FlipperLeft") as Node3D).transform
	var rest_right := (source.get_node(^"FlipperRight") as Node3D).transform
	source.free()
	_table.left = true
	_table.right = true
	_table.step(1.0)
	var swing := deg_to_rad(PinballTableView.SWING_DEG)
	var left := (_table.get_node(^"FlipperLeft") as Node3D).transform
	var right := (_table.get_node(^"FlipperRight") as Node3D).transform
	var want_left := rest_left * Transform3D(Basis(Vector3.UP, swing))
	var want_right := rest_right * Transform3D(Basis(Vector3.UP, -swing))
	assert_bool(left.is_equal_approx(want_left)).is_true()
	assert_bool(right.is_equal_approx(want_right)).is_true()
	_table.rest()
	assert_bool((_table.get_node(^"FlipperLeft") as Node3D).transform.is_equal_approx(rest_left))
	assert_bool(_table.ball.visible).is_false()


func test_the_ball_shows_where_it_is_put_and_hides_for_none() -> void:
	assert_bool(_table.ball.visible).is_false()
	_table.show_ball(Vector3(0.1, 0.03, -0.2))
	assert_bool(_table.ball.visible).is_true()
	assert_vector(_table.ball.position).is_equal(Vector3(0.1, 0.03, -0.2))
	_table.show_ball(null)
	assert_bool(_table.ball.visible).is_false()


## #1753: the multiball's two balls, each where it is put; the drops core/ has down are hidden.
func test_two_balls_show_and_the_drops_down_hide() -> void:
	_table.show_balls([Vector3(0.1, 0.02, -0.2), Vector3(-0.1, 0.02, 0.1)])
	assert_bool(_table.balls[0].visible).is_true()
	assert_bool(_table.balls[1].visible).is_true()
	assert_vector(_table.balls[1].position).is_equal(Vector3(-0.1, 0.02, 0.1))
	_table.show_balls([Vector3(0.1, 0.02, -0.2)])
	assert_bool(_table.balls[1].visible).is_false()
	var down: Array[StringName] = [&"drop_2"]
	_table.show_drops(down)
	assert_bool((_table.get_node(^"Drop2") as Node3D).visible).is_false()
	assert_bool((_table.get_node(^"Drop1") as Node3D).visible).is_true()
	_table.show_drops([] as Array[StringName])
	assert_bool((_table.get_node(^"Drop2") as Node3D).visible).is_true()


## #1753: art made for another layout (a mesh naming no body of the scene) is not worn: the grey
## table stands whole, so no part is drawn where the host has none.
func test_art_naming_a_body_the_scene_lacks_keeps_the_greybox() -> void:
	var table: PinballTableView = auto_free(PinballTableView.new())
	table.art = _art(
		{&"WallLeft": Vector3.ZERO, &"Kicker": Vector3.ONE, &"Playfield": Vector3.ZERO}
	)
	assert_bool(table.build()).is_true()
	var wall := table.get_node(^"WallLeft") as MeshInstance3D
	assert_object(wall.mesh as SphereMesh).is_null()
	assert_object(table.get_node_or_null(^"Kicker")).is_null()


## #1760: the scene's insert markers (the names the lights and the art card share) each drawn as
## a dark disc on the floor, every one in the chase's round.
func test_every_insert_of_the_scene_is_a_disc_on_the_floor() -> void:
	var names: Array[StringName] = []
	for group: Array in [["InsertLane", 3], ["InsertDrop", 3], ["InsertDock", 7]]:
		for i in group[1] as int:
			names.append(StringName("%s%d" % [group[0], i + 1]))
	for i in 4:
		names.append(StringName("InsertMultiplier%d" % (i + 1)))
	names.append_array([&"InsertOrbitLeft", &"InsertOrbitRight", &"InsertSave"])
	assert_array(_table.insert_names()).contains_exactly_in_any_order(names)
	assert_array(_table.lights.chase).contains_exactly_in_any_order(names)
	for insert_name in names:
		var disc := _table.insert_mesh(insert_name)
		assert_object(disc.mesh).is_instanceof(CylinderMesh)
		assert_float(disc.position.y).is_equal_approx(PinballTableView.INSERT_Y_M, 1e-6)
		assert_bool(_table.glowing(disc)).is_false()


## #1760: a target id several bodies share (the three pops, the two slings) names the one nearest
## the ball; no place: the first; an id no body has: none.
func test_a_shared_target_names_the_body_nearest_the_ball() -> void:
	var pop3 := (_table.get_node(^"Pop3") as Node3D).position
	assert_str(_table.body_for(&"pop", pop3 + Vector3(0.01, 0.0, 0.0))).is_equal("Pop3")
	assert_str(_table.body_for(&"pop", Vector3(0.06, 0.02, -0.29))).is_equal("Pop2")
	assert_str(_table.body_for(&"sling", Vector3(0.2, 0.02, 0.2))).is_equal("SlingRight")
	assert_str(_table.body_for(&"sling", Vector3(-0.2, 0.02, 0.2))).is_equal("SlingLeft")
	assert_str(_table.body_for(&"pop", null)).starts_with("Pop")
	assert_str(_table.body_for(&"nothing", Vector3.ZERO)).is_empty()
	assert_str(_table.kind_of(&"Pop1")).is_equal("pop")
	assert_str(_table.kind_of(&"WallLeft")).is_empty()


## #1760: show_lights draws the lights' state: a lit insert glows, a flashing body glows, a held
## flipper glows, the field's flash and dim show their opacity; all off again after.
func test_the_lights_are_drawn_on_the_inserts_bodies_flippers_and_field() -> void:
	var pinball := ClientPinball.new()
	pinball.game = 1
	pinball.player = 2
	pinball.in_play = true
	pinball.balls_left = 3
	pinball.lanes = 0b001
	pinball.left = true
	_table.lights.step(0.0, pinball)
	_table.lights.hit({"target": &"pop", "skill": true}, &"Pop1")
	_table.show_lights(pinball)
	var pop := _table.get_node(^"Pop1") as MeshInstance3D
	assert_bool(_table.glowing(pop)).is_true()
	assert_bool(_table.glowing(_table.get_node(^"Pop2") as MeshInstance3D)).is_false()
	assert_bool(_table.glowing(_table.insert_mesh(&"InsertLane2"))).is_true()
	var flipper := _table.get_node(^"FlipperLeft/Mesh") as MeshInstance3D
	assert_bool(_table.glowing(flipper)).is_true()
	assert_bool(_table.glowing(_table.get_node(^"FlipperRight/Mesh") as MeshInstance3D)).is_false()
	assert_float(_table.field_alpha().x).is_greater(0.0)
	_table.lights.step(PinballFeel.FIELD_FLASH_S, pinball)
	pinball.left = false
	_table.show_lights(pinball)
	assert_bool(_table.glowing(pop)).is_false()
	assert_bool(_table.glowing(flipper)).is_false()
	assert_bool(_table.glowing(_table.insert_mesh(&"InsertLane1"))).is_true()
	assert_bool(_table.glowing(_table.insert_mesh(&"InsertLane2"))).is_false()
	assert_float(_table.field_alpha().x).is_equal(0.0)
	assert_object(_table.insert_mesh(&"InsertLane1").material_overlay).is_not_null()
	assert_object(_table.insert_mesh(&"InsertLane2").material_overlay).is_null()


## #1760: a score pop "+points" over its body rises and fades for POP_S, then goes; at most
## MOST_POPS at once; none for no body or no points; rest() takes them away.
func test_a_score_pop_rises_over_its_body_and_goes() -> void:
	_table.pop_score(&"Pop2", 100)
	_table.pop_score(&"", 100)
	_table.pop_score(&"Pop1", 0)
	assert_int(_table.pops().size()).is_equal(1)
	var label := _table.pops()[0]
	assert_str(label.text).is_equal("+100")
	var body := (_table.get_node(^"Pop2") as Node3D).position
	assert_float(label.position.y).is_greater(body.y)
	var start := label.position.y
	_table.step(PinballFeel.POP_S * 0.5)
	assert_float(label.position.y).is_greater(start)
	_table.step(PinballFeel.POP_S * 0.6)
	assert_array(_table.pops()).is_empty()
	var bodies: Array[StringName] = []
	bodies.assign(_table._bodies.keys())
	assert_int(bodies.size()).is_greater(PinballFeel.MOST_POPS + 1)
	for i in PinballFeel.MOST_POPS + 2:
		_table.pop_score(bodies[i], 10 + i)
	assert_int(_table.pops().size()).is_equal(PinballFeel.MOST_POPS)
	assert_str(_table.pops()[0].text).is_equal("+12")
	_table.rest()
	assert_array(_table.pops()).is_empty()


## #1760: a body hit again while its pop still shows replaces that pop (two on one spot draw over
## each other unread); another body's pop stays.
func test_a_body_hit_again_replaces_its_pop() -> void:
	_table.pop_score(&"Pop1", 100)
	_table.pop_score(&"Pop2", 100)
	_table.step(PinballFeel.POP_S * 0.25)
	_table.pop_score(&"Pop1", 200)
	var texts: Array[String] = []
	for label in _table.pops():
		texts.append(label.text)
	assert_array(texts).contains_exactly(["+100", "+200"])
	var newest := _table.pops()[1]
	var body := (_table.get_node(^"Pop1") as Node3D).position
	assert_float(newest.position.y).is_equal_approx(body.y + PinballTableView.POP_UP_M, 0.0001)
	_table.rest()


func test_the_look_numbers_are_the_host_s_spec() -> void:
	# The client may not name server/ (E18); the test may: a retune of the spec fails here.
	var spec := load("res://levels/pinball/pinball_table_spec.tres") as PinballTableSpec
	assert_float(PinballTableView.SWING_DEG).is_equal(spec.flipper_swing_deg)
	assert_float(PinballTableView.UP_S).is_equal(spec.flipper_up_s)
	assert_float(PinballTableView.DOWN_S).is_equal(spec.flipper_down_s)
	assert_float(PinballTableView.BALL_RADIUS_M).is_equal(spec.ball_radius_m)


func test_the_table_scene_is_the_host_s() -> void:
	assert_str(PinballTableView.SCENE).is_equal(PinballTable.SCENE)


## #1702: the art's table (one mesh per body it names, the Playfield) is drawn in place of the
## greybox's: each art mesh at its place in the table's frame, a flipper's under its pivot (so it
## turns with it), the greybox meshes of each named body freed, the others kept.
func test_the_art_s_meshes_replace_the_greybox_s() -> void:
	var table: PinballTableView = auto_free(PinballTableView.new())
	table.art = _art(
		{
			&"WallLeft": Vector3(-0.3, 0.02, 0.1),
			&"FlipperLeft": Vector3(-0.1, 0.01, 0.5),
			&"Playfield": Vector3(0, -0.005, 0),
		}
	)
	assert_bool(table.build()).is_true()
	assert_int(table.find_children("WallLeft*", "MeshInstance3D", false, false).size()).is_equal(1)
	var wall := table.get_node(^"WallLeft") as MeshInstance3D
	assert_object(wall.mesh as SphereMesh).is_not_null()
	assert_vector(wall.position).is_equal_approx(Vector3(-0.3, 0.02, 0.1), Vector3.ONE * 1e-5)
	var pivot := table.get_node(NodePath(&"FlipperLeft")) as Node3D
	var flipper := pivot.get_node(^"FlipperLeft") as MeshInstance3D
	assert_object(flipper).is_not_null()
	assert_object(pivot.get_node_or_null(^"Mesh")).is_null()
	assert_vector((pivot.transform * flipper.transform).origin).is_equal_approx(
		Vector3(-0.1, 0.01, 0.5), Vector3.ONE * 1e-5
	)
	assert_object((table.get_node(^"Playfield") as MeshInstance3D).mesh as SphereMesh).is_not_null()
	# A body the art does not name keeps its greybox mesh.
	assert_object(table.get_node_or_null(^"WallRight")).is_not_null()
	# A collider under an art mesh (an import suffix) never comes into the drawn tree.
	assert_array(table.find_children("*", "CollisionObject3D", true, false)).is_empty()
	# The art flipper turns with its pivot.
	var before := (pivot.transform * flipper.transform).basis
	table.left = true
	table.step(1.0)
	assert_bool((pivot.transform * flipper.transform).basis.is_equal_approx(before)).is_false()


## An art scene of a SphereMesh per name at its place (WallLeft's with a StaticBody3D under it, as
## an import suffix would make).
func _art(places: Dictionary[StringName, Vector3]) -> PackedScene:
	var root := Node3D.new()
	for part: StringName in places:
		var mesh := MeshInstance3D.new()
		mesh.name = part
		mesh.mesh = SphereMesh.new()
		mesh.position = places[part]
		root.add_child(mesh)
		mesh.owner = root
		if part == &"WallLeft":
			var body := StaticBody3D.new()
			body.name = "WallLeftCol"
			mesh.add_child(body)
			body.owner = root
	var scene := PackedScene.new()
	scene.pack(root)
	root.free()
	return scene
