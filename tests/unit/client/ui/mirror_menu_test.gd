extends GdUnitTestSuite
## The mirror's colour menu (#1394, the placeholder until #1395): it shows on the lobby screen only
## while the own player holds a mirror place in a phase that takes SetProfile (the lobby, not the
## countdown); a swatch per body colour; the own colour's swatch is pressed, from the host's
## ProfileChanged only (a click predicts nothing); a click asks for that colour with the own name
## kept; GameUi hides it, and gives the mouse back, on any screen but the lobby's. Since #1738 it
## has a row per look field (the body type A and B; the lips and the detail: the art's own paint,
## then a swatch per body colour): the own look pressed from ProfileChanged only, a click asking
## for that field with the rest of the own profile kept (look_profile_of).

const OWN := 2


func _model() -> ClientModel:
	var model := ClientModel.new(FixtureMirror.mode())
	model.own_peer = OWN
	model.fold(&"PhaseChanged", {"phase": &"lobby", "end_tick": -1})
	model.fold(&"PlayerJoined", {"peer": OWN, "name": "Olena", "spot": Vector3.ZERO, "colour": 1})
	model.fold(&"PlayerJoined", {"peer": 3, "name": "Dima", "spot": Vector3.ZERO, "colour": 2})
	return model


func test_it_shows_on_the_lobby_screen_while_the_own_player_holds_a_place() -> void:
	var model := _model()
	assert_bool(MirrorMenu.shown_for(model, GameFlow.Screen.LOBBY)).is_false()
	model.fold(&"MirrorPlaces", _places([4], [3]))
	assert_bool(MirrorMenu.shown_for(model, GameFlow.Screen.LOBBY)).is_false()
	model.fold(&"MirrorPlaces", _places([4, 5], [3, OWN]))
	assert_bool(MirrorMenu.shown_for(model, GameFlow.Screen.LOBBY)).is_true()
	assert_bool(MirrorMenu.shown_for(model, GameFlow.Screen.ROUND)).is_false()
	assert_bool(MirrorMenu.shown_for(null, GameFlow.Screen.LOBBY)).is_false()


## The countdown keeps the places (MirrorTicks) but takes no SetProfile: no menu whose clicks would
## all be refused.
func test_the_countdown_hides_it() -> void:
	var model := _model()
	model.fold(&"MirrorPlaces", _places([5], [OWN]))
	model.fold(&"PhaseChanged", {"phase": &"countdown", "end_tick": 100})
	assert_bool(MirrorMenu.shown_for(model, GameFlow.Screen.LOBBY)).is_false()


func test_a_swatch_per_body_colour_and_the_own_one_pressed() -> void:
	var model := _model()
	model.fold(&"MirrorPlaces", _places([5], [OWN]))
	var menu: MirrorMenu = auto_free(MirrorMenu.new())
	menu.refresh(model, GameFlow.Screen.LOBBY)
	assert_bool(menu.visible).is_true()
	assert_int(menu.swatches.size()).is_equal(BodyColours.HEXES.size())
	for index: int in menu.swatches.size():
		assert_bool(menu.swatches[index].button_pressed).is_equal(index == 1)
	model.fold(&"ProfileChanged", {"peer": OWN, "name": "Olena", "colour": 6})
	menu.refresh(model, GameFlow.Screen.LOBBY)
	for index: int in menu.swatches.size():
		assert_bool(menu.swatches[index].button_pressed).is_equal(index == 6)
	model.fold(&"MirrorPlaces", _places([], []))
	menu.refresh(model, GameFlow.Screen.LOBBY)
	assert_bool(menu.visible).is_false()


## Opening plays the mirror's sound (#1674), once per opening, on the own client alone.
func test_opening_plays_the_mirrors_sound_once() -> void:
	var model := _model()
	var menu: MirrorMenu = auto_free(MirrorMenu.new())
	add_child(menu)
	UiSounds.cues.clear()
	menu.refresh(model, GameFlow.Screen.LOBBY)
	assert_array(UiSounds.cues).is_empty()
	model.fold(&"MirrorPlaces", _places([5], [OWN]))
	menu.refresh(model, GameFlow.Screen.LOBBY)
	menu.refresh(model, GameFlow.Screen.LOBBY)
	assert_array(UiSounds.cues).contains_exactly([SfxSet.MIRROR_OPEN])
	model.fold(&"MirrorPlaces", _places([], []))
	menu.refresh(model, GameFlow.Screen.LOBBY)
	model.fold(&"MirrorPlaces", _places([5], [OWN]))
	menu.refresh(model, GameFlow.Screen.LOBBY)
	assert_array(UiSounds.cues).contains_exactly([SfxSet.MIRROR_OPEN, SfxSet.MIRROR_OPEN])


