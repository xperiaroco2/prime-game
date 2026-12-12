extends GdUnitTestSuite
## The pinball machine's display (#1400, ARCHITECTURE §4.7.63): the best score and its owner's
## name in the owner's roster colour (neutral for an owner gone or a name two members share), the
## game's big score in the middle and its balls and multiplier below while one is on, the deck
## keys' captions (raw until the deck has them), re-texted when the best is beaten; an event's text
## takes the middle for PinballFeel.TEXT_S (#1760).

var _display: PinballDisplay
var _model: ClientModel


func before_test() -> void:
	TranslationServer.set_locale("en")
	_display = auto_free(PinballDisplay.new())
	_model = ClientModel.new(FixturePinball.mode())
	_model.own_peer = 1
	_member(1, "Ana", 3)
	_member(2, "Bo", 5)


func after_test() -> void:
	TranslationServer.set_locale("en")


func test_the_best_and_its_owner_in_the_owner_s_colour() -> void:
	_model.pinball.best = 1200
	_model.pinball.best_name = "Bo"
	_display.show_state(_model)
	assert_str(_display.best.text).is_equal("%s 1200" % tr(&"pinball.best"))
	assert_str(_display.owner_name.text).is_equal("Bo")
	assert_object(_display.owner_name.modulate).is_equal(BodyColours.of(5))
	assert_bool(_display.game.visible).is_false()
	assert_bool(_display.score.visible).is_false()


## #1752 (the engineer's (a)): before any best the top line is the deck's "No record yet", never
## "Best 0", and a first best replaces it with the caption and the number.
func test_no_best_yet_reads_no_record_not_best_0() -> void:
	_display.show_state(_model)
	assert_str(_display.best.text).is_equal(tr(&"pinball.no_best"))
	assert_str(_display.best.text).not_contains("0")
	assert_str(_display.owner_name.text).is_empty()
	_model.pinball.best = 50
	_model.pinball.best_name = "Ana"
	_display.show_state(_model)
	assert_str(_display.best.text).is_equal("%s 50" % tr(&"pinball.best"))


## The deck has the no-best line in both languages, as its own words (no raw key, no number).
func test_the_no_best_line_has_deck_words_in_both_languages() -> void:
	var texts: Array[String] = []
	for locale: String in [Languages.ENGLISH, Languages.UKRAINIAN]:
		TranslationServer.set_locale(locale)
		# The display itself re-texts on the language (its shown state holds the locale).
		_display.show_state(_model)
		var text := _display.best.text
		assert_str(text).is_equal(PinballDisplay.best_text(0))
		assert_str(text).is_not_equal("pinball.no_best")
		assert_str(text).is_not_empty()
		assert_str(text).not_contains("0")
		texts.append(text)
	assert_str(texts[1]).is_not_equal(texts[0])


## #1721: every line lies on the art cabinet's screen (PinballDisplay.SCREEN_M, centred on the
## Display marker), nothing over the trim under it: the worst case, a seven-digit best, a long
## wide name and a long game line, each drawn within the screen's rect.
func test_every_line_lies_inside_the_cabinet_s_screen() -> void:
	add_child(_display)
	_member(3, "WWWWWWWWWWWWWWWW", 2)
	# The worst case, and (#1752) a fresh lobby's no-best line in both languages.
	var cases: Array[Array] = [
		[9999999, Languages.ENGLISH], [0, Languages.ENGLISH], [0, Languages.UKRAINIAN]
	]
	for each: Array in cases:
		TranslationServer.set_locale(each[1] as String)
		var best: int = each[0]
		_model.pinball.best = best
		_model.pinball.best_name = "WWWWWWWWWWWWWWWW" if best > 0 else ""
		_model.pinball.player = 1
		_model.pinball.in_play = true
		_model.pinball.score = 9999999
		_model.pinball.balls_left = 3
		_display.show_state(_model)
		await get_tree().process_frame
		_check_fit(str(each))


