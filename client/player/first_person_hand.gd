class_name FirstPersonHand
extends Node3D
## The own hand item in the first-person view (ARCHITECTURE §4.7, Hands; M4-8): a child of the
## local player's camera showing the item the own ClientModel says is in the own hand, by the same
## look as in the world (ItemView). A one-handed item sits low on the right; a two-handed
## one (the package) low in the middle, held with both hands. ItemViews tells it what to show; it
## reads nothing itself. The offsets are looks, placeholders until the art pass. The hand item is on
## PhotoLayers.LIVE_AVATAR, so a shot's picture never draws it beside the holder's puppet (#787).

## Where the item sits in the camera's space, in metres.
const ONE_HANDED := Vector3(0.28, -0.3, -0.55)
const TWO_HANDED := Vector3(0.0, -0.7, -1.0)
## The holder's close-up of its photo (#787): in front of the eye, turned to face it, larger. Looks,
## "not a decision".
const CLOSE := Vector3(0.0, -0.02, -0.34)
const CLOSE_SCALE := 2.2
## The card upright, its picture (the look's +Y face) towards the eye (+Z), its top up.
const CLOSE_TURN := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
## A strip just printed (#1397) slides up into the hand from this far below it, over the seconds
## begin_slide is given. A look, "not a decision".
const SLIDE_FROM := Vector3(0.0, -0.35, 0.05)

## The kinds another view draws in the hand (the first-person hands' crystal, #1587): one of them
## is still the kind shown (shown_kind), with no view of its own here.
var hidden_kinds: Array[StringName] = []

var _shown_kind: StringName = &""
var _shown_colour: Color
var _shown_id := -1
var _shown_parts := PackedStringArray()
var _picture: Texture2D
var _view: ItemView
## Whether the suit menu is open over the view (#1749): the item in the hand hides with the
## first-person hands (set_under_menu); the root's `visible` stays the viewfinder's and the
## pinball close-up's.
var _under_menu := false
var _two_handed := false
var _close := false
var _slide_left := 0.0
var _slide_seconds := 0.0


func _init() -> void:
	name = "FirstPersonHand"


func _ready() -> void:
	# Not in _init: Godot turns processing on again for a script with a _process.
	set_process(false)


## Shows an item of `kind` in `colour` (a package's circle colour), held with both hands when
## `two_handed`; an empty kind shows nothing. `id`, the item's, tells two photos of one kind apart
## (#787): another item rebuilds the view and drops the picture. `parts`: a plated burger's part
## kinds (#1101).
func show_item(
	kind: StringName, colour: Color, two_handed := false, id := -1, parts := PackedStringArray()
) -> void:
	if (
		kind == _shown_kind
		and colour == _shown_colour
		and id == _shown_id
		and parts == _shown_parts
	):
		return
	_shown_kind = kind
	_shown_colour = colour
	_shown_id = id
	_shown_parts = parts
	_picture = null
	_two_handed = two_handed
	_close = false
	_slide_left = 0.0
	set_process(false)
	if _view != null:
		_view.queue_free()
		_view = null
	if kind.is_empty() or hidden_kinds.has(kind):
		return
	_view = ItemView.make(-1, kind, colour, null, parts)
	_view.name = "HandItem"
	if _view.crystal() != null:
		# At the eye a crystal's light keeps the first-person hands' share (#1587, #1672): the
		# spectate hand shows it as the carrier's own screen does.
		_view.crystal().set_light_share(FpHands.LIGHT_SHARE)
	_hold()
	PhotoLayers.assign(_view, PhotoLayers.LIVE_AVATAR)
	_view.visible = not _under_menu
	add_child(_view)


## Hides the item in the hand while the suit menu is open (#1749), shows it again after.
func set_under_menu(on: bool) -> void:
	_under_menu = on
	if _view != null:
		_view.visible = not on


## The kind shown, or empty.
func shown_kind() -> StringName:
	return _shown_kind


## The item id shown (-1 for none, or one shown without its id).
func shown_id() -> int:
	return _shown_id


## Shows `texture` on a photo in the hand (#787: the shot's picture; null the grey blank), kept
## until another item is shown.
func set_picture(texture: Texture2D) -> void:
	_picture = texture
	if _view != null:
		_view.set_picture(texture)


## The hand item's view, or null.
func view() -> ItemView:
	return _view


## Holds the shown item up close, facing the eye (#787: the holder looks at its photo), or back
## in the hand; nothing with no item shown. Showing another item ends it.
func set_close(on: bool) -> void:
	_close = on and _view != null
	if _view != null:
		_hold()


func is_close() -> bool:
	return _close


## The shown item slides into the hand over `seconds` from SLIDE_FROM below it (#1397: the
## booth's strip, printed into the hand); nothing with no item shown. Showing another item ends it.
func begin_slide(seconds: float) -> void:
	if _view == null or seconds <= 0.0:
		return
	_slide_seconds = seconds
	_slide_left = seconds
	set_process(true)
	_hold()


## Whether a slide into the hand is running.
func is_sliding() -> bool:
	return _slide_left > 0.0


func _process(delta: float) -> void:
	_slide_left = maxf(_slide_left - delta, 0.0)
	if _slide_left <= 0.0:
		set_process(false)
	if _view != null:
		_hold()


func _hold() -> void:
	if _close:
		var factor := StripLooks.CLOSE_SCALE if StripLooks.has(_shown_kind) else CLOSE_SCALE
		_view.transform = Transform3D(CLOSE_TURN.scaled(Vector3.ONE * factor), CLOSE)
		return
	var at := TWO_HANDED if _two_handed else ONE_HANDED
	if _slide_left > 0.0:
		# Eased out: fast from the slot, settling into the hand.
		var left := _slide_left / _slide_seconds
		at += SLIDE_FROM * left * left
	_view.transform = Transform3D(Basis.IDENTITY, at)