## A click on a toggle flips it before `pressed`: the menu sets it back, the host decides.
func test_a_click_asks_for_the_colour_and_predicts_nothing() -> void:
	var model := _model()
	model.fold(&"MirrorPlaces", _places([5], [OWN]))
	var menu: MirrorMenu = auto_free(MirrorMenu.new())
	menu.refresh(model, GameFlow.Screen.LOBBY)
	var chosen: Array[int] = []
	menu.colour_chosen.connect(func(colour: int) -> void: chosen.append(colour))
	_click(menu.swatches[4])
	assert_array(chosen).is_equal([4])
	assert_bool(menu.swatches[4].button_pressed).is_false()
	assert_bool(menu.swatches[1].button_pressed).is_true()
	# The own swatch clicked again stays pressed.
	_click(menu.swatches[1])
	assert_array(chosen).is_equal([4, 1])
	assert_bool(menu.swatches[1].button_pressed).is_true()
	assert_dict(MirrorMenu.profile_of(model, 4)).is_equal(
		{"name": "Olena", "colour": 4, "body": 0, "lips": 0, "detail": 0}
	)


## The code review of #1394: a leave (the main menu), or the match's screens, hide the menu and free
## no mouse any more, with one mirror_toggled(false).
func test_game_ui_hides_it_off_the_lobby_screen_and_gives_the_mouse_back() -> void:
	var model := _model()
	model.fold(&"MirrorPlaces", _places([5], [OWN]))
	var ui: GameUi = auto_free(GameUi.new())
	ui.show_screen(GameFlow.Screen.LOBBY)
	var toggled: Array[bool] = []
	ui.mirror_toggled.connect(func(on: bool) -> void: toggled.append(on))
	ui.refresh(model, FixtureMirror.mode(), 0, false)
	assert_bool(ui.mirror.visible).is_true()
	assert_bool(ui.frees_mouse()).is_true()
	ui.show_screen(GameFlow.Screen.MENU)
	assert_bool(ui.mirror.visible).is_false()
	assert_bool(ui.frees_mouse()).is_false()
	assert_array(toggled).is_equal([true, false])


## What a mouse click does to a toggle button: it flips, then `pressed` fires.
static func _click(button: Button) -> void:
	button.set_pressed_no_signal(not button.button_pressed)
	button.pressed.emit()


## A MirrorPlaces' fields as the wire decodes them.
static func _places(stations: Array[int], peers: Array[int]) -> Dictionary:
	return MirrorPlacesEvent.new(PackedInt32Array(stations), PackedInt32Array(peers)).to_dict()


## #1738: the look rows: the own look's buttons pressed, from the host's ProfileChanged only; a
## click asks for that field and predicts nothing; the SetProfile keeps the own name, colour and
## the other look fields.
func test_the_look_rows_press_the_own_look_and_a_click_asks_for_that_field() -> void:
	var model := _model()
	model.fold(&"MirrorPlaces", _places([5], [OWN]))
	var menu: MirrorMenu = auto_free(MirrorMenu.new())
	assert_array(menu.looks[&"body"]).has_size(PlayerLooks.BODIES)
	assert_array(menu.looks[&"lips"]).has_size(PlayerLooks.SLOT_VALUES)
	assert_array(menu.looks[&"detail"]).has_size(PlayerLooks.SLOT_VALUES)
	menu.refresh(model, GameFlow.Screen.LOBBY)
	assert_bool((menu.looks[&"body"][0] as Button).button_pressed).is_true()
	assert_bool((menu.looks[&"lips"][0] as Button).button_pressed).is_true()
	var chosen: Array[Array] = []
	menu.look_chosen.connect(
		func(field: StringName, value: int) -> void: chosen.append([field, value])
	)
	_click(menu.looks[&"body"][1] as Button)
	assert_array(chosen).is_equal([[&"body", 1]])
	# Predicted nothing: A stays pressed until the host says otherwise.
	assert_bool((menu.looks[&"body"][1] as Button).button_pressed).is_false()
	assert_bool((menu.looks[&"body"][0] as Button).button_pressed).is_true()
	model.fold(
		&"ProfileChanged",
		{"peer": OWN, "name": "Olena", "colour": 1, "body": 1, "lips": 4, "detail": 0}
	)
	menu.refresh(model, GameFlow.Screen.LOBBY)
	assert_bool((menu.looks[&"body"][1] as Button).button_pressed).is_true()
	assert_bool((menu.looks[&"lips"][4] as Button).button_pressed).is_true()
	assert_dict(MirrorMenu.look_profile_of(model, &"detail", 7)).is_equal(
		{"name": "Olena", "colour": 1, "body": 1, "lips": 4, "detail": 7}
	)