func _check_fit(case: String) -> void:
	var inner := PinballDisplay.inner_screen()
	# Inside the screen's margin: the trim stays clear.
	var screen := Rect2(-PinballDisplay.SCREEN_M * 0.5, PinballDisplay.SCREEN_M)
	assert_bool(screen.grow(-PinballDisplay.SCREEN_MARGIN_M + 0.0001).encloses(inner)).is_true()
	var lines: Array[Label3D] = [_display.best, _display.owner_name, _display.score, _display.game]
	for i in lines.size():
		var line := lines[i]
		var row := _display.row_of(i)
		(
			assert_bool(inner.grow(0.0001).encloses(row))
			. override_failure_message("%s %s" % [case, line.name])
			. is_true()
		)
		if i > 0:
			# Top to bottom, no two rows overlapping.
			assert_float(row.end.y).is_less_equal(_display.row_of(i - 1).position.y + 0.0001)
		# No best: no owner's name, so its line draws nothing (#1752).
		if line.text.is_empty():
			continue
		var box := line.transform * line.get_aabb()
		var drawn := Rect2(box.position.x, box.position.y, box.size.x, box.size.y)
		(
			assert_float(drawn.size.x)
			. override_failure_message("%s %s draws nothing" % [case, line.name])
			. is_greater(0.0)
		)
		(
			assert_bool(row.grow(0.001).encloses(drawn))
			. override_failure_message("%s %s %s leaves its row %s" % [case, line.name, drawn, row])
			. is_true()
		)
		# Drawn smaller than the shared size only to fit its width: then it fills the row's width.
		if line.pixel_size < _display.shared_pixel - 1e-7:
			(
				assert_float(drawn.size.x)
				. override_failure_message(
					"%s %s shrunk but does not fill its row" % [case, line.name]
				)
				. is_equal_approx(row.size.x, row.size.x * 0.03)
			)


## #1721: an everyday game keeps the lines' sizes in ratio, in both languages: all four draw at
## the one shared pixel size (none shrunk for its width), so the score's line (#1760) is the
## largest, then the best's and the owner's, the game's the smallest.
func test_an_everyday_game_keeps_the_sizes_in_ratio() -> void:
	add_child(_display)
	_model.pinball.best = 120
	_model.pinball.best_name = "Bo"
	_model.pinball.player = 1
	_model.pinball.in_play = true
	_model.pinball.score = 12340
	_model.pinball.balls_left = 3
	for locale: String in ["en", Languages.UKRAINIAN]:
		TranslationServer.set_locale(locale)
		_display.show_state(_model)
		await get_tree().process_frame
		var shared := _display.shared_pixel
		assert_float(shared).is_greater(0.0)
		assert_float(shared).is_less_equal(PinballDisplay.PIXEL_M)
		for line: Label3D in [_display.best, _display.owner_name, _display.score, _display.game]:
			(
				assert_float(line.pixel_size)
				. override_failure_message("%s (%s): %s" % [line.name, locale, line.text])
				. is_equal_approx(shared, 1e-7)
			)
	var tall := func(line: Label3D) -> float: return line.get_aabb().size.y
	assert_float(tall.call(_display.score) as float).is_greater(tall.call(_display.best) as float)
	assert_float(tall.call(_display.best) as float).is_greater(
		tall.call(_display.owner_name) as float
	)
	assert_float(tall.call(_display.owner_name) as float).is_greater(
		tall.call(_display.game) as float
	)


