extends GdUnitTestSuite
## The M8 floors sound their own footsteps (#1746, the engineer's (a); ARCHITECTURE §4.7.43): every
## floor body of the station's hall is metal; on the clearing map, the ship's decks, grates and ramp
## (the art ship's Pieces and the estate ship's Hull) and the dead's hall are metal and the landing
## pad (the map's Ground) is soft. FootstepSurface.of reads a collider's tag or its nearest
## ancestor's, so the scenes are read as loaded, no tree or ray needed.

const LOBBY_HALL := "res://levels/lobby/lobby_hall.tscn"
const CLEARING := "res://levels/clearing/clearing.tscn"


func test_the_station_halls_floors_are_metal() -> void:
	var hall: Node = auto_free((load(LOBBY_HALL) as PackedScene).instantiate())
	var floors := _bodies(hall.get_node(^"Hall"))
	assert_array(floors).is_not_empty()
	for body: Node in floors:
		(
			assert_str(String(FootstepSurface.of(body)))
			. override_failure_message(str(hall.get_path_to(body)))
			. is_equal("metal")
		)


func test_on_the_clearing_the_ship_and_the_hall_are_metal_and_the_pad_soft() -> void:
	var clearing: Node = auto_free((load(CLEARING) as PackedScene).instantiate())
	var metal: Array[Node] = _bodies(clearing.get_node(^"Ship/Art/Pieces"))
	assert_int(metal.size()).is_greater(10)
	metal.append(clearing.get_node(^"Ship/Hull"))
	metal.append(clearing.get_node(^"DeadHall/Floor"))
	for body: Node in metal:
		(
			assert_str(String(FootstepSurface.of(body)))
			. override_failure_message(str(clearing.get_path_to(body)))
			. is_equal("metal")
		)
	assert_str(String(FootstepSurface.of(clearing.get_node(^"Ground")))).is_equal("soft")


## Every StaticBody3D under `root`.
func _bodies(root: Node) -> Array[Node]:
	var found: Array[Node] = []
	found.assign(root.find_children("*", "StaticBody3D", true, false))
	return found
