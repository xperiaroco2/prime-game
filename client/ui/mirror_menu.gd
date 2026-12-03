class_name MirrorMenu
extends Control
## The mirror's colour menu (#1394; GDD §3 "The mirror", in M8 only the colour), the plainest
## placeholder until #1395 builds the mirror's real menu and reflection: one Toy menu panel at the
## right with a swatch per body colour (BodyColours, in index order) and, since #1738, a row per
## look field, each row under a plain label (ROW_LABELS: English placeholders, the copy deck has
## no mirror key yet). It shows on the lobby screen while the own player holds a mirror place as the
## last MirrorPlaces told it (shown_for); the game frees the mouse under it (GameUi.frees_mouse) and
## a click on a swatch asks the host for that colour (`colour_chosen`, sent as SetProfile with the
## own name: profile_of). The own colour's swatch is pressed; the host's ProfileChanged moves it,
## nothing is predicted. E again at the place, or walking off it, gives the place up and hides it.

## A swatch was clicked: the own player asks for body colour `colour`.
signal colour_chosen(colour: int)
## A look button was clicked (#1738): the own player asks for `field` (`body`, `lips` or `detail`,
## PlayerLooks) to be `value`.
signal look_chosen(field: StringName, value: int)

## The look's fields and their rows' names (#1738), in their order under the colour.
const LOOK_ROWS: Dictionary[StringName, String] = {
	&"body": "Bodies", &"lips": "Lips", &"detail": "Details"
}
## Each row's label over it, by field (`colour` the skin; #1738, the engineer's word on #1763):
## placeholders in English until the UI deck has mirror keys.
const ROW_LABELS: Dictionary[StringName, String] = {
	&"colour": "Skin", &"body": "Body", &"lips": "Lips", &"detail": "Detail"
}
## The body type buttons' labels (placeholders: the deck has no mirror key yet, #1738).
const BODY_LABELS: PackedStringArray = ["A", "B"]

## The swatches, one per body colour, in index order.
var swatches: Array[Button] = []
var panel := PanelContainer.new()
var grid := GridContainer.new()
## The look's buttons by field (#1738): `body` A and B; `lips` and `detail` the art's own paint
## (PlayerLooks.OWN_PAINT, no dot) then a swatch per body colour (pick = index + 1).
var looks: Dictionary[StringName, Array] = {}
var rows := VBoxContainer.new()

## The picks asked while an ask waits for its answer (#1738), by SetProfile field (`colour`,
## `body`, `lips`, `detail`): each SetProfile carries the whole profile, so the next ask keeps them
## and a second click inside one round trip does not take back the first. The host answers every
## SetProfile that reaches core once and in order (ProfileChanged to everyone, or Rejected to the
## sender); with none waiting, or once the roster has every pick, the roster is the truth again
## and they go, as they do when the menu hides.
var asked: Dictionary[StringName, int] = {}
## The seqs of the session's asks sent and not yet answered, oldest first: kept while the menu
## hides (an answer still on its way counts against its own ask), new for each session (reset()).
## One the host drops over its budget (PeerBudget: no Rejected) stays until the roster has every
## pick.
var waiting: Array[int] = []

## The field of the last ask (sent(-1) takes its pick back).
var _last_field: StringName = &""

## The own colour drawn last, -1 before any.
var _colour := -1
## The own look drawn last, by field.
var _look: Dictionary[StringName, int] = {}


