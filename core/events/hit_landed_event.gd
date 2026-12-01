class_name HitLandedEvent
extends MatchEvent
## A strike landed on a player in a phase whose PhaseSpec.public_hits is on (ARCHITECTURE §4.2,
## §7.1.10; #1731): the base mode's Lobby, Countdown and Round, where everyone sees the victim
## flinch. It names the victim only: no attacker, no amount, no health (those stay the victim's own
## Damaged). In a phase without public_hits none is sent, and a hit stays the victim's alone.
## Audience: everyone.

## The kind of audience() (ModeCheck reads it without an instance).
const AUDIENCE_KIND := Audience.Kind.EVERYONE

var peer: int


func _init(victim: int) -> void:
	peer = victim


func event_name() -> StringName:
	return &"HitLanded"


func audience() -> Audience:
	return Audience.everyone()


func to_dict() -> Dictionary:
	return {"peer": peer}
