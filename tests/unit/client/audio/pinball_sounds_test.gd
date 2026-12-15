extends GdUnitTestSuite
## The pinball's sounds (#1674, #1761, client/audio/pinball_sounds.gd): from the own ClientPinball's
## public state alone, at the table's place: a flipper raised, a ball launched and lost, a new best;
## edges only within one game, so the first state seen, a new game and the same state told again (a
## join, ResetMatch) play nothing. Each moment its own sound (the decision page of #1741): its goal,
## else the body hit's kind; one cue of each id a frame; the spinner's turns ticked at most
## PinballFeel.SPIN_HZ a second, at most PinballFeel.MOST_SPINS behind; a score rising alone plays
## nothing.

const AT := Vector3(4, 1, -2)

var _pinball: ClientPinball
var _sounds: PinballSounds


func before_test() -> void:
	_pinball = ClientPinball.new()
	_sounds = PinballSounds.new()


func test_the_first_state_seen_only_seeds() -> void:
	_state({"left": true, "in_play": true, "score": 500, "best": 900})
	assert_array(_due()).is_empty()


func test_each_change_of_one_game_plays_its_sound_at_the_table() -> void:
	_state({})
	_due()
	_state({"left": true})
	assert_array(_due()).contains_exactly([SfxSet.PINBALL_FLIPPER])
	# Held, then released: no sound; the right one raised: one.
	_state({"left": true})
	assert_array(_due()).is_empty()
	_state({"right": true})
	assert_array(_due()).contains_exactly([SfxSet.PINBALL_FLIPPER])
	_state({"in_play": true})
	assert_array(_due()).contains_exactly([SfxSet.PINBALL_LAUNCH])
	# Points alone (each hit sounds from its moment, never from the score).
	_state({"in_play": true, "score": 100})
	assert_array(_due()).is_empty()
	# The ball lost: out of play with a ball fewer.
	_state({"score": 100, "balls_left": 2})
	assert_array(_due()).contains_exactly([SfxSet.PINBALL_DRAIN])
	_state({"score": 100, "balls_left": 2, "best": 100})
	assert_array(_due()).contains_exactly([SfxSet.PINBALL_BEST])
	_state({"right": true})
	var cues := _sounds.due(_pinball, AT)
	assert_that(cues[0]["position"]).is_equal(AT)


## A ball the save brings back keeps its count: no drain, its moment's beep, then its relaunch.
## The last ball's end (the game over, no balls left) is a drain.
func test_a_saved_ball_beeps_and_never_drains() -> void:
	_state({"in_play": true})
	_due()
	_state({"in_play": false})
	_sounds.hit(_moment({"saved": true, "target": ""}), &"")
	assert_array(_due()).contains_exactly([SfxSet.PINBALL_SAVE])
	_state({"in_play": true})
	assert_array(_due()).contains_exactly([SfxSet.PINBALL_LAUNCH])
	_state({"in_play": false, "balls_left": 0, "player": -1})
	assert_array(_due()).contains_exactly([SfxSet.PINBALL_DRAIN])


func test_a_new_game_and_a_state_told_again_play_nothing() -> void:
	_state({"in_play": true, "score": 300})
	_due()
	# The same state again (a join, ResetMatch).
	_state({"in_play": true, "score": 300})
	assert_array(_due()).is_empty()
	# A new game: its score starts again, its ball comes in with it.
	_state({"game": 2, "in_play": false, "score": 0})
	assert_array(_due()).is_empty()
	_state({"game": 3, "in_play": true, "score": 50})
	assert_array(_due()).is_empty()


func test_clear_forgets_the_state() -> void:
	_state({"best": 100})
	_due()
	_sounds.clear()
	_state({"best": 400})
	assert_array(_due()).is_empty()


func test_each_moment_plays_its_own_sound() -> void:
	var by_kind: Dictionary[StringName, StringName] = {
		&"pop": SfxSet.PINBALL_BUMPER,
		&"sling": SfxSet.PINBALL_SLING,
		&"drop": SfxSet.PINBALL_DROP,
		&"spinner": SfxSet.PINBALL_SPINNER,
		&"lane": SfxSet.PINBALL_LANE,
		&"orbit": SfxSet.PINBALL_ORBIT,
		&"dock": SfxSet.PINBALL_DOCK,
		&"gate": &"",
		&"": &"",
	}
	for kind: StringName in by_kind:
		assert_str(PinballSounds.sound_of(_moment(), kind)).override_failure_message(kind).is_equal(
			by_kind[kind]
		)
	assert_str(PinballSounds.sound_of(_moment({"lanes_done": true}), &"lane")).is_equal(
		SfxSet.PINBALL_LANES
	)
	# A combo is an orbit's whoosh.
	assert_str(PinballSounds.sound_of(_moment({"combo": true}), &"orbit")).is_equal(
		SfxSet.PINBALL_ORBIT
	)