func _init() -> void:
	name = "MirrorMenu"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.name = "Panel"
	panel.theme_type_variation = &"ToyPanelMenu"
	grid.name = "Swatches"
	grid.theme_type_variation = &"ToyGridSwatch"
	grid.columns = 5
	rows.name = "Rows"
	rows.theme_type_variation = &"ToyColumnEight"
	panel.add_child(rows)
	rows.add_child(_row_label(&"colour"))
	rows.add_child(grid)
	for colour: int in BodyColours.HEXES.size():
		var swatch := UiParts.toggle("", _choose.bind(colour))
		swatch.name = "Swatch%d" % colour
		var dot := Panel.new()
		dot.name = "Dot"
		dot.theme_type_variation = &"ToyRosterDot"
		dot.self_modulate = BodyColours.of(colour)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UiParts.sized(dot)
		dot.set_anchors_preset(Control.PRESET_CENTER)
		dot.grow_horizontal = Control.GROW_DIRECTION_BOTH
		dot.grow_vertical = Control.GROW_DIRECTION_BOTH
		swatch.add_child(dot)
		UiParts.sized(swatch)
		grid.add_child(swatch)
		swatches.append(swatch)
	for field: StringName in LOOK_ROWS:
		_add_look_row(field)
	var raised := UiParts.raised(panel)
	raised.name = "Raised"
	raised.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	raised.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	raised.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(raised)
	visible = false


## Whether the menu shows on screen `now` for `model`'s own player: the lobby screen, in a phase
## whose own copy takes SetProfile from a player (not the countdown, where a click would be
## refused), holding a mirror place.
static func shown_for(model: ClientModel, now: GameFlow.Screen) -> bool:
	return (
		model != null
		and now == GameFlow.Screen.LOBBY
		and model.phase_spec() != null
		and model.phase_spec().senders_of(Intents.SET_PROFILE) != 0
		and model.mirror.place_of(model.own_peer) >= 0
	)


## The SetProfile fields that ask for `colour` and keep the own name and look (#1738) as the roster
## has them, each pick in `pending` (asked, not yet answered) over it.
static func profile_of(
	model: ClientModel, colour: int, pending: Dictionary[StringName, int] = {}
) -> Dictionary:
	return look_profile_of(model, &"colour", colour, pending)


## The SetProfile fields that ask for `field` (the colour or a look field, #1738) set to `value`,
## the own name and the other fields as the roster has them, each pick in `pending` over it.
static func look_profile_of(
	model: ClientModel, field: StringName, value: int, pending: Dictionary[StringName, int] = {}
) -> Dictionary:
	var own := ProfileLook.of(model, model.own_peer)
	var fields := {
		"name": own.name,
		"colour": own.colour,
		"body": own.body,
		"lips": own.lips,
		"detail": own.detail,
	}
	for key: StringName in pending:
		fields[String(key)] = pending[key]
	fields[String(field)] = value
	return fields


## The SetProfile fields of a click that asks for `field` = `value` (Game sends them and tells
## sent() its seq): the pick joins `asked`, and the earlier picks still unanswered ride along.
func ask(model: ClientModel, field: StringName, value: int) -> Dictionary:
	var fields := look_profile_of(model, field, value, asked)
	asked[field] = value
	_last_field = field
	return fields


## The ask just made went out as `seq` (ClientSession.send_intent; -1: it did not go, so nothing
## waits for it and its pick is taken back).
func sent(seq: int) -> void:
	if seq >= 0:
		waiting.append(seq)
		return
	asked.erase(_last_field)
	if waiting.is_empty():
		asked.clear()


## The session's event (Game passes each, after `model` folded it): the own ProfileChanged answers
## the oldest ask, a Rejected the ask of its seq; with none left waiting, or the roster holding
## every pick, the picks go.
func answer(event_name: StringName, fields: Dictionary, model: ClientModel) -> void:
	if waiting.is_empty():
		return
	if event_name == &"ProfileChanged" and (fields.get("peer", 0) as int) == model.own_peer:
		waiting.remove_at(0)
	elif event_name == &"Rejected":
		waiting.erase(fields.get("seq", -1) as int)
	else:
		return
	if waiting.is_empty() or _roster_has_every_pick(model):
		asked.clear()
		waiting.clear()


## A new session (Game._start_client): no ask of the last one waits or rides along.
func reset() -> void:
	asked.clear()
	waiting.clear()