## #1721, the engineer's (a): the lines draw in the game's UI font and colours (the UI pack's, the
## shared theme's): the best in its display style, the owner and the game in its line style, light
## on the dark screen with no outline; the owner's name keeps the owner's colour.
func test_the_lines_wear_the_ui_pack_s_font_and_colours() -> void:
	var theme := GameUi.THEME
	# The looks are the UI pack's own: a missing variation would fall back to the theme's default
	# font and a stock colour on both sides of the asserts below.
	for look: StringName in [PinballDisplay.BEST_LOOK, PinballDisplay.LINE_LOOK]:
		assert_bool(theme.has_font(&"font", look)).override_failure_message(look).is_true()
		assert_bool(theme.has_color(&"font_color", look)).override_failure_message(look).is_true()
	if not PinballDisplay.has_ui_fonts():
		# CI's Git LFS stand-in fonts map no character: the engine's fallback draws instead.
		for line: Label3D in [_display.best, _display.owner_name, _display.game]:
			assert_object(line.font).is_same(ThemeDB.fallback_font)
	else:
		assert_object(_display.best.font).is_not_same(_display.game.font)
		assert_object(_display.best.font).is_same(theme.get_font(&"font", PinballDisplay.BEST_LOOK))
		assert_object(_display.score.font).is_same(_display.best.font)
	for line: Label3D in [_display.best, _display.score]:
		assert_object(line.modulate).is_equal(
			theme.get_color(&"font_color", PinballDisplay.BEST_LOOK)
		)
	for line: Label3D in [_display.owner_name, _display.game]:
		if PinballDisplay.has_ui_fonts():
			assert_object(line.font).is_same(theme.get_font(&"font", PinballDisplay.LINE_LOOK))
	assert_object(_display.game.modulate).is_equal(
		theme.get_color(&"font_color", PinballDisplay.LINE_LOOK)
	)
	assert_object(PinballDisplay.neutral()).is_equal(
		theme.get_color(&"font_color", PinballDisplay.LINE_LOOK)
	)
	for line: Label3D in [_display.best, _display.owner_name, _display.score, _display.game]:
		assert_int(line.outline_size).override_failure_message(line.name).is_equal(0)


func test_an_owner_gone_or_a_shared_name_is_neutral() -> void:
	_model.pinball.best = 300
	_model.pinball.best_name = "Cy"
	_display.show_state(_model)
	assert_str(_display.owner_name.text).is_equal("Cy")
	assert_object(_display.owner_name.modulate).is_equal(PinballDisplay.neutral())
	_member(3, "Ana", 7)
	_model.pinball.best_name = "Ana"
	_display.show_state(_model)
	assert_object(_display.owner_name.modulate).is_equal(PinballDisplay.neutral())


func test_a_new_best_re_texts_the_display() -> void:
	_model.pinball.best = 300
	_model.pinball.best_name = "Ana"
	_display.show_state(_model)
	_model.pinball.best = 450
	_model.pinball.best_name = "Bo"
	_display.show_state(_model)
	assert_str(_display.best.text).ends_with(" 450")
	assert_str(_display.owner_name.text).is_equal("Bo")
	assert_object(_display.owner_name.modulate).is_equal(BodyColours.of(5))


## #1760: the score big in the middle, the balls left and the multiplier below it.
func test_a_game_on_shows_its_score_balls_left_and_multiplier() -> void:
	_model.pinball.player = 1
	_model.pinball.in_play = true
	_model.pinball.score = 70
	_model.pinball.balls_left = 2
	_model.pinball.multiplier = 1
	_display.show_state(_model)
	assert_bool(_display.score.visible).is_true()
	assert_str(_display.score.text).is_equal("70")
	assert_bool(_display.game.visible).is_true()
	assert_str(_display.game.text).is_equal("%s 2   ×1" % tr(&"pinball.balls"))
	_model.pinball.clear_match()
	_display.show_state(_model)
	assert_bool(_display.game.visible).is_false()
	assert_bool(_display.score.visible).is_false()


func test_a_seated_player_s_score_shows_before_the_launch_and_between_balls() -> void:
	_model.pinball.player = 1
	_model.pinball.in_play = false
	_model.pinball.balls_left = 3
	_display.show_state(_model)
	assert_bool(_display.game.visible).is_true()
	# Nobody seated and no ball: the line is hidden.
	_model.pinball.player = -1
	_display.show_state(_model)
	assert_bool(_display.game.visible).is_false()


func test_the_captions_are_deck_keys_shown_raw_until_the_deck_has_them() -> void:
	# A best of 1 (0 reads pinball.no_best since #1752): the caption, then the number after it.
	_model.pinball.best = 1
	_display.show_state(_model)
	assert_str(_display.best.text).starts_with(tr(&"pinball.best"))
	assert_str(_display.best.text).ends_with(" 1")
	assert_bool(_display.best.auto_translate_mode == Node.AUTO_TRANSLATE_MODE_DISABLED).is_true()