## #1738: two clicks inside one round trip: the second ask keeps the first pick (each SetProfile
## carries the whole profile, so the roster's old value would take it back). The host answers each
## ask once, in order (the own ProfileChanged, or a Rejected of its seq); with none waiting the
## roster is the truth again.
func test_a_second_click_before_the_answer_keeps_the_first_pick() -> void:
	var model := _model()
	model.fold(&"MirrorPlaces", _places([5], [OWN]))
	var menu: MirrorMenu = auto_free(MirrorMenu.new())
	menu.refresh(model, GameFlow.Screen.LOBBY)
	assert_dict(menu.ask(model, &"lips", 4)).is_equal(
		{"name": "Olena", "colour": 1, "body": 0, "lips": 4, "detail": 0}
	)
	menu.sent(10)
	assert_dict(menu.ask(model, &"colour", 6)).is_equal(
		{"name": "Olena", "colour": 6, "body": 0, "lips": 4, "detail": 0}
	)
	menu.sent(11)
	assert_dict(menu.ask(model, &"detail", 7)).is_equal(
		{"name": "Olena", "colour": 6, "body": 0, "lips": 4, "detail": 7}
	)
	menu.sent(12)
	# Another peer's change answers nothing; the own answers the oldest ask.
	var dima := {"peer": 3, "name": "Dima", "colour": 2}
	model.fold(&"ProfileChanged", dima)
	menu.answer(&"ProfileChanged", dima, model)
	_answer(menu, model, {"colour": 1, "lips": 4, "detail": 0})
	assert_array(menu.waiting).is_equal([11, 12])
	# The colour was taken: the host gave the first free one; the detail is refused.
	_answer(menu, model, {"colour": 0, "lips": 4, "detail": 0})
	assert_dict(menu.asked).has_size(3)
	menu.answer(&"Rejected", {"seq": 12, "reason": &"not_at_mirror"}, model)
	assert_array(menu.waiting).is_empty()
	assert_dict(menu.asked).is_empty()
	assert_dict(menu.ask(model, &"body", 1)).is_equal(
		{"name": "Olena", "colour": 0, "body": 1, "lips": 4, "detail": 0}
	)
	# An ask that did not go waits for nothing and takes its pick back.
	menu.sent(-1)
	assert_dict(menu.asked).is_empty()
	assert_array(menu.waiting).is_empty()


## #1738, the review of the asks in flight: off the place the menu forgets the picks but not the
## asks on their way, so an answer to an ask of before still counts against its own; an ask the
## host never answers (dropped over its budget) waits only until the roster has every pick; a new
## session forgets both.
func test_an_answer_counts_against_its_own_ask_across_a_hide() -> void:
	var model := _model()
	model.fold(&"MirrorPlaces", _places([5], [OWN]))
	var menu: MirrorMenu = auto_free(MirrorMenu.new())
	menu.refresh(model, GameFlow.Screen.LOBBY)
	menu.ask(model, &"lips", 4)
	menu.sent(13)
	model.fold(&"MirrorPlaces", _places([5], [3]))
	menu.refresh(model, GameFlow.Screen.LOBBY)
	assert_dict(menu.asked).is_empty()
	assert_array(menu.waiting).is_equal([13])
	model.fold(&"MirrorPlaces", _places([5], [OWN]))
	menu.refresh(model, GameFlow.Screen.LOBBY)
	menu.ask(model, &"detail", 7)
	menu.sent(14)
	menu.ask(model, &"body", 1)
	menu.sent(15)
	# 13's answer: 14 and 15 still on their way, their picks kept.
	_answer(menu, model, {"lips": 4})
	assert_array(menu.waiting).is_equal([14, 15])
	assert_dict(menu.asked).is_equal({&"detail": 7, &"body": 1})
	# 14 is dropped unanswered; 15's answer carries 14's pick too: the roster has every pick.
	_answer(menu, model, {"lips": 4, "detail": 7, "body": 1})
	assert_array(menu.waiting).is_empty()
	assert_dict(menu.asked).is_empty()
	menu.ask(model, &"lips", 2)
	menu.sent(16)
	menu.reset()
	assert_dict(menu.asked).is_empty()
	assert_array(menu.waiting).is_empty()


## The own ProfileChanged with `look` over the own profile, folded and passed to the menu.
func _answer(menu: MirrorMenu, model: ClientModel, look: Dictionary) -> void:
	var own := ProfileLook.of(model, OWN)
	var fields := {
		"peer": OWN,
		"name": own.name,
		"colour": own.colour,
		"body": own.body,
		"lips": own.lips,
		"detail": own.detail,
	}
	fields.merge(look, true)
	model.fold(&"ProfileChanged", fields)
	menu.answer(&"ProfileChanged", fields, model)


## #1738, the engineer's word on #1763: each row has its label over it, in order: Skin over the
## colour grid, then Body, Lips and Detail over the look rows.
func test_each_row_has_its_label_over_it() -> void:
	var menu: MirrorMenu = auto_free(MirrorMenu.new())
	var shown: Array[String] = []
	var kinds: Array[String] = []
	for child: Node in menu.rows.get_children():
		kinds.append(child.get_class())
		if child is Label:
			shown.append((child as Label).text)
	assert_array(shown).contains_exactly(["Skin", "Body", "Lips", "Detail"])
	assert_array(kinds).contains_exactly(
		[
			"Label",
			"GridContainer",
			"Label",
			"GridContainer",
			"Label",
			"GridContainer",
			"Label",
			"GridContainer"
		]
	)
	for child: Node in menu.rows.get_children():
		if child is Label:
			assert_str(String((child as Label).theme_type_variation)).is_equal("ToyKicker")