func _roster_has_every_pick(model: ClientModel) -> bool:
	var own := ProfileLook.of(model, model.own_peer)
	var now := {&"colour": own.colour, &"body": own.body, &"lips": own.lips, &"detail": own.detail}
	for field: StringName in asked:
		if (now.get(field, -1) as int) != asked[field]:
			return false
	return true


## Shows or hides it for `model` on screen `now` and presses the own colour's swatch; as it opens,
## the mirror's sound plays (#1674, UiSounds' MIRROR_OPEN: the own player's alone).
func refresh(model: ClientModel, now: GameFlow.Screen) -> void:
	var was_shown := visible
	visible = shown_for(model, now)
	if not visible:
		asked.clear()
		return
	if not was_shown:
		UiSounds.cue(self, SfxSet.MIRROR_OPEN)
	_press_look(model)
	var colour := model.colour_of(model.own_peer)
	if colour == _colour:
		return
	_colour = colour
	for index: int in swatches.size():
		swatches[index].set_pressed_no_signal(index == colour)


## Presses the button of each look row that the own look has, on a change.
func _press_look(model: ClientModel) -> void:
	var own := ProfileLook.of(model, model.own_peer)
	var now: Dictionary[StringName, int] = {
		&"body": own.body, &"lips": own.lips, &"detail": own.detail
	}
	if now == _look:
		return
	_look = now
	for field: StringName in looks:
		var buttons: Array = looks[field]
		for index: int in buttons.size():
			(buttons[index] as Button).set_pressed_no_signal(index == (now[field] as int))


## A row of the buttons of `field` under the colour grid (#1738).
func _add_look_row(field: StringName) -> void:
	var row := GridContainer.new()
	row.name = LOOK_ROWS[field]
	row.theme_type_variation = &"ToyGridSwatch"
	var buttons: Array[Button] = []
	if field == &"body":
		row.columns = BODY_LABELS.size()
		for value: int in BODY_LABELS.size():
			var button := UiParts.toggle(BODY_LABELS[value], _choose_look.bind(field, value))
			button.name = "Body%d" % value
			UiParts.sized(button)
			row.add_child(button)
			buttons.append(button)
	else:
		row.columns = 6
		for value: int in PlayerLooks.SLOT_VALUES:
			var button := UiParts.toggle("", _choose_look.bind(field, value))
			button.name = "Pick%d" % value
			if value != PlayerLooks.OWN_PAINT:
				button.add_child(_dot(LookDress.slot_colour(value)))
			UiParts.sized(button)
			row.add_child(button)
			buttons.append(button)
	looks[field] = buttons
	rows.add_child(_row_label(field))
	rows.add_child(row)


## The label over the row of `field` (ROW_LABELS), in the plainest kicker the menu panels use.
static func _row_label(field: StringName) -> Label:
	var label := UiParts.styled_label(ROW_LABELS[field], &"ToyKicker")
	label.name = "%sLabel" % String(field).capitalize()
	return label


## A colour dot centred in a swatch.
static func _dot(colour: Color) -> Panel:
	var dot := Panel.new()
	dot.name = "Dot"
	dot.theme_type_variation = &"ToyRosterDot"
	dot.self_modulate = colour
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiParts.sized(dot)
	dot.set_anchors_preset(Control.PRESET_CENTER)
	dot.grow_horizontal = Control.GROW_DIRECTION_BOTH
	dot.grow_vertical = Control.GROW_DIRECTION_BOTH
	return dot


func _choose_look(field: StringName, value: int) -> void:
	# A toggle flips itself on a click; the host's answer decides which one stays pressed.
	var buttons: Array = looks.get(field, [])
	if value >= 0 and value < buttons.size():
		(buttons[value] as Button).set_pressed_no_signal(value == (_look.get(field, -1) as int))
	look_chosen.emit(field, value)


func _choose(colour: int) -> void:
	# A toggle flips itself on a click; the host's answer decides which one stays pressed.
	if colour >= 0 and colour < swatches.size():
		swatches[colour].set_pressed_no_signal(colour == _colour)
	colour_chosen.emit(colour)