func test_no_model_shows_nothing() -> void:
	_display.show_state(null)
	assert_bool(_display.visible).is_false()


## #1760: a moment's text takes the middle for PinballFeel.TEXT_S, then the score is back; the
## multiball's launch wins over the rest, the skill shot and the jackpot carry their points.
func test_a_moment_s_text_takes_the_middle_for_its_seconds() -> void:
	var rules := PinballRules.new()
	rules.skill_points = 5000
	rules.jackpot_points = 10000
	_display.rules = rules
	_model.pinball.player = 1
	_model.pinball.in_play = true
	_model.pinball.score = 70
	_display.show_state(_model)
	_display.show_moment({"skill": true})
	_display.show_state(_model)
	assert_str(_display.score.text).is_equal("%s +5000" % tr(&"pinball.skill_shot"))
	_display._process(PinballFeel.TEXT_S + 0.01)
	_display.show_state(_model)
	assert_str(_display.score.text).is_equal("70")
	var texts := {
		{"jackpot": true}: "%s 10000" % tr(&"pinball.jackpot"),
		{"multiball": true, "jackpot": true}: tr(&"pinball.multiball"),
		{"combo": true}: tr(&"pinball.combo"),
		{"saved": true}: tr(&"pinball.saved"),
		{"target": &"pop"}: "",
	}
	for moment: Dictionary in texts:
		assert_str(PinballDisplay.moment_text(moment, rules)).is_equal(texts[moment] as String)
	# A plain hit leaves the score showing.
	_display.show_moment({"target": &"pop"})
	_display.show_state(_model)
	assert_str(_display.score.text).is_equal("70")


## #1760: from the state, the multiplier's rise shows "×N" and a ball's end counts its bonus up
## over PinballFeel.BONUS_COUNT_S; a new game's state starts no text.
func test_the_multiplier_s_rise_and_the_bonus_count_show_from_the_state() -> void:
	_model.pinball.game = 4
	_model.pinball.player = 1
	_model.pinball.in_play = true
	_model.pinball.balls_left = 3
	_display.show_state(_model)
	_model.pinball.multiplier = 3
	_display.show_state(_model)
	assert_str(_display.score.text).is_equal("×3")
	_display._process(PinballFeel.TEXT_S + 0.01)
	_model.pinball.in_play = false
	_model.pinball.balls_left = 2
	# The host adds the ball's bonus to the score in the same state.
	_model.pinball.bonus = 900
	_model.pinball.score = 900
	_display.show_state(_model)
	assert_str(_display.score.text).is_equal("%s 0" % tr(&"pinball.bonus"))
	_display._process(PinballFeel.BONUS_COUNT_S * 0.5)
	_display.show_state(_model)
	assert_str(_display.score.text).is_equal("%s 450" % tr(&"pinball.bonus"))
	_display._process(PinballFeel.BONUS_COUNT_S * 0.5)
	_display.show_state(_model)
	assert_str(_display.score.text).is_equal("%s 900" % tr(&"pinball.bonus"))
	_display._process(PinballFeel.TEXT_S)
	_display.show_state(_model)
	assert_str(_display.score.text).is_equal("900")
	_model.pinball.game = 5
	_model.pinball.multiplier = 5
	_display.show_state(_model)
	assert_str(_display.score.text).is_equal("900")


## A game ended mid-ball (the player walked away) keeps the last ball's bonus in the state but adds
## nothing to the score: no bonus count, the score stays.
func test_a_game_left_mid_ball_counts_no_old_bonus() -> void:
	_model.pinball.game = 4
	_model.pinball.player = 1
	_model.pinball.in_play = true
	_model.pinball.balls_left = 2
	_model.pinball.score = 1500
	_model.pinball.bonus = 900
	_display.show_state(_model)
	_model.pinball.player = -1
	_model.pinball.in_play = false
	_display.show_state(_model)
	assert_str(_display.event_now()).is_empty()


func _member(peer: int, member_name: String, colour: int) -> void:
	var member := ClientModel.Member.new()
	member.name = member_name
	member.colour = colour
	_model.roster[peer] = member
