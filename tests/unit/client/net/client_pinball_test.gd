extends GdUnitTestSuite


## ClientPinball through ClientModel (#1398, E25): a PinballState is folded whole; clear_match
## (LoadMatch, entering the lobby) forgets the game and keeps the lobby's best score and its name.
## The snapshot's balls (#1399, #1753): a newer snapshot's balls replace the last, one without balls
## takes them away, an older or equal tick changes nothing, clear_match forgets them.
func test_the_snapshots_balls_are_folded_by_tick() -> void:
	var model := ClientModel.new(FixturePinball.mode())
	var place := Vector3(0.25, 0, -0.5)
	var two := [{"ball": 3, "at": place}, {"ball": 4, "at": Vector3.ONE}]
	model.fold_snapshot({"tick": 5, "balls": two, "avatars": {}})
	assert_dict(model.pinball.balls).is_equal({3: place, 4: Vector3.ONE})
	assert_int(model.pinball.ball_tick).is_equal(5)
	model.fold_snapshot({"tick": 4, "balls": [{"ball": 9, "at": place}], "avatars": {}})
	model.fold_snapshot({"tick": 5, "avatars": {}})
	assert_dict(model.pinball.balls).is_equal({3: place, 4: Vector3.ONE})
	model.fold_snapshot({"tick": 6, "avatars": {}})
	assert_dict(model.pinball.balls).is_empty()
	model.fold_snapshot({"tick": 7, "balls": two, "avatars": {}})
	model.clear_match()
	assert_dict(model.pinball.balls).is_empty()
	assert_int(model.pinball.ball_tick).is_equal(0)


## The goals' state (#1753) is folded with the rest and clear_match forgets it.
func test_the_goals_state_is_folded_and_cleared() -> void:
	var model := ClientModel.new(FixturePinball.mode())
	var state := PinballStateEvent.new()
	state.game = 1
	state.player = 2
	state.lanes = 0b101
	state.skill_lane = 1
	state.drops = 0b011
	state.dock_lit = true
	state.multiplier = 3
	state.saving = true
	state.multiball = true
	state.bonus = 900
	model.fold(&"PinballState", state.to_dict())
	var pinball := model.pinball
	assert_int(pinball.lanes).is_equal(0b101)
	assert_int(pinball.skill_lane).is_equal(1)
	assert_int(pinball.drops).is_equal(0b011)
	assert_bool(pinball.dock_lit).is_true()
	assert_int(pinball.multiplier).is_equal(3)
	assert_bool(pinball.saving).is_true()
	assert_bool(pinball.multiball).is_true()
	assert_int(pinball.bonus).is_equal(900)
	model.clear_match()
	assert_int(pinball.lanes).is_equal(0)
	assert_int(pinball.skill_lane).is_equal(-1)
	assert_int(pinball.drops).is_equal(0)
	assert_bool(pinball.dock_lit).is_false()
	assert_int(pinball.multiplier).is_equal(1)
	assert_bool(pinball.saving).is_false()
	assert_bool(pinball.multiball).is_false()
	assert_int(pinball.bonus).is_equal(0)


## #1760: each PinballMoment is kept as decoded with a running count; a view reads those past its
## last count; past MOST_MOMENTS only the newest are kept; clear_match drops them, keeps the count.
func test_the_moments_are_kept_with_a_running_count() -> void:
	var model := ClientModel.new(FixturePinball.mode())
	var hit := PinballMomentEvent.new()
	hit.game = 1
	hit.target = &"bumper"
	hit.ball = 2
	hit.points = 100
	model.fold(&"PinballMoment", hit.to_dict())
	assert_int(model.pinball.moment_count).is_equal(1)
	assert_array(model.pinball.moments_since(0)).is_equal([hit.to_dict()])
	assert_array(model.pinball.moments_since(1)).is_empty()
	for i in ClientPinball.MOST_MOMENTS + 3:
		hit.points = i
		model.fold(&"PinballMoment", hit.to_dict())
	var seen := model.pinball.moments_since(1)
	assert_int(seen.size()).is_equal(ClientPinball.MOST_MOMENTS)
	assert_int(seen.back()["points"]).is_equal(ClientPinball.MOST_MOMENTS + 2)
	assert_int(model.pinball.moments_since(model.pinball.moment_count - 2).size()).is_equal(2)
	# A moment changes nothing of the state.
	assert_int(model.pinball.score).is_equal(0)
	model.clear_match()
	assert_array(model.pinball.moments_since(0)).is_empty()
	assert_int(model.pinball.moment_count).is_equal(ClientPinball.MOST_MOMENTS + 4)
