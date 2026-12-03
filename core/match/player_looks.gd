class_name PlayerLooks
extends RefCounted
## A player's look beyond its body colour (#1738; the engineer's word on #1095, issuecomment-
## 7293021986): the body type and two detail colours, each a small index core/ only counts and the
## client maps to what it draws, as PlayerColours does. Public, kept for the session (ResetMatch
## leaves them), changed by SetProfile at the mirror. The skin is the body colour (PlayerColours).

## The body types: A (the chameleon, male) and B (the female body, the art's body-types ADR).
const BODY_A := 0
const BODY_B := 1
const BODIES := 2
## A detail slot (lips, detail) left to the art's own paint; 1..PlayerColours.COUNT name a preset
## colour (index + 1). No guard rails: any pick, any repeat (the art's colour slots, CS6).
const OWN_PAINT := 0
const SLOT_VALUES := PlayerColours.COUNT + 1


## Whether `value` names a body type: an int in 0..BODIES-1 (a float, a String or null never does).
static func is_valid_body(value: Variant) -> bool:
	return value is int and (value as int) >= 0 and (value as int) < BODIES


## Whether `value` names a detail slot's pick: an int in 0..SLOT_VALUES-1.
static func is_valid_slot(value: Variant) -> bool:
	return value is int and (value as int) >= 0 and (value as int) < SLOT_VALUES
