class_name SuitPlate
extends PanelContainer
## The own suit's plate (the UI handoff's s07 `Suit`, #489): ToyPlate > `Rows`: `Title`, `Health`
## and `Stamina`, each a caption (150 px) and ten pips (ToyPips), the health caption turning to the
## alert style while its pips are alarmed. The round's HUD has it in `Vitals`, and the lobby's HUD
## too since #1731 (the engineer's (a): a hit in the lobby shows), so the two cannot drift apart.
## It draws only the own fractions it is given: the own health (the own SelfStatus) and the own
## predicted stamina, never another player's.

## A row's caption width, px at the 1920x1080 base (the handoff).
const CAPTION_WIDTH := 150

var health_box := HBoxContainer.new()
var health_label := UiParts.styled_label("hud.health", &"ToyHudCaption")
var health := ToyPips.new(ToyPips.HEALTH, ToyPips.HEALTH_ALARM)
var stamina_box := HBoxContainer.new()
var stamina := ToyPips.new(ToyPips.STAMINA)


func _init() -> void:
	name = "Suit"
	theme_type_variation = &"ToyPlate"
	size_flags_vertical = Control.SIZE_SHRINK_END
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	rows.theme_type_variation = &"ToyColumnEight"
	add_child(rows)
	var title := UiParts.styled_label("hud.suit", &"ToyKicker")
	title.name = "Title"
	title.uppercase = true
	rows.add_child(title)
	_pips_row(rows, health_box, "Health", health_label, health)
	var stamina_label := UiParts.styled_label("hud.stamina", &"ToyHudCaption")
	_pips_row(rows, stamina_box, "Stamina", stamina_label, stamina)


## Shows the own health and stamina, each a fraction 0..1.
func show_bars(health_fraction: float, stamina_fraction: float) -> void:
	health.set_fraction(health_fraction)
	health_label.theme_type_variation = (
		&"ToyTextAlertOnLight" if health.alarmed() else &"ToyHudCaption"
	)
	stamina.set_fraction(stamina_fraction)


## A pips row `box` named `box_name` in `rows`: its caption `label` and its pips.
static func _pips_row(
	rows: VBoxContainer, box: HBoxContainer, box_name: String, label: Label, pips: ToyPips
) -> void:
	box.name = box_name
	box.theme_type_variation = &"ToyRowSixteen"
	label.name = "Label"
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.custom_minimum_size = Vector2(CAPTION_WIDTH, 0)
	box.add_child(label)
	box.add_child(pips)
	rows.add_child(box)