func test_a_goal_s_sound_wins_over_the_body_s() -> void:
	assert_str(PinballSounds.sound_of(_moment({"skill": true}), &"lane")).is_equal(
		SfxSet.PINBALL_SKILL
	)
	(
		assert_str(PinballSounds.sound_of(_moment({"skill": true, "lanes_done": true}), &"lane"))
		. is_equal(SfxSet.PINBALL_SKILL)
	)
	(
		assert_str(PinballSounds.sound_of(_moment({"jackpot": true, "combo": true}), &"orbit"))
		. is_equal(SfxSet.PINBALL_JACKPOT)
	)
	assert_str(PinballSounds.sound_of(_moment({"multiball": true}), &"dock")).is_equal(
		SfxSet.PINBALL_MULTIBALL
	)
	assert_str(PinballSounds.sound_of(_moment({"saved": true}), &"")).is_equal(SfxSet.PINBALL_SAVE)


func test_the_moments_play_once_each_a_frame_at_the_table() -> void:
	_state({})
	_due()
	_sounds.hit(_moment(), &"pop")
	_sounds.hit(_moment(), &"sling")
	_sounds.hit(_moment(), &"pop")
	_sounds.hit(_moment(), &"gate")
	var cues := _sounds.due(_pinball, AT)
	assert_array(_ids(cues)).contains_exactly([SfxSet.PINBALL_BUMPER, SfxSet.PINBALL_SLING])
	assert_that(cues[0]["position"]).is_equal(AT)
	assert_array(_due()).is_empty()
	# A moment and a state edge in one frame: both.
	_sounds.hit(_moment(), &"orbit")
	_state({"left": true})
	assert_array(_due()).contains_exactly([SfxSet.PINBALL_FLIPPER, SfxSet.PINBALL_ORBIT])


func test_the_spinner_ticks_at_its_rate_and_never_far_behind() -> void:
	_state({})
	_due()
	_sounds.hit(_moment(), &"spinner", 10)
	var times: Array[float] = []
	var step := 1.0 / 60.0
	for frame in 120:
		if _sounds.due(_pinball, AT, step).size() > 0:
			times.append(frame * step)
	assert_int(times.size()).is_equal(PinballFeel.MOST_SPINS)
	assert_float(times[0]).is_equal(0.0)
	for i in range(1, times.size()):
		assert_float(times[i] - times[i - 1]).is_greater_equal(1.0 / PinballFeel.SPIN_HZ - 0.001)
	# One turn a moment, slower than the ticks' rate: each turn ticks.
	var played := 0
	for frame in 60:
		if frame % 6 == 0:
			_sounds.hit(_moment(), &"spinner")
		played += _sounds.due(_pinball, AT, step).size()
	assert_int(played).is_equal(10)


func test_clear_forgets_the_moments_not_played() -> void:
	_state({})
	_due()
	_sounds.hit(_moment(), &"pop")
	_sounds.hit(_moment(), &"spinner", 3)
	_sounds.clear()
	_state({})
	assert_array(_due()).is_empty()
	assert_array(_due()).is_empty()


func _moment(flags := {}) -> Dictionary:
	var fields := PinballMomentEvent.new().to_dict()
	fields.merge({"game": 1, "target": "t", "ball": 1, "points": 10}, true)
	fields.merge(flags, true)
	return fields


func _ids(cues: Array[Dictionary]) -> Array[StringName]:
	var ids: Array[StringName] = []
	for cue: Dictionary in cues:
		ids.append(cue["id"] as StringName)
	return ids


func _due() -> Array[StringName]:
	var ids: Array[StringName] = []
	for cue: Dictionary in _sounds.due(_pinball, AT):
		ids.append(cue["id"] as StringName)
	return ids


func _state(changed: Dictionary) -> void:
	# The whole state as the wire decodes it (PinballStateEvent's fields, #1753's goals at rest).
	var fields := PinballStateEvent.new().to_dict()
	fields.merge({"game": 1, "player": 2, "balls_left": 3}, true)
	fields.merge(changed, true)
	_pinball.fold(&"PinballState", fields)
